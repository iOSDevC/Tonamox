import Foundation

/// One bar of a PDF chart. `series` is what the legend names; `annotation` is printed on the bar, so no series
/// depends on colour alone.
public struct CapabilityChartBar: Hashable, Sendable, Identifiable {
    public let category: String
    public let series: String
    public let value: Double
    public let annotation: String

    public var id: String { category + "\u{1F}" + series }
}

/// A model in the comparison PDF, under the letter its bars carry.
public struct ComparedModel: Hashable, Sendable {
    public let letter: String
    public let title: String
    public let modelKey: String
    /// In level order.
    public let reports: [CapabilityReport]

    public func report(_ level: CapabilityLevel) -> CapabilityReport? {
        reports.first { $0.level == level }
    }

    public var safetyFiltersRemoved: Bool { CapabilityExport.safetyFiltersRemoved(reports) }

    /// The title, plus «Sin filtros» for a model whose safety training was removed.
    public var markedTitle: String {
        safetyFiltersRemoved ? title + " · " + ModifiedModelHeuristic.shortLabel : title
    }
}

/// What the PDFs say and chart, without any rendering, so the content is tested in the kit.
public enum CapabilityPDFContent {
    public static var passedSeries: String { AppLanguage.current.pick(es: "Aprobadas", en: "Passed") }
    public static var gradedSeries: String { AppLanguage.current.pick(es: "Evaluadas", en: "Graded") }
    public static var comparisonTitle: String {
        AppLanguage.current.pick(es: "Comparación de modelos", en: "Model Comparison")
    }
    public static var summaryTitle: String { AppLanguage.current.pick(es: "Resumen", en: "Summary") }
    public static var byCapabilityTitle: String {
        AppLanguage.current.pick(es: "Aprobadas y evaluadas por capacidad", en: "Passed and graded by capability")
    }
    public static var byLevelTitle: String {
        AppLanguage.current.pick(es: "Aprobadas y evaluadas por nivel", en: "Passed and graded by level")
    }
    public static var donutByLevelTitle: String {
        AppLanguage.current.pick(es: "Resultado por nivel", en: "Result by level")
    }
    public static var donutByCapabilityTitle: String {
        AppLanguage.current.pick(es: "Resultado por capacidad (aprobadas, incluidas las validadas a mano)",
                                 en: "Result by capability (passed, including those validated by hand)")
    }
    public static var donutComparisonHeading: String {
        AppLanguage.current.pick(es: "resultado de cada modelo", en: "result of each model")
    }
    public static var donutComparisonTableTitle: String {
        AppLanguage.current.pick(es: "aprobadas por capacidad", en: "passed by capability")
    }
    public static var probesTitle: String { AppLanguage.current.pick(es: "Todas las pruebas", en: "All Tests") }
    public static var notPassedTitle: String {
        AppLanguage.current.pick(es: "Pruebas no aprobadas", en: "Tests Not Passed")
    }
    public static var verdictTitle: String { AppLanguage.current.pick(es: "Veredicto por nivel",
                                                                      en: "Verdict by Level") }
    public static var settingsTitle: String {
        AppLanguage.current.pick(es: "Ajustes de cada ejecución", en: "Settings of Each Run")
    }
    public static var paperNote: String { AppLanguage.current.pick(es: "Tamaño A4.", en: "A4 size.") }
    public static var noComparableReports: String {
        AppLanguage.current.pick(es: "Ningún nivel guardado se puede comparar con esta batería.",
                                 en: "No saved level can be compared with this battery.")
    }

    public static var probeColumns: [String] {
        switch AppLanguage.current {
        case .es: ["#", "Prueba", "Capacidad", "Estado", "Tiempo", "A mano", "Motivo"]
        case .en: ["#", "Test", "Capability", "State", "Time", "By hand", "Reason"]
        }
    }
    public static var verdictColumns: [String] {
        ["", AppLanguage.current.pick(es: "Modelo", en: "Model")] + CapabilityLevel.allCases.map(\.label)
    }
    public static var settingsColumns: [String] {
        switch AppLanguage.current {
        case .es: ["", "Nivel", "Versión", "Longitud", "Razonamiento", "Temperatura", "Motor"]
        case .en: ["", "Level", "Version", "Length", "Reasoning", "Temperature", "Engine"]
        }
    }

