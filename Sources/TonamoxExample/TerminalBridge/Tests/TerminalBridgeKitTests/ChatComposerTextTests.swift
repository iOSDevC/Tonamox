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

    @Test func eachDisabledControlSaysWhatTheModelTestsBlock() {
        let texts = { (ChatComposerText.modelTestsRunning, ChatComposerText.modelTestsBlockImages) }
        let spanish = AppLanguage.$override.withValue(.es, operation: texts)
        let english = AppLanguage.$override.withValue(.en, operation: texts)
        #expect(spanish.0 == "Las pruebas del modelo están en curso. Podrás enviar cuando terminen.")
        #expect(spanish.1 == "Las pruebas del modelo están en curso. Podrás añadir imágenes cuando terminen.")
        #expect(english.0 == "The model's tests are running. You can send when they finish.")
        #expect(english.1 == "The model's tests are running. You can add images when they finish.")
    }

    @Test func symbolsAreSet() {
        let symbols = [
            ChatComposerText.sendSymbol, ChatComposerText.stopSymbol, ChatComposerText.addSymbol,
            ChatComposerText.pasteSymbol, ChatComposerText.cleanupSymbol, ModelBrowserText.filesSymbol,
        ]
        #expect(symbols.allSatisfy { !$0.isEmpty })
    }
}

@Suite struct ChatTurnEndingTests {
    private func spoken(_ ending: ChatTurnEnding, _ subject: ChatTurnEnding.Subject = .reply)
        -> (es: String, en: String) {
        (AppLanguage.$override.withValue(.es) { ending.announcement(for: subject) },
         AppLanguage.$override.withValue(.en) { ending.announcement(for: subject) })
    }

    @Test func eachEndingHasOneSentence() {
        #expect(spoken(.answered) == ("Respuesta terminada.", "Reply finished."))
        #expect(spoken(.empty) == ("La respuesta llegó vacía.", "The reply came back empty."))
        #expect(spoken(.stopped) == ("Respuesta detenida.", "Reply stopped."))
        #expect(spoken(.interrupted) == ("Respuesta interrumpida.", "Reply interrupted."))
        #expect(spoken(.failed("Falló.", leftText: false)) == ("Sin respuesta: Falló.", "No reply: Falló."))
        #expect(spoken(.failed("Falló.", leftText: true))
            == ("La respuesta se cortó por un error: Falló.", "The reply was cut off by an error: Falló."))
    }

    @Test func aTaskIsNamedAsATask() {
        #expect(spoken(.answered, .task) == ("Tarea terminada.", "Task finished."))
        #expect(spoken(.empty, .task) == ("La tarea terminó sin texto.", "The task finished without text."))
        #expect(spoken(.stopped, .task) == ("Tarea detenida.", "Task stopped."))
        #expect(spoken(.interrupted, .task) == ("Tarea interrumpida.", "Task interrupted."))
        #expect(spoken(.failed("Falló.", leftText: false), .task)
            == ("Tarea sin respuesta: Falló.", "Task without a reply: Falló."))
        #expect(spoken(.failed("Falló.", leftText: true), .task)
            == ("La tarea terminó con un error: Falló.", "The task ended with an error: Falló."))
    }

    @Test func aLongErrorIsShortenedToOneLine() {
        let error = "Error 500\n\n" + String(repeating: "palabra ", count: 100)
        let text = spoken(.failed(error, leftText: false)).es
        #expect(text.hasPrefix("Sin respuesta: Error 500 palabra "))
        #expect(text.hasSuffix("…"))
        #expect(text.count <= "Sin respuesta: ".count + ChatTurnEnding.maximumReasonCharacters + 1)
        #expect(!text.contains("\n"))
    }

    @Test func howATurnEndedDecidesItsSentence() {
        func ending(_ answer: String, _ stop: ChatTurnEnding.Stop? = nil, _ failure: String? = nil) -> ChatTurnEnding {
            ChatTurnEnding(answer: answer, stop: stop, failure: failure)
        }
        #expect(ending("hola") == .answered)
        #expect(ending(" \n") == .empty)
        #expect(ending("hola", .user) == .stopped)
        #expect(ending("", .interruption) == .interrupted)
        #expect(ending("hola", nil, "x") == .failed("x", leftText: true))
        #expect(ending("", nil, "x") == .failed("x", leftText: false))
    }
}

@Suite struct TurnAnnouncementsTests {
    @Test func aTurnThatEndsOnScreenIsSpokenAtOnceAndOnce() {
        var announcements = TurnAnnouncements()
        #expect(announcements.ended("Respuesta interrumpida.", isAppActive: true) == "Respuesta interrumpida.")
        #expect(announcements.returnedToApp() == nil)
    }

    @Test func aTurnThatEndsAwayFromTheAppIsSpokenOnReturn() {
        var announcements = TurnAnnouncements()
        #expect(announcements.ended("Respuesta interrumpida.", isAppActive: false) == nil)
        #expect(announcements.returnedToApp() == "Respuesta interrumpida.")
        #expect(announcements.returnedToApp() == nil)
    }

    @Test func aLaterEndingReplacesTheOneThatWaits() {
        var announcements = TurnAnnouncements()
        _ = announcements.ended("a", isAppActive: false)
        #expect(announcements.ended("b", isAppActive: true) == "b")
        #expect(announcements.returnedToApp() == nil)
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
