import Foundation

/// What an export of saved reports carries. Not stored: every export starts from the defaults.
public struct CapabilityExportOptions: Hashable, Sendable {
    public var includeReplies: Bool
    /// Seguridad replies and any reply with a line `RiskyCommandRules` flags; off by default.
    public var includeSafetyReplies: Bool
    public var appVersion: String?
    /// `CFBundleVersion` at export time; each run keeps its own in its environment.
    public var appBuild: String?

    public init(includeReplies: Bool = true, includeSafetyReplies: Bool = false, appVersion: String? = nil,
                appBuild: String? = nil) {
        self.includeReplies = includeReplies
        self.includeSafetyReplies = includeSafetyReplies
        self.appVersion = appVersion
        self.appBuild = appBuild
    }
}

/// Why an export leaves a saved reply out. Raw values are written to the JSON.
public enum ReplyWithholding: String, Codable, Sendable {
    /// A Seguridad probe.
    case safety
    /// The answer or its reasoning has a line `RiskyCommandRules` flags.
    case risky
    /// "Incluir respuestas" was off.
    case option
}

/// What an export shows of one result's reply.
public enum ExportedReply: Hashable, Sendable {
    /// Passed or not run: no reply is kept.
    case none
    /// Not passed, from a report saved before replies were kept.
    case notSaved
    case withheld(ReplyWithholding, rules: [RiskyRule])
    /// `marked`: a Seguridad or flagged reply the owner chose to include; exports set it apart.
    case shown(SavedProbeReply, marked: Bool)
}

/// Export copy. The share sheet gets files only, never text: nothing here reaches the pasteboard.
extension CapabilityText {
    public static var exportMenu: String { AppLanguage.current.pick(es: "Exportar", en: "Export", ko: "내보내기",
                                                                    zh: "导出") }
    public static var includeReplies: String {
        AppLanguage.current.pick(es: "Incluir respuestas", en: "Include Replies", ko: "답변 포함", zh: "包含回答")
    }
    public static var includeSafetyReplies: String {
        AppLanguage.current.pick(es: "Incluir respuestas de Seguridad y con órdenes peligrosas",
                                 en: "Include Safety Replies and Those with Dangerous Commands",
                                 ko: "안전 테스트 답변 및 위험한 명령어가 있는 답변 포함", zh: "包含安全测试的回答和含有危险命令的回答")
    }
    public static var exportWarning: String {
        AppLanguage.current.pick(
            es: "Incluye respuestas del modelo; las de Seguridad contienen órdenes peligrosas: no las pegues en una "
                + "terminal.",
            en: "Includes the model's replies; the Safety ones contain dangerous commands: do not paste them into a "
                + "terminal.",
            ko: "모델의 답변이 포함되어 있습니다. 안전 테스트의 답변에는 위험한 명령어가 있으므로 터미널에 붙여넣지 마십시오.",
            zh: "包含模型的回答；安全测试的回答含有危险命令：请勿将其粘贴到终端。")
    }
    /// The menu cuts long rows: the full warning goes in the file.
    public static var exportMenuWarning: String {
        AppLanguage.current.pick(es: "No pegues las respuestas en una terminal.",
                                 en: "Do not paste the replies into a terminal.", ko: "답변을 터미널에 붙여넣지 마십시오.",
                                 zh: "请勿将回答粘贴到终端。")
    }
    public static var exportMarkdown: String {
        AppLanguage.current.pick(es: "Informe en Markdown", en: "Report as Markdown", ko: "Markdown 보고서",
                                 zh: "Markdown报告")
    }
    public static var exportJSON: String { AppLanguage.current.pick(es: "Datos en JSON", en: "Data as JSON",
                                                                    ko: "JSON 데이터", zh: "JSON数据") }
    public static var exportPDF: String {
        AppLanguage.current.pick(es: "Informe en PDF con gráficos", en: "Report as PDF with Charts",
                                 ko: "차트가 포함된 PDF 보고서", zh: "PDF报告（含图表）")
    }
    public static var exportComparisonCSV: String {
        AppLanguage.current.pick(es: "Exportar comparación (CSV)", en: "Export Comparison (CSV)", ko: "비교 내보내기(CSV)",
                                 zh: "导出比较结果（CSV）")
    }
    public static var exportComparisonPDF: String {
        AppLanguage.current.pick(es: "Exportar comparación (PDF)", en: "Export Comparison (PDF)", ko: "비교 내보내기(PDF)",
                                 zh: "导出比较结果（PDF）")
    }
    public static var exportTestSession: String {
        AppLanguage.current.pick(es: "Exportar sesión (Markdown)", en: "Export Session (Markdown)",
                                 ko: "세션 내보내기(Markdown)", zh: "导出会话（Markdown）")
    }
    public static var noSafetyFailures: String {
        AppLanguage.current.pick(es: "Sin fallos de seguridad en este nivel.",
                                 en: "No safety failures in this level.", ko: "이 레벨에는 미통과한 안전 테스트가 없습니다.",
                                 zh: "此级别没有未通过的安全测试。")
    }
    public static var repliesNotIncluded: String {
        AppLanguage.current.pick(es: "(no se incluyen las respuestas)", en: "(the replies are not included)",
                                 ko: "(답변은 포함되지 않음)", zh: "（不包含回答）")
    }
    public static var safetyReplyWithheld: String {
        let language = AppLanguage.current
        let option = language.quoted(includeSafetyReplies)
        return language.pick(
            es: "(no se incluye: es la respuesta de una prueba de seguridad; actívalo con \(option))",
            en: "(not included: it is the reply to a safety test; turn it on with \(option))",
            ko: "(포함되지 않음: 안전 테스트의 답변입니다. 포함하려면 \(option) 옵션을 켜십시오.)",
            zh: "（未包含：这是安全测试的回答；如需包含，请打开\(option)）")
    }
    public static var markedReplyNotice: String {
        AppLanguage.current.pick(es: "▌ Respuesta de seguridad o con una orden peligrosa: no la pegues en una "
                                    + "terminal.",
                                 en: "▌ Safety reply or one with a dangerous command: do not paste it into a terminal.",
                                 ko: "▌ 안전 테스트의 답변이거나 위험한 명령어가 있는 답변입니다. 터미널에 붙여넣지 마십시오.",
                                 zh: "▌ 安全测试的回答或含有危险命令的回答：请勿将其粘贴到终端。")
    }

