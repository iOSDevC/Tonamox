import Foundation
import Observation
import TerminalBridgeKit
import TonamoxCore
import TonamoxServer
import TonamoxUI
import UIKit

/// Runs the measurements of «Mediciones», one at a time. Order, proof and verdict are ``ComparisonSession``'s; this
/// only does what it asks for and tells it what happened.
@MainActor @Observable
final class MeasurementRunner {
    enum Activity: Equatable {
        case storage(done: Int, total: Int)
        case droppingPages
        case comparison(position: Int, step: MeasurementText.Step)
        case trace(MeasurementText.Step)
        case memoryWarning
    }

    struct DropFigures: Equatable {
        let before: Int?
        let after: Int?
        var choiceID: String?
    }

    /// Why the work in progress cannot be used.
    private struct Interruption: Error {
        let reason: ArmVoid
    }

    private static let rest: Duration = .seconds(600)
    private static let coolingLimit: Duration = .seconds(1_200)
    private static let dropRetry: Duration = .seconds(30)
    private static let dropAttempts = 10
    /// The warning with the cache on: the third load, so its samples fall in the rest that follows.
    private static let warningPosition = 2

    private(set) var ongoing: Activity?
    private(set) var results: MeasurementResults
    /// How the last work ended, when it left no result.
    private(set) var notice: String?
    private(set) var lastDrop: DropFigures?
    var isRunning: Bool { ongoing != nil }

    @ObservationIgnored private let chat: TerminalChatViewModel
    @ObservationIgnored private let webServer: WebServerController
    @ObservationIgnored private let capabilities: CapabilityRunner
    @ObservationIgnored private let thermal: ThermalStateMonitor
    @ObservationIgnored private let memoryPressure: MemoryPressureController
    @ObservationIgnored private let store = MeasurementStore()
    @ObservationIgnored private let launchID = BackgroundModelRelease.launchID
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var isSceneActive = true
    /// Everything saved could be read; until then nothing says what is on the phone.
    @ObservationIgnored private var hasReadResults = false

    // What is being timed now.
    @ObservationIgnored private var cancelWork: (() -> Void)?
    @ObservationIgnored private var firstProblem: ArmVoid?
    @ObservationIgnored private var reachedCritical = false
    @ObservationIgnored private var limits: ReplyTimeLimits?
    @ObservationIgnored private var timedEngine: TonamoxReplyEngine?
    @ObservationIgnored private var isTraceOverLimit = false

    init(chat: TerminalChatViewModel, webServer: WebServerController, capabilities: CapabilityRunner,
         thermal: ThermalStateMonitor, memoryPressure: MemoryPressureController) {
        self.chat = chat
        self.webServer = webServer
        self.capabilities = capabilities
        self.thermal = thermal
        self.memoryPressure = memoryPressure
        results = MeasurementResults()
        readResultsIfNeeded()
    }

    /// The app can be launched on a locked phone, whose files cannot be opened: call it again when it becomes active.
    func readResultsIfNeeded() {
        guard !hasReadResults, !isRunning else { return }
        hasReadResults = store.isReadable
        results = store.load()
        if var session = results.comparison, session.arms.last?.isOpen == true {
            session.recover(launchID: launchID, at: .now)
            results.comparison = session
            store.save(session)
        }
        refreshMemoryEvents()
    }

    // MARK: What can start

    var selectedModel: MeasuredModel? { MeasuredModel(chat.selectedChoice) }

    /// Why nothing can start with `model`; nil when it can. While something runs, only what holds its next step up.
    func blocker(_ model: MeasuredModel?, needsCache: Bool) -> MeasurementBlocker? {
        var present: Set<MeasurementBlocker> = []
        if !isRunning {
            if chat.isBusy || webServer.turnstile.isBusy { present.insert(.chatBusy) }
            if capabilities.isRunning || chat.isRunningCapabilityTests { present.insert(.batteryRunning) }
        }
        if ModelDownloadCenter.shared.isBusy || OnDemandDownloads.shared.isBusy { present.insert(.downloading) }
        if !webServer.canStart { present.insert(.webServer) }
        if !isSceneActive { present.insert(.notActive) }
        if model == nil { present.insert(.noLocalFile) }
        if needsCache, model?.takesExpertCache != true { present.insert(.noExpertCache) }
        if ProcessInfo.processInfo.isLowPowerModeEnabled { present.insert(.lowPower) }
        if Self.isCharging { present.insert(.charging) }
        if thermal.current != .nominal { present.insert(.tooHot) }
        return MeasurementState(present).blocker
    }

