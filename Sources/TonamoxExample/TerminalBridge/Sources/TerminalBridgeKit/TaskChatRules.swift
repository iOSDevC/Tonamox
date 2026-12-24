import Foundation

/// When a message of the chat may start a task.
public enum TaskStartRule {
    /// Why the chip is off whatever the user chose; nil when it can be used.
    public static func chipBlock(hasImage: Bool, isTestMode: Bool, isCapabilityRun: Bool) -> TaskChatText.ChipBlock? {
        if isCapabilityRun { return .capabilityRun }
        if isTestMode { return .testMode }
        return hasImage ? .attachedImage : nil
    }

    /// Why a task cannot start with this question; nil when it can.
    public static func refusal(hasLocalModel: Bool, question: String) -> String? {
        guard hasLocalModel else { return TaskChatText.localModelNeeded }
        return TaskStepPrompt.refusal(forQuestion: question) == nil ? nil : TaskChatText.requestTooLong
    }

    /// Why Send is off comes first, but never hides the composer's own note, which may say that the chat is not being
    /// saved.
    public static func composerNote(isTestingModel: Bool, refusal: String?, note: String?) -> String? {
        let lines = [isTestingModel ? ChatComposerText.modelTestsRunning : nil, refusal, note].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}

/// The text of a task's answer bubble.
public enum TaskAnswer {
    /// An extract copies untrusted output, so its fences are escaped: no line of it gets send buttons, now or restored.
    public static func bubbleText(_ text: String, writtenBy stepID: String?) -> String {
        stepID == TaskStepPrompt.Step.extract.rawValue ? CodeBlockParser.escapingFences(text) : text
    }
}

extension TaskDestinationChoice {
    /// nil when the engine may not get a task's step. A server outside the local network never does.
    public init?(source: ModelEngineSource) {
        switch source {
        case .cloudPreset(.anthropic): self = .claude
        case .cloudPreset(.venice): self = .venice
        case .compatibleServer(isLocalNetwork: true): self = .localNetwork
        default: return nil
        }
    }

    /// Why a destination without a usable row is missing. `serverIsLocal` is nil when no server is configured.
    public func missingLock(serverIsLocal: Bool?) -> RemoteLock {
        guard self == .localNetwork else { return .missingKey }
        return serverIsLocal == false ? .serverNotLocal : .serverNotConfigured
    }
}

/// Why a task's remote step gave no answer, as plain values from the SDK's result.
public enum TaskKeptCause: Hashable, Sendable {
    /// No destination, or the chosen one is locked.
    case noTarget(RemoteLock?)
    case declined
    case breakerOpen(until: Date?)
    case emptyAnswer
    /// A refusal, a failure or a busy consent sheet, with the text a chat turn would show.
    case message(String)

    public func text(destination: TaskDestinationChoice, now: Date) -> String {
        switch self {
        case .noTarget(nil): TaskChatText.noRemoteChosen
        case .noTarget(let lock?): TaskChatText.remoteLocked(lock, destination: destination)
        case .declined: TaskChatText.declined
        case .breakerOpen(let until):
            TaskModeText.breakerOpen(destination: TaskChatText.name(of: destination), until: until, now: now)
        case .emptyAnswer: TaskChatText.emptyRemoteAnswer
        case .message(let text): text
        }
    }
}

/// What one step of a finished task left, as plain values.
public struct TaskStepFigures: Hashable, Sendable {
    public let hasOutput: Bool
    /// The remote call was made, answered or not.
    public let wasCalled: Bool
    public let isFromCache: Bool

    public init(hasOutput: Bool, wasCalled: Bool, isFromCache: Bool) {
        self.hasOutput = hasOutput
        self.wasCalled = wasCalled
        self.isFromCache = isFromCache
    }
}

/// How a task ended, for the chat's bubble and its one saved notice.
public struct TaskOutcomeFigures: Hashable, Sendable {
    public let plan: TaskChatText.Template
    public let completion: TaskChatText.Ending
    public let destination: TaskDestinationChoice
    public let isReviewed: Bool
    public let steps: [TaskStepFigures]
    public let keptCause: TaskKeptCause?

    public init(plan: TaskChatText.Template, completion: TaskChatText.Ending, destination: TaskDestinationChoice,
                isReviewed: Bool, steps: [TaskStepFigures], keptCause: TaskKeptCause?) {
        self.plan = plan
        self.completion = completion
        self.destination = destination
        self.isReviewed = isReviewed
        self.steps = steps
        self.keptCause = keptCause
    }

    private var finishedCount: Int { steps.filter(\.hasOutput).count }

    /// The answer is a draft no review replaced.
    public var showsNotReviewed: Bool {
        plan == .draftAndReview && finishedCount > 0 && !isReviewed
    }

    /// The counts, then why the second step was not remote and what was done instead, one per line.
    public func notice(now: Date) -> String {
        let sends = steps.filter { $0.wasCalled && !$0.isFromCache }.count
        var lines = [TaskChatText.summary(completion, finishedSteps: finishedCount, sendCount: sends,
                                          destination: TaskChatText.name(of: destination))]
        if let keptCause {
            // A stopped or failed fallback did not happen, so it is not announced.
            let instead = completion == .finished ? [TaskChatText.fallback(plan)] : []
            lines.append(AppLanguage.current.sentences(
                [keptCause.text(destination: destination, now: now)] + instead))
        }
        if plan == .diagnoseOutput, finishedCount == 1 {
            lines.append(TaskChatText.extractOnly)
        }
        return lines.joined(separator: "\n")
    }
}

extension TaskConsentSummary {
    /// `context` may imitate the question's label, so it is removed from `userMessage` by length, never searched for.
    public static func questionShare(userMessage: String, context: String, redactedInRequest: Int,
                                     redactedInItems: Int) -> (tokens: Int, redactedCount: Int) {
        let lead = "Context:\n" + context + "\n\nQuestion: "
        let asked = !context.isEmpty && userMessage.hasPrefix(lead) ? String(userMessage.dropFirst(lead.count))
            : userMessage
        return (estimatedTokens(asked), max(0, redactedInRequest - redactedInItems))
    }

    /// The SDK's estimate.
    public static func estimatedTokens(_ text: String) -> Int { TextTokenEstimate.tokens(in: text) }
}
