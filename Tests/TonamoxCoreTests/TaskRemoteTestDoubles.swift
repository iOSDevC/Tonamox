import Foundation
@testable import TonamoxCore

extension HybridEscalator {
    /// Routes as if the network were up or down, whatever the test host's is.
    static func connected(_ isConnected: Bool = true, ledger: CostLedger = CostLedger()) -> HybridEscalator {
        let escalator = HybridEscalator(ledger: ledger)
        escalator.isOnline = { isConnected }
        return escalator
    }
}

/// Remote provider that keeps every request and plays one script per call; the last script repeats.
final class ScriptedTaskProvider: RemoteLLMProvider, @unchecked Sendable {
    enum Script {
        case answer(String)
        case fail(any Error)
        case failAfterOutput(any Error)
        /// Streams output, then cancels the calling task and fails.
        case cancelAfterOutput(any Error)
        /// Cancels the calling task and fails before any output.
        case cancelBeforeOutput(any Error)
    }

    let id: String
    let displayName = "Scripted"
    let retentionNote = "test"
    private let lock = NSLock()
    private var scripts: [Script]
    private var received: [RemoteRequest] = []

    init(id: String = "test.scripted", _ scripts: Script...) {
        self.id = id
        self.scripts = scripts.isEmpty ? [.answer("REMOTE")] : scripts
    }

    var requests: [RemoteRequest] { lock.withLock { received } }
    var calls: Int { requests.count }
    var sentText: String {
        requests.map { ($0.system ?? "") + $0.messages.compactMap { $0["content"] }.joined() }.joined(separator: "\n")
    }

    func stream(_ request: RemoteRequest) -> AsyncThrowingStream<RemoteEvent, Error> {
        let script = lock.withLock {
            received.append(request)
            return scripts.count > 1 ? scripts.removeFirst() : scripts[0]
        }
        var step = 0
        return AsyncThrowingStream(unfolding: {
            step += 1
            switch (script, step) {
            case (.answer(let text), 1): return .token(text)
            case (.answer, 2): return .usage(TokenUsage(inputTokens: 5, outputTokens: 7))
            case (.answer, _): return nil
            case (.fail(let error), _): throw error
            case (.failAfterOutput, 1), (.cancelAfterOutput, 1): return .token("partial")
            case (.failAfterOutput(let error), _): throw error
            case (.cancelAfterOutput(let error), _), (.cancelBeforeOutput(let error), _):
                withUnsafeCurrentTask { $0?.cancel() }
                throw error
            }
        })
    }
}

/// Answers every request alike and records it with what had been sent by then.
@MainActor
final class RecordingTaskGate: TaskConsentGate {
    var answer: EgressConsentResult
    /// Runs while the question is up.
    var whileAsking: @MainActor () -> Void = {}
    private(set) var requests: [TaskConsentRequest] = []

    init(_ answer: EgressConsentResult = .approved) { self.answer = answer }

    func requestConsent(_ request: TaskConsentRequest) async -> EgressConsentResult {
        requests.append(request)
        whileAsking()
        return answer
    }
}

/// Local engine that plays one script per run; the last one repeats.
actor ScriptedTaskExecutor: StepExecutor {
    enum Script {
        case reply(StepExecution)
        case fail(any Error)
    }

    struct Run: Equatable {
        let stepID: TaskStepID
        let inputs: [String]
        let question: String
    }

    private var scripts: [Script]
    private(set) var runs: [Run] = []

    init(_ scripts: [Script]) { self.scripts = scripts }

    init(replies: String...) {
        scripts = replies.map { .reply(StepExecution(text: $0, engine: "fake-local")) }
    }

    func run(_ step: PlanStep, inputs: [TaskEntry], question: String) async throws -> StepExecution {
        runs.append(Run(stepID: step.id, inputs: inputs.map(\.text), question: question))
        switch scripts.count > 1 ? scripts.removeFirst() : scripts[0] {
        case .reply(let execution): return execution
        case .fail(let error): throw error
        }
    }
}
