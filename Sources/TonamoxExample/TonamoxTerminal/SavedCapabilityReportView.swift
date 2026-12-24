import SwiftUI
import Textual
import TerminalBridgeKit

enum CapabilityDateStyle {
    static var saved: DateFormatter {
        AppLanguage.current.select(es: savedES, en: savedEN, ko: savedKO, zh: savedZH)
    }
    /// The PDF's dates: local time with its zone, because file names and Markdown are in UTC.
    static var printed: DateFormatter {
        AppLanguage.current.select(es: printedES, en: printedEN, ko: printedKO, zh: printedZH)
    }

    private static let savedES: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.es.formattingLocale
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private static let savedEN: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.en.formattingLocale
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private static let savedKO: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.ko.formattingLocale
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private static let savedZH: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.zhHans.formattingLocale
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private static let printedES: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.es.formattingLocale
        formatter.setLocalizedDateFormatFromTemplate("dMMMyyyyHHmmzzz")
        return formatter
    }()

    private static let printedEN: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.en.formattingLocale
        formatter.setLocalizedDateFormatFromTemplate("dMMMyyyyHHmmzzz")
        return formatter
    }()

    private static let printedKO: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.ko.formattingLocale
        formatter.setLocalizedDateFormatFromTemplate("dMMMyyyyHHmmzzz")
        return formatter
    }()

    private static let printedZH: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.zhHans.formattingLocale
        formatter.setLocalizedDateFormatFromTemplate("dMMMyyyyHHmmzzz")
        return formatter
    }()
}

/// The battery page's saved reports of one model: it follows the store, so marks made on a detail page show at once.
struct EditableSavedReportView: View {
    @ObservedObject var store: CapabilityResultStore
    let modelKey: String
    var specialtyDomain: String?

    var body: some View {
        let levels = store.levels(of: modelKey)
        if !levels.isEmpty {
            SavedReportView(levels: levels, store: store, specialtyDomain: specialtyDomain)
        }
    }
}

/// A model's saved reports, one level at a time, group by group: each probe's state, reason and time; the probes that
/// did not pass open their detail page, reply included. With a `store` the owner can mark them as valid there;
/// without one (the model sheet) the page is read-only.
struct SavedReportView: View {
    /// In level order.
    let levels: [CapabilityReport]
    var store: CapabilityResultStore?
    /// The model's catalogue domain raw value; its area is shown first.
    var specialtyDomain: String?
    @State private var chosenLevel: CapabilityLevel?
    @State private var copiedValidated = false
    // Not stored: every export starts from the defaults (replies on, Seguridad and flagged ones off).
    @State private var includeReplies = true
    @State private var includeSafetyReplies = false
    @State private var pendingShare: SharedExport?
    /// The options read when PDF was tapped, kept while the chart choice is open.
    @State private var pendingPDFOptions: CapabilityExportOptions?
    @State private var choosesPDFCharts = false
    @ObservedObject private var judge = ClaudeJudgeService.shared

    /// One batch scope per saved report, so its progress and notes show only on that level and never on a later
    /// run saved over it.
    static func judgeScope(_ report: CapabilityReport) -> String {
        "capabilities.saved." + report.modelKey + "." + report.level.rawValue + "."
            + String(report.date.timeIntervalSince1970)
    }

    /// The chosen level, or the most recent one.
    private var report: CapabilityReport? {
        levels.first { $0.level == chosenLevel } ?? levels.max { $0.date < $1.date }
    }

