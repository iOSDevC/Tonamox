import SwiftUI
import TerminalBridgeKit
import TonamoxCore

/// «Mediciones»: hidden until the header of «Memoria al salir de la app» is tapped five times. Everything runs in
/// ``MeasurementRunner``, so leaving the page stops nothing.
struct MeasurementView: View {
    @ObservedObject var chat: TerminalChatViewModel
    @Environment(MeasurementRunner.self) private var runner
    @Environment(\.dismiss) private var dismiss
    @AppStorage(MeasurementPreferences.revealedKey) private var isRevealed = false
    @State private var model: MeasuredModel?
    @State private var blocker: MeasurementBlocker?
    @State private var cacheBlocker: MeasurementBlocker?
    @State private var cacheSizes: [Int] = []
    @State private var chosenBytes = 0
    @State private var reads = ExpertCacheSetting.ReadMode.automatic
    @State private var pendingShare: SharedExport?
    @State private var shareError: String?
    @State private var isAskingToDelete = false

    var body: some View {
        List {
            MeasurementStateSection(modelTitle: chat.selectedChoice?.title, blocker: blocker)
            MeasurementStorageSection(choiceID: model?.choice.id, isBlocked: blocker != nil)
            Section {
                cachePickers
            } header: {
                Text(verbatim: ExpertCacheText.title)
            }
            .disabled(runner.isRunning)
            MeasurementComparisonSection(setting: chosenSetting, blocker: cacheBlocker)
            MeasurementMemorySection()
            MeasurementTraceSection(setting: chosenSetting, blocker: cacheBlocker, onShare: shareTrace)
            MeasurementBatterySection()
            endSection
        }
        .navigationTitle(MeasurementText.title)
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(runner.isRunning)
        .exportShareSheet($pendingShare)
        .task(id: chat.selectedChoiceID) { await watchState() }
    }

    private var chosenSetting: ExpertCacheSetting? {
        cacheSizes.contains(chosenBytes) ? .cache(bytes: chosenBytes, reads: reads) : nil
    }

    /// Heat, power and downloads change on their own.
    private func watchState() async {
        runner.watchBattery()
        runner.readResultsIfNeeded()
        model = runner.selectedModel
        cacheSizes = model?.takesExpertCache == true ? model?.fittingCacheSizes ?? [] : []
        if !cacheSizes.contains(chosenBytes) { chosenBytes = cacheSizes.first ?? 0 }
        while !Task.isCancelled {
            blocker = runner.blocker(model, needsCache: false)
            cacheBlocker = runner.blocker(model, needsCache: true)
            if !runner.isRunning { runner.refreshMemoryEvents() }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    @ViewBuilder
    private var cachePickers: some View {
        if model?.takesExpertCache != true {
            MeasurementNote(text: MeasurementText.blocker(.noExpertCache))
        } else if cacheSizes.isEmpty {
            MeasurementNote(text: MeasurementText.noSizeFits)
        } else {
            Picker(selection: $chosenBytes) {
                ForEach(cacheSizes, id: \.self) { bytes in
                    Text(verbatim: ExpertCacheText.optionTitle(.cache(bytes: bytes, reads: .automatic))).tag(bytes)
                }
            } label: {
                Text(verbatim: MeasurementText.cacheSize)
            }
            .accessibilityIdentifier("measurements.cacheSize")
            Picker(selection: $reads) {
                ForEach(ExpertCacheSetting.ReadMode.allCases, id: \.self) { mode in
                    Text(verbatim: ExpertCacheText.readsOption(mode)).tag(mode)
                }
            } label: {
                Text(verbatim: ExpertCacheText.readsTitle)
            }
            .accessibilityIdentifier("measurements.cacheReads")
        }
    }

    // MARK: End

    private var endSection: some View {
        Section {
            Menu {
                Button { share(.markdown) } label: { Text(verbatim: "Markdown") }
                Button { share(.json) } label: { Text(verbatim: "JSON") }
            } label: {
                // A disabled menu in a list keeps the colours of an active one.
                Label(MeasurementText.share, systemImage: "square.and.arrow.up")
                    .foregroundStyle(runner.results.isEmpty ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.tint))
            }
            .disabled(runner.results.isEmpty)
            .accessibilityIdentifier("measurements.share")
            if let shareError { MeasurementNote(text: shareError) }
            Button(role: .destructive) { isAskingToDelete = true } label: {
                Text(verbatim: MeasurementText.deleteResults)
            }
            .disabled(runner.isRunning || runner.results.isEmpty)
            .accessibilityIdentifier("measurements.delete")
            .confirmationDialog(MeasurementText.deleteResults, isPresented: $isAskingToDelete) {
                Button(role: .destructive, action: runner.deleteResults) {
                    Text(verbatim: MeasurementText.deleteResults)
                }
            }
            Button {
                isRevealed = false
                dismiss()
            } label: {
                Text(verbatim: MeasurementText.hide)
            }
            .disabled(runner.isRunning)
            .accessibilityIdentifier("measurements.hide")
        }
    }

    private func share(_ format: ExportFile.MeasurementFormat) {
        runner.refreshMemoryEvents()
        present { try ExportFile.measurements(runner.results, format: format).write() }
    }

    private func shareTrace() {
        present { try runner.traceExport() }
    }

    private func present(_ make: () throws -> SharedExport?) {
        do {
            (pendingShare, shareError) = (try make(), nil)
        } catch {
            shareError = error.localizedDescription
        }
    }
}

// MARK: - Rows

struct MeasurementNote: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// What runs now, with the button that stops it.
private struct MeasurementProgressRow: View {
    let text: String
    let onStop: () -> Void

