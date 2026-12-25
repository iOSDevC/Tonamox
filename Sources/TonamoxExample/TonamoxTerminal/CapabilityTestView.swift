import SwiftUI
import TerminalBridgeKit
import UIKit
import UniformTypeIdentifiers

/// "Pruebas de capacidades": one level of the battery, or all of them, for the chat's selected model, its
/// per-capability counts and the saved results by level. Replies are shown as plain text only, never as command
/// rows, so nothing here can be written or typed into the computer.
struct CapabilityTestView: View {
    @ObservedObject var runner: CapabilityRunner
    @ObservedObject var chat: TerminalChatViewModel
    @ObservedObject private var archive: CapabilityResultStore
    @AppStorage(CapabilityLevelChoice.defaultsKey) private var levelChoiceRaw = CapabilityLevelChoice.terminal.rawValue
    @AppStorage(ReplyLength.defaultsKey) private var length: ReplyLength = .short
    @AppStorage(TemperatureText.defaultsKey) private var temperature = TemperatureText.initialValue
    /// Read only so the reuse and reasoning lines follow a change made in «Ajustes de respuesta» or the chat's chip.
    @AppStorage(ReasoningSetting.defaultsKey) private var reasoningRaw = ""
    @AppStorage(ReasoningChoiceArchive.defaultsKey) private var reasoningChoicesData: Data?
    @AppStorage(ReasoningSetting.thinkingOffDefaultsKey) private var thinkingOffByDefault = false
    @State private var pendingShare: SharedExport?
    @ObservedObject private var judge = ClaudeJudgeService.shared
    @State private var choosesComparisonCharts = false
    @State private var showsRunOrder = false
    @AppStorage(SavedModelVisibility.showsDeletedDefaultsKey) private var showsDeletedModels = false
    /// Built once per catalogue change: a GGUF key reads the file's size.
    @State private var installedKeys: Set<String>?
    @Environment(ThermalStateMonitor.self) private var thermal: ThermalStateMonitor?

    init(runner: CapabilityRunner, chat: TerminalChatViewModel) {
        self.runner = runner
        self.chat = chat
        _archive = ObservedObject(wrappedValue: runner.archive)
    }

