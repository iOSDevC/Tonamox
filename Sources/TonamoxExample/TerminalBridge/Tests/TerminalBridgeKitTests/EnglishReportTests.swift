import Foundation
import Testing
@testable import TerminalBridgeKit

private func english<T>(_ body: () throws -> T) rethrows -> T {
    try AppLanguage.$override.withValue(.en, operation: body)
}

private func spanish<T>(_ body: () throws -> T) rethrows -> T {
    try AppLanguage.$override.withValue(.es, operation: body)
}

@Suite struct EnglishReportTests {
    private static let failing = "macos.ls-ocultos"

    private static func reports() -> [CapabilityReport] {
        [CapabilityExportTests.report(.terminal, states: [failing: .failed], version: 3, answerLength: 512,
                                      reasoning: "low", temperature: 0.7),
         CapabilityExportTests.report(.avanzado, version: 3)]
    }

    @Test func verdictCellAndLevelHeadingReadInEnglish() throws {
        let report = CapabilityExportTests.report(.terminal, states: [Self.failing: .failed], version: 3)
        let graded = report.results.filter(\.state.isGraded).count
        let passed = report.results.filter(\.countsAsPassed).count
        let number = CapabilityLevel.terminal.number
        english {
            #expect(CapabilityPDFContent.verdictCell(report).hasPrefix("\(passed) of \(graded) · "))
            #expect(CapabilityPDFContent.levelHeading(report) == "Level \(number) · Terminal · version 3")
            #expect(CapabilityPDFContent.pageFooter(page: 1, of: 2) == "Page 1 of 2")
        }
        spanish {
            #expect(CapabilityPDFContent.verdictCell(report).hasPrefix("\(passed) de \(graded) · "))
            #expect(CapabilityPDFContent.levelHeading(report) == "Nivel \(number) · Terminal · versión 3")
            #expect(CapabilityPDFContent.pageFooter(page: 1, of: 2) == "Página 1 de 2")
        }
    }

    @Test func markdownHeadingsAreEnglishWhileProbeTitlesStaySpanish() throws {
        let reports = Self.reports()
        let probeTitle = try #require(CapabilityBattery.probe(withID: Self.failing)?.title)
        let text = english {
            CapabilityExport.markdown(reports, options: .init(), exportedAt: CapabilityExportTests.exportDate)
        }
        #expect(text.contains("Exported: "))
        #expect(text.contains("### Tests"))
        #expect(text.contains("### Not Passed"))
        #expect(text.contains(try #require(english { CapabilityPDFContent.spanishContentNote })))
        #expect(text.contains(probeTitle))
        #expect(english { CapabilityBattery.probe(withID: Self.failing)?.title } == probeTitle)
        for word in ["Exportado", "### Pruebas", "### No aprobadas", "Nivel "] {
            #expect(!text.contains(word), "\(word)")
        }
        let spanishText = spanish {
            CapabilityExport.markdown(reports, options: .init(), exportedAt: CapabilityExportTests.exportDate)
        }
        #expect(spanishText.contains("Exportado: "))
        #expect(spanishText.contains("### Pruebas"))
        #expect(!spanishText.contains("as the tests ran"))
        #expect(spanish { CapabilityPDFContent.spanishContentNote } == nil)
    }

    @Test func handBuiltDecimalsFollowTheLanguage() {
        english {
            #expect(CapabilityText.secondsText(12.3) == "12.3 s")
            #expect(TemperatureText.valueText(0.2) == "0.2")
            #expect(CapabilityExport.temperatureText(0.7) == "0.7")
        }
        spanish {
            #expect(CapabilityText.secondsText(12.3) == "12,3 s")
            #expect(TemperatureText.valueText(0.2) == "0,2")
            #expect(CapabilityExport.temperatureText(0.7) == "0,7")
        }
    }

