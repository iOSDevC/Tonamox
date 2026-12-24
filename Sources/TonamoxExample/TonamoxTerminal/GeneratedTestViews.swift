import SwiftUI
import TerminalBridgeKit

/// «Pruebas generadas» on the battery page: the entry to generate and the saved sets. Their results stay here and on
/// each set's page, never in the levels, the expertise or the comparison.
struct GeneratedTestsSection: View {
    @ObservedObject var runner: CapabilityRunner
    @ObservedObject var chat: TerminalChatViewModel
    @ObservedObject var store: GeneratedTestStore

    var body: some View {
        Section {
            NavigationLink {
                GenerateTestsView(store: store)
            } label: {
                Label(GeneratedTestText.generate, systemImage: "wand.and.stars")
            }
            .disabled(!store.isWritable)
            .accessibilityHint(Text(verbatim: GeneratedTestText.generateHint))
            .accessibilityIdentifier("generated.open")
            if let unreadable = store.unreadable {
                Text(verbatim: GeneratedTestText.unreadableStore(unreadable))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(store.sets) { set in
                NavigationLink {
                    GeneratedSetView(runner: runner, chat: chat, store: store, setID: set.id)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: set.name)
                            .font(.callout.weight(.semibold))
                        Text(verbatim: set.area.title + " · " + GeneratedTestText.count(set.items.count))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(verbatim: set.lastRun.map(GeneratedTestText.runLine) ?? GeneratedTestText.noRunYet)
                            .font(.caption)
                    }
                    .accessibilityElement(children: .combine)
                }
                .accessibilityIdentifier("generated.set." + set.id.uuidString)
            }
        } header: {
            Text(verbatim: GeneratedTestText.setsSection)
        } footer: {
            Text(verbatim: GeneratedTestText.setsFooter)
        }
    }
}

/// «Generar pruebas»: area, count and a configured remote preset, then one request after the consent sheet. A
/// pushed page and not a sheet: the root presents the consent sheet, and SwiftUI refuses a second sheet.
struct GenerateTestsView: View {
    @ObservedObject var store: GeneratedTestStore
    @StateObject private var generator = GeneratedTestGenerator()
    @Environment(\.dismiss) private var dismiss
    @State private var area = Capability.codigo
    @State private var count = GeneratedTestRequest.defaultCount
    @State private var presetID: ProviderPresetID?
    @State private var setName = ""

    /// Read on appear: the parent builds this view on every redraw, and the list reads the keychain.
    @State private var loadedPresets: [ProviderPreset]?

    private var presets: [ProviderPreset] { loadedPresets ?? [] }

    var body: some View {
        Form {
            if loadedPresets == nil {
                EmptyView()
            } else if presets.isEmpty {
                Section {
                    Text(verbatim: GeneratedTestText.noRemoteEngine)
                        .accessibilityIdentifier("generated.noEngine")
                }
            } else {
                requestSection
                whatIsSentSection
                sendSection
            }
            resultSections
        }
        .navigationTitle(GeneratedTestText.screenTitle)
        .navigationBarTitleDisplayMode(.inline)
        // A finished generation is already paid for: leaving goes through Guardar or Descartar.
        .navigationBarBackButtonHidden(hasUnsavedResult)
        .onAppear {
            if loadedPresets == nil { loadedPresets = GeneratedTestGenerator.availablePresets() }
            if presetID == nil { presetID = presets.first?.id }
        }
        .onDisappear(perform: generator.cancel)
    }

    private var request: GeneratedTestRequest? {
        GeneratedTestRequest(area: area, count: count)
    }

    private var preset: ProviderPreset? {
        presets.first { $0.id == presetID }
    }

    private var hasUnsavedResult: Bool {
        if case .finished = generator.phase { return true }
        return false
    }

    private var isLocked: Bool {
        if generator.isSending { return true }
        if case .finished = generator.phase { return true }
        return false
    }