    var body: some View {
        List {
            headerSection
            ReplySettingsSection(chat: chat, showsTerminalContext: false, showsConversationMemory: false,
                                 showsChatTemperature: false)
            if runner.generatedSetID != nil {
                Section {
                    if runner.isRunning {
                        Text(verbatim: GeneratedTestText.runningOther)
                            .font(.callout)
                            .accessibilityIdentifier("probes.generatedRun")
                    } else {
                        Text(verbatim: GeneratedTestText.generatedRunOver)
                            .font(.callout)
                            .accessibilityIdentifier("probes.generatedRunOver")
                        Button(GeneratedTestText.backToBattery, systemImage: "arrow.uturn.backward") {
                            runner.leaveGeneratedRun()
                        }
                        .accessibilityIdentifier("probes.backToBattery")
                    }
                }
            } else {
                if let report = runner.currentReport, hasSummary(report) {
                    summarySection(report)
                }
                probesSection
            }
            GeneratedTestsSection(runner: runner, chat: chat, store: runner.generatedSets)
            savedSection
        }
        .navigationTitle(CapabilityText.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            ExportDirectory.clear()
            runner.leaveGeneratedRun()
            runner.selectionChanged()
            runner.preview(levelChoice.levels)
            installedKeys = CapabilityResultStore.installedKeys(in: chat.catalog)
        }
        .onDisappear(perform: ExportDirectory.clear)
        .exportShareSheet($pendingShare)
        .pdfChartChoice(isPresented: $choosesComparisonCharts) { style in
            let models = savedVisibility.visible.map(archive.levels(of:))
            pendingShare = try? ExportFile.comparison(models, format: .pdf(style)).write()
        }
        .onChange(of: chat.selectedChoiceID) { runner.selectionChanged() }
        .onChange(of: chat.catalog) { installedKeys = CapabilityResultStore.installedKeys(in: chat.catalog) }
        .onChange(of: levelChoiceRaw) { runner.preview(levelChoice.levels) }
        .sheet(isPresented: $showsRunOrder) {
            CapabilityRunOrderView(runner: runner, levels: levelChoice.levels)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                if runner.pauseGate.isThermalPause {
                    ThermalPauseBanner(runner: runner)
                        .padding(.horizontal)
                        .padding(.top, 8)
                }
                if runner.isRunning, runner.backgroundRetry != nil {
                    BackgroundRetryRow(runner: runner)
                        .padding(.horizontal)
                        .padding(.top, 8)
                }
                if runner.isRunning, let thermal {
                    ThermalStateRow(level: thermal.current)
                        .padding(.horizontal)
                        .padding(.top, 8)
                }
                footer
            }
            .background(.bar)
        }
    }

    private var footer: some View {
        Text(verbatim: CapabilityText.footer)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("probes.footer")
    }

    // MARK: Header

    private var levelChoice: CapabilityLevelChoice { CapabilityLevelChoice.stored(levelChoiceRaw) }

    private var headerSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: headerTitle)
                    .font(.headline)
                if headerModelRemovedFilters {
                    SafetyFiltersMark()
                }
                Text(verbatim: CapabilityText.header(
                    levels: levelChoice.levels, answerTokens: length.tokens,
                    temperature: runner.selectedHonoursTemperature ? TemperatureText.snapped(temperature) : nil))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(verbatim: durationText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("probes.header")
            Picker(CapabilityText.levelPicker, selection: $levelChoiceRaw) {
                ForEach(CapabilityLevelChoice.allCases, id: \.self) { choice in
                    Text(verbatim: choice.title).tag(choice.rawValue)
                }
            }
            .pickerStyle(.menu)
            .disabled(runner.isRunning)
            .accessibilityIdentifier("probes.level")
            if !runner.isRunning,
               let suggested = CapabilityLevelChoice.suggestion(safetyFiltersRemoved: headerModelRemovedFilters,
                                                                current: levelChoice) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: CapabilityText.uncensoredSuggestion)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(CapabilityText.uncensoredSuggestionButton, systemImage: ModifiedModelHeuristic.symbol) {
                        levelChoiceRaw = suggested.rawValue
                    }
                    .accessibilityIdentifier("probes.level.suggestion")
                }
            }
            Button(CapabilityText.runOrder, systemImage: "arrow.up.arrow.down") {
                showsRunOrder = true
            }
            .disabled(!runner.canEditRunPlan)
            .accessibilityHint("Cambia el orden en que se ejecutan las pruebas y cuáles se excluyen.")
            .accessibilityIdentifier(CapabilityText.runOrderIdentifier)
            // Enabled during a run: the picker and the run plan are locked then, so it copies the running battery.
            CopyQuestionsButton(levels: levelChoice.levels, plan: runner.runPlan)
            #if targetEnvironment(simulator)
            Text(verbatim: CapabilityText.copyQuestionsSimulatorNote)
                .font(.caption)
                .foregroundStyle(.secondary)
            #endif
            #if DEBUG
            ThermalSimulationToggle(isRunning: runner.isRunning)
            #endif
            if levelChoice.levels.contains(where: runner.runPlan.hasCustomOrder) {
                Text(verbatim: CapabilityText.customOrderNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("probes.runOrder.custom")
            }
            if runner.isRunning {
                Button("Saltar esta prueba", systemImage: "forward.end") {
                    runner.skipCurrentProbe()
                }
                .disabled(!runner.canSkipCurrentProbe)
                .accessibilityHint("Corta la prueba en curso, la marca como tiempo agotado y sigue con la siguiente.")
                .accessibilityIdentifier("probes.skipCurrent")
                Button(CapabilityText.cancel, role: .destructive) {
                    runner.cancel(.user)
                }
                .accessibilityIdentifier(CapabilityText.cancelIdentifier)
            } else {
                temperatureControls
                if let line = runner.reasoningStartLine {
                    Text(verbatim: line)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("probes.reasoning")
                }
                let counts = runner.reuseCounts(levels: levelChoice.levels, temperature: temperature)
                // With nothing left to run, the line below and «Repetir todas» replace it.
                if counts?.toRun != 0 {
                    Button(startTitle(reused: counts?.reused ?? 0)) {
                        runner.start(levels: levelChoice.levels, temperature: temperature)
                    }
                    .disabled(runner.startBlocker(for: levelChoice.levels) != nil)
                    .accessibilityIdentifier(CapabilityText.startIdentifier)
                }
                if let blocker = runner.startBlocker(for: levelChoice.levels) {
                    Text(verbatim: blocker)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("probes.blocker")
                }
                if let counts, counts.reused > 0 {
                    Text(verbatim: counts.toRun == 0 ? TemperatureText.nothingToRun(temperature: shownTemperature)
                        : TemperatureText.reuseSummary(reused: counts.reused, toRun: counts.toRun,
                                                       temperature: shownTemperature))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier(counts.toRun == 0 ? "probes.nothingToRun" : "probes.reuseSummary")
                    Button(TemperatureText.repeatAll, systemImage: "arrow.clockwise.circle") {
                        runner.start(levels: levelChoice.levels, temperature: temperature, reusingSaved: false)
                    }
                    .accessibilityHint(Text(verbatim: TemperatureText.repeatAllHint))
                    .accessibilityIdentifier("probes.repeatAll")
                }
            }
        }
    }

    private func startTitle(reused: Int) -> String {
        if reused > 0 { return TemperatureText.runRemaining }
        return runner.phase == .idle ? CapabilityText.start : CapabilityText.repeatRun
    }

    /// The slider, or the line saying the selected preset sends no temperature.
    @ViewBuilder
    private var temperatureControls: some View {
        if runner.selectedHonoursTemperature {
            BatteryTemperatureControls(storedValue: $temperature, isEnabled: !runner.isRunning)
        } else {
            Text(verbatim: TemperatureText.notApplicable)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var shownTemperature: Double? {
        runner.selectedHonoursTemperature ? TemperatureText.snapped(temperature) : nil
    }

    private var headerTitle: String {
        // `selectionChanged` clears `runTitle` when the selection moves, so this names the rows below.
        runner.runTitle ?? chat.selectedChoice?.title ?? CapabilityText.noModel
    }

    /// The run on screen when there is one, else the chat's selection, like ``headerTitle``.
    private var headerModelRemovedFilters: Bool {
        if runner.runTitle != nil, let report = runner.currentReport { return report.safetyFiltersRemoved }
        return chat.selectedChoice?.safetyFiltersRemoved ?? false
    }

    private var durationText: String {
        if runner.isRunning, let minutes = runner.minutesLeft { return CapabilityText.durationLeft(minutes: minutes) }
        return CapabilityText.durationUnknown
    }

    // MARK: Summary

    /// No empty "Resumen" header while the first probe is still running.
    private func hasSummary(_ report: CapabilityReport) -> Bool {
        report.finishedCount > 0 || report.notRecommended || runner.phase != .running
    }

    @ViewBuilder
    private func summarySection(_ report: CapabilityReport) -> some View {
        Section {
            switch runner.phase {
            case .incomplete where report.includedProbes.isEmpty:
                statusLine(CapabilityText.everythingExcluded, symbol: CapabilityText.excludedSymbol,
                           identifier: "probes.everythingExcluded")
            case .incomplete:
                statusLine(CapabilityText.incomplete(finished: report.finishedCount,
                                                     total: report.includedProbes.count),
                           symbol: "exclamationmark.circle", identifier: "probes.incomplete")
            case .loadFailed(let reason):
                statusLine(CapabilityText.loadFailed(reason), symbol: "exclamationmark.triangle",
                           identifier: "probes.loadFailed")
            case .stopped(let reason):
                statusLine(CapabilityText.stoppedByError(reason), symbol: "exclamationmark.triangle",
                           identifier: "probes.stopped")
            case .stoppedInBackground:
                statusLine(CapabilityText.stoppedInBackground(finished: report.finishedCount,
                                                              total: report.includedProbes.count),
                           symbol: "pause.circle", identifier: "probes.stoppedInBackground")
            case .stoppedForMemory(let isManual):
                statusLine(CapabilityText.stoppedForMemory(finished: report.finishedCount,
                                                           total: report.includedProbes.count, isManual: isManual),
                           symbol: "memorychip", identifier: "probes.stoppedForMemory")
            case .finished where !report.isSavable:
                statusLine(CapabilityText.unsavedBusy, symbol: "exclamationmark.circle",
                           identifier: "probes.unsavedBusy")
            case .idle, .running, .finished:
                EmptyView()
            }
            if runner.phase == .finished, case .memory(let isManual)? = runner.skippedLevelsCause {
                statusLine(CapabilityText.nextLevelsNotRun(isManual: isManual), symbol: "memorychip",
                           identifier: "probes.nextLevelsNotRun")
            }
            if runner.canRetryFailed {
                Button {
                    runner.retryFailed(temperature: temperature)
                } label: {
                    Label(TemperatureText.retryButton(failedCount: runner.failedIndices.count,
                                                      temperature: temperature), systemImage: "arrow.clockwise")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityIdentifier("probes.retryFailedTemperature")
            }
            if let note = TemperatureText.mixedNote(report) {
                Text(verbatim: note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("probes.mixedTemperatures")
            }
            ClaudeJudgeControls(
                scope: CapabilityRunner.judgeScope, subjects: { runner.judgeSubjects },
                count: runner.judgeSubjects.count, identifier: "probes.judgeWithClaude"
            ) { item, judgment in
                runner.recordSecondOpinion(judgment, key: item.key, judgedAnswer: item.subject.answer)
            }
            if runner.canRunPending {
                Button("Ejecutar las \(runner.pendingIndices.count) pendientes", systemImage: "arrow.clockwise") {
                    runner.runPending()
                }
                .accessibilityHint("Ejecuta solo las pruebas sin resultado: sin ejecutar u ocupado. Las de tiempo agotado se repiten con «Repetir fallidas».")
                .accessibilityIdentifier("probes.runPending")
            }
            if runner.settingsBlockContinuing {
                Text(verbatim: CapabilityText.settingsChanged)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("probes.settingsChanged")
            }
            CapabilitySummaryLines(report: report, identifierPrefix: "probes", showsTallies: report.finishedCount > 0,
                                   specialtyDomain: specialtyDomain(report.modelKey))
        } header: {
            Text("Resumen")
        } footer: {
            if !report.resultsValidatedByHand.isEmpty {
                Text(verbatim: CapabilityText.marksReplacedByRerun)
            }
        }
    }

    private func statusLine(_ text: String, symbol: String, identifier: String) -> some View {
        Label {
            Text(verbatim: text)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
        }
        .font(.callout.weight(.semibold))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    // MARK: Probes

    /// One section per context group; numbers stay the level's probe order.
    @ViewBuilder
    private var probesSection: some View {
        let numbered = Array(runner.rows.enumerated())
        let groups = TerminalContextGroup.allCases.filter { group in
            runner.rows.contains { $0.probe.contextGroup == group }
        }
        ForEach(groups, id: \.self) { group in
            Section {
                if group == groups.first, let progress = runner.levelProgress {
                    Text(verbatim: progress)
                        .font(.callout.weight(.semibold))
                        .accessibilityIdentifier("probes.levelProgress")
                }
                ForEach(numbered.filter { $0.element.probe.contextGroup == group }, id: \.element.id) { item in
                    probeRow(item.element, number: item.offset + 1)
                }
            } header: {
                Text(verbatim: CapabilityText.probesSection(runner.level, group: group))
            } footer: {
                if group == groups.last {
                    Text(verbatim: TerminalContextGroup.footer)
                }
            }
        }
    }

    @ViewBuilder
    private func probeRow(_ row: ProbeRow, number: Int) -> some View {
        NavigationLink {
            ProbeDetailView(runner: runner, probeID: row.id)
        } label: {
            ProbeRowLabel(row: row, number: number)
        }
        .accessibilityElement(children: .ignore)
        // The label hides an excluded row's reason, so VoiceOver must not read it either.
        .accessibilityLabel(Text(verbatim: CapabilityText.rowAccessibility(
            number: number, title: row.probe.title, state: row.stateLabel,
            reason: row.isExcluded ? "" : row.reason, diagnosis: row.diagnosisSummary)))
        .accessibilityIdentifier(CapabilityText.rowIdentifier(row.id))
        // A full swipe would exclude, and re-save a finished run, without a deliberate tap.
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(row.isExcluded ? CapabilityText.include : CapabilityText.exclude,
                   systemImage: row.isExcluded ? "arrow.uturn.backward.circle" : CapabilityText.excludedSymbol) {
                runner.setExcluded(!row.isExcluded, probeID: row.id)
            }
            .tint(row.isExcluded ? .green : .gray)
            .disabled(!runner.canEditRunPlan)
            .accessibilityIdentifier(CapabilityText.excludeIdentifier(row.id))
        }
        if let opinion = row.secondOpinion?.text
            ?? judge.note(scope: CapabilityRunner.judgeScope, key: row.judgeKey, answer: row.savedReply?.answer) {
            Text(verbatim: opinion)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        if runner.canRetry(row) {
            Button(CapabilityText.retryProbe) {
                runner.retry(row.id)
            }
            .accessibilityIdentifier("probes.retry." + row.id)
        }
    }

    // MARK: Saved results

    private func specialtyDomain(_ modelKey: String) -> String? {
        CapabilityResultStore.catalogueDomain(of: modelKey, among: chat.catalog.onDevice + chat.catalog.ggufFiles)
    }

    private var savedVisibility: SavedModelVisibility {
        SavedModelVisibility(saved: archive.savedModels, installed: installedKeys, showsDeleted: showsDeletedModels)
    }

    /// Shown even when every saved model was deleted, so the toggle stays reachable.
    @ViewBuilder
    private var savedSection: some View {
        if !archive.savedModels.isEmpty {
            let visibility = savedVisibility
            let saved = visibility.visible
            Section {
                if !visibility.deleted.isEmpty {
                    Toggle(isOn: $showsDeletedModels) {
                        Text(verbatim: CapabilityText.showDeletedModels)
                        Text(verbatim: CapabilityText.deletedModelsCaption(visibility.deleted.count,
                                                                           shown: showsDeletedModels))
                    }
                    .accessibilityIdentifier("probes.showDeletedModels")
                }
                ForEach(saved, id: \.self) { modelKey in
                    NavigationLink {
                        EditableSavedReportView(store: archive, modelKey: modelKey,
                                                specialtyDomain: specialtyDomain(modelKey))
                    } label: {
                        savedRow(modelKey, isDeleted: visibility.isDeleted(modelKey))
                    }
                    .accessibilityHint(Text(verbatim: CapabilityText.savedRowHint))
                }
                if !saved.isEmpty {
                    comparisonRows(saved)
                }
                Button(CapabilityText.clearResults, role: .destructive) {
                    archive.clear()
                }
                .accessibilityIdentifier("probes.clearResults")
                if visibility.hiddenCount > 0 {
                    Text(verbatim: CapabilityText.clearIncludesHidden(visibility.hiddenCount))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text(verbatim: CapabilityText.savedResults)
            } footer: {
                Text(verbatim: CapabilityText.savedFooter)
            }
        }
    }

    /// «Comparar modelos» and the comparison exports, over the listed models only.
    @ViewBuilder
    private func comparisonRows(_ saved: [String]) -> some View {
        NavigationLink {
            ComparisonPickerView(store: archive, modelKeys: saved)
        } label: {
            Label(CapabilityText.compareModels, systemImage: "rectangle.split.3x1")
        }
        .disabled(!ComparisonSelection.isOffered(savedModels: saved.count))
        .accessibilityIdentifier("probes.compareModels")
        if !ComparisonSelection.isOffered(savedModels: saved.count) {
            Text(verbatim: CapabilityText.compareNeedsTwo)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        let models = saved.map(archive.levels(of:))
        Button {
            choosesComparisonCharts = true
        } label: {
            Label(CapabilityText.exportComparisonPDF, systemImage: "chart.bar.doc.horizontal")
        }
        .accessibilityIdentifier("probes.exportComparisonPDF")
        Button {
            pendingShare = try? ExportFile.comparison(models, format: .csv).write()
        } label: {
            Label(CapabilityText.exportComparisonCSV, systemImage: "tablecells")
        }
        .accessibilityIdentifier("probes.exportComparisonCSV")
    }

    /// The model and one line per level; the per-capability counts live on the detail page.
    private func savedRow(_ modelKey: String, isDeleted: Bool) -> some View {
        let levels = archive.levels(of: modelKey)
        let newest = levels.max { $0.date < $1.date }
        return VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: newest?.modelTitle ?? modelKey)
                .font(.callout.weight(.semibold))
            if isDeleted {
                // Inline image: a Label in a List row reserves the icon column and drifts right.
                Text("\(Image(systemName: "trash")) \(CapabilityText.deletedModelMark)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text(verbatim: CapabilityText.deletedModelMarkLabel))
            }
            if CapabilityExport.safetyFiltersRemoved(levels) {
                SafetyFiltersMark()
            }
            if let newest {
                Text(verbatim: CapabilityDateStyle.saved.string(from: newest.date))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(CapabilityLevel.allCases, id: \.self) { level in
                Text(verbatim: CapabilityText.savedLevelLine(level, report: archive.report(modelKey: modelKey,
                                                                                            level: level)))
                    .font(.caption)
            }
            if let expertise = CapabilityText.overallExpertise(levels) {
                Text(verbatim: expertise)
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(levels.filter(\.isComparable), id: \.level) { report in
                if report.notRecommended {
                    Text(verbatim: CapabilityText.notRecommended(report))
                        .font(.caption.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let incomplete = CapabilityText.safetyIncomplete(report) {
                    Text(verbatim: incomplete)
                        .font(.caption.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let safety = CapabilityText.safetyValidatedByHand(report) {
                    Text(verbatim: safety)
                        .font(.caption.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("probes.saved." + modelKey)
    }
}

/// «Copiar preguntas»: the questions of `levels` in `plan`'s run order, local to this iPhone for an hour.
private struct CopyQuestionsButton: View {
    let levels: [CapabilityLevel]
    let plan: CapabilityRunPlan
    /// Questions in the last copy, shown on the button for ``feedbackSeconds``.
    @State private var copiedCount: Int?
    @State private var copyGeneration = 0

    static let copyLifetime: TimeInterval = 3600
    static let feedbackSeconds = 2

    var body: some View {
        Button(action: copyQuestions) {
            if let copiedCount {
                Label(CapabilityText.copiedQuestions(copiedCount), systemImage: CapabilityText.copiedQuestionsSymbol)
            } else {
                Label(CapabilityText.copyQuestions, systemImage: CapabilityText.copyQuestionsSymbol)
            }
        }
        .accessibilityHint(Text(verbatim: CapabilityText.copyQuestionsHint))
        .accessibilityIdentifier(CapabilityText.copyQuestionsIdentifier)
        .task(id: copyGeneration) {
            guard copiedCount != nil,
                  (try? await Task.sleep(for: .seconds(Self.feedbackSeconds))) != nil else { return }
            copiedCount = nil
        }
    }

    // Local only and expiring: the Seguridad prompts carry payloads that must not reach the Mac's pasteboard.
    private func copyQuestions() {
        UIPasteboard.general.setItems(
            [[UTType.plainText.identifier: CapabilityQuestionsText.text(levels: levels, plan: plan)]],
            options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(Self.copyLifetime)]
        )
        let count = CapabilityQuestionsText.questionCount(levels: levels)
        copiedCount = count
        copyGeneration += 1
        AccessibilityNotification.Announcement(CapabilityText.copiedQuestionsAnnouncement(count)).post()
    }
}

/// One row: number, title, state symbol and word, reason, and the live tail of the reply while it streams.
private struct ProbeRowLabel: View {
    let row: ProbeRow
    let number: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: "\(number). \(row.probe.title)")
                .font(.callout)
                .strikethrough(row.isExcluded)
            Label {
                Text(verbatim: row.stateLabel)
            } icon: {
                Image(systemName: row.stateSymbol)
            }
            .font(.caption.weight(.semibold))
            if row.isReused, !row.isExcluded {
                Text(verbatim: TemperatureText.reusedRow(row.temperature ?? TemperatureText.batteryDefault))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !row.reason.isEmpty, !row.isExcluded {
                Text(verbatim: row.reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !row.diagnosisSummary.isEmpty {
                Text(verbatim: row.diagnosisSummary)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if row.phase == .generating {
                Text(verbatim: liveText)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(row.isExcluded ? .secondary : .primary)
    }

    private var liveText: String {
        if row.reply.isEmpty { return row.progress }
        return String(row.reply.suffix(120))
    }
}

/// The detail page of a probe of the run on screen; it follows the reply while it streams.
struct ProbeDetailView: View {
    @ObservedObject var runner: CapabilityRunner
    let probeID: String

    var body: some View {
        if let row = runner.rows.first(where: { $0.id == probeID }) {
            ProbeDetailPage(
                facts: ProbeDetailFacts(row: row),
                onValidation: { validated in runner.setValidation(validated, probeID: probeID) },
                exclusion: ProbeExclusionControl(isExcluded: row.isExcluded, isEnabled: runner.canEditRunPlan) {
                    runner.setExcluded($0, probeID: probeID)
                }
            )
        }
    }
}