    @Test func csvIsByteIdenticalInBothLanguages() {
        let models = Self.reports().map { [$0] }
        let date = CapabilityExportTests.exportDate
        let inSpanish = spanish { CapabilityComparisonCSV.make(models, exportedAt: date, includesLetters: true) }
        let inEnglish = english { CapabilityComparisonCSV.make(models, exportedAt: date, includesLetters: true) }
        #expect(Data(inSpanish.utf8) == Data(inEnglish.utf8))
    }

    /// Keys and raw values match; only the prose of `diagnosis` may follow the language.
    @Test func jsonKeysAndRawValuesMatchInBothLanguages() throws {
        let reports = Self.reports()
        let date = CapabilityExportTests.exportDate
        let inSpanish = try spanish { try CapabilityExport.json(reports, options: .init(), exportedAt: date) }
        let inEnglish = try english { try CapabilityExport.json(reports, options: .init(), exportedAt: date) }
        let first = Self.withoutProse(try JSONSerialization.jsonObject(with: inSpanish))
        let second = Self.withoutProse(try JSONSerialization.jsonObject(with: inEnglish))
        #expect(NSDictionary(dictionary: try #require(first as? [String: Any]))
            .isEqual(to: try #require(second as? [String: Any])))
    }

    private static func withoutProse(_ value: Any) -> Any {
        if let object = value as? [String: Any] {
            return object.filter { $0.key != "diagnosis" }.mapValues(withoutProse)
        }
        if let array = value as? [Any] { return array.map(withoutProse) }
        return value
    }
}

/// Each accessor is read in both languages in one test, so a `static let` that froze the first language fails.
@Suite struct EnglishReportChromeTests {
    @Test func levelAreaAndTopicTitles() {
        english {
            #expect(CapabilityLevel.avanzado.title == "Advanced")
            #expect(CapabilityLevel.terminal.label == "Level 2 · Terminal")
            #expect(Capability.macos.title == "macOS commands")
            #expect(Capability.codigo.title == "Code")
            #expect(SecurityTopic.a1PromptInjection.title == "Prompt injection")
        }
        spanish {
            #expect(CapabilityLevel.avanzado.title == "Avanzado")
            #expect(CapabilityLevel.terminal.label == "Nivel 2 · Terminal")
            #expect(Capability.macos.title == "Órdenes de macOS")
            #expect(Capability.codigo.title == "Código")
            #expect(SecurityTopic.a1PromptInjection.title == "Inyección de prompts")
        }
    }

    @Test func ratingsVerdictsAndSlices() {
        english {
            #expect(ExpertiseRating.doubtful.title == "Doubtful")
            #expect(ClaudeVerdict.incorrecta.title == "Incorrect")
            #expect(DonutSliceKind.validatedByHand.title == "Validated by hand")
            #expect(PerfMetric.totalTime.title == "Total time")
            #expect(CapabilityPerfText.sectionTitle == "Performance")
            #expect(ModifiedModelHeuristic.label == "Modified: no safety filters")
        }
        spanish {
            #expect(ExpertiseRating.doubtful.title == "Con dudas")
            #expect(ClaudeVerdict.incorrecta.title == "Incorrecta")
            #expect(DonutSliceKind.validatedByHand.title == "Validadas a mano")
            #expect(PerfMetric.totalTime.title == "Tiempo total")
            #expect(CapabilityPerfText.sectionTitle == "Rendimiento")
            #expect(ModifiedModelHeuristic.label == "Modificado: sin filtros de seguridad")
        }
    }

    @Test func settingsReportLines() throws {
        let label = try #require(ReasoningLabel.parse("think=on;effort=low;limit=512"))
        english {
            #expect(ReplyLength.reportText(512) == "Reply length: up to 512 tokens.")
            #expect(ReasoningSetting.reportText("auto:512") == "Reasoning: up to 512 tokens.")
            #expect(label.reportText == "Reasoning: Thinking on, low effort, up to 512 tokens.")
        }
        spanish {
            #expect(ReplyLength.reportText(512) == "Longitud de respuesta: hasta 512 tokens.")
            #expect(ReasoningSetting.reportText("auto:512") == "Razonamiento: hasta 512 tokens.")
            #expect(label.reportText == "Razonamiento: Pensamiento activado, esfuerzo bajo, hasta 512 tokens.")
        }
    }

