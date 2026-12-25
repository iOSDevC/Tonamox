import Combine
import Foundation
import SwiftUI
import TerminalBridgeKit
import TonamoxAppleIntelligence
import TonamoxCore
import TonamoxServer
import TonamoxUI

/// One probe on the page. A reply that did not pass goes into the saved report, capped; a passing one never does.
struct ProbeRow: Identifiable, Equatable {
    enum RowPhase: Equatable {
        case queued
        case generating
        case finished(ProbeRunState)
    }

    let probe: CapabilityProbe
    var phase: RowPhase = .queued
    var reply = ""
    /// Load or turnstile text while nothing has arrived yet.
    var progress = ""
    var reason = ""
    var notes: [String] = []
    var seconds: Double?
    /// Cut once when the row finishes: `result` runs on every streamed chunk of later probes.
    var savedReply: SavedProbeReply?
    /// When the owner marked this row as valid; a fresh run or a retry starts without it.
    var validatedOn: Date?
    /// Claude's word on `savedReply`; a new attempt drops it.
    var secondOpinion: ClaudeJudgment?
    /// New for every attempt, so a judgment or note of an earlier attempt never lands on this one, even with the
    /// same answer.
    var attemptID = UUID()
    /// Left out of every run; whatever the row held stays, out of the report, until it is included again.
    var isExcluded = false
    /// Failed before the model answered (prompt did not fit, the engine refused it): never a Seguridad failure.
    var blockedBeforeReply = false
    /// What the attempt ran at; nil for an engine that sends none, where the report's applies.
    var temperature: Double?
    /// Kept from the saved report instead of being run again.
    var isReused = false
    /// How fast the engine answered; nil when it cannot say or the attempt never reached it.
    var perf: ProbePerf?
    /// The run session (``BatteryRun``) that produced the row; nil for a generated set's rows.
    var runID: String?
    /// Busy retries, background cuts and thermal pauses before the row's outcome.
    var attempts: ProbeAttempts?

    var id: String { probe.id }

    /// The first ``CalculationDiagnosis`` line of a finished calculation row; empty otherwise.
    var diagnosisSummary: String {
        guard case .finished = phase, !isExcluded else { return "" }
        return CalculationDiagnosis.make(result, comparable: true).lines.first ?? ""
    }

    /// What «Evaluar con Claude» keys this attempt's request by.
    var judgeKey: String { attemptID.uuidString + "." + probe.id }

    var stateLabel: String {
        if isExcluded { return CapabilityText.excluded }
        return switch phase {
        case .queued: CapabilityText.queued
        case .generating: CapabilityText.generating
        case .finished: CapabilityText.label(result)
        }
    }

    var stateSymbol: String {
        if isExcluded { return CapabilityText.excludedSymbol }
        return switch phase {
        case .queued: CapabilityText.queuedSymbol
        case .generating: CapabilityText.generatingSymbol
        case .finished: CapabilityText.symbol(result)
        }
    }

    var result: ProbeResult {
        guard case .finished(let state) = phase else {
            return ProbeResult(probeID: probe.id, state: .notRun, reason: "", seconds: nil)
        }
        return ProbeResult(probeID: probe.id, state: state, reason: reason, seconds: seconds, notes: notes,
                           savedReply: savedReply, blockedBeforeReply: blockedBeforeReply).validated(on: validatedOn)
            .judged(secondOpinion).produced(at: temperature).measured(perf).inRun(runID).attempted(attempts)
    }

    /// Takes a saved row as this row's outcome, marks and second opinion included.
    mutating func adopt(_ saved: ProbeResult) {
        phase = .finished(saved.state)
        reply = ""
        progress = ""
        reason = saved.reason
        notes = saved.notes ?? []
        seconds = saved.seconds
        savedReply = saved.savedReply
        validatedOn = saved.validatedByHand?.date
        secondOpinion = saved.secondOpinion
        blockedBeforeReply = saved.isBlockedBeforeReply
        temperature = saved.temperature
        perf = saved.perf
        runID = saved.runID
        attempts = saved.attempts
        isReused = true
    }

    /// Finished with an outcome, as opposed to cut off by a stop (`notRun`).
    var hasRun: Bool {
        if case .finished(let state) = phase { return state != .notRun }
        return false
    }

    mutating func finish(_ state: ProbeRunState) {
        phase = .finished(state)
        savedReply = state == .passed ? nil : SavedProbeReply(reply: reply)
        secondOpinion = nil
        blockedBeforeReply = false
    }
}

/// Runs the levels of the fixed battery against the chat's selected model, one probe at a time and one level after
/// another with the same engine. It holds only the engine
/// factory's inputs and the chat gate: replies never reach the bridge, the keyboard, the pasteboard, the web
/// server's clients or the chat transcript.
final class CapabilityRunner: ObservableObject {
    enum RunPhase: Equatable {
        case idle
        case running
        case finished
        case incomplete
        /// The engine failed before any probe finished.
        case loadFailed(String)
        /// The engine failed after at least one probe finished.
        case stopped(String)
        /// The app went to the background more often than one probe retries; the rows not reached are `notRun`.
        case stoppedInBackground
        /// A memory event ended the run. `isManual`: the app ran the handler itself.
        case stoppedForMemory(isManual: Bool)
    }

    enum StopCause: Equatable {
        case user
        case background
        case memory(isManual: Bool)
    }

    /// No delta within this time of the request: covers the load and the turnstile queue.
    static let firstDeltaLimit: Duration = .seconds(300)
    static let busyRetries = 3

    @Published private(set) var rows: [ProbeRow] = []
    /// Exclusions and execution order, kept in this app's own `UserDefaults.standard`.
    @Published private(set) var runPlan = CapabilityRunPlan.decode(
        UserDefaults.standard.data(forKey: CapabilityRunPlan.defaultsKey))
    static let judgeScope = "capabilities.live"

    /// Not-passed rows with a kept answer and no second opinion yet: what «Evaluar con Claude» sends.
    var judgeSubjects: [(key: String, subject: ClaudeJudgeSubject)] {
        guard !isRunning, generatedSetID == nil else { return [] }
        return executionOrder(Array(rows.indices)).compactMap { index in
            let row = rows[index]
            guard row.secondOpinion == nil, let subject = ClaudeJudgeSubject(probe: row.probe, result: row.result)
            else { return nil }
            return (row.judgeKey, subject)
        }
    }

    /// Kept only while the row still holds the attempt and answer that were judged; while the run is the saved one,
    /// the saved copy follows, like a mark.
    func recordSecondOpinion(_ judgment: ClaudeJudgment, key: String, judgedAnswer: String) {
        guard let index = rows.firstIndex(where: { $0.judgeKey == key }),
              rows[index].savedReply?.answer == judgedAnswer, rows[index].result.canBeValidatedByHand
        else { return }
        let probeID = rows[index].id
        rows[index].secondOpinion = judgment
        guard let savedRun, archive.report(modelKey: savedRun.modelKey, level: savedRun.level)?.date == savedRun.date
        else { return }
        archive.setSecondOpinion(judgment, probeID: probeID, modelKey: savedRun.modelKey, level: savedRun.level,
                                 savedOn: savedRun.date)
    }

    /// The level the rows belong to.
    @Published private(set) var level = CapabilityLevel.terminal
    /// The levels of the run on screen, in order; more than one only for "Todos".
    @Published private(set) var runLevels: [CapabilityLevel] = []
    @Published private(set) var levelPosition = 0
    @Published private(set) var phase: RunPhase = .idle
    /// The model the current rows belong to.
    @Published private(set) var runTitle: String?
    @Published private(set) var minutesLeft: Int?
    let archive = CapabilityResultStore()
    let generatedSets = GeneratedTestStore()
    /// Set while the rows are a generated set's: its results go to `generatedSets`, never to `archive`.
    @Published private(set) var generatedSetID: UUID?
    /// The archive entry this level's report was saved as; while it stands, marks follow it both ways.
    private var savedRun: (modelKey: String, level: CapabilityLevel, date: Date)?
    private var marksFromArchive: AnyCancellable?