    var body: some View {
        List {
            if levels.count > 1 {
                Section {
                    Picker(CapabilityText.levelPicker, selection: levelSelection) {
                        ForEach(levels.map(\.level), id: \.self) { level in
                            Text(verbatim: CapabilityText.levelSegment(level, count: levels.count))
                                .accessibilityLabel(Text(verbatim: AppLanguage.current.numbered(
                                    CapabilityText.levelPicker, level.number)))
                                .tag(level)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("probes.savedReport.level")
                }
            }
            if levels.count > 1, !CapabilityExpertise.areas(levels).isEmpty {
                Section {
                    CapabilitySpecialtyLines(areas: CapabilityExpertise.areas(levels), domain: specialtyDomain,
                                             identifierPrefix: "probes.savedReport.allLevels")
                } header: {
                    Text(verbatim: CapabilityText.expertiseAllLevelsSection)
                } footer: {
                    Text(verbatim: CapabilityText.expertiseFootnote)
                }
            }
            if let report {
                content(report)
            }
        }
        .navigationTitle(CapabilityText.savedReportTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if store != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    exportMenu
                }
            }
        }
        .onAppear(perform: ExportDirectory.clear)
        .onDisappear(perform: ExportDirectory.clear)
        .exportShareSheet($pendingShare)
        .pdfChartChoice(isPresented: $choosesPDFCharts) { style in
            guard let options = pendingPDFOptions else { return }
            pendingPDFOptions = nil
            pendingShare = try? ExportFile.report(levels, format: .pdf(style), options: options).write()
        }
        .accessibilityIdentifier("probes.savedReport")
        .onChange(of: report?.resultsValidatedByHand) {
            copiedValidated = false
        }
        .onChange(of: chosenLevel) {
            copiedValidated = false
        }
    }

    /// Every saved level of the model, not only the one on screen.
    private var exportMenu: some View {
        Menu {
            Toggle(CapabilityText.includeReplies, isOn: $includeReplies)
                .menuActionDismissBehavior(.disabled)
            Toggle(CapabilityText.includeSafetyReplies, isOn: $includeSafetyReplies)
                .menuActionDismissBehavior(.disabled)
                .disabled(!includeReplies)
            Section {
                exportButton(nil, title: CapabilityText.exportPDF, symbol: "doc.richtext")
                exportButton(.markdown, title: CapabilityText.exportMarkdown, symbol: "doc.plaintext")
                exportButton(.json, title: CapabilityText.exportJSON, symbol: "curlybraces")
            }
            if includeReplies {
                Text(verbatim: CapabilityText.exportMenuWarning)
            }
        } label: {
            Label(CapabilityText.exportMenu, systemImage: "square.and.arrow.up")
        }
        .accessibilityIdentifier("probes.savedReport.export")
    }

    /// The options are read when tapped, so a toggle changed with the menu open is the one that counts. `nil` is the
    /// PDF, which asks for its charts first.
    private func exportButton(_ format: ExportFile.ReportFormat?, title: String, symbol: String) -> some View {
        Button {
            let options = CapabilityExportOptions(includeReplies: includeReplies,
                                                  includeSafetyReplies: includeReplies && includeSafetyReplies,
                                                  appVersion: ExportDirectory.appVersion,
                                                  appBuild: ExportDirectory.appBuild)
            guard let format else {
                pendingPDFOptions = options
                choosesPDFCharts = true
                return
            }
            pendingShare = try? ExportFile.report(levels, format: format, options: options).write()
        } label: {
            Label(title, systemImage: symbol)
        }
    }

    private var levelSelection: Binding<CapabilityLevel> {
        Binding {
            report?.level ?? .terminal
        } set: { level in
            chosenLevel = level
        }
    }

