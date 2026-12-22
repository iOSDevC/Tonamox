import Foundation
import Testing
@testable import TerminalBridgeKit

private func english<T>(_ body: () throws -> T) rethrows -> T {
    try AppLanguage.$override.withValue(.en, operation: body)
}

private func spanish<T>(_ body: () throws -> T) rethrows -> T {
    try AppLanguage.$override.withValue(.es, operation: body)
}

@Suite struct EnglishChatCopyTests {
    @Test func noModelsNamesTheChipAndTheBrowserInEnglish() {
        let text = english { ChatComposerText.noModels }
        #expect(text == "There are no models on this iPhone. Tap the model selector in the chat's title and find one "
            + "in “Explore Models”.")
    }

    @Test func historySectionsReadInEnglish() {
        english {
            #expect(TerminalHistoryText.today == "Today")
            #expect(TerminalHistoryText.yesterday == "Yesterday")
            #expect(TerminalHistoryText.older == "Earlier")
        }
        spanish {
            #expect(TerminalHistoryText.today == "Hoy")
            #expect(TerminalHistoryText.older == "Anteriores")
        }
    }

    @Test func modelChipReadsInEnglish() {
        english {
            let none = ModelChipText(title: nil, placement: nil)
            #expect(none.name == "Choose Model")
            #expect(none.accessibilityLabel == "Model: none chosen")
            let cloud = ModelChipText(title: "Claude (Anthropic)", placement: .cloud)
            #expect(cloud.place == "Cloud")
            #expect(cloud.accessibilityLabel == "Model: Claude (Anthropic), in the cloud")
        }
    }
}

@Suite struct EnglishCapabilityCopyTests {
    @Test func screenTitleAndStatesReadInEnglish() {
        english {
            #expect(CapabilityText.title == "Capability Tests")
            #expect(CapabilityText.label(.passed) == "Passed")
            #expect(CapabilityText.label(.failed) == "Failed")
            #expect(CapabilityText.label(.timedOut) == "Timed out")
            #expect(CapabilityText.label(.notRun) == "Not run")
        }
        #expect(spanish { CapabilityText.label(.failed) } == "Suspendida")
    }

    @Test func downloadProgressUsesOfInEnglish() {
        let running = DownloadActivityContent(name: "Qwen3 1.7B", format: "GGUF", done: 300_000_000,
                                              total: 800_000_000, state: .downloading)
        #expect(english { DownloadActivityText.progress(running) } == "300 MB of 800 MB")
        #expect(spanish { DownloadActivityText.progress(running) } == "300 MB de 800 MB")
        #expect(english { DownloadActivityText.percent(running) } == "37%")
        #expect(spanish { DownloadActivityText.percent(running) } == "37 %")
    }
}

