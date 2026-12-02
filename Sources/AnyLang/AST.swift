import Foundation

enum AnyLangError: Error, CustomStringConvertible {
    case syntaxError(String)
    case runtimeError(String)

    var description: String {
        switch self {
        case .syntaxError(let message):
            return "SyntaxError: \(message)"
        case .runtimeError(let message):
            return "RuntimeError: \(message)"
        }
    }
}

struct FuncParam: CustomStringConvertible {
    let name: String
    let typeExpr: Expr?

    var description: String {
        if let typeExpr = typeExpr {
            return "\(name): \(typeExpr)"
        }
        return name
    }
}

struct StructFieldDecl: CustomStringConvertible {
    let name: String
    let typeExpr: Expr?
    let defaultExpr: Expr?

    var description: String {
        if let typeExpr = typeExpr {
            return "\(name): \(typeExpr)\(defaultExpr.map { " = \($0)" } ?? "")"
        }
        return "\(name)\(defaultExpr.map { " = \($0)" } ?? "")"
    }
}

indirect enum Expr: CustomStringConvertible {
    case number(String)
    case string(String)
    case bool(Bool)
    case list([Expr])
    case variable(String)
    case unary(op: String, operand: Expr)
    case binary(op: String, left: Expr, right: Expr)
    case fromExpr(target: String, list: Expr, id: Int)
    case memberAccess(target: Expr, member: String)
    case subscriptAccess(target: Expr, index: Expr)
    case staticAccess(target: Expr, member: String)
    case call(callee: Expr, args: [Expr])

    var description: String {
        switch self {
        case .number(let v):
            return "Number(\(v))"
        case .string(let v):
            return "String(\(String(reflecting: v)))"
        case .bool(let v):
            return "Bool(\(v))"
        case .list(let elements):
            return "List(\(elements))"
        case .variable(let name):
            return "Var(\(name))"
        case .unary(let op, let operand):
            return "Unary(\(op), \(operand))"
        case .binary(let op, let left, let right):
            return "Binary(\(left) \(op) \(right))"
        case .fromExpr(let target, let list, _):
            return "From(\(target) from \(list))"
        case .memberAccess(let target, let member):
            return "Member(\(target).\(member))"
        case .subscriptAccess(let target, let index):
            return "Subscript(\(target)[\(index)])"
        case .staticAccess(let target, let member):
            return "Static(\(target)::\(member))"
        case .call(let callee, let args):
            return "Call(\(callee), \(args))"
        }
    }
}

enum Stmt: CustomStringConvertible {
    case letStmt(name: String, typeExpr: Expr?, expr: Expr)
    case assign(target: String, value: Expr)
    case memberAssign(object: Expr, member: String, value: Expr)
    case subscriptAssign(object: Expr, index: Expr, value: Expr)
    case augmentedAssign(target: Expr, op: String, value: Expr)
    case structDecl(name: String, fields: [StructFieldDecl])
    case funcDecl(owner: String?, name: String, params: [FuncParam], body: [Stmt], hasReceiver: Bool)
    case importStmt(moduleName: String, alias: String?)
    case returnStmt(expr: Expr?)
    case breakStmt
    case continueStmt
    case ifStmt(condition: Expr, thenBody: [Stmt], elseBody: [Stmt]?)
    case forStmt(condition: Expr, body: [Stmt])
    case exprStmt(Expr)

    var description: String {
        switch self {
        case .letStmt(let name, let typeExpr, let expr):
            if let typeExpr = typeExpr {
                return "Let(\(name): \(typeExpr) = \(expr))"
            }
            return "Let(\(name) = \(expr))"
        case .assign(let target, let value):
            return "Assign(\(target) = \(value))"
        case .memberAssign(let object, let member, let value):
            return "MemberAssign(\(object).\(member) = \(value))"
        case .subscriptAssign(let object, let index, let value):
            return "SubscriptAssign(\(object)[\(index)] = \(value))"
        case .augmentedAssign(let target, let op, let value):
            return "AugmentedAssign(\(target) \(op)= \(value))"
        case .structDecl(let name, let fields):
            return "Struct(\(name) \(fields))"
        case .funcDecl(let owner, let name, let params, let body, _):
            let fullName = owner.map { "\($0)::\(name)" } ?? name
            return "Func(\(fullName)(\(params.map { $0.description }.joined(separator: ", "))) \(body))"
        case .importStmt(let moduleName, let alias):
            if let alias = alias {
                return "Import(\(moduleName) as \(alias))"
            }
            return "Import(\(moduleName))"
        case .returnStmt(let expr):
            if let expr = expr {
                return "Return(\(expr))"
            }
            return "Return()"
        case .breakStmt:
            return "Break"
        case .continueStmt:
            return "Continue"
        case .ifStmt(let cond, let thenBody, let elseBody):
            if let elseBody = elseBody {
                return "If(\(cond), then: \(thenBody), else: \(elseBody))"
            }
            return "If(\(cond), then: \(thenBody))"
        case .forStmt(let cond, let body):
            return "For(\(cond), \(body))"
        case .exprStmt(let expr):
            return "\(expr)"
        }
    }
}