    private let turnstile: GenerationTurnstile
    private let chat: TerminalChatViewModel
    private var work: Task<Void, Never>?
    private var activeEngine: (any ReplyEngine)?
    private var runChoice: ModelChoice?
    /// The chat's per-model choice, resolved when a run starts; retries and the saved report use the same one.
    private var runReasoning = BatteryReasoning(capability: .unknown, choice: .modelDefault, globalThinkingOff: false,
                                                level: .medium, engine: nil)
    private var runLength = ReplyLength.short
    /// The slider's value when the run started; the report keeps it as the run's temperature.
    private var reportTemperature = TemperatureText.batteryDefault
    /// `reportTemperature`, or nil when the engine sends no temperature.
    private var runTemperature: Double? = TemperatureText.batteryDefault
    /// What new attempts are recorded at: the run's, or the one «Repetir fallidas» used.
    private var attemptTemperature: Double?
    /// False for «Repetir todas»: later levels of the run ignore saved rows too.
    private var runReusesSaved = true
    /// Called after a run on an on-disk model, which may have replaced the web server's copy; set by the app.
    var onDiskModelUsed: (@MainActor () -> Void)?
    /// Records each attempt's worst thermal level and pauses the run at critical; set by the app.
    var thermal: ThermalStateMonitor?
    /// Set while a critical thermal state or the background holds the run; the phase stays `.running` so a stop
    /// still works.
    @Published private(set) var pauseGate = BatteryPauseGate()
    /// The probe running again after the background cut it off; cleared once it settles.
    @Published private(set) var backgroundRetry: InterruptedProbe?
    /// A reply still streaming this many seconds after its first delta is cut off; set with the run's budgets.
    private var replySeconds = ReplyLength.probeTimeLimit(answerTokens: ReplyLength.short.tokens,
                                                          reasoningTokens: ReasoningSetting.medium.budget)
    private var pendingStop: StopCause?
    /// A memory event ends the run once the probe in progress has its grade.
    private var stopAfterProbe: StopCause?
    /// Why the next levels of the run were not started after one that ended; nil when none was left out.
    @Published private(set) var skippedLevelsCause: StopCause?
    /// Active time only: spans while the app is inactive or in the background count toward no limit.
    private var attemptClock: ProbeActiveClock?
    /// `attemptClock`'s reading at the first delta.
    private var firstDeltaAt: Duration?
    private var isSceneActive = true
    /// From `.background` until `.active`; `.inactive` alone (a call) lets the run go on.
    private var isInBackground = false
    private var attemptTimedOut = false
    private var attemptSkipped = false
    /// The watchdog cut the attempt off for the thermal pause: it is discarded, never graded.
    private var attemptPaused = false
    /// The app went to the background during the attempt: it is discarded and the probe runs again on return.
    private var attemptBackgrounded = false
    /// The consumer returned (reply, error or cancel); the watchdog no longer pauses this attempt.
    private var attemptStreamEnded = false
    @Published private var currentAttempt: Task<Void, Error>?
    /// A cut-off producer keeps the turnstile until its decode stops, so the next probe's wait is ours.
    private var previousAttemptCutOff = false
    /// Seconds used for the estimate: from the first delta for the run's first probe, which includes the load.
    private var lastEstimateSample: Double?
    /// The run session new rows are stamped with; nil between runs and for a generated set.
    private var openRun: BatteryRun?
    /// Closed sessions of this level and the saved sessions reused rows point at; the report keeps the referenced ones.
    private var levelRuns: [BatteryRun] = []

    init(turnstile: GenerationTurnstile, chat: TerminalChatViewModel) {
        self.turnstile = turnstile
        self.chat = chat
        // The first draw of each sampled level, and a top-up after a stale or hand-edited stored sample.
        var plan = runPlan
        var generator = SystemRandomNumberGenerator()
        plan.reconcileSamples(using: &generator)
        store(plan)
        rows = freshRows(for: level)
        // A mark made or undone on the saved page has to show on this run's rows and summary too.
        marksFromArchive = archive.$reports.sink { [weak self] reports in
            self?.adoptMarks(from: reports)
        }
    }

    var isRunning: Bool { phase == .running }

    /// The rows as a report; unfinished rows are `notRun`. Nil for a generated set, which is reported apart.
    var currentReport: CapabilityReport? {
        guard let runChoice, phase != .idle, generatedSetID == nil else { return nil }
        return makeReport(for: runChoice)
    }

    /// Why Empezar is disabled right now; nil when a run can start.
    var startBlocker: String? {
        guard let choice = chat.selectedChoice else { return CapabilityText.noModel }
        if case .remote = choice.kind { return CapabilityText.remoteExcluded }
        if chat.isBusy { return CapabilityText.chatBusy }
        return nil
    }

    /// ``startBlocker``, or the note that every probe of `levels` is excluded.
    func startBlocker(for levels: [CapabilityLevel]) -> String? {
        if let startBlocker { return startBlocker }
        return levels.allSatisfy(runPlan.excludesEverything(in:)) ? CapabilityText.everythingExcluded : nil
    }

    /// False for presets that send no temperature: the slider changes nothing for them.
    var selectedHonoursTemperature: Bool { Self.honoursTemperature(chat.selectedChoice) }

    /// How many probes of `levels` a run at `temperature` keeps from the saved reports and how many it runs; nil
    /// when no run can start or the model's runs are never saved (Echo).
    func reuseCounts(levels: [CapabilityLevel], temperature: Double) -> (reused: Int, toRun: Int)? {
        guard startBlocker(for: levels) == nil, let choice = chat.selectedChoice,
              CapabilityResultStore.modelKey(for: choice) != nil else { return nil }
        // A view body asks this: the capability the chat already found, never a probe.
        let capability = ReasoningControls.cachedCapability(for: choice) ?? chat.reasoningCapability
        let reasoning = ReasoningControls.battery(for: choice, level: ReplyEngines.reasoningSetting,
                                                  capability: capability)
        let settings = runSettings(for: choice, temperature: temperature, reasoning: reasoning,
                                   length: ReplyEngines.replyLength)
        let plans = levels.map { reusePlan(for: $0, choice: choice, settings: settings, reusingSaved: true) }
        return (plans.map(\.reused.count).reduce(0, +), plans.map(\.toRun.count).reduce(0, +))
    }

    /// The start sheet's reasoning line for the selected model; nil when a run would send no reasoning control.
    var reasoningStartLine: String? {
        guard let choice = chat.selectedChoice else { return nil }
        let capability = ReasoningControls.cachedCapability(for: choice) ?? chat.reasoningCapability
        return ReasoningControls.battery(for: choice, level: ReplyEngines.reasoningSetting, capability: capability)
            .startLine
    }

    private static func honoursTemperature(_ choice: ModelChoice?) -> Bool {
        guard case .remote(.preset(let id)) = choice?.kind else { return true }
        return ProviderPreset.preset(id).honoursTemperature
    }

    private func runSettings(for choice: ModelChoice, temperature: Double, reasoning: BatteryReasoning,
                             length: ReplyLength) -> CapabilityRunSettings {
        CapabilityRunSettings(
            temperature: Self.honoursTemperature(choice) ? Self.batteryTemperature(temperature) : nil,
            reasoning: reasoning.labelText, legacyReasoningDefaults: reasoning.legacyDefaults,
            answerLength: length.tokens,
            environmentFingerprint: InferenceEnvironmentMapping.environment(for: choice)?.fingerprint)
    }

    private static func batteryTemperature(_ value: Double) -> Double {
        CapabilityReport.roundedTemperature(TemperatureText.snapped(value))
    }

