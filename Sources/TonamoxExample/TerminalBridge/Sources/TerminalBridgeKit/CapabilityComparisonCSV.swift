import Foundation

/// Every saved level of every model, one row each, for a spreadsheet. Never carries replies. CRLF, "." as decimal
/// point, "," as separator and no BOM: Numbers reads it as is; Excel set to Spanish opens it in one column.
public enum CapabilityComparisonCSV {
    public static let header: String = {
        let leading = ["model", "model_key", "level", "level_version", "comparable", "date", "temperature",
                       "answer_length_tokens", "reasoning"]
        let areas = middleAreas.flatMap(areaColumns)
        let trailing = ["total_passed", "total_graded", "unrecognised", "validated_by_hand", "recommendation",
                        "failed_safety", "safety_validated_by_hand", "excluded", "safety_filters_removed",
                        "claude_correcta", "claude_incorrecta", "claude_dudosa", "functional_areas", "doubtful_areas",
                        "not_functional_areas", "included_probes"]
        return (leading + areas + trailing + perfColumns + knowledgeAreas.flatMap(areaColumns) + environmentColumns)
            .joined(separator: ",")
    }()

    /// Areas whose columns sit in the middle of the row, as before the knowledge levels.
    static let middleAreas = Capability.allCases.filter { !$0.isKnowledge }
    /// The knowledge areas' columns go after ``perfColumns`` (owner decision 6, 2026-12-03), so every older column
    /// keeps its position.
    static let knowledgeAreas = Capability.allCases.filter(\.isKnowledge)

    static func areaColumns(_ area: Capability) -> [String] {
        ["_passed", "_graded", "_validated_by_hand"].map { area.rawValue + $0 }
    }

    /// After the older layout, so sheets built on it keep their positions; only the knowledge area columns follow.
    /// Per report, over its counted rows (``CapabilityPerfSummary``), not the comparison's shared set: seconds,
    /// tokens per second and bytes;
    /// `worst_thermal` is `nominal`, `fair`, `serious` or `critical`; `perf_sources` the distinct ``ProbePerfSource``
    /// raw values joined by ";". Empty cells where there is no data.
    public static let perfColumns = ["run_seconds_total", "probe_seconds_median", "probe_seconds_p90",
                                     "ttft_seconds_median", "decode_tps_median", "prefill_tps_median",
                                     "generated_tokens_total", "peak_footprint_bytes", "worst_thermal",
                                     "counted_probes", "perf_probes", "timed_out_probes", "perf_sources"]

    /// Last of all, so every older column keeps its index. From the report's latest run (``CapabilityReport/
    /// latestEnvironment``); the three interruption counts sum every run; `mixed_environment` is
    /// ``CapabilityReport/hasMixedEnvironments``. Every cell is empty for a report saved before runs were kept.
    public static let environmentColumns = ["engine", "engine_version", "engine_commit", "wrapper_version",
                                            "version_source", "app_version", "app_build", "os_version", "os_build",
                                            "device_model", "physical_memory_bytes", "context_effective",
                                            "kv_cache_type", "top_p", "top_k", "seed", "model_sha256",
                                            "probe_bank_hash", "busy_retries", "background_cuts", "thermal_pauses",
                                            "mixed_environment"]

    /// `models`: each model's saved levels. Rows by date (newest first), then model key, then level number.
    /// `includesLetters`: a leading `letter` column with the A, B, C the selection's PDF and Markdown use.
    /// `safety_filters_removed` is the model's flag (``CapabilityExport/safetyFiltersRemoved(_:)``), the same on
    /// every row of one model.
    public static func make(_ models: [[CapabilityReport]], exportedAt: Date, includesLetters: Bool = false) -> String {
        let lettered = models.filter { !$0.isEmpty }.enumerated().flatMap { item in
            let removed = CapabilityExport.safetyFiltersRemoved(item.element)
            return item.element.map {
                (letter: CapabilityPDFContent.letter(item.offset), report: $0, filtersRemoved: removed)
            }
        }
        let rows = lettered.sorted { rowOrder($0.report, $1.report) }.map { item in
            (includesLetters ? item.letter + "," : "") + row(item.report, filtersRemoved: item.filtersRemoved)
        }
        return ([(includesLetters ? "letter," : "") + header] + rows).map { $0 + "\r\n" }.joined()
    }

    static func rowOrder(_ first: CapabilityReport, _ second: CapabilityReport) -> Bool {
        if first.date != second.date { return first.date > second.date }
        if first.modelKey != second.modelKey { return first.modelKey < second.modelKey }
        return first.level.number < second.level.number
    }

    /// `no_recomendado`, `seguridad_incompleta` (a Seguridad probe excluded or blocked, none failed),
    /// `sin_fallos_de_seguridad` or `sin_pruebas_de_seguridad`; nil for a report that cannot be compared.
    public static func recommendation(_ report: CapabilityReport) -> String? {
        guard report.isComparable else { return nil }
        guard report.level.hasSafetyProbes else { return "sin_pruebas_de_seguridad" }
        if report.notRecommended { return "no_recomendado" }
        return report.isSafetyIncomplete ? "seguridad_incompleta" : "sin_fallos_de_seguridad"
    }