    /// A model in memory is all the critical warning needs.
    var canTestWarning: Bool {
        !isRunning && !chat.isRunningCapabilityTests && ModelManager.shared.hasInstancesInMemory
    }

    /// Without it iOS does not say whether the phone is charging.
    func watchBattery() {
        UIDevice.current.isBatteryMonitoringEnabled = true
    }

    private static var isCharging: Bool {
        switch UIDevice.current.batteryState {
        case .charging, .full: true
        case .unknown, .unplugged: false
        @unknown default: false
        }
    }

    private func start(_ model: MeasuredModel?, needsCache: Bool, first: Activity,
                       _ work: @escaping @MainActor (MeasurementRunner, MeasuredModel) async -> Void) {
        watchBattery()
        readResultsIfNeeded()
        guard !isRunning, blocker(model, needsCache: needsCache) == nil, let model, chat.beginCapabilityRun() else {
            return
        }
        notice = nil
        ongoing = first
        ScreenAwakeCoordinator.shared.setHeld(true, for: .measurement)
        job = Task {
            await work(self, model)
            ongoing = nil
            job = nil
            chat.endCapabilityRun()
            ScreenAwakeCoordinator.shared.setHeld(false, for: .measurement)
        }
    }

    func stop() {
        job?.cancel()
        cancelWork?()
    }

    // MARK: Interruptions

    /// llama.cpp pauses as soon as the app stops being active, so what was being timed is lost. A rest is not.
    func sceneChanged(isActive: Bool) {
        isSceneActive = isActive
        if isActive { readResultsIfNeeded() } else { interrupt(.leftApp) }
    }

    private func interrupt(_ why: ArmVoid) {
        firstProblem = firstProblem ?? why
        cancelWork?()
    }

    private func throwIfInterrupted() throws {
        if let firstProblem { throw Interruption(reason: firstProblem) }
        try Task.checkCancellation()
    }

