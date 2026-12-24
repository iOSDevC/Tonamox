import Foundation

/// The punctuation that joins localized fragments, in the language the module's catalog is showing.
enum SentenceGlue: Equatable {
    case latin, korean, chinese

    static var current: SentenceGlue { SentenceGlue(language: Bundle.module.preferredLocalizations.first) }

    init(language: String?) {
        switch language?.prefix(2) {
        case "zh": self = .chinese
        case "ko": self = .korean
        default: self = .latin
        }
    }

    /// `a, b, c`: names and identifiers.
    func list(_ items: [String]) -> String {
        items.joined(separator: self == .chinese ? "、" : ", ")
    }

    /// `a, b, c`: fragments that hold their own words.
    func clauses(_ items: [String]) -> String {
        items.joined(separator: self == .chinese ? "，" : ", ")
    }

    /// `a; b`
    func alternatives(_ items: [String]) -> String {
        items.joined(separator: self == .chinese ? "；" : "; ")
    }

    /// Complete sentences; a full-width mark already holds its own space, a text left in English does not.
    func sentences(_ items: [String]) -> String {
        guard self == .chinese else { return items.joined(separator: " ") }
        return items.reduce("") { text, sentence in
            guard let last = text.last else { return sentence }
            return text + (Self.fullWidthMarks.contains(last) ? "" : " ") + sentence
        }
    }

    /// `a, b.`
    func closed(_ text: String) -> String {
        text + (self == .chinese ? "。" : ".")
    }

    /// `name (note)`
    func note(_ note: String, after name: String) -> String {
        switch self {
        case .latin: "\(name) (\(note))"
        case .korean: "\(name)(\(note))"
        case .chinese: "\(name)（\(note)）"
        }
    }

    /// `label: value`
    func labeled(_ label: String, _ value: String) -> String {
        label + (self == .chinese ? "：" : ": ") + value
    }

    /// A label inside a sentence; Korean and Chinese have no case, so only a name such as LoRA would change.
    func midSentence(_ label: String) -> String {
        self == .latin ? label.lowercased() : label
    }

    private static let fullWidthMarks: Set<Character> = ["。", "！", "？", "；", "：", "…", "”", "）"]
}
