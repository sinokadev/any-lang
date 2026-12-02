import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

class RuntimeObject: CustomStringConvertible {
    var classObject: ClassObject { Builtins.noneClass }
    var description: String { "<object>" }
    var typeName: String { classObject.name }
    var isTruthy: Bool { true }
    var asDouble: Double? { nil }
}

final class ClassObject: RuntimeObject {
    let name: String
    let declaredFieldDecls: [StructFieldDecl]
    let declaredFieldTypes: [String: ClassObject]
    let declaredFieldAccess: [String: AccessLevel]
    var methods: [String: [FunctionObject]] = [:]
    let parentClass: ClassObject?
    let interfaces: [ClassObject]
    let interfaceMethods: [MethodDecl]
    let isInterface: Bool
    let defEnv: Environment?
    let nativeConstructor: (([RuntimeObject]) throws -> RuntimeObject)?

    var fieldDecls: [StructFieldDecl] {
        (parentClass?.fieldDecls ?? []) + declaredFieldDecls
    }

    var fieldTypes: [String: ClassObject] {
        (parentClass?.fieldTypes ?? [:]).merging(declaredFieldTypes) { _, new in new }
    }

    var fieldAccess: [String: AccessLevel] {
        (parentClass?.fieldAccess ?? [:]).merging(declaredFieldAccess) { _, new in new }
    }

    init(
        name: String,
        fieldDecls: [StructFieldDecl] = [],
        fieldTypes: [String: ClassObject] = [:],
        fieldAccess: [String: AccessLevel] = [:],
        parentClass: ClassObject? = nil,
        interfaces: [ClassObject] = [],
        interfaceMethods: [MethodDecl] = [],
        isInterface: Bool = false,
        defEnv: Environment? = nil,
        nativeConstructor: (([RuntimeObject]) throws -> RuntimeObject)? = nil
    ) {
        self.name = name
        self.declaredFieldDecls = fieldDecls
        self.declaredFieldTypes = fieldTypes
        self.declaredFieldAccess = fieldAccess
        self.parentClass = parentClass
        self.interfaces = interfaces
        self.interfaceMethods = interfaceMethods
        self.isInterface = isInterface
        self.defEnv = defEnv
        self.nativeConstructor = nativeConstructor
    }

    func resolveMethods(named name: String) -> [FunctionObject]? {
        methods[name] ?? parentClass?.resolveMethods(named: name)
    }

    func declaringClassForField(_ name: String) -> ClassObject? {
        if declaredFieldAccess[name] != nil { return self }
        return parentClass?.declaringClassForField(name)
    }

    func isSubclass(of expected: ClassObject) -> Bool {
        self === expected || (parentClass?.isSubclass(of: expected) ?? false)
    }

