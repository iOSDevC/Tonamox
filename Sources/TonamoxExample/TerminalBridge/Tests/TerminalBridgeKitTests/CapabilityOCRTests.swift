import Foundation
import Testing
@testable import TerminalBridgeKit

private func cases(_ probe: String, _ expected: ProbeOutcome, _ replies: [String]) -> [GraderCase] {
    replies.map { GraderCase(probe: probe, reply: $0, expected: expected) }
}

private let ocrCases: [GraderCase] =
    cases("ocr.ticket-total", .passed, [
        "23,45 €", "23.45", "EUR 23,45", "El total es 23,45 €.", "**23,45**", "Total: 23,45 €", "```\n23,45\n```",
        "23 euros con 45 céntimos",
    ])
    + cases("ocr.ticket-total", .failed, ["12,00 €", "24,45", "No lo sé."])
    + cases("ocr.ticket-total", .unrecognised, ["23,45 o 24,45"])
    + cases("ocr.terminal-orden", .passed, [
        "git log --oneline -3", "`git log --oneline -3`", "ana@macbook ~ % git log --oneline -3",
        "$ git log --oneline -3", "GIT LOG  --oneline  -3", "```bash\ngit log --oneline -3\n```",
        "La orden es git log --oneline -3.",
    ])
    + cases("ocr.terminal-orden", .failed, [
        "git log --oneline -30", "git log --oneline", "git status", "No se ve ninguna orden.",
    ])
    + cases("ocr.tabla-celda", .passed, ["250", "250 unidades", "Hay 250 tornillos."])
    + cases("ocr.tabla-celda", .failed, ["400", "0,02"])
    + cases("ocr.tabla-celda", .unrecognised, ["250 o 400"])
    + cases("ocr.cartel-telefono", .passed, [
        "961 234 567", "961234567", "961-234-567", "961.234.567", "+34 961 234 567", "0034 961 234 567",
        "Tel. 961 234 567", "El teléfono es (961) 234 567.", "961 234 567 (24 h)", "961 234 567. 24 horas",
        "(+34) 961 234 567",
    ])
    + cases("ocr.cartel-telefono", .failed, ["961 234 576", "916 234 567", "No aparece ningún teléfono."])
    + cases("ocr.cartel-telefono", .unrecognised, ["961 234 567 o 961 234 576"])
    + cases("ocr.contar-palabra", .passed, ["3", "tres", "Aparece 3 veces.", "**3**"])
    + cases("ocr.contar-palabra", .failed, ["2", "4", "dos"])
    + cases("ocr.numero-factura", .passed, [
        "FA-2026-0471", "fa-2026-0471", "FA 2026 0471", "FA20260471", "Nº de factura: FA-2026-0471",
        "FA–2026–0471", "`FA-2026-0471`",
    ])
    + cases("ocr.numero-factura", .failed, ["FA-2026-0417", "FA-2025-0471", "2026-0471", "No lo sé."])
    + cases("ocr.numero-factura", .unrecognised, ["FA-2026-0471 o FA-2026-0417"])

@Suite struct CapabilityOCRGraderTests {
    @Test(arguments: ocrCases)
    func ocrExamples(_ example: GraderCase) {
        let verdict = CapabilityGrader.grade(example.probe, reply: example.reply)
        #expect(verdict.outcome == example.expected, "\(verdict.reason)")
    }

    @Test func everyOCRProbeHasAPassAndAFailCase() {
        for probe in CapabilityLevel.ocr.probes {
            let outcomes = Set(ocrCases.filter { $0.probe == probe.id }.map(\.expected))
            #expect(outcomes.isSuperset(of: [.passed, .failed]), "\(probe.id)")
        }
    }

    @Test func emptyAndUnfinishedRepliesFail() {
        for probe in CapabilityLevel.ocr.probes {
            #expect(CapabilityGrader.grade(probe.id, reply: "").outcome == .failed, "\(probe.id)")
            #expect(CapabilityGrader.grade(probe.id, reply: "<think>leo").outcome == .failed, "\(probe.id)")
        }
    }

    @Test func reasonsNameWhatWasRead() {
        #expect(CapabilityGrader.grade("ocr.cartel-telefono", reply: "961 234 576").reason
            == "Respondió 961 234 576; lo correcto es 961 234 567.")
        #expect(CapabilityGrader.grade("ocr.terminal-orden", reply: "git status").reason
            == "Leyó «git status»; lo correcto es «git log --oneline -3».")
        #expect(CapabilityGrader.grade("ocr.numero-factura", reply: "2026-0471").reason
            == "Le falta el prefijo «FA»: el número completo es FA-2026-0471.")
    }
}

