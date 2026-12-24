/// Tokens of a text without a tokenizer. The SDK's `TokenEstimate` repeats the ranges because this package has no
/// dependencies; `TokenEstimateVectors` pins both.
public enum TextTokenEstimate {
    enum Script {
        case hangul
        /// The parts of a decomposed Korean syllable.
        case jamo
        /// Han, kana and the full-width forms and punctuation.
        case ideograph
        case other

        init(_ scalar: Unicode.Scalar) {
            self = switch scalar.value {
            case 0x3130...0x318F, 0xAC00...0xD7A3: .hangul
            case 0x1100...0x11FF, 0xA960...0xA97F, 0xD7B0...0xD7FF: .jamo
            case 0x2E80...0x303F, 0x3040...0x30FF, 0x31C0...0x9FFF, 0xF900...0xFAFF, 0xFF00...0xFFEF,
                 0x20000...0x3FFFF: .ideograph
            default: .other
            }
        }

        /// A character of decomposed Korean has several scalars; the first one decides.
        init(_ character: Character) {
            self = character.unicodeScalars.first.map(Script.init) ?? .other
        }
    }

    /// For prices and consent: about four characters per token, more tokens in Korean and Chinese.
    public static func tokens(in text: String) -> Int {
        let count = text.reduce(into: (hangul: 0, ideographs: 0, others: 0)) { count, character in
            switch Script(character) {
            case .hangul, .jamo: count.hangul += 1
            case .ideograph: count.ideographs += 1
            case .other: count.others += 1
            }
        }
        return max(1, (4 * count.hangul + 4) / 5 + (2 * count.ideographs + 2) / 3 + count.others / 4)
    }

    /// The most a text can take, for a cost ceiling, in half tokens: two characters per token, but one or more tokens
    /// per Korean or Chinese character.
    static func highestCost(of text: String) -> Int {
        text.reduce(0) { $0 + (Script($1) == .other ? 1 : windowCost(of: $1)) }
    }

    /// ``windowCost(of:)`` is in half tokens.
    static let costPerToken = 2

    /// What a text takes of a context window: its UTF-8 bytes, except in Korean and Chinese. Costs add up.
    static func windowCost(of text: String) -> Int {
        text.unicodeScalars.reduce(0) { $0 + windowCost(of: $1) }
    }

    static func windowCost(of character: Character) -> Int {
        character.unicodeScalars.reduce(0) { $0 + windowCost(of: $1) }
    }

    private static func windowCost(of scalar: Unicode.Scalar) -> Int {
        switch Script(scalar) {
        case .hangul, .ideograph: 2
        case .jamo: 6
        case .other: UTF8.width(scalar)
        }
    }
}