    var body: some View {
        HStack {
            ProgressView()
            Text(verbatim: text)
            Spacer()
            Button(role: .destructive, action: onStop) {
                Text(verbatim: MeasurementText.stop)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("measurements.stop")
        }
    }
}

// MARK: - Sections

private struct MeasurementStateSection: View {
    let modelTitle: String?
    let blocker: MeasurementBlocker?
    @Environment(MeasurementRunner.self) private var runner
    @Environment(ThermalStateMonitor.self) private var thermal

    var body: some View {
        Section {
            if let modelTitle { Text(verbatim: modelTitle) }
            Label {
                Text(verbatim: ThermalIndicator.line(thermal.current))
            } icon: {
                ThermalStateIcon(level: thermal.current)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: ThermalIndicator.spokenLabel(thermal.current)))
            if let blocker {
                Label(MeasurementText.blocker(blocker), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("measurements.blocker")
            }
            if let notice = runner.notice {
                Text(verbatim: notice)
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("measurements.notice")
            }
        } footer: {
            Text(verbatim: MeasurementText.intro)
        }
    }
}

private struct MeasurementStorageSection: View {
    let choiceID: String?
    let isBlocked: Bool
    @Environment(MeasurementRunner.self) private var runner

    var body: some View {
        Section {
            if case .storage(let done, let total) = runner.ongoing {
                MeasurementProgressRow(text: "\(done + 1) / \(total)", onStop: runner.stop)
            } else {
                Button(action: runner.measureStorage) {
                    Text(verbatim: MeasurementText.measure)
                }
                .disabled(isBlocked || runner.isRunning)
                .accessibilityIdentifier("measurements.storage")
            }
            if let result = runner.results.storage { rows(result) }
            Button(action: runner.dropNow) {
                Text(verbatim: MeasurementText.dropNow)
            }
            .disabled(isBlocked || runner.isRunning)
            .accessibilityIdentifier("measurements.dropNow")
            if runner.ongoing == .droppingPages { ProgressView() }
            if let drop = runner.lastDrop, drop.choiceID == choiceID {
                MeasurementNote(text: MeasurementText.dropResult(before: drop.before, after: drop.after))
            }
        } header: {
            Text(verbatim: MeasurementText.storage)
        } footer: {
            Text(verbatim: MeasurementText.storageFooter)
        }
    }

