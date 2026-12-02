import Foundation

enum TokenType: String, Equatable {
    case lparen = "LPAREN"
    case rparen = "RPAREN"
    case quot = "QUOT"
    case liter = "LITER"
    case str = "STR"
    case idk = "IDK"
    case eof = "EOF"
    case assign = "ASSIGN"
    case plusAssign = "PLUS_ASSIGN"
    case minusAssign = "MINUS_ASSIGN"
    case starAssign = "STAR_ASSIGN"
    case slashAssign = "SLASH_ASSIGN"
    case logicalAnd = "LOGICAL_AND"
    case logicalOr = "LOGICAL_OR"
    case logicalNot = "LOGICAL_NOT"
    case plus = "PLUS"
    case minus = "MINUS"
    case star = "STAR"
    case slash = "SLASH"
    case number = "NUMBER"
    case newline = "NEWLINE"
    case comma = "COMMA"
    case colon = "COLON"
    case doubleColon = "DOUBLE_COLON"
    case dot = "DOT"
    case lbrace = "LBRACE"
    case rbrace = "RBRACE"
    case lbracket = "LBRACKET"
    case rbracket = "RBRACKET"

    case eq = "EQ"        // ==
    case neq = "NEQ"      // !=
    case lt = "LT"        // <
    case gt = "GT"        // >
    case lte = "LTE"      // <=
    case gte = "GTE"      // >=
}

let keywords: Set<String> = ["let", "func", "return", "from", "in", "false", "true", "if", "else", "struct", "interface", "extends", "implements", "virtual", "override", "static", "import", "and", "or", "not", "break", "continue", "public", "protected", "private"]
let builtInTypes: Set<String> = ["int", "str", "bool", "list", "func", "module"]

struct Token: CustomStringConvertible, Equatable {
    let type: TokenType
    let value: String?

    init(_ type: TokenType, _ value: String? = nil) {
        self.type = type
        self.value = value
    }

    var description: String {
        if let value = value {
            return "Token(\(type.rawValue), \(String(reflecting: value)))"
        } else {
            return "Token(\(type.rawValue), nil)"
        }
    }
}
