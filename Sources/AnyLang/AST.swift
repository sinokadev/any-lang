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

indirect enum Expr: CustomStringConvertible {
    case number(String)
    case string(String)
    case bool(Bool)
    case list([Expr])
    case variable(String)
    case unary(op: String, operand: Expr)
    case binary(op: String, left: Expr, right: Expr)
    case fromExpr(target: String, list: Expr, id: Int)
    case call(name: String, args: [Expr])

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
        case .call(let name, let args):
            return "Call(\(name), \(args))"
        }
    }
}

enum Stmt: CustomStringConvertible {
    case letStmt(name: String, expr: Expr)
    case assign(target: String, value: Expr)
    case funcDecl(name: String, params: [String], body: [Stmt])
    case returnStmt(expr: Expr?)
    case ifStmt(condition: Expr, thenBody: [Stmt], elseBody: [Stmt]?)
    case forStmt(condition: Expr, body: [Stmt])
    case exprStmt(Expr)

    var description: String {
        switch self {
        case .letStmt(let name, let expr):
            return "Let(\(name) = \(expr))"
        case .assign(let target, let value):
            return "Assign(\(target) = \(value))"
        case .funcDecl(let name, let params, let body):
            return "Func(\(name)(\(params.joined(separator: ", "))) \(body))"
        case .returnStmt(let expr):
            if let expr = expr {
                return "Return(\(expr))"
            }
            return "Return()"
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
