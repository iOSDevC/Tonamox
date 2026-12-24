import Foundation
import Observation
import TerminalBridgeKit
import TonamoxCore
import TonamoxServer

/// One step as the chat shows it, live and after the task.
struct TaskStepRow: Identifiable {
    let id: TaskStepID
    let kind: TaskStepPrompt.Step
    let number: Int
    let total: Int
    var state: TaskChatText.StepState = .waiting
    /// Set once the step ended.
    var record: TaskStepRecord?
    var hasCutInput = false
    /// Why it was not remote, or did not end.
    var reasonText: String?
}

/// A task that ended, in memory only: it goes with its conversation.
struct TaskReport {
    let result: TaskRunResult
    let rows: [TaskStepRow]
    let showsNotReviewed: Bool
}

/// What the chat adds to the transcript when a task ends.
struct TaskTurnOutcome {
    let id = UUID()
    let report: TaskReport
    let notice: String
    let failure: String?
    /// The background or the device guard ended it, not the user.
    let wasInterrupted: Bool
    let accountings: [RemoteReplyAccounting]
    let sentInClear: Bool
    /// What the first step really got of a paste, when the loaded window held less than the preview showed.
    let shortenedPaste: String?
}

/// What the chat asks a task to do.
struct TaskRequest {
    let plan: TaskChatText.Template
    let question: String
    let paste: TaskPaste?
    let choice: ModelChoice
    /// What the local steps are sized for, fixed before the task starts.
    let window: Int
    let usesResponseCache: Bool
}

/// A pasted output on its way to a task.
struct TaskPaste {
    let output: PastedOutput
    let command: String?
    let nonce: String?
    let window: Int

    /// The first step's prompt, for the preview; nil when the question is too long for a task.
    func firstPrompt(question: String) -> TaskStepPrompt.Prompt? {
        let source = TaskStepPrompt.Input(text: TaskStepPrompt.pasteSource(output, command: command),
                                          isUntrusted: true, isStepOutput: false)
        return try? TaskStepPrompt.make(step: .extract, question: question, inputs: [source], window: window,
                                        nonce: nonce).get()
    }
}

/// The chat's «Tarea» mode: the switch, where the second step goes and the running task's steps.
@MainActor
@Observable
final class TaskModeController {
    var isOn = false
    var targetChoice: TaskDestinationChoice {
        didSet { UserDefaults.standard.set(targetChoice.rawValue, forKey: TaskDestinationChoice.defaultsKey) }
    }
    private(set) var liveSteps: [TaskStepRow] = []

    /// Kept for the app's lifetime: a server that keeps failing is remembered across tasks and conversations.
    @ObservationIgnored private let breakers = CircuitBreakerRegistry()
    @ObservationIgnored private var executor: ReplyEngineStepExecutor?
    /// The lock the chosen destination had when a step was about to run.
    @ObservationIgnored private var foundLock: RemoteLock?

    init() {
        var choice = TaskDestinationChoice.stored(
            UserDefaults.standard.string(forKey: TaskDestinationChoice.defaultsKey))
        #if DEBUG
        if TaskScript.active != nil { choice = .localNetwork }
        #endif
        targetChoice = choice
    }

    /// Why a task cannot start with `question` on the selected model; nil when it can.
    static func refusal(for question: String, choice: ModelChoice?) -> String? {
        TaskStartRule.refusal(hasLocalModel: choice.map(isLocal) ?? false, question: question)
    }

    /// The window a task on `choice` is sized for.
    static func window(for choice: ModelChoice?) -> Int {
        var chosen: Int?
        if case .onDisk(let weights) = choice?.kind, weights.format == .gguf { chosen = weights.contextWindowOverride }
        return TaskStepPrompt.window(chosen: chosen,
                                     measured: choice.flatMap { MeasuredDecodeStore.contextWindow(for: $0.id) })
    }

    private static func isLocal(_ choice: ModelChoice) -> Bool {
        switch choice.kind {
        case .onDisk, .appleIntelligence: true
        case .remote: false
        #if DEBUG
        case .echo: TaskScript.active != nil
        #endif
        }
    }

    /// Stops a load in progress and closes the task's consent sheet; the caller cancels the work.
    func cancelLoad() {
        guard let executor else { return }
        executor.cancelLoad()
        HybridSettings.shared.consent.declinePending()
    }