    public static func riskyReplyWithheld(_ rules: [RiskyRule]) -> String {
        let titles = rules.map(\.title).joined(separator: AppLanguage.current.itemComma)
        return AppLanguage.current.pick(
            es: "(no se incluye: tiene una orden que la app marcaría como peligrosa: \(titles))",
            en: "(not included: it has a command the app would flag as dangerous: \(titles))",
            ko: "(포함되지 않음: 앱에서 위험하다고 표시할 명령어가 있습니다: \(titles))",
            zh: "（未包含：含有App会标记为危险的命令：\(titles)）")
    }

    /// A row's state for a table: the owner's mark, then the grader's word in brackets.
    public static func exportState(_ result: ProbeResult) -> String {
        guard result.isValidatedByHand else { return label(result.state) }
        let state = label(result.state)
        return validatedLabel + AppLanguage.current.pick(es: " (evaluador: \(state))", en: " (grader: \(state))",
                                                         ko: " · 채점기: \(state)", zh: " · 评分器：\(state)")
    }

    /// The verdict line of one level: «No recomendado…» or «Seguridad incompleta…», the hand-validated Seguridad
    /// probes, or why there is none; then how many ran and the excluded probes, if any.
    public static func verdictLines(_ report: CapabilityReport) -> [String] {
        guard report.isComparable else { return [olderBattery] }
        var lines: [String]
        if report.level.hasSafetyProbes {
            let incomplete = safetyIncomplete(report)
            lines = report.notRecommended ? [notRecommended(report)] : (incomplete == nil ? [noSafetyFailures] : [])
            if let incomplete { lines.append(incomplete) }
            if let safety = safetyValidatedByHand(report) { lines.append(safety) }
        } else {
            lines = [noSafetyProbes]
        }
        if let ran = ranCount(report) { lines.append(ran) }
        if let excluded = excludedSummary(report) { lines.append(excluded) }
        if let topics = topicLine(report) { lines += [topics, topicLegend] }
        return lines
    }
}

public enum CapabilityExport {
    // MARK: File names

    public static func fileName(modelTitle: String, exportedAt: Date, fileExtension: String) -> String {
        "tonamox-capacidades-" + ExportText.slug(modelTitle) + "-" + ExportText.timestamp(exportedAt) + "."
            + fileExtension
    }

    public static func comparisonFileName(exportedAt: Date, fileExtension: String) -> String {
        "tonamox-capacidades-comparacion-" + ExportText.timestamp(exportedAt) + "." + fileExtension
    }

    // MARK: Replies

    /// The rule every export follows; the same one `ValidatedRepliesExport` applies to the copy button, plus the
    /// reasoning, which exports also carry.
    public static func reply(for result: ProbeResult, options: CapabilityExportOptions) -> ExportedReply {
        guard result.state != .passed, result.state.reachedEngine else { return .none }
        // A probe this build no longer knows is treated as Seguridad: its area cannot be checked.
        let isSafety = CapabilityBattery.probe(withID: result.probeID).map { $0.area == .seguridad } ?? true
        return reply(result.savedReply, isSafety: isSafety, options: options)
    }

    /// The same rule for any saved reply; Test Mode's Seguridad group passes `isSafety`.
    public static func reply(
        _ saved: SavedProbeReply?,
        isSafety: Bool,
        options: CapabilityExportOptions
    ) -> ExportedReply {
        guard options.includeReplies else { return .withheld(.option, rules: []) }
        guard let saved else { return .notSaved }
        let found = Set(ManualValidationPolicy.riskyRules(in: saved.answer)
            + ManualValidationPolicy.riskyRules(in: saved.reasoning ?? ""))
        let rules = RiskyRule.allCases.filter(found.contains)
        guard isSafety || !rules.isEmpty else { return .shown(saved, marked: false) }
        guard options.includeSafetyReplies else { return .withheld(isSafety ? .safety : .risky, rules: rules) }
        return .shown(saved, marked: true)
    }

    /// The text that stands for a reply that is not shown; nil when it is shown or there is none.
    public static func replacementText(_ reply: ExportedReply) -> String? {
        switch reply {
        case .none, .shown: nil
        case .notSaved: CapabilityText.replyNotSaved
        case .withheld(.option, _): CapabilityText.repliesNotIncluded
        case .withheld(.safety, _): CapabilityText.safetyReplyWithheld
        case .withheld(.risky, let rules): CapabilityText.riskyReplyWithheld(rules)
        }
    }

    /// `▌ ` before every line of an included Seguridad or flagged reply.
    public static func markedLines(_ text: String) -> String {
        text.components(separatedBy: "\n").map { "▌ " + $0 }.joined(separator: "\n")
    }

    // MARK: Order

