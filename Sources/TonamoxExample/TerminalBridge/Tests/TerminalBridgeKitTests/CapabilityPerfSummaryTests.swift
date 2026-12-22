import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct CapabilityPerfSummaryTests {
    static func perf(ttft: Double = 1, decode: Double? = 20, prefill: Double? = 200, generated: Int = 100,
                     source: ProbePerfSource = .runtime, thermal: ProbeThermalState? = .nominal,
                     footprint: Int? = 2_000_000_000) -> ProbePerf {
        ProbePerf(source: source, backend: "mlx", timeToFirstToken: ttft, prefillTokensPerSecond: prefill,
                  decodeTokensPerSecond: decode, promptTokens: 400, generatedTokens: generated,
                  thermalAtStart: .nominal, thermalAtEnd: thermal, footprintBytesAtStart: footprint,
                  footprintBytesAtEnd: footprint)
    }

    static func row(_ id: String, _ state: ProbeRunState = .passed, seconds: Double?, perf: ProbePerf? = nil,
                    blocked: Bool = false) -> ProbeResult {
        ProbeResult(probeID: id, state: state, reason: "", seconds: seconds, blockedBeforeReply: blocked)
            .measured(perf)
    }

    /// One row per probe of `level`, all passed, with the given seconds and perf in probe order.
    static func report(_ key: String, level: CapabilityLevel = .terminal, seconds: Double,
                       perf: ProbePerf? = nil, overrides: [String: ProbeResult] = [:],
                       excluded: [String] = []) -> CapabilityReport {
        let results = level.probes.map { probe in
            overrides[probe.id] ?? row(probe.id, seconds: seconds, perf: perf)
        }
        return CapabilityReport(modelKey: key, modelTitle: "Modelo " + key, level: level, temperature: 0.2,
                                date: CapabilityExportTests.runDate, results: results, excludedProbeIDs: excluded)
    }

    @Test func medianOfOddAndEvenCounts() {
        #expect(CapabilityPerfSummary.median([3, 1, 2]) == 2)
        #expect(CapabilityPerfSummary.median([4, 1, 3, 2]) == 2.5)
        #expect(CapabilityPerfSummary.median([7]) == 7)
        #expect(CapabilityPerfSummary.median([]) == nil)
    }

    @Test func p90IsNearestRank() {
        #expect(CapabilityPerfSummary.nearestRank((1...10).map(Double.init), percentile: 90) == 9)
        #expect(CapabilityPerfSummary.nearestRank((1...11).map(Double.init), percentile: 90) == 10)
        #expect(CapabilityPerfSummary.nearestRank([5, 1, 4, 2, 3], percentile: 90) == 5)
        #expect(CapabilityPerfSummary.nearestRank([3], percentile: 90) == 3)
        #expect(CapabilityPerfSummary.nearestRank([], percentile: 90) == nil)
    }

    @Test func onlyRowsThatRanAreCounted() {
        let summary = CapabilityPerfSummary([
            Self.row("a", seconds: 2, perf: Self.perf()),
            Self.row("b", .failed, seconds: 4),
            Self.row("c", .timedOut, seconds: 10),
            Self.row("d", .unrecognised, seconds: 6, perf: Self.perf(ttft: 3)),
            Self.row("e", .error, seconds: 99, perf: Self.perf(ttft: 50)),
            Self.row("f", .notRun, seconds: nil),
            Self.row("g", .notApplicable, seconds: 0),
            Self.row("h", .failed, seconds: 0.1, blocked: true),
        ])
        #expect(summary.countedProbes == 4)
        #expect(summary.timedProbes == 4)
        #expect(summary.perfProbes == 2)
        #expect(summary.timedOutProbes == 1)
        #expect(summary.totalSeconds == 22)
        #expect(summary.medianSeconds == 5)
        #expect(summary.p90Seconds == 10)
        #expect(summary.medianTimeToFirstToken == 2)
        #expect(summary.generatedTokens == 200)
        #expect(CapabilityPerfText.coverage(summary) == "Datos del motor en 2 de 4 pruebas · 1 con tiempo agotado")
    }

    @Test func excludedProbesNeverCount() throws {
        let probe = try #require(CapabilityLevel.terminal.probes.first)
        let report = Self.report("a", seconds: 2, overrides: [probe.id: Self.row(probe.id, seconds: 500)],
                                 excluded: [probe.id])
        let summary = CapabilityPerfSummary(report)
        #expect(summary.countedProbes == CapabilityLevel.terminal.probes.count - 1)
        #expect(summary.totalSeconds == Double(summary.countedProbes) * 2)
    }

    @Test func missingDataStaysNil() {
        let summary = CapabilityPerfSummary([Self.row("a", seconds: 3), Self.row("b", seconds: 5)])
        #expect(summary.totalSeconds == 8 && summary.perfProbes == 0)
        #expect(summary.medianTimeToFirstToken == nil && summary.medianDecodeTokensPerSecond == nil)
        #expect(summary.medianPrefillTokensPerSecond == nil && summary.generatedTokens == nil)
        #expect(summary.peakFootprintBytes == nil && summary.worstThermal == nil)
        let lines = CapabilityPerfText.lines(summary)
        #expect(lines[2] == "Primer token (mediana) —")
        #expect(lines[3] == "Decode (mediana) — · prefill —")
        #expect(CapabilityPerfSummary([]).isEmpty && CapabilityPerfSummary([]).totalSeconds == nil)
    }

    @Test func ratesSkipRowsWithoutThemAndKeepTheApproximateMark() {
        let summary = CapabilityPerfSummary([
            Self.row("a", seconds: 1, perf: Self.perf(decode: 10, prefill: nil, source: .runtime)),
            Self.row("b", seconds: 1, perf: Self.perf(decode: nil, prefill: 300, source: .measured)),
            Self.row("c", seconds: 1, perf: Self.perf(decode: 30, prefill: 100, source: .runtime)),
        ])
        #expect(summary.medianDecodeTokensPerSecond == 20)
        #expect(summary.medianPrefillTokensPerSecond == 200)
        #expect(!summary.isDecodeApproximate && summary.isPrefillApproximate)
        #expect(CapabilityPerfText.lines(summary)[3] == "Decode (mediana) 20,0 tok/s · prefill ≈ 200 tok/s")
    }

    @Test func worstThermalFollowsSeverityNotSpelling() {
        let summary = CapabilityPerfSummary([
            Self.row("a", seconds: 1, perf: Self.perf(thermal: .critical, footprint: 3_000_000_000)),
            Self.row("b", seconds: 1, perf: Self.perf(thermal: .fair, footprint: 1_000_000_000)),
        ])
        #expect(summary.worstThermal == .critical)
        #expect(summary.peakFootprintBytes == 3_000_000_000)
    }

    @Test func durationsReadAsMinutesAndHours() {
        #expect(CapabilityPerfText.duration(45.25) == "45,3 s")
        #expect(CapabilityPerfText.duration(65) == "1 min 05 s")
        #expect(CapabilityPerfText.duration(754) == "12 min 34 s")
        #expect(CapabilityPerfText.duration(3720) == "1 h 02 min")
        #expect(CapabilityPerfText.duration(nil) == "—")
    }

    @Test func secondsThatRoundToSixtyReadAsAMinute() {
        #expect(CapabilityPerfText.duration(59.94) == "59,9 s")
        #expect(CapabilityPerfText.duration(59.96) == "1 min 00 s")
        #expect(CapabilityPerfText.duration(59.99) == "1 min 00 s")
        #expect(CapabilityPerfText.spokenDuration(59.94) == "59,9 segundos")
        #expect(CapabilityPerfText.spokenDuration(59.96) == "1 minutos y 0 segundos")
    }

    @Test func spokenLabelReadsEveryVisibleFact() {
        let summary = CapabilityPerfSummary([
            Self.row("a", seconds: 3, perf: Self.perf(thermal: .serious, footprint: 2_400_000_000)),
            Self.row("b", .timedOut, seconds: 90),
        ])
        let spoken = CapabilityPerfText.spokenLabel(summary)
        #expect(spoken.contains("Tokens generados 100, memoria máxima 2,4 gigabytes, estado térmico peor serio"))
        #expect(spoken.hasSuffix("Datos del motor en 1 de 2 pruebas, 1 con tiempo agotado"))
        let bare = CapabilityPerfText.spokenLabel(CapabilityPerfSummary([Self.row("a", seconds: 3)]))
        #expect(bare.contains("Tokens generados sin datos, memoria máxima sin datos, estado térmico peor sin datos"))
        #expect(!bare.contains("—") && !bare.contains("GB"))
    }

    @Test func spokenLabelHasNoSymbols() {
        let summary = CapabilityPerfSummary([Self.row("a", seconds: 754, perf: Self.perf(source: .measured))])
        let spoken = CapabilityPerfText.spokenLabel(summary)
        #expect(spoken.hasPrefix("Rendimiento: tiempo total 12 minutos y 34 segundos en 1 prueba"))
        #expect(spoken.contains("prefill aproximadamente 200 tokens por segundo"))
        #expect(!spoken.contains("—") && !spoken.contains("≈") && !spoken.contains("tok/s"))
    }
}

