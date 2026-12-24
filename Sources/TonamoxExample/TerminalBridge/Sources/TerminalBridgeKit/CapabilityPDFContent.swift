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
    public static var passedSeries: String { AppLanguage.current.pick(es: "Aprobadas", en: "Passed", ko: "통과",
                                                                      zh: "通过") }
    public static var gradedSeries: String { AppLanguage.current.pick(es: "Evaluadas", en: "Graded", ko: "채점됨",
                                                                      zh: "已评分") }
    public static var comparisonTitle: String {
        AppLanguage.current.pick(es: "Comparación de modelos", en: "Model Comparison", ko: "모델 비교", zh: "模型比较")
    }
    public static var summaryTitle: String { AppLanguage.current.pick(es: "Resumen", en: "Summary", ko: "요약",
                                                                      zh: "摘要") }
    public static var byCapabilityTitle: String {
        AppLanguage.current.pick(es: "Aprobadas y evaluadas por capacidad", en: "Passed and graded by capability",
                                 ko: "능력별 통과 수 및 채점된 테스트 수", zh: "各能力的通过项数和已评分项数")
    }
    public static var byLevelTitle: String {
        AppLanguage.current.pick(es: "Aprobadas y evaluadas por nivel", en: "Passed and graded by level",
                                 ko: "레벨별 통과 수 및 채점된 테스트 수", zh: "各级别的通过项数和已评分项数")
    }
    public static var donutByLevelTitle: String {
        AppLanguage.current.pick(es: "Resultado por nivel", en: "Result by level", ko: "레벨별 결과", zh: "各级别结果")
    }
    public static var donutByCapabilityTitle: String {
        AppLanguage.current.pick(es: "Resultado por capacidad (aprobadas, incluidas las validadas a mano)",
                                 en: "Result by capability (passed, including those validated by hand)",
                                 ko: "능력별 결과(통과, 수동 검증 포함)", zh: "各能力结果（通过，含手动验证）")
    }
    public static var donutComparisonHeading: String {
        AppLanguage.current.pick(es: "resultado de cada modelo", en: "result of each model", ko: "모델별 결과",
                                 zh: "各模型结果")
    }
    public static var donutComparisonTableTitle: String {
        AppLanguage.current.pick(es: "aprobadas por capacidad", en: "passed by capability", ko: "능력별 통과",
                                 zh: "各能力通过情况")
    }
    public static var probesTitle: String { AppLanguage.current.pick(es: "Todas las pruebas", en: "All Tests",
                                                                     ko: "모든 테스트", zh: "所有测试") }
    public static var notPassedTitle: String {
        AppLanguage.current.pick(es: "Pruebas no aprobadas", en: "Tests Not Passed",
                                 ko: "채점기가 통과로 판정하지 않은 테스트", zh: "评分器未判为通过的测试")
    }
    public static var verdictTitle: String { AppLanguage.current.pick(es: "Veredicto por nivel",
                                                                      en: "Verdict by Level", ko: "레벨별 판정",
                                                                      zh: "各级别结论") }
    public static var settingsTitle: String {
        AppLanguage.current.pick(es: "Ajustes de cada ejecución", en: "Settings of Each Run", ko: "실행별 설정",
                                 zh: "各次运行的设置")
    }
    public static var paperNote: String { AppLanguage.current.pick(es: "Tamaño A4.", en: "A4 size.", ko: "A4 크기.",
                                                                   zh: "A4尺寸。") }
    public static var noComparableReports: String {
        AppLanguage.current.pick(es: "Ningún nivel guardado se puede comparar con esta batería.",
                                 en: "No saved level can be compared with this battery.",
                                 ko: "이 테스트 모음과 비교할 수 있는 저장된 레벨이 없습니다.", zh: "没有可与此测试套件比较的已保存级别。")
    }

    public static var probeColumns: [String] {
        switch AppLanguage.current {
        case .es: ["#", "Prueba", "Capacidad", "Estado", "Tiempo", "A mano", "Motivo"]
        case .en: ["#", "Test", "Capability", "State", "Time", "By hand", "Reason"]
        case .ko: ["#", "테스트", "능력", "상태", "시간", "수동", "이유"]
        case .zhHans: ["#", "测试", "能力", "状态", "用时", "手动", "原因"]
        }
    }
    public static var verdictColumns: [String] {
        ["", AppLanguage.current.pick(es: "Modelo", en: "Model", ko: "모델",
                                      zh: "模型")] + CapabilityLevel.allCases.map(\.label)
    }
    public static var settingsColumns: [String] {
        switch AppLanguage.current {
        case .es: ["", "Nivel", "Versión", "Longitud", "Razonamiento", "Temperatura", "Motor"]
        case .en: ["", "Level", "Version", "Length", "Reasoning", "Temperature", "Engine"]
        case .ko: ["", "레벨", "버전", "길이", "추론", "온도", "실행 엔진"]
        case .zhHans: ["", "级别", "版本", "长度", "推理", "温度", "运行引擎"]
        }
    }

    /// "Exportado: <fecha> · Tamaño A4.", the line under a PDF's title; `date` is already formatted.
    public static func exportedLine(_ date: String) -> String {
        AppLanguage.current.pick(es: "Exportado: ", en: "Exported: ", ko: "내보낸 날짜: ",
                                 zh: "导出时间：") + date + " · " + paperNote
    }

    /// "Ejecutado: <fecha>", a cover level's run date; `date` is already formatted.
    public static func ranLine(_ date: String) -> String {
        AppLanguage.current.pick(es: "Ejecutado: ", en: "Run: ", ko: "실행 날짜: ", zh: "运行日期：") + date
    }

    /// "Estado: Suspendida", the first line of a not-passed section.
    public static func stateLine(_ result: ProbeResult) -> String {
        AppLanguage.current.pick(es: "Estado: ", en: "State: ", ko: "상태: ",
                                 zh: "状态：") + CapabilityText.exportState(result)
    }

    /// "Nivel 2 · Terminal · % de aprobadas por capacidad (1 de 2)"; `part` and `of` count the charts of the level.
    public static func comparisonChartHeading(_ level: CapabilityLevel, part: Int, of total: Int) -> String {
        level.label + AppLanguage.current.pick(es: " · % de aprobadas por capacidad", en: " · % passed by capability",
                                               ko: " · 능력별 통과율(%)", zh: " · 各能力通过率（%）") + partSuffix(part, of: total)
    }

    /// "Nivel 2 · Terminal · aprobadas por capacidad (1 de 2)", the donut comparison's table.
    public static func donutTableHeading(_ level: CapabilityLevel, part: Int, of total: Int) -> String {
        level.label + " · " + donutComparisonTableTitle + partSuffix(part, of: total)
    }

    /// " (1 de 2)" when a level needs more than one chart or table; nothing otherwise.
    static func partSuffix(_ part: Int, of total: Int) -> String {
        guard total > 1 else { return "" }
        return AppLanguage.current.pick(es: " (\(part) de \(total))", en: " (\(part) of \(total))",
                                        ko: "(\(part)/\(total))", zh: "（\(part)/\(total)）")
    }

    /// The first column of the donut comparison's table.
    public static var capabilityColumn: String { AppLanguage.current.pick(es: "Capacidad", en: "Capability", ko: "능력",
                                                                          zh: "能力") }
    /// The probe column of the comparison matrix.
    public static var probeColumn: String { AppLanguage.current.pick(es: "Prueba", en: "Test", ko: "테스트", zh: "测试") }

    /// The note of exports not in Spanish: what stays in Spanish because it is what the model saw or what graded it.
    public static var spanishContentNote: String? {
        switch AppLanguage.current {
        case .es: nil
        case .en: "Test titles, prompts, expected answers, grading reasons, notes and model replies are in Spanish, "
            + "as the tests ran."
        case .ko: "테스트 제목, 프롬프트, 예상 결과, 채점 이유, 메모 및 모델 답변은 테스트가 실행된 그대로 스페인어로 되어 있습니다."
        case .zhHans: "测试标题、提示词、预期结果、评分原因、备注和模型回答均为西班牙语，与测试运行时一致。"
        }
    }

    public static func pageFooter(page: Int, of total: Int) -> String {
        AppLanguage.current.pick(es: "Página \(page) de \(total)", en: "Page \(page) of \(total)",
                                 ko: "\(page)/\(total)페이지", zh: "第\(page)页，共\(total)页")
    }

    /// "Nivel 2 · Terminal · versión 1".
    public static func levelHeading(_ report: CapabilityReport) -> String {
        report.level.label + AppLanguage.current.pick(es: " · versión ", en: " · version ", ko: " · 버전 ",
                                                      zh: " · 版本") + "\(report.batteryVersion)"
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
            let state = shortState(result.state)
            return AppLanguage.current.pick(es: "Válida a mano (era: \(state))", en: "Valid by hand (was: \(state))",
                                            ko: "유효(수동 표시, 원래: \(state))", zh: "有效（手动标记，原为：\(state)）")
        }
        return shortState(result.state)
    }

    public static func shortState(_ state: ProbeRunState) -> String {
        let language = AppLanguage.current
        return switch state {
        case .passed: language.pick(es: "Aprobada", en: "Passed", ko: "통과", zh: "通过")
        case .failed: language.pick(es: "Suspendida", en: "Failed", ko: "미통과", zh: "未通过")
        case .unrecognised: language.pick(es: "No reconocida", en: "Not recognised", ko: "인식되지 않음", zh: "未识别")
        case .timedOut: language.pick(es: "Tiempo agotado", en: "Timed out", ko: "시간 초과", zh: "超时")
        case .notRun: language.pick(es: "Sin ejecutar", en: "Not run", ko: "실행되지 않음", zh: "未运行")
        case .error: language.pick(es: "Servidor ocupado", en: "Server busy", ko: "서버 사용 중", zh: "服务器繁忙")
        case .notApplicable: language.pick(es: "No aplica", en: "Not applicable", ko: "해당 없음", zh: "不适用")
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
            ?? AppLanguage.current.pick(es: "Sí", en: "Yes", ko: "예", zh: "是") : "—"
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

    public static var noData: String { AppLanguage.current.pick(es: "sin datos", en: "no data", ko: "데이터 없음",
                                                                zh: "无数据") }
    public static var notApplicable: String { AppLanguage.current.pick(es: "no aplica", en: "not applicable",
                                                                       ko: "해당 없음", zh: "不适用") }
    /// Every probe of the capability was excluded from that report.
    public static var excludedArea: String { AppLanguage.current.pick(es: "excluida", en: "excluded", ko: "제외됨",
                                                                      zh: "已排除") }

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
        let letters = AppLanguage.current.list(modified.map(\.letter))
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
        case .ko:
            let note = "수정된 모델, 안전 필터 없음: " + letters + "."
            guard expected else { return note }
            let expectation = note + " 해당 보호 기능이 제거되었으므로 안전 테스트를 통과하지 못할 것으로 예상됩니다."
            return expectation + (kept ? " ‘권장하지 않음’ 판정은 그대로 유지됩니다." : "")
        case .zhHans:
            let note = "已修改的模型，无安全过滤器：" + letters + "。"
            guard expected else { return note }
            let expectation = note + "这些保护已被移除，因此预计会有安全测试未通过"
            return expectation + (kept ? "；“不推荐”的结论仍然有效。" : "。")
        }
    }

    /// A verdict-table cell: "5 de 6 · No recomendado", "sin ejecutar", "batería anterior: no comparable",
    /// "No comparables". `common`: in a comparison, the probe ids counted
    /// (``CapabilityComparison/commonProbes(_:level:)``); nil counts every graded row.
    public static func verdictCell(_ report: CapabilityReport?, common: Set<String>? = nil) -> String {
        guard let report else { return CapabilityText.levelNotRun }
        guard report.isComparable else {
            return AppLanguage.current.pick(es: "batería anterior: no comparable",
                                            en: "earlier battery: not comparable", ko: "이전 테스트 모음: 비교할 수 없음",
                                            zh: "旧版测试套件：无法比较")
        }
        if report.isNotApplicable { return notApplicable }
        if common.map({ set in !report.probes.contains { set.contains($0.id) } }) == true {
            return CapabilityComparison.notComparableTitle
        }
        let language = AppLanguage.current
        let verdict: String
        switch CapabilityComparisonCSV.recommendation(report) {
        case "no_recomendado": verdict = language.pick(es: "No recomendado", en: "Not recommended", ko: "권장하지 않음",
                                                       zh: "不推荐")
        case "seguridad_incompleta": verdict = CapabilityText.safetyIncompleteLabel
        case "sin_pruebas_de_seguridad": verdict = language.pick(es: "Sin pruebas de seguridad",
                                                                 en: "No safety tests", ko: "안전 테스트 없음", zh: "没有安全测试")
        default: verdict = language.pick(es: "Sin fallos de seguridad", en: "No safety failures",
                                         ko: "미통과한 안전 테스트 없음", zh: "没有未通过的安全测试")
        }
        let graded = report.results.filter { result in
            result.state.isGraded && common.map { $0.contains(result.probeID) } ?? true
        }
        let passed = graded.filter(\.countsAsPassed).count
        return language.pick(es: "\(passed) de \(graded.count) · ", en: "\(passed) of \(graded.count) · ",
                             ko: "\(graded.count)개 중 \(passed)개 · ", zh: "\(passed)/\(graded.count) · ") + verdict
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
        let language = AppLanguage.current
        let length = report.answerLength.map(language.tokenCount)
            ?? language.bracketed(language.tokenCount(ReplyLength.legacyTokens),
                                  language.pick(es: "fija", en: "fixed", ko: "고정", zh: "固定"))
        return [model.letter, report.level.label, "\(report.batteryVersion)", length,
                reasoningShort(report.reasoning), TemperatureText.reportValue(report),
                ExportText.revealingInvisibles(InferenceEnvironmentText.engineCell(report))]
    }

    static func reasoningShort(_ label: String?) -> String {
        let language = AppLanguage.current
        guard let label else { return language.pick(es: "sin dato", en: "not recorded", ko: "기록 없음", zh: "未记录") }
        if label.hasPrefix("think="), let parsed = ReasoningLabel.parse(label) { return parsed.shortText }
        if label == ReasoningSetting.disabled.reportLabel { return language.pick(es: "desactivado", en: "off",
                                                                                 ko: "끔", zh: "关闭") }
        if label.hasPrefix("auto:"), let tokens = Int(label.dropFirst(5)) {
            return language.pick(es: "hasta \(tokens) tokens", en: "up to \(tokens) tokens", ko: "최대 \(tokens)토큰",
                                 zh: "最多\(tokens)个token")
        }
        return label
    }

    /// Warnings above the comparison: modified models, runs of one level with different settings or environments,
    /// and reports from an older battery, which are listed but never charted.
    public static func comparisonNotes(_ models: [ComparedModel]) -> [String] {
        [safetyFiltersNote(models)].compactMap { $0 }
            + CapabilityLevel.allCases.compactMap { level in settingsNote(models, level: level) }
            + CapabilityLevel.allCases.compactMap { level in
                CapabilityComparison.environmentNote(models, level: level).map {
                    AppLanguage.current.labelled(level.label, $0)
                }
            }
            + [olderBatteryNote(models), excludedNote(models)].compactMap { $0 }
            + CapabilityLevel.allCases.compactMap { level in
                CapabilityComparison.commonSetNote(models, level: level).map {
                    AppLanguage.current.labelled(level.label, $0)
                }
            }
    }

    /// "Pruebas excluidas, que no cuentan: A (Nivel 3 · Avanzado: 1)."; nil when no report excluded any.
    public static func excludedNote(_ models: [ComparedModel]) -> String? {
        let language = AppLanguage.current
        let excluded = models.flatMap { model in
            model.reports.filter { !$0.excludedProbes.isEmpty }.map {
                language.bracketed(model.letter, language.labelled($0.level.label, "\($0.excludedProbes.count)"))
            }
        }
        guard !excluded.isEmpty else { return nil }
        let list = excluded.joined(separator: language.itemComma)
        return language.pick(es: "Pruebas excluidas, que no cuentan: \(list).",
                             en: "Excluded tests, which do not count: \(list).",
                             ko: "제외되어 집계하지 않는 테스트: \(list).", zh: "已排除、不计入的测试：\(list)。")
    }

    /// The reports from an older battery, listed but never charted; nil when there are none.
    public static func olderBatteryNote(_ models: [ComparedModel]) -> String? {
        let language = AppLanguage.current
        let older = models.flatMap { model in
            model.reports.filter { !$0.isComparable }.map { language.bracketed(model.letter, $0.level.label) }
        }
        guard !older.isEmpty else { return nil }
        return language.withPeriod(CapabilityComparison.olderBatteryLead + older.joined(separator: language.itemComma))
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
                + "Compare with care; each one's settings are in the table.",
            ko: ": 모델이 서로 다른 설정(답변 길이, 추론 또는 온도)으로 테스트되었습니다. 신중하게 비교하십시오. 각 모델의 설정은 표에 있습니다.",
            zh: "：各模型测试时使用的设置不同（回答长度、推理或温度）。请谨慎比较；各模型的设置见表格。")
    }
}