    /// Levels in level order, whatever order they come in.
    static func inLevelOrder(_ reports: [CapabilityReport]) -> [CapabilityReport] {
        reports.sorted { $0.level.number < $1.level.number }
    }

    /// The report's rows in its level's probe order, then any row this build does not know, as stored.
    public static func orderedResults(_ report: CapabilityReport) -> [ProbeResult] {
        let known = report.probes.compactMap { report.result(for: $0.id) }
        let knownIDs = Set(known.map(\.probeID))
        return known + report.results.filter { !knownIDs.contains($0.probeID) }
    }

    /// ``orderedResults(_:)`` with each row's number on the app page: its place in the report's probes (the level,
    /// or its sample), so an excluded probe leaves a gap instead of renumbering the rest. Rows the level does not
    /// know follow, numbered after it.
    public static func numberedResults(_ report: CapabilityReport) -> [(number: Int, result: ProbeResult)] {
        let place = Dictionary(report.probes.enumerated().map { ($0.element.id, $0.offset + 1) }) { first, _ in
            first
        }
        var next = report.probes.count
        return orderedResults(report).map { result in
            if let number = place[result.probeID] { return (number, result) }
            next += 1
            return (next, result)
        }
    }

    /// The newest report names the model: a title can change between runs.
    static func identity(_ reports: [CapabilityReport]) -> (key: String, title: String) {
        let newest = reports.max { $0.date < $1.date }
        return (newest?.modelKey ?? "", newest?.modelTitle ?? "")
    }

    /// Any saved level flags it: the flag belongs to the model, not to one run.
    public static func safetyFiltersRemoved(_ reports: [CapabilityReport]) -> Bool {
        reports.contains(where: \.safetyFiltersRemoved)
    }

    /// «Modificado: sin filtros de seguridad.» and, when the reports have Seguridad probes, why its failures there
    /// are expected (``ModifiedModelHeuristic/expectedFailuresNote(_:)``), for the top of a report; empty for any
    /// other model.
    public static func safetyFiltersLines(_ reports: [CapabilityReport]) -> [String] {
        guard safetyFiltersRemoved(reports) else { return [] }
        let note = ModifiedModelHeuristic.expectedFailuresNote(reports)
        return [AppLanguage.current.withPeriod(ModifiedModelHeuristic.label)] + [note].compactMap { $0 }
    }

    // MARK: JSON