    @ViewBuilder
    private func rows(_ result: StorageTestResult) -> some View {
        if let name = result.fileName { MeasurementNote(text: name) }
        let problem = result.problem
        if problem == nil || problem == .unchecked {
            ForEach(StorageTestPlan.ReadKind.allCases, id: \.self) { kind in
                LabeledContent {
                    Text(verbatim: MeasurementText.speed(kind, in: result)).monospacedDigit()
                } label: {
                    Text(verbatim: MeasurementText.kind(kind))
                }
            }
            if let gain = result.readAheadGain { MeasurementNote(text: MeasurementText.readAheadGain(gain)) }
        }
        if let problem { MeasurementNote(text: MeasurementText.problem(problem)) }
        MeasurementNote(text: MeasurementText.counter(result.countsMappedPages))
    }
}

private struct MeasurementComparisonSection: View {
    let setting: ExpertCacheSetting?
    let blocker: MeasurementBlocker?
    @Environment(MeasurementRunner.self) private var runner
    @State private var preparation = DropMethod.pageDrop
    @State private var isAskingToReplace = false

    private var session: ComparisonSession? { runner.results.comparison }
    private var isUnfinished: Bool { session.map { $0.ending == nil } ?? false }

    var body: some View {
        Section {
            if case .comparison(let position, let step) = runner.ongoing {
                MeasurementProgressRow(text: MeasurementText.progress(position: position, step: step),
                                       onStop: runner.stop)
            } else if isUnfinished {
                unfinishedRows
            } else {
                startRows
            }
            if let session { result(session) }
        } header: {
            Text(verbatim: MeasurementText.comparison)
        } footer: {
            Text(verbatim: MeasurementText.comparisonFooter)
        }
    }

    @ViewBuilder
    private var startRows: some View {
        Picker(selection: $preparation) {
            ForEach(DropMethod.allCases, id: \.self) { method in
                Text(verbatim: MeasurementText.preparation(method)).tag(method)
            }
        } label: {
            Text(verbatim: MeasurementText.preparation)
        }
        .disabled(runner.isRunning)
        Button {
            if session == nil { start() } else { isAskingToReplace = true }
        } label: {
            Text(verbatim: MeasurementText.start)
        }
        .disabled(blocker != nil || setting == nil || runner.isRunning)
        .accessibilityIdentifier("measurements.compare")
        .confirmationDialog(MeasurementText.replaceQuestion, isPresented: $isAskingToReplace,
                            titleVisibility: .visible) {
            Button(role: .destructive, action: start) { Text(verbatim: MeasurementText.start) }
        }
    }

    private func start() {
        guard let setting else { return }
        runner.compare(setting, preparation: preparation)
    }

    /// Between two loads, after the app closed or while the iPhone has to be restarted.
    @ViewBuilder
    private var unfinishedRows: some View {
        if runner.needsRestart {
            Text(verbatim: MeasurementText.restartNow)
        } else {
            let isRestart = session?.plan.preparation == .restart
            Button(action: runner.continueComparison) {
                Text(verbatim: isRestart ? MeasurementText.restarted : MeasurementText.goOn)
            }
            .disabled(runner.isRunning || runner.unfinishedModel == nil)
            .accessibilityIdentifier("measurements.continue")
        }
        Button(role: .destructive, action: runner.endUnfinishedComparison) {
            Text(verbatim: MeasurementText.stop)
        }
        .disabled(runner.isRunning)
    }

    @ViewBuilder
    private func result(_ session: ComparisonSession) -> some View {
        let differences = ReplyDifference.all(in: session)
        if session.ending != nil {
            Text(verbatim: MeasurementText.verdict(ComparisonVerdict(session), session: session))
                .fontWeight(.semibold)
                .accessibilityIdentifier("measurements.verdict")
            if let figures = ComparisonFigures(session) { MeasurementNote(text: MeasurementText.gain(figures)) }
            if let text = TextOutcome(session) { MeasurementNote(text: MeasurementText.text(text)) }
            if let first = differences.first { MeasurementNote(text: MeasurementText.difference(first)) }
        }
        if let seconds = session.countingArms.first(where: { !$0.isOn })?.load?.seconds {
            MeasurementNote(text: MeasurementText.loadRule(seconds: seconds))
        }
        ForEach(Array(session.arms.enumerated()), id: \.offset) { _, arm in
            MeasurementArmRow(
                arm: arm, preparation: session.plan.preparation,
                differences: arm.counts ? differences.filter { $0.load == arm.position + 1 } : [])
        }
    }
}

private struct MeasurementArmRow: View {
    let arm: ComparisonArm
    let preparation: DropMethod
    let differences: [ReplyDifference]

