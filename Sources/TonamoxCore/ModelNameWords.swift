import Foundation

/// A model name as lowercase words, to tell by name which models are versions or relatives of another:
/// `google_gemma-4-E2B-it-GGUF` → `google gemma 4 e2b it gguf`, `Qwen3.5-4B` → `qwen 3.5 4b`.
struct ModelNameWords: Equatable {
    let words: [String]

    /// A parameter count (`4b`, `e2b`, `230m`) stays whole; elsewhere letters and the version after them part ways.
    private static let expression: NSRegularExpression = {
        do {
            return try NSRegularExpression(pattern: #"[ea]?\d+(?:\.\d+)?[bm](?![a-z0-9])|[a-z]+|\d+(?:\.\d+)?[a-z]*"#)
        } catch {
            preconditionFailure("ModelNameWords.expression does not compile: \(error)")
        }
    }()

    /// Words that name a specialty in a repo id.
    private static let domains: [String: Model.Domain] = [
        "code": .code, "coder": .code, "coding": .code, "security": .security, "cybersecurity": .security,
        "finance": .finance, "medicine": .medicine, "medical": .medicine, "agent": .agents, "agents": .agents,
        "agentic": .agents, "ocr": .ocr, "networking": .networking, "netops": .networking, "sql": .sql,
    ]

    init(_ words: [String]) {
        self.words = words
    }

    /// For a repo id, only the name after the owner counts.
    init(name: String) {
        let text = (name.split(separator: "/").last.map(String.init) ?? name).lowercased()
        let matches = Self.expression.matches(in: text, range: NSRange(text.startIndex..., in: text))
        words = matches.compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }

    /// The words before the parameter count: `gemma 4` of `gemma 4 e2b`; all of them when there is no count.
    var family: ModelNameWords {
        ModelNameWords(Array(words.prefix { !Self.isParameterCount($0) }))
    }

    var domain: Model.Domain? { words.lazy.compactMap { Self.domains[$0] }.first }

    /// Whether `other`'s words appear here, together and in order.
    func contains(_ other: ModelNameWords) -> Bool {
        let count = other.words.count
        guard count > 0, count <= words.count else { return false }
        return (0...(words.count - count)).contains { words[$0..<($0 + count)].elementsEqual(other.words) }
    }

    private static func isParameterCount(_ word: String) -> Bool {
        guard let unit = word.last, unit == "b" || unit == "m" else { return false }
        return word.dropLast().contains(where: \.isNumber)
    }
}