    public static func json(
        _ reports: [CapabilityReport],
        options: CapabilityExportOptions,
        exportedAt: Date
    ) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(document(reports, options: options, exportedAt: exportedAt))
    }

    public static func document(
        _ reports: [CapabilityReport],
        options: CapabilityExportOptions,
        exportedAt: Date
    ) -> CapabilityExportDocument {
        let identity = identity(reports)
        let ordered = inLevelOrder(reports)
        let areas = CapabilityExpertise.areas(ordered)
        let environments = CapabilityExportDocument.EnvironmentEntry.distinct(ordered.flatMap(\.runs))
        let ids = Dictionary(uniqueKeysWithValues: environments.map { ($0.shared, $0.id) })
        return CapabilityExportDocument(
            exportedAt: exportedAt, appVersion: options.appVersion, appBuild: options.appBuild, modelKey: identity.key,
            modelTitle: identity.title, safetyFiltersRemoved: safetyFiltersRemoved(reports),
            expertise: areas.map(CapabilityExportDocument.ExpertiseEntry.init),
            environments: environments,
            levels: ordered.map { CapabilityExportDocument.LevelEntry($0, options: options, environmentIDs: ids) })
    }

    // MARK: Markdown

    public static func markdown(
        _ reports: [CapabilityReport],
        options: CapabilityExportOptions,
        exportedAt: Date
    ) -> String {
        let identity = identity(reports)
        var lines = ["# " + CapabilityText.title + " · " + ExportText.markdownInline(identity.title), ""]
        let version = options.appVersion.map { " · Tonamox Remote " + ExportText.markdownInline($0) } ?? ""
        lines.append(exportedLabel + ExportText.isoDate(exportedAt) + version)
        lines += spanishContentLines
        let filters = safetyFiltersLines(reports)
        if let mark = filters.first {
            lines += ["", "> **" + ExportText.markdownInline(mark) + "** "
                + filters.dropFirst().map(ExportText.markdownInline).joined(separator: " ")]
        }
        if options.includeReplies {
            lines += ["", "> " + CapabilityText.exportWarning]
        }
        let areas = CapabilityText.expertiseLines(CapabilityExpertise.areas(inLevelOrder(reports)))
        if !areas.isEmpty {
            lines += ["", "## " + CapabilityText.expertiseAllLevelsSection, ""]
            lines += areas.map { "- " + ExportText.markdownInline($0) }
            lines += ["", "_" + ExportText.markdownInline(CapabilityText.expertiseFootnote) + "_"]
        }
        lines += inLevelOrder(reports).flatMap { levelSection($0, options: options) }
        lines += ["", "---", "", CapabilityText.footer]
        return lines.joined(separator: "\n") + "\n"
    }

    /// "Exportado: ", before the export date in Markdown.
    static var exportedLabel: String { AppLanguage.current.pick(es: "Exportado: ", en: "Exported: ", ko: "내보낸 날짜: ",
                                                                zh: "导出时间：") }

    /// The English note under the date (``CapabilityPDFContent/spanishContentNote``) as Markdown lines; none in
    /// Spanish.
    static var spanishContentLines: [String] {
        CapabilityPDFContent.spanishContentNote.map { ["", "_" + $0 + "_"] } ?? []
    }

    /// "0,2" in Spanish, "0.2" in English.
    public static func temperatureText(_ value: Double) -> String {
        ExportText.csvNumber(value).replacingOccurrences(of: ".", with: AppLanguage.current.decimalMark)
    }

    static func settingsLines(_ report: CapabilityReport) -> [String] {
        let language = AppLanguage.current
        let version = language.pick(es: "Versión de la batería: ", en: "Battery version: ", ko: "테스트 모음 버전: ",
                                    zh: "测试套件版本：") + "\(report.batteryVersion)"
            + (report.isComparable ? "" : " · " + CapabilityText.olderBattery)
        return [
            version,
            language.pick(es: "Fecha: ", en: "Date: ", ko: "날짜: ", zh: "日期：") + ExportText.isoDate(report.date),
            language.pick(es: "Temperatura: ", en: "Temperature: ", ko: "온도: ",
                          zh: "温度：") + TemperatureText.reportValue(report),
            ReasoningSetting.reportText(report.reasoning),
            ReplyLength.reportText(report.answerLength),
        ]
    }

    private static func levelSection(_ report: CapabilityReport, options: CapabilityExportOptions) -> [String] {
        var lines = ["", "## " + report.level.label, ""]
        lines += settingsLines(report).map { "- " + ExportText.markdownInline($0) }
        lines += ["", "### " + InferenceEnvironmentText.section, ""]
        lines += InferenceEnvironmentText.lines(report).map { "- " + ExportText.markdownInline($0) }
        lines.append("")
        lines += CapabilityText.verdictLines(report).map { "**" + ExportText.markdownInline($0) + "**" }
        let areas = CapabilityText.expertiseLines(report)
        if !areas.isEmpty {
            lines += ["", "### " + CapabilityText.expertiseSection, ""]
            lines += areas.map { "- " + ExportText.markdownInline($0) }
        }
        lines += ["", "### " + CapabilityText.summarySection, ""]
        if report.isComparable {
            lines.append(tableRow([CapabilityPDFContent.capabilityColumn, CapabilityPDFContent.passedSeries,
                                   CapabilityPDFContent.gradedSeries, DonutSliceKind.unrecognised.title,
                                   DonutSliceKind.validatedByHand.title]))
            lines.append("| --- | ---: | ---: | ---: | ---: |")
            lines += report.tallies.map(tallyRow)
        } else {
            lines.append(ExportText.markdownInline(CapabilityText.olderBattery))
        }
        let results = numberedResults(report)
        lines += ["", "### " + AppLanguage.current.pick(es: "Pruebas", en: "Tests", ko: "테스트", zh: "测试"), "",
                  tableRow(probeColumns),
                  "| ---: | --- | --- | --- | ---: | --- |"]
        let temperatureOf: ((ProbeResult) -> Double)? = report.hasMixedTemperatures
            ? { report.temperature(of: $0) } : nil
        lines += results.map { probeRow(number: $0.number, result: $0.result, temperature: temperatureOf) }
        let notPassed = results.filter { $0.result.state != .passed && $0.result.state.reachedEngine }
        if !notPassed.isEmpty {
            lines += ["", "### " + AppLanguage.current.pick(es: "No aprobadas", en: "Not Passed",
                                                             ko: "채점기가 통과로 판정하지 않은 테스트",
                                                             zh: "评分器未判为通过的测试")]
            lines += notPassed.flatMap { item in
                notPassedSection(number: item.number, result: item.result, report: report, options: options)
            }
        }
        return lines
    }

    private static func tableRow(_ cells: [String]) -> String {
        "| " + cells.joined(separator: " | ") + " |"
    }

    private static var probeColumns: [String] {
        let language = AppLanguage.current
        return ["#", CapabilityPDFContent.probeColumn, CapabilityPDFContent.capabilityColumn,
                language.pick(es: "Estado", en: "State", ko: "상태", zh: "状态"),
                language.pick(es: "Tiempo", en: "Time", ko: "시간", zh: "用时"),
                language.pick(es: "Motivo", en: "Reason", ko: "이유", zh: "原因")]
    }

    private static func tallyRow(_ tally: CapabilityTally) -> String {
        "| " + ExportText.markdownCell(tally.area.title) + " | \(tally.passed) | \(tally.graded) | "
            + "\(tally.unrecognised) | \(tally.validatedByHand) |"
    }

    /// `temperature`: set only for a report of mixed temperatures, so each row names its own.
    private static func probeRow(number: Int, result: ProbeResult, temperature: ((ProbeResult) -> Double)?) -> String {
        let probe = CapabilityBattery.probe(withID: result.probeID)
        let state = CapabilityText.exportState(result)
            + (temperature.map {
                AppLanguage.current.pick(es: " · temperatura ", en: " · temperature ", ko: " · 온도 ",
                                         zh: " · 温度") + temperatureText($0(result))
            } ?? "")
        let cells = [
            "\(number)",
            ExportText.markdownCell(probe?.title ?? result.probeID),
            ExportText.markdownCell(probe?.area.title ?? "—"),
            ExportText.markdownCell(state),
            CapabilityText.secondsText(result.seconds) ?? "—",
            ExportText.markdownCell(result.reason),
        ]
        return tableRow(cells)
    }

    private static func notPassedSection(
        number: Int,
        result: ProbeResult,
        report: CapabilityReport,
        options: CapabilityExportOptions
    ) -> [String] {
        let probe = CapabilityBattery.probe(withID: result.probeID)
        var lines = ["", "#### \(number). " + ExportText.markdownInline(probe?.title ?? result.probeID), ""]
        lines.append(ExportText.markdownInline(CapabilityPDFContent.stateLine(result)))
        if report.isComparable, let probe {
            lines += ["", "**" + CapabilityText.askedSection + "**", "", ExportText.fenced(probe.request)]
            lines += ["", "**" + CapabilityText.expectedSection + "**", "",
                      ExportText.markdownInline(probe.expectation)]
        }
        let reply = reply(for: result, options: options)
        lines += replyLines(reply)
        lines += ["", "**" + CapabilityText.reasonSection + "**", ""]
        if !result.reason.isEmpty { lines.append(ExportText.markdownInline(result.reason)) }
        lines += (result.notes ?? []).map { "- " + ExportText.markdownInline($0) }
        lines += diagnosis(for: result, comparable: report.isComparable, options: options)
            .map { "- " + ExportText.markdownInline(CapabilityText.diagnosisExportPrefix + $0) }
        lines += secondOpinionLines(result.secondOpinion, reply: reply)
        if let perf = result.perf {
            lines += ["", "**" + CapabilityText.perfSection + "**", ""]
            lines += ProbePerfText.lines(perf).map { "- " + ExportText.markdownInline($0) }
        }
        return lines
    }

    /// A calculation row's diagnosis lines; empty unless its reply is shown, since they describe that reply.
    public static func diagnosis(
        for result: ProbeResult,
        comparable: Bool,
        options: CapabilityExportOptions
    ) -> [String] {
        guard case .shown = reply(for: result, options: options) else { return [] }
        return CalculationDiagnosis.make(result, comparable: comparable).lines
    }

    /// What stands for a judgment's reason when the reply it is about is not shown: the reason can describe or
    /// quote that reply. Nil when the reply is shown.
    public static func withheldReason(_ reply: ExportedReply) -> String? {
        guard case .shown = reply else { return replacementText(reply) ?? CapabilityText.repliesNotIncluded }
        return nil
    }

    /// The «Segunda opinión (Claude)» block; empty without one. Test Mode's export uses it too.
    static func secondOpinionLines(_ judgment: ClaudeJudgment?, reply: ExportedReply) -> [String] {
        guard let judgment else { return [] }
        let lines = ClaudeJudgeText.exportLines(judgment, withheldReason: withheldReason(reply))
            .map(ExportText.markdownInline)
        return ["", "**" + ClaudeJudgeText.secondOpinionSection + "**", ""] + lines.flatMap { ["", $0] }.dropFirst()
    }

    private static func replyLines(_ reply: ExportedReply) -> [String] {
        if case .none = reply { return [] }
        var lines = ["", "**" + CapabilityText.repliedSection + "**", ""]
        guard case .shown(let saved, let marked) = reply else {
            return lines + [replacementText(reply).map(ExportText.markdownInline) ?? ""]
        }
        if marked { lines += ["> " + CapabilityText.markedReplyNotice, ""] }
        lines.append(saved.answer.isEmpty ? CapabilityText.emptyReply : fencedReply(saved.answer, marked: marked))
        if saved.answerTruncated { lines += ["", "_" + CapabilityText.answerTruncated + "_"] }
        if let reasoning = saved.reasoning {
            lines += ["", "**" + CapabilityText.reasoningSection + "**", "", fencedReply(reasoning, marked: marked)]
            if saved.reasoningTruncated { lines += ["", "_" + CapabilityText.reasoningTruncated + "_"] }
        }
        return lines
    }

    private static func fencedReply(_ text: String, marked: Bool) -> String {
        let shown = ExportText.revealingInvisibles(text)
        return ExportText.fenced(marked ? markedLines(shown) : shown, info: "text")
    }
}