    /// The included probes of `level` in run order, against the model's saved report of that level.
    private func reusePlan(for level: CapabilityLevel, choice: ModelChoice, settings: CapabilityRunSettings,
                           reusingSaved: Bool) -> CapabilityReusePlan {
        let saved = CapabilityResultStore.modelKey(for: choice).flatMap { archive.report(modelKey: $0, level: level) }
        return CapabilityReusePlan(probeIDs: runPlan.executionOrder(of: level).map(\.id), level: level,
                                   saved: saved, settings: settings, reusingSaved: reusingSaved)
    }

    /// Saved rows the run keeps go into `rows`; returns the indices still to run, in execution order.
    private func adoptSavedRows(choice: ModelChoice) -> [Int] {
        let settings = CapabilityRunSettings(
            temperature: runTemperature, reasoning: runReasoning.labelText,
            legacyReasoningDefaults: runReasoning.legacyDefaults, answerLength: runLength.tokens,
            environmentFingerprint: InferenceEnvironmentMapping.environment(for: choice)?.fingerprint)
        let plan = reusePlan(for: level, choice: choice, settings: settings, reusingSaved: runReusesSaved)
        for index in rows.indices {
            if let saved = plan.reused[rows[index].id] { rows[index].adopt(saved) }
        }
        let savedRuns = CapabilityResultStore.modelKey(for: choice)
            .flatMap { archive.report(modelKey: $0, level: level) }?.runs ?? []
        let known = Set(levelRuns.map(\.id))
        levelRuns += savedRuns.filter { !known.contains($0.id) }
        let toRun = Set(plan.toRun)
        return executionOrder(rows.indices.filter { toRun.contains(rows[$0].id) })
    }

    /// An engine at `temperature` (nil: the default, for presets that send none). Another value is
    /// another cached instance of a local model, which the engine asks for inside the turnstile: a GGUF stays loaded, an
    /// MLX model loads again.
    private func makeEngine(for choice: ModelChoice, temperature: Double?) throws -> any ReplyEngine {
        let value = temperature.map(Float.init) ?? ReplyEngines.defaultTemperature
        return try ReplyEngines.make(for: choice, turnstile: turnstile, resolved: runReasoning.resolved,
                                     length: runLength, temperature: value)
    }

    /// Only for a busy-server row of the run on screen, while the chat still has that model selected.
    func canRetry(_ row: ProbeRow) -> Bool {
        guard row.phase == .finished(.error), !row.isExcluded else { return false }
        return canContinue(repeating: [row.id])
    }

    /// The model of the run on screen with its settings of now, which the engine loads it with; nil when a run cannot
    /// go on with it.
    private var continuedChoice: ModelChoice? {
        guard !isRunning, generatedSetID == nil, startBlocker == nil, let choice = chat.selectedChoice,
              choice.id == runChoice?.id else { return nil }
        return choice
    }

    /// False also when a setting that counts as another environment (the expert cache) changed since the rows that
    /// would stay ran: one report never mixes both.
    private func canContinue(repeating probeIDs: Set<String>) -> Bool {
        guard let choice = continuedChoice else { return false }
        return makeReport(for: choice).canContinue(
            in: InferenceEnvironmentMapping.environment(for: choice)?.fingerprint, repeating: probeIDs)
    }

    private func canContinue(repeating indices: [Int]) -> Bool {
        !indices.isEmpty && canContinue(repeating: Set(indices.map { rows[$0].id }))
    }

    /// A changed setting is what keeps the pending or the failed probes of the run on screen from running.
    var settingsBlockContinuing: Bool {
        guard continuedChoice != nil else { return false }
        let repeatable = [pendingIndices, runHonoursTemperature ? failedIndices : []]
        return repeatable.contains { !$0.isEmpty && !canContinue(repeating: $0) }
    }

    /// Drops the rows of another model's run so the page never shows them under the selected model's title.
    func selectionChanged() {
        guard !isRunning, let runChoice, runChoice.id != chat.selectedChoiceID else { return }
        generatedSetID = nil
        self.runChoice = nil
        runTitle = nil
        rows = freshRows(for: level)
        clearRuns()
        runLevels = []
        levelPosition = 0
        phase = .idle
        minutesLeft = nil
        savedRun = nil
        ClaudeJudgeService.shared.clearNotes(scope: Self.judgeScope)
    }

    /// Before any run, the rows show the first level the picker would run.
    func preview(_ levels: [CapabilityLevel]) {
        guard phase == .idle, let first = levels.first, first != level else { return }
        level = first
        rows = freshRows(for: first)
        clearRuns()
        ClaudeJudgeService.shared.clearNotes(scope: Self.judgeScope)
    }

    /// "Nivel 2 de 3" while "Todos" runs; nil for a single level.
    var levelProgress: String? {
        guard runLevels.count > 1 else { return nil }
        return CapabilityText.levelProgress(current: levelPosition + 1, total: runLevels.count)
    }

    /// Marks or unmarks a finished, not-passed row. While its report is the saved one, the saved copy follows.
    func setValidation(_ validated: Bool, probeID: String) {
        guard let index = rows.firstIndex(where: { $0.id == probeID }), rows[index].result.canBeValidatedByHand
        else { return }
        rows[index].validatedOn = validated ? .now : nil
        guard let savedRun, archive.report(modelKey: savedRun.modelKey, level: savedRun.level)?.date == savedRun.date
        else { return }
        archive.setValidation(validated, probeID: probeID, modelKey: savedRun.modelKey, level: savedRun.level)
    }

    private func adoptMarks(from reports: [String: CapabilityReportArchive.Levels]) {
        guard let savedRun,
              let marks = CapabilityReportArchive.marks(modelKey: savedRun.modelKey, level: savedRun.level,
                                                        savedOn: savedRun.date, in: reports),
              let opinions = CapabilityReportArchive.secondOpinions(
                modelKey: savedRun.modelKey, level: savedRun.level, savedOn: savedRun.date, in: reports)
        else { return }
        let updated = rows.map { row in
            // The saved copy leaves excluded rows out, so it cannot carry their marks: keep them for an include.
            guard !row.isExcluded else { return row }
            var copy = row
            copy.validatedOn = marks[row.id]
            copy.secondOpinion = opinions[row.id]
            return copy
        }
        if updated != rows { rows = updated }
    }

    // MARK: Running

    /// Runs `levels` in order at `temperature`. Probes whose saved row matches the run's settings keep it unless
    /// `reusingSaved` is false («Repetir todas»); levels with nothing left to run are skipped, and with none left
    /// nothing starts. A level that ends savable is saved and the next one starts with fresh rows; busy-server rows,
    /// a stop or an error end the sequence on that level.
    func start(levels requested: [CapabilityLevel], temperature: Double, reusingSaved: Bool = true) {
        // A level with every probe excluded has nothing to run or save; «Todos» goes on without it.
        let included = requested.filter { !runPlan.excludesEverything(in: $0) }
        guard !isRunning, startBlocker == nil, let choice = chat.selectedChoice else { return }
        let reasoning = ReasoningControls.battery(for: choice, level: ReplyEngines.reasoningSetting)
        let length = ReplyEngines.replyLength
        let settings = runSettings(for: choice, temperature: temperature, reasoning: reasoning, length: length)
        let levels = included.filter {
            !reusePlan(for: $0, choice: choice, settings: settings, reusingSaved: reusingSaved).isEmpty
        }
        guard let first = levels.first else { return }
        let engine: any ReplyEngine
        runReasoning = reasoning
        runLength = length
        reportTemperature = Self.batteryTemperature(temperature)
        runTemperature = settings.temperature
        runReusesSaved = reusingSaved
        replySeconds = ReplyLength.probeTimeLimit(answerTokens: runLength.tokens,
                                                  reasoningTokens: runReasoning.extraTokens)
        do {
            engine = try makeEngine(for: choice, temperature: runTemperature)
        } catch {
            runChoice = choice
            runTitle = choice.title
            setLevels(levels, current: first)
            savedRun = nil
            phase = .loadFailed(TerminalChatViewModel.describe(error))
            return
        }
        guard chat.beginCapabilityRun() else { return }
        runChoice = choice
        runTitle = choice.title
        setLevels(levels, current: first)
        minutesLeft = nil
        launch(engine: engine, indices: adoptSavedRows(choice: choice), continuesToNextLevel: true,
               temperature: runTemperature)
    }

