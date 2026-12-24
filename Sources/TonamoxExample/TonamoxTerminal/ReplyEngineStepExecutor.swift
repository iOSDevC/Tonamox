import Foundation
import TerminalBridgeKit
import TonamoxCore
import TonamoxServer

/// Runs a task's local steps on the chat's selected on-device model.
@MainActor
final class ReplyEngineStepExecutor: StepExecutor {
    private struct StepFailure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private let choice: ModelChoice
    private let turnstile: GenerationTurnstile
    /// The paste preview's, so step 1 sends the text the user saw.
    private let nonce: String?
    /// What the steps are sized for; the smallest one from the first step the loaded window could not hold.
    private var window: Int
    private let onLoading: (String) -> Void
    private let onWriting: () -> Void
    private var activeEngine: (any ReplyEngine)?
    /// Steps whose input did not fit whole.
    private(set) var cutInputs: Set<TaskStepID> = []
    /// The first step's text when it was shorter than the one its window allowed, so not the text the user saw.
    private(set) var shortenedFirstPrompt: String?

    init(choice: ModelChoice, turnstile: GenerationTurnstile, nonce: String?, window: Int,
         onLoading: @escaping (String) -> Void, onWriting: @escaping () -> Void) {
        self.choice = choice
        self.turnstile = turnstile
        self.nonce = nonce
        self.window = window
        self.onLoading = onLoading
        self.onWriting = onWriting
    }

    func cancelLoad() {
        activeEngine?.cancelLoad()
    }

    func run(_ step: PlanStep, inputs: [TaskEntry], question: String) async throws -> StepExecution {
        let attempts = try attempts(for: step, inputs: inputs, question: question)
        let engine = try makeEngine()
        activeEngine = engine
        defer { activeEngine = nil }
        guard let shorter = attempts.shorter else { return try await answer(attempts.first, of: step, on: engine) }
        let wholeAnswer = TaskStepPrompt.defaultAnswerTokens
        do {
            return try await answer(attempts.first, of: step, on: engine, minimumAnswerTokens: wholeAnswer)
        } catch is ReplyBudgetRefusal where engine.lastReplyLimit?.leavesLess(than: wholeAnswer) == true {
            window = TaskStepPrompt.defaultWindow
            if inputs.allSatisfy({ $0.stepID == nil }) { shortenedFirstPrompt = shorter.message }
            return try await answer(shorter, of: step, on: engine)
        }
    }

    private func answer(_ prompt: TaskStepPrompt.Prompt, of step: PlanStep, on engine: any ReplyEngine,
                        minimumAnswerTokens: Int? = nil) async throws -> StepExecution {
        if prompt.wasCut { cutInputs.insert(step.id) }
        var splitter = ReasoningSplitter()
        var isWriting = false
        let turn = ReplyTurn(prompt: prompt.message, pastedOutputBytes: nil, systemPrompt: prompt.system,
                             minimumAnswerTokens: minimumAnswerTokens)
        let stream = try await engine.reply(to: turn) { [onLoading] in onLoading($0) }
        for try await chunk in stream {
            if !isWriting {
                isWriting = true
                onWriting()
            }
            _ = splitter.consume(chunk)
        }
        // A cancelled stream ends without an error; its partial text must not become the step's output.
        try Task.checkCancellation()
        _ = splitter.finish()
        await engine.finishLastReply()
        let answer = splitter.answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else { throw StepFailure(message: TaskChatText.emptyLocalAnswer) }
        let usage = engine.lastReplyStats.map {
            TokenUsage(inputTokens: $0.promptTokens, outputTokens: $0.generatedTokens)
        }
        return StepExecution(text: answer, engine: choice.title, usage: usage, isCut: engine.lastReplyCutAt != nil)
    }

    private func attempts(for step: PlanStep, inputs: [TaskEntry],
                          question: String) throws -> TaskStepPrompt.Attempts {
        guard let kind = TaskStepPrompt.Step(rawValue: step.id.rawValue) else {
            throw StepFailure(message: TaskChatText.requestTooLong)
        }
        let pieces = inputs.map {
            TaskStepPrompt.Input(text: $0.text, isUntrusted: $0.labels.isUntrusted, isStepOutput: $0.stepID != nil)
        }
        switch TaskStepPrompt.attempts(step: kind, question: question, inputs: pieces, window: window, nonce: nonce) {
        case .success(let attempts): return attempts
        case .failure(.questionTooLong): throw StepFailure(message: TaskChatText.requestTooLong)
        }
    }

    /// The chat's sampling, the short length and thinking off, whatever the model's stored choice says.
    private func makeEngine() throws -> any ReplyEngine {
        let sampling = ReplyEngines.chatSampling(for: choice)
        let level = ReplyEngines.reasoningSetting
        let resolved = ReasoningControls.engineKind(of: choice).map {
            ReasoningResolution.resolve(capability: ReasoningControls.capability(for: choice), choice: .modelDefault,
                                        globalThinkingOff: true, level: level, engine: $0)
        } ?? ResolvedReasoning()
        return try ReplyEngines.make(
            for: choice, turnstile: turnstile, resolved: resolved, length: .short,
            temperature: sampling.temperature.map(Float.init) ?? ReplyEngines.defaultTemperature,
            topP: sampling.topP.map(Float.init))
    }
}