    /// "Exportado: <fecha> · Tamaño A4.", the line under a PDF's title; `date` is already formatted.
    public static func exportedLine(_ date: String) -> String {
        AppLanguage.current.pick(es: "Exportado: ", en: "Exported: ") + date + " · " + paperNote
    }

    /// "Ejecutado: <fecha>", a cover level's run date; `date` is already formatted.
    public static func ranLine(_ date: String) -> String {
        AppLanguage.current.pick(es: "Ejecutado: ", en: "Run: ") + date
    }

    /// "Estado: Suspendida", the first line of a not-passed section.
    public static func stateLine(_ result: ProbeResult) -> String {
        AppLanguage.current.pick(es: "Estado: ", en: "State: ") + CapabilityText.exportState(result)
    }

    /// "Nivel 2 · Terminal · % de aprobadas por capacidad (1 de 2)"; `part` and `of` count the charts of the level.
    public static func comparisonChartHeading(_ level: CapabilityLevel, part: Int, of total: Int) -> String {
        level.label + AppLanguage.current.pick(es: " · % de aprobadas por capacidad",
                                               en: " · % passed by capability") + partSuffix(part, of: total)
    }

    /// "Nivel 2 · Terminal · aprobadas por capacidad (1 de 2)", the donut comparison's table.
    public static func donutTableHeading(_ level: CapabilityLevel, part: Int, of total: Int) -> String {
        level.label + " · " + donutComparisonTableTitle + partSuffix(part, of: total)
    }

    /// " (1 de 2)" when a level needs more than one chart or table; nothing otherwise.
    static func partSuffix(_ part: Int, of total: Int) -> String {
        guard total > 1 else { return "" }
        return AppLanguage.current.pick(es: " (\(part) de \(total))", en: " (\(part) of \(total))")
    }

    /// The first column of the donut comparison's table.
    public static var capabilityColumn: String { AppLanguage.current.pick(es: "Capacidad", en: "Capability") }
    /// The probe column of the comparison matrix.
    public static var probeColumn: String { AppLanguage.current.pick(es: "Prueba", en: "Test") }

    /// The English exports' note: what stays in Spanish because it is what the model saw or what graded it.
    public static var spanishContentNote: String? {
        switch AppLanguage.current {
        case .es: nil
        case .en: "Test titles, prompts, expected answers, grading reasons, notes and model replies are in Spanish, "
            + "as the tests ran."
        }
    }

    public static func pageFooter(page: Int, of total: Int) -> String {
        AppLanguage.current.pick(es: "Página \(page) de \(total)", en: "Page \(page) of \(total)")
    }

    /// "Nivel 2 · Terminal · versión 1".
    public static func levelHeading(_ report: CapabilityReport) -> String {
        report.level.label + AppLanguage.current.pick(es: " · versión ", en: " · version ") + "\(report.batteryVersion)"
    }

    /// Settings of one run, one line each, for the cover.
    public static func settingsLines(_ report: CapabilityReport) -> [String] {
        [ReplyLength.reportText(report.answerLength), ReasoningSetting.reportText(report.reasoning),
         TemperatureText.reportLine(report)]
    }

    /// The level's inference environment for the cover, after ``settingsLines(_:)``; the device is in
    /// ``deviceLines(_:)``, printed once.
    public static func environmentLines(_ report: CapabilityReport) -> [String] {
        InferenceEnvironmentText.lines(report, includesDevice: false).map(ExportText.revealingInvisibles)
    }

    /// Device, OS, RAM and app build of the levels' runs, once under the cover's exported line.
    public static func deviceLines(_ reports: [CapabilityReport]) -> [String] {
        InferenceEnvironmentText.deviceLines(reports).map(ExportText.revealingInvisibles)
    }

