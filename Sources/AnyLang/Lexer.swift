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
        while let ch = reading, ch != "\"" {
            string.append(ch)
            readText()
        }
        guard reading == "\"" else {
            throw AnyLangError.syntaxError("Unterminated string literal")
        }
        readText()
        return Token(.str, string)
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

    private func numberLexing() -> Token {
        var number = ""
        while isNumber(reading) {
            if let ch = reading {
                number.append(ch)
            }
            readText()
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
                tok = Token(.idk, "!")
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
                return literLexing()
            }
            if isNumber(ch) {
                return numberLexing()
            }
            tok = Token(.idk, String(ch))
        }

        readText()
        return tok
    }
}