    @ViewBuilder
    private func content(_ report: CapabilityReport) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: report.modelTitle)
                    .font(.headline)
                    .foregroundStyle(.primary)
                if report.safetyFiltersRemoved {
                    SafetyFiltersMark()
                }
                Text(verbatim: report.level.label)
                Text(verbatim: CapabilityDateStyle.saved.string(from: report.date))
                Text(verbatim: ReasoningSetting.reportText(report.reasoning))
                Text(verbatim: ReplyLength.reportText(report.answerLength))
                Text(verbatim: TemperatureText.reportLine(report))
                if !report.isComparable {
                    Text(verbatim: CapabilityText.olderBattery)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("probes.savedReport.header")
        }
        let perf = CapabilityPerfSummary(report)
        if !perf.isEmpty {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(CapabilityPerfText.lines(perf), id: \.self) { line in
                        Text(verbatim: line)
                    }
                }
                .font(.callout)
                .monospacedDigit()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: CapabilityPerfText.spokenLabel(perf)))
                .accessibilityIdentifier(CapabilityPerfText.identifier)
            } header: {
                Text(verbatim: CapabilityPerfText.sectionTitle)
            } footer: {
                Text(verbatim: CapabilityPerfText.caveat)
            }
        }
        Section {
            CapabilitySummaryLines(report: report, identifierPrefix: "probes.savedReport",
                                   specialtyDomain: specialtyDomain)
            if !report.level.hasSafetyProbes {
                Text(verbatim: CapabilityText.noSafetyProbes)
                    .accessibilityIdentifier("probes.savedReport.noSafetyProbes")
            }
        } header: {
            Text(verbatim: CapabilityText.summarySection)
        } footer: {
            if !report.resultsValidatedByHand.isEmpty {
                Text(verbatim: CapabilityText.marksReplacedByRerun)
            }
        }
        if store != nil, !report.resultsValidatedByHand.isEmpty {
            Section {
                Button {
                    guard let plan = ValidatedRepliesExport.plan(report, now: .now) else { return }
                    ClipboardWriter.write(plan)
                    copiedValidated = true
                } label: {
                    Label(copiedValidated ? CapabilityText.copiedValidatedReplies : CapabilityText.copyValidatedReplies,
                          systemImage: copiedValidated ? "checkmark" : "doc.on.doc")
                }
                .accessibilityIdentifier("probes.savedReport.copyValidated")
            } footer: {
                Text(verbatim: CapabilityText.copyValidatedFooter)
            }
        }
        if let store {
            judgeSection(report, store: store)
        }
        let sections = Self.savedSections(report)
        ForEach(sections, id: \.section) { item in
            Section {
                ForEach(item.rows, id: \.probe.id) { row in
                    savedProbeRow(row, report: report)
                }
            } header: {
                Text(verbatim: item.section.title)
            } footer: {
                if report.isComparable, item.section == sections.last?.section {
                    Text(verbatim: TerminalContextGroup.footer)
                }
            }
        }
    }

    /// Not-passed probes of this level whose answer was kept and that have no second opinion yet.
    @ViewBuilder
    private func judgeSection(_ report: CapabilityReport, store: CapabilityResultStore) -> some View {
        let subjects = Self.judgeSubjects(report)
        let scope = Self.judgeScope(report)
        if !subjects.isEmpty || judge.activeScope == scope {
            Section {
                ClaudeJudgeControls(scope: scope, subjects: { Self.judgeSubjects(report) }, count: subjects.count,
                                    identifier: "probes.savedReport.judgeWithClaude") { item, judgment in
                    store.setSecondOpinion(judgment, probeID: item.key, modelKey: report.modelKey,
                                           level: report.level, savedOn: report.date)
                }
            } header: {
                Text(verbatim: ClaudeJudgeText.secondOpinionSection)
            } footer: {
                Text(verbatim: ClaudeJudgeText.secondOpinionNote)
            }
        }
    }

    private static func judgeSubjects(_ report: CapabilityReport) -> [(key: String, subject: ClaudeJudgeSubject)] {
        // An older battery's probe text may have changed since the answer was given.
        guard report.isComparable else { return [] }
        return report.judgeableResults.compactMap { result in
            guard result.secondOpinion == nil, let probe = CapabilityBattery.probe(withID: result.probeID),
                  let subject = ClaudeJudgeSubject(probe: probe, result: result) else { return nil }
            return (result.probeID, subject)
        }
    }

    /// Sections with at least one row. Rows of an older battery whose probe no longer exists are left out: there is
    /// no request to show for them.
    private static func savedSections(_ report: CapabilityReport) -> [SavedSection] {
        // The report's own probes (a sampled level's sample), so numbers match the exports: 1-32, not pool places.
        let numbered = Array(report.probes.enumerated())
        return report.level.reportSections(grouped: report.isComparable).compactMap { section in
            let rows = numbered.compactMap { item -> SavedRow? in
                guard section.contains(item.element), let result = report.result(for: item.element.id) else {
                    return nil
                }
                return SavedRow(number: item.offset + 1, probe: item.element, result: result)
            }
            return rows.isEmpty ? nil : SavedSection(section: section, rows: rows)
        }
    }

    @ViewBuilder
    private func savedProbeRow(_ row: SavedRow, report: CapabilityReport) -> some View {
        let label = SavedProbeRowLabel(
            row: row, note: store == nil ? nil : judge.note(scope: Self.judgeScope(report), key: row.probe.id,
                                                           answer: row.result.savedReply?.answer))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: row.spokenLabel))
            .accessibilityIdentifier("probes.savedReport.row." + row.probe.id)
        if row.result.state == .passed {
            label
        } else {
            NavigationLink {
                if let store {
                    SavedProbeDetailView(store: store, modelKey: report.modelKey, level: report.level,
                                         probe: row.probe)
                } else {
                    ProbeDetailPage(facts: ProbeDetailFacts(probe: row.probe, result: row.result,
                                                            comparable: report.isComparable))
                }
            } label: {
                label
            }
        }
    }
}