    var body: some View {
        DisclosureGroup {
            if let pages = MeasurementText.dropResult(arm, preparation: preparation) { MeasurementNote(text: pages) }
            ForEach(arm.replies, id: \.prompt) { reply in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: MeasurementText.prompt(reply.prompt)).font(.footnote.weight(.semibold))
                    if let perf = reply.perf {
                        MeasurementNote(text: ProbePerfText.mainLine(perf))
                        if let resources = ProbePerfText.resourcesLine(perf) { MeasurementNote(text: resources) }
                    }
                    if let difference = differences.first(where: { $0.prompt == reply.prompt }) {
                        MeasurementNote(text: MeasurementText.difference(difference))
                    }
                }
                .accessibilityElement(children: .combine)
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: MeasurementText.arm(arm))
                if let void = arm.void { MeasurementNote(text: MeasurementText.notCounted(void)) }
            }
        }
    }
}

private struct MeasurementMemorySection: View {
    @Environment(MeasurementRunner.self) private var runner
    @Environment(MemoryPressureController.self) private var memoryPressure
    @ObservedObject private var manager = ModelManager.shared
    @State private var isAsking = false

    var body: some View {
        Section {
            Button {
                isAsking = true
            } label: {
                Text(verbatim: MeasurementText.testWarning)
            }
            .disabled(!runner.canTestWarning)
            .accessibilityIdentifier("measurements.memoryWarning")
            .confirmationDialog(MeasurementText.warningConfirmation(reacts: memoryPressure.reactsToPressure),
                                isPresented: $isAsking, titleVisibility: .visible) {
                Button(role: .destructive, action: runner.testWarning) {
                    Text(verbatim: MeasurementText.testWarning)
                }
            }
            if !manager.hasInstancesInMemory, !runner.isRunning {
                MeasurementNote(text: MeasurementText.loadModelFirst)
            }
            if let entry = runner.results.memory { figures(entry) }
            if let entry = runner.results.comparison?.cacheMemoryEvent {
                Text(verbatim: MeasurementText.withCache)
                figures(entry)
            }
        } header: {
            Text(verbatim: MemoryPressureText.logTitle)
        }
    }

    @ViewBuilder
    private func figures(_ entry: MemoryEventEntry) -> some View {
        Text(verbatim: MemoryPressureText.headline(entry, launchID: BackgroundModelRelease.launchID))
        MeasurementNote(text: MeasurementText.wiredDrop(entry))
        ForEach(entry.samples, id: \.self) { sample in
            MeasurementNote(text: MemoryPressureText.figures(sample)).monospacedDigit()
        }
    }
}

private struct MeasurementTraceSection: View {
    let setting: ExpertCacheSetting?
    let blocker: MeasurementBlocker?
    let onShare: () -> Void
    @Environment(MeasurementRunner.self) private var runner

    var body: some View {
        Section {
            if case .trace(let step) = runner.ongoing {
                MeasurementProgressRow(text: MeasurementText.step(step), onStop: runner.stop)
            } else {
                Button {
                    if let setting { runner.recordTrace(setting) }
                } label: {
                    Text(verbatim: MeasurementText.record)
                }
                .disabled(blocker != nil || setting == nil || runner.isRunning)
                .accessibilityIdentifier("measurements.trace")
            }
            if let facts = runner.results.trace {
                MeasurementNote(text: MeasurementText.traceFacts(facts))
                Button(action: onShare) { Text(verbatim: MeasurementText.share) }
                    .disabled(runner.isRunning)
                Button(role: .destructive, action: runner.deleteTrace) { Text(verbatim: MeasurementText.delete) }
                    .disabled(runner.isRunning)
            }
        } header: {
            Text(verbatim: MeasurementText.trace)
        } footer: {
            Text(verbatim: MeasurementText.traceFooter)
        }
    }
}

private struct MeasurementBatterySection: View {
    @AppStorage(MeasurementPreferences.batteryFiguresKey) private var recordsFigures = false

    var body: some View {
        Section {
            Toggle(isOn: $recordsFigures) {
                Text(verbatim: MeasurementText.batteryFigures)
            }
            .accessibilityIdentifier("measurements.batteryFigures")
        } footer: {
            Text(verbatim: MeasurementText.batteryFiguresFooter)
        }
    }
}
