import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

func runFile(_ filename: String) throws {
    let code = try String(contentsOfFile: filename, encoding: .utf8)
    let lexer = Lexer(code)
    let parser = try Parser(lexer: lexer)
    let ast = try parser.parseProgram()

    let env = Environment.createGlobal()
    try env.evalProgram(ast)

    print(ast)
}

if CommandLine.arguments.count < 2 {
    print("Usage: any-lang <filename>")
    exit(1)
}

do {
    try runFile(CommandLine.arguments[1])
} catch {
    fputs("\(error)\n", stderr)
    exit(1)
}
