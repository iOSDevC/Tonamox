import Foundation
import Testing
import TerminalBridgeKit

@Suite("BraveSearchKeyText")
struct BraveSearchKeyTextTests {
    @Test func longKeyShowsOnlyTheLastFourCharacters() {
        let masked = BraveSearchKeyText.masked("BSAabcdefghijklmnop1234")
        #expect(masked == "••••••••1234")
        #expect(!masked.contains("BSA"))
    }

    @Test(arguments: ["", "short", "BSA0123456789ab"])
    func shortKeyShowsBulletsOnly(key: String) {
        #expect(BraveSearchKeyText.masked(key) == "••••••••")
    }

    @Test func surroundingWhitespaceIsIgnored() {
        #expect(BraveSearchKeyText.masked("  BSAabcdefghijklmnop1234\n") == "••••••••1234")
    }

    @Test func consoleLinkPointsAtBravesKeyPage() {
        #expect(BraveSearchKeyText.consoleURL.scheme == "https")
        #expect(BraveSearchKeyText.consoleURL.host == "api-dashboard.search.brave.com")
    }

    @Test func footerSaysWhatLeavesTheDevice() {
        #expect(BraveSearchKeyText.footer.contains("api.search.brave.com"))
        #expect(BraveSearchKeyText.footer.contains("dirección IP"))
        #expect(BraveSearchKeyText.footer.contains("llavero"))
    }

    @Test func footerDoesNotPromiseAPromptPerSearch() {
        #expect(!BraveSearchKeyText.footer.contains("en cada búsqueda"))
        #expect(BraveSearchKeyText.footer.contains("cada aprobación cubre"))
    }

    @Test func keychainAccountDoesNotCollideWithProviders() {
        let accounts = Set(ProviderPreset.all.map(\.keychainAccount) + [CustomProvider.keychainAccount])
        #expect(!accounts.contains(BraveSearchKeyText.keychainAccount))
    }
}
