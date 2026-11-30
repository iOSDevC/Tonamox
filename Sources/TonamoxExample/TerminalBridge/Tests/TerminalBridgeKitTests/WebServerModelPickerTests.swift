import Testing
import TerminalBridgeKit

@Suite struct WebServerModelPickerTests {
    private static let everySource: [ModelEngineSource] = [
        .mlx, .gguf, .apple, .cloudPreset(.anthropic), .compatibleServer(isLocalNetwork: true),
        .compatibleServer(isLocalNetwork: false), .compatibleServer(isLocalNetwork: nil), .echo
    ]

    @Test func onlyOnDeviceEnginesAreServable() {
        let servable = Self.everySource.filter(\.isServableByWebServer)
        #expect(servable == [.mlx, .gguf, .apple])
    }

    @Test func listKeepsOrderAndDropsRemoteAndEcho() {
        let listed = WebServerModelPicker.servable(Self.everySource, source: { $0 }, appleIsServable: true)
        #expect(listed == [.mlx, .gguf, .apple])
    }

    @Test func listLeavesAppleOutWhenItCannotBeServed() {
        let listed = WebServerModelPicker.servable(Self.everySource, source: { $0 }, appleIsServable: false)
        #expect(listed == [.mlx, .gguf])
    }

    @Test func listOfOnlyRemoteEnginesIsEmpty() {
        let remote: [ModelEngineSource] = [.cloudPreset(.openAI), .compatibleServer(isLocalNetwork: true)]
        #expect(WebServerModelPicker.servable(remote, source: { $0 }, appleIsServable: true).isEmpty)
    }

    @Test func loadingWinsOverEveryOtherState() {
        #expect(ServedModelRowState(isRunning: false, isLoading: true, servedID: nil, selectedID: "a") == .loading)
        #expect(ServedModelRowState(isRunning: true, isLoading: true, servedID: "a", selectedID: "a") == .loading)
    }

    @Test func stoppedServerChoosesWhatWillBeServed() {
        #expect(ServedModelRowState(isRunning: false, isLoading: false, servedID: nil, selectedID: "a")
            == .beforeStart)
        #expect(WebServerModelPicker.rowTitle(.beforeStart) == "Modelo que se servirá")
    }

    @Test func runningServerServesOnlyWhenServedMatchesSelection() {
        #expect(ServedModelRowState(isRunning: true, isLoading: false, servedID: "a", selectedID: "a") == .serving)
        #expect(ServedModelRowState(isRunning: true, isLoading: false, servedID: "a", selectedID: "b") == .notServed)
        #expect(ServedModelRowState(isRunning: true, isLoading: false, servedID: nil, selectedID: "a") == .notServed)
        #expect(ServedModelRowState(isRunning: true, isLoading: false, servedID: nil, selectedID: nil) == .notServed)
        #expect(WebServerModelPicker.rowTitle(.serving) == "Modelo servido")
        #expect(WebServerModelPicker.rowTitle(.loading) == "Modelo servido")
    }

    @Test func statusLineShowsProgressWhileLoading() {
        #expect(WebServerModelPicker.statusLine(.loading, progress: "Cargando 40 %") == "Cargando 40 %")
        #expect(WebServerModelPicker.statusLine(.loading, progress: "") == WebServerModelPicker.defaultLoadingText)
        #expect(WebServerModelPicker.statusLine(.serving, progress: "x") == nil)
        #expect(WebServerModelPicker.statusLine(.beforeStart, progress: "x") == nil)
        #expect(WebServerModelPicker.statusLine(.notServed, progress: "") != nil)
    }

    @Test func spokenLabelNamesModelSafetyMarkAndProgress() {
        let label = WebServerModelPicker.accessibilityLabel(
            state: .loading, modelTitle: "Qwen3 4B", safetyFiltersRemoved: true, progress: "Cargando 40 %")
        #expect(label == "Modelo servido, Qwen3 4B, " + ModifiedModelHeuristic.label + ", Cargando 40 %")
        let none = WebServerModelPicker.accessibilityLabel(
            state: .beforeStart, modelTitle: nil, safetyFiltersRemoved: false, progress: "")
        #expect(none == "Modelo que se servirá, Ninguno")
    }

    @Test func hintSaysTheChatChangesTooAndTestsBlock() {
        #expect(WebServerModelPicker.accessibilityHint(.beforeStart, isRunningCapabilityTests: false).contains("chat"))
        #expect(WebServerModelPicker.accessibilityHint(.serving, isRunningCapabilityTests: false).contains("chat"))
        #expect(WebServerModelPicker.accessibilityHint(.serving, isRunningCapabilityTests: true)
            == ModelPickerText.runningTestsFooter)
        #expect(WebServerModelPicker.accessibilityHint(.loading, isRunningCapabilityTests: false)
            != WebServerModelPicker.accessibilityHint(.serving, isRunningCapabilityTests: false))
    }

    @Test func footerIsOneSpanishSentenceAboutTheSharedChoice() {
        let footer = WebServerModelPicker.sharedSelectionFooter
        #expect(footer.contains("chat"))
        #expect(!footer.contains("\n"))
        #expect(WebServerModelPicker.listFooter.hasSuffix(footer))
        #expect(WebServerModelPicker.emptyList.contains(ModelPickerText.chipReference))
    }
}
