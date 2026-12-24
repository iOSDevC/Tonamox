import Foundation

/// What the user typed, as it is sent. Never for a text field's binding: it would break the keyboard's composition.
public enum TypedText {
    public static func prepared(_ text: String) -> String {
        KoreanSyllables.composed(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// Mac file names arrive with each Korean syllable split into its letters, which costs a model several times more
/// tokens. Only those are composed: the whole string would also change accents, and `U+1FEF` into a backtick.
enum KoreanSyllables {
    static func composed(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: isLetterPart) else { return text }
        var result = String.UnicodeScalarView()
        var korean = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if isLetterPart(scalar) || isSyllable(scalar) {
                korean.append(scalar)
            } else {
                flush(&korean, into: &result)
                result.append(scalar)
            }
        }
        flush(&korean, into: &result)
        return String(result)
    }

    private static func flush(_ korean: inout String.UnicodeScalarView, into result: inout String.UnicodeScalarView) {
        guard !korean.isEmpty else { return }
        // Foundation leaves a syllable followed by its final consonant as it is unless it is split first.
        let split = String(korean).decomposedStringWithCanonicalMapping
        result.append(contentsOf: split.precomposedStringWithCanonicalMapping.unicodeScalars)
        korean.removeAll(keepingCapacity: true)
    }

    private static func isLetterPart(_ scalar: Unicode.Scalar) -> Bool {
        TextTokenEstimate.Script(scalar) == .jamo
    }

    private static func isSyllable(_ scalar: Unicode.Scalar) -> Bool {
        (0xAC00...0xD7A3).contains(scalar.value)
    }
}
