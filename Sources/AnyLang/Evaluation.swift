import Foundation

class RuntimeObject: CustomStringConvertible {
    var classObject: ClassObject { Builtins.noneClass }
    var description: String { "<object>" }
    var typeName: String { classObject.name }
    var isTruthy: Bool { true }
    var asDouble: Double? { nil }
}

final class ClassObject: RuntimeObject {
    let name: String
    let fieldDecls: [StructFieldDecl]
    let fieldTypes: [String: ClassObject]
    var methods: [String: FunctionObject] = [:]
    let defEnv: Environment?
    let nativeConstructor: (([RuntimeObject]) throws -> RuntimeObject)?

    init(
        name: String,
        fieldDecls: [StructFieldDecl] = [],
        fieldTypes: [String: ClassObject] = [:],
        defEnv: Environment? = nil,
        nativeConstructor: (([RuntimeObject]) throws -> RuntimeObject)? = nil
    ) {
        self.name = name
        self.fieldDecls = fieldDecls
        self.fieldTypes = fieldTypes
        self.defEnv = defEnv
        self.nativeConstructor = nativeConstructor
    }

    override var classObject: ClassObject { Builtins.typeClass }
    override var description: String { "<class '\(name)'>" }
}

final class IntObject: RuntimeObject {
    let value: Int

    init(_ value: Int) {
        self.value = value
    }

    override var classObject: ClassObject { Builtins.intClass }
    override var description: String { "\(value)" }
    override var isTruthy: Bool { value != 0 }
    override var asDouble: Double? { Double(value) }
}

final class FloatObject: RuntimeObject {
    let value: Double

    init(_ value: Double) {
        self.value = value
    }

    override var classObject: ClassObject { Builtins.floatClass }
    override var description: String { "\(value)" }
    override var isTruthy: Bool { value != 0.0 }
    override var asDouble: Double? { value }
}

final class StringObject: RuntimeObject {
    let value: String

    init(_ value: String) {
        self.value = value
    }

    override var classObject: ClassObject { Builtins.strClass }
    override var description: String { value }
    override var isTruthy: Bool { !value.isEmpty }
}

final class BoolObject: RuntimeObject {
    let value: Bool

    init(_ value: Bool) {
        self.value = value
    }

    override var classObject: ClassObject { Builtins.boolClass }
    override var description: String { value ? "true" : "false" }
    override var isTruthy: Bool { value }
}

final class NoneObject: RuntimeObject {
    static let shared = NoneObject()

    private override init() {}

    override var classObject: ClassObject { Builtins.noneClass }
    override var description: String { "None" }
    override var isTruthy: Bool { false }
}

final class ListObject: RuntimeObject {
    var elements: [RuntimeObject]

    init(_ elements: [RuntimeObject] = []) {
        self.elements = elements
    }

    override var classObject: ClassObject { Builtins.listClass }
    override var description: String {
        "[\(elements.map { $0.description }.joined(separator: ", "))]"
    }
    override var isTruthy: Bool { !elements.isEmpty }
}

final class FunctionObject: RuntimeObject {
    enum Kind {
        case native(([RuntimeObject]) throws -> RuntimeObject)
        case user(params: [FuncParam], body: [Stmt], env: Environment)
    }

    let name: String
    let kind: Kind

    init(name: String, kind: Kind) {
        self.name = name
        self.kind = kind
    }

    var isInstanceMethod: Bool {
        if case .user(let params, _, _) = kind, let first = params.first {
            return first.name == "self"
        }
        return false
    }

    override var classObject: ClassObject { Builtins.funcClass }
    override var description: String { "<func '\(name)'>" }
}

final class BoundMethodObject: RuntimeObject {
    let receiver: RuntimeObject
    let function: FunctionObject

    init(receiver: RuntimeObject, function: FunctionObject) {
        self.receiver = receiver
        self.function = function
    }

    override var classObject: ClassObject { Builtins.funcClass }
    override var description: String { "<bound method \(receiver.typeName).\(function.name)>" }
}

final class StructInstance: RuntimeObject {
    private let _classObject: ClassObject
    var fields: [String: RuntimeObject]