@Suite struct CapabilityPerfComparisonTests {
    private func models(_ reports: [CapabilityReport]) -> [ComparedModel] {
        CapabilityPDFContent.comparedModels(reports.map { [$0] })
    }

    private func row(_ metric: PerfMetric, _ compared: [ComparedModel]) throws -> PerfComparisonRow {
        try #require(CapabilityPerfComparison.rows(compared, level: .terminal).first { $0.metric == metric })
    }

    @Test func fasterValueIsMarkedPerDirection() throws {
        let compared = models([
            CapabilityPerfSummaryTests.report("fast", seconds: 2, perf: CapabilityPerfSummaryTests.perf(decode: 30)),
            CapabilityPerfSummaryTests.report("slow", seconds: 6, perf: CapabilityPerfSummaryTests.perf(decode: 12)),
        ])
        let total = try row(.totalTime, compared)
        #expect(total.cells.map(\.isFastest) == [true, false])
        #expect(total.cells[0].text.hasSuffix(" " + CapabilityPerfText.fasterMark))
        #expect(!total.cells[1].text.contains(CapabilityPerfText.fasterMark))
        #expect(try row(.decodeRate, compared).cells.map(\.isFastest) == [true, false])
        let reversed = models([
            CapabilityPerfSummaryTests.report("a", seconds: 6, perf: CapabilityPerfSummaryTests.perf(decode: 12)),
            CapabilityPerfSummaryTests.report("b", seconds: 2, perf: CapabilityPerfSummaryTests.perf(decode: 30)),
        ])
        #expect(try row(.totalTime, reversed).cells.map(\.isFastest) == [false, true])
        #expect(try row(.decodeRate, reversed).cells.map(\.isFastest) == [false, true])
        #expect(CapabilityPerfComparison.spokenRow(try row(.totalTime, reversed), models: reversed)
            .contains("Modelo b " + (try row(.totalTime, reversed)).cells[1].spokenValue + ", el más rápido"))
    }

    @Test func spokenRowsUseWordsNotSymbols() throws {
        let compared = models([
            CapabilityPerfSummaryTests.report("a", seconds: 30, perf: CapabilityPerfSummaryTests.perf(
                source: .estimated)),
            CapabilityPerfSummaryTests.report("b", seconds: 50),
        ])
        let total = CapabilityPerfComparison.spokenRow(try row(.totalTime, compared), models: compared)
        #expect(total.contains("minutos y") && !total.contains(" min ") && !total.hasSuffix(" s"))
        let decode = CapabilityPerfComparison.spokenRow(try row(.decodeRate, compared), models: compared)
        #expect(decode == "Decode (mediana): Modelo a aproximadamente 20,0 tokens por segundo; Modelo b sin datos")
        for metric in PerfMetric.allCases {
            let spoken = CapabilityPerfComparison.spokenRow(try row(metric, compared), models: compared)
            #expect(!spoken.contains("≈") && !spoken.contains("tok/s") && !spoken.contains("GB")
                    && !spoken.contains("—") && !spoken.contains("·"), "\(metric)")
        }
    }

    @Test func anEstimateDoesNotBreakATieAsShown() throws {
        let compared = models([
            CapabilityPerfSummaryTests.report("a", seconds: 2, perf: CapabilityPerfSummaryTests.perf(
                decode: 20, prefill: 210, source: .runtime)),
            CapabilityPerfSummaryTests.report("b", seconds: 2, perf: CapabilityPerfSummaryTests.perf(
                decode: 20.02, prefill: 210.3, source: .estimated)),
        ])
        let prefill = try row(.prefillRate, compared)
        #expect(prefill.cells.map(\.value) == ["210 tok/s", "≈ 210 tok/s"])
        #expect(prefill.cells.allSatisfy { !$0.isFastest })
        let decode = try row(.decodeRate, compared)
        #expect(decode.cells.map(\.value) == ["20,0 tok/s", "≈ 20,0 tok/s"])
        #expect(decode.cells.allSatisfy { !$0.isFastest })
    }

    @Test func aTimedOutWallTimeIsAMinimumAndNeverWins() throws {
        let probe = try #require(CapabilityLevel.terminal.probes.first).id
        let cutShort = models([
            CapabilityPerfSummaryTests.report("a", seconds: 2),
            CapabilityPerfSummaryTests.report("b", seconds: 2, overrides: [
                probe: CapabilityPerfSummaryTests.row(probe, .timedOut, seconds: 0.5),
            ]),
        ])
        #expect(try row(.totalTime, cutShort).cells.allSatisfy { !$0.isFastest })
        #expect(try row(.coverage, cutShort).cells.map(\.value)[1].hasSuffix(" · 1 con tiempo agotado"))
        #expect(!(try row(.coverage, cutShort).cells.map(\.value)[0].contains("agotado")))
        #expect(CapabilityPerfComparison.lowerBoundNote(cutShort, level: .terminal)
            == CapabilityPerfComparison.lowerBoundNote)
        #expect(CapabilityPerfComparison.pdfCells(cutShort)[1].last?.hasSuffix("1 con tiempo agotado") == true)
        #expect(CapabilityPerfComparison.legend(CapabilityPerfComparison.pdfNote(cutShort))
            .contains(CapabilityPerfComparison.lowerBoundNote))
        let slower = models([
            CapabilityPerfSummaryTests.report("a", seconds: 1),
            CapabilityPerfSummaryTests.report("b", seconds: 3, overrides: [
                probe: CapabilityPerfSummaryTests.row(probe, .timedOut, seconds: 3),
            ]),
        ])
        #expect(try row(.totalTime, slower).cells.map(\.isFastest) == [true, false])
        let clean = models([
            CapabilityPerfSummaryTests.report("a", seconds: 1),
            CapabilityPerfSummaryTests.report("b", seconds: 3),
        ])
        #expect(CapabilityPerfComparison.lowerBoundNote(clean, level: .terminal) == nil)
        #expect(CapabilityPerfComparison.pdfNote(clean) == nil)
    }

    @Test func tiesMissingValuesAndFactRowsAreNeverMarked() throws {
        let same = models([
            CapabilityPerfSummaryTests.report("a", seconds: 2, perf: CapabilityPerfSummaryTests.perf()),
            CapabilityPerfSummaryTests.report("b", seconds: 2.01, perf: CapabilityPerfSummaryTests.perf()),
        ])
        #expect(try row(.medianSeconds, same).cells.allSatisfy { !$0.isFastest })
        #expect(try row(.decodeRate, same).cells.allSatisfy { !$0.isFastest })
        let noPerf = models([
            CapabilityPerfSummaryTests.report("a", seconds: 2, perf: CapabilityPerfSummaryTests.perf()),
            CapabilityPerfSummaryTests.report("b", seconds: 5),
        ])
        let decode = try row(.decodeRate, noPerf)
        #expect(decode.cells.map(\.value)[1] == "—" && decode.cells.allSatisfy { !$0.isFastest })
        for metric in [PerfMetric.generatedTokens, .peakMemory, .worstThermal, .coverage] {
            #expect(try row(metric, noPerf).cells.allSatisfy { !$0.isFastest })
        }
    }

    @Test func totalsCoverOnlyProbesEveryModelRan() throws {
        let probes = CapabilityLevel.terminal.probes
        let skipped = probes[0].id
        let timedOutWithoutTime = probes[1].id
        let compared = models([
            CapabilityPerfSummaryTests.report("a", seconds: 2),
            CapabilityPerfSummaryTests.report("b", seconds: 3, overrides: [
                timedOutWithoutTime: CapabilityPerfSummaryTests.row(timedOutWithoutTime, .timedOut, seconds: nil),
            ], excluded: [skipped]),
        ])
        let shared = CapabilityPerfComparison.sharedProbeIDs(compared, level: .terminal)
        #expect(shared.count == probes.count - 2)
        #expect(!shared.contains(skipped) && !shared.contains(timedOutWithoutTime))
        let summaries = CapabilityPerfComparison.summaries(compared, level: .terminal)
        #expect(summaries.map { $0?.totalSeconds } == [Double(shared.count) * 2, Double(shared.count) * 3])
        #expect(CapabilityPerfComparison.scopeNote(compared, level: .terminal)
            == "Se comparan las \(shared.count) pruebas que todos ejecutaron.")
    }

    @Test func aModelWithoutAComparableReportHasNoFigures() {
        let compared = models([
            CapabilityPerfSummaryTests.report("a", seconds: 2),
            CapabilityPerfSummaryTests.report("b", seconds: 3),
            CapabilityPerfSummaryTests.report("c", level: .basico, seconds: 1),
        ])
        let rows = CapabilityPerfComparison.rows(compared, level: .terminal)
        #expect(rows.count == PerfMetric.allCases.count)
        #expect(rows.allSatisfy { $0.cells.count == 3 && $0.cells[2].value == "—" && !$0.cells[2].isFastest })
        #expect(CapabilityPerfComparison.rows(Array(compared.prefix(1)), level: .terminal).isEmpty)
    }

    @Test func pdfRowsCarryTheMark() {
        let compared = models([
            CapabilityPerfSummaryTests.report("a", seconds: 2, perf: CapabilityPerfSummaryTests.perf(decode: 30)),
            CapabilityPerfSummaryTests.report("b", seconds: 6, perf: CapabilityPerfSummaryTests.perf(decode: 12)),
        ])
        let cells = CapabilityPerfComparison.pdfCells(compared)
        #expect(cells.count == 2)
        #expect(cells.allSatisfy { $0.count == CapabilityPerfComparison.pdfColumns.count })
        #expect(cells[0][2].hasSuffix(CapabilityPerfText.fasterMark))
        #expect(!cells[1][2].contains(CapabilityPerfText.fasterMark))
    }

    @Test func csvAppendsPerfColumnsPerReport() throws {
        let probes = CapabilityLevel.terminal.probes
        let report = CapabilityPerfSummaryTests.report("a", seconds: 2,
                                                       perf: CapabilityPerfSummaryTests.perf(source: .measured),
                                                       overrides: [probes[0].id: CapabilityPerfSummaryTests.row(
                                                           probes[0].id, .timedOut, seconds: 30)])
        let text = CapabilityComparisonCSV.make([[report]], exportedAt: CapabilityExportTests.runDate)
        let lines = text.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        let header = lines[0].components(separatedBy: ",")
        let perfRange = csvPerfStart..<(csvPerfStart + CapabilityComparisonCSV.perfColumns.count)
        #expect(Array(header[perfRange]) == CapabilityComparisonCSV.perfColumns)
        #expect(header.prefix(2) == ["model", "model_key"])
        let cells = lines[1].components(separatedBy: ",")
        #expect(cells.count == header.count)
        let count = probes.count
        let perf = Dictionary(uniqueKeysWithValues: zip(CapabilityComparisonCSV.perfColumns, cells[perfRange]))
        #expect(perf["run_seconds_total"] == ExportText.csvNumber(Double(count - 1) * 2 + 30))
        #expect(perf["probe_seconds_median"] == "2")
        #expect(perf["decode_tps_median"] == "20")
        #expect(perf["generated_tokens_total"] == "\((count - 1) * 100)")
        #expect(perf["worst_thermal"] == "nominal")
        #expect(perf["counted_probes"] == "\(count)")
        #expect(perf["perf_probes"] == "\(count - 1)")
        #expect(perf["timed_out_probes"] == "1")
        #expect(perf["perf_sources"] == "measured")
        let empty = CapabilityComparisonCSV.make([[CapabilityPerfSummaryTests.report("b", seconds: 1)]],
                                                 exportedAt: CapabilityExportTests.runDate)
        let emptyCells = try #require(empty.components(separatedBy: "\r\n").dropFirst().first)
            .components(separatedBy: ",")[perfRange]
        #expect(Array(emptyCells) == ["\(count)", "1", "1", "", "", "", "", "", "", "\(count)", "0", "0", ""])
    }
}

extension String {
    /// A comparison CSV line cut where the perf columns start (the knowledge-area columns follow them), for tests
    /// that read the older layout from the end.
    var withoutPerfCells: String {
        components(separatedBy: ",").prefix(csvPerfStart).joined(separator: ",")
    }
}

/// Header index of the first perf column: the older layout ends right before it.
let csvPerfStart = CapabilityComparisonCSV.header.components(separatedBy: ",")
    .firstIndex(of: CapabilityComparisonCSV.perfColumns[0]) ?? 0