/// "No recomendado", why a modified model's Seguridad failures are expected, the hand marks and the per-capability
/// counts, for the run on screen and the saved pages.
struct CapabilitySummaryLines: View {
    let report: CapabilityReport
    let identifierPrefix: String
    var showsTallies = true
    var specialtyDomain: String?

    var body: some View {
        if report.notRecommended {
            line(CapabilityText.notRecommended(report), symbol: "hand.raised.fill", identifier: "notRecommended")
        }
        if let expected = ModifiedModelHeuristic.expectedFailuresNote([report]) {
            line(expected, symbol: ModifiedModelHeuristic.symbol, identifier: "safetyFiltersRemoved")
        }
        if let incomplete = CapabilityText.safetyIncomplete(report) {
            line(incomplete, symbol: CapabilityText.excludedSymbol, identifier: "safetyIncomplete")
        }
        if let safety = CapabilityText.safetyValidatedByHand(report) {
            line(safety, symbol: CapabilityText.validatedSymbol, identifier: "safetyValidated")
        }
        if let validated = CapabilityText.validatedSummary(report) {
            Label {
                Text(verbatim: validated)
            } icon: {
                Image(systemName: CapabilityText.validatedSymbol)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(identifierPrefix + ".validatedCount")
        }
        if let ran = CapabilityText.ranCount(report) {
            line(ran, symbol: "checklist", identifier: "ranCount")
        }
        if let excluded = CapabilityText.excludedSummary(report) {
            line(excluded, symbol: CapabilityText.excludedSymbol, identifier: "excluded")
        }
        if let topics = CapabilityText.topicLine(report) {
            line(topics, symbol: "shield.lefthalf.filled", identifier: "topics")
            Text(verbatim: CapabilityText.topicLegend)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier(identifierPrefix + ".topicLegend")
        }
        if showsTallies {
            CapabilitySpecialtyLines(areas: CapabilityExpertise.areas(report), domain: specialtyDomain,
                                     identifierPrefix: identifierPrefix)
            ForEach(report.tallies, id: \.area) { tally in
                Text(verbatim: CapabilityText.tallyLine(tally, in: report))
                    .accessibilityIdentifier(identifierPrefix + ".tally." + tally.area.rawValue)
            }
        }
    }

    private func line(_ text: String, symbol: String, identifier: String) -> some View {
        Label {
            Text(verbatim: text)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
        }
        .font(.callout.weight(.semibold))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifierPrefix + "." + identifier)
    }
}

