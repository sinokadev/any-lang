import Foundation

enum Precedence: Int, Comparable {
    case lowest = 1
    case equals = 2      // ==, !=
    case lessGreater = 3 // <, >, <=, >=
    case fromOp = 4      // from
    case sum = 5         // +, -
    case product = 6     // *, /
    case prefix = 7

    static func < (lhs: Precedence, rhs: Precedence) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

final class Parser {
    private enum LineResult {
        case statement(Stmt)
        case blockEnd
        case eof
    }

    private let lexer: Lexer
    private var nowToken: Token = Token(.eof, nil)
    private var nextToken: Token = Token(.eof, nil)
    private var nextFromSiteId: Int = 0

    init(lexer: Lexer) throws {
        self.lexer = lexer
        try getNextToken()
        try getNextToken()
    }

    private func getNextToken() throws {
        nowToken = nextToken
        nextToken = try lexer.returnToken()
    }

    private func isKeyword() -> Bool {
        guard nowToken.type == .liter, let val = nowToken.value else {
            return false
        }
        return keywords.contains(val)
    }

    private func skipNewlines() throws {
        while nowToken.type == .newline {
            try getNextToken()
        }
    }

    private func currentPrecedence() -> Precedence {
        switch nowToken.type {
        case .eq, .neq:
            return .equals
        case .lt, .gt, .lte, .gte:
            return .lessGreater
        case .liter where nowToken.value == "from":
            return .fromOp
        case .plus, .minus:
            return .sum
        case .star, .slash:
            return .product
        default:
            return .lowest
        }
    }

    private func parseLet() throws -> Stmt {
        // 변수 이름
        try getNextToken()
        guard nowToken.type == .liter, let name = nowToken.value else {
            throw AnyLangError.syntaxError("Unexpected token \(nowToken.type.rawValue)")
        }
        if isKeyword() {
            throw AnyLangError.syntaxError("Invalid variable name: keyword is not allowed.")
        }

        // ASSIGN 확인
        try getNextToken()
        guard nowToken.type == .assign else {
            throw AnyLangError.syntaxError("Expected '=' after variable name")
        }

        // 표현식
        try getNextToken()
        let expression = try parseExpression()
        return .letStmt(name: name, expr: expression)
    }

    private func parseCommaSeparatedExprs(
        closing: TokenType,
        closingSymbol: String,
        context: String
    ) throws -> [Expr] {
        var items: [Expr] = []
        try skipNewlines()

        if nowToken.type != closing {
            while true {
                if nowToken.type == .eof {
                    throw AnyLangError.syntaxError("Expected '\(closingSymbol)' in \(context), got EOF")
                }

                items.append(try parseExpression())
                try skipNewlines()

                if nowToken.type == .comma {
                    try getNextToken()
                    try skipNewlines()
                    continue
                } else if nowToken.type == closing {
                    break
                } else {
                    throw AnyLangError.syntaxError(
                        "Expected ',' or '\(closingSymbol)' in \(context), got \(nowToken.type.rawValue)"
                    )
                }
            }
        }

        try getNextToken()
        return items
    }

    private func parseCall(functionName: String) throws -> Expr {
        try getNextToken() // '(' 소비
        let args = try parseCommaSeparatedExprs(
            closing: .rparen,
            closingSymbol: ")",
            context: "function call"
        )
        return .call(name: functionName, args: args)
    }

    private func parseList() throws -> Expr {
        try getNextToken() // '[' 소비
        let elements = try parseCommaSeparatedExprs(
            closing: .rbracket,
            closingSymbol: "]",
            context: "list literal"
        )
        return .list(elements)
    }

    private func parseExpression(precedence: Precedence = .lowest) throws -> Expr {
        let token = nowToken
        var left: Expr

        switch token.type {
        case .number:
            try getNextToken()
            left = .number(token.value ?? "0")
        case .liter:
            let val = token.value ?? ""
            if val == "true" {
                try getNextToken()
                left = .bool(true)
            } else if val == "false" {
                try getNextToken()
                left = .bool(false)
            } else if keywords.contains(val) {
                throw AnyLangError.syntaxError("Unexpected keyword '\(val)'")
            } else {
                try getNextToken()
                if nowToken.type == .lparen {
                    left = try parseCall(functionName: val)
                } else {
                    left = .variable(val)
                }
            }
        case .str:
            try getNextToken()
            left = .string(token.value ?? "")
        case .lbracket:
            left = try parseList()
        case .lparen:
            try getNextToken()
            left = try parseExpression()
            guard nowToken.type == .rparen else {
                throw AnyLangError.syntaxError("Expected ')', got \(nowToken.type.rawValue)")
            }
            try getNextToken()
        case .plus, .minus:
            try getNextToken()
            let operand = try parseExpression(precedence: .prefix)
            left = .unary(op: token.value ?? "", operand: operand)
        default:
            throw AnyLangError.syntaxError("Unexpected token \(token.type.rawValue)")
        }

        while precedence < currentPrecedence() {
            let opToken = nowToken
            let opPrec = currentPrecedence()

            if opToken.type == .liter && opToken.value == "from" {
                guard case .variable(let targetName) = left else {
                    throw AnyLangError.syntaxError("Left operand of 'from' must be a variable")
                }
                try getNextToken()
                let listExpr = try parseExpression(precedence: opPrec)
                nextFromSiteId += 1
                left = .fromExpr(target: targetName, list: listExpr, id: nextFromSiteId)
            } else {
                try getNextToken()
                let right = try parseExpression(precedence: opPrec)
                left = .binary(op: opToken.value ?? "", left: left, right: right)
            }
        }

        return left
    }