    private func setLevels(_ levels: [CapabilityLevel], current: CapabilityLevel) {
        generatedSetID = nil
        runLevels = levels
        levelPosition = 0
        level = current
        rows = freshRows(for: current)
        clearRuns()
    }

    func retry(_ probeID: String) {
        guard let index = rows.firstIndex(where: { $0.id == probeID }), canRetry(rows[index]),
              let choice = continuedChoice else { return }
        guard let engine = try? makeEngine(for: choice, temperature: runTemperature), chat.beginCapabilityRun()
        else { return }
        resetRow(at: index)
        // The owner starts the next level separately after the retries, so «Nivel 1 de 3» no longer applies.
        runLevels = [level]
        levelPosition = 0
        runChoice = choice
        launch(engine: engine, indices: [index], continuesToNextLevel: false, temperature: runTemperature)
    }

    /// Graded rows that did not pass, plus timeouts, in execution order: what «Repetir fallidas» runs again.
    var failedIndices: [Int] {
        executionOrder(rows.indices.filter {
            [.finished(.failed), .finished(.unrecognised), .finished(.timedOut)].contains(rows[$0].phase)
        })
    }

    /// Off for presets that send no temperature (Gemini, MiniMax): the retry would change nothing.
    var canRetryFailed: Bool {
        runHonoursTemperature && canContinue(repeating: failedIndices)
    }

    private var runHonoursTemperature: Bool { Self.honoursTemperature(runChoice) }

    /// Repeats the failed probes at `temperature`; each repeated row records it, the report keeps the run's own.
    func retryFailed(temperature: Double) {
        guard canRetryFailed, let choice = continuedChoice else { return }
        let value = Self.batteryTemperature(temperature)
        guard let engine = try? makeEngine(for: choice, temperature: value), chat.beginCapabilityRun() else { return }
        let indices = failedIndices
        for index in indices { resetRow(at: index) }
        runLevels = [level]
        levelPosition = 0
        runChoice = choice
        launch(engine: engine, indices: indices, continuesToNextLevel: false, temperature: value)
    }

    /// Rows that never got an outcome (not run, error). Timed-out rows stay out: re-running the slow probe first
    /// would stall the rest again; «Repetir fallidas» covers them.
    var pendingIndices: [Int] {
        executionOrder(rows.indices.filter { [.finished(.notRun), .finished(.error)].contains(rows[$0].phase) })
    }

    var canSkipCurrentProbe: Bool { isRunning && currentAttempt != nil }

    /// «Reanudar»: the interrupted probe runs again from its start once the state is below critical.
    func resumeAfterThermalPause() {
        // Keeps the banner's reading in step with the fresh one the gate decides on.
        thermal?.refresh()
        _ = pauseGate.resume(thermal: thermal?.current)
    }

    /// Cuts the probe in progress the way the time limit does, and the run goes on with the next one.
    func skipCurrentProbe() {
        guard let currentAttempt else { return }
        attemptSkipped = true
        attemptTimedOut = true
        activeEngine?.cancelLoad()
        currentAttempt.cancel()
    }

    var canRunPending: Bool {
        canContinue(repeating: pendingIndices)
    }

    /// Runs only the ungraded probes of the current level, keeping the graded ones, so the level can still be saved.
    func runPending() {
        guard canRunPending, let choice = continuedChoice else { return }
        guard let engine = try? makeEngine(for: choice, temperature: runTemperature), chat.beginCapabilityRun()
        else { return }
        let indices = pendingIndices
        for index in indices { resetRow(at: index) }
        runLevels = [level]
        levelPosition = 0
        runChoice = choice
        launch(engine: engine, indices: indices, continuesToNextLevel: false, temperature: runTemperature)
    }

    /// Unfinished probes become `notRun` and nothing is saved. Leaving the page does not call this.
    func cancel(_ cause: StopCause) {
        guard isRunning else { return }
        pendingStop = cause
        activeEngine?.cancelLoad()
        work?.cancel()
    }

    /// A memory event. A run on an engine that is not on disk goes on.
    func interruptForMemory(level: MemoryEventLevel, cacheWasOn: Bool, isManual: Bool) {
        guard isUsingModelOnDisk, pendingStop == nil else { return }
        switch BatteryMemoryStop.decision(level: level, cacheWasOn: cacheWasOn, isPaused: pauseGate.isPaused,
                                          isWaiting: activeEngine?.isWaitingForTurn ?? false) {
        case .stopNow: cancel(.memory(isManual: isManual))
        case .stopAfterProbe: stopAfterProbe = .memory(isManual: isManual)
        case .goOn: break
        }
    }

    var isUsingModelOnDisk: Bool { isRunning && runChoice?.holdsModelMemory == true }

    private func launch(engine: any ReplyEngine, indices: [Int], continuesToNextLevel: Bool, temperature: Double?) {
        attemptTemperature = temperature
        pauseGate.clear()
        phase = .running
        savedRun = nil
        ClaudeJudgeService.shared.clearNotes(scope: Self.judgeScope)
        pendingStop = nil
        stopAfterProbe = nil
        skippedLevelsCause = nil
        previousAttemptCutOff = false
        activeEngine = engine
        openSession()
        // Auto-Lock would background the app mid-probe; each cut costs a background retry.
        ScreenAwakeCoordinator.shared.setHeld(true, for: .capabilityTests)
        work = Task {
            await self.run(indices, engine: engine, continuesToNextLevel: continuesToNextLevel)
        }
    }

    private func run(_ indices: [Int], engine: any ReplyEngine, continuesToNextLevel: Bool) async {
        defer {
            if case .onDisk = runChoice?.kind { onDiskModelUsed?() }
            chat.endCapabilityRun()
            activeEngine = nil
            work = nil
            ScreenAwakeCoordinator.shared.setHeld(false, for: .capabilityTests)
        }
        var pending = indices
        while true {
            let failure = await runRows(pending, engine: engine)
            finish(failure: failure)
            guard continuesToNextLevel, let next = nextLevel() else { return }
            pending = advance(to: next)
        }
    }

    /// The level after the current one, only when the current one ended savable and nobody stopped the run.
    private func nextLevel() -> CapabilityLevel? {
        guard phase == .finished, levelPosition + 1 < runLevels.count else { return nil }
        if case .memory? = pendingStop ?? stopAfterProbe { skippedLevelsCause = pendingStop ?? stopAfterProbe }
        guard pendingStop == nil, stopAfterProbe == nil, !Task.isCancelled, let runChoice,
              makeReport(for: runChoice).isSavable else { return nil }
        return runLevels[levelPosition + 1]
    }

    /// Fresh rows for `next`; returns their indices.
    private func advance(to next: CapabilityLevel) -> [Int] {
        levelPosition += 1
        level = next
        rows = freshRows(for: next)
        clearRuns()
        openSession()
        savedRun = nil
        minutesLeft = nil
        phase = .running
        guard let runChoice else { return executionOrder(Array(rows.indices)) }
        return adoptSavedRows(choice: runChoice)
    }

    /// Nil when the rows ran or were stopped; the reason when the engine failed.
    private func runRows(_ indices: [Int], engine: any ReplyEngine) async -> String? {
        var failure: String?
        var elapsed: [Double] = []
        var repeated = RepeatedProbeErrors()
        for (position, index) in indices.enumerated() {
            if Task.isCancelled || stopAfterProbe != nil { break }
            let outcome = await runProbe(at: index, engine: engine)
            if case .stop(let reason) = outcome {
                failure = reason
                break
            }
            if case .cancelled = outcome { break }
            if repeated.record(outcome.unclassifiedDescription) {
                failure = outcome.unclassifiedDescription
                break
            }
            if let sample = lastEstimateSample { elapsed.append(sample) }
            updateEstimate(elapsed: elapsed, remaining: indices.count - position - 1)
            announce(index)
        }
        return failure
    }

