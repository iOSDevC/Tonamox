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
    }

    @Test func sameAccessorFollowsTheLanguageOfEachRead() {
        let spanish = AppLanguage.$override.withValue(.es) { ThermalPauseText.title }
        let english = AppLanguage.$override.withValue(.en) { ThermalPauseText.title }
        let spanishAgain = AppLanguage.$override.withValue(.es) { ThermalPauseText.title }
        #expect(spanish != english)
        #expect(spanish == spanishAgain)
    }
}