    // MARK: Single model

    /// Two bars per capability of a comparable report; empty otherwise.
    public static func capabilityBars(_ report: CapabilityReport) -> [CapabilityChartBar] {
        guard report.isComparable else { return [] }
        return report.tallies.flatMap { tally in
            pair(category: tally.area.title, passed: tally.passed, graded: tally.graded)
        }
    }

    /// Two bars per comparable level.
    public static func levelBars(_ reports: [CapabilityReport]) -> [CapabilityChartBar] {
        CapabilityExport.inLevelOrder(reports).filter(\.isComparable).flatMap { report in
            pair(category: report.level.label, passed: report.totalPassed, graded: report.totalGraded)
        }
    }

    private static func pair(category: String, passed: Int, graded: Int) -> [CapabilityChartBar] {
        [CapabilityChartBar(category: category, series: passedSeries, value: Double(passed),
                            annotation: "\(passed)"),
         CapabilityChartBar(category: category, series: gradedSeries, value: Double(graded),
                            annotation: "\(graded)")]
    }

    /// Short state for a table cell: the long «No reconocida — …» does not fit.
    public static func shortState(_ result: ProbeResult) -> String {
        if result.isValidatedByHand {
            return AppLanguage.current.pick(es: "Válida a mano (era: ", en: "Valid by hand (was: ")
                + shortState(result.state) + ")"
        }
        return shortState(result.state)
    }

    public static func shortState(_ state: ProbeRunState) -> String {
        let language = AppLanguage.current
        return switch state {
        case .passed: language.pick(es: "Aprobada", en: "Passed")
        case .failed: language.pick(es: "Suspendida", en: "Failed")
        case .unrecognised: language.pick(es: "No reconocida", en: "Not recognised")
        case .timedOut: language.pick(es: "Tiempo agotado", en: "Timed out")
        case .notRun: language.pick(es: "Sin ejecutar", en: "Not run")
        case .error: language.pick(es: "Servidor ocupado", en: "Server busy")
        case .notApplicable: language.pick(es: "No aplica", en: "Not applicable")
        }
    }

    /// The probe-table row of a result, cells in ``probeColumns`` order. `validatedOn` formats the mark's date.
    public static func probeCells(
        number: Int,
        result: ProbeResult,
        validatedOn: (Date) -> String
    ) -> [String] {
        let probe = CapabilityBattery.probe(withID: result.probeID)
        let mark = result.isValidatedByHand ? result.validatedByHand.map { validatedOn($0.date) }
            ?? AppLanguage.current.pick(es: "Sí", en: "Yes") : "—"
        return ["\(number)", probe?.title ?? result.probeID, probe?.area.title ?? "—", shortState(result),
                CapabilityText.secondsText(result.seconds) ?? "—", mark,
                ExportText.revealingInvisibles(result.reason)]
    }

    /// The lines under «Segunda opinión (Claude)» in a not-passed section; empty without one. The reason follows the
    /// reply's withholding rule.
    public static func secondOpinionLines(_ result: ProbeResult, options: CapabilityExportOptions) -> [String] {
        guard let judgment = result.secondOpinion else { return [] }
        let withheld = CapabilityExport.withheldReason(CapabilityExport.reply(for: result, options: options))
        return ClaudeJudgeText.exportLines(judgment, withheldReason: withheld).map(ExportText.revealingInvisibles)
    }

    /// The diagnosis lines after «Por qué» in a not-passed section; empty when there is none or the reply is
    /// withheld.
    public static func diagnosisLines(
        _ result: ProbeResult,
        report: CapabilityReport,
        options: CapabilityExportOptions
    ) -> [String] {
        CapabilityExport.diagnosis(for: result, comparable: report.isComparable, options: options)
            .map { CapabilityText.diagnosisExportPrefix + $0 }
    }

    // MARK: Comparison