    init(classObject: ClassObject, fields: [String: RuntimeObject]) {
        self._classObject = classObject
        self.fields = fields
    }

    override var classObject: ClassObject { _classObject }
    override var description: String {
        let formatted = _classObject.fieldDecls.map { decl in
            let valDesc = fields[decl.name]?.description ?? "None"
            return "\(decl.name): \(valDesc)"
        }.joined(separator: ", ")
        return "\(_classObject.name)(\(formatted))"
    }
}

enum Builtins {
    static let typeClass = ClassObject(name: "type") { args in
        guard args.count == 1 else {
            throw AnyLangError.runtimeError("type() expected 1 argument, got \(args.count)")
        }
        return args[0].classObject
    }

    static let noneClass = ClassObject(name: "none")

    static let intClass = ClassObject(name: "int") { args in
        if args.isEmpty { return IntObject(0) }
        guard args.count == 1 else {
            throw AnyLangError.runtimeError("int() expected at most 1 argument, got \(args.count)")
        }
        switch args[0] {
        case let i as IntObject:
            return i
        case let f as FloatObject:
            return IntObject(Int(f.value))
        case let b as BoolObject:
            return IntObject(b.value ? 1 : 0)
        case let s as StringObject:
            guard let parsed = Int(s.value) else {
                throw AnyLangError.runtimeError("Invalid literal for int(): '\(s.value)'")
            }
            return IntObject(parsed)
        default:
            throw AnyLangError.runtimeError("Cannot convert '\(args[0].typeName)' to int")
        }
    }

    static let floatClass = ClassObject(name: "float") { args in
        if args.isEmpty { return FloatObject(0.0) }
        guard args.count == 1 else {
            throw AnyLangError.runtimeError("float() expected at most 1 argument, got \(args.count)")
        }
        switch args[0] {
        case let f as FloatObject:
            return f
        case let i as IntObject:
            return FloatObject(Double(i.value))
        case let b as BoolObject:
            return FloatObject(b.value ? 1.0 : 0.0)
        case let s as StringObject:
            guard let parsed = Double(s.value) else {
                throw AnyLangError.runtimeError("Invalid literal for float(): '\(s.value)'")
            }
            return FloatObject(parsed)
        default:
            throw AnyLangError.runtimeError("Cannot convert '\(args[0].typeName)' to float")
        }
    }

    static let strClass = ClassObject(name: "str") { args in
        if args.isEmpty { return StringObject("") }
        guard args.count == 1 else {
            throw AnyLangError.runtimeError("str() expected at most 1 argument, got \(args.count)")
        }
        return StringObject(args[0].description)
    }

    static let boolClass = ClassObject(name: "bool") { args in
        if args.isEmpty { return BoolObject(false) }
        guard args.count == 1 else {
            throw AnyLangError.runtimeError("bool() expected at most 1 argument, got \(args.count)")
        }
        return BoolObject(args[0].isTruthy)
    }

    static let listClass = ClassObject(name: "list") { args in
        if args.isEmpty { return ListObject([]) }
        guard args.count == 1 else {
            throw AnyLangError.runtimeError("list() expected at most 1 argument, got \(args.count)")
        }
        guard let listObj = args[0] as? ListObject else {
            throw AnyLangError.runtimeError("Cannot convert '\(args[0].typeName)' to list")
        }
        return ListObject(listObj.elements)
    }

    static let funcClass = ClassObject(name: "func")
}

enum EvalControl {
    case normal
    case returned(RuntimeObject)
}

final class Environment {
    var variables: [String: RuntimeObject] = [:]
    var variableTypes: [String: ClassObject] = [:]
    let parent: Environment?
    private var fromCounters: [ObjectIdentifier: Int] = [:]
    private var inlineFromLists: [Int: ListObject] = [:]

    private var rootEnv: Environment {
        parent?.rootEnv ?? self
    }

    init(parent: Environment? = nil) {
        self.parent = parent
    }

