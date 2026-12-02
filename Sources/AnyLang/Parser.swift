import Foundation

enum Precedence: Int, Comparable {
    case lowest = 1
    case logicalOr = 2
    case logicalAnd = 3
    case logicalNot = 4
    case equals = 5      // ==, !=
    case lessGreater = 6 // <, >, <=, >=
    case fromOp = 7      // from
    case sum = 8         // +, -
    case product = 9     // *, /
    case prefix = 10     // -x, +x, !x
    case call = 11       // x(), x.y, x::y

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
        case .logicalOr:
            return .logicalOr
        case .logicalAnd:
            return .logicalAnd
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
        case .lparen, .dot, .doubleColon, .lbracket, .lbrace:
            return .call
        default:
            return .lowest
        }
    }

    private func parseIdentifier(role: String) throws -> String {
        guard nowToken.type == .liter, let name = nowToken.value else {
            throw AnyLangError.syntaxError("Expected \(role), got \(nowToken.type.rawValue)")
        }
        if isKeyword() {
            throw AnyLangError.syntaxError("Invalid \(role) '\(name)': keyword is not allowed.")
        }
        return name
    }

    private func parseTypeAnnotation() throws -> Expr {
        if nowToken.type == .liter && nowToken.value == "func" {
            try getNextToken()
            return .variable("func")
        }
        return try parseExpression()
    }

    private func parseLetParts() throws -> (name: String, typeExpr: Expr?, expr: Expr) {
        try getNextToken() // 'let' 소비
        let name = try parseIdentifier(role: "variable name")

        try getNextToken()
        var typeExpr: Expr? = nil
        if nowToken.type == .colon {
            try getNextToken() // ':' 소비
            typeExpr = try parseTypeAnnotation()
        }

        guard nowToken.type == .assign else {
            throw AnyLangError.syntaxError("Expected '=' after variable declaration")
        }

        try getNextToken() // '=' 소비
        let expression = try parseExpression()
        return (name: name, typeExpr: typeExpr, expr: expression)
    }

    private func parseLet() throws -> Stmt {
        let parts = try parseLetParts()
        return .letStmt(name: parts.name, typeExpr: parts.typeExpr, expr: parts.expr)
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

    private func parseCall(callee: Expr) throws -> Expr {
        try getNextToken() // '(' 소비
        let args = try parseCommaSeparatedExprs(
            closing: .rparen,
            closingSymbol: ")",
            context: "function call"
        )
        return .call(callee: callee, args: args)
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

    private func parseExpression(precedence: Precedence = .lowest, allowStructLiteral: Bool = true) throws -> Expr {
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
                left = .variable(val)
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
        case .plus, .minus, .logicalNot:
            try getNextToken()
            let operandPrecedence: Precedence = token.value == "not" ? .logicalNot : .prefix
            let operand = try parseExpression(precedence: operandPrecedence, allowStructLiteral: allowStructLiteral)
            left = .unary(op: token.value ?? "", operand: operand)
        default:
            throw AnyLangError.syntaxError("Unexpected token \(token.type.rawValue)")
        }

        while precedence < currentPrecedence() {
            if nowToken.type == .lbrace && !allowStructLiteral { break }
            let opToken = nowToken
            let opPrec = currentPrecedence()

            switch opToken.type {
            case .lparen:
                left = try parseCall(callee: left)
            case .dot:
                try getNextToken() // '.' 소비
                let member = try parseIdentifier(role: "member name")
                try getNextToken()
                left = .memberAccess(target: left, member: member)
            case .doubleColon:
                try getNextToken() // '::' 소비
                let member = try parseIdentifier(role: "static member name")
                try getNextToken()
                left = .staticAccess(target: left, member: member)
            case .lbracket:
                try getNextToken()
                let index = try parseExpression()
                guard nowToken.type == .rbracket else {
                    throw AnyLangError.syntaxError("Expected ']' after index")
                }
                try getNextToken()
                left = .subscriptAccess(target: left, index: index)
            case .lbrace:
                switch left {
                case .variable, .memberAccess, .staticAccess:
                    left = try parseStructLiteral(type: left)
                default:
                    throw AnyLangError.syntaxError("A named struct literal must follow a type name")
                }
            case .liter where opToken.value == "from":
                guard case .variable(let targetName) = left else {
                    throw AnyLangError.syntaxError("Left operand of 'from' must be a variable")
                }
                try getNextToken()
                let listExpr = try parseExpression(precedence: opPrec, allowStructLiteral: allowStructLiteral)
                nextFromSiteId += 1
                left = .fromExpr(target: targetName, list: listExpr, id: nextFromSiteId)
            default:
                try getNextToken()
                let right = try parseExpression(precedence: opPrec, allowStructLiteral: allowStructLiteral)
                left = .binary(op: opToken.value ?? "", left: left, right: right)
            }
        }

        return left
    }

    private func parseStructLiteral(type: Expr) throws -> Expr {
        try getNextToken() // '{'
        var fields: [(String, Expr)] = []
        var names: Set<String> = []
        try skipNewlines()
        while nowToken.type != .rbrace {
            let name = try parseIdentifier(role: "struct literal field")
            guard names.insert(name).inserted else {
                throw AnyLangError.syntaxError("Field '\(name)' appears more than once in struct literal")
            }
            try getNextToken()
            guard nowToken.type == .colon else {
                throw AnyLangError.syntaxError("Expected ':' after struct literal field '\(name)'")
            }
            try getNextToken()
            fields.append((name, try parseExpression()))
            if nowToken.type == .comma {
                try getNextToken()
                try skipNewlines()
            } else if nowToken.type == .newline {
                try skipNewlines()
            } else if nowToken.type != .rbrace {
                throw AnyLangError.syntaxError("Expected ',' or '}' in named struct literal")
            }
        }
        try getNextToken()
        return .structLiteral(type: type, fields: fields)
    }

    private func parseParameters() throws -> [FuncParam] {
        guard nowToken.type == .lparen else {
            throw AnyLangError.syntaxError("Expected '(' before parameter list")
        }
        try getNextToken()
        var params: [FuncParam] = []
        var parameterNames: Set<String> = []
        var sawDefault = false
        if nowToken.type != .rparen {
            while true {
                let name = try parseIdentifier(role: "parameter name")
                guard parameterNames.insert(name).inserted else {
                    throw AnyLangError.syntaxError("Parameter '\(name)' appears more than once")
                }
                try getNextToken()
                var typeExpr: Expr? = nil
                if nowToken.type == .colon {
                    try getNextToken()
                    typeExpr = try parseTypeAnnotation()
                }
                var defaultExpr: Expr? = nil
                if nowToken.type == .assign {
                    try getNextToken()
                    defaultExpr = try parseExpression()
                    sawDefault = true
                } else if sawDefault {
                    throw AnyLangError.syntaxError("Required parameter '\(name)' cannot follow a default parameter")
                }
                params.append(FuncParam(name: name, typeExpr: typeExpr, defaultExpr: defaultExpr))
                if nowToken.type == .comma {
                    try getNextToken()
                    continue
                }
                guard nowToken.type == .rparen else {
                    throw AnyLangError.syntaxError("Expected ',' or ')' in parameter list")
                }
                break
            }
        }
        try getNextToken()
        return params
    }

    private func parseMethod(
        owner: String,
        isInterface: Bool,
        isStatic: Bool,
        isVirtual: Bool,
        isOverride: Bool
    ) throws -> MethodDecl {
        guard nowToken.type == .liter, nowToken.value == "func" else {
            throw AnyLangError.syntaxError("Expected 'func' after method modifier")
        }
        try getNextToken()
        let name = try parseIdentifier(role: "method name")
        try getNextToken()
        var params = try parseParameters()
        if !isStatic && !isInterface {
            params.insert(FuncParam(name: "self", typeExpr: .variable(owner), defaultExpr: nil), at: 0)
        }

        if isInterface {
            guard params.allSatisfy({ $0.typeExpr != nil }) else {
                throw AnyLangError.syntaxError("Interface method parameters must declare types")
            }
            guard nowToken.type == .newline || nowToken.type == .rbrace else {
                throw AnyLangError.syntaxError("Interface methods declare a signature and do not have a body")
            }
            return MethodDecl(name: name, params: params, body: nil, isStatic: false, isVirtual: true, isOverride: false)
        }
        guard nowToken.type == .lbrace else {
            throw AnyLangError.syntaxError("Expected '{' before method body")
        }
        let body = try parseBlock()
        return MethodDecl(name: name, params: params, body: body, isStatic: isStatic, isVirtual: isVirtual || isOverride, isOverride: isOverride)
    }

    private func parseStruct() throws -> Stmt {
        try getNextToken()
        let structName = try parseIdentifier(role: "struct name")
        try getNextToken()

        var parent: String? = nil
        var interfaces: [String] = []
        while nowToken.type == .liter {
            if nowToken.value == "extends" {
                guard parent == nil else { throw AnyLangError.syntaxError("A struct can extend only one parent") }
                try getNextToken()
                parent = try parseIdentifier(role: "parent struct")
                try getNextToken()
            } else if nowToken.value == "implements" {
                try getNextToken()
                interfaces.append(try parseIdentifier(role: "interface name"))
                try getNextToken()
                while nowToken.type == .comma {
                    try getNextToken()
                    interfaces.append(try parseIdentifier(role: "interface name"))
                    try getNextToken()
                }
            } else {
                break
            }
        }

        guard nowToken.type == .lbrace else {
            throw AnyLangError.syntaxError("Expected '{' after struct declaration")
        }
        try getNextToken()
        var fields: [StructFieldDecl] = []
        var fieldNames: Set<String> = []
        while true {
            try skipNewlines()
            if nowToken.type == .rbrace {
                try getNextToken()
                return .structDecl(name: structName, parent: parent, interfaces: interfaces, fields: fields)
            }
            if nowToken.type == .eof { throw AnyLangError.syntaxError("Expected '}' after struct body") }
            if nowToken.type == .liter && ["func", "virtual", "override", "static"].contains(nowToken.value ?? "") {
                throw AnyLangError.syntaxError("Struct bodies contain fields only; define methods with 'func Class::name(...)' outside the struct")
            }

            var access: AccessLevel = .public
            if nowToken.type == .liter, let level = AccessLevel(rawValue: nowToken.value ?? "") {
                access = level
                try getNextToken()
            }

            if nowToken.type == .liter && nowToken.value == "let" {
                let fieldParts = try parseLetParts()
                guard fieldNames.insert(fieldParts.name).inserted else {
                    throw AnyLangError.syntaxError("Field '\(fieldParts.name)' is already declared in struct '\(structName)'")
                }
                fields.append(StructFieldDecl(name: fieldParts.name, typeExpr: fieldParts.typeExpr, defaultExpr: fieldParts.expr, access: access))
                continue
            }
            let fieldName = try parseIdentifier(role: "field name")
            guard fieldNames.insert(fieldName).inserted else {
                throw AnyLangError.syntaxError("Field '\(fieldName)' is already declared in struct '\(structName)'")
            }
            try getNextToken()
            guard nowToken.type == .colon else { throw AnyLangError.syntaxError("Expected ':' and a type after field '\(fieldName)'") }
            try getNextToken()
            let fieldType = try parseTypeAnnotation()
            var defaultExpr: Expr? = nil
            if nowToken.type == .assign {
                try getNextToken()
                defaultExpr = try parseExpression()
            }
            fields.append(StructFieldDecl(name: fieldName, typeExpr: fieldType, defaultExpr: defaultExpr, access: access))
        }
    }

    private func parseInterface() throws -> Stmt {
        try getNextToken()
        let name = try parseIdentifier(role: "interface name")
        try getNextToken()
        guard nowToken.type == .lbrace else { throw AnyLangError.syntaxError("Expected '{' after interface name") }
        try getNextToken()
        var methods: [MethodDecl] = []
        while true {
            try skipNewlines()
            if nowToken.type == .rbrace {
                try getNextToken()
                return .interfaceDecl(name: name, methods: methods)
            }
            if nowToken.type == .eof { throw AnyLangError.syntaxError("Expected '}' after interface body") }
            guard nowToken.type == .liter && nowToken.value == "func" else {
                throw AnyLangError.syntaxError("Interface bodies may contain only method signatures")
            }
            methods.append(try parseMethod(owner: name, isInterface: true, isStatic: false, isVirtual: true, isOverride: false))
        }
    }

    private func parseFunc(isVirtual: Bool = false, isOverride: Bool = false, access: AccessLevel = .public) throws -> Stmt {
        try getNextToken()
        let firstName = try parseIdentifier(role: "function or owner name")
        try getNextToken()
        var owner: String? = nil
        var name = firstName
        if nowToken.type == .doubleColon {
            owner = firstName
            try getNextToken()
            name = try parseIdentifier(role: "method name")
            try getNextToken()
        }
        var params = try parseParameters()
        var hasReceiver = false
        if owner != nil, let first = params.first, first.name == "self" {
            guard first.defaultExpr == nil else {
                throw AnyLangError.syntaxError("Method receiver 'self' cannot have a default value")
            }
            if first.typeExpr == nil {
                params[0] = FuncParam(name: "self", typeExpr: .variable(owner!), defaultExpr: nil)
            }
            hasReceiver = true
        }
        guard owner != nil || (!isVirtual && !isOverride) else {
            throw AnyLangError.syntaxError("'virtual' and 'override' require a Class::method declaration")
        }
        guard !isVirtual || hasReceiver else {
            throw AnyLangError.syntaxError("Only instance methods can be virtual")
        }
        guard !isOverride || hasReceiver else {
            throw AnyLangError.syntaxError("Only instance methods can override a parent method")
        }
        guard nowToken.type == .lbrace else {
            throw AnyLangError.syntaxError("Expected '{' before function body")
        }
        return .funcDecl(
            owner: owner,
            name: name,
            params: params,
            body: try parseBlock(),
            isVirtual: isVirtual || isOverride,
            isOverride: isOverride,
            hasReceiver: hasReceiver,
            access: access
        )
    }

    private func parseImport() throws -> Stmt {
        try getNextToken() // 'import' 소비
        let moduleName = try parseIdentifier(role: "module name")
        try getNextToken()

        var alias: String? = nil
        if nowToken.type == .liter && nowToken.value == "as" {
            try getNextToken() // 'as' 소비
            alias = try parseIdentifier(role: "module alias")
            try getNextToken()
        }

        return .importStmt(moduleName: moduleName, alias: alias)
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
        let condition = try parseExpression(allowStructLiteral: false)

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
        let condition = try parseExpression(allowStructLiteral: false)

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
            case "struct":
                return .statement(try parseStruct())
            case "interface":
                return .statement(try parseInterface())
            case "func":
                return .statement(try parseFunc())
            case "virtual", "override", "public", "protected", "private":
                var isVirtual = false
                var isOverride = false
                var access: AccessLevel = .public
                while nowToken.type == .liter,
                      ["virtual", "override", "public", "protected", "private"].contains(nowToken.value ?? "") {
                    if nowToken.value == "virtual" { isVirtual = true }
                    if nowToken.value == "override" { isOverride = true }
                    if let level = AccessLevel(rawValue: nowToken.value ?? "") { access = level }
                    try getNextToken()
                }
                guard nowToken.type == .liter && nowToken.value == "func" else {
                    throw AnyLangError.syntaxError("Expected 'func' after method modifier")
                }
                return .statement(try parseFunc(isVirtual: isVirtual, isOverride: isOverride, access: access))
            case "import":
                return .statement(try parseImport())
            case "return":
                return .statement(try parseReturn())
            case "break":
                try getNextToken()
                return .statement(.breakStmt)
            case "continue":
                try getNextToken()
                return .statement(.continueStmt)
            case "if":
                return .statement(try parseIf())
            case "for":
                return .statement(try parseFor())
            default:
                break
            }
        }

        let lhs = try parseExpression()
        let augmentedOperator: String?
        switch nowToken.type {
        case .plusAssign: augmentedOperator = "+"
        case .minusAssign: augmentedOperator = "-"
        case .starAssign: augmentedOperator = "*"
        case .slashAssign: augmentedOperator = "/"
        default: augmentedOperator = nil
        }
        if let op = augmentedOperator {
            switch lhs {
            case .variable, .memberAccess, .subscriptAccess:
                try getNextToken()
                let value = try parseExpression()
                return .statement(.augmentedAssign(target: lhs, op: op, value: value))
            default:
                throw AnyLangError.syntaxError("Invalid augmented assignment target")
            }
        }
        if nowToken.type == .assign {
            try getNextToken() // '=' 소비
            let valueExpr = try parseExpression()

            switch lhs {
            case .variable(let name):
                if keywords.contains(name) {
                    throw AnyLangError.syntaxError("Invalid variable name '\(name)': keyword is not allowed.")
                }
                return .statement(.assign(target: name, value: valueExpr))
            case .memberAccess(let object, let member):
                return .statement(.memberAssign(object: object, member: member, value: valueExpr))
            case .subscriptAccess(let object, let index):
                return .statement(.subscriptAssign(object: object, index: index, value: valueExpr))
            default:
                throw AnyLangError.syntaxError("Invalid assignment target")
            }
        }

        return .statement(.exprStmt(lhs))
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