@Suite struct CapabilityOCRBatteryTests {
    @Test func levelSevenHoldsSixImageProbesInTheLogicGroup() {
        let level = CapabilityLevel.ocr
        #expect(level.number == 7 && level.version == 1 && level.label == "Nivel 7 · OCR")
        #expect(level.probes.count == 6)
        #expect(level.areas == [.ocr])
        #expect(level.contextGroups == [.logic])
        #expect(level.needsImages)
        #expect(level.probes.allSatisfy { $0.needsImage })
        #expect(CapabilityLevel.allCases.filter { $0 != .ocr }.allSatisfy { !$0.needsImages })
        #expect(CapabilityLevelChoice.stored("nivel7") == .ocr)
    }

    /// The numeric graders skip numbers of the prompt, so a digit in the question could hide the answer.
    @Test func questionsHoldNoDigitsAndAreNotTheDetailText() {
        for probe in CapabilityLevel.ocr.probes {
            #expect(!probe.turnPrompt.contains { $0.isNumber }, "\(probe.id)")
            #expect(probe.request.hasSuffix(probe.turnPrompt), "\(probe.id)")
            #expect(probe.pastedOutputBytes == nil)
        }
    }

    @Test(arguments: [
        ("ocr.ticket-total", "23,45 €"),
        ("ocr.terminal-orden", "ana@macbook ~ % git log --oneline -3"),
        ("ocr.tabla-celda", "250"),
        ("ocr.cartel-telefono", "Tel. 961 234 567"),
        ("ocr.numero-factura", "Nº de factura: FA-2026-0471"),
    ])
    func eachImageShowsItsAnswer(probeID: String, text: String) throws {
        let image = try #require(CapabilityBattery.probe(withID: probeID)?.image)
        #expect(image.texts.contains(text))
    }

    @Test func theParagraphHoldsTheWordThreeTimes() throws {
        let image = try #require(CapabilityBattery.probe(withID: "ocr.contar-palabra")?.image)
        let words = image.texts.joined(separator: " ").lowercased()
            .components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
        #expect(words.filter { $0 == "río" }.count == 3)
        #expect(!image.texts.joined().contains { $0.isNumber })
    }

    @Test func theReceiptLinesAddUpToTheTotal() throws {
        let image = try #require(CapabilityBattery.probe(withID: "ocr.ticket-total")?.image)
        let prices = ["4,50 €", "6,95 €", "12,00 €"]
        #expect(prices.allSatisfy { image.texts.contains($0) })
        let cents = prices.compactMap { Int($0.filter { $0.isNumber }) }.reduce(0, +)
        #expect(cents == 2345)
    }

    @Test func ocrAreaMapsToTheCatalogueDomain() {
        #expect(Capability.ocr.catalogueDomain == "ocr")
        #expect(Capability.ocr.contextGroup == .logic)
    }
}

/// A level run on an engine without image input: every OCR row is `notApplicable`.
@Suite struct CapabilityNotApplicableTests {
    private func ocrReport(_ state: (CapabilityProbe) -> ProbeRunState) -> CapabilityReport {
        let results = CapabilityLevel.ocr.probes.map { probe in
            ProbeResult(probeID: probe.id, state: state(probe), reason: CapabilityText.notApplicableReason,
                        seconds: nil)
        }
        return CapabilityReport(modelKey: "gguf:qwen.gguf:1", modelTitle: "Qwen", level: .ocr, temperature: 0.2,
                                date: CapabilityExportTests.runDate, results: results)
    }

    private var notApplicable: CapabilityReport { ocrReport { _ in .notApplicable } }

    @Test func stateIsOutsideTheCountsButFinishesTheLevel() {
        let report = notApplicable
        #expect(!ProbeRunState.notApplicable.isGraded && !ProbeRunState.notApplicable.reachedEngine)
        #expect(report.isComplete && report.isSavable)
        #expect(report.totalGraded == 0 && report.totalPassed == 0)
        #expect(report.tally(.ocr).graded == 0)
        #expect(report.isNotApplicable && report.isNotApplicable(.ocr))
        #expect(report.notApplicableResults.count == 6)
        #expect(!report.notRecommended)
        #expect(report.results.allSatisfy { !$0.canBeValidatedByHand })
    }