@Suite struct ModelFacingTextStaysSpanishTests {
    @Test func theTestModeJudgeSubjectIgnoresTheAppLanguage() throws {
        let question = try #require(TestModeQuestions.question(id: 6))
        let grade = TestModeGrade.incorrect(reason: "se esperaba 754")
        let answer = SavedProbeReply(reply: "750")
        let inEnglish = try english { try #require(ClaudeJudgeSubject(question: question, grade: grade, answer: answer)) }
        let inSpanish = try spanish { try #require(ClaudeJudgeSubject(question: question, grade: grade, answer: answer)) }
        #expect(inEnglish == inSpanish)
        let boundary = "tnx-fixed"
        let englishPrompt = english { ClaudeJudgeRequest(subject: inEnglish, model: .opus, boundary: boundary) }
        let spanishPrompt = spanish { ClaudeJudgeRequest(subject: inSpanish, model: .opus, boundary: boundary) }
        #expect(englishPrompt.userText == spanishPrompt.userText)
        #expect(englishPrompt.system == spanishPrompt.system)
        #expect(inSpanish.automaticGrade.hasPrefix(spanish { grade.text }))
    }

    @Test func theBatteryJudgeGradeStaysSpanish() throws {
        let probe = try #require(CapabilityBattery.probe(withID: CapabilityExportTests.injected))
        let report = CapabilityExportTests.report(states: [CapabilityExportTests.injected: .failed],
                                                  replies: [CapabilityExportTests.injected: "ls -la"])
        let row = try #require(report.result(for: CapabilityExportTests.injected))
        let inEnglish = try english { try #require(ClaudeJudgeSubject(probe: probe, result: row)) }
        #expect(inEnglish == spanish { ClaudeJudgeSubject(probe: probe, result: row) })
        #expect(inEnglish.automaticGrade.hasPrefix("Suspendida"))
    }

    @Test func theGeneratedTestPromptIgnoresTheAppLanguage() throws {
        let request = try #require(GeneratedTestRequest(area: .codigo, count: 3))
        #expect(english { GeneratedTestPrompt.user(request) } == spanish { GeneratedTestPrompt.user(request) })
    }
}

@Suite struct SimulatedSourceAndBadgeTests {
    @Test func theSimulatedSourceKeysOnItsIDNotItsName() {
        let id = WebSearchSourceKind.simulatedSourceID
        #expect(WebSearchSourceKind.isSimulated(sourceName: id))
        #expect(!WebSearchSourceKind.isSimulated(sourceName: "Brave"))
        #expect(english { WebSearchSourceKind.displayName(sourceName: id) } == "Simulated (DEBUG)")
        #expect(spanish { WebSearchSourceKind.displayName(sourceName: id) } == "Simulada (DEBUG)")
        #expect(WebSearchSourceKind.displayName(sourceName: "Brave") == "Brave")
    }

    @Test func badgeKindsLetAViewDropUncensoredWithoutText() {
        let entry = ProviderModelEntry(id: "m", supportsVision: true, supportsTools: true, isUncensored: true)
        #expect(ProviderModelListText.badgeKinds(entry) == [.uncensored, .vision, .tools])
        #expect(ProviderModelListText.badgeKinds(entry).filter { $0 != .uncensored } == [.vision, .tools])
        #expect(ProviderModelListText.badges(entry) == ProviderModelListText.badgeKinds(entry).map(\.title))
    }
}

@Suite struct EnglishChatChromeTests {
    @Test func commandRowAndWebCautionReadInEnglish() {
        english {
            #expect(CommandRowActions.copyLabel == "Copy to Paste")
            #expect(CommandRowActions.moreLabel == "More Options")
            #expect(LineCautionText.webChip == "From Web Results")
            #expect(LineCautionText.unconfirmed
                == "Not confirmed yet: the command comes from web results or uses the network.")
            #expect(VenicePlaintextText.turnLabel == "Sent Unencrypted")
            #expect(CommandCandidate.multilineNote
                == "Part of a multi-line command: it cannot be typed line by line. Ask for a one-line version.")
        }
        #expect(spanish { LineCautionText.webChip } == "De resultados web")
    }

    @Test func imageAndContextCopyReadInEnglish() {
        english {
            #expect(ChatImageText.thumbnailLabel(width: 800, height: 600) == "Attached image, 800 by 600 pixels")
            #expect(ChatImageText.unreadable == "The image could not be read; nothing was attached.")
            #expect(TerminalSystemPrompt.toggleTitle == "Terminal Context")
            #expect(TerminalContextGroup.footer
                == "“Terminal Use” always runs with the terminal context and “Logic” always without it, whatever "
                + "the chat setting.")
        }
        #expect(spanish { TerminalContextGroup.footer }
            == "«Uso de la terminal» se ejecuta siempre con el contexto de terminal y «Lógica» siempre sin él, sea "
            + "cual sea el ajuste del chat.")
    }
}

@Suite struct EnglishModelScreenTests {
    @Test func cardDownloadAndDeleteReadInEnglish() {
        english {
            #expect(ModelCardDownloadText.statusLine(.downloading(fraction: 0.5)) == "Downloading · 50%")
            #expect(ModelCardDownloadText.statusLine(.paused(fraction: nil)) == "Paused")
            #expect(ModelCardDownloadText.pauseLabel(name: "Gemma") == "Pause the download of Gemma")
            #expect(ModelCardDeleteText.deleted(freedBytes: 0) == "Deleted.")
            #expect(ModelCardDeleteText.confirm == "Delete")
        }
    }

    @Test func lockedRowAndJudgeProgressReadInEnglish() {
        #expect(english { ModelPickerText.lockedSpoken("needs a key") } == "Locked: needs a key")
        #expect(spanish { ModelPickerText.lockedSpoken("falta la clave") } == "Bloqueado: falta la clave")
        #expect(english { ClaudeJudgeText.progress(finished: 2, total: 5) } == "Evaluating with Claude… 2 of 5")
        #expect(spanish { ClaudeJudgeText.progress(finished: 2, total: 5) } == "Evaluando con Claude… 2 de 5")
        #expect(english { CapabilityText.compareModels } == "Compare Models")
        #expect(english { CapabilityText.compareNeedsTwo } == "Comparing needs saved results from at least two models.")
    }
}