    static func createGlobal() -> Environment {
        let env = Environment()
        env.variables["int"] = Builtins.intClass
        env.variables["float"] = Builtins.floatClass
        env.variables["str"] = Builtins.strClass
        env.variables["bool"] = Builtins.boolClass
        env.variables["list"] = Builtins.listClass
        env.variables["func"] = Builtins.funcClass
        env.variables["type"] = Builtins.typeClass
        env.variables["print"] = FunctionObject(
            name: "print",
            kind: .native { args in
                print(args.map { $0.description }.joined(separator: " "))
                return NoneObject.shared
            }
        )
        env.variables["id"] = FunctionObject(
            name: "id",
            kind: .native { args in
                guard args.count == 1 else {
                    throw AnyLangError.runtimeError(
                        "id() takes exactly one argument (\(args.count) given)"
                    )
                }
                let address = Int(bitPattern: Unmanaged.passUnretained(args[0]).toOpaque())
                return IntObject(address)
            }
        )
        return env
    }

    func getVariable(_ name: String) throws -> RuntimeObject {
        if let value = variables[name] {
            return value
        }
        if let parent = parent {
            return try parent.getVariable(name)
        }
        throw AnyLangError.runtimeError("Undefined variable: \(name)")
    }

    private func hasVariable(_ name: String) -> Bool {
        if variables[name] != nil {
            return true
        }
        return parent?.hasVariable(name) ?? false
    }

    private func resolveType(_ typeExpr: Expr, in env: Environment) throws -> ClassObject {
        let typeObj = try env.evalExpr(typeExpr)
        guard let cls = typeObj as? ClassObject else {
            throw AnyLangError.runtimeError(
                "Type annotation must evaluate to a class, got '\(typeObj.typeName)'"
            )
        }
        return cls
    }

    private func validateType(_ value: RuntimeObject, expected: ClassObject, context: String) throws {
        guard value.classObject === expected else {
            throw AnyLangError.runtimeError(
                "Type mismatch in \(context): expected '\(expected.name)', got '\(value.typeName)'"
            )
        }
    }

    private func assignVariable(_ name: String, value: RuntimeObject) throws {
        if variables[name] != nil {
            if let expectedType = variableTypes[name] {
                try validateType(value, expected: expectedType, context: "assignment to '\(name)'")
            }
            variables[name] = value
        } else if let parent = parent {
            try parent.assignVariable(name, value: value)
        } else {
            throw AnyLangError.runtimeError("Cannot assign to undefined variable '\(name)'")
        }
    }

    private func bindFromVariable(_ name: String, value: RuntimeObject) throws {
        if hasVariable(name) {
            try assignVariable(name, value: value)
        } else {
            variables[name] = value
        }
    }

    private func evalFrom(target: String, listExpr: Expr, siteId: Int) throws -> RuntimeObject {
        let listObj: ListObject
        let isInlineLiteral: Bool

        if case .list = listExpr {
            isInlineLiteral = true
            if let cached = inlineFromLists[siteId] {
                listObj = cached
            } else {
                let evaluated = try evalExpr(listExpr)
                guard let created = evaluated as? ListObject else {
                    throw AnyLangError.runtimeError("Expected list value")
                }
                inlineFromLists[siteId] = created
                listObj = created
            }
        } else {
            isInlineLiteral = false
            let rhsValue = try evalExpr(listExpr)
            guard let evaluated = rhsValue as? ListObject else {
                throw AnyLangError.runtimeError(
                    "'from' requires a list on the right-hand side, got \(rhsValue.typeName)"
                )
            }
            listObj = evaluated
        }

        let listId = ObjectIdentifier(listObj)
        let currentIndex = rootEnv.fromCounters[listId] ?? 0

        if currentIndex < listObj.elements.count {
            try bindFromVariable(target, value: listObj.elements[currentIndex])
            rootEnv.fromCounters[listId] = currentIndex + 1
            return BoolObject(true)
        } else {
            rootEnv.fromCounters[listId] = 0
            if isInlineLiteral {
                inlineFromLists.removeValue(forKey: siteId)
            }
            return BoolObject(false)
        }
    }

