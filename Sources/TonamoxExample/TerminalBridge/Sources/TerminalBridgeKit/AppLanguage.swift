import Foundation
import Synchronization

/// The language of Tonamox Remote's chrome. The app bootstraps it once from `Bundle.main.preferredLocalizations`, so
/// Kit copy and the app's String Catalog follow the same preference; tests pin it with ``override``.
public enum AppLanguage: String, Sendable, CaseIterable {
    case es, en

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

    /// The first entry that is English or Spanish ("en-GB", "es_MX" …); Spanish when none is. The app passes
    /// `Bundle.main.preferredLocalizations`, already resolved against its catalog. The widget extension passes
    /// `Locale.preferredLanguages`: its bundle falls back to English for a French-only list, the app to Spanish.
    public static func resolve(_ preferred: [String]) -> AppLanguage {
        preferred.lazy.compactMap(language(of:)).first ?? .es
    }

    private static func language(of entry: String) -> AppLanguage? {
        let code = entry.prefix { $0 != "-" && $0 != "_" }
        return AppLanguage(rawValue: code.lowercased())
    }

    public func pick(es: String, en: String) -> String {
        switch self {
        case .es: es
        case .en: en
        }
    }

    /// «x» in Spanish, “x” in English.
    public func quoted(_ text: String) -> String {
        pick(es: "«" + text + "»", en: "“" + text + "”")
    }

    /// "75 %" in Spanish, "75%" in English.
    public func percent(_ value: Int) -> String {
        pick(es: "\(value) %", en: "\(value)%")
    }

    /// The separator of numbers the copy builds by hand: "12,3" in Spanish, "12.3" in English.
    public var decimalMark: String { pick(es: ",", en: ".") }

    /// The locale numbers and dates use in this language. Not named `locale`: Kiuwan flags names that repeat a type.
    public var formattingLocale: Locale {
        switch self {
        case .es: Self.spanishLocale
        case .en: Self.englishLocale
        }
    }

    private static let spanishLocale = Locale(identifier: "es_ES")
    private static let englishLocale = Locale(identifier: "en_US")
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

/// A Spanish and an English text held in a value built once (a `static let` preset or table), read in the language
/// current at the time of reading.
struct BilingualText: Hashable, Sendable {
    let es: String
    let en: String

    var text: String { AppLanguage.current.pick(es: es, en: en) }
}