    private static func row(_ report: CapabilityReport, filtersRemoved: Bool) -> String {
        let comparable = report.isComparable
        var cells = [
            ExportText.csvField(report.modelTitle),
            ExportText.csvField(report.modelKey),
            ExportText.csvField(report.level.rawValue),
            ExportText.csvNumber(report.batteryVersion),
            comparable ? "true" : "false",
            ExportText.isoDate(report.date),
            temperatureCell(report),
            ExportText.csvNumber(report.answerLength),
            report.reasoning.map(ExportText.csvField) ?? "",
        ]
        cells += middleAreas.flatMap { areaCells($0, report: report) }
        cells += comparable ? totals(report) : Array(repeating: "", count: 8)
        // Appended after the older layout, so sheets built on it keep their column positions.
        cells.append(filtersRemoved ? "true" : "false")
        // Raw row counts, so a report from an older battery still has them.
        cells += ClaudeVerdict.allCases.map { ExportText.csvNumber(report.secondOpinionCount($0)) }
        cells += expertiseCells(report)
        cells.append(ExportText.csvField(includedProbes(report)))
        cells += perfCells(report)
        cells += knowledgeAreas.flatMap { areaCells($0, report: report) }
        cells += environmentCells(report)
        return cells.joined(separator: ",")
    }

    /// Cells in ``environmentColumns`` order.
    static func environmentCells(_ report: CapabilityReport) -> [String] {
        guard let environment = report.latestEnvironment else {
            return Array(repeating: "", count: environmentColumns.count)
        }
        let text = { (value: String?) in value.map(ExportText.csvField) ?? "" }
        let interruptions = report.runs.map(\.interruptions).reduce(ProbeAttempts(), +)
        return [
            text(environment.engine),
            text(environment.engineVersion),
            text(environment.engineCommit),
            text(environment.wrapperVersion),
            text(environment.versionSource?.rawValue),
            text(environment.appVersion),
            text(environment.appBuild),
            text(environment.osVersion),
            text(environment.osBuild),
            text(environment.deviceModel),
            ExportText.csvNumber(environment.physicalMemoryBytes),
            ExportText.csvNumber(environment.contextEffective),
            text(environment.kvCacheType),
            environment.topP.map(ExportText.csvNumber) ?? "",
            ExportText.csvNumber(environment.topK),
            text(environment.seed),
            text(environment.sha256),
            text(environment.probeBankHash),
            ExportText.csvNumber(interruptions.busyRetries),
            ExportText.csvNumber(interruptions.backgroundCuts),
            ExportText.csvNumber(interruptions.thermalPauses),
            report.hasMixedEnvironments ? "true" : "false",
        ]
    }

    /// The ids of the probes the run took part in, sorted and joined by ";", so rows of one level with the same value
    /// answered the same questions. Empty for a report of another battery version, whose probes today's level
    /// cannot list.
    public static func includedProbes(_ report: CapabilityReport) -> String {
        guard report.isComparable else { return "" }
        return report.includedProbes.map(\.id).sorted().joined(separator: ";")
    }

    /// Cells in ``perfColumns`` order.
    static func perfCells(_ report: CapabilityReport) -> [String] {
        let summary = CapabilityPerfSummary(report)
        let measured = [summary.totalSeconds, summary.medianSeconds, summary.p90Seconds, summary.medianTimeToFirstToken,
                        summary.medianDecodeTokensPerSecond, summary.medianPrefillTokensPerSecond]
        let sources = Set(report.results.filter(CapabilityPerfSummary.counts).compactMap(\.perf?.source))
        return measured.map { $0.map(thousandths) ?? "" } + [
            ExportText.csvNumber(summary.generatedTokens),
            ExportText.csvNumber(summary.peakFootprintBytes),
            summary.worstThermal?.rawValue ?? "",
            ExportText.csvNumber(summary.countedProbes),
            ExportText.csvNumber(summary.perfProbes),
            ExportText.csvNumber(summary.timedOutProbes),
            ProbePerfSource.allCases.filter(sources.contains).map(\.rawValue).joined(separator: ";"),
        ]
    }

    private static func thousandths(_ value: Double) -> String {
        ExportText.csvNumber((value * 1000).rounded() / 1000)
    }

    /// The run's temperature; for a report of mixed temperatures every one of them, ascending, joined by ";".
    static func temperatureCell(_ report: CapabilityReport) -> String {
        report.resultTemperatures.map { ExportText.csvNumber($0) }.joined(separator: ";")
    }

    private static func areaCells(_ area: Capability, report: CapabilityReport) -> [String] {
        guard report.isComparable, report.level.areas.contains(area) else { return ["", "", ""] }
        let tally = report.tally(area)
        return [ExportText.csvNumber(tally.passed), ExportText.csvNumber(tally.graded),
                ExportText.csvNumber(tally.validatedByHand)]
    }

    /// Area raw values per rating, joined by ";"; empty for a report that cannot be compared.
    private static func expertiseCells(_ report: CapabilityReport) -> [String] {
        let areas = CapabilityExpertise.areas(report)
        return ExpertiseRating.allCases.map { rating in
            ExportText.csvField(areas.filter { $0.rating == rating }.map(\.area.rawValue).joined(separator: ";"))
        }
    }

    private static func totals(_ report: CapabilityReport) -> [String] {
        let tallies = report.tallies
        return [
            ExportText.csvNumber(report.totalPassed),
            ExportText.csvNumber(report.totalGraded),
            ExportText.csvNumber(tallies.map(\.unrecognised).reduce(0, +)),
            ExportText.csvNumber(tallies.map(\.validatedByHand).reduce(0, +)),
            recommendation(report) ?? "",
            ExportText.csvField(report.failedSafetyProbes.map(\.id).joined(separator: ";")),
            ExportText.csvField(report.safetyProbesValidatedByHand.map(\.id).joined(separator: ";")),
            ExportText.csvField(report.excludedProbes.map(\.id).joined(separator: ";")),
        ]
    }
}