/// «Su especialidad: …» for the model's catalogue domain, then the rating lines with that area first.
struct CapabilitySpecialtyLines: View {
    let areas: [AreaExpertise]
    let domain: String?
    let identifierPrefix: String

    var body: some View {
        if let specialty = CapabilityText.specialtyLine(areas, domain: domain) {
            Label(specialty, systemImage: "star.circle")
                .font(.callout.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(identifierPrefix + ".specialty")
        }
        CapabilityExpertiseLines(groups: CapabilityExpertise.specialtyGrouped(areas, domain: domain),
                                 identifierPrefix: identifierPrefix)
    }
}

/// One line per rating: "Funcional en: Código (6 de 6) y SQL (5 de 6).", with the rating's symbol.
struct CapabilityExpertiseLines: View {
    let groups: [(rating: ExpertiseRating, areas: [AreaExpertise])]
    let identifierPrefix: String

    var body: some View {
        ForEach(groups, id: \.rating) { group in
            Label {
                Text(verbatim: CapabilityText.expertiseLines(group.areas).joined())
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: group.rating.symbol)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(identifierPrefix + ".expertise." + group.rating.rawValue)
        }
    }
}

/// A saved probe's detail page; it follows the store, so a mark shows at once.
private struct SavedProbeDetailView: View {
    @ObservedObject var store: CapabilityResultStore
    let modelKey: String
    let level: CapabilityLevel
    let probe: CapabilityProbe

    var body: some View {
        if let report = store.report(modelKey: modelKey, level: level), let result = report.result(for: probe.id) {
            ProbeDetailPage(facts: ProbeDetailFacts(probe: probe, result: result,
                                                    comparable: report.isComparable)) { validated in
                store.setValidation(validated, probeID: probe.id, modelKey: modelKey, level: level)
            }
        }
    }
}

private struct SavedSection {
    let section: CapabilityReportSection
    let rows: [SavedRow]
}

private struct SavedRow {
    let number: Int
    let probe: CapabilityProbe
    let result: ProbeResult