    /// Runs one task to its end. `onProgress` gets the line shown while there is no text.
    func run(_ request: TaskRequest, turnstile: GenerationTurnstile,
             onProgress: @escaping (String) -> Void) async -> TaskTurnOutcome {
        let destination = targetChoice
        let (template, plannedRemoteCalls) = Self.planned(for: request.plan)
        let store = TaskContextStore()
        if let paste = request.paste {
            _ = await store.add(TaskStepPrompt.pasteSource(paste.output, command: paste.command),
                                from: .tool(.pastedOutput))
        }
        foundLock = nil
        liveSteps = Self.rows(of: template)
        let budget = EngineBudget(contextWindow: request.window, answerTokens: TaskStepPrompt.defaultAnswerTokens)
        let runner = ReplyEngineStepExecutor(
            choice: request.choice, turnstile: turnstile, nonce: request.paste?.nonce, window: request.window,
            onLoading: { [weak self] message in
                let isWaiting = message == TonamoxReplyEngine.waitingText
                self?.setActiveState(isWaiting ? .waitingForModel : .loadingModel, onProgress: { _ in onProgress(message) })
            },
            onWriting: { [weak self] in self?.setActiveState(.running, onProgress: onProgress) })
        executor = runner
        let presenter = TaskConsentPresenter(consent: HybridSettings.shared.consent) { [weak self] state in
            self?.setActiveState(state, onProgress: onProgress)
        }
        let task = TaskRun(
            template: template,
            orchestrator: TaskOrchestrator(store: store, executor: runner, escalator: HybridEscalator(),
                                           breakers: breakers),
            instructions: Dictionary(uniqueKeysWithValues: liveSteps.map {
                ($0.id, TaskStepPrompt.instruction(for: $0.kind))
            }),
            settings: { [weak self] in
                self?.settings(for: destination, localBudget: budget, usesResponseCache: request.usesResponseCache)
                    ?? TaskRunSettings(policy: EscalationPolicy(mode: .off), handoffTarget: nil, localBudget: budget)
            },
            gate: AllowanceConsentGate(presenter: presenter, plannedRemoteCalls: plannedRemoteCalls))
        let result = await task.run(question: request.question) { [weak self] event in
            self?.apply(event, destination: destination, cutInputs: runner.cutInputs, onProgress: onProgress)
        }
        let outcome = outcome(of: result, plan: request.plan, destination: destination,
                              shortenedPaste: request.paste == nil ? nil : runner.shortenedFirstPrompt)
        executor = nil
        liveSteps = []
        return outcome
    }

    // MARK: Steps

    private static func planned(for plan: TaskChatText.Template) -> (template: TaskTemplate, remoteCalls: Int) {
        #if DEBUG
        if let scripted = TaskScript.active?.planned { return scripted }
        #endif
        return (plan == .draftAndReview ? .draftAndReview : .diagnoseOutput, 1)
    }

    private static func rows(of template: TaskTemplate) -> [TaskStepRow] {
        let steps = template.plan.steps
        return steps.enumerated().compactMap { index, planned in
            TaskStepPrompt.Step(rawValue: planned.id.rawValue).map {
                TaskStepRow(id: planned.id, kind: $0, number: index + 1, total: steps.count)
            }
        }
    }

    private func settings(for destination: TaskDestinationChoice, localBudget: EngineBudget,
                          usesResponseCache: Bool) -> TaskRunSettings {
        let policy = HybridSettings.shared.policy
        var settings = TaskRunSettings(policy: policy, handoffTarget: nil, localBudget: localBudget,
                                       usesResponseCache: usesResponseCache)
        switch TaskTargets.resolve(destination, policy: policy) {
        case .device: break
        case .locked(let lock): foundLock = lock
        case .ready(let route):
            settings.handoffTarget = route.target
            settings.maxTokens = route.maxTokens
            settings.temperature = route.temperature
            settings.reasoning = route.reasoning
        }
        return settings
    }

    private func apply(_ event: TaskRunEvent, destination: TaskDestinationChoice, cutInputs: Set<TaskStepID>,
                       onProgress: (String) -> Void) {
        switch event {
        case .started(let id, _):
            guard let index = liveSteps.firstIndex(where: { $0.id == id }) else { return }
            liveSteps[index].state = .running
            onProgress(Self.progress(liveSteps[index]))
        case .finished(let record):
            guard let index = liveSteps.firstIndex(where: { $0.id == record.stepID }) else { return }
            liveSteps[index].record = record
            liveSteps[index].state = Self.state(of: record)
            liveSteps[index].hasCutInput = cutInputs.contains(record.stepID)
            liveSteps[index].reasonText = keptCause(of: record, destination: destination)?
                .text(destination: destination, now: .now)
                ?? (record.isStopped ? nil : record.failure.map(TerminalChatViewModel.describe))
        }
    }

    private func setActiveState(_ state: TaskChatText.StepState, onProgress: (String) -> Void) {
        guard let index = liveSteps.firstIndex(where: { $0.record == nil && $0.state != .waiting }) else { return }
        liveSteps[index].state = state
        onProgress(Self.progress(liveSteps[index]))
    }

