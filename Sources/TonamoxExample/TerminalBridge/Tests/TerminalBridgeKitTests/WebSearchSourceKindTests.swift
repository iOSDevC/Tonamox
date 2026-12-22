import Testing
@testable import TerminalBridgeKit

@Suite struct WebSearchSourceKindTests {
    @Test func releaseUsesBraveOnlyWithAKey() {
        #expect(WebSearchSourceKind.current(hasBraveKey: true, isDebugBuild: false) == .brave)
        #expect(WebSearchSourceKind.current(hasBraveKey: false, isDebugBuild: false) == nil)
    }

    @Test func debugPrefersBraveAndFallsBackToSimulated() {
        #expect(WebSearchSourceKind.current(hasBraveKey: true, isDebugBuild: true) == .brave)
        #expect(WebSearchSourceKind.current(hasBraveKey: false, isDebugBuild: true) == .simulated)
    }

    @Test func onlyTheSimulatedSourceIsMarkedSimulated() {
        #expect(WebSearchSourceKind.simulated.isSimulated)
        #expect(!WebSearchSourceKind.brave.isSimulated)
    }

    @Test func deletingTheKeyInReleaseHidesTheToggleAndTurnsSearchOff() {
        let withKey = WebSearchSourceKind.current(hasBraveKey: true, isDebugBuild: false)
        #expect(WebSearchChatPolicy.offersToggle(onChatPage: true, source: withKey))
        #expect(WebSearchChatPolicy.isEffective(stored: true, sourceAvailable: withKey != nil,
            modelBlocksSearch: false))

        let afterDelete = WebSearchSourceKind.current(hasBraveKey: false, isDebugBuild: false)
        #expect(!WebSearchChatPolicy.offersToggle(onChatPage: true, source: afterDelete))
        #expect(!WebSearchChatPolicy.isEffective(stored: true, sourceAvailable: afterDelete != nil,
            modelBlocksSearch: false))
    }

    @Test func addingTheKeyInReleaseShowsTheToggle() {
        let before = WebSearchSourceKind.current(hasBraveKey: false, isDebugBuild: false)
        let after = WebSearchSourceKind.current(hasBraveKey: true, isDebugBuild: false)
        #expect(!WebSearchChatPolicy.offersToggle(onChatPage: true, source: before))
        #expect(WebSearchChatPolicy.offersToggle(onChatPage: true, source: after))
    }

    @Test func toggleStaysOffTheBatteryPageWhateverTheSource() {
        #expect(!WebSearchChatPolicy.offersToggle(onChatPage: false, source: .brave))
        #expect(!WebSearchChatPolicy.offersToggle(onChatPage: false, source: .simulated))
    }

    @Test func approvalScopeSaysHowManySearchesOneYesCovers() {
        #expect(WebSearchChatText.approvalScope(searches: 1)
            == "Esta aprobación cubre 1 búsqueda, solo para este mensaje; el siguiente vuelve a preguntar.")
        #expect(WebSearchChatText.approvalScope(searches: 3)
            == "Esta aprobación cubre 3 búsquedas, solo para este mensaje; el siguiente vuelve a preguntar.")
    }
}
