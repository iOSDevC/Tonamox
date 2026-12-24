#if DEBUG
import Foundation
import TonamoxCore

/// `-tnxTaskScript <scenario>`: a task's remote step is answered in the app and the echo engine counts as local.
enum TaskScript {
    enum Scenario: String {
        case answers = "ok"
        case error401
        case timeout
        /// Answers after 10 seconds.
        case slow
        case empty
        case noTarget
        /// Two remote steps under one approval.
        case twoCalls
        /// The same steps with an approval for one, so the second asks again.
        case limit

        /// The plan it runs and the remote calls its approval covers; nil for the message's own.
        var planned: (template: TaskTemplate, remoteCalls: Int)? {
            switch self {
            case .twoCalls: (TaskScript.twoRemoteSteps, 2)
            case .limit: (TaskScript.twoRemoteSteps, 1)
            case .answers, .error401, .timeout, .slow, .empty, .noTarget: nil
            }
        }
    }

    /// The step with the longer instructions goes first, so an approval sized on it also covers the second.
    private static let twoRemoteSteps = TaskTemplate(
        plan: OrchestrationPlan(steps: [
            PlanStep(id: "borrador", role: .draft, inputs: []),
            PlanStep(id: "respuesta", role: .answer, engine: .localWithHandoff, inputs: [.output(of: "borrador")],
                     allowsEgress: true),
            PlanStep(id: "revision", role: .review, engine: .localWithHandoff, inputs: [.output(of: "borrador")],
                     allowsEgress: true)
        ]),
        fallbacks: ["revision": .keepPrevious("borrador")])

    static let active: Scenario? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "-tnxTaskScript"), flag + 1 < arguments.count else { return nil }
        return Scenario(rawValue: arguments[flag + 1])
    }()

    static func resolution(_ scenario: Scenario, policy: EscalationPolicy) -> TaskTargets.Resolution {
        guard scenario != .noTarget else { return .device }
        let target = RemoteTarget(provider: ScriptedProvider(ending: scenario,
                                                             answer: EchoReplyEngine.echoReply(for: "ls")),
                                  modelID: "script-1", contextLength: nil, origin: .localNetwork(.llamaServer))
        let maxTokens = TaskTargets.answerTokens
        return .ready(TaskTargets.Route(
            target: target.cappedForTask(answerTokens: maxTokens, keepRatio: policy.keepRatio), maxTokens: maxTokens))
    }

    nonisolated private struct ScriptedProvider: RemoteLLMProvider {
        let ending: Scenario
        let answer: String
        let id = "script"
        let displayName = "script"
        let retentionNote = ""

        func stream(_ request: RemoteRequest) -> AsyncThrowingStream<RemoteEvent, Error> {
            let ending = ending
            let answer = answer
            return AsyncThrowingStream { continuation in
                let producer = Task {
                    do {
                        if ending == .slow { try await Task.sleep(for: .seconds(10)) }
                        if ending == .error401 { throw TonamoxError.remoteFailed(401, "") }
                        if ending == .timeout { throw URLError(.timedOut) }
                        if ending != .empty { continuation.yield(.token(answer)) }
                        continuation.yield(.usage(TokenUsage(inputTokens: 120, outputTokens: 12)))
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: error)
                    }
                }
                continuation.onTermination = { _ in producer.cancel() }
            }
        }
    }
}
#endif
