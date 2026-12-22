import Jinja

/// A parsed chat template. As `Jinja.Template`, but the block words `call`, `filter`, `macro` and `generation` are
/// also valid variable names, as in Python's Jinja: Qwen4's template loops with `for call in …`, which swift-jinja
/// 2.4.1 refuses to parse.
struct ChatTemplateProgram: Sendable {
    private let nodes: [Node]

    init(_ source: String) throws {
        nodes = try Parser.parse(Self.readingBlockWordsAsNames(try Lexer.tokenize(source)))
    }

    func render(_ context: [String: Value], environment: Environment) throws -> String {
        for (name, value) in context { environment[name] = value }
        return try Interpreter.interpret(nodes, environment: environment)
    }

    private static let blockWords: Set<Token.Kind> = [.call, .filter, .macro, .generation]

    /// These words only open a block right after `{%`; anywhere else they are names.
    private static func readingBlockWordsAsNames(_ tokens: [Token]) -> [Token] {
        var previous: Token.Kind?
        return tokens.map { token in
            defer { previous = token.kind }
            guard blockWords.contains(token.kind), previous != .openStatement else { return token }
            return Token(kind: .identifier, value: token.value, position: token.position)
        }
    }
}
