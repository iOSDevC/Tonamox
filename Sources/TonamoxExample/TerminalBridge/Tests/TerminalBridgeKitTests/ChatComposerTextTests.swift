import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct ChatComposerTextTests {
    @Test func selectorReferencePointsAtTheTitleNotAtSend() {
        #expect(ModelPickerText.chipReference.contains("título"))
        #expect(!ModelPickerText.chipReference.contains(ChatComposerText.send))
    }

    @Test func noModelsTextNamesTheSelectorAndTheExploreRow() {
        #expect(ChatComposerText.noModels.contains(ModelPickerText.chipReference))
        #expect(ChatComposerText.noModels.contains("«" + ModelBrowserText.explore + "»"))
        #expect(!ChatComposerText.noModels.contains("Buscar modelos"))
    }

    @Test func arrivalsBadgeAppendsTheReviewWord() {
        #expect(ChatComposerText.arrivalsBadge("2 salidas recibidas") == "2 salidas recibidas: revisar")
    }

    @Test func sheetCopyIsSingleLineSpanish() {
        let texts = [
            ChatComposerText.placeholder, ChatComposerText.intro, ChatComposerText.noModels, ChatComposerText.addTitle,
            ChatComposerText.addHint, ChatComposerText.pasteTitle, ChatComposerText.pasteDetail,
            ChatComposerText.pasteHint, ChatComposerText.cleanupTitle, ChatComposerText.cleanupDetail,
            ChatComposerText.arrivalsHint,
        ]
        #expect(texts.allSatisfy { !$0.isEmpty && !$0.contains("\n") })
        #expect(ChatComposerText.intro.hasPrefix("Pide lo que quieres hacer en la terminal"))
        #expect(ChatComposerText.placeholder == "Pide una orden…")
    }

    @Test func symbolsAreSet() {
        let symbols = [
            ChatComposerText.sendSymbol, ChatComposerText.stopSymbol, ChatComposerText.addSymbol,
            ChatComposerText.pasteSymbol, ChatComposerText.cleanupSymbol, ModelBrowserText.filesSymbol,
        ]
        #expect(symbols.allSatisfy { !$0.isEmpty })
    }
}

@Suite struct ModelFilesPageTextTests {
    @Test func titleMentionsDebugOnlyWhenThereAreDebugEngines() {
        #expect(ModelBrowserText.filesPageTitle(hasDebug: true) == "Archivos y depuración")
        #expect(ModelBrowserText.filesPageTitle(hasDebug: false) == ModelBrowserText.filesSection)
        #expect(ModelBrowserText.filesPageDetail(hasDebug: true).contains("depuración"))
        #expect(!ModelBrowserText.filesPageDetail(hasDebug: false).contains("depuración"))
    }
}