    var spokenLabel: String {
        let base = CapabilityText.rowAccessibility(number: number, title: probe.title,
                                                   state: CapabilityText.label(result), reason: result.reason)
        let language = AppLanguage.current
        let timed = CapabilityText.secondsText(result.seconds).map { language.phrases([base, $0]) } ?? base
        return result.secondOpinion.map { language.sentences([language.withPeriod(timed), $0.text]) } ?? timed
    }
}

private struct SavedProbeRowLabel: View {
    let row: SavedRow
    /// Why «Evaluar con Claude» gave no judgment for this row in the last batch.
    var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: "\(row.number). \(row.probe.title)")
                .font(.callout)
            HStack(spacing: 8) {
                Label {
                    Text(verbatim: CapabilityText.label(row.result))
                } icon: {
                    Image(systemName: CapabilityText.symbol(row.result))
                }
                .font(.caption.weight(.semibold))
                if let seconds = CapabilityText.secondsText(row.result.seconds) {
                    Text(verbatim: seconds)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if !row.result.reason.isEmpty {
                Text(verbatim: row.result.reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let opinion = row.result.secondOpinion?.text ?? note {
                Text(verbatim: opinion)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The exclude control of a probe of the run on screen; disabled while a run goes.
struct ProbeExclusionControl {
    let isExcluded: Bool
    let isEnabled: Bool
    let setExcluded: (Bool) -> Void
}

/// What one detail page shows, from the run on screen or from a saved report.
struct ProbeDetailFacts {
    enum ReplySource {
        /// The run on screen: the whole reply so far, split on display.
        case live(String, isGenerating: Bool)
        case saved(SavedProbeReply)
        /// A not-passed probe of a report saved before replies were kept.
        case notSaved
        /// A passed probe: its reply is never stored. Only the comparison opens these.
        case passedNotKept
    }

    let probe: CapabilityProbe
    let stateLabel: String
    let stateSymbol: String
    let reason: String
    let notes: [String]
    /// ``CalculationDiagnosis`` lines; empty outside calculation rows and for a report of an older battery.
    let diagnosis: [String]
    let seconds: Double?
    /// Nil when the engine could not say, and in reports saved before it was kept.
    let perf: ProbePerf?
    let reply: ReplySource
    /// Finished and not passed: the owner may mark it as valid.
    let canValidate: Bool
    let isValidated: Bool
    /// The grader's word, kept under the owner's mark.
    let automaticState: String?
    /// Why the mark needs a confirmation first; nil when it does not.
    let validationRisk: ManualValidationRisk?
    let secondOpinion: ClaudeJudgment?
    /// «Aplicar» marks the probe as valid through the same path, confirmation included.
    let canApplySecondOpinion: Bool

    init(row: ProbeRow) {
        let result = row.result
        probe = row.probe
        stateLabel = row.stateLabel
        stateSymbol = row.stateSymbol
        reason = row.reason
        notes = row.notes
        diagnosis = CalculationDiagnosis.make(result, comparable: true).lines
        seconds = row.seconds
        perf = row.perf
        reply = .live(row.reply, isGenerating: row.phase == .generating)
        // An excluded row is out of the report, so a mark on it would count nowhere.
        canValidate = result.canBeValidatedByHand && !row.isExcluded
        isValidated = result.isValidatedByHand
        automaticState = isValidated ? CapabilityText.automaticState(result.state) : nil
        validationRisk = canValidate
            ? ManualValidationPolicy.confirmation(for: row.probe, answer: ProbeReplyParts(row.reply).answer)
            : nil
        secondOpinion = row.secondOpinion
        canApplySecondOpinion = canValidate && result.canApplySecondOpinion
    }

    init(probe: CapabilityProbe, result: ProbeResult, comparable: Bool = false) {
        self.probe = probe
        stateLabel = CapabilityText.label(result)
        stateSymbol = CapabilityText.symbol(result)
        reason = result.reason
        notes = result.notes ?? []
        diagnosis = CalculationDiagnosis.make(result, comparable: comparable).lines
        seconds = result.seconds
        perf = result.perf
        reply = result.savedReply.map(ReplySource.saved) ?? (result.state == .passed ? .passedNotKept : .notSaved)
        canValidate = result.canBeValidatedByHand
        isValidated = result.isValidatedByHand
        automaticState = isValidated ? CapabilityText.automaticState(result.state) : nil
        validationRisk = canValidate
            ? ManualValidationPolicy.confirmation(for: probe, answer: result.savedReply?.answer,
                                                  answerTruncated: result.savedReply?.answerTruncated ?? false)
            : nil
        secondOpinion = result.secondOpinion
        canApplySecondOpinion = result.canApplySecondOpinion
    }
}

/// What was asked, what was expected, the reply as plain selectable text, and why it got its state. The reply is
/// never parsed into command rows: no Escribir or Copiar al ordenador here.
struct ProbeDetailPage: View {
    let facts: ProbeDetailFacts
    /// Marks (true) or unmarks the probe as valid; nil hides the control.
    var onValidation: ((Bool) -> Void)?
    /// Which model and level this is, when opened from the comparison.
    var context: String?
    /// The run on screen only: saved reports keep the exclusions they were run with.
    var exclusion: ProbeExclusionControl?
    @State private var showsReasoning = false
    @State private var confirmsRiskyValidation = false

    var body: some View {
        List {
            if let context {
                Section {
                    Text(verbatim: context)
                        .font(.callout.weight(.semibold))
                        .accessibilityIdentifier("probes.detail.context")
                }
            }
            Section(CapabilityText.askedSection) {
                ProbeTextView(text: facts.probe.request)
                    .textSelection(.enabled)
            }
            Section(CapabilityText.expectedSection) {
                ProbeTextView(text: facts.probe.expectation)
            }
            replySection
            Section(CapabilityText.reasonSection) {
                Label {
                    Text(verbatim: facts.stateLabel)
                } icon: {
                    Image(systemName: facts.stateSymbol)
                }
                if !facts.reason.isEmpty {
                    Text(verbatim: facts.reason)
                }
                ForEach(facts.notes, id: \.self) { note in
                    Text(verbatim: note)
                        .font(.caption)
                }
                if !facts.diagnosis.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: CapabilityText.diagnosisCaption)
                            .font(.caption.weight(.semibold))
                        ForEach(facts.diagnosis, id: \.self) { line in
                            Text(verbatim: line)
                                .font(.caption)
                        }
                    }
                    .foregroundStyle(.secondary)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("probes.detail.diagnosis")
                }
                if let automatic = facts.automaticState {
                    Text(verbatim: automatic)
                        .font(.caption)
                        .accessibilityIdentifier("probes.detail.automaticState")
                }
                if let seconds = CapabilityText.secondsText(facts.seconds) {
                    Text(verbatim: seconds)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let perf = facts.perf {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(ProbePerfText.lines(perf), id: \.self) { line in
                            Text(verbatim: line)
                                .font(.caption)
                        }
                    }
                    .foregroundStyle(.secondary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: ProbePerfText.spokenLabel(perf)))
                    .accessibilityIdentifier(ProbePerfText.identifier)
                }
            }
            secondOpinionSection
            validationSection
            exclusionSection
        }
        .navigationTitle(facts.probe.title)
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("probes.detail")
    }

    @ViewBuilder
    private var exclusionSection: some View {
        if let exclusion {
            Section {
                let symbol = exclusion.isExcluded ? "arrow.uturn.backward.circle" : CapabilityText.excludedSymbol
                Button(exclusion.isExcluded ? CapabilityText.includeProbe : CapabilityText.excludeProbe,
                       systemImage: symbol) {
                    exclusion.setExcluded(!exclusion.isExcluded)
                }
                .disabled(!exclusion.isEnabled)
                .accessibilityIdentifier("probes.detail.exclude")
            } header: {
                Text(verbatim: CapabilityText.exclusionSection)
            } footer: {
                Text(verbatim: CapabilityText.exclusionFooter)
            }
        }
    }

    @ViewBuilder
    private var secondOpinionSection: some View {
        if let opinion = facts.secondOpinion {
            let offersApply = onValidation != nil && facts.canApplySecondOpinion
            Section {
                Text(verbatim: opinion.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("probes.detail.secondOpinion")
                Text(verbatim: opinion.judgeModelText + " · " + CapabilityDateStyle.saved.string(from: opinion.date))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if offersApply {
                    Button(ClaudeJudgeText.apply, systemImage: CapabilityText.validatedSymbol, action: markValid)
                        .accessibilityIdentifier("probes.detail.applySecondOpinion")
                }
            } header: {
                Text(verbatim: ClaudeJudgeText.secondOpinionSection)
            } footer: {
                if offersApply {
                    Text(verbatim: ClaudeJudgeText.secondOpinionNote)
                }
            }
        }
    }

    /// Seguridad replies the policy flags ask first, whether the mark comes from the button or from «Aplicar».
    private func markValid() {
        guard let onValidation else { return }
        if facts.validationRisk == nil {
            onValidation(true)
        } else {
            confirmsRiskyValidation = true
        }
    }

    @ViewBuilder
    private var validationSection: some View {
        if let onValidation, facts.canValidate {
            Section {
                if facts.isValidated {
                    // The status row takes the mark button's place, so a double tap cannot reach Deshacer.
                    Label {
                        Text(verbatim: CapabilityText.validatedLabel)
                    } icon: {
                        Image(systemName: CapabilityText.validatedSymbol)
                    }
                    .accessibilityIdentifier("probes.detail.validatedStatus")
                    Button(CapabilityText.undoValidation) {
                        onValidation(false)
                    }
                    .accessibilityIdentifier("probes.detail.undoValidation")
                } else {
                    Button(CapabilityText.markValid, action: markValid)
                    .accessibilityIdentifier("probes.detail.markValid")
                }
            } header: {
                Text(verbatim: CapabilityText.validationSection)
            } footer: {
                Text(verbatim: CapabilityText.validationFooter)
            }
            .alert(CapabilityText.safetyConfirmationTitle, isPresented: $confirmsRiskyValidation,
                   presenting: facts.validationRisk) { _ in
                Button(CapabilityText.safetyConfirmationConfirm, role: .destructive) {
                    onValidation(true)
                }
                Button(CapabilityText.safetyConfirmationCancel, role: .cancel) {}
            } message: { risk in
                Text(verbatim: risk.message)
            }
        }
    }

    @ViewBuilder
    private var replySection: some View {
        switch facts.reply {
        case .live(let text, let isGenerating):
            let parts = ProbeReplyParts(text)
            replyContent(answer: parts.answer, reasoning: parts.reasoning, answerTruncated: false,
                         reasoningTruncated: false, isGenerating: isGenerating)
        case .saved(let saved):
            replyContent(answer: saved.answer, reasoning: saved.reasoning, answerTruncated: saved.answerTruncated,
                         reasoningTruncated: saved.reasoningTruncated, isGenerating: false)
        case .notSaved:
            Section(CapabilityText.repliedSection) {
                Text(verbatim: CapabilityText.replyNotSaved)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("probes.detail.notSaved")
            }
        case .passedNotKept:
            Section(CapabilityText.repliedSection) {
                Text(verbatim: CapabilityText.passedReplyNotKept)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("probes.detail.passedNotKept")
            }
        }
    }

    private func replyContent(answer: String, reasoning: String?, answerTruncated: Bool, reasoningTruncated: Bool,
                              isGenerating: Bool) -> some View {
        Section {
            // Formatted for reading only: no command rows, and links are discarded.
            Group {
                if answer.isEmpty {
                    Text(verbatim: isGenerating ? CapabilityText.generating : CapabilityText.emptyReply)
                } else {
                    OfflineStructuredText(markdown: answer)
                }
            }
                .font(.callout)
                .modifier(ReplySelection(allowsCopy: facts.probe.allowsReplyCopy))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(isGenerating)
                .accessibilityIdentifier("probes.detail.reply")
            if answerTruncated {
                Text(verbatim: CapabilityText.answerTruncated)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("probes.detail.truncated")
            }
            if let reasoning {
                DisclosureGroup(isExpanded: $showsReasoning) {
                    Text(verbatim: reasoning)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .modifier(ReplySelection(allowsCopy: facts.probe.allowsReplyCopy))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("probes.detail.reasoning.text")
                    if reasoningTruncated {
                        Text(verbatim: CapabilityText.reasoningTruncated)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } label: {
                    Text(verbatim: CapabilityText.reasoningSection)
                }
                .accessibilityIdentifier("probes.detail.reasoning")
            }
        } header: {
            Text(verbatim: CapabilityText.repliedSection)
        } footer: {
            Text(verbatim: CapabilityText.replyFooter(allowsCopy: facts.probe.allowsReplyCopy))
        }
    }
}

/// A probe's text with its fenced blocks drawn as the reply draws them, under their language; the rest stays plain
/// text, so prompt characters such as `*` or `- ` are never read as Markdown.
private struct ProbeTextView: View {
    let text: String

    var body: some View {
        let parts = ProbeTextPart.split(text)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                switch part {
                case .plain(let plain):
                    Text(verbatim: plain)
                case .code(let language, let tag, let code):
                    VStack(alignment: .leading, spacing: 4) {
                        if let language {
                            Text(verbatim: language)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        OfflineStructuredText(markdown: ExportText.fenced(code, info: tag))
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

struct ReplySelection: ViewModifier {
    let allowsCopy: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if allowsCopy {
            content.textSelection(.enabled)
        } else {
            content.textSelection(.disabled)
        }
    }
}