    private func invokeFunction(_ fn: FunctionObject, args: [RuntimeObject]) throws -> RuntimeObject {
        switch fn.kind {
        case .native(let nativeFn):
            return try nativeFn(args)
        case .user(let params, let body, let defEnv):
            guard args.count == params.count else {
                throw AnyLangError.runtimeError(
                    "Function '\(fn.name)' expected \(params.count) argument(s), got \(args.count)"
                )
            }

            let localEnv = Environment(parent: defEnv)
            for (param, arg) in zip(params, args) {
                if let typeExpr = param.typeExpr {
                    let expectedClass = try resolveType(typeExpr, in: defEnv)
                    try validateType(arg, expected: expectedClass, context: "parameter '\(param.name)'")
                    localEnv.variableTypes[param.name] = expectedClass
                }
                localEnv.variables[param.name] = arg
            }

            if case .returned(let value) = try localEnv.evalStatements(body) {
                return value
            }
            return NoneObject.shared
        }
    }

    private func invokeClass(_ cls: ClassObject, args: [RuntimeObject]) throws -> RuntimeObject {
        if let nativeCtor = cls.nativeConstructor {
            return try nativeCtor(args)
        }

        guard let defEnv = cls.defEnv else {
            throw AnyLangError.runtimeError("Type '\(cls.name)' cannot be instantiated directly")
        }

        guard args.isEmpty else {
            throw AnyLangError.runtimeError(
                "'\(cls.name)()' takes no arguments, got \(args.count)"
            )
        }

        var fields: [String: RuntimeObject] = [:]
        for decl in cls.fieldDecls {
            let value = try defEnv.evalExpr(decl.defaultExpr)
            if let expectedClass = cls.fieldTypes[decl.name] {
                try validateType(value, expected: expectedClass, context: "field '\(cls.name).\(decl.name)'")
            }
            fields[decl.name] = value
        }

        return StructInstance(classObject: cls, fields: fields)
    }

    func evalCall(calleeExpr: Expr, argExprs: [Expr]) throws -> RuntimeObject {
        let callee = try evalExpr(calleeExpr)
        let args = try argExprs.map { try evalExpr($0) }

        switch callee {
        case let fn as FunctionObject:
            return try invokeFunction(fn, args: args)
        case let bound as BoundMethodObject:
            return try invokeFunction(bound.function, args: [bound.receiver] + args)
        case let cls as ClassObject:
            return try invokeClass(cls, args: args)
        default:
            throw AnyLangError.runtimeError("'\(callee.typeName)' object is not callable")
        }
    }

    private func evalMemberAccess(targetExpr: Expr, member: String) throws -> RuntimeObject {
        let target = try evalExpr(targetExpr)

        guard let instance = target as? StructInstance else {
            throw AnyLangError.runtimeError("'\(target.typeName)' object has no attribute '\(member)'")
        }

        if let fieldValue = instance.fields[member] {
            return fieldValue
        }

        if let method = instance.classObject.methods[member] {
            if method.isInstanceMethod {
                return BoundMethodObject(receiver: instance, function: method)
            }
            return method
        }

        throw AnyLangError.runtimeError(
            "'\(instance.classObject.name)' instance has no attribute '\(member)'"
        )
    }

    private func evalStaticAccess(targetExpr: Expr, member: String) throws -> RuntimeObject {
        let target = try evalExpr(targetExpr)

        guard let cls = target as? ClassObject else {
            throw AnyLangError.runtimeError(
                "Static access '::' requires a class/struct, got '\(target.typeName)'"
            )
        }

        guard let method = cls.methods[member] else {
            throw AnyLangError.runtimeError("Class '\(cls.name)' has no member '\(member)'")
        }

        return method
    }