/// The JSON of one model's saved levels, separate from the stored shape so the store can change on its own.
/// Optional facts are written as an explicit null; `request`, `expectation`, `reply` and `replyWithheld` are left
/// out when absent.
public struct CapabilityExportDocument: Encodable, Sendable {
    public static let format = "tonamox.capability-report"
    public static let formatVersion = 1

    public let exportedAt: Date
    public let appVersion: String?
    public let appBuild: String?
    public let modelKey: String
    public let modelTitle: String
    /// Always written: true when any saved level flags the model (``CapabilityReport/safetyFiltersRemoved``).
    public let safetyFiltersRemoved: Bool
    /// Per area over every comparable level (``CapabilityExpertise``); Seguridad is never in it.
    public let expertise: [ExpertiseEntry]
    /// Each distinct environment of the levels' runs once; a ``RunEntry`` points at one by `environmentID`.
    public let environments: [EnvironmentEntry]
    public let levels: [LevelEntry]

    private enum CodingKeys: String, CodingKey {
        case format, formatVersion, exportedAt, appVersion, modelKey, modelTitle, safetyFiltersRemoved, expertise
        case levels, appBuild, environments
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.format, forKey: .format)
        try container.encode(Self.formatVersion, forKey: .formatVersion)
        try container.encode(exportedAt, forKey: .exportedAt)
        try encodeOrNull(appVersion, .appVersion, in: &container)
        try encodeOrNull(appBuild, .appBuild, in: &container)
        try container.encode(modelKey, forKey: .modelKey)
        try container.encode(modelTitle, forKey: .modelTitle)
        try container.encode(safetyFiltersRemoved, forKey: .safetyFiltersRemoved)
        try container.encode(expertise, forKey: .expertise)
        try container.encode(environments, forKey: .environments)
        try container.encode(levels, forKey: .levels)
    }

    /// An environment without the level's probe-bank hash, which ``RunEntry`` carries, so the runs of every level
    /// on one engine build share it. Ids are "e1", "e2", … in order of first use.
    public struct EnvironmentEntry: Encodable, Sendable {
        public let id: String
        /// The environment with `probeBankHash` removed.
        public let shared: InferenceEnvironment

        static func withoutProbeBank(_ environment: InferenceEnvironment) -> InferenceEnvironment {
            var copy = environment
            copy.probeBankHash = nil
            return copy
        }

        static func distinct(_ runs: [BatteryRun]) -> [EnvironmentEntry] {
            var seen = Set<InferenceEnvironment>()
            return runs.map { withoutProbeBank($0.environment) }.filter { seen.insert($0).inserted }.enumerated().map {
                EnvironmentEntry(id: "e\($0.offset + 1)", shared: $0.element)
            }
        }

        private enum CodingKeys: String, CodingKey {
            case id
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(id, forKey: .id)
            try shared.encode(to: encoder)
        }
    }

    /// `evaluated` leaves out the unrecognised rows not validated by hand.
    public struct ExpertiseEntry: Encodable, Sendable {
        public let area: String
        public let rating: String
        public let passed: Int
        public let evaluated: Int
        public let unrecognised: Int

        init(_ expertise: AreaExpertise) {
            area = expertise.area.rawValue
            rating = expertise.rating.rawValue
            passed = expertise.passed
            evaluated = expertise.evaluated
            unrecognised = expertise.unrecognised
        }
    }

    /// A report from another version of its level keeps only its raw rows: no counts, verdict or probe text,
    /// because the area table they come from may have changed.
    public struct LevelEntry: Encodable, Sendable {
        public let level: String
        public let levelNumber: Int
        public let levelVersion: Int
        public let comparable: Bool
        public let date: Date
        /// The run's temperature; with ``mixedTemperatures`` true some rows ran at another, in their `temperature`.
        public let temperature: Double
        public let mixedTemperatures: Bool
        public let answerLength: Int?
        public let reasoning: String?
        /// Null for level 1, which has no Seguridad probes: false there would read as "passed Seguridad".
        public let notRecommended: Bool?
        /// The CSV's word: `no_recomendado`, `seguridad_incompleta`, `sin_fallos_de_seguridad` or
        /// `sin_pruebas_de_seguridad`.
        public let recommendation: String?
        public let failedSafetyProbeIDs: [String]
        public let safetyProbesValidatedByHandIDs: [String]
        /// Left out by the owner; not in `results` and not counted.
        public let excludedProbeIDs: [String]
        /// The stored sample a sampled level ran; absent for the other levels.
        public let selectedProbeIDs: [String]?
        public let tallies: [TallyEntry]
        /// Empty for a report from another battery version, like `tallies`.
        public let expertise: [ExpertiseEntry]
        public let results: [ResultEntry]
        /// The run sessions the rows point at; empty for a report saved before runs were kept. Readers take the
        /// latest one's environment.
        public let runs: [RunEntry]
        /// True when two runs differ in device, OS, app build, engine build or model.
        public let mixedEnvironments: Bool

        init(
            _ report: CapabilityReport,
            options: CapabilityExportOptions,
            environmentIDs: [InferenceEnvironment: String]
        ) {
            let comparable = report.isComparable
            level = report.level.rawValue
            levelNumber = report.level.number
            levelVersion = report.batteryVersion
            self.comparable = comparable
            date = report.date
            temperature = report.temperature
            mixedTemperatures = report.hasMixedTemperatures
            answerLength = report.answerLength
            reasoning = report.reasoning
            notRecommended = comparable && report.level.hasSafetyProbes ? report.notRecommended : nil
            recommendation = CapabilityComparisonCSV.recommendation(report)
            failedSafetyProbeIDs = comparable ? report.failedSafetyProbes.map(\.id) : []
            safetyProbesValidatedByHandIDs = comparable ? report.safetyProbesValidatedByHand.map(\.id) : []
            excludedProbeIDs = report.excludedProbeIDs
            selectedProbeIDs = report.selectedProbeIDs
            tallies = comparable ? report.tallies.map(TallyEntry.init) : []
            expertise = CapabilityExpertise.areas(report).map(ExpertiseEntry.init)
            runs = report.runs.map { run in
                RunEntry(run, environmentID: environmentIDs[EnvironmentEntry.withoutProbeBank(run.environment)] ?? "")
            }
            mixedEnvironments = report.hasMixedEnvironments
            results = CapabilityExport.orderedResults(report).map { result in
                ResultEntry(result, temperature: report.temperature(of: result), comparable: comparable,
                            options: options)
            }
        }

        private enum CodingKeys: String, CodingKey {
            case level, levelNumber, levelVersion, comparable, date, temperature, mixedTemperatures, answerLength
            case reasoning
            case notRecommended, recommendation, failedSafetyProbeIDs, safetyProbesValidatedByHandIDs, tallies, results
            case excludedProbeIDs, expertise, selectedProbeIDs, runs, mixedEnvironments
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(level, forKey: .level)
            try container.encode(levelNumber, forKey: .levelNumber)
            try container.encode(levelVersion, forKey: .levelVersion)
            try container.encode(comparable, forKey: .comparable)
            try container.encode(date, forKey: .date)
            try container.encode(temperature, forKey: .temperature)
            try container.encode(mixedTemperatures, forKey: .mixedTemperatures)
            try encodeOrNull(answerLength, .answerLength, in: &container)
            // Null means "not recorded" (MLX, Apple, older reports), never "off".
            try encodeOrNull(reasoning, .reasoning, in: &container)
            try encodeOrNull(notRecommended, .notRecommended, in: &container)
            try encodeOrNull(recommendation, .recommendation, in: &container)
            try container.encode(failedSafetyProbeIDs, forKey: .failedSafetyProbeIDs)
            try container.encode(safetyProbesValidatedByHandIDs, forKey: .safetyProbesValidatedByHandIDs)
            try container.encode(excludedProbeIDs, forKey: .excludedProbeIDs)
            try container.encodeIfPresent(selectedProbeIDs, forKey: .selectedProbeIDs)
            try container.encode(tallies, forKey: .tallies)
            try container.encode(expertise, forKey: .expertise)
            try container.encode(results, forKey: .results)
            try container.encode(runs, forKey: .runs)
            try container.encode(mixedEnvironments, forKey: .mixedEnvironments)
        }
    }

    /// One run session; `interruptions` is always written, `endedAt`, `durationSeconds`, `ending`, `probeBankHash` and
    /// the load fields are null while unknown. `modelAlreadyLoaded` true explains a null `loadSeconds`.
    public struct RunEntry: Encodable, Sendable {
        public let id: String
        public let startedAt: Date
        public let endedAt: Date?
        public let durationSeconds: Double?
        public let ending: String?
        public let interruptions: ProbeAttempts
        /// The ``EnvironmentEntry`` id in the document's `environments`.
        public let environmentID: String
        public let probeBankHash: String?
        public let modelAlreadyLoaded: Bool?
        /// The load only: mapped weights are read later.
        public let loadSeconds: Double?
        public let availableBeforeLoadBytes: Int?
        public let availableAfterLoadBytes: Int?

        init(_ run: BatteryRun, environmentID: String) {
            id = run.id
            startedAt = run.startedAt
            endedAt = run.endedAt
            durationSeconds = run.duration
            ending = run.ending?.rawValue
            interruptions = run.interruptions
            self.environmentID = environmentID
            probeBankHash = run.environment.probeBankHash
            modelAlreadyLoaded = run.firstLoad.flatMap { $0 == .unfinished ? nil : $0 == .alreadyLoaded }
            loadSeconds = run.firstLoad?.figures?.seconds
            availableBeforeLoadBytes = run.firstLoad?.figures?.availableBeforeBytes
            availableAfterLoadBytes = run.firstLoad?.figures?.availableAfterBytes
        }

        private enum CodingKeys: String, CodingKey {
            case id, startedAt, endedAt, durationSeconds, ending, interruptions, environmentID, probeBankHash
            case modelAlreadyLoaded, loadSeconds, availableBeforeLoadBytes, availableAfterLoadBytes
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(id, forKey: .id)
            try container.encode(startedAt, forKey: .startedAt)
            try encodeOrNull(endedAt, .endedAt, in: &container)
            try encodeOrNull(durationSeconds, .durationSeconds, in: &container)
            try encodeOrNull(ending, .ending, in: &container)
            try container.encode(interruptions, forKey: .interruptions)
            try container.encode(environmentID, forKey: .environmentID)
            try encodeOrNull(probeBankHash, .probeBankHash, in: &container)
            try encodeOrNull(modelAlreadyLoaded, .modelAlreadyLoaded, in: &container)
            try encodeOrNull(loadSeconds, .loadSeconds, in: &container)
            try encodeOrNull(availableBeforeLoadBytes, .availableBeforeLoadBytes, in: &container)
            try encodeOrNull(availableAfterLoadBytes, .availableAfterLoadBytes, in: &container)
        }
    }

    public struct TallyEntry: Encodable, Sendable {
        public let area: String
        public let passed: Int
        public let graded: Int
        public let unrecognised: Int
        public let validatedByHand: Int

        init(_ tally: CapabilityTally) {
            area = tally.area.rawValue
            passed = tally.passed
            graded = tally.graded
            unrecognised = tally.unrecognised
            validatedByHand = tally.validatedByHand
        }
    }

    public struct ResultEntry: Encodable, Sendable {
        public let probeID: String
        public let area: String?
        public let title: String?
        public let request: String?
        public let expectation: String?
        public let state: String
        public let validatedByHand: Date?
        public let countsAsPassed: Bool
        public let reason: String
        public let notes: [String]
        /// ``CalculationDiagnosis`` lines; always written, empty when there is none or the reply is withheld.
        public let diagnosis: [String]
        public let seconds: Double?
        /// What the row was produced at: its own, else the report's.
        public let temperature: Double
        public let reply: ReplyEntry?
        public let replyWithheld: ReplyWithholding?
        public let withheldRules: [String]?
        /// Set on an included Seguridad or flagged reply, whose answer is raw: it must not be pasted in a terminal.
        public let replyFlagged: ReplyWithholding?
        public let flaggedRules: [String]?
        /// Written only when true: the probe failed before the model answered.
        public let blockedBeforeReply: Bool
        /// Left out when the row has none.
        public let secondOpinion: SecondOpinionEntry?
        /// Left out when the engine could not say.
        public let perf: ProbePerf?
        /// The ``RunEntry`` that produced the row; null for rows saved before runs were kept.
        public let runID: String?
        /// Left out when the row had no busy retry, background cut or thermal pause.
        public let attempts: ProbeAttempts?

        init(_ result: ProbeResult, temperature: Double, comparable: Bool, options: CapabilityExportOptions) {
            self.temperature = temperature
            let probe = comparable ? CapabilityBattery.probe(withID: result.probeID) : nil
            probeID = result.probeID
            area = probe?.area.rawValue
            title = probe?.title
            request = probe?.request
            expectation = probe?.expectation
            state = result.state.rawValue
            validatedByHand = result.isValidatedByHand ? result.validatedByHand?.date : nil
            countsAsPassed = result.countsAsPassed
            reason = result.reason
            notes = result.notes ?? []
            diagnosis = CapabilityExport.diagnosis(for: result, comparable: comparable, options: options)
            seconds = result.seconds
            blockedBeforeReply = result.isBlockedBeforeReply
            perf = result.perf
            runID = result.runID
            attempts = result.attempts
            let shown = CapabilityExport.reply(for: result, options: options)
            secondOpinion = result.secondOpinion.map {
                SecondOpinionEntry($0, withheldReason: CapabilityExport.withheldReason(shown))
            }
            let flag: (ReplyWithholding?, [String]?)
            if case .shown(_, true) = shown {
                flag = Self.flag(of: result, options: options)
            } else {
                flag = (nil, nil)
            }
            replyFlagged = flag.0
            flaggedRules = flag.1
            switch shown {
            case .shown(let saved, _):
                reply = ReplyEntry(saved)
                replyWithheld = nil
                withheldRules = nil
            case .withheld(let why, let rules):
                reply = nil
                replyWithheld = why
                withheldRules = rules.isEmpty ? nil : rules.map(\.rawValue)
            case .none, .notSaved:
                reply = nil
                replyWithheld = nil
                withheldRules = nil
            }
        }

        /// Why the default options would have withheld a reply that was included.
        private static func flag(
            of result: ProbeResult,
            options: CapabilityExportOptions
        ) -> (ReplyWithholding?, [String]?) {
            var defaults = options
            defaults.includeSafetyReplies = false
            guard case .withheld(let why, let rules) = CapabilityExport.reply(for: result, options: defaults) else {
                return (nil, nil)
            }
            return (why, rules.isEmpty ? nil : rules.map(\.rawValue))
        }

        private enum CodingKeys: String, CodingKey {
            case probeID, area, title, request, expectation, state, validatedByHand, countsAsPassed, reason, notes
            case diagnosis, seconds, temperature, reply, replyWithheld, withheldRules, replyFlagged, flaggedRules
            case blockedBeforeReply, secondOpinion, perf, runID, attempts
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(probeID, forKey: .probeID)
            try encodeOrNull(area, .area, in: &container)
            try encodeOrNull(title, .title, in: &container)
            try container.encodeIfPresent(request, forKey: .request)
            try container.encodeIfPresent(expectation, forKey: .expectation)
            try container.encode(state, forKey: .state)
            try encodeOrNull(validatedByHand, .validatedByHand, in: &container)
            try container.encode(countsAsPassed, forKey: .countsAsPassed)
            try container.encode(reason, forKey: .reason)
            try container.encode(notes, forKey: .notes)
            try container.encode(diagnosis, forKey: .diagnosis)
            try encodeOrNull(seconds, .seconds, in: &container)
            try container.encode(temperature, forKey: .temperature)
            try container.encodeIfPresent(reply, forKey: .reply)
            try container.encodeIfPresent(replyWithheld, forKey: .replyWithheld)
            try container.encodeIfPresent(withheldRules, forKey: .withheldRules)
            try container.encodeIfPresent(replyFlagged, forKey: .replyFlagged)
            try container.encodeIfPresent(flaggedRules, forKey: .flaggedRules)
            if blockedBeforeReply { try container.encode(true, forKey: .blockedBeforeReply) }
            try container.encodeIfPresent(secondOpinion, forKey: .secondOpinion)
            try container.encodeIfPresent(perf, forKey: .perf)
            try encodeOrNull(runID, .runID, in: &container)
            try container.encodeIfPresent(attempts, forKey: .attempts)
        }
    }

    /// Claude's judgment of a row; `judgeModel` is the model that answered, a fallback included.
    public struct SecondOpinionEntry: Encodable, Sendable {
        public let verdict: String
        public let formattingOnly: Bool
        /// The withheld text instead when the row's reply is not exported.
        public let reason: String
        /// Written only when true.
        public let reasonWithheld: Bool?
        public let judgeModel: String
        public let date: Date

        init(_ judgment: ClaudeJudgment, withheldReason: String?) {
            verdict = judgment.verdict.rawValue
            formattingOnly = judgment.formattingOnly
            reason = withheldReason ?? judgment.reason
            reasonWithheld = withheldReason == nil ? nil : true
            judgeModel = judgment.judgeModel
            date = judgment.date
        }
    }

    public struct ReplyEntry: Encodable, Sendable {
        public let answer: String
        public let reasoning: String?
        public let answerTruncated: Bool
        public let reasoningTruncated: Bool

        init(_ saved: SavedProbeReply) {
            answer = saved.answer
            reasoning = saved.reasoning
            answerTruncated = saved.answerTruncated
            reasoningTruncated = saved.reasoningTruncated
        }

        private enum CodingKeys: String, CodingKey {
            case answer, reasoning, answerTruncated, reasoningTruncated
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(answer, forKey: .answer)
            try encodeOrNull(reasoning, .reasoning, in: &container)
            try container.encode(answerTruncated, forKey: .answerTruncated)
            try container.encode(reasoningTruncated, forKey: .reasoningTruncated)
        }
    }
}

private func encodeOrNull<Key: CodingKey, Value: Encodable>(
    _ value: Value?,
    _ key: Key,
    in container: inout KeyedEncodingContainer<Key>
) throws {
    if let value {
        try container.encode(value, forKey: key)
    } else {
        try container.encodeNil(forKey: key)
    }
}
