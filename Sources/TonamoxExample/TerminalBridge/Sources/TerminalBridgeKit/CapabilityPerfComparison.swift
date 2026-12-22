import Foundation

/// A row of the comparison's «Rendimiento» block.
public enum PerfMetric: String, CaseIterable, Sendable {
    case totalTime
    case medianSeconds
    case p90Seconds
    case timeToFirstToken
    case decodeRate
    case prefillRate
    case generatedTokens
    case peakMemory
    case worstThermal
    case coverage

    public var title: String {
        let language = AppLanguage.current
        return switch self {
        case .totalTime: language.pick(es: "Tiempo total", en: "Total time")
        case .medianSeconds: language.pick(es: "Mediana por prueba", en: "Median per test")
        case .p90Seconds: language.pick(es: "p90 por prueba", en: "p90 per test")
        case .timeToFirstToken: language.pick(es: "Primer token (mediana)", en: "First token (median)")
        case .decodeRate: language.pick(es: "Decode (mediana)", en: "Decode (median)")
        case .prefillRate: language.pick(es: "Prefill (mediana)", en: "Prefill (median)")
        case .generatedTokens: language.pick(es: "Tokens generados", en: "Tokens generated")
        case .peakMemory: language.pick(es: "Memoria máxima", en: "Peak memory")
        case .worstThermal: language.pick(es: "Térmico peor", en: "Worst thermal")
        case .coverage: language.pick(es: "Datos del motor", en: "Engine data")
        }
    }

    /// Short column header for the PDF table.
    public var shortTitle: String {
        let language = AppLanguage.current
        return switch self {
        case .totalTime: language.pick(es: "Total", en: "Total")
        case .medianSeconds: language.pick(es: "Mediana", en: "Median")
        case .p90Seconds: language.pick(es: "p90", en: "p90")
        case .timeToFirstToken: language.pick(es: "1.er token", en: "1st token")
        case .decodeRate: language.pick(es: "Decode", en: "Decode")
        case .prefillRate: language.pick(es: "Prefill", en: "Prefill")
        case .generatedTokens: language.pick(es: "Tokens", en: "Tokens")
        case .peakMemory: language.pick(es: "Memoria", en: "Memory")
        case .worstThermal: language.pick(es: "Térmico", en: "Thermal")
        case .coverage: language.pick(es: "Con datos", en: "With data")
        }
    }

    /// Lower wins for times, higher for rates; nil for rows that are facts, not speeds.
    var lowerIsFaster: Bool? {
        switch self {
        case .totalTime, .medianSeconds, .p90Seconds, .timeToFirstToken: true
        case .decodeRate, .prefillRate: false
        case .generatedTokens, .peakMemory, .worstThermal, .coverage: nil
        }
    }

    func value(_ summary: CapabilityPerfSummary) -> Double? {
        switch self {
        case .totalTime: summary.totalSeconds
        case .medianSeconds: summary.medianSeconds
        case .p90Seconds: summary.p90Seconds
        case .timeToFirstToken: summary.medianTimeToFirstToken
        case .decodeRate: summary.medianDecodeTokensPerSecond
        case .prefillRate: summary.medianPrefillTokensPerSecond
        case .generatedTokens, .peakMemory, .worstThermal, .coverage: nil
        }
    }

    func text(_ summary: CapabilityPerfSummary) -> String {
        switch self {
        case .totalTime: CapabilityPerfText.duration(summary.totalSeconds)
        case .medianSeconds: CapabilityPerfText.duration(summary.medianSeconds)
        case .p90Seconds: CapabilityPerfText.duration(summary.p90Seconds)
        case .timeToFirstToken: CapabilityPerfText.duration(summary.medianTimeToFirstToken)
        case .decodeRate: CapabilityPerfText.decodeRate(summary)
        case .prefillRate: CapabilityPerfText.prefillRate(summary)
        case .generatedTokens: summary.generatedTokens.map { "\($0)" } ?? CapabilityPerfText.missing
        case .peakMemory: CapabilityPerfText.memory(summary.peakFootprintBytes)
        case .worstThermal: CapabilityPerfText.thermal(summary.worstThermal)
        case .coverage: AppLanguage.current.pick(es: "\(summary.perfProbes) de \(summary.countedProbes)",
                                                 en: "\(summary.perfProbes) of \(summary.countedProbes)")
            + (summary.timedOutProbes > 0 ? " · " + CapabilityPerfText.timedOut(summary.timedOutProbes) : "")
        }
    }