    func evalExpr(_ expr: Expr) throws -> RuntimeObject {
        switch expr {
        case .number(let raw):
            guard let intVal = Int(raw) else {
                throw AnyLangError.runtimeError("Invalid integer literal: \(raw)")
            }
            return IntObject(intVal)
        case .string(let value):
            return StringObject(value)
        case .bool(let value):
            return BoolObject(value)
        case .list(let elementExprs):
            let evaluated = try elementExprs.map { try evalExpr($0) }
            return ListObject(evaluated)
        case .variable(let name):
            if keywords.contains(name) {
                throw AnyLangError.runtimeError("Invalid variable name '\(name)': reserved keyword")
            }
            return try getVariable(name)
        case .unary(let op, let operand):
            let val = try evalExpr(operand)
            if let intObj = val as? IntObject {
                if op == "+" { return IntObject(intObj.value) }
                if op == "-" { return IntObject(-intObj.value) }
            } else if let floatObj = val as? FloatObject {
                if op == "+" { return FloatObject(floatObj.value) }
                if op == "-" { return FloatObject(-floatObj.value) }
            } else {
                throw AnyLangError.runtimeError(
                    "Unsupported operand type for unary '\(op)': \(val.typeName)"
                )
            }
            throw AnyLangError.runtimeError("Unknown unary operator: \(op)")
        case .binary(let op, let leftExpr, let rightExpr):
            let left = try evalExpr(leftExpr)
            let right = try evalExpr(rightExpr)
            return try evalBinary(op: op, left: left, right: right)
        case .fromExpr(let target, let listExpr, let siteId):
            return try evalFrom(target: target, listExpr: listExpr, siteId: siteId)
        case .memberAccess(let targetExpr, let member):
            return try evalMemberAccess(targetExpr: targetExpr, member: member)
        case .staticAccess(let targetExpr, let member):
            return try evalStaticAccess(targetExpr: targetExpr, member: member)
        case .call(let calleeExpr, let args):
            return try evalCall(calleeExpr: calleeExpr, argExprs: args)
        }
    }

    private func objectsEqual(_ left: RuntimeObject, _ right: RuntimeObject) -> Bool {
        switch (left, right) {
        case (let a as BoolObject, let b as BoolObject):
            return a.value == b.value
        case (_ as BoolObject, _), (_, _ as BoolObject):
            return false
        case (let a as IntObject, let b as IntObject):
            return a.value == b.value
        case (let a as IntObject, let b as FloatObject):
            return Double(a.value) == b.value
        case (let a as FloatObject, let b as IntObject):
            return a.value == Double(b.value)
        case (let a as FloatObject, let b as FloatObject):
            return a.value == b.value
        case (let a as StringObject, let b as StringObject):
            return a.value == b.value
        case (let a as ListObject, let b as ListObject):
            guard a.elements.count == b.elements.count else { return false }
            return zip(a.elements, b.elements).allSatisfy { objectsEqual($0, $1) }
        case (_ as NoneObject, _ as NoneObject):
            return true
        default:
            return left === right
        }
    }

    private func evalBinary(op: String, left: RuntimeObject, right: RuntimeObject) throws -> RuntimeObject {
        if op == "==" {
            return BoolObject(objectsEqual(left, right))
        }
        if op == "!=" {
            return BoolObject(!objectsEqual(left, right))
        }

        if op == "+" {
            if let a = left as? IntObject, let b = right as? IntObject {
                return IntObject(a.value + b.value)
            }
            if let a = left as? StringObject, let b = right as? StringObject {
                return StringObject(a.value + b.value)
            }
            if let a = left.asDouble, let b = right.asDouble {
                return FloatObject(a + b)
            }
        } else if op == "-" || op == "*" || op == "/" {
            if let a = left as? IntObject, let b = right as? IntObject {
                switch op {
                case "-": return IntObject(a.value - b.value)
                case "*": return IntObject(a.value * b.value)
                case "/":
                    guard b.value != 0 else { throw AnyLangError.runtimeError("Division by zero") }
                    return FloatObject(Double(a.value) / Double(b.value))
                default: break
                }
            } else if let a = left.asDouble, let b = right.asDouble {
                switch op {
                case "-": return FloatObject(a - b)
                case "*": return FloatObject(a * b)
                case "/":
                    guard b != 0.0 else { throw AnyLangError.runtimeError("Division by zero") }
                    return FloatObject(a / b)
                default: break
                }
            }
        } else if op == "<" || op == ">" || op == "<=" || op == ">=" {
            if let a = left.asDouble, let b = right.asDouble {
                switch op {
                case "<": return BoolObject(a < b)
                case ">": return BoolObject(a > b)
                case "<=": return BoolObject(a <= b)
                case ">=": return BoolObject(a >= b)
                default: break
                }
            } else if let a = left as? StringObject, let b = right as? StringObject {
                switch op {
                case "<": return BoolObject(a.value < b.value)
                case ">": return BoolObject(a.value > b.value)
                case "<=": return BoolObject(a.value <= b.value)
                case ">=": return BoolObject(a.value >= b.value)
                default: break
                }
            }
        } else {
            throw AnyLangError.runtimeError("Unknown binary operator: \(op)")
        }

        throw AnyLangError.runtimeError(
            "Unsupported operand types for '\(op)': \(left.typeName) and \(right.typeName)"
        )
    }