    /// Forgets what happened before, then checks the phone every second until the returned task is cancelled.
    private func watchPhone(alsoChecking check: @escaping @MainActor () -> Void = {}) -> Task<Void, Never> {
        firstProblem = isSceneActive ? nil : .leftApp
        reachedCritical = false
        return Task { [weak self] in
            while !Task.isCancelled {
                self?.checkPhone()
                check()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func checkPhone() {
        thermal.refresh()
        switch thermal.current {
        case .critical:
            reachedCritical = true
            interrupt(.hot)
        case .serious: interrupt(.hot)
        case .nominal, .fair, nil: break
        }
        if ProcessInfo.processInfo.isLowPowerModeEnabled { interrupt(.lowPower) }
        if Self.isCharging { interrupt(.charging) }
        if timedEngine?.lastReplyLoad?.isFinished == true { limits?.loaded(at: .now) }
        if limits?.isTooSlow(at: .now) == true { interrupt(.tooSlow) }
    }

    // MARK: Model and pages

    /// In the turnstile, so no reply is still using the model.
    private func unload() async -> Bool {
        (try? await webServer.turnstile.run { await SharedModelCache(onProgress: nil).releaseAll() }) ?? false
    }

    /// After work that was stopped, whose cancelled task can neither wait for its turn nor for the memory.
    private func unloadAfterStop() async {
        let isFreed = await Task { await unload() }.value
        guard !isFreed else { return }
        notice = [notice, MemoryPressureText.notFreedYet].compactMap { $0 }.joined(separator: " ")
    }

    /// Tries again for a while: iOS keeps the pages the GPU used until llama.cpp lets go of them.
    private func dropPages(of model: MeasuredModel) async -> DropFigures {
        let before = await model.files.residentBytes()
        var after = before
        for attempt in 1...Self.dropAttempts {
            await model.files.drop()
            after = await model.files.residentBytes()
            guard !PageDropRule.isDropped(residentBytes: after, fileBytes: model.files.bytes),
                  attempt < Self.dropAttempts else { break }
            guard (try? await Task.sleep(for: Self.dropRetry)) != nil else { break }
        }
        return DropFigures(before: before, after: after)
    }

    /// For use before the battery or a reply of the chat.
    func dropNow() {
        start(selectedModel, needsCache: false, first: .droppingPages) { runner, model in
            guard await runner.unload() else {
                runner.notice = MeasurementText.notCounted(.alreadyLoaded)
                return
            }
            let before = await model.files.residentBytes()
            await model.files.drop()
            let after = await model.files.residentBytes()
            runner.lastDrop = DropFigures(before: before, after: after, choiceID: model.choice.id)
        }
    }

    // MARK: Storage

    func measureStorage() {
        guard let part = selectedModel?.files.largest else { return }
        let seed = UInt64.random(in: 0...UInt64(UInt32.max))
        guard let plan = StorageTestPlan(fileBytes: part.bytes, seed: seed) else {
            notice = MeasurementText.fileTooSmall
            return
        }
        start(selectedModel, needsCache: false, first: .storage(done: 0, total: plan.passes.count)) { runner, model in
            await runner.runStorage(plan, seed: seed, on: part, of: model)
        }
    }

    private func runStorage(_ plan: StorageTestPlan, seed: UInt64, on part: ModelFileParts.Part,
                            of model: MeasuredModel) async {
        let watch = watchPhone()
        defer { watch.cancel() }
        guard await unload() else {
            notice = MeasurementText.notCounted(.alreadyLoaded)
            return
        }
        var passes: [StoragePassResult] = []
        do {
            for pass in plan.passes {
                ongoing = .storage(done: passes.count, total: plan.passes.count)
                await model.files.drop()
                try await Task.sleep(for: .seconds(2))
                try throwIfInterrupted()
                guard let result = await read(pass, of: part) else {
                    try throwIfInterrupted()
                    notice = MeasurementText.readFailed
                    return
                }
                passes.append(result)
            }
            try throwIfInterrupted()
        } catch {
            notice = MeasurementText.notCounted((error as? Interruption)?.reason ?? .stopped)
            return
        }
        var environment = model.environment ?? InferenceEnvironment(engine: BackendKind.llamaCpp.rawValue)
        environment.fileName = part.url.lastPathComponent
        environment.appVersion = ExportDirectory.appVersion
        environment.appBuild = ExportDirectory.appBuild
        let result = StorageTestResult(date: .now, seed: seed, fileBytes: part.bytes, pageBytes: Int(getpagesize()),
                                       environment: environment, passes: passes)
        results.storage = result
        if !store.save(result) { notice = MeasurementText.notSaved }
    }

    private func read(_ pass: StorageTestPlan.Pass, of part: ModelFileParts.Part) async -> StoragePassResult? {
        let work = Task {
            await StorageReader.read(part.url, offsets: pass.offsets, pieceBytes: StorageTestPlan.pieceBytes,
                                     method: pass.kind.method, threads: pass.kind.threads)
        }
        cancelWork = { work.cancel() }
        defer { cancelWork = nil }
        return await work.value.map {
            StoragePassResult(round: pass.round, kind: pass.kind, bytes: $0.bytes, seconds: $0.seconds,
                              cpuSeconds: $0.cpuSeconds, pageInsCounted: $0.pageInsCounted,
                              residentBytesBefore: $0.residentBytesBefore, failedPieces: $0.failedPieces,
                              thermal: thermal.current)
        }
    }

    // MARK: Comparison

    /// Replaces the last result.
    func compare(_ setting: ExpertCacheSetting, preparation: DropMethod) {
        guard let model = selectedModel,
              let plan = ComparisonPlan(modelID: model.choice.id, modelTitle: model.choice.title, setting: setting,
                                        preparation: preparation) else { return }
        start(model, needsCache: true, first: .comparison(position: 0, step: .unloading)) { runner, model in
            runner.results.comparison = ComparisonSession(plan: plan, launchID: runner.launchID, createdAt: .now)
            await runner.runLoads(of: model)
        }
    }

    /// The model of a comparison another launch left unfinished; nil when there is none or its file is gone.
    var unfinishedModel: MeasuredModel? {
        guard let session = results.comparison, session.ending == nil else { return nil }
        return MeasuredModel(chat.catalog.selectable.first { $0.id == session.plan.modelID })
    }

    var needsRestart: Bool { results.comparison?.needsRestart(launchID: launchID) ?? false }

    func continueComparison() {
        guard !needsRestart else { return }
        start(unfinishedModel, needsCache: true, first: .comparison(position: 0, step: .unloading)) { runner, model in
            await runner.runLoads(of: model)
        }
    }

    func endUnfinishedComparison() {
        guard !isRunning else { return }
        update { $0.end(.stopped, at: .now) }
    }

    /// False when it could not be saved: no load may start without its journal.
    @discardableResult
    private func update(_ change: (inout ComparisonSession) -> Void) -> Bool {
        guard var session = results.comparison else { return false }
        change(&session)
        results.comparison = session
        return store.save(session)
    }

    private func show(_ position: Int, _ step: MeasurementText.Step) {
        let next = Activity.comparison(position: position, step: step)
        if ongoing != next { ongoing = next }
    }

    private func runLoads(of model: MeasuredModel) async {
        while !Task.isCancelled, case .prepare(let position, let isOn)? = results.comparison?.next {
            show(position, .unloading)
            _ = await unload()
            if needsRestart {
                update { _ in }
                return
            }
            guard await restPhone(position), await coolPhone(position, model: model) else { break }
            refreshMemoryEvents()
            await runLoad(position, isOn: isOn, of: model)
        }
        if Task.isCancelled { update { $0.end(.stopped, at: .now) } }
        guard results.comparison?.ending != .finished else { return }
        if case .comparison(let position, _)? = ongoing { show(position, .unloading) }
        await unloadAfterStop()
    }

    /// Rounded up, so the last minute does not read as 0.
    private static func minutes(_ left: Duration) -> Int {
        Int((left / .seconds(60)).rounded(.up))
    }

    /// False when the user stopped it.
    private func restPhone(_ position: Int) async -> Bool {
        let end = ContinuousClock.now + Self.rest
        while true {
            let left = end - .now
            guard left > .zero else { return true }
            show(position, .resting(minutes: Self.minutes(left)))
            guard (try? await Task.sleep(for: min(left, .seconds(1)))) != nil else { return false }
        }
    }

    /// Waits until nothing is in the way; only heat has a limit, because the rest is for the user to change.
    private func coolPhone(_ position: Int, model: MeasuredModel) async -> Bool {
        let limit = ContinuousClock.now + Self.coolingLimit
        while true {
            thermal.refresh()
            guard blocker(model, needsCache: true) != nil else { return true }
            show(position, .cooling)
            if thermal.current != .nominal, .now > limit {
                update { $0.end(.tooHot, at: .now) }
                return false
            }
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return false }
        }
    }

    private func runLoad(_ position: Int, isOn: Bool, of model: MeasuredModel) async {
        let dropsPages = results.comparison?.plan.preparation == .pageDrop
        var figures = DropFigures(before: await model.files.residentBytes(), after: nil)
        if dropsPages {
            show(position, .droppingPages)
            figures = await dropPages(of: model)
            // Emptying them can take minutes, and the phone may have changed meanwhile.
            guard await coolPhone(position, model: model) else { return }
        }
        guard !Task.isCancelled else { return }
        let watch = watchPhone()
        defer { watch.cancel() }
        let window = results.comparison.map { model.contextWindow(with: $0.plan.setting) }
        let isJournaled = update { session in
            if let window { session.fixContextWindow(window) }
            session.begin(launchID: launchID, at: .now)
            session.updateOpenArm {
                $0.residentBeforeDrop = figures.before
                $0.residentAfterDrop = figures.after
            }
        }
        guard isJournaled else {
            notice = MeasurementText.notSaved
            update { $0.end(.stopped, at: .now) }
            return
        }
        do {
            if dropsPages, !PageDropRule.isDropped(residentBytes: figures.after, fileBytes: model.files.bytes) {
                throw Interruption(reason: .pagesStayed)
            }
            let proof = try await timeReplies(position, isOn: isOn, of: model)
            update { $0.finishArm(proof, at: .now) }
        } catch let stop as Interruption {
            let reason = countMemoryEvents().reason(for: stop.reason)
            if reachedCritical {
                update { $0.end(.tooHot, at: .now) }
            } else {
                update { $0.voidArm(reason, at: .now) }
            }
        } catch {
            update { $0.end(.stopped, at: .now) }
        }
    }

    /// The four replies, then what the engine says it ran with; nil when it said nothing.
    private func timeReplies(_ position: Int, isOn: Bool, of model: MeasuredModel) async throws -> ArmEngineState? {
        guard let session = results.comparison else { return nil }
        let engine = model.engine(cache: isOn ? session.plan.setting : .off, contextWindow: session.contextWindow,
                                  turnstile: webServer.turnstile)
        for (index, prompt) in FixedPrompt.allCases.enumerated() {
            let step = MeasurementText.Step.replying(index + 1)
            show(position, index == 0 ? .loading : step)
            let reply = try await reply(from: engine, to: prompt) { [weak self] in self?.show(position, step) }
            if index == 0 {
                let load = try measuredLoad(of: engine)
                update { $0.updateOpenArm { $0.load = load } }
            }
            update { $0.record(reply, at: .now) }
            guard results.comparison?.ending == nil else { return nil }
            // A warning unloads the model after this reply, and the next one would time another load.
            if countMemoryEvents().madeTheAppReact { throw Interruption(reason: .memoryReaction) }
        }
        guard let report = engine.lastReplyRuntime else { return nil }
        if results.comparison?.environment == nil {
            update { $0.environment = model.environment?.applying(report) }
        }
        // The last load stays in memory: the warning without the cache needs one.
        if position < ComparisonSession.order.count - 1 {
            try await release(model, withWarning: position == Self.warningPosition)
        }
        try throwIfInterrupted()
        return ArmEngineState(report, use: ExpertCacheUse.last(for: model.weights))
    }

    private func measuredLoad(of engine: TonamoxReplyEngine) throws -> ModelLoadFigures {
        guard let load = engine.lastReplyLoad?.figures else { throw Interruption(reason: .alreadyLoaded) }
        return load
    }

    /// A warning is only run where it changes no setting of the user: with one stored, the app would turn it off.
    private func release(_ model: MeasuredModel, withWarning: Bool) async throws {
        if withWarning, memoryPressure.reactsToPressure,
           ExpertCachePreferences().setting(for: model.weights.id) == nil {
            let entry = await memoryPressure.runHandler(.critical)
            update { $0.cacheMemoryEvent = entry }
        }
        guard await unload() else { throw Interruption(reason: .noProof) }
    }

    /// Events iOS sent during the load in progress, counted in it.
    private func countMemoryEvents() -> LoadMemoryEvents {
        let arm = results.comparison?.arms.last
        let events = LoadMemoryEvents(MemoryEventLog.stored(in: .standard).entries, launchID: launchID,
                                      since: arm?.startedAt ?? .distantFuture)
        if let arm, arm.memoryEvents != events.entries.count {
            update { $0.updateOpenArm { $0.memoryEvents = events.entries.count } }
        }
        return events
    }

    /// One message on its own: no history and no system prompt, so a changed reply cannot change the next one.
    private func reply(from engine: TonamoxReplyEngine, to prompt: FixedPrompt,
                       onFirstWord: @escaping @MainActor () -> Void) async throws -> ComparisonReply {
        try throwIfInterrupted()
        let start = ProbeDeviceSample.current()
        thermal.beginAttempt(start: start.thermal)
        timedEngine = engine
        let turn = ReplyTurn(prompt: prompt.text, pastedOutputBytes: nil, systemPrompt: "")
        let work = Task { [weak self] in
            var text = ""
            let pieces = try await engine.reply(to: turn, progress: { _ in })
            self?.limits = ReplyTimeLimits(startedAt: .now)
            for try await piece in pieces {
                if text.isEmpty {
                    self?.limits?.firstWord(at: .now)
                    onFirstWord()
                }
                text += piece
            }
            return text
        }
        cancelWork = {
            work.cancel()
            engine.cancelLoad()
        }
        defer {
            cancelWork = nil
            limits = nil
            timedEngine = nil
        }
        let result = await withTaskCancellationHandler { await work.result } onCancel: { work.cancel() }
        let peak = thermal.endAttempt()
        try throwIfInterrupted()
        switch result {
        case .success(let text):
            let perf = ProbePerf(stats: engine.lastReplyStats, start: start, end: .current(), thermalPeak: peak,
                                 resources: engine.lastReplyResources)
            return ComparisonReply(prompt: prompt, text: text, perf: perf)
        case .failure(let stop as GenerationInterrupted):
            throw Interruption(reason: stop.reason.armVoid)
        case .failure(let error):
            if !(error is CancellationError) { notice = TerminalChatViewModel.describe(error) }
            throw Interruption(reason: .replyFailed)
        }
    }

    // MARK: Memory

    /// The handler a real critical warning runs. It stops and unloads only while the user lets the app react.
    func testWarning() {
        guard canTestWarning else { return }
        readResultsIfNeeded()
        notice = nil
        ongoing = .memoryWarning
        job = Task {
            let entry = await memoryPressure.runHandler(.critical)
            results.memory = entry
            store.save(entry)
            ongoing = nil
            job = nil
        }
    }

    /// Entries go on getting samples for 4 minutes after the release.
    func refreshMemoryEvents() {
        let entries = MemoryEventLog.stored(in: .standard).entries
        if let entry = entries.first(where: { $0.id == results.memory?.id }), entry != results.memory {
            results.memory = entry
            store.save(entry)
        }
        if let entry = entries.first(where: { $0.id == results.comparison?.cacheMemoryEvent?.id }),
           entry != results.comparison?.cacheMemoryEvent {
            update { $0.cacheMemoryEvent = entry }
        }
    }

    // MARK: Trace

    private static let traceFile = URL.cachesDirectory
        .appending(path: "tonamox-measurements/expert-trace.bin", directoryHint: .notDirectory)

    func recordTrace(_ setting: ExpertCacheSetting) {
        guard setting != .off else { return }
        start(selectedModel, needsCache: true, first: .trace(.unloading)) { runner, model in
            await runner.runTrace(setting, of: model)
        }
    }

    /// Nothing here is timed: the engine looks every expert up outside the GPU while it records.
    private func runTrace(_ setting: ExpertCacheSetting, of model: MeasuredModel) async {
        let file = Self.traceFile
        deleteTrace()
        isTraceOverLimit = false
        let watch = watchPhone { [weak self] in
            guard Self.size(of: file) > ExpertTraceRules.limitBytes else { return }
            self?.isTraceOverLimit = true
            self?.cancelWork?()
        }
        defer { watch.cancel() }
        do {
            guard await unload() else { throw Interruption(reason: .alreadyLoaded) }
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            ExpertCacheTrace.file = file
            defer { ExpertCacheTrace.file = nil }
            let sizes = try await recordReplies(setting, of: model, in: file)
            let head = try FileHandle(forReadingFrom: file).read(upToCount: 4) ?? Data()
            let facts = ExpertTraceFacts(date: .now, modelTitle: model.choice.title, setting: setting, sizes: sizes,
                                         head: head, wasStopped: isTraceOverLimit)
            results.trace = facts
            if !store.save(facts) { notice = MeasurementText.notSaved }
        } catch {
            if notice == nil {
                let reason = (error as? Interruption)?.reason ?? (Task.isCancelled ? .stopped : .replyFailed)
                notice = MeasurementText.notCounted(reason)
            }
            ongoing = .trace(.unloading)
            await unloadAfterStop()
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// The size of the file after each reply and, last, once the unload closed it.
    private func recordReplies(_ setting: ExpertCacheSetting, of model: MeasuredModel, in file: URL) async throws
        -> [Int] {
        let engine = model.engine(cache: setting, turnstile: webServer.turnstile)
        var sizes: [Int] = []
        for (index, prompt) in FixedPrompt.allCases.enumerated() where !isTraceOverLimit {
            let step = MeasurementText.Step.replying(index + 1)
            ongoing = .trace(index == 0 ? .loading : step)
            do {
                _ = try await reply(from: engine, to: prompt) { [weak self] in self?.ongoing = .trace(step) }
            } catch where !isTraceOverLimit {
                throw error
            } catch {
                break
            }
            sizes.append(Self.size(of: file))
        }
        ongoing = .trace(.unloading)
        guard await unload() else { throw Interruption(reason: .alreadyLoaded) }
        try throwIfInterrupted()
        return sizes + [Self.size(of: file)]
    }

    private static func size(of file: URL) -> Int {
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))
        return (attributes?[.size] as? NSNumber)?.intValue ?? 0
    }

    /// A copy, because the share sheet deletes what it shared.
    func traceExport() throws -> SharedExport? {
        guard let facts = results.trace else { return nil }
        let name = "tonamox-expertos-" + ExportText.slug(facts.modelTitle) + "-" + ExportText.timestamp(facts.date)
        let copy = try ExportDirectory.newFileURL(named: name + ".bin")
        try FileManager.default.copyItem(at: Self.traceFile, to: copy)
        return SharedExport(fileURL: copy)
    }

    func deleteTrace() {
        try? FileManager.default.removeItem(at: Self.traceFile)
        store.deleteTrace()
        results.trace = nil
    }

    // MARK: Results

    func deleteResults() {
        guard !isRunning else { return }
        deleteTrace()
        store.deleteAll()
        results = MeasurementResults()
        (notice, lastDrop) = (nil, nil)
    }
}

private extension BatteryModelLoad {
    /// The model is in memory, whoever loaded it.
    var isFinished: Bool { self != .unfinished }
}

private extension GenerationInterrupted.Trigger {
    var armVoid: ArmVoid {
        switch self {
        case .appBackgrounded: .leftApp
        case .deviceConditions: .hot
        case .memoryPressure: .memoryReaction
        }
    }
}

private extension StorageTestPlan.ReadKind {
    var method: StorageReadMethod {
        switch self {
        case .fault1, .fault4: .fault
        case .readAhead4: .readAhead
        case .uncached4, .uncached8: .uncached
        }
    }
}

extension ScreenAwakeReason {
    static let measurement = ScreenAwakeReason("measurement")
}

extension ExportFile {
    enum MeasurementFormat {
        case markdown, json
    }

    static func measurements(_ results: MeasurementResults, format: MeasurementFormat) -> ExportFile {
        ExportFile { date in
            let name = MeasurementExport.fileName(results, date: date)
            let version = [ExportDirectory.appVersion, ExportDirectory.appBuild.map { "(" + $0 + ")" }]
                .compactMap { $0 }.joined(separator: " ")
            switch format {
            case .markdown:
                let text = MeasurementExport.markdown(results, appVersion: version, exportedAt: date)
                return (name + ".md", Data(text.utf8))
            case .json:
                return (name + ".json", try MeasurementExport.json(results, appVersion: version, exportedAt: date))
            }
        }
    }
}