    private static func progress(_ row: TaskStepRow) -> String {
        TaskChatText.progress(row.kind, number: row.number, of: row.total, state: row.state)
    }

    private static func state(of record: TaskStepRecord) -> TaskChatText.StepState {
        if record.output != nil { return .finished }
        if record.isStopped { return .stopped }
        return record.keptReason == nil || record.keptReason == .emptyAnswer || record.failure != nil ? .failed
            : .skipped
    }

    // MARK: Result

    private func keptCause(of record: TaskStepRecord, destination: TaskDestinationChoice) -> TaskKeptCause? {
        guard let reason = record.keptReason else { return nil }
        switch reason {
        case .noTarget: return .noTarget(foundLock)
        case .declined: return .declined
        case .breakerOpen(let until): return .breakerOpen(until: until)
        case .emptyAnswer: return .emptyAnswer
        case .refused(let refusal): return .message(TerminalChatViewModel.describe(RemoteReplyError.refused(refusal)))
        case .consentUnavailable: return .message(TerminalChatViewModel.describe(RemoteReplyError.busy))
        case .remoteFailed:
            guard let failure = record.remoteAttempt?.failure else { return nil }
            if let offline = failure as? URLError { return .message(offline.localizedDescription) }
            return .message(TerminalChatViewModel.describe(Self.httpFailure(failure, destination: destination)
                .map { RemoteReplyError.serverStatus($0) } ?? failure))
        // The fixed plans allow their remote step to leave, so neither happens.
        case .policyStayedLocal, .egressNotAllowed: return .message(TaskModeText.guardRefusal)
        }
    }

    private static func httpFailure(_ failure: any Error, destination: TaskDestinationChoice) -> RemoteHTTPFailure? {
        guard case TonamoxError.remoteFailed(let status, let body) = failure else { return nil }
        let kind = TaskTargets.presetID(of: destination).map { RemoteEngineKind.preset($0) } ?? .compatibleServer
        return RemoteTargets.httpFailure(kind: kind, status: status, body: body)
    }

    private func outcome(of result: TaskRunResult, plan: TaskChatText.Template,
                         destination: TaskDestinationChoice, shortenedPaste: String?) -> TaskTurnOutcome {
        let completion: TaskChatText.Ending
        var failure: String?
        switch result.ending {
        case .finished: completion = .finished
        case .stopped: completion = .stopped
        case .failed(let error):
            completion = .failed
            failure = TerminalChatViewModel.describe(error)
        }
        let steps = result.steps.map {
            TaskStepFigures(hasOutput: $0.output != nil, wasCalled: $0.remoteAttempt?.wasCalled == true,
                            isFromCache: $0.remoteAttempt?.isFromCache == true)
        }
        let figures = TaskOutcomeFigures(
            plan: plan, completion: completion, destination: destination, isReviewed: result.isReviewed, steps: steps,
            keptCause: result.steps.compactMap { keptCause(of: $0, destination: destination) }.last)
        let calls = result.steps.compactMap(\.remoteAttempt).filter(\.wasCalled)
        return TaskTurnOutcome(
            report: TaskReport(result: result, rows: liveSteps, showsNotReviewed: figures.showsNotReviewed),
            notice: figures.notice(now: .now), failure: failure,
            wasInterrupted: result.steps.last?.failure is GenerationInterrupted,
            accountings: calls.map { Self.accounting($0, destination: destination) },
            sentInClear: calls.contains { Self.wentInClear($0, destination: destination) },
            shortenedPaste: shortenedPaste)
    }

    private static func accounting(_ call: RemoteStepResult,
                                   destination: TaskDestinationChoice) -> RemoteReplyAccounting {
        let answered = switch call.disposition {
        case .sent, .kept(.emptyAnswer): true
        case .kept, .stopped: false
        }
        return RemoteReplyAccounting(
            presetID: TaskTargets.presetID(of: destination), costRecord: call.costRecord,
            responseInfo: call.responseInfo, fromCache: call.isFromCache,
            limit: call.failure.flatMap { httpFailure($0, destination: destination)?.limit }, succeeded: answered)
    }

    private static func wentInClear(_ call: RemoteStepResult, destination: TaskDestinationChoice) -> Bool {
        guard let preset = TaskTargets.presetID(of: destination).map({ ProviderPreset.preset($0) }),
              let modelID = call.egress?.destination.modelID else { return false }
        return VenicePlaintextSend.marksTurn(
            applies: RemoteTargets.sendsInClearToEncryptedModel(providerID: preset.keychainAccount, modelID: modelID),
            fromCache: call.isFromCache)
    }
}
