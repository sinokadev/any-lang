import Foundation

func isLiter(_ ch: Character?) -> Bool {
    guard let ch = ch else { return false }
    return (ch >= "a" && ch <= "z") || (ch >= "A" && ch <= "Z") || ch == "_"
}

func isNumber(_ ch: Character?) -> Bool {
    guard let ch = ch else { return false }
    return ch >= "0" && ch <= "9"
}

final class Lexer {
    private var pos: Int = 0
    private var nextPos: Int = 0
    private var reading: Character?
    private let code: [Character]

    init(_ code: String) {
        self.code = Array(code)
        readText() // 초기 좌표 셋팅하기
    }

    private func readText() {
        if nextPos >= code.count {
            reading = nil
        } else {
            reading = code[nextPos]
        }
        pos = nextPos
        nextPos += 1
    }

    private func strLexing() throws -> Token {
        readText()
        var string = ""
        while let ch = reading {
            if ch == "\"" {
                readText()
                return Token(.str, string)
            }
            if ch == "\\" {
                readText()
                guard let escaped = reading else {
                    throw AnyLangError.syntaxError("Unterminated escape sequence in string literal")
                }
                switch escaped {
                case "n": string.append("\n")
                case "r": string.append("\r")
                case "t": string.append("\t")
                case "0": string.append("\0")
                case "\\": string.append("\\")
                case "\"": string.append("\"")
                default:
                    throw AnyLangError.syntaxError("Unknown string escape sequence: \\\(escaped)")
                }
                readText()
            } else {
                if ch == "\n" {
                    throw AnyLangError.syntaxError("Unescaped newline in string literal")
                }
                string.append(ch)
                readText()
            }
        }
        throw AnyLangError.syntaxError("Unterminated string literal")
    }

    private func literLexing() -> Token {
        var liter = ""
        while isLiter(reading) || isNumber(reading) {
            if let ch = reading {
                liter.append(ch)
            }
            readText()
        }
        return Token(.liter, liter)
    }

    private func numberLexing() throws -> Token {
        var number = ""
        while isNumber(reading) {
            if let ch = reading {
                number.append(ch)
            }
            readText()
        }

        if reading == ".", let next = peekChar(), isNumber(next) {
            number.append(".")
            readText()
            while isNumber(reading) {
                if let ch = reading { number.append(ch) }
                readText()
            }
        }

        if reading == "e" || reading == "E" {
            number.append(reading!)
            readText()
            if reading == "+" || reading == "-" {
                number.append(reading!)
                readText()
            }
            guard isNumber(reading) else {
                throw AnyLangError.syntaxError("Invalid exponent in number '\(number)'")
            }
            while isNumber(reading) {
                if let ch = reading { number.append(ch) }
                readText()
            }
        }
        return Token(.number, number)
    }

    private func leadingFractionLexing() throws -> Token {
        var number = "."
        readText()
        while isNumber(reading) {
            if let ch = reading { number.append(ch) }
            readText()
        }
        if reading == "e" || reading == "E" {
            number.append(reading!)
            readText()
            if reading == "+" || reading == "-" {
                number.append(reading!)
                readText()
            }
            guard isNumber(reading) else {
                throw AnyLangError.syntaxError("Invalid exponent in number '\(number)'")
            }
            while isNumber(reading) {
                if let ch = reading { number.append(ch) }
                readText()
            }
        }
        return Token(.number, number)
    }

    private func peekChar() -> Character? {
        if nextPos >= code.count {
            return nil
        }
        return code[nextPos]
    }

    func returnToken() throws -> Token {
        while let ch = reading, ch.isWhitespace && ch != "\n" {
            readText()
        }

        if reading == "#" {
            while let ch = reading, ch != "\n" {
                readText()
            }
            return try returnToken()
        }

        guard let ch = reading else {
            return Token(.eof, nil)
        }

        let tok: Token

        switch ch {
        case "(":
            tok = Token(.lparen, "(")
        case ")":
            tok = Token(.rparen, ")")
        case "{":
            tok = Token(.lbrace, "{")
        case "}":
            tok = Token(.rbrace, "}")
        case "[":
            tok = Token(.lbracket, "[")
        case "]":
            tok = Token(.rbracket, "]")
        case "=":
            if peekChar() == "=" {
                readText()
                tok = Token(.eq, "==")
            } else {
                tok = Token(.assign, "=")
            }
        case "!":
            if peekChar() == "=" {
                readText()
                tok = Token(.neq, "!=")
            } else {
                tok = Token(.logicalNot, "!")
            }
        case "&":
            if peekChar() == "&" {
                readText()
                tok = Token(.logicalAnd, "&&")
            } else {
                tok = Token(.idk, "&")
            }
        case "|":
            if peekChar() == "|" {
                readText()
                tok = Token(.logicalOr, "||")
            } else {
                tok = Token(.idk, "|")
            }
        case "<":
            if peekChar() == "=" {
                readText()
                tok = Token(.lte, "<=")
            } else {
                tok = Token(.lt, "<")
            }
        case ">":
            if peekChar() == "=" {
                readText()
                tok = Token(.gte, ">=")
            } else {
                tok = Token(.gt, ">")
            }
        case "+":
            if peekChar() == "=" {
                readText()
                tok = Token(.plusAssign, "+=")
            } else {
                tok = Token(.plus, "+")
            }
        case "*":
            if peekChar() == "=" {
                readText()
                tok = Token(.starAssign, "*=")
            } else {
                tok = Token(.star, "*")
            }
        case "-":
            if peekChar() == "=" {
                readText()
                tok = Token(.minusAssign, "-=")
            } else {
                tok = Token(.minus, "-")
            }
        case "/":
            if peekChar() == "=" {
                readText()
                tok = Token(.slashAssign, "/=")
            } else {
                tok = Token(.slash, "/")
            }
        case ",":
            tok = Token(.comma, ",")
        case ".":
            if let next = peekChar(), isNumber(next) {
                return try leadingFractionLexing()
            }
            tok = Token(.dot, ".")
        case ":":
            if peekChar() == ":" {
                readText()
                tok = Token(.doubleColon, "::")
            } else {
                tok = Token(.colon, ":")
            }
        case "\n":
            tok = Token(.newline, "\n")
        case "\"":
            return try strLexing()
        default:
            if isLiter(ch) {
                let token = literLexing()
                switch token.value {
                case "and": return Token(.logicalAnd, "and")
                case "or": return Token(.logicalOr, "or")
                case "not": return Token(.logicalNot, "not")
                default: return token
                }
            }
            if isNumber(ch) {
                return try numberLexing()
            }
            tok = Token(.idk, String(ch))
        }

        readText()
        return tok
    }
}
