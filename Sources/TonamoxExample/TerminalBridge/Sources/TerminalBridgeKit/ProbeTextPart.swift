import Foundation

/// A probe's request or expectation split for display: fenced blocks become code, the rest stays plain text.
public enum ProbeTextPart: Hashable, Sendable {
    case plain(String)
    /// `tag` is the fence's language as written («c»), `language` the same as a label («C»), nil without a tag.
    case code(language: String?, tag: String, text: String)

    /// A text without fences comes back whole and untouched.
    public static func split(_ text: String) -> [ProbeTextPart] {
        let segments = CodeBlockParser.parse(text)
        guard segments.contains(where: \.isCode) else { return [.plain(text)] }
        return segments.map { segment in
            switch segment {
            case .prose(let paragraph):
                .plain(paragraph)
            case .code(let block):
                .code(language: languageLabel(block.language), tag: block.language,
                      text: block.lines.joined(separator: "\n"))
            }
        }
    }

    static let languageLabels: [String: String] = [
        "c": "C", "cpp": "C++", "python": "Python", "py": "Python", "rust": "Rust", "swift": "Swift",
        "sql": "SQL", "json": "JSON", "bash": "Bash", "sh": "sh", "zsh": "zsh",
    ]

    static func languageLabel(_ tag: String) -> String? {
        guard !tag.isEmpty else { return nil }
        if tag == "text" { return AppLanguage.current.pick(es: "Texto", en: "Text", ko: "텍스트", zh: "文本") }
        return languageLabels[tag] ?? tag.prefix(1).uppercased() + tag.dropFirst()
    }
}

private extension ReplySegment {
    var isCode: Bool {
        if case .code = self { return true }
        return false
    }
}
