import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct AppLanguageTests {
    @Test func englishLocalizationsResolveToEnglish() {
        #expect(AppLanguage.resolve(["en-US"]) == .en)
        #expect(AppLanguage.resolve(["en"]) == .en)
        #expect(AppLanguage.resolve(["en_GB", "es"]) == .en)
    }

    @Test func otherLanguagesFallBackToSpanish() {
        #expect(AppLanguage.resolve(["fr"]) == .es)
        #expect(AppLanguage.resolve(["es-MX"]) == .es)
        #expect(AppLanguage.resolve(["eng"]) == .es)
        #expect(AppLanguage.resolve([]) == .es)
    }

    @Test func firstSupportedLanguageInTheListWins() {
        #expect(AppLanguage.resolve(["fr", "en-US"]) == .en)
        #expect(AppLanguage.resolve(["de", "es-419", "en"]) == .es)
    }

    /// Read from a scratch app with `en`, `es`, `ko` and `zh-Hans` folders and development region `es`.
    @Test(arguments: [
        ("ko", .ko), ("ko-KR", .ko), ("ko-KP", .ko), ("ko_KR", .ko),
        ("zh", .zhHans), ("zh-Hans", .zhHans), ("zh-Hans-CN", .zhHans), ("zh-CN", .zhHans), ("zh_CN", .zhHans),
        ("zh-SG", .zhHans), ("zh-MY", .zhHans), ("zh-Hans-HK", .zhHans), ("zh-Hans-TW", .zhHans),
        ("yue-Hans-CN", .zhHans), ("yue-CN", .zhHans), ("wuu", .zhHans), ("wuu-Hans", .zhHans),
        ("zh-Hant-TW", .es), ("zh-HK", .es), ("zh_TW", .es), ("zh-Hant-CN", .es), ("zh-Latn-CN", .es),
        ("yue-Hant-HK", .es),
        ("zh-Hant-TW, en-US", .en), ("zh-HK, en-HK", .en), ("zh-Hant-TW, ko-KR", .ko),
        ("zh-Hant-TW, zh-Hans-CN", .zhHans), ("ja-JP, zh-Hans-CN", .zhHans), ("zh-Hant-TW, es-ES", .es),
        ("fr-FR, ko-KR", .ko), ("ko-KR, en-US", .ko), ("en-US, ko-KR", .en),
        ("fr-FR", .es), ("ja-JP", .es), ("ca-ES", .es), ("kok-IN", .es), ("eng", .es), ("", .es),
    ] as [(String, AppLanguage)])
    func deviceListsResolveAsTheAppBundleDoes(list: String, expected: AppLanguage) {
        #expect(AppLanguage.resolve(list.isEmpty ? [] : list.components(separatedBy: ", ")) == expected)
    }

    @Test func spanishWithoutBootstrapOrOverride() {
        #expect(AppLanguage.current == .es)
    }

    @Test func overrideChangesCurrent() {
        AppLanguage.$override.withValue(.en) {
            #expect(AppLanguage.current == .en)
        }
        #expect(AppLanguage.current == .es)
    }

    @Test func firstBootstrapWins() {
        let box = AppLanguageBox()
        #expect(box.value == nil)
        box.bootstrap(preferredLocalizations: ["en"])
        box.bootstrap(preferredLocalizations: ["es"])
        #expect(box.value == .en)
    }

    @Test func formattingLocaleFollowsTheLanguage() {
        #expect(AppLanguage.es.formattingLocale.identifier == "es_ES")
        #expect(AppLanguage.en.formattingLocale.identifier == "en_US")
        #expect(AppLanguage.ko.formattingLocale.identifier == "ko_KR")
        #expect(AppLanguage.zhHans.formattingLocale == Locale(identifier: "zh_Hans_CN"))
    }

    private static func inAll(_ text: (AppLanguage) -> String) -> [String] {
        [AppLanguage.es, .en, .ko, .zhHans].map(text)
    }

    @Test func pickReadsItsOwnTextAndTwoTextsShowEnglish() {
        #expect(Self.inAll { $0.pick(es: "a", en: "b", ko: "c", zh: "d") } == ["a", "b", "c", "d"])
        #expect(Self.inAll { $0.pick(es: "a", en: "b") } == ["a", "b", "b", "b"])
        #expect(Self.inAll { "\($0.pending)" } == ["es", "en", "en", "en"])
    }

    @Test func quotesPercentAndDecimalMark() {
        #expect(Self.inAll { $0.quoted("x") } == ["«x»", "“x”", "‘x’", "“x”"])
        #expect(Self.inAll { $0.percent(75) } == ["75 %", "75%", "75%", "75%"])
        #expect(Self.inAll(\.decimalMark) == [",", ".", ".", "."])
    }

    @Test func listsJoinAsEachLanguageDoes() {
        #expect(Self.inAll { $0.list([]) } == ["", "", "", ""])
        #expect(Self.inAll { $0.list(["A"]) } == ["A", "A", "A", "A"])
        #expect(Self.inAll { $0.list(["A", "B"]) } == ["A y B", "A and B", "A 및 B", "A和B"])
        #expect(Self.inAll { $0.list(["A", "B", "C"]) } == ["A, B y C", "A, B and C", "A, B 및 C", "A、B和C"])
    }

    @Test func sentencesTakeNoSpaceOnlyAfterChineseFullWidthPunctuation() {
        #expect(Self.inAll { $0.sentences([]) } == ["", "", "", ""])
        #expect(Self.inAll { $0.sentences(["A.", "B."]) } == ["A. B.", "A. B.", "A. B.", "A. B."])
        #expect(AppLanguage.zhHans.sentences(["已保存。", "请重试！", "Saved.", "完成。"]) == "已保存。请重试！Saved. 完成。")
        #expect(AppLanguage.ko.sentences(["저장했습니다.", "다시 시도하십시오."]) == "저장했습니다. 다시 시도하십시오.")
    }

    @Test func localizedCopyFallsBackToEnglish() {
        let copies = [LocalizedCopy(es: "a", en: "b"), LocalizedCopy(es: "a", en: "b", ko: "c", zh: "d")]
        let texts = copies.map { copy in
            Self.inAll { language in AppLanguage.$override.withValue(language) { copy.text } }
        }
        #expect(texts == [["a", "b", "b", "b"], ["a", "b", "c", "d"]])
    }

    @Test func aReasonLosesItsFinalPeriodInEveryScript() {
        #expect(["Error.", "Error...", "错误。", "Error"].map(CapabilityText.withoutFinalPeriod)
            == ["Error", "Error", "错误", "Error"])
    }

    @Test func datesFollowTheLanguage() throws {
        let removal = try Date("2026-12-04T11:30:00Z", strategy: .iso8601)
        let entry = ProviderModelEntry(id: "m", removalDate: removal)
        let until = try #require(Calendar.current.date(bySettingHour: 18, minute: 46, second: 0, of: removal))
        func inAll(_ text: () -> String?) -> [String] {
            Self.inAll { language in AppLanguage.$override.withValue(language) { text() ?? "" } }
        }
        let removals = inAll { ProviderModelListText.deprecation(entry) }
        for (text, date) in zip(removals, ["4 dic 2026", "4 Dec 2026", "2026년 12월 4일", "2026年12月4日"]) {
            #expect(text.contains(date), "\(text)")
        }
        let breaker = inAll { TaskModeText.breakerOpen(destination: "x", until: until, now: until - 60) }
        for (text, time) in zip(breaker, ["18:46", "6:46 PM", "오후 6:46", "18:46"]) {
            #expect(text.contains(time), "\(text)")
        }
        let released = BackgroundRelease(launchID: nil, startedAt: removal, activity: nil, availableBeforeBytes: nil)
        let titles = inAll { BackgroundReleaseText.title(released) }
        for (text, year) in zip(titles, ["dic 2026", "Dec 4, 2026", "2026. 12. 4.", "2026年12月4日"]) {
            #expect(text.contains(year), "\(text)")
        }
    }

    @Test func sameAccessorFollowsTheLanguageOfEachRead() {
        let spanish = AppLanguage.$override.withValue(.es) { ThermalPauseText.title }
        let english = AppLanguage.$override.withValue(.en) { ThermalPauseText.title }
        let spanishAgain = AppLanguage.$override.withValue(.es) { ThermalPauseText.title }
        #expect(spanish != english)
        #expect(spanish == spanishAgain)
    }
}