    private func parseFunc() throws -> Stmt {
        try getNextToken()

        guard nowToken.type == .liter, let funcName = nowToken.value else {
            throw AnyLangError.syntaxError("Expected function name")
        }
        if isKeyword() {
            throw AnyLangError.syntaxError("Invalid function name: keyword is not allowed.")
        }

        var params: [String] = []

        try getNextToken()
        guard nowToken.type == .lparen else {
            throw AnyLangError.syntaxError("Unexpected token \(nowToken.type.rawValue)")
        }

        try getNextToken() // RPAREN or LITER

        if nowToken.type != .rparen {
            while true {
                guard nowToken.type == .liter, let paramName = nowToken.value else {
                    throw AnyLangError.syntaxError("Unexpected token \(nowToken.type.rawValue)")
                }
                if isKeyword() {
                    throw AnyLangError.syntaxError("Invalid parameter name: keyword is not allowed.")
                }

                params.append(paramName)
                try getNextToken()

                if nowToken.type == .comma {
                    try getNextToken()
                    continue
                } else if nowToken.type == .rparen {
                    break
                } else {
                    throw AnyLangError.syntaxError("Expected ',' or ')'")
                }
            }
        }

        try getNextToken() // RPAREN 소비

        guard nowToken.type == .lbrace else {
            throw AnyLangError.syntaxError("Unexpected token \(nowToken.type.rawValue)")
        }

        let body = try parseBlock()
        return .funcDecl(name: funcName, params: params, body: body)
    }

    private func parseReturn() throws -> Stmt {
        try getNextToken()

        if nowToken.type == .newline || nowToken.type == .rbrace || nowToken.type == .eof {
            return .returnStmt(expr: nil)
        }

        let expr = try parseExpression()
        return .returnStmt(expr: expr)
    }

    private func parseIf() throws -> Stmt {
        try getNextToken() // if 소비
        let condition = try parseExpression()

        let thenBody: [Stmt]
        if nowToken.type == .lbrace {
            thenBody = try parseBlock()
        } else {
            guard case .statement(let stmt) = try parseLine() else {
                throw AnyLangError.syntaxError("Expected statement in if body")
            }
            thenBody = [stmt]
        }

        var elseBody: [Stmt]? = nil
        try skipNewlines()

        if nowToken.type == .liter && nowToken.value == "else" {
            try getNextToken()
            try skipNewlines()

            if nowToken.type == .lbrace {
                elseBody = try parseBlock()
            } else {
                guard case .statement(let stmt) = try parseLine() else {
                    throw AnyLangError.syntaxError("Expected statement in else body")
                }
                elseBody = [stmt]
            }
        }

        return .ifStmt(condition: condition, thenBody: thenBody, elseBody: elseBody)
    }

    private func parseFor() throws -> Stmt {
        try getNextToken() // for 키워드 소비
        let condition = try parseExpression()

        guard nowToken.type == .lbrace else {
            throw AnyLangError.syntaxError("Expected '{' after for condition, got \(nowToken.type.rawValue)")
        }

        let body = try parseBlock()
        return .forStmt(condition: condition, body: body)
    }

    private func parseBlock() throws -> [Stmt] {
        var body: [Stmt] = []

        guard nowToken.type == .lbrace else {
            throw AnyLangError.syntaxError("Expected '{', got \(nowToken.type.rawValue)")
        }

        try getNextToken() // '{' 소비

        while true {
            switch try parseLine() {
            case .blockEnd:
                try getNextToken() // '}' 소비
                return body
            case .eof:
                throw AnyLangError.syntaxError("Expected '}', got EOF")
            case .statement(let stmt):
                body.append(stmt)
            }
        }
    }

    private func parseLine() throws -> LineResult {
        try skipNewlines()

        if nowToken.type == .eof {
            return .eof
        }
        if nowToken.type == .rbrace {
            return .blockEnd
        }

        if nowToken.type == .liter, let val = nowToken.value {
            switch val {
            case "let":
                return .statement(try parseLet())
            case "func":
                return .statement(try parseFunc())
            case "return":
                return .statement(try parseReturn())
            case "if":
                return .statement(try parseIf())
            case "for":
                return .statement(try parseFor())
            default:
                break
            }

            if nextToken.type == .assign {
                if isKeyword() {
                    throw AnyLangError.syntaxError("Invalid variable name '\(val)': keyword is not allowed.")
                }
                try getNextToken() // '=' 토큰 소비
                try getNextToken() // '=' 다음 표현식 시작
                let valueExpr = try parseExpression()
                return .statement(.assign(target: val, value: valueExpr))
            }
        }

        return .statement(.exprStmt(try parseExpression()))
    }

    func parseProgram() throws -> [Stmt] {
        var nodes: [Stmt] = []
        while true {
            switch try parseLine() {
            case .eof:
                return nodes
            case .blockEnd:
                throw AnyLangError.syntaxError("Unexpected '}'")
            case .statement(let stmt):
                nodes.append(stmt)
            }
        }
    }
}
