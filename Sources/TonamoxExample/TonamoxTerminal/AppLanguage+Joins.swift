import Foundation
import TerminalBridgeKit

/// Pieces of copy joined in a view, with each language's punctuation.
extension AppLanguage {
    /// "Name: detail".
    func labelled(_ name: String, _ detail: String) -> String {
        name + pick(es: ": ", en: ": ", ko: ": ", zh: "：") + detail
    }

    /// "Level 2".
    func numbered(_ name: String, _ number: Int) -> String {
        name + pick(es: " ", en: " ", ko: " ", zh: "") + "\(number)"
    }

    /// The phrases of one spoken label: "A, B, C".
    func phrases(_ parts: [String]) -> String {
        parts.joined(separator: clauseComma)
    }

    /// "Sentence. (detail)"; the Chinese full stop goes after the bracket.
    func sentence(_ text: String, inBrackets detail: String) -> String {
        let latin = "\(text) (\(detail))"
        let chinese = text.hasSuffix("。") ? "\(text.dropLast())（\(detail)）。" : "\(text)（\(detail)）"
        return pick(es: latin, en: latin, ko: latin, zh: chinese)
    }

    func withPeriod(_ phrase: String) -> String {
        phrase + pick(es: ".", en: ".", ko: ".", zh: "。")
    }

    func byteCount(_ count: Int) -> String {
        pick(es: "\(count) bytes", en: "\(count) bytes", ko: "\(count)바이트", zh: "\(count)字节")
    }

    func tokenCount(_ count: Int) -> String {
        pick(es: "\(count) tokens", en: "\(count) tokens", ko: "\(count)토큰", zh: "\(count)个token")
    }
}

/// The app's catalog in the language ``AppLanguage/override`` pins, which `Bundle.main` does not follow.
extension AppLanguage {
    var appStrings: Bundle {
        guard Bundle.main.preferredLocalizations.first != rawValue,
              let path = Bundle.main.path(forResource: rawValue, ofType: "lproj") else { return .main }
        return Bundle(path: path) ?? .main
    }

    /// How ``appStrings`` writes its numbers.
    var appStringsLocale: Locale { appStrings === Bundle.main ? .current : formattingLocale }
}