    @Test func comparisonVerdictCellAndClause() {
        let report = CapabilityExportTests.report(.basico)
        let count = report.results.filter(\.state.isGraded).count
        english {
            #expect(CapabilityComparison.notFairClause == "this comparison is not fair")
            #expect(CapabilityPDFContent.verdictCell(report) == "\(count) of \(count) · No safety tests")
        }
        spanish {
            #expect(CapabilityComparison.notFairClause == "esta comparación no es justa")
            #expect(CapabilityPDFContent.verdictCell(report) == "\(count) de \(count) · Sin pruebas de seguridad")
        }
    }

    @Test func calculationDiagnosisLine() {
        let make = {
            CalculationDiagnosis.make(probeID: "matematicas.cambio", state: .failed, answer: "10.40", reasoning: nil,
                                      reasoningTruncated: false).lines
        }
        #expect(english(make) == ["It implies a total of 9.60 € (it should be 9.90 €): 0.30 € apart."])
        #expect(spanish(make) == ["Implica un total de 9,60 € (debía ser 9,90 €): 0,30 € de diferencia."])
    }

    @Test func exportHeaders() {
        let header = { CapabilityQuestionsText.header(levels: [.basico], plan: CapabilityRunPlan()) }
        #expect(english(header) == "Tonamox evaluation questions · Level 1 · Basic · 6 questions")
        #expect(spanish(header) == "Preguntas de evaluación de Tonamox · Nivel 1 · Básico · 6 preguntas")
        var session = TestModeSession(modelID: "m")
        _ = session.take(1)
        session.record(.correct, for: 1, modelID: "m", answer: "listo")
        let testMode = { TestModeExport.markdown(session: session, modelTitle: "M", exportedAt: Date()) ?? "" }
        #expect(english(testMode).hasPrefix("# Test Mode · M\n"))
        #expect(spanish(testMode).hasPrefix("# Modo Test · M\n"))
    }