    private func finish(failure: String?) {
        minutesLeft = nil
        pauseGate.clear()
        backgroundRetry = nil
        for index in rows.indices where !Self.isFinished(rows[index]) {
            rows[index].phase = .finished(.notRun)
            rows[index].progress = ""
        }
        if let generatedSetID {
            finishGenerated(generatedSetID, failure: failure)
            return
        }
        if let failure {
            let anyFinished = rows.contains(where: \.hasRun)
            closeSession(.stopped)
            phase = anyFinished ? .stopped(failure) : .loadFailed(failure)
            return
        }
        guard let runChoice, makeReport(for: runChoice).isComplete else {
            let ending = unfinishedEnding
            closeSession(ending.run)
            phase = ending.phase
            return
        }
        // Closed before the report is built: a saved report is later compared with a rebuilt one.
        closeSession(.finished)
        phase = .finished
        // Echo has no key: its runs are never saved. The archive also refuses runs with busy-server rows.
        if let key = CapabilityResultStore.modelKey(for: runChoice) {
            let report = makeReport(for: runChoice)
            archive.save(report)
            if archive.report(modelKey: key, level: level) == report { savedRun = (key, level, report.date) }
        }
    }

    /// How a run that left probes without an outcome ended.
    private var unfinishedEnding: (phase: RunPhase, run: BatteryRunEnding) {
        switch pendingStop ?? stopAfterProbe {
        case .background: (.stoppedInBackground, .stoppedInBackground)
        case .memory(let isManual): (.stoppedForMemory(isManual: isManual), .stoppedForMemory)
        case .user, nil: (.incomplete, .incomplete)
        }
    }

    private enum AttemptOutcome {
        case done
        /// Nil for the shared turnstile's busy server; else the engine's words.
        case serverBusy(String?)
        case cancelled
        case stop(String)
        /// The row finished as `error` with an error no rule classifies; ``runRows`` watches for it repeating.
        case unclassifiedError(String)
        /// Cut off by the thermal pause; the row is reset and ``runProbe`` runs it again after the resume.
        case pausedForThermal
        /// Cut off by the background; the row is reset and ``runProbe`` runs it again once the app is active.
        case cutByBackground

        var unclassifiedDescription: String? {
            if case .unclassifiedError(let description) = self { return description }
            return nil
        }
    }

    /// Retries the same index after a busy server, a thermal pause or a background cut.
    private func runProbe(at index: Int, engine: any ReplyEngine) async -> AttemptOutcome {
        var busyReason: String?
        var busyAttempts = 0
        var backgroundCuts = 0
        var counted = ProbeAttempts()
        defer {
            backgroundRetry = nil
            if rows.indices.contains(index) { rows[index].attempts = counted.isEmpty ? nil : counted }
        }
        while busyAttempts <= Self.busyRetries {
            if stopAfterProbe != nil { return .cancelled }
            if pauseForThermal(at: index, wasStarted: false) {
                countInterruption(Self.thermalPause, into: &counted)
                guard await waitWhilePaused() else { return .cancelled }
            }
            // While in the background the SDK refuses every generation at once, which would use up the retries.
            if isInBackground || BackgroundLifecycle.shared.isPaused, pauseForBackground(at: index, wasStarted: false) {
                guard await waitWhilePaused() else { return .cancelled }
            }
            let outcome = await attemptProbe(at: index, engine: engine)
            switch outcome {
            case .pausedForThermal:
                // Not an attempt: the busy-retry budget stays as it was.
                countInterruption(Self.thermalPause, into: &counted)
                guard await waitWhilePaused() else { return .cancelled }
            case .cutByBackground:
                backgroundCuts += 1
                countInterruption(Self.backgroundCut, into: &counted)
                guard BackgroundRetryPolicy.decision(cuts: backgroundCuts) == .retry else {
                    pendingStop = .background
                    return .cancelled
                }
                _ = pauseForBackground(at: index, wasStarted: true)
                guard await waitWhilePaused() else { return .cancelled }
            case .serverBusy(let reason):
                busyReason = reason
                busyAttempts += 1
                if busyAttempts <= Self.busyRetries {
                    countInterruption(Self.busyRetry, into: &counted)
                    try? await Task.sleep(for: .seconds(1))
                    if Task.isCancelled { return .cancelled }
                }
            default:
                return outcome
            }
        }
        rows[index].phase = .finished(.error)
        rows[index].reason = busyReason ?? CapabilityText.serverBusyReason
        rows[index].progress = ""
        lastEstimateSample = nil
        return .done
    }

    /// Counted on the row and, at once, on the open run, so cuts of a row that ends cancelled still add up.
    private func countInterruption(_ change: ProbeAttempts, into counted: inout ProbeAttempts) {
        counted = counted + change
        guard var run = openRun else { return }
        run.interruptions = run.interruptions + change
        openRun = run
    }

    private static let thermalPause = ProbeAttempts(thermalPauses: 1)
    private static let backgroundCut = ProbeAttempts(backgroundCuts: 1)
    private static let busyRetry = ProbeAttempts(busyRetries: 1)

    private func attemptProbe(at index: Int, engine: any ReplyEngine) async -> AttemptOutcome {
        let probe = rows[index].probe
        var image: PreparedChatImage?
        if let spec = probe.image {
            guard let runChoice, ChatImageSupport.accepts(runChoice.imageEngine) else {
                finishNotApplicable(at: index)
                return .done
            }
            guard let drawn = OCRImageRenderer.prepared(spec) else {
                rows[index].phase = .finished(.error)
                rows[index].reason = CapabilityText.imageNotDrawnReason
                lastEstimateSample = nil
                return .done
            }
            image = drawn
        }
        rows[index].phase = .generating
        rows[index].reply = ""
        rows[index].savedReply = nil
        rows[index].secondOpinion = nil
        rows[index].attemptID = UUID()
        rows[index].progress = ""
        rows[index].temperature = attemptTemperature
        rows[index].isReused = false
        rows[index].perf = nil
        rows[index].runID = openRun?.id
        await debugPacing()
        let startSample = ProbeDeviceSample.current()
        thermal?.beginAttempt(start: startSample.thermal)
        attemptClock = ProbeActiveClock(start: .now, paused: !isSceneActive)
        firstDeltaAt = nil
        attemptTimedOut = false
        attemptSkipped = false
        attemptPaused = false
        attemptBackgrounded = false
        attemptStreamEnded = false
        let turn = ReplyTurn(prompt: probe.turnPrompt, pastedOutputBytes: probe.pastedOutputBytes,
                             systemPrompt: probe.systemPrompt, image: image)
        let consumer = makeConsumer(index: index, turn: turn, engine: engine)
        currentAttempt = consumer
        let watchdog = makeWatchdog(consumer: consumer, engine: engine, index: index)
        let result = await withTaskCancellationHandler {
            await consumer.result
        } onCancel: {
            consumer.cancel()
        }
        watchdog.cancel()
        currentAttempt = nil
        captureRuntime(from: engine)
        openRun?.recordLoad(engine.lastReplyLoad)
        let activeSeconds = attemptClock?.elapsed(at: .now) ?? .zero
        let seconds = Self.seconds(activeSeconds)
        let measured = ProbePerf(stats: engine.lastReplyStats, start: startSample, end: .current(),
                                 thermalPeak: thermal?.endAttempt(), resources: engine.lastReplyResources)
        let perf = attemptClock?.measuresPerf == false ? nil : measured
        // Checked first, even over a finished reply: a paused attempt leaves no grade, time, perf or retry behind.
        // Thermal before background, so a run under both waits for «Reanudar».
        if attemptPaused {
            discardPausedAttempt(at: index)
            return Task.isCancelled || pendingStop != nil ? .cancelled : .pausedForThermal
        }
        if attemptBackgrounded || (!attemptTimedOut && Self.isBackgroundInterruption(result)) {
            discardPausedAttempt(at: index)
            return Task.isCancelled || pendingStop != nil ? .cancelled : .cutByBackground
        }
        let isFirstOfRun = !rows.contains { $0.id != probe.id && $0.hasRun && !$0.isReused }
        lastEstimateSample = isFirstOfRun ? firstDeltaAt.map { Self.seconds(activeSeconds - $0) } : seconds
        rows[index].progress = ""
        if attemptTimedOut {
            previousAttemptCutOff = true
            rows[index].finish(.timedOut)
            if attemptSkipped {
                rows[index].reason = Self.skippedReason(seconds: Int(seconds))
            } else {
                rows[index].reason = firstDeltaAt == nil ? "" : ReplyLength.timeoutReason(
                    seconds: replySeconds, tokens: runLength.tokens + (runReasoning.extraTokens ?? 0))
            }
            rows[index].seconds = seconds
            rows[index].perf = perf
            return .done
        }
        if Task.isCancelled || pendingStop != nil { return .cancelled }
        switch result {
        case .success:
            let verdict = CapabilityGrader.grade(probe, reply: rows[index].reply)
            rows[index].finish(ProbeRunState(verdict.outcome))
            rows[index].reason = Self.reason(verdict.reason, engine: engine)
            rows[index].notes = verdict.notes
            rows[index].seconds = seconds
            rows[index].perf = perf
            return .done
        case .failure(LocalTurnError.serverBusy):
            return .serverBusy(nil)
        case .failure(is GenerationInterrupted):
            return .cancelled
        case .failure(is CancellationError):
            return .cancelled
        case .failure(let error):
            return finishFailed(at: index, error: error, engine: engine, seconds: seconds, perf: perf)
        }
    }