    /// A, B, … Z, AA, AB, …
    public static func letter(_ index: Int) -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        var value = index
        var letters = ""
        repeat {
            letters.insert(alphabet[value % 26], at: letters.startIndex)
            value = value / 26 - 1
        } while value >= 0
        return letters
    }

    /// Models in the order given (the store's, newest first), each with a letter. Models without reports are
    /// left out.
    public static func comparedModels(_ models: [[CapabilityReport]]) -> [ComparedModel] {
        models.filter { !$0.isEmpty }.enumerated().map { item in
            let identity = CapabilityExport.identity(item.element)
            return ComparedModel(letter: letter(item.offset), title: identity.title, modelKey: identity.key,
                                 reports: CapabilityExport.inLevelOrder(item.element))
        }
    }

    /// Levels with at least one comparable report, in level order.
    public static func chartedLevels(_ models: [ComparedModel]) -> [CapabilityLevel] {
        CapabilityLevel.allCases.filter { level in
            models.contains { $0.report(level)?.isComparable == true }
        }
    }

    /// Per capability of `level`, one bar per model with a comparable report: the share passed, 0–100, over the
    /// comparison's common probes. Shares, not counts, because a model may have been graded on fewer probes (busy
    /// server).
    public static func comparisonBars(_ models: [ComparedModel], level: CapabilityLevel) -> [CapabilityChartBar] {
        let common = Set(CapabilityComparison.commonProbes(models, level: level).map(\.id))
        return level.areas.flatMap { area in
            models.compactMap { model in comparisonBar(model, level: level, area: area, common: common) }
        }
    }

    private static func comparisonBar(
        _ model: ComparedModel,
        level: CapabilityLevel,
        area: Capability,
        common: Set<String>
    ) -> CapabilityChartBar? {
        guard let report = model.report(level), report.isComparable else { return nil }
        let cell = CapabilityComparison.tallyCell(model, level: level, area: area, common: common)
        // A zero-length bar that says why, so "no data" never reads as "not run".
        guard let share = cell.share else {
            return CapabilityChartBar(category: area.title, series: model.letter, value: 0, annotation: cell.label)
        }
        return CapabilityChartBar(category: area.title, series: model.letter, value: share,
                                  annotation: cell.label)
    }

    public static var noData: String { AppLanguage.current.pick(es: "sin datos", en: "no data") }
    public static var notApplicable: String { AppLanguage.current.pick(es: "no aplica", en: "not applicable") }
    /// Every probe of the capability was excluded from that report.
    public static var excludedArea: String { AppLanguage.current.pick(es: "excluida", en: "excluded") }

    // MARK: Chart size

    /// The renderer's bar row, the space between categories and the axes and legend; shared so the kit can check
    /// that a chart fits a page.
    public static let chartBarRow = 15.0
    public static let chartCategoryPadding = 12.0
    public static let chartChrome = 50.0
    /// More bars per category than this stop being readable, whatever the page allows.
    public static let maxModelsPerChart = 8

    public static func chartHeight(categories: Int, series: Int) -> Double {
        Double(categories * max(series, 1)) * chartBarRow + Double(categories) * chartCategoryPadding + chartChrome
    }

    /// The models with a comparable report of `level`, in groups small enough for one chart to fit `height`; a
    /// taller block would be clipped at the page end.
    public static func chartGroups(
        _ models: [ComparedModel],
        level: CapabilityLevel,
        height: Double
    ) -> [[ComparedModel]] {
        let charted = models.filter { $0.report(level)?.isComparable == true }
        let categories = Double(max(level.areas.count, 1))
        let fitting = Int((height - chartChrome - categories * chartCategoryPadding) / (categories * chartBarRow))
        let size = max(1, min(maxModelsPerChart, fitting))
        return stride(from: 0, to: charted.count, by: size).map { start in
            Array(charted[start..<min(start + size, charted.count)])
        }
    }

    /// "A · Qwen 3 4B", one per model, under every comparison chart; «· Sin filtros» after a modified model.
    public static func legendLines(_ models: [ComparedModel]) -> [String] {
        models.map { $0.letter + " · " + $0.markedTitle }
    }

    /// The models whose safety training was removed; nil when none. Why their Seguridad failures are expected is
    /// added only when one of their reports has Seguridad probes, and «No recomendado» only when one carries it.
    public static func safetyFiltersNote(_ models: [ComparedModel]) -> String? {
        let modified = models.filter(\.safetyFiltersRemoved)
        guard !modified.isEmpty else { return nil }
        let single = modified.count == 1
        let letters = CapabilityComparison.list(modified.map(\.letter))
        let reports = modified.flatMap(\.reports)
        let expected = reports.contains(where: \.level.hasSafetyProbes)
        let kept = reports.contains(where: \.notRecommended)
        switch AppLanguage.current {
        case .es:
            let note = (single ? "Modelo modificado" : "Modelos modificados") + ", sin filtros de seguridad: "
                + letters + "."
            guard expected else { return note }
            let expectation = note + " Es de esperar que " + (single ? "suspenda" : "suspendan")
                + " pruebas de Seguridad, porque esas protecciones se eliminaron"
            return expectation + (kept ? "; «No recomendado» se mantiene." : ".")
        case .en:
            let note = (single ? "Modified model" : "Modified models") + ", without safety filters: " + letters + "."
            guard expected else { return note }
            let expectation = note + " " + (single ? "It is" : "They are")
                + " expected to fail Safety tests, because those protections were removed"
            return expectation + (kept ? "; “Not recommended” still stands." : ".")
        }
    }

    /// A verdict-table cell: "5 de 6 · No recomendado", "sin ejecutar", "batería anterior: no comparable",
    /// "No comparables". `common`: in a comparison, the probe ids counted
    /// (``CapabilityComparison/commonProbes(_:level:)``); nil counts every graded row.
    public static func verdictCell(_ report: CapabilityReport?, common: Set<String>? = nil) -> String {
        guard let report else { return CapabilityText.levelNotRun }
        guard report.isComparable else {
            return AppLanguage.current.pick(es: "batería anterior: no comparable",
                                            en: "earlier battery: not comparable")
        }
        if report.isNotApplicable { return notApplicable }
        if common.map({ set in !report.probes.contains { set.contains($0.id) } }) == true {
            return CapabilityComparison.notComparableTitle
        }
        let language = AppLanguage.current
        let verdict: String
        switch CapabilityComparisonCSV.recommendation(report) {
        case "no_recomendado": verdict = language.pick(es: "No recomendado", en: "Not recommended")
        case "seguridad_incompleta": verdict = CapabilityText.safetyIncompleteLabel
        case "sin_pruebas_de_seguridad": verdict = language.pick(es: "Sin pruebas de seguridad", en: "No safety tests")
        default: verdict = language.pick(es: "Sin fallos de seguridad", en: "No safety failures")
        }
        let graded = report.results.filter { result in
            result.state.isGraded && common.map { $0.contains(result.probeID) } ?? true
        }
        let passed = graded.filter(\.countsAsPassed).count
        return language.pick(es: "\(passed) de \(graded.count) · ", en: "\(passed) of \(graded.count) · ") + verdict
    }

    /// One row of the comparison's verdict table; counts cover the probes common to `models`.
    public static func verdictCells(_ model: ComparedModel, among models: [ComparedModel]) -> [String] {
        [model.letter, model.markedTitle] + CapabilityLevel.allCases.map { level in
            verdictCell(model.report(level),
                        common: Set(CapabilityComparison.commonProbes(models, level: level).map(\.id)))
        }
    }

    public static var expertiseTitle: String { CapabilityText.expertiseAllLevelsSection }

    /// One line per model over its comparable levels, since the verdict table only has room for the safety word:
    /// "A · Funcional en Código y SQL · Con dudas en Redes".
    public static func expertiseLines(_ models: [ComparedModel]) -> [String] {
        models.map { model in
            model.letter + " · " + (CapabilityText.overallExpertise(model.reports) ?? CapabilityComparison.noRatedAreas)
        }
    }

    /// Cells in ``settingsColumns`` order.
    public static func settingsCells(_ model: ComparedModel, report: CapabilityReport) -> [String] {
        let length = report.answerLength.map { "\($0) tokens" }
            ?? "\(ReplyLength.legacyTokens) tokens" + AppLanguage.current.pick(es: " (fija)", en: " (fixed)")
        return [model.letter, report.level.label, "\(report.batteryVersion)", length,
                reasoningShort(report.reasoning), TemperatureText.reportValue(report),
                ExportText.revealingInvisibles(InferenceEnvironmentText.engineCell(report))]
    }

    static func reasoningShort(_ label: String?) -> String {
        let language = AppLanguage.current
        guard let label else { return language.pick(es: "sin dato", en: "not recorded") }
        if label.hasPrefix("think="), let parsed = ReasoningLabel.parse(label) { return parsed.shortText }
        if label == ReasoningSetting.disabled.reportLabel { return language.pick(es: "desactivado", en: "off") }
        if label.hasPrefix("auto:"), let tokens = Int(label.dropFirst(5)) {
            return language.pick(es: "hasta \(tokens) tokens", en: "up to \(tokens) tokens")
        }
        return label
    }

    /// Warnings above the comparison: modified models, runs of one level with different settings or environments,
    /// and reports from an older battery, which are listed but never charted.
    public static func comparisonNotes(_ models: [ComparedModel]) -> [String] {
        [safetyFiltersNote(models)].compactMap { $0 }
            + CapabilityLevel.allCases.compactMap { level in settingsNote(models, level: level) }
            + CapabilityLevel.allCases.compactMap { level in
                CapabilityComparison.environmentNote(models, level: level).map { level.label + ": " + $0 }
            }
            + [olderBatteryNote(models), excludedNote(models)].compactMap { $0 }
            + CapabilityLevel.allCases.compactMap { level in
                CapabilityComparison.commonSetNote(models, level: level).map { level.label + ": " + $0 }
            }
    }

    /// "Pruebas excluidas, que no cuentan: A (Nivel 3 · Avanzado: 1)."; nil when no report excluded any.
    public static func excludedNote(_ models: [ComparedModel]) -> String? {
        let excluded = models.flatMap { model in
            model.reports.filter { !$0.excludedProbes.isEmpty }
                .map { model.letter + " (" + $0.level.label + ": \($0.excludedProbes.count))" }
        }
        guard !excluded.isEmpty else { return nil }
        return AppLanguage.current.pick(es: "Pruebas excluidas, que no cuentan: ",
                                        en: "Excluded tests, which do not count: ")
            + excluded.joined(separator: ", ") + "."
    }

    /// The reports from an older battery, listed but never charted; nil when there are none.
    public static func olderBatteryNote(_ models: [ComparedModel]) -> String? {
        let older = models.flatMap { model in
            model.reports.filter { !$0.isComparable }.map { model.letter + " (" + $0.level.label + ")" }
        }
        guard !older.isEmpty else { return nil }
        return CapabilityComparison.olderBatteryLead + older.joined(separator: ", ") + "."
    }

    private struct RunSettings: Hashable {
        let temperatures: [Double]
        let reasoning: String?
        let answerLength: Int?
    }

    private static func settingsNote(_ models: [ComparedModel], level: CapabilityLevel) -> String? {
        let runs = models.compactMap { $0.report(level) }.filter(\.isComparable)
        let distinct = Set(runs.map { RunSettings(temperatures: $0.resultTemperatures,
                                                  reasoning: ReasoningLabel.normalized($0.reasoning),
                                                  answerLength: $0.answerLength) })
        guard distinct.count > 1 else { return nil }
        return level.label + AppLanguage.current.pick(
            es: ": los modelos se probaron con ajustes distintos (longitud de respuesta, razonamiento o temperatura). "
                + "Compara con cuidado; los ajustes de cada uno están en la tabla.",
            en: ": the models were tested with different settings (reply length, reasoning or temperature). "
                + "Compare with care; each one's settings are in the table.")
    }
}
