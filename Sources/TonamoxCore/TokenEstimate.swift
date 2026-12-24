import Foundation

/// Tokens of a text for prices, consent and history, without a tokenizer: about 4 characters each, more in Korean and
/// Chinese. TerminalBridgeKit has a copy because it has no dependencies; `TokenEstimateVectors` pins both.
enum TokenEstimate {
    enum Script {
        case hangul
        /// Han, kana and the full-width forms and punctuation.
        case ideograph
        case other

        /// Half of a surrogate pair is ``other``.
        init(_ unit: UInt16) {
            self = Unicode.Scalar(unit).map(Script.init) ?? .other
        }

        init(_ scalar: Unicode.Scalar) {
            self = switch scalar.value {
            case 0x1100...0x11FF, 0x3130...0x318F, 0xA960...0xA97F, 0xAC00...0xD7A3,
                 0xD7B0...0xD7FF: .hangul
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

    private static let wideCharacterCost = 4

    static func tokens(in text: String) -> Int {
        let count = text.reduce(into: (hangul: 0, ideographs: 0, others: 0)) { count, character in
            switch Script(character) {
            case .hangul: count.hangul += 1
            case .ideograph: count.ideographs += 1
            case .other: count.others += 1
            }
        }
        return max(1, (4 * count.hangul + 4) / 5 + (2 * count.ideographs + 2) / 3 + count.others / 4)
    }

    /// Characters of plain text that cost at least as much, so a text of `4 × n` or less never exceeds `n` tokens.
    static func plainCharacters(in text: String) -> Int {
        text.reduce(0) { $0 + cost(of: $1) }
    }

    static func cost(of character: Character) -> Int {
        Script(character) == .other ? 1 : wideCharacterCost
    }
}