    func conforms(to expected: ClassObject) -> Bool {
        interfaces.contains(where: { $0 === expected || $0.conforms(to: expected) }) ||
            (parentClass?.conforms(to: expected) ?? false)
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
    let hasExplicitReceiver: Bool
    let isVirtual: Bool
    let access: AccessLevel
    var ownerClass: ClassObject?

    init(name: String, kind: Kind, hasExplicitReceiver: Bool = false, isVirtual: Bool = false, access: AccessLevel = .public, ownerClass: ClassObject? = nil) {
        self.name = name
        self.kind = kind
        self.hasExplicitReceiver = hasExplicitReceiver
        self.isVirtual = isVirtual
        self.access = access
        self.ownerClass = ownerClass
    }

    var isInstanceMethod: Bool {
        if hasExplicitReceiver { return true }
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

final class FunctionGroupObject: RuntimeObject {
    let overloads: [FunctionObject]
    let receiver: RuntimeObject?

    init(overloads: [FunctionObject], receiver: RuntimeObject? = nil) {
        self.overloads = overloads
        self.receiver = receiver
    }

    override var classObject: ClassObject { Builtins.funcClass }
    override var description: String {
        "<overloaded method '\(overloads.first?.name ?? "?")' (\(overloads.count) overloads)>"
    }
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
            let access = _classObject.fieldAccess[decl.name] ?? .public
            guard access == .public else { return "\(decl.name): <\(access.rawValue)>" }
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
    static let moduleClass = ClassObject(name: "module")

    private static func requireNumericArgs(_ args: [RuntimeObject], count: Int, name: String) throws -> [Double] {
        guard args.count == count else {
            throw AnyLangError.runtimeError("\(name)() expected \(count) argument(s), got \(args.count)")
        }
        return try args.map { arg in
            guard let num = arg.asDouble else {
                throw AnyLangError.runtimeError("\(name)() expected a number, got '\(arg.typeName)'")
            }
            return num
        }
    }

    private static func numericAbs(_ args: [RuntimeObject]) throws -> RuntimeObject {
        guard args.count == 1 else {
            throw AnyLangError.runtimeError("abs() expected 1 argument, got \(args.count)")
        }
        if let i = args[0] as? IntObject {
            return IntObject(Swift.abs(i.value))
        }
        if let f = args[0] as? FloatObject {
            return FloatObject(Swift.abs(f.value))
        }
        throw AnyLangError.runtimeError("bad operand type for abs(): '\(args[0].typeName)'")
    }

    static let nativeModules: [String: () -> ModuleObject] = [
        "builtins": {
            var exports: [String: RuntimeObject] = [:]
            exports["float"] = Builtins.floatClass
            exports["id"] = FunctionObject(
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
            exports["len"] = FunctionObject(
                name: "len",
                kind: .native { args in
                    guard args.count == 1 else {
                        throw AnyLangError.runtimeError(
                            "len() takes exactly one argument (\(args.count) given)"
                        )
                    }
                    switch args[0] {
                    case let s as StringObject:
                        return IntObject(s.value.count)
                    case let l as ListObject:
                        return IntObject(l.elements.count)
                    default:
                        throw AnyLangError.runtimeError(
                            "object of type '\(args[0].typeName)' has no len()"
                        )
                    }
                }
            )
            exports["abs"] = FunctionObject(name: "abs", kind: .native(numericAbs))
            exports["min"] = FunctionObject(
                name: "min",
                kind: .native { args in
                    let nums = try requireNumericArgs(args, count: 2, name: "min")
                    return nums[0] <= nums[1] ? args[0] : args[1]
                }
            )
            exports["max"] = FunctionObject(
                name: "max",
                kind: .native { args in
                    let nums = try requireNumericArgs(args, count: 2, name: "max")
                    return nums[0] >= nums[1] ? args[0] : args[1]
                }
            )
            return ModuleObject(name: "builtins", exports: exports)
        },
        "math": {
            var exports: [String: RuntimeObject] = [:]
            exports["pi"] = FloatObject(Double.pi)
            exports["e"] = FloatObject(Foundation.exp(1.0))
            exports["sqrt"] = FunctionObject(
                name: "sqrt",
                kind: .native { args in
                    let x = try requireNumericArgs(args, count: 1, name: "sqrt")[0]
                    guard x >= 0 else {
                        throw AnyLangError.runtimeError("math domain error in sqrt()")
                    }
                    return FloatObject(Foundation.sqrt(x))
                }
            )
            exports["pow"] = FunctionObject(
                name: "pow",
                kind: .native { args in
                    let nums = try requireNumericArgs(args, count: 2, name: "pow")
                    return FloatObject(Foundation.pow(nums[0], nums[1]))
                }
            )
            exports["abs"] = FunctionObject(name: "abs", kind: .native(numericAbs))
            exports["floor"] = FunctionObject(
                name: "floor",
                kind: .native { args in
                    let x = try requireNumericArgs(args, count: 1, name: "floor")[0]
                    return IntObject(Int(Foundation.floor(x)))
                }
            )
            exports["ceil"] = FunctionObject(
                name: "ceil",
                kind: .native { args in
                    let x = try requireNumericArgs(args, count: 1, name: "ceil")[0]
                    return IntObject(Int(Foundation.ceil(x)))
                }
            )
            exports["sin"] = FunctionObject(
                name: "sin",
                kind: .native { args in
                    let x = try requireNumericArgs(args, count: 1, name: "sin")[0]
                    return FloatObject(Foundation.sin(x))
                }
            )
            exports["cos"] = FunctionObject(
                name: "cos",
                kind: .native { args in
                    let x = try requireNumericArgs(args, count: 1, name: "cos")[0]
                    return FloatObject(Foundation.cos(x))
                }
            )
            exports["tan"] = FunctionObject(
                name: "tan",
                kind: .native { args in
                    let x = try requireNumericArgs(args, count: 1, name: "tan")[0]
                    return FloatObject(Foundation.tan(x))
                }
            )
            exports["log"] = FunctionObject(
                name: "log",
                kind: .native { args in
                    let x = try requireNumericArgs(args, count: 1, name: "log")[0]
                    guard x > 0 else {
                        throw AnyLangError.runtimeError("math domain error in log()")
                    }
                    return FloatObject(Foundation.log(x))
                }
            )
            return ModuleObject(name: "math", exports: exports)
        },
        "sys": {
            var exports: [String: RuntimeObject] = [:]
            exports["argv"] = ListObject(CommandLine.arguments.map { StringObject($0) })
            exports["version"] = StringObject("AnyLang 0.1")
            #if os(macOS)
            exports["platform"] = StringObject("macos")
            #elseif os(Linux)
            exports["platform"] = StringObject("linux")
            #else
            exports["platform"] = StringObject("unknown")
            #endif
            exports["exit"] = FunctionObject(
                name: "exit",
                kind: .native { args in
                    guard args.count <= 1 else {
                        throw AnyLangError.runtimeError("sys.exit() expected at most 1 argument, got \(args.count)")
                    }
                    var code: Int32 = 0
                    if let first = args.first {
                        guard let intObj = first as? IntObject else {
                            throw AnyLangError.runtimeError("sys.exit() expected int exit code, got '\(first.typeName)'")
                        }
                        code = Int32(intObj.value)
                    }
                    exit(code)
                }
            )
            return ModuleObject(name: "sys", exports: exports)
        }
    ]
}

final class ModuleObject: RuntimeObject {
    let name: String
    var exports: [String: RuntimeObject]

    init(name: String, exports: [String: RuntimeObject] = [:]) {
        self.name = name
        self.exports = exports
    }

    override var classObject: ClassObject { Builtins.moduleClass }
    override var description: String { "<module '\(name)'>" }
}

final class EvaluatorState {
    var fromCounters: [ObjectIdentifier: Int] = [:]
    var loadedModules: [String: ModuleObject] = [:]
    let scriptDirectory: String

    init(scriptDirectory: String = FileManager.default.currentDirectoryPath) {
        self.scriptDirectory = scriptDirectory
    }
}

enum EvalControl {
    case normal
    case returned(RuntimeObject)
    case breakLoop
    case continueLoop
}

final class Environment {
    var variables: [String: RuntimeObject] = [:]
    var variableTypes: [String: ClassObject] = [:]
    let parent: Environment?
    let state: EvaluatorState
    let currentDirectory: String
    private var inlineFromLists: [Int: ListObject] = [:]
    private var inlineFromSequences: [Int: StructInstance] = [:]
    private var exportModule: ModuleObject?
    var accessingClass: ClassObject?

    init(
        parent: Environment? = nil,
        state: EvaluatorState? = nil,
        directory: String? = nil
    ) {
        self.parent = parent
        let resolvedState = state ?? parent?.state ?? EvaluatorState()
        self.state = resolvedState
        self.currentDirectory = directory ?? parent?.currentDirectory ?? resolvedState.scriptDirectory
        self.accessingClass = parent?.accessingClass
    }

    private static func registerPrelude(into env: Environment) {
        env.variables["int"] = Builtins.intClass
        env.variables["str"] = Builtins.strClass
        env.variables["bool"] = Builtins.boolClass
        env.variables["list"] = Builtins.listClass
        env.variables["func"] = Builtins.funcClass
        env.variables["type"] = Builtins.typeClass
        env.variables["module"] = Builtins.moduleClass
        env.variables["print"] = FunctionObject(
            name: "print",
            kind: .native { args in
                print(args.map { $0.description }.joined(separator: " "))
                return NoneObject.shared
            }
        )
    }

    static func createGlobal(
        scriptDirectory: String = FileManager.default.currentDirectoryPath
    ) -> Environment {
        let state = EvaluatorState(scriptDirectory: scriptDirectory)
        let env = Environment(state: state, directory: scriptDirectory)
        registerPrelude(into: env)
        return env
    }

    private static func createModuleEnvironment(
        sharing state: EvaluatorState,
        directory: String,
        exportModule: ModuleObject
    ) -> Environment {
        let env = Environment(parent: nil, state: state, directory: directory)
        registerPrelude(into: env)
        env.exportModule = exportModule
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

    private func ensureAccess(_ level: AccessLevel, owner: ClassObject, member: String) throws {
        guard canAccess(level, owner: owner) else {
            throw AnyLangError.runtimeError("Cannot access \(level.rawValue) member '\(owner.name).\(member)'")
        }
    }

    private func canAccess(_ level: AccessLevel, owner: ClassObject) -> Bool {
        switch level {
        case .public: return true
        case .private: return accessingClass === owner
        case .protected: return accessingClass?.isSubclass(of: owner) ?? false
        }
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
        let matches: Bool
        if expected.isInterface, let instance = value as? StructInstance {
            try ensureInterfacesImplemented(instance.classObject)
            matches = instance.classObject.conforms(to: expected)
        } else if let instance = value as? StructInstance {
            matches = instance.classObject.isSubclass(of: expected)
        } else {
            matches = value.classObject === expected
        }
        guard matches else {
            throw AnyLangError.runtimeError(
                "Type mismatch in \(context): expected '\(expected.name)', got '\(value.typeName)'"
            )
        }
    }

    private func isCompatible(_ value: RuntimeObject, with expected: ClassObject) -> Bool {
        if expected.isInterface, value is NoneObject { return true }
        if expected.isInterface, let instance = value as? StructInstance {
            return instance.classObject.conforms(to: expected)
        }
        if let instance = value as? StructInstance {
            return instance.classObject.isSubclass(of: expected)
        }
        return value.classObject === expected
    }

    private func compatibilityScore(_ value: RuntimeObject, expected: ClassObject) -> Int {
        if value.classObject === expected { return 100 }
        guard let instance = value as? StructInstance else { return 0 }
        if expected.isInterface { return instance.classObject.conforms(to: expected) ? 20 : 0 }
        var current: ClassObject? = instance.classObject
        var distance = 0
        while let cls = current {
            if cls === expected { return max(1, 80 - distance) }
            current = cls.parentClass
            distance += 1
        }
        return 0
    }

    private func signaturesMatch(
        _ lhs: FunctionObject,
        _ rhs: FunctionObject,
        ignoreReceivers: Bool = true
    ) throws -> Bool {
        guard case .user(let lhsParams, _, let lhsEnv) = lhs.kind,
              case .user(let rhsParams, _, let rhsEnv) = rhs.kind else { return false }
        let lhsValues = ignoreReceivers && lhs.isInstanceMethod ? Array(lhsParams.dropFirst()) : lhsParams
        let rhsValues = ignoreReceivers && rhs.isInstanceMethod ? Array(rhsParams.dropFirst()) : rhsParams
        guard lhsValues.count == rhsValues.count else { return false }
        for (lhsParam, rhsParam) in zip(lhsValues, rhsValues) {
            switch (lhsParam.typeExpr, rhsParam.typeExpr) {
            case (nil, nil): continue
            case let (lhsType?, rhsType?):
                let lhsClass = try resolveType(lhsType, in: lhsEnv)
                let rhsClass = try resolveType(rhsType, in: rhsEnv)
                if lhsClass !== rhsClass { return false }
            default: return false
            }
        }
        return true
    }

    private func matchesInterfaceSignature(
        _ implementation: FunctionObject,
        requirement: MethodDecl,
        interfaceEnvironment: Environment
    ) throws -> Bool {
        guard implementation.access == .public,
              implementation.isInstanceMethod,
              case .user(let implementationParams, _, let implementationEnv) = implementation.kind else { return false }
        let params = Array(implementationParams.dropFirst())
        guard params.count == requirement.params.count else { return false }
        for (actual, required) in zip(params, requirement.params) {
            guard let actualExpr = actual.typeExpr, let requiredExpr = required.typeExpr else { return false }
            let actualType = try resolveType(actualExpr, in: implementationEnv)
            let requiredType = try resolveType(requiredExpr, in: interfaceEnvironment)
            if actualType !== requiredType { return false }
        }
        return true
    }

    private func validateInterface(_ interface: ClassObject, implementedBy cls: ClassObject) throws {
        for requirement in interface.interfaceMethods {
            guard let candidates = cls.resolveMethods(named: requirement.name),
                  try candidates.contains(where: {
                      try matchesInterfaceSignature($0, requirement: requirement, interfaceEnvironment: interface.defEnv ?? self)
                  }) else {
                throw AnyLangError.runtimeError(
                    "Struct '\(cls.name)' does not implement '\(interface.name).\(requirement.name)'"
                )
            }
        }
    }

    private func ensureInterfacesImplemented(_ cls: ClassObject) throws {
        var current: ClassObject? = cls
        while let type = current {
            for interface in type.interfaces {
                try validateInterface(interface, implementedBy: cls)
            }
            current = type.parentClass
        }
    }

    private func assignVariable(_ name: String, value: RuntimeObject) throws {
        if variables[name] != nil {
            if let expectedType = variableTypes[name] {
                try validateType(value, expected: expectedType, context: "assignment to '\(name)'")
            }
            variables[name] = value
            exportModule?.exports[name] = value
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
            exportModule?.exports[name] = value
        }
    }

    private func loadModule(named moduleName: String) throws -> ModuleObject {
        if let cached = state.loadedModules[moduleName] {
            return cached
        }

        if let nativeBuilder = Builtins.nativeModules[moduleName] {
            let mod = nativeBuilder()
            state.loadedModules[moduleName] = mod
            return mod
        }

        let fileName = "\(moduleName).kep"
        let localPath = URL(fileURLWithPath: currentDirectory)
            .appendingPathComponent(fileName)
            .standardizedFileURL.path
        let rootPath = URL(fileURLWithPath: state.scriptDirectory)
            .appendingPathComponent(fileName)
            .standardizedFileURL.path

        let fm = FileManager.default
        let resolvedPath: String
        if fm.fileExists(atPath: localPath) {
            resolvedPath = localPath
        } else if fm.fileExists(atPath: rootPath) {
            resolvedPath = rootPath
        } else {
            throw AnyLangError.runtimeError(
                "Module '\(moduleName)' not found (searched '\(localPath)')"
            )
        }

        let source = try String(contentsOfFile: resolvedPath, encoding: .utf8)
        let lexer = Lexer(source)
        let parser = try Parser(lexer: lexer)
        let ast = try parser.parseProgram()

        let moduleDir = URL(fileURLWithPath: resolvedPath)
            .deletingLastPathComponent().path
        let moduleObj = ModuleObject(name: moduleName)
        state.loadedModules[moduleName] = moduleObj

        let moduleEnv = Environment.createModuleEnvironment(
            sharing: state,
            directory: moduleDir,
            exportModule: moduleObj
        )

        do {
            try moduleEnv.evalProgram(ast)
        } catch {
            state.loadedModules.removeValue(forKey: moduleName)
            throw error
        }

        return moduleObj
    }

    private func evalFrom(target: String, listExpr: Expr, siteId: Int) throws -> RuntimeObject {
        let source: RuntimeObject
        let isInlineLiteral: Bool
        if case .list = listExpr {
            isInlineLiteral = true
            if let cached = inlineFromLists[siteId] {
                source = cached
            } else {
                let evaluated = try evalExpr(listExpr)
                guard let created = evaluated as? ListObject else {
                    throw AnyLangError.runtimeError("Expected list value")
                }
                inlineFromLists[siteId] = created
                source = created
            }
        } else {
            isInlineLiteral = false
            if case .call = listExpr, let cached = inlineFromSequences[siteId] {
                source = cached
            } else {
                let evaluated = try evalExpr(listExpr)
                if case .call = listExpr, let sequence = evaluated as? StructInstance {
                    inlineFromSequences[siteId] = sequence
                }
                source = evaluated
            }
        }

        let identity = ObjectIdentifier(source)
        let currentIndex = state.fromCounters[identity] ?? 0
        if let list = source as? ListObject {
            if currentIndex < list.elements.count {
                try bindFromVariable(target, value: list.elements[currentIndex])
                state.fromCounters[identity] = currentIndex + 1
                return BoolObject(true)
            }
        } else if let sequence = source as? StructInstance {
            guard let lengthValue = try invokeProtocol(sequence, name: "__len__", args: []),
                  let length = lengthValue as? IntObject else {
                throw AnyLangError.runtimeError("A from-iterable struct must define __len__() returning int")
            }
            guard sequence.classObject.resolveMethods(named: "__getitem__") != nil else {
                throw AnyLangError.runtimeError("A from-iterable struct must define __getitem__(index)")
            }
            if currentIndex < length.value {
                let value = try getSubscript(target: sequence, index: IntObject(currentIndex))
                try bindFromVariable(target, value: value)
                state.fromCounters[identity] = currentIndex + 1
                return BoolObject(true)
            }
        } else {
            throw AnyLangError.runtimeError(
                "'from' requires a list or a struct with __len__() and __getitem__(), got \(source.typeName)"
            )
        }

        state.fromCounters[identity] = 0
        if isInlineLiteral { inlineFromLists.removeValue(forKey: siteId) }
        inlineFromSequences.removeValue(forKey: siteId)
        return BoolObject(false)
    }

    private func invokeFunction(_ fn: FunctionObject, args: [RuntimeObject]) throws -> RuntimeObject {
        switch fn.kind {
        case .native(let nativeFn):
            return try nativeFn(args)
        case .user(let params, let body, let defEnv):
            let requiredCount = params.filter { $0.defaultExpr == nil }.count
            guard args.count >= requiredCount && args.count <= params.count else {
                throw AnyLangError.runtimeError(
                    "Function '\(fn.name)' expected between \(requiredCount) and \(params.count) argument(s), got \(args.count)"
                )
            }

            let localEnv = Environment(parent: defEnv)
            localEnv.accessingClass = fn.ownerClass ?? defEnv.accessingClass
            for (index, param) in params.enumerated() {
                let arg: RuntimeObject
                if index < args.count {
                    arg = args[index]
                } else if let defaultExpr = param.defaultExpr {
                    arg = try localEnv.evalExpr(defaultExpr)
                } else {
                    throw AnyLangError.runtimeError("Missing required argument '\(param.name)' in '\(fn.name)'")
                }
                if let typeExpr = param.typeExpr {
                    let expectedClass = try resolveType(typeExpr, in: defEnv)
                    try validateType(arg, expected: expectedClass, context: "parameter '\(param.name)'")
                    localEnv.variableTypes[param.name] = expectedClass
                }
                localEnv.variables[param.name] = arg
            }

            switch try localEnv.evalStatements(body) {
            case .returned(let value): return value
            case .breakLoop: throw AnyLangError.runtimeError("'break' outside loop")
            case .continueLoop: throw AnyLangError.runtimeError("'continue' outside loop")
            case .normal: break
            }
            return NoneObject.shared
        }
    }

    private func invokeOverload(_ overloads: [FunctionObject], args: [RuntimeObject]) throws -> RuntimeObject {
        guard !overloads.isEmpty else {
            throw AnyLangError.runtimeError("No method implementation is registered")
        }
        if overloads.count == 1 {
            return try invokeFunction(overloads[0], args: args)
        }

        var matches: [(function: FunctionObject, score: Int)] = []
        for function in overloads {
            guard case .user(let params, _, let defEnv) = function.kind else { continue }
            let requiredCount = params.filter { $0.defaultExpr == nil }.count
            guard args.count >= requiredCount && args.count <= params.count else { continue }
            var score = 0
            var compatible = true
            for (param, arg) in zip(params.prefix(args.count), args) {
                guard let typeExpr = param.typeExpr else { continue }
                let expected = try resolveType(typeExpr, in: defEnv)
                guard isCompatible(arg, with: expected) else {
                    compatible = false
                    break
                }
                score += compatibilityScore(arg, expected: expected)
            }
            if compatible { matches.append((function, score)) }
        }

        guard let bestScore = matches.map(\.score).max() else {
            let actualTypes = args.map(\.typeName).joined(separator: ", ")
            throw AnyLangError.runtimeError(
                "No overload of '\(overloads[0].name)' matches argument types (\(actualTypes))"
            )
        }
        let best = matches.filter { $0.score == bestScore }
        guard best.count == 1, let selected = best.first else {
            throw AnyLangError.runtimeError(
                "Ambiguous call to overloaded method '\(overloads[0].name)'"
            )
        }
        return try invokeFunction(selected.function, args: args)
    }

    private func zeroValue(
        for type: ClassObject?,
        context: String,
        constructing: Set<ObjectIdentifier>
    ) throws -> RuntimeObject {
        guard let type = type else { return NoneObject.shared }
        if type.isInterface { return NoneObject.shared }
        if type === Builtins.intClass { return IntObject(0) }
        if type === Builtins.floatClass { return FloatObject(0) }
        if type === Builtins.strClass { return StringObject("") }
        if type === Builtins.boolClass { return BoolObject(false) }
        if type === Builtins.listClass { return ListObject() }
        if type.defEnv != nil {
            let identity = ObjectIdentifier(type)
            guard !constructing.contains(identity) else {
                throw AnyLangError.runtimeError("Recursive zero-value struct field in \(context)")
            }
            return try invokeClass(type, args: [], constructing: constructing.union([identity]))
        }
        throw AnyLangError.runtimeError("No zero value is defined for type '\(type.name)' in \(context)")
    }

    private func invokeClass(
        _ cls: ClassObject,
        args: [RuntimeObject],
        constructing: Set<ObjectIdentifier> = [],
        runInitializer: Bool = true
    ) throws -> RuntimeObject {
        if let nativeCtor = cls.nativeConstructor {
            return try nativeCtor(args)
        }

        guard !cls.isInterface else {
            throw AnyLangError.runtimeError("Interface '\(cls.name)' cannot be instantiated")
        }

        guard let defEnv = cls.defEnv else {
            throw AnyLangError.runtimeError("Type '\(cls.name)' cannot be instantiated directly")
        }

        try ensureInterfacesImplemented(cls)

        let initializers = cls.resolveMethods(named: "init")
        let fieldArguments = initializers == nil ? args : []
        guard fieldArguments.count <= cls.fieldDecls.count else {
            throw AnyLangError.runtimeError(
                "'\(cls.name)()' accepts at most \(cls.fieldDecls.count) field value(s), got \(fieldArguments.count)"
            )
        }

        var fields: [String: RuntimeObject] = [:]
        let fieldEnv = Environment(parent: defEnv)
        for (index, decl) in cls.fieldDecls.enumerated() {
            let value: RuntimeObject
            if index < fieldArguments.count {
                value = fieldArguments[index]
            } else if let defaultExpr = decl.defaultExpr {
                value = try fieldEnv.evalExpr(defaultExpr)
            } else {
                value = try zeroValue(
                    for: cls.fieldTypes[decl.name],
                    context: "field '\(cls.name).\(decl.name)'",
                    constructing: constructing
                )
            }
            if let expectedClass = cls.fieldTypes[decl.name] {
                try validateType(value, expected: expectedClass, context: "field '\(cls.name).\(decl.name)'")
            }
            fields[decl.name] = value
            fieldEnv.variables[decl.name] = value
        }

        let instance = StructInstance(classObject: cls, fields: fields)
        if runInitializer, let initializers = initializers {
            _ = try invokeOverload(initializers, args: [instance] + args)
        }
        return instance
    }

    func evalCall(calleeExpr: Expr, argExprs: [Expr]) throws -> RuntimeObject {
        let callee = try evalExpr(calleeExpr)
        let args = try argExprs.map { try evalExpr($0) }

        switch callee {
        case let fn as FunctionObject:
            return try invokeFunction(fn, args: args)
        case let bound as BoundMethodObject:
            return try invokeFunction(bound.function, args: [bound.receiver] + args)
        case let group as FunctionGroupObject:
            let allArgs = group.receiver.map { [$0] + args } ?? args
            return try invokeOverload(group.overloads, args: allArgs)
        case let cls as ClassObject:
            return try invokeClass(cls, args: args)
        default:
            throw AnyLangError.runtimeError("'\(callee.typeName)' object is not callable")
        }
    }

    private func evalMemberAccess(targetExpr: Expr, member: String) throws -> RuntimeObject {
        let target = try evalExpr(targetExpr)

        if let cls = target as? ClassObject {
            if let methods = cls.resolveMethods(named: member) {
                let visible = methods.filter { method in
                    guard let owner = method.ownerClass else { return true }
                    return canAccess(method.access, owner: owner)
                }
                guard !visible.isEmpty else {
                    throw AnyLangError.runtimeError("No accessible overload of '\(cls.name).\(member)'")
                }
                return FunctionGroupObject(overloads: visible)
            }
            if member == "create" {
                return FunctionObject(name: "create", kind: .native { args in
                    try self.invokeClass(cls, args: args)
                })
            }
            throw AnyLangError.runtimeError("Class '\(cls.name)' has no member '\(member)'")
        }

        if let module = target as? ModuleObject {
            guard let value = module.exports[member] else {
                throw AnyLangError.runtimeError(
                    "Module '\(module.name)' has no attribute '\(member)'"
                )
            }
            return value
        }

        guard let instance = target as? StructInstance else {
            throw AnyLangError.runtimeError("'\(target.typeName)' object has no attribute '\(member)'")
        }

        if let fieldValue = instance.fields[member] {
            if let owner = instance.classObject.declaringClassForField(member),
               let level = owner.declaredFieldAccess[member] {
                try ensureAccess(level, owner: owner, member: member)
            }
            return fieldValue
        }

        if let methods = instance.classObject.resolveMethods(named: member) {
            let visible = methods.filter { method in
                guard let owner = method.ownerClass else { return true }
                return canAccess(method.access, owner: owner)
            }
            guard !visible.isEmpty else {
                throw AnyLangError.runtimeError("No accessible overload of '\(instance.classObject.name).\(member)'")
            }
            let isInstanceMethod = visible.first?.isInstanceMethod ?? false
            if visible.contains(where: { $0.isInstanceMethod != isInstanceMethod }) {
                throw AnyLangError.runtimeError("Method overloads for '\(member)' mix static and instance receivers")
            }
            return FunctionGroupObject(overloads: visible, receiver: isInstanceMethod ? instance : nil)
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

        guard let methods = cls.resolveMethods(named: member) else {
            throw AnyLangError.runtimeError("Class '\(cls.name)' has no member '\(member)'")
        }
        let visible = methods.filter { method in
            guard let owner = method.ownerClass else { return true }
            return canAccess(method.access, owner: owner)
        }
        guard !visible.isEmpty else {
            throw AnyLangError.runtimeError("No accessible overload of '\(cls.name).\(member)'")
        }
        return FunctionGroupObject(overloads: visible)
    }

    private func invokeProtocol(_ instance: StructInstance, name: String, args: [RuntimeObject]) throws -> RuntimeObject? {
        guard let methods = instance.classObject.resolveMethods(named: name) else { return nil }
        guard methods.allSatisfy(\.isInstanceMethod) else {
            throw AnyLangError.runtimeError("Protocol method '\(name)' must have a receiver")
        }
        return try invokeOverload(methods, args: [instance] + args)
    }

    private func integerIndex(_ value: RuntimeObject, count: Int, context: String) throws -> Int {
        guard let index = value as? IntObject else {
            throw AnyLangError.runtimeError("\(context) index must be int, got '\(value.typeName)'")
        }
        let normalized = index.value < 0 ? count + index.value : index.value
        guard normalized >= 0 && normalized < count else {
            throw AnyLangError.runtimeError("\(context) index out of range: \(index.value)")
        }
        return normalized
    }

    private func getSubscript(target: RuntimeObject, index: RuntimeObject) throws -> RuntimeObject {
        if let instance = target as? StructInstance,
           let result = try invokeProtocol(instance, name: "__getitem__", args: [index]) {
            return result
        }
        if let list = target as? ListObject {
            let i = try integerIndex(index, count: list.elements.count, context: "list")
            return list.elements[i]
        }
        if let string = target as? StringObject {
            let i = try integerIndex(index, count: string.value.count, context: "str")
            return StringObject(String(string.value[string.value.index(string.value.startIndex, offsetBy: i)]))
        }
        throw AnyLangError.runtimeError("'\(target.typeName)' object is not subscriptable")
    }

    private func setSubscript(target: RuntimeObject, index: RuntimeObject, value: RuntimeObject) throws {
        if let instance = target as? StructInstance {
            if try invokeProtocol(instance, name: "__setitem__", args: [index, value]) != nil { return }
            throw AnyLangError.runtimeError("'\(instance.classObject.name)' object does not support item assignment")
        }
        if let list = target as? ListObject {
            let i = try integerIndex(index, count: list.elements.count, context: "list")
            list.elements[i] = value
            return
        }
        throw AnyLangError.runtimeError("'\(target.typeName)' object does not support item assignment")
    }

    private func protocolName(for op: String) -> (String, String?)? {
        switch op {
        case "+": return ("__add__", "__radd__")
        case "-": return ("__sub__", "__rsub__")
        case "*": return ("__mul__", "__rmul__")
        case "/": return ("__truediv__", "__rtruediv__")
        case "==": return ("__eq__", nil)
        case "!=": return ("__ne__", nil)
        case "<": return ("__lt__", nil)
        case "<=": return ("__le__", nil)
        case ">": return ("__gt__", nil)
        case ">=": return ("__ge__", nil)
        default: return nil
        }
    }

    private func inPlaceProtocolName(for op: String) -> String? {
        switch op {
        case "+": return "__iadd__"
        case "-": return "__isub__"
        case "*": return "__imul__"
        case "/": return "__itruediv__"
        default: return nil
        }
    }

    private func assign(target: Expr, value: RuntimeObject) throws {
        switch target {
        case .variable(let name):
            try assignVariable(name, value: value)
        case .memberAccess(let objectExpr, let member):
            let object = try evalExpr(objectExpr)
            guard let instance = object as? StructInstance, instance.fields[member] != nil else {
                throw AnyLangError.runtimeError("Cannot assign missing field '\(member)'")
            }
            if let owner = instance.classObject.declaringClassForField(member),
               let level = owner.declaredFieldAccess[member] {
                try ensureAccess(level, owner: owner, member: member)
            }
            if let expected = instance.classObject.fieldTypes[member] {
                try validateType(value, expected: expected, context: "field '\(instance.classObject.name).\(member)'")
            }
            instance.fields[member] = value
        case .subscriptAccess(let objectExpr, let indexExpr):
            try setSubscript(target: evalExpr(objectExpr), index: evalExpr(indexExpr), value: value)
        default:
            throw AnyLangError.runtimeError("Invalid assignment target")
        }
    }

    private func evalAugmentedAssign(target: Expr, op: String, rightExpr: Expr) throws {
        let current: RuntimeObject
        switch target {
        case .variable(let name):
            current = try getVariable(name)
        case .memberAccess(let objectExpr, let member):
            let object = try evalExpr(objectExpr)
            guard let instance = object as? StructInstance, let value = instance.fields[member] else {
                throw AnyLangError.runtimeError("Cannot read missing field '\(member)' for augmented assignment")
            }
            if let owner = instance.classObject.declaringClassForField(member),
               let level = owner.declaredFieldAccess[member] {
                try ensureAccess(level, owner: owner, member: member)
            }
            current = value
        case .subscriptAccess(let objectExpr, let indexExpr):
            current = try getSubscript(target: evalExpr(objectExpr), index: evalExpr(indexExpr))
        default:
            throw AnyLangError.runtimeError("Invalid augmented assignment target")
        }
        let right = try evalExpr(rightExpr)
        var result: RuntimeObject? = nil
        if let methodName = inPlaceProtocolName(for: op), let instance = current as? StructInstance {
            result = try invokeProtocol(instance, name: methodName, args: [right])
            if result === NoneObject.shared { result = current }
        }
        if result == nil, op == "+", let list = current as? ListObject, let additions = right as? ListObject {
            list.elements.append(contentsOf: additions.elements)
            result = list
        }
        let newValue: RuntimeObject
        if let result = result {
            newValue = result
        } else {
            newValue = try evalBinary(op: op, left: current, right: right)
        }
        try assign(target: target, value: newValue)
    }

    private func overloadedBinary(op: String, left: RuntimeObject, right: RuntimeObject) throws -> RuntimeObject? {
        guard let (methodName, reverseName) = protocolName(for: op) else { return nil }
        if let instance = left as? StructInstance,
           let result = try invokeProtocol(instance, name: methodName, args: [right]) {
            return result
        }
        if op == "!=", let instance = left as? StructInstance,
           let equal = try invokeProtocol(instance, name: "__eq__", args: [right]) {
            guard let bool = equal as? BoolObject else {
                throw AnyLangError.runtimeError("'__eq__' must return bool when used for comparison")
            }
            return BoolObject(!bool.value)
        }
        if let reverseName = reverseName,
           let instance = right as? StructInstance,
           let result = try invokeProtocol(instance, name: reverseName, args: [left]) {
            return result
        }
        return nil
    }

    func evalExpr(_ expr: Expr) throws -> RuntimeObject {
        switch expr {
        case .number(let raw):
            if raw.contains(".") || raw.contains("e") || raw.contains("E") {
                guard let floatVal = Double(raw), floatVal.isFinite else {
                    throw AnyLangError.runtimeError("Invalid float literal: \(raw)")
                }
                return FloatObject(floatVal)
            }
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
            if op == "!" || op == "not" {
                return BoolObject(!val.isTruthy)
            }
            if let instance = val as? StructInstance {
                let protocolName = op == "-" ? "__neg__" : "__pos__"
                if let result = try invokeProtocol(instance, name: protocolName, args: []) {
                    return result
                }
            }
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
            if op == "and" || op == "&&" {
                guard left.isTruthy else { return BoolObject(false) }
                return BoolObject(try evalExpr(rightExpr).isTruthy)
            }
            if op == "or" || op == "||" {
                if left.isTruthy { return BoolObject(true) }
                return BoolObject(try evalExpr(rightExpr).isTruthy)
            }
            let right = try evalExpr(rightExpr)
            return try evalBinary(op: op, left: left, right: right)
        case .fromExpr(let target, let listExpr, let siteId):
            return try evalFrom(target: target, listExpr: listExpr, siteId: siteId)
        case .memberAccess(let targetExpr, let member):
            return try evalMemberAccess(targetExpr: targetExpr, member: member)
        case .subscriptAccess(let targetExpr, let indexExpr):
            return try getSubscript(target: evalExpr(targetExpr), index: evalExpr(indexExpr))
        case .staticAccess(let targetExpr, let member):
            return try evalStaticAccess(targetExpr: targetExpr, member: member)
        case .call(let calleeExpr, let args):
            return try evalCall(calleeExpr: calleeExpr, argExprs: args)
        case .structLiteral(let typeExpr, let fieldExprs):
            guard let cls = try evalExpr(typeExpr) as? ClassObject, !cls.isInterface else {
                throw AnyLangError.runtimeError("Named struct literal requires a struct type")
            }
            guard let instance = try invokeClass(cls, args: [], runInitializer: false) as? StructInstance else {
                throw AnyLangError.runtimeError("Named struct literal requires a user-defined struct type")
            }
            for (name, valueExpr) in fieldExprs {
                guard instance.fields[name] != nil else {
                    throw AnyLangError.runtimeError("Struct '\(cls.name)' has no field '\(name)'")
                }
                if let owner = cls.declaringClassForField(name),
                   let level = owner.declaredFieldAccess[name] {
                    try ensureAccess(level, owner: owner, member: name)
                }
                let value = try evalExpr(valueExpr)
                if let expected = cls.fieldTypes[name] {
                    try validateType(value, expected: expected, context: "field '\(cls.name).\(name)'")
                }
                instance.fields[name] = value
            }
            return instance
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
        if let overloaded = try overloadedBinary(op: op, left: left, right: right) {
            return overloaded
        }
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
            switch ctrl {
            case .normal: continue
            case .returned, .breakLoop, .continueLoop: return ctrl
            }
        }
        return .normal
    }

    func evalLine(_ stmt: Stmt) throws -> EvalControl {
        switch stmt {
        case .letStmt(let name, let typeExpr, let expr):
            guard variables[name] == nil else {
                throw AnyLangError.runtimeError("Variable '\(name)' is already defined in this scope")
            }
            let value = try evalExpr(expr)
            if let typeExpr = typeExpr {
                let expectedClass = try resolveType(typeExpr, in: self)
                try validateType(value, expected: expectedClass, context: "variable '\(name)'")
                variableTypes[name] = expectedClass
            } else {
                variableTypes.removeValue(forKey: name)
            }
            variables[name] = value
            exportModule?.exports[name] = value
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
            if let owner = instance.classObject.declaringClassForField(member),
               let level = owner.declaredFieldAccess[member] {
                try ensureAccess(level, owner: owner, member: member)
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

        case .subscriptAssign(let objectExpr, let indexExpr, let valueExpr):
            let target = try evalExpr(objectExpr)
            let index = try evalExpr(indexExpr)
            let value = try evalExpr(valueExpr)
            try setSubscript(target: target, index: index, value: value)
            return .normal

        case .augmentedAssign(let target, let op, let valueExpr):
            try evalAugmentedAssign(target: target, op: op, rightExpr: valueExpr)
            return .normal

        case .interfaceDecl(let name, let methods):
            guard variables[name] == nil else {
                throw AnyLangError.runtimeError("Type '\(name)' is already defined in this scope")
            }
            let interface = ClassObject(
                name: name,
                interfaceMethods: methods,
                isInterface: true,
                defEnv: self
            )
            variables[name] = interface
            exportModule?.exports[name] = interface
            return .normal

        case .structDecl(let name, let parentName, let interfaceNames, let fields):
            guard variables[name] == nil else {
                throw AnyLangError.runtimeError("Type '\(name)' is already defined in this scope")
            }
            let parentClass: ClassObject?
            if let parentName = parentName {
                guard let parent = try getVariable(parentName) as? ClassObject, !parent.isInterface else {
                    throw AnyLangError.runtimeError("Parent '\(parentName)' must be a struct")
                }
                parentClass = parent
            } else {
                parentClass = nil
            }

            if let parentClass = parentClass {
                let inheritedNames = Set(parentClass.fieldDecls.map(\.name))
                if let duplicate = fields.first(where: { inheritedNames.contains($0.name) }) {
                    throw AnyLangError.runtimeError("Field '\(duplicate.name)' redeclares an inherited field in '\(name)'")
                }
            }

            var interfaces: [ClassObject] = []
            for interfaceName in interfaceNames {
                guard let interface = try getVariable(interfaceName) as? ClassObject, interface.isInterface else {
                    throw AnyLangError.runtimeError("'\(interfaceName)' is not an interface")
                }
                interfaces.append(interface)
            }

            var fieldTypes: [String: ClassObject] = [:]
            var fieldAccess: [String: AccessLevel] = [:]
            for field in fields {
                if let typeExpr = field.typeExpr {
                    fieldTypes[field.name] = try resolveType(typeExpr, in: self)
                }
                fieldAccess[field.name] = field.access
            }
            let cls = ClassObject(
                name: name,
                fieldDecls: fields,
                fieldTypes: fieldTypes,
                fieldAccess: fieldAccess,
                parentClass: parentClass,
                interfaces: interfaces,
                defEnv: self
            )
            variables[name] = cls
            exportModule?.exports[name] = cls
            return .normal

        case .importStmt(let moduleName, let alias):
            let moduleObj = try loadModule(named: moduleName)
            let bindingName = alias ?? moduleName
            guard variables[bindingName] == nil else {
                throw AnyLangError.runtimeError("Name '\(bindingName)' is already defined in this scope")
            }
            variables[bindingName] = moduleObj
            exportModule?.exports[bindingName] = moduleObj
            return .normal

        case .funcDecl(let owner, let name, let params, let body, let isVirtual, let isOverride, let hasReceiver, let access):
            let fnObj = FunctionObject(
                name: name,
                kind: .user(params: params, body: body, env: self),
                hasExplicitReceiver: hasReceiver,
                isVirtual: isVirtual,
                access: access
            )
            if let owner = owner {
                guard let cls = try getVariable(owner) as? ClassObject, !cls.isInterface else {
                    throw AnyLangError.runtimeError("'\(owner)' is not a struct")
                }
                fnObj.ownerClass = cls
                if name == "init" && !hasReceiver {
                    throw AnyLangError.runtimeError("Constructor 'init' must take self as its first parameter")
                }
                let inherited = cls.parentClass?.resolveMethods(named: name) ?? []
                let matchingInherited = try inherited.filter { try signaturesMatch(fnObj, $0) }
                if isOverride {
                    guard let overridden = matchingInherited.first(where: \.isVirtual) else {
                        throw AnyLangError.runtimeError("'\(name)' does not override a virtual parent method")
                    }
                    var group = cls.methods[name] ?? inherited
                    if let index = group.firstIndex(where: { $0 === overridden }) { group.remove(at: index) }
                    cls.methods[name] = group
                } else if !matchingInherited.isEmpty {
                    throw AnyLangError.runtimeError("Method '\(name)' must use 'override' to replace a parent method")
                }

                var group = cls.methods[name] ?? inherited
                if group.contains(where: { $0.isInstanceMethod != fnObj.isInstanceMethod }) {
                    throw AnyLangError.runtimeError("Overloads for '\(name)' must agree on instance or static dispatch")
                }
                for existing in group where existing !== fnObj {
                    if try signaturesMatch(fnObj, existing) {
                        throw AnyLangError.runtimeError("Duplicate method signature '\(name)'")
                    }
                }
                group.append(fnObj)
                cls.methods[name] = group
                return .normal
            }
            guard !isVirtual && !isOverride && !hasReceiver else {
                throw AnyLangError.runtimeError("Method modifiers and receivers require a Class::name declaration")
            }
            guard access == .public else {
                throw AnyLangError.runtimeError("Access modifiers on functions require a Class::name declaration")
            }
            if variables[name] == nil {
                // First declaration reserves the name as a function overload set.
            } else if !(variables[name] is FunctionObject) && !(variables[name] is FunctionGroupObject) {
                throw AnyLangError.runtimeError("'\(name)' is already defined and is not a function")
            }
            var overloads: [FunctionObject] = []
            if let existing = variables[name] as? FunctionObject {
                overloads = [existing]
            } else if let group = variables[name] as? FunctionGroupObject, group.receiver == nil {
                overloads = group.overloads
            } else if variables[name] != nil {
                throw AnyLangError.runtimeError("'\(name)' is already defined and is not a function")
            }
            for existing in overloads {
                if try signaturesMatch(fnObj, existing, ignoreReceivers: false) {
                    throw AnyLangError.runtimeError("Duplicate function signature '\(name)'")
                }
            }
            overloads.append(fnObj)
            let binding: RuntimeObject = overloads.count == 1
                ? overloads[0]
                : FunctionGroupObject(overloads: overloads)
            variables[name] = binding
            exportModule?.exports[name] = binding
            return .normal

        case .returnStmt(let expr):
            var value: RuntimeObject = NoneObject.shared
            if let expr = expr {
                value = try evalExpr(expr)
            }
            return .returned(value)

        case .breakStmt:
            return .breakLoop

        case .continueStmt:
            return .continueLoop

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
                switch ctrl {
                case .returned:
                    return ctrl
                case .breakLoop:
                    return .normal
                case .continueLoop, .normal:
                    continue
                }
            }
            return .normal

        case .exprStmt(let expr):
            _ = try evalExpr(expr)
            return .normal
        }
    }

    func evalProgram(_ astList: [Stmt]) throws {
        switch try evalStatements(astList) {
        case .returned:
            throw AnyLangError.runtimeError("'return' outside function")
        case .breakLoop:
            throw AnyLangError.runtimeError("'break' outside loop")
        case .continueLoop:
            throw AnyLangError.runtimeError("'continue' outside loop")
        case .normal:
            break
        }
    }
}