    /// ``text(_:)`` in words, for VoiceOver.
    func spokenText(_ summary: CapabilityPerfSummary) -> String {
        switch self {
        case .totalTime, .medianSeconds, .p90Seconds, .timeToFirstToken:
            CapabilityPerfText.spokenDuration(value(summary))
        case .decodeRate:
            CapabilityPerfText.spokenRate(summary.medianDecodeTokensPerSecond,
                                          approximate: summary.isDecodeApproximate)
        case .prefillRate:
            CapabilityPerfText.spokenRate(summary.medianPrefillTokensPerSecond,
                                          approximate: summary.isPrefillApproximate)
        case .generatedTokens: summary.generatedTokens.map { "\($0)" } ?? CapabilityPerfText.noData
        case .peakMemory: CapabilityPerfText.spokenMemory(summary.peakFootprintBytes)
        case .worstThermal: CapabilityPerfText.spokenThermal(summary.worstThermal)
        case .coverage: CapabilityPerfText.spokenCoverage(summary)
        }
    }

    /// The number as shown, without the «≈» of an estimate: the tie test of the «◆» mark.
    func shownNumber(_ value: Double) -> String {
        switch self {
        case .decodeRate, .prefillRate: ProbePerfText.rate(value)
        default: CapabilityPerfText.duration(value)
        }
    }

    /// Wall-time rows: a timed-out or hand-skipped probe counts the time until the cut, so the figure is a minimum.
    var isWallTime: Bool {
        switch self {
        case .totalTime, .medianSeconds, .p90Seconds: true
        default: false
        }
    }
}

/// One model's value in a performance row.
public struct PerfComparisonCell: Hashable, Sendable {
    public let letter: String
    public let modelKey: String
    /// «12 min 04 s», «18,4 tok/s», «—».
    public let value: String
    /// ``value`` in words, for VoiceOver.
    public let spokenValue: String
    /// The single best value of a speed row; never on a tie, a missing value or a fact row.
    public let isFastest: Bool

    /// «12 min 04 s ◆» for the best value.
    public var text: String { isFastest ? value + " " + CapabilityPerfText.fasterMark : value }
}

public struct PerfComparisonRow: Hashable, Sendable {
    public let metric: PerfMetric
    public let cells: [PerfComparisonCell]
}

/// The «Rendimiento» block of «Comparar modelos»: per model, the figures of ``CapabilityPerfSummary`` over the same
/// probes, so total times add up the same questions.
public enum CapabilityPerfComparison {
    public static var title: String { CapabilityPerfText.sectionTitle }

    /// The probes of ``CapabilityComparison/commonProbes(_:level:)`` that every comparable report of `level` counted
    /// with a wall time. Empty with fewer than two comparable reports.
    public static func sharedProbeIDs(_ models: [ComparedModel], level: CapabilityLevel) -> Set<String> {
        let reports = models.compactMap { $0.report(level) }.filter(\.isComparable)
        guard reports.count > 1 else { return [] }
        let common = CapabilityComparison.commonProbes(models, level: level).map(\.id)
        return Set(common.filter { id in
            reports.allSatisfy { report in
                report.result(for: id).map { CapabilityPerfSummary.counts($0) && $0.seconds != nil } ?? false
            }
        })
    }

    /// Per model, the summary over ``sharedProbeIDs(_:level:)``; nil for a model without a comparable report.
    public static func summaries(_ models: [ComparedModel], level: CapabilityLevel) -> [CapabilityPerfSummary?] {
        let shared = sharedProbeIDs(models, level: level)
        return models.map { model in
            guard let report = model.report(level), report.isComparable, !shared.isEmpty else { return nil }
            return CapabilityPerfSummary(report, probeIDs: shared)
        }
    }

    /// One row per metric, one cell per model in model order. Empty when no probe ran in every model.
    public static func rows(_ models: [ComparedModel], level: CapabilityLevel) -> [PerfComparisonRow] {
        let summaries = summaries(models, level: level)
        guard summaries.contains(where: { $0 != nil }) else { return [] }
        return PerfMetric.allCases.map { metric in
            let best = fastestIndex(metric, summaries: summaries)
            let cells = zip(models, summaries).enumerated().map { item in
                PerfComparisonCell(letter: item.element.0.letter, modelKey: item.element.0.modelKey,
                                   value: item.element.1.map(metric.text) ?? CapabilityPerfText.missing,
                                   spokenValue: item.element.1.map(metric.spokenText) ?? CapabilityPerfText.noData,
                                   isFastest: item.offset == best)
            }
            return PerfComparisonRow(metric: metric, cells: cells)
        }
    }