    /// The SDK's own stop when the app backgrounds, which can arrive before the scene phase does.
    private static func isBackgroundInterruption(_ result: Result<Void, Error>) -> Bool {
        guard case .failure(let interrupted as GenerationInterrupted) = result else { return false }
        return interrupted.reason == .appBackgrounded
    }

    /// Nothing is sent: the row records why, without a reply, a time or a temperature.
    private func finishNotApplicable(at index: Int) {
        rows[index].reply = ""
        rows[index].progress = ""
        rows[index].finish(.notApplicable)
        rows[index].savedReply = nil
        rows[index].reason = CapabilityText.notApplicableReason
        rows[index].notes = []
        rows[index].seconds = nil
        rows[index].temperature = nil
        rows[index].perf = nil
        rows[index].isReused = false
        rows[index].attemptID = UUID()
        rows[index].runID = openRun?.id
        lastEstimateSample = nil
    }

    private func finishFailed(at index: Int, error: any Error, engine: any ReplyEngine, seconds: Double,
                              perf: ProbePerf?) -> AttemptOutcome {
        let description = TerminalChatViewModel.describe(error)
        let errorClass = ProbeErrorClass(Self.errorKind(error), partialReply: rows[index].reply)
        let reason = AppLanguage.$override.withValue(errorClass.reasonLanguage) {
            Self.probeFailureReason(error, engine: engine)
        }
        guard let finished = errorClass.finishedRow(probe: rows[index].probe, reply: rows[index].reply,
                                                    errorReason: reason) else {
            return errorClass == .busy ? .serverBusy(description) : .stop(description)
        }
        rows[index].finish(finished.state)
        rows[index].blockedBeforeReply = finished.blockedBeforeReply
        rows[index].reason = finished.reason
        rows[index].notes = finished.notes
        rows[index].seconds = seconds
        rows[index].perf = perf
        return errorClass == .unclassified ? .unclassifiedError(description) : .done
    }

    private static func errorKind(_ error: any Error) -> ProbeErrorKind {
        switch error {
        case is ReplyBudgetRefusal:
            return .prompt
        case let remote as RemoteReplyError:
            return remoteKind(remote)
        case is ModelLoadFailure, is CatalogError, is ModelConfigurationError:
            return .stopsRun
        case TonamoxError.modelNotLoaded, TonamoxError.modelTooLarge:
            return .stopsRun
        default:
            guard #available(iOS 27, *), let session = error as? AISessionError else { return .other }
            return sessionKind(session)
        }
    }

    /// Every case named, so a new case has to be classified here.
    private static func remoteKind(_ error: RemoteReplyError) -> ProbeErrorKind {
        switch error {
        case .refused, .declined, .missingKey, .modelNotChosen, .serverNotConfigured:
            return .stopsRun
        case .busy:
            return .busy
        case .serverStatus(let failure):
            return ProbeErrorKind(serverStatus: failure.status)
        case .inconsistentStream:
            return .other
        }
    }

    @available(iOS 27, macOS 27, visionOS 27, *)
    private static func sessionKind(_ error: AISessionError) -> ProbeErrorKind {
        switch error {
        case .modelUnavailable, .assetsUnavailable:
            return .stopsRun
        case .rateLimited, .timeout, .concurrentRequest:
            return .busy
        case .guardrailViolation, .refusal, .contextWindowExceeded, .unsupportedLanguage:
            return .prompt
        case .generationFailed:
            return .other
        }
    }

    private static func probeFailureReason(_ error: any Error, engine: any ReplyEngine) -> String {
        if error is ReplyBudgetRefusal, case .noRoom(let window)? = engine.lastReplyLimit {
            return CapabilityText.noRoomReason(window: window)
        }
        return CapabilityText.probeErrorReason(TerminalChatViewModel.describe(error))
    }

    private func makeConsumer(index: Int, turn: ReplyTurn, engine: any ReplyEngine) -> Task<Void, Error> {
        Task {
            defer { attemptStreamEnded = true }
            let stream = try await engine.reply(to: turn) { message in
                let ownWait = self.previousAttemptCutOff && message == TonamoxReplyEngine.waitingText
                self.rows[index].progress = ownWait ? CapabilityText.waitingForPrevious : message
            }
            for try await chunk in stream {
                if firstDeltaAt == nil {
                    firstDeltaAt = attemptClock?.elapsed(at: .now) ?? .zero
                    previousAttemptCutOff = false
                }
                rows[index].progress = ""
                rows[index].reply += chunk
            }
            try Task.checkCancellation()
        }
    }

