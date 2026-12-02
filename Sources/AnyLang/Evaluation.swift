import Foundation

final class ListObject: CustomStringConvertible {
    var elements: [Value]

    init(_ elements: [Value] = []) {
        self.elements = elements
    }

    var description: String {
        "[\(elements.map { $0.description }.joined(separator: ", "))]"
    }
}

enum Value: CustomStringConvertible {
    case int(Int)
    case float(Double)
    case string(String)
    case bool(Bool)
    case list(ListObject)
    case none

    var description: String {
        switch self {
        case .int(let v):
            return "\(v)"
        case .float(let v):
            return "\(v)"
        case .string(let v):
            return v
        case .bool(let v):
            return v ? "true" : "false"
        case .list(let listObj):
            return listObj.description
        case .none:
            return "None"
        }
    }

    var typeName: String {
        switch self {
        case .int: return "int"
        case .float: return "float"
        case .string: return "str"
        case .bool: return "bool"
        case .list: return "list"
        case .none: return "none"
        }
    }

    var isTruthy: Bool {
        switch self {
        case .bool(let b): return b
        case .int(let i): return i != 0
        case .float(let d): return d != 0.0
        case .string(let s): return !s.isEmpty
        case .list(let listObj): return !listObj.elements.isEmpty
        case .none: return false
        }
    }

    var asDouble: Double? {
        switch self {
        case .int(let i): return Double(i)
        case .float(let d): return d
        default: return nil
        }
    }
}

enum StoredFunction {
    case native(([Value]) throws -> Value)
    case user(name: String, params: [String], body: [Stmt], env: Environment)
}

enum EvalControl {
    case normal
    case returned(Value)
}

final class Environment {
    var variables: [String: Value] = [:]
    var funcs: [String: StoredFunction] = [:]
    let parent: Environment?
    private var fromCounters: [ObjectIdentifier: Int] = [:]
    private var inlineFromLists: [Int: ListObject] = [:]

    private var rootEnv: Environment {
        parent?.rootEnv ?? self
    }

    init(parent: Environment? = nil) {
        self.parent = parent
    }

    func getVariable(_ name: String) throws -> Value {
        if let value = variables[name] {
            return value
        }
        if let parent = parent {
            return try parent.getVariable(name)
        }
        throw AnyLangError.runtimeError("Undefined variable: \(name)")
    }

    func getFunction(_ name: String) throws -> StoredFunction {
        if let fn = funcs[name] {
            return fn
        }
        if let parent = parent {
            return try parent.getFunction(name)
        }
        throw AnyLangError.runtimeError("Undefined function: \(name)")
    }

    private func assignVariable(_ name: String, value: Value) throws {
        if variables[name] != nil {
            variables[name] = value
        } else if let parent = parent {
            try parent.assignVariable(name, value: value)
        } else {
            throw AnyLangError.runtimeError("Cannot assign to undefined variable '\(name)'")
        }
    }

    private func hasVariable(_ name: String) -> Bool {
        if variables[name] != nil {
            return true
        }
        return parent?.hasVariable(name) ?? false
    }

    private func bindFromVariable(_ name: String, value: Value) throws {
        if hasVariable(name) {
            try assignVariable(name, value: value)
        } else {
            variables[name] = value
        }
    }