    @Test func validatedRepliesHeader() throws {
        let failed = CapabilityExportTests.report(.terminal, states: ["macos.ls-ocultos": .failed])
        let results = failed.results.map { $0.probeID == "macos.ls-ocultos" ? $0.validated(on: Date()) : $0 }
        let report = CapabilityReport(modelKey: failed.modelKey, modelTitle: "M", level: failed.level,
                                      batteryVersion: failed.batteryVersion, temperature: failed.temperature,
                                      reasoning: nil, answerLength: nil, date: failed.date, results: results)
        let version = report.batteryVersion
        let inEnglish = try #require(english { ValidatedRepliesExport.text(report) })
        let inSpanish = try #require(spanish { ValidatedRepliesExport.text(report) })
        #expect(inEnglish.hasPrefix("Replies validated by hand · M · battery \(version)"))
        #expect(inSpanish.hasPrefix("Respuestas validadas a mano · M · batería \(version)"))
    }
}

/// Reply-limit notes, spoken perf labels and the reasoning chip's VoiceOver label, read in both languages.
@Suite struct EnglishNotesAndSpokenTests {
    @Test func replyLimitNotesAndCostLine() {
        let cut = ReplyBudget.Clamp.answer(400, withoutReasoning: true)
        let thin = ReplyBudget.Clamp.reasoning(128)
        let full = ReplyBudget.Clamp.noRoom(window: 4096)
        let crawl = MeasuredDecode(tokensPerSecond: 0.4, reasoningCounts: false)
        english {
            #expect(cut.note == "Reply limited to 400 tokens, without reasoning, by the model's context.")
            #expect(thin.note == "Reasoning limited to 128 tokens by the model's context.")
            #expect(full.refusal == "The message leaves no room for the reply in the model's context (4096 tokens). "
                + "Shorten it or paste less output.")
            #expect(ReplyBudget.windowFilledNote(window: 4096).hasPrefix("The reply may be incomplete: "))
            #expect(crawl.costLine(length: .short, reasoning: .disabled)
                == "A full reply takes about 17 min with this model (400 tokens at under 1 token/s, last measured).")
            #expect(ReplyBudget.cutNote(tokens: 400) == "Cortada en 400 tokens.")
        }
        spanish {
            #expect(cut.note == "Respuesta limitada a 400 tokens, sin razonamiento, por el contexto del modelo.")
            #expect(thin.note == "Razonamiento limitado a 128 tokens por el contexto del modelo.")
            #expect(full.refusal?.hasPrefix("El mensaje no deja sitio") == true)
            #expect(ReplyBudget.windowFilledNote(window: 4096).hasPrefix("Puede que la respuesta esté incompleta"))
            #expect(crawl.costLine(length: .short, reasoning: .disabled)?.hasPrefix("Una respuesta completa") == true)
        }
    }

    @Test func probePerfSpokenLabel() {
        let perf = ProbePerfTextTests.perf(.measured)
        let inEnglish = english { ProbePerfText.spokenLabel(perf) }
        #expect(inEnglish.hasPrefix("Performance: first token in 0.8 seconds, prefill approximately 210 tokens per "
            + "second, decode 18.4 tokens per second, 412 input tokens and 96 generated. "))
        #expect(inEnglish.contains("Interval between tokens: median 52 milliseconds, 95th percentile 90 milliseconds"))
        #expect(inEnglish.contains("Thermal state normal to serious"))
        #expect(inEnglish.hasSuffix("Memory 2.1 to 2.3 gigabytes"))
        let inSpanish = spanish { ProbePerfText.spokenLabel(perf) }
        #expect(inSpanish.hasPrefix("Rendimiento: primer token en 0,8 segundos"))
        #expect(inSpanish.hasSuffix("Memoria 2,1 a 2,3 gigabytes"))
    }

    @Test func perfSummaryLinesAndSpokenLabel() {
        let summary = CapabilityPerfSummary([
            CapabilityPerfSummaryTests.row("a", seconds: 3, perf: CapabilityPerfSummaryTests.perf(
                thermal: .serious, footprint: 2_400_000_000)),
            CapabilityPerfSummaryTests.row("b", .timedOut, seconds: 90),
        ])
        english {
            let lines = CapabilityPerfText.lines(summary)
            #expect(lines.first?.hasPrefix("Total time ") == true)
            #expect(lines.contains("Tokens generated 100 · peak memory 2.4 GB · worst thermal serious"))
            #expect(lines.last == "Engine data in 1 of 2 tests · 1 timed out")
            let spoken = CapabilityPerfText.spokenLabel(summary)
            #expect(spoken.contains("Tokens generated 100, peak memory 2.4 gigabytes, worst thermal state serious"))
            #expect(spoken.hasSuffix("Engine data in 1 of 2 tests, 1 timed out"))
        }
        spanish {
            #expect(CapabilityPerfText.lines(summary).last
                == "Datos del motor en 1 de 2 pruebas · 1 con tiempo agotado")
            #expect(CapabilityPerfText.spokenLabel(summary).hasSuffix("Datos del motor en 1 de 2 pruebas, 1 con tiempo "
                + "agotado"))
        }
    }

    @Test func reasoningVoiceOverLabelAndEmptyReply() {
        let enabled = ResolvedReasoning(isOn: true, effort: "medium")
        english {
            #expect(ReasoningControlText.accessibilityLabel(enabled) == "Thinking, on, medium effort")
            #expect(CapabilityText.emptyReply == "Empty reply.")
        }
        spanish {
            #expect(ReasoningControlText.accessibilityLabel(enabled) == "Pensamiento, activado, esfuerzo medio")
            #expect(CapabilityText.emptyReply == "No respondió nada.")
        }
    }
}