    private var requestSection: some View {
        Section {
            Picker(GeneratedTestText.area, selection: $area) {
                ForEach(GeneratedTestRequest.areas, id: \.self) { option in
                    Text(verbatim: option.title).tag(option)
                }
            }
            .accessibilityIdentifier("generated.area")
            Stepper(value: $count, in: GeneratedTestRequest.countRange) {
                Text(verbatim: GeneratedTestText.count(count))
            }
            .accessibilityIdentifier("generated.count")
            Picker(GeneratedTestText.engine, selection: $presetID) {
                ForEach(presets) { option in
                    Text(verbatim: option.displayName + " · " + (RemoteTargets.modelID(for: option) ?? ""))
                        .tag(Optional(option.id))
                }
            }
            .accessibilityIdentifier("generated.engine")
        }
        .disabled(isLocked)
    }

    private var whatIsSentSection: some View {
        Section {
            Text(verbatim: GeneratedTestText.whatIsSent)
                .font(.callout)
            Text(verbatim: GeneratedTestText.oneRequestNote)
                .font(.caption)
                .foregroundStyle(.secondary)
            if let request {
                DisclosureGroup(GeneratedTestText.exactText) {
                    Text(verbatim: GeneratedTestPrompt.system + "\n\n" + GeneratedTestPrompt.user(request))
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
            }
        } header: {
            Text(verbatim: GeneratedTestText.whatIsSentTitle)
        }
    }

    @ViewBuilder
    private var sendSection: some View {
        Section {
            if generator.isSending {
                Label {
                    Text(verbatim: GeneratedTestText.sending)
                } icon: {
                    ProgressView()
                }
                Button(GeneratedTestText.cancel, role: .destructive, action: generator.cancel)
                    .accessibilityIdentifier("generated.cancel")
            } else if !isLocked {
                Button(GeneratedTestText.send, systemImage: "paperplane") {
                    guard let request, let preset else { return }
                    setName = GeneratedTestText.defaultName(area: request.area, count: request.count)
                    generator.generate(request, with: preset)
                }
                .disabled(request == nil || preset == nil)
                .accessibilityIdentifier("generated.send")
            }
        }
    }

    @ViewBuilder
    private var resultSections: some View {
        switch generator.phase {
        case .idle, .sending:
            EmptyView()
        case .failed(let message):
            Section {
                Label {
                    Text(verbatim: message)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
                .accessibilityIdentifier("generated.failure")
            }
        case .finished(let outcome):
            outcomeSections(outcome)
        }
    }

    @ViewBuilder
    private func outcomeSections(_ outcome: GeneratedTestGenerator.Outcome) -> some View {
        let validation = outcome.validation
        Section {
            Text(verbatim: GeneratedTestText.summary(kept: validation.kept.count, dropped: validation.dropped.count))
                .font(.callout.weight(.semibold))
                .accessibilityIdentifier("generated.summary")
            Text(verbatim: GeneratedTestText.origin(outcome.origin))
                .font(.caption)
                .foregroundStyle(.secondary)
            if outcome.sentInClear {
                Label(VenicePlaintextText.turnLabel, systemImage: "lock.open")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .accessibilityLabel(Text(verbatim: VenicePlaintextText.turnLabelSpoken))
                    .accessibilityIdentifier("generated.plaintext")
            }
            if validation.kept.isEmpty {
                Text(verbatim: GeneratedTestText.nothingKept)
            } else {
                TextField(GeneratedTestText.name, text: $setName)
                    .accessibilityIdentifier("generated.name")
                Button(GeneratedTestText.save, systemImage: "square.and.arrow.down") {
                    save(outcome)
                }
                .accessibilityIdentifier("generated.save")
            }
            Button(GeneratedTestText.discard, role: .destructive, action: generator.reset)
                .accessibilityIdentifier("generated.discard")
        } header: {
            Text(verbatim: GeneratedTestText.resultTitle)
        }
        if !validation.kept.isEmpty {
            Section(GeneratedTestText.keptSection) {
                ForEach(validation.kept) { item in
                    GeneratedItemRow(item: item)
                }
            }
        }
        if !validation.dropped.isEmpty {
            Section(GeneratedTestText.droppedSection) {
                ForEach(validation.dropped, id: \.position) { dropped in
                    Text(verbatim: GeneratedTestText.dropped(dropped))
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func save(_ outcome: GeneratedTestGenerator.Outcome) {
        let name = setName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? GeneratedTestText.defaultName(area: outcome.request.area, count: outcome.validation.kept.count)
            : setName
        let set = GeneratedTestSet(name: name, area: outcome.request.area, createdAt: .now, origin: outcome.origin,
                                   items: outcome.validation.kept)
        store.add(set.renamed(name) ?? set)
        generator.reset()
        dismiss()
    }
}

/// One item: the question, the expected answer and its rule.
private struct GeneratedItemRow: View {
    let item: GeneratedTestItem

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: item.prompt)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: AppLanguage.current.labelled(GeneratedTestText.expectedLabel, item.expected))
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: AppLanguage.current.labelled(GeneratedTestText.ruleLabel, item.rule.kind.title))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A saved set: rename, delete items or the set, run it with the chat's selected engine and see its results, kept
/// apart from the battery's reports.
struct GeneratedSetView: View {
    @ObservedObject var runner: CapabilityRunner
    @ObservedObject var chat: TerminalChatViewModel
    @ObservedObject var store: GeneratedTestStore
    let setID: UUID
    @AppStorage(TemperatureText.defaultsKey) private var temperature = TemperatureText.initialValue
    @Environment(\.dismiss) private var dismiss
    @Environment(ThermalStateMonitor.self) private var thermal: ThermalStateMonitor?
    @State private var renaming = false
    @State private var draftName = ""
    @State private var confirmsDelete = false
    @State private var confirmsReplacingBattery = false

    var body: some View {
        if let set = store.set(withID: setID) {
            content(set)
        }
    }

    private var isThisRun: Bool { runner.generatedSetID == setID }

    private func content(_ set: GeneratedTestSet) -> some View {
        List {
            infoSection(set)
            runSection(set)
            if isThisRun, runner.phase != .idle {
                liveSection
            } else if let run = set.lastRun {
                lastRunSection(run, set: set)
            }
            itemsSection(set)
        }
        .navigationTitle(set.name)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if isThisRun, runner.isRunning {
                VStack(spacing: 8) {
                    if runner.pauseGate.isThermalPause {
                        ThermalPauseBanner(runner: runner)
                    }
                    if runner.backgroundRetry != nil {
                        BackgroundRetryRow(runner: runner)
                    }
                    if let thermal {
                        ThermalStateRow(level: thermal.current)
                    }
                    #if DEBUG
                    ThermalSimulationToggle(isRunning: true)
                    #endif
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(.bar)
            }
        }
        .alert(GeneratedTestText.rename, isPresented: $renaming) {
            TextField(GeneratedTestText.name, text: $draftName)
            Button(GeneratedTestText.save) { store.rename(setID, to: draftName) }
            Button(GeneratedTestText.cancel, role: .cancel) {}
        }
        .confirmationDialog(GeneratedTestText.deleteSet, isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button(GeneratedTestText.deleteSet, role: .destructive) {
                store.delete(setID)
                dismiss()
            }
        } message: {
            Text(verbatim: GeneratedTestText.deleteSetMessage)
        }
    }

    private func infoSection(_ set: GeneratedTestSet) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: set.area.title + " · " + GeneratedTestText.count(set.items.count))
                    .font(.callout.weight(.semibold))
                Text(verbatim: GeneratedTestText.origin(set.origin))
                    .font(.caption)
                Text(verbatim: CapabilityDateStyle.saved.string(from: set.createdAt))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Button(GeneratedTestText.rename, systemImage: "pencil") {
                draftName = set.name
                renaming = true
            }
            .disabled(!store.isWritable)
            .accessibilityIdentifier("generated.rename")
            Button(GeneratedTestText.deleteSet, systemImage: "trash", role: .destructive) {
                confirmsDelete = true
            }
            .disabled(isThisRun && runner.isRunning || !store.isWritable)
            .accessibilityIdentifier("generated.deleteSet")
        }
    }

    @ViewBuilder
    private func runSection(_ set: GeneratedTestSet) -> some View {
        Section {
            if isThisRun, runner.isRunning {
                Button(CapabilityText.cancel, role: .destructive) { runner.cancel(.user) }
                    .accessibilityIdentifier("generated.run.cancel")
            } else {
                Button(GeneratedTestText.run, systemImage: "play") {
                    if runner.hasUnsavedBatteryRows {
                        confirmsReplacingBattery = true
                    } else {
                        runner.startGenerated(set, temperature: temperature)
                    }
                }
                .disabled(runner.isRunning || runner.startBlocker != nil || set.items.isEmpty)
                .accessibilityIdentifier("generated.run")
                .confirmationDialog(GeneratedTestText.replaceBatteryTitle, isPresented: $confirmsReplacingBattery,
                                    titleVisibility: .visible) {
                    Button(GeneratedTestText.replaceBatteryConfirm, role: .destructive) {
                        runner.startGenerated(set, temperature: temperature)
                    }
                } message: {
                    Text(verbatim: GeneratedTestText.replaceBatteryMessage)
                }
                if let blocker = runner.startBlocker {
                    Text(verbatim: blocker)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(verbatim: chat.selectedChoice?.title ?? CapabilityText.noModel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var liveSection: some View {
        Section {
            if let status = statusLine {
                Text(verbatim: status)
                    .font(.callout.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("generated.run.status")
            }
            ForEach(runner.rows) { row in
                NavigationLink {
                    GeneratedLiveDetailView(runner: runner, probeID: row.id)
                } label: {
                    resultLabel(title: row.probe.title, state: row.stateLabel, symbol: row.stateSymbol,
                                reason: row.reason)
                }
            }
        } header: {
            Text(verbatim: runner.runTitle ?? "")
        }
    }

    private var statusLine: String? {
        let finished = runner.rows.filter(\.hasRun).count
        switch runner.phase {
        case .loadFailed(let reason): return CapabilityText.loadFailed(reason)
        case .stopped(let reason): return CapabilityText.stoppedByError(reason)
        case .incomplete: return CapabilityText.incomplete(finished: finished, total: runner.rows.count)
        case .stoppedInBackground:
            return CapabilityText.stoppedInBackground(finished: finished, total: runner.rows.count)
        case .stoppedForMemory(let isManual):
            return CapabilityText.stoppedForMemory(finished: finished, total: runner.rows.count, isManual: isManual)
        case .idle, .running, .finished: return nil
        }
    }

    private func lastRunSection(_ run: GeneratedSetRun, set: GeneratedTestSet) -> some View {
        Section {
            Text(verbatim: CapabilityDateStyle.saved.string(from: run.date))
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(Array(zip(set.items, set.probes)), id: \.0.id) { item, probe in
                if let result = run.result(for: item, in: set) {
                    NavigationLink {
                        ProbeDetailPage(facts: ProbeDetailFacts(probe: probe, result: result))
                    } label: {
                        resultLabel(title: probe.title, state: CapabilityText.label(result),
                                    symbol: CapabilityText.symbol(result), reason: result.reason)
                    }
                }
            }
        } header: {
            Text(verbatim: GeneratedTestText.lastRun + " · " + GeneratedTestText.runLine(run))
        }
    }

    private func resultLabel(title: String, state: String, symbol: String, reason: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: title)
                .font(.callout)
            Label {
                Text(verbatim: state)
            } icon: {
                Image(systemName: symbol)
            }
            .font(.caption.weight(.semibold))
            if !reason.isEmpty {
                Text(verbatim: reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func itemsSection(_ set: GeneratedTestSet) -> some View {
        Section {
            ForEach(set.items) { item in
                GeneratedItemRow(item: item)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(GeneratedTestText.deleteItem, systemImage: "trash", role: .destructive) {
                            store.removeItem(item.id, from: setID)
                        }
                        .disabled(isThisRun && runner.isRunning || !store.isWritable)
                    }
            }
        } header: {
            Text(verbatim: GeneratedTestText.itemsSection)
        }
    }
}

/// A row of the generated run on screen, followed while it streams; no mark or exclusion, which are the battery's.
private struct GeneratedLiveDetailView: View {
    @ObservedObject var runner: CapabilityRunner
    let probeID: String

    var body: some View {
        if let row = runner.rows.first(where: { $0.id == probeID }) {
            ProbeDetailPage(facts: ProbeDetailFacts(row: row))
        }
    }
}