    private func evalFrom(target: String, listExpr: Expr, siteId: Int) throws -> Value {
        let listObj: ListObject
        let isInlineLiteral: Bool

        if case .list = listExpr {
            isInlineLiteral = true
            if let cached = inlineFromLists[siteId] {
                listObj = cached
            } else {
                guard case .list(let created) = try evalExpr(listExpr) else {
                    throw AnyLangError.runtimeError("Expected list value")
                }
                inlineFromLists[siteId] = created
                listObj = created
            }
        } else {
            isInlineLiteral = false
            let rhsValue = try evalExpr(listExpr)
            guard case .list(let evaluated) = rhsValue else {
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
            return .bool(true)
        } else {
            rootEnv.fromCounters[listId] = 0
            if isInlineLiteral {
                inlineFromLists.removeValue(forKey: siteId)
            }
            return .bool(false)
        }
    }

    func evalCall(name: String, argExprs: [Expr]) throws -> Value {
        let args = try argExprs.map { try evalExpr($0) }
        let fn = try getFunction(name)

        switch fn {
        case .native(let nativeFn):
            return try nativeFn(args)
        case .user(let funcName, let params, let body, let defEnv):
            guard args.count == params.count else {
                throw AnyLangError.runtimeError(
                    "Function '\(funcName)' expected \(params.count) argument(s), got \(args.count)"
                )
            }

            let localEnv = Environment(parent: defEnv)
            for (param, arg) in zip(params, args) {
                localEnv.variables[param] = arg
            }

            if case .returned(let value) = try localEnv.evalStatements(body) {
                return value
            }
            return .none
        }
    }

    func evalExpr(_ expr: Expr) throws -> Value {
        switch expr {
        case .number(let raw):
            guard let intVal = Int(raw) else {
                throw AnyLangError.runtimeError("Invalid integer literal: \(raw)")
            }
            return .int(intVal)
        case .string(let value):
            return .string(value)
        case .bool(let value):
            return .bool(value)
        case .list(let elementExprs):
            let evaluated = try elementExprs.map { try evalExpr($0) }
            return .list(ListObject(evaluated))
        case .variable(let name):
            if keywords.contains(name) {
                throw AnyLangError.runtimeError("Invalid variable name '\(name)': reserved keyword")
            }
            return try getVariable(name)
        case .unary(let op, let operand):
            let val = try evalExpr(operand)
            switch val {
            case .int(let i):
                if op == "+" { return .int(i) }
                if op == "-" { return .int(-i) }
            case .float(let d):
                if op == "+" { return .float(d) }
                if op == "-" { return .float(-d) }
            default:
                throw AnyLangError.runtimeError("Unsupported operand type for unary '\(op)': \(val.typeName)")
            }
            throw AnyLangError.runtimeError("Unknown unary operator: \(op)")
        case .binary(let op, let leftExpr, let rightExpr):
            let left = try evalExpr(leftExpr)
            let right = try evalExpr(rightExpr)
            return try evalBinary(op: op, left: left, right: right)
        case .fromExpr(let target, let listExpr, let siteId):
            return try evalFrom(target: target, listExpr: listExpr, siteId: siteId)
        case .call(let name, let args):
            return try evalCall(name: name, argExprs: args)
        }
    }

    private func valuesEqual(_ left: Value, _ right: Value) -> Bool {
        switch (left, right) {
        case (.bool(let a), .bool(let b)):
            return a == b
        case (.bool, _), (_, .bool):
            return false
        case (.int(let a), .int(let b)):
            return a == b
        case (.int(let a), .float(let b)):
            return Double(a) == b
        case (.float(let a), .int(let b)):
            return a == Double(b)
        case (.float(let a), .float(let b)):
            return a == b
        case (.string(let a), .string(let b)):
            return a == b
        case (.list(let a), .list(let b)):
            guard a.elements.count == b.elements.count else { return false }
            return zip(a.elements, b.elements).allSatisfy { valuesEqual($0, $1) }
        case (.none, .none):
            return true
        default:
            return false
        }
    }

    private func evalBinary(op: String, left: Value, right: Value) throws -> Value {
        if op == "==" {
            return .bool(valuesEqual(left, right))
        }
        if op == "!=" {
            return .bool(!valuesEqual(left, right))
        }

        if op == "+" {
            switch (left, right) {
            case (.int(let a), .int(let b)):
                return .int(a + b)
            case (.string(let a), .string(let b)):
                return .string(a + b)
            default:
                if let a = left.asDouble, let b = right.asDouble {
                    return .float(a + b)
                }
            }
        } else if op == "-" || op == "*" || op == "/" {
            if case (.int(let a), .int(let b)) = (left, right) {
                switch op {
                case "-": return .int(a - b)
                case "*": return .int(a * b)
                case "/":
                    guard b != 0 else { throw AnyLangError.runtimeError("Division by zero") }
                    return .float(Double(a) / Double(b))
                default: break
                }
            } else if let a = left.asDouble, let b = right.asDouble {
                switch op {
                case "-": return .float(a - b)
                case "*": return .float(a * b)
                case "/":
                    guard b != 0.0 else { throw AnyLangError.runtimeError("Division by zero") }
                    return .float(a / b)
                default: break
                }
            }
        } else if op == "<" || op == ">" || op == "<=" || op == ">=" {
            if let a = left.asDouble, let b = right.asDouble {
                switch op {
                case "<": return .bool(a < b)
                case ">": return .bool(a > b)
                case "<=": return .bool(a <= b)
                case ">=": return .bool(a >= b)
                default: break
                }
            } else if case (.string(let a), .string(let b)) = (left, right) {
                switch op {
                case "<": return .bool(a < b)
                case ">": return .bool(a > b)
                case "<=": return .bool(a <= b)
                case ">=": return .bool(a >= b)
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
        case .letStmt(let name, let expr):
            variables[name] = try evalExpr(expr)
            return .normal

        case .assign(let target, let valueExpr):
            let val = try evalExpr(valueExpr)
            try assignVariable(target, value: val)
            return .normal

        case .funcDecl(let name, let params, let body):
            funcs[name] = .user(name: name, params: params, body: body, env: self)
            return .normal

        case .returnStmt(let expr):
            var value: Value = .none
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