    private func evalStatements(_ stmts: [Stmt]) throws -> EvalControl {
        for stmt in stmts {
            let ctrl = try evalLine(stmt)
            if case .returned = ctrl {
                return ctrl
            }
        }
        return .normal
    }

    func evalLine(_ stmt: Stmt) throws -> EvalControl {
        switch stmt {
        case .letStmt(let name, let typeExpr, let expr):
            let value = try evalExpr(expr)
            if let typeExpr = typeExpr {
                let expectedClass = try resolveType(typeExpr, in: self)
                try validateType(value, expected: expectedClass, context: "variable '\(name)'")
                variableTypes[name] = expectedClass
            } else {
                variableTypes.removeValue(forKey: name)
            }
            variables[name] = value
            return .normal

        case .assign(let target, let valueExpr):
            let val = try evalExpr(valueExpr)
            try assignVariable(target, value: val)
            return .normal

        case .memberAssign(let objectExpr, let member, let valueExpr):
            let target = try evalExpr(objectExpr)
            let val = try evalExpr(valueExpr)

            guard let instance = target as? StructInstance else {
                throw AnyLangError.runtimeError(
                    "Cannot set attribute '\(member)' on '\(target.typeName)' object"
                )
            }
            guard instance.fields[member] != nil else {
                throw AnyLangError.runtimeError(
                    "'\(instance.classObject.name)' instance has no field '\(member)'"
                )
            }
            if let expectedClass = instance.classObject.fieldTypes[member] {
                try validateType(
                    val,
                    expected: expectedClass,
                    context: "field '\(instance.classObject.name).\(member)'"
                )
            }
            instance.fields[member] = val
            return .normal

        case .structDecl(let name, let fields):
            var fieldTypes: [String: ClassObject] = [:]
            for field in fields {
                if let typeExpr = field.typeExpr {
                    fieldTypes[field.name] = try resolveType(typeExpr, in: self)
                }
            }
            let cls = ClassObject(
                name: name,
                fieldDecls: fields,
                fieldTypes: fieldTypes,
                defEnv: self
            )
            variables[name] = cls
            return .normal

        case .funcDecl(let owner, let name, let params, let body):
            let fnObj = FunctionObject(
                name: name,
                kind: .user(params: params, body: body, env: self)
            )
            if let ownerName = owner {
                let ownerObj = try getVariable(ownerName)
                guard let cls = ownerObj as? ClassObject else {
                    throw AnyLangError.runtimeError("'\(ownerName)' is not a struct/class")
                }
                cls.methods[name] = fnObj
            } else {
                variables[name] = fnObj
            }
            return .normal

        case .returnStmt(let expr):
            var value: RuntimeObject = NoneObject.shared
            if let expr = expr {
                value = try evalExpr(expr)
            }
            return .returned(value)

        case .ifStmt(let condition, let thenBody, let elseBody):
            if try evalExpr(condition).isTruthy {
                return try evalStatements(thenBody)
            } else if let elseBody = elseBody {
                return try evalStatements(elseBody)
            }
            return .normal

        case .forStmt(let condition, let body):
            while try evalExpr(condition).isTruthy {
                let ctrl = try evalStatements(body)
                if case .returned = ctrl {
                    return ctrl
                }
            }
            return .normal

        case .exprStmt(let expr):
            _ = try evalExpr(expr)
            return .normal
        }
    }

    func evalProgram(_ astList: [Stmt]) throws {
        if case .returned = try evalStatements(astList) {
            throw AnyLangError.runtimeError("'return' outside function")
        }
    }
}