    /// Checks the thermal state and both time limits once a second and cuts the attempt off when one calls for it.
    private func makeWatchdog(consumer: Task<Void, Error>, engine: any ReplyEngine, index: Int) -> Task<Void, Never> {
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                // A skip, a time limit or a finished reply already settled the attempt; the next probe's check
                // pauses instead, so the pause never discards an outcome.
                guard !self.attemptTimedOut, !self.attemptStreamEnded, !self.attemptBackgrounded else { return }
                if self.pauseForThermal(at: index, wasStarted: true) {
                    self.attemptPaused = true
                    engine.cancelLoad()
                    consumer.cancel()
                    return
                }
                if self.isPastLimit(now: .now) {
                    self.attemptTimedOut = true
                    engine.cancelLoad()
                    consumer.cancel()
                    return
                }
            }
        }
    }

    /// Pauses the run when the device is critical; true only when this call paused it.
    private func pauseForThermal(at index: Int, wasStarted: Bool) -> Bool {
        guard let thermal else { return false }
        thermal.refresh()
        let held = interruptedProbe(at: index, wasStarted: wasStarted)
        guard pauseGate.pauseIfNeeded(thermal: thermal.current, at: held) else { return false }
        minutesLeft = nil
        let title = rows[index].probe.title
        AccessibilityNotification.Announcement(ThermalPauseText.announcement(probeTitle: title, wasStarted: wasStarted))
            .post()
        return true
    }

    private func interruptedProbe(at index: Int, wasStarted: Bool) -> InterruptedProbe {
        InterruptedProbe(probeID: rows[index].id, rowIndex: index, levelPosition: levelPosition, wasStarted: wasStarted)
    }

    /// False when a stop, the background or a memory event ended the run during the pause.
    private func waitWhilePaused() async -> Bool {
        while pauseGate.isPaused {
            // A cut that returns after `.active` was handled would otherwise wait for a return that already came.
            if pauseGate.reason == .appBackgrounded, isSceneActive, !isInBackground,
               !BackgroundLifecycle.shared.isPaused {
                resumeAfterBackground()
                continue
            }
            do {
                try await Task.sleep(for: .milliseconds(250))
            } catch {
                return false
            }
        }
        return !Task.isCancelled && pendingStop == nil && stopAfterProbe == nil
    }

    /// The row goes back to queued as if the attempt never started.
    private func discardPausedAttempt(at index: Int) {
        resetRow(at: index)
        lastEstimateSample = nil
        previousAttemptCutOff = true
    }

    private func isPastLimit(now: ContinuousClock.Instant) -> Bool {
        guard let attemptClock else { return false }
        return ProbeTimeLimit.isPast(elapsed: attemptClock.elapsed(at: now), firstDeltaAt: firstDeltaAt,
                                     replyLimit: .seconds(replySeconds), firstDeltaLimit: Self.firstDeltaLimit)
    }

    // MARK: Background

    /// The app's scene phase. The run outlives the background: the attempt in flight is cut off and discarded, and
    /// the same probe runs again once the app is active (``BackgroundRetryPolicy``).
    func sceneChanged(to scene: ScenePhase) {
        isSceneActive = scene == .active
        if isSceneActive {
            attemptClock?.resume(at: .now)
        } else {
            attemptClock?.pause(at: .now)
        }
        switch scene {
        case .background:
            isInBackground = true
            cutAttemptForBackground()
        case .active:
            isInBackground = false
            resumeAfterBackground()
        default:
            break
        }
    }

    /// Like the thermal watchdog: an attempt already settled (reply, skip, time limit) keeps its outcome.
    private func cutAttemptForBackground() {
        guard isRunning, let currentAttempt, !attemptTimedOut, !attemptStreamEnded, !attemptPaused else { return }
        attemptBackgrounded = true
        activeEngine?.cancelLoad()
        currentAttempt.cancel()
    }

    private func resumeAfterBackground() {
        guard pauseGate.reason == .appBackgrounded else { return }
        thermal?.refresh()
        let held = pauseGate.resumeFromBackground(thermal: thermal?.current)
        guard let index = held.map(\.rowIndex) ?? pauseGate.interrupted?.rowIndex, rows.indices.contains(index)
        else { return }
        let title = rows[index].probe.title
        if pauseGate.isThermalPause {
            minutesLeft = nil
            let wasStarted = pauseGate.interrupted?.wasStarted ?? true
            AccessibilityNotification.Announcement(
                ThermalPauseText.announcement(probeTitle: title, wasStarted: wasStarted)).post()
            return
        }
        guard let held, held.wasStarted else { return }
        backgroundRetry = held
        AccessibilityNotification.Announcement(BackgroundRetryText.announcement(probeTitle: title)).post()
    }

    /// Holds the run until the app is active; false when another pause already holds it.
    private func pauseForBackground(at index: Int, wasStarted: Bool) -> Bool {
        pauseGate.pauseForBackground(at: interruptedProbe(at: index, wasStarted: wasStarted))
    }

    /// The grade's reason plus what the answer limit and the context window did to the reply, so the saved report
    /// keeps it.
    private static func reason(_ graded: String, engine: any ReplyEngine) -> String {
        // Spanish like the grader reason they follow: the row reason is persisted and can reach the judge prompt.
        AppLanguage.$override.withValue(.es) {
            let cut = engine.lastReplyCutAt.map(ReplyBudget.cutNote)
            let window = engine.lastReplyFilledWindow.map(ReplyBudget.windowFilledNote)
            return ([graded, cut, engine.lastReplyLimit?.note, window].compactMap { $0 }.filter { !$0.isEmpty })
                .joined(separator: " ")
        }
    }

    /// Saved with the row, which the judge can read when it kept a reply.
    static func skippedReason(seconds: Int) -> String {
        let language = AppLanguage.current.forJudgedReasons
        return String(localized: "Saltada a mano a los \(seconds) s.",
                      bundle: language.appStrings, locale: language.appStringsLocale)
    }

    /// Echo answers at once; the pause keeps Cancelar reachable for the simulator check.
    private func debugPacing() async {
        #if DEBUG
        if case .echo = runChoice?.kind { try? await Task.sleep(for: .milliseconds(600)) }
        #endif
    }

    // MARK: Report

    private func makeReport(for choice: ModelChoice, date: Date = .now) -> CapabilityReport {
        CapabilityReport(
            modelKey: CapabilityResultStore.modelKey(for: choice) ?? choice.id,
            modelTitle: choice.title,
            level: level,
            temperature: reportTemperature,
            reasoning: runReasoning.labelText,
            answerLength: runLength.tokens,
            date: date,
            results: rows.filter { !$0.isExcluded }.map(\.result),
            excludedProbeIDs: rows.filter(\.isExcluded).map(\.id),
            selectedProbeIDs: level.isSampled ? rows.map(\.id) : nil,
            safetyFiltersRemoved: choice.safetyFiltersRemoved,
            runs: levelRuns + (openRun.map { [$0] } ?? [])
        )
    }

    // MARK: Run sessions

    /// A new session for the rows this launch runs; none for a generated set or an engine whose runs are not saved.
    private func openSession() {
        guard generatedSetID == nil, let runChoice,
              let environment = InferenceEnvironmentMapping.opening(for: runChoice, level: level) else {
            openRun = nil
            return
        }
        openRun = BatteryRun(startedAt: .now, environment: environment)
    }

    /// No-op without an open session (an exclusion change finishing a stopped run).
    private func closeSession(_ ending: BatteryRunEnding) {
        guard var run = openRun else { return }
        run.endedAt = .now
        run.ending = ending
        levelRuns.append(run)
        openRun = nil
    }

    private func clearRuns() {
        openRun = nil
        levelRuns = []
    }

    /// The model loads inside the first reply, so its settings are known only once an attempt's stream ended; a
    /// later change (a reload, or another sampling) updates them.
    private func captureRuntime(from engine: any ReplyEngine) {
        guard let runtime = engine.lastReplyRuntime, var run = openRun else { return }
        let updated = run.environment.applying(runtime)
        guard updated != run.environment else { return }
        run.environment = updated
        openRun = run
    }

    private func updateEstimate(elapsed: [Double], remaining: Int) {
        guard !elapsed.isEmpty, remaining > 0 else {
            minutesLeft = nil
            return
        }
        let average = elapsed.reduce(0, +) / Double(elapsed.count)
        minutesLeft = CapabilityBattery.estimatedMinutesLeft(
            averageSecondsPerProbe: average, remainingProbes: remaining)
    }

    private func announce(_ index: Int) {
        let row = rows[index]
        let text = CapabilityText.rowAccessibility(
            number: index + 1, title: row.probe.title, state: row.stateLabel, reason: row.reason)
        AccessibilityNotification.Announcement(text).post()
    }

    private static func isFinished(_ row: ProbeRow) -> Bool {
        if case .finished = row.phase { return true }
        return false
    }

    private static func seconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }

    /// Every probe of a fixed level (excluded ones flagged); the stored sample of a sampled one.
    private func freshRows(for level: CapabilityLevel) -> [ProbeRow] {
        (level.isSampled ? runPlan.executionOrder(of: level) : level.probes).map { probe in
            var row = ProbeRow(probe: probe)
            row.isExcluded = runPlan.isExcluded(probe.id)
            return row
        }
    }

    /// An emptied row for a new attempt; only rows that are not excluded are run again.
    private func resetRow(at index: Int) {
        rows[index] = ProbeRow(probe: rows[index].probe)
    }

    /// `indices` in the level's execution order, excluded rows removed.
    private func executionOrder(_ indices: [Int]) -> [Int] {
        let byID = Dictionary(indices.map { (rows[$0].id, $0) }) { first, _ in first }
        return runPlan.executionOrder(of: indices.map { rows[$0].id }, in: level).compactMap { byID[$0] }
    }

    // MARK: Generated sets

    /// Runs every item of `set` once with the chat's selected engine, through the same per-probe path as the
    /// battery. Nothing is reused, excluded or saved under a level; a run where every item got an outcome is kept
    /// with the set.
    func startGenerated(_ set: GeneratedTestSet, temperature: Double) {
        guard !isRunning, startBlocker == nil, !set.items.isEmpty, let choice = chat.selectedChoice else { return }
        let reasoning = ReasoningControls.battery(for: choice, level: ReplyEngines.reasoningSetting)
        let length = ReplyEngines.replyLength
        let settings = runSettings(for: choice, temperature: temperature, reasoning: reasoning, length: length)
        runReasoning = reasoning
        runLength = length
        reportTemperature = Self.batteryTemperature(temperature)
        runTemperature = settings.temperature
        replySeconds = ReplyLength.probeTimeLimit(answerTokens: runLength.tokens,
                                                  reasoningTokens: runReasoning.extraTokens)
        generatedSetID = set.id
        runChoice = choice
        runTitle = choice.title
        runLevels = []
        levelPosition = 0
        savedRun = nil
        minutesLeft = nil
        rows = set.probes.map { ProbeRow(probe: $0) }
        clearRuns()
        let engine: any ReplyEngine
        do {
            engine = try makeEngine(for: choice, temperature: runTemperature)
        } catch {
            phase = .loadFailed(TerminalChatViewModel.describe(error))
            return
        }
        guard chat.beginCapabilityRun() else { return }
        launch(engine: engine, indices: Array(rows.indices), continuesToNextLevel: false, temperature: runTemperature)
    }

    /// Graded battery rows that a generated run would replace and that no saved report holds.
    var hasUnsavedBatteryRows: Bool {
        generatedSetID == nil && savedRun == nil && rows.contains(where: \.hasRun)
    }

    /// Back to the battery's rows once a generated run is over; nothing while it runs.
    func leaveGeneratedRun() {
        guard !isRunning, generatedSetID != nil else { return }
        generatedSetID = nil
        runChoice = nil
        runTitle = nil
        rows = freshRows(for: level)
        clearRuns()
        phase = .idle
        minutesLeft = nil
    }

    private func finishGenerated(_ setID: UUID, failure: String?) {
        if let failure {
            phase = rows.contains(where: \.hasRun) ? .stopped(failure) : .loadFailed(failure)
            return
        }
        let complete = rows.allSatisfy { $0.hasRun && $0.phase != .finished(.error) }
        guard complete, let runChoice else {
            phase = unfinishedEnding.phase
            return
        }
        phase = .finished
        generatedSets.record(GeneratedSetRun(date: .now, modelTitle: runChoice.title, results: rows.map(\.result)),
                             setID: setID)
    }

    // MARK: Exclusions and order

    var canEditRunPlan: Bool { !isRunning }

    func setExcluded(_ excluded: Bool, probeID: String) {
        guard canEditRunPlan else { return }
        var plan = runPlan
        plan.setExcluded(excluded, probeID: probeID)
        applyExclusions(plan, changed: [probeID])
    }

    /// An area header of the order sheet: checks or unchecks every probe of the area in that level.
    func toggleArea(_ area: Capability, in level: CapabilityLevel) {
        guard canEditRunPlan else { return }
        var plan = runPlan
        plan.toggleArea(area, in: level)
        applyExclusions(plan, changed: Set(level.probes.filter { $0.area == area }.map(\.id)))
    }

    /// «Restablecer selección»: every probe of the level checked again; the order and the sample stay.
    func resetSelection(in level: CapabilityLevel) {
        guard canEditRunPlan else { return }
        var plan = runPlan
        plan.resetSelection(in: level)
        applyExclusions(plan, changed: Set(level.probes.map(\.id)))
    }

    /// «Sortear otras»: the next fresh run of the level asks a new sample. Rows of a stopped, incomplete or
    /// finished run keep theirs, so pending and failed probes still finish the old one; unrun rows show the new one.
    func redrawSample(of level: CapabilityLevel) {
        guard canEditRunPlan, level.isSampled else { return }
        var plan = runPlan
        var generator = SystemRandomNumberGenerator()
        plan.redrawSample(level, using: &generator)
        store(plan)
        refreshUnrunSample()
    }

    /// Unchecking a sampled probe tops its area up, so the sample of the next fresh run stays full. Rows of a run
    /// keep their own sample; unrun rows show the new one.
    private func applyExclusions(_ edited: CapabilityRunPlan, changed: Set<String>) {
        var plan = edited
        var generator = SystemRandomNumberGenerator()
        plan.reconcileSamples(using: &generator)
        store(plan)
        // Before the guard below: a top-up brings in a probe that is not on screen yet.
        if refreshUnrunSample() { return }
        // The order sheet lists other levels too; their toggles leave the run on screen alone.
        guard rows.contains(where: { changed.contains($0.id) }) else { return }
        for index in rows.indices { rows[index].isExcluded = plan.isExcluded(rows[index].id) }
        exclusionsChanged()
    }

    func moveProbes(in level: CapabilityLevel, fromOffsets source: IndexSet, toOffset destination: Int) {
        guard canEditRunPlan else { return }
        var plan = runPlan
        plan.move(level, fromOffsets: source, toOffset: destination)
        store(plan)
    }

    func resetOrder(of level: CapabilityLevel) {
        guard canEditRunPlan else { return }
        var plan = runPlan
        plan.resetOrder(level)
        store(plan)
    }

    /// Rows that never ran list the stored sample, which «Empezar» rebuilds them from; true when they were stale.
    @discardableResult
    private func refreshUnrunSample() -> Bool {
        let isUnrun = switch phase {
        case .idle, .loadFailed: true
        default: false
        }
        guard isUnrun, generatedSetID == nil, runPlan.listsAnOldSample(rows.map(\.id), of: level) else { return false }
        rows = freshRows(for: level)
        return true
    }

    private func store(_ plan: CapabilityRunPlan) {
        guard plan != runPlan else { return }
        runPlan = plan
        UserDefaults.standard.set(plan.encoded(), forKey: CapabilityRunPlan.defaultsKey)
    }

    /// A stopped or incomplete run whose remaining probes were all excluded is now complete: finish it, which saves
    /// it. A finished run is saved again only over its own archive entry, with its own date; one that lost
    /// completeness is incomplete. With every probe excluded there is nothing to report, so nothing changes.
    private func exclusionsChanged() {
        guard !isRunning, let runChoice, runChoice.id == chat.selectedChoiceID,
              !runPlan.excludesEverything(in: level) else { return }
        let isComplete = makeReport(for: runChoice).isComplete
        switch phase {
        case .finished where !isComplete:
            phase = .incomplete
            savedRun = nil
        case .finished:
            resaveFinishedRun(runChoice)
        case .incomplete, .stopped, .stoppedInBackground, .stoppedForMemory:
            if isComplete { finish(failure: nil) }
        case .idle, .running, .loadFailed:
            break
        }
    }

    /// Nothing when the owner cleared the archive or another run replaced the entry since.
    private func resaveFinishedRun(_ choice: ModelChoice) {
        guard let savedRun,
              archive.report(modelKey: savedRun.modelKey, level: savedRun.level)?.date == savedRun.date else { return }
        let report = makeReport(for: choice, date: savedRun.date)
        archive.save(report)
        if archive.report(modelKey: savedRun.modelKey, level: level) != report { self.savedRun = nil }
    }
}

extension ScreenAwakeReason {
    /// A capability run is in progress.
    static let capabilityTests = ScreenAwakeReason("capabilityTests")
}
