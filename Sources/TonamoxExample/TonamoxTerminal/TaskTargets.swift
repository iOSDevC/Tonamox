import Foundation
import TerminalBridgeKit
import TonamoxCore

/// Where a task's second step may go: Claude, Venice or the compatible server while it is on the local network.
enum TaskTargets {
    struct DestinationRow: Identifiable {
        let choice: TaskDestinationChoice
        let lock: RemoteLock?
        var id: TaskDestinationChoice { choice }
    }

    /// What a remote step is sent with.
    struct Route {
        let target: RemoteTarget
        let maxTokens: Int
        var reasoning: RemoteReasoning?
        var temperature: Float?
    }

    enum Resolution {
        /// «Solo este iPhone».
        case device
        case locked(RemoteLock)
        case ready(Route)
    }

    /// The answer a remote step may write, before the model's reasoning allowance.
    static let answerTokens = 800

    static func presetID(of destination: TaskDestinationChoice) -> ProviderPresetID? {
        switch destination {
        case .claude: .anthropic
        case .venice: .venice
        case .device, .localNetwork: nil
        }
    }

    /// The menu's rows. `selected` stays listed, locked, when its key or server is gone.
    static func rows(_ remote: [RemoteChoiceRow], selected: TaskDestinationChoice) -> [DestinationRow] {
        let found = remote.compactMap { row in
            TaskDestinationChoice(source: row.choice.source).map { DestinationRow(choice: $0, lock: row.lock) }
        }
        let rows = [DestinationRow(choice: .device, lock: nil)] + found
        guard !rows.contains(where: { $0.choice == selected }) else { return rows }
        return rows + [DestinationRow(choice: selected, lock: missingLock(selected, in: remote))]
    }

    /// Read again before every step, so a key, a server or a permission removed meanwhile counts for the next one.
    static func resolve(_ destination: TaskDestinationChoice, policy: EscalationPolicy) -> Resolution {
        guard destination != .device else { return .device }
        #if DEBUG
        if let scenario = TaskScript.active { return TaskScript.resolution(scenario, policy: policy) }
        #endif
        let rows = RemoteTargets.rows(policy: policy)
        guard let row = rows.first(where: { TaskDestinationChoice(source: $0.choice.source) == destination }),
              case .remote(let kind) = row.choice.kind else { return .locked(missingLock(destination, in: rows)) }
        if let lock = row.lock { return .locked(lock) }
        do {
            let resolved = ReasoningControls.resolved(for: row.choice, level: ReplyEngines.reasoningSetting)
            let maxTokens = RemoteReplyEngine.requestMaxTokens(kind, planned: answerTokens + (resolved.allowance ?? 0))
            let target = try RemoteTargets.target(for: kind)
                .cappedForTask(answerTokens: maxTokens, keepRatio: policy.keepRatio)
            let temperature = ReplyEngines.chatSampling(for: row.choice).temperature.map(Float.init)
            return .ready(Route(target: target, maxTokens: maxTokens,
                                reasoning: ReasoningControls.remoteReasoning(resolved),
                                temperature: temperature ?? ReplyEngines.defaultTemperature))
        } catch RemoteReplyError.modelNotChosen {
            return .locked(.modelNotChosen)
        } catch {
            return .locked(missingLock(destination, in: rows))
        }
    }

    private static func missingLock(_ destination: TaskDestinationChoice, in rows: [RemoteChoiceRow]) -> RemoteLock {
        let found = rows.lazy.compactMap { row -> Bool? in
            guard case .compatibleServer(let isLocalNetwork) = row.choice.source else { return nil }
            return isLocalNetwork
        }
        return destination.missingLock(serverIsLocal: found.first)
    }

    // MARK: Plain values for the Kit's texts

    static func origin(_ source: Provenance) -> TaskEntryOrigin {
        switch source {
        case .user: .user
        case .local(let engine): .localEngine(engine)
        case .remote(let provider, let model):
            .remoteEngine(provider: ProviderPreset.preset(providerID: provider)?.displayName ?? provider, model: model)
        case .tool(let name): .tool(name)
        case .web(let source): .web(source)
        }
    }

    static func summary(_ plan: EgressPlan) -> TaskConsentSummary {
        let items = plan.manifest.map { entry in
            let inclusion: TaskConsentItem.Inclusion = switch entry.disposition {
            case .whole: .whole
            case .shortened: .shortened
            case .omitted: .omitted
            }
            return TaskConsentItem(
                producer: origin(entry.origin), isUntrusted: entry.labels.isUntrusted,
                isPrivate: entry.labels.isPrivate, isFramed: entry.isFramed, originalTokens: entry.originalTokens,
                sentTokens: entry.sentTokens, redactedCount: entry.redactedCount, disposition: inclusion)
        }
        let payload = plan.payload
        let question = TaskConsentSummary.questionShare(
            userMessage: payload.userMessage, context: plan.context, redactedInRequest: payload.redactedPIICount,
            redactedInItems: items.reduce(0) { $0 + $1.redactedCount })
        return TaskConsentSummary(
            destination: plan.destination.providerName, modelID: plan.destination.modelID,
            isLocalNetwork: plan.destination.isLocalNetwork, redactionEnabled: payload.redactionEnabled,
            questionTokens: question.tokens, questionRedactedCount: question.redactedCount,
            systemPromptTokens: payload.systemPrompt.map(TaskConsentSummary.estimatedTokens), items: items,
            totalTokens: payload.estimatedInputTokens)
    }
}