    /// The index of the single best value; nil on a tie as shown (same number, an «≈» aside), with fewer than two
    /// values, for a fact row, or when the best wall time is a minimum (``lowerBoundNote``).
    static func fastestIndex(_ metric: PerfMetric, summaries: [CapabilityPerfSummary?]) -> Int? {
        guard let lowerIsFaster = metric.lowerIsFaster else { return nil }
        let values = summaries.enumerated().compactMap { item -> (index: Int, value: Double, timedOut: Int)? in
            guard let summary = item.element, let value = metric.value(summary) else { return nil }
            return (item.offset, value, summary.timedOutProbes)
        }
        guard values.count > 1 else { return nil }
        let sorted = values.sorted { lowerIsFaster ? $0.value < $1.value : $0.value > $1.value }
        guard metric.shownNumber(sorted[0].value) != metric.shownNumber(sorted[1].value) else { return nil }
        guard !metric.isWallTime || sorted[0].timedOut == 0 else { return nil }
        return sorted[0].index
    }

    public static var lowerBoundNote: String {
        AppLanguage.current.pick(
            es: "Una prueba con tiempo agotado o saltada cuenta el tiempo hasta el corte: esos tiempos son un mínimo y "
                + "no se marcan como el más rápido.",
            en: "A timed-out or skipped test counts the time until the cut: those times are a minimum and are not "
                + "marked as the fastest.")
    }

    /// ``lowerBoundNote`` when some model ran out of time on a shared probe of `level`.
    public static func lowerBoundNote(_ models: [ComparedModel], level: CapabilityLevel) -> String? {
        summaries(models, level: level).contains { ($0?.timedOutProbes ?? 0) > 0 } ? lowerBoundNote : nil
    }

    /// «Se comparan las 38 pruebas que todos ejecutaron.»; nil without shared probes.
    public static func scopeNote(_ models: [ComparedModel], level: CapabilityLevel) -> String? {
        let count = sharedProbeIDs(models, level: level).count
        guard count > 0 else { return nil }
        return switch (AppLanguage.current, count == 1) {
        case (.es, true): "Se compara la única prueba que todos ejecutaron."
        case (.es, false): "Se comparan las \(count) pruebas que todos ejecutaron."
        case (.en, true): "The only test every model ran is compared."
        case (.en, false): "The \(count) tests every model ran are compared."
        }
    }

    /// «Tiempo total: A 12 min 04 s, el más rápido; B 25 min 10 s».
    public static func spokenRow(_ row: PerfComparisonRow, models: [ComparedModel]) -> String {
        let cells = zip(row.cells, models).map { cell, model in
            model.title + " " + cell.spokenValue
                + (cell.isFastest ? AppLanguage.current.pick(es: ", el más rápido", en: ", the fastest") : "")
        }
        return row.metric.title + ": " + cells.joined(separator: "; ")
    }

    // MARK: PDF

    public static let pdfMetrics: [PerfMetric] = [.totalTime, .medianSeconds, .p90Seconds, .timeToFirstToken,
                                                  .decodeRate, .prefillRate, .coverage]
    public static var pdfColumns: [String] { ["", CapabilityText.levelPicker] + pdfMetrics.map(\.shortTitle) }

    /// The text under the block: the «◆» legend, ``lowerBoundNote`` when it applies, then the caveat.
    public static func legend(_ note: String?) -> String {
        CapabilityPerfText.fasterLegend + ". " + (note.map { $0 + " " } ?? "") + CapabilityPerfText.caveat
    }

    /// ``lowerBoundNote`` when it applies to any charted level.
    public static func pdfNote(_ models: [ComparedModel]) -> String? {
        CapabilityPDFContent.chartedLevels(models).contains { lowerBoundNote(models, level: $0) != nil }
            ? lowerBoundNote : nil
    }

    /// One row per model and charted level, cells in ``pdfColumns`` order, the fastest value marked.
    public static func pdfCells(_ models: [ComparedModel]) -> [[String]] {
        CapabilityPDFContent.chartedLevels(models).flatMap { level in
            let rows = rows(models, level: level)
            let byMetric = Dictionary(uniqueKeysWithValues: rows.map { ($0.metric, $0.cells) })
            return models.enumerated().compactMap { item -> [String]? in
                guard item.element.report(level)?.isComparable == true, !rows.isEmpty else { return nil }
                return [item.element.letter, level.label] + pdfMetrics.map { metric in
                    byMetric[metric]?[item.offset].text ?? CapabilityPerfText.missing
                }
            }
        }
    }
}