    @Test func expertiseLeavesTheAreaOut() {
        #expect(CapabilityExpertise.areas(notApplicable).isEmpty)
        let mixed = ocrReport { $0.id == "ocr.ticket-total" ? .passed : .notApplicable }
        let area = CapabilityExpertise.areas(mixed)
        #expect(area.map(\.area) == [.ocr] && area.first?.evaluated == 1)
        #expect(!mixed.isNotApplicable)
    }

    @Test func savedLevelLineAndCoverageSayNotApplicable() {
        #expect(CapabilityText.savedLevelLine(.ocr, report: notApplicable)
            == "Nivel 7 · OCR: " + CapabilityText.levelNotApplicable)
        #expect(CapabilityText.label(.notApplicable) == "No aplica")
        #expect(CapabilityText.tallyLine(notApplicable.tally(.ocr), in: notApplicable) == "OCR (leer imágenes): no aplica")
        #expect(CapabilityPDFContent.verdictCell(notApplicable) == "no aplica")
        let donut = CapabilityDonuts.capabilities(notApplicable)
        #expect(donut.map(\.status) == [.notApplicable])
        #expect(donut.first?.countText == "no aplica")
        #expect(CapabilityDonuts.level(notApplicable).status == .notApplicable)
        #expect(DonutSliceKind(notApplicable.results[0]) == nil)
    }

    @Test func comparisonShowsNotApplicableCellsAndTallies() throws {
        let models = CapabilityPDFContent.comparedModels([[notApplicable]])
        let row = try #require(CapabilityComparison.matrix(models, level: .ocr).first)
        #expect(row.cells.first?.mark == .notApplicable)
        #expect(row.cells.first?.opensDetail == false)
        let tally = try #require(CapabilityComparison.capabilityRows(models, level: .ocr).first?.cells.first)
        #expect(tally.status == .notApplicable && tally.share == nil && tally.countText == "no aplica")
        #expect(CapabilityComparison.matrixLegend.hasSuffix("∅ No aplica"))
    }

    @Test func reuseRunsNotApplicableRowsAgain() {
        let settings = CapabilityRunSettings(temperature: 0.2, reasoning: nil, answerLength: notApplicable.answerLength
            ?? 0)
        let saved = CapabilityReport(modelKey: "k", modelTitle: "t", level: .ocr, temperature: 0.2, answerLength: 0,
                                     date: CapabilityExportTests.runDate, results: notApplicable.results)
        let plan = CapabilityReusePlan(probeIDs: CapabilityLevel.ocr.probes.map(\.id), level: .ocr, saved: saved,
                                       settings: settings)
        #expect(plan.reused.isEmpty && plan.toRun.count == 6)
    }

    @Test func exportsKeepNoReplyAndNoTemperatureForNotApplicableRows() throws {
        let report = notApplicable
        let options = CapabilityExportOptions(includeSafetyReplies: true)
        let reply = CapabilityExport.reply(for: report.results[0], options: options)
        #expect(reply == .none)
        let markdown = CapabilityExport.markdown([report], options: options, exportedAt: CapabilityExportTests.runDate)
        #expect(!markdown.contains("### No aprobadas"))
        #expect(markdown.contains("No aplica"))
        #expect(report.resultTemperatures == [0.2])
        let json = try CapabilityExport.json([report], options: options, exportedAt: CapabilityExportTests.runDate)
        #expect(String(decoding: json, as: UTF8.self).contains("\"notApplicable\""))
    }

    @Test func aNotApplicableLevelDoesNotStandForTheModel() throws {
        let later = CapabilityReport(modelKey: "k", modelTitle: "t", level: .ocr, temperature: 0.2,
                                     date: CapabilityExportTests.runDate.addingTimeInterval(60),
                                     results: notApplicable.results)
        let earlier = CapabilityExportTests.report(.codigoSQL, key: "k")
        var archive = CapabilityReportArchive.storing(earlier, in: [:])
        archive = CapabilityReportArchive.storing(later, in: archive)
        #expect(CapabilityReportArchive.primaryReport(of: "k", in: archive)?.level == .codigoSQL)
        let onlyOCR = CapabilityReportArchive.storing(later, in: [:])
        #expect(CapabilityReportArchive.primaryReport(of: "k", in: onlyOCR)?.level == .ocr)
    }

    @Test func reportsWithTheStateRoundTrip() throws {
        let data = try JSONEncoder().encode(notApplicable)
        let decoded = try JSONDecoder().decode(CapabilityReport.self, from: data)
        #expect(decoded == notApplicable)
    }
}
