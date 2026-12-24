/// Pieces of report copy joined with each language's punctuation.
extension AppLanguage {
    /// "Name: detail".
    func labelled(_ name: String, _ detail: String) -> String {
        name + pick(es: ": ", en: ": ", ko: ": ", zh: "：") + detail
    }

    /// "Level 2".
    func numbered(_ name: String, _ number: Int) -> String {
        name + pick(es: " ", en: " ", ko: " ", zh: "") + "\(number)"
    }

    /// "text (detail)".
    func bracketed(_ text: String, _ detail: String) -> String {
        text + pick(es: " (\(detail))", en: " (\(detail))", ko: "(\(detail))", zh: "（\(detail)）")
    }

    func withPeriod(_ phrase: String) -> String {
        phrase + pick(es: ".", en: ".", ko: ".", zh: "。")
    }

    func tokenCount(_ count: Int) -> String {
        pick(es: "\(count) tokens", en: "\(count) tokens", ko: "\(count)토큰", zh: "\(count)个token")
    }

    /// Between the items of a list with no "and".
    var itemComma: String { pick(es: ", ", en: ", ", ko: ", ", zh: "、") }

    var clauseSemicolon: String { pick(es: "; ", en: "; ", ko: "; ", zh: "；") }
}
