import Foundation
import Synchronization

/// The language of Tonamox Remote's chrome. The app bootstraps it once from `Bundle.main.preferredLocalizations`, so
/// Kit copy and the app's String Catalog follow the same preference; tests pin it with ``override``.
public enum AppLanguage: String, Sendable, CaseIterable {
    case es, en, ko
    /// Simplified Chinese. Traditional Chinese is not served: ``resolve(_:)`` skips it.
    case zhHans = "zh-Hans"

    /// Wins over the bootstrapped value. It does not cross `Task.detached`, dispatch queues or delegate callbacks.
    @TaskLocal public static var override: AppLanguage?

    /// Spanish until the app bootstraps, so unbootstrapped processes (tests, the Mac bridge, the CLI) keep Spanish.
    public static var current: AppLanguage {
        override ?? process.value ?? .es
    }

    /// First call wins; later calls are ignored.
    public static func bootstrap(preferredLocalizations: [String]) {
        process.bootstrap(preferredLocalizations: preferredLocalizations)
    }

    /// The first supported entry ("en-GB", "es_MX", "ko-KR", "zh-Hans-CN" …); Spanish when none is. The app passes
    /// `Bundle.main.preferredLocalizations`, already resolved against its catalog. The widget extension passes
    /// `Locale.preferredLanguages`: its bundle falls back to English for a French-only list, the app to Spanish.
    public static func resolve(_ preferred: [String]) -> AppLanguage {
        preferred.lazy.compactMap(language(of:)).first ?? .es
    }

    /// Matches what the app's bundle does with the same entry.
    private static func language(of entry: String) -> AppLanguage? {
        let subtags = entry.lowercased().split { $0 == "-" || $0 == "_" }.map(String.init)
        switch subtags.first {
        case "es": return .es
        case "en": return .en
        case "ko": return .ko
        case "zh", "yue", "wuu": return isSimplifiedChinese(subtags) ? .zhHans : nil
        default: return nil
        }
    }

    private static func isSimplifiedChinese(_ subtags: [String]) -> Bool {
        if let script = subtags.dropFirst().first(where: { $0.count == 4 }) { return script == "hans" }
        if subtags.first == "yue" { return subtags.contains("cn") }
        return !subtags.contains { ["tw", "hk", "mo"].contains($0) }
    }

    public func pick(es: String, en: String, ko: String, zh: String) -> String {
        select(es: es, en: en, ko: ko, zh: zh)
    }

    /// Korean and Chinese are pending at this site and show English. Removed when no file is pending.
    public func pick(es: String, en: String) -> String {
        select(es: es, en: en, ko: en, zh: en)
    }

    public func select<Value>(es: Value, en: Value, ko: Value, zh: Value) -> Value {
        switch self {
        case .es: es
        case .en: en
        case .ko: ko
        case .zhHans: zh
        }
    }

    enum TwoTextLanguage { case es, en }

    /// For switches that have no Korean and Chinese arms yet. Removed when no file is pending.
    var pending: TwoTextLanguage {
        switch self {
        case .es: .es
        case .en, .ko, .zhHans: .en
        }
    }

    /// «x» in Spanish, “x” in English and Chinese, ‘x’ in Korean.
    public func quoted(_ text: String) -> String {
        pick(es: "«\(text)»", en: "“\(text)”", ko: "‘\(text)’", zh: "“\(text)”")
    }

    /// "75 %" in Spanish, "75%" in the others.
    public func percent(_ value: Int) -> String {
        pick(es: "\(value) %", en: "\(value)%", ko: "\(value)%", zh: "\(value)%")
    }

    /// The separator of numbers the copy builds by hand: "12,3" in Spanish, "12.3" in the others.
    public var decimalMark: String { pick(es: ",", en: ".", ko: ".", zh: ".") }

    /// Between the parts of a spoken label or a run of short facts.
    public var clauseComma: String { pick(es: ", ", en: ", ", ko: ", ", zh: "，") }

    /// "A, B y C", "A, B and C", "A, B 및 C", "A、B和C".
    public func list(_ items: [String]) -> String {
        guard items.count > 1, let last = items.last else { return items.first ?? "" }
        let comma = pick(es: ", ", en: ", ", ko: ", ", zh: "、")
        let and = pick(es: " y ", en: " and ", ko: " 및 ", zh: "和")
        return items.dropLast().joined(separator: comma) + and + last
    }

    /// Joins finished sentences. Chinese takes no space after full-width punctuation.
    public func sentences(_ pieces: [String]) -> String {
        pieces.dropFirst().reduce(pieces.first ?? "") { text, piece in
            let endsFullWidth = text.last.map(Self.fullWidthEnds.contains) ?? false
            return text + select(es: " ", en: " ", ko: " ", zh: endsFullWidth ? "" : " ") + piece
        }
    }

    private static let fullWidthEnds: Set<Character> = ["。", "！", "？", "；", "：", "…", "”", "）"]

    /// The locale numbers and dates use in this language. Not named `locale`: Kiuwan flags names that repeat a type.
    public var formattingLocale: Locale {
        select(es: Self.spanishLocale, en: Self.englishLocale, ko: Self.koreanLocale, zh: Self.chineseLocale)
    }

    private static let spanishLocale = Locale(identifier: "es_ES")
    private static let englishLocale = Locale(identifier: "en_US")
    private static let koreanLocale = Locale(identifier: "ko_KR")
    private static let chineseLocale = Locale(identifier: "zh_Hans_CN")
    private static let process = AppLanguageBox()
}

/// The once-only store behind ``AppLanguage/bootstrap(preferredLocalizations:)``, separate so tests can check
/// "first call wins" without fixing the language of the whole test process.
final class AppLanguageBox: Sendable {
    private let stored = Mutex<AppLanguage?>(nil)

    var value: AppLanguage? {
        stored.withLock { $0 }
    }

    func bootstrap(preferredLocalizations: [String]) {
        let resolved = AppLanguage.resolve(preferredLocalizations)
        stored.withLock { value in
            if value == nil { value = resolved }
        }
    }
}

/// The texts of a value built once (a `static let` preset or table), read in the language current at the time of
/// reading.
struct LocalizedCopy: Hashable, Sendable {
    let es: String
    let en: String
    /// Nil while pending: English is shown.
    let ko: String?
    let zh: String?

    init(es: String, en: String, ko: String? = nil, zh: String? = nil) {
        self.es = es
        self.en = en
        self.ko = ko
        self.zh = zh
    }

    var text: String { AppLanguage.current.pick(es: es, en: en, ko: ko ?? en, zh: zh ?? en) }
}
