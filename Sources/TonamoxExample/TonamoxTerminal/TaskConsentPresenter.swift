import Foundation
import TerminalBridgeKit
import TonamoxCore

/// Shows a task's consent question on the app's one consent sheet.
@MainActor
final class TaskConsentPresenter: TaskConsentGate {
    private let consent: UIConsentGate
    private let onChange: (TaskChatText.StepState) -> Void

    init(consent: UIConsentGate, onChange: @escaping (TaskChatText.StepState) -> Void) {
        self.consent = consent
        self.onChange = onChange
    }

    func requestConsent(_ request: TaskConsentRequest) async -> EgressConsentResult {
        // The gate would decline a second request, and the user declined nothing.
        guard !consent.hasActiveRequest else { return .notAsked }
        onChange(.awaitingApproval)
        let isApproved = await consent.requestConsent(
            target: request.target, preview: request.egress.payload.compression, offer: request.offer,
            disclosures: [Self.scope(of: request)] + TaskConsentText.lines(TaskTargets.summary(request.egress)),
            approveTitle: request.isTainted ? TaskModeText.approveCall : TaskModeText.approveTask)
        if isApproved { onChange(.sending) }
        return isApproved ? .approved : .declined
    }

    /// What an approval covers.
    private static func scope(of request: TaskConsentRequest) -> String {
        guard !request.isTainted, let allowance = request.allowance else { return TaskModeText.taintedNeedsApproval }
        let figures = TaskAllowanceFigures(
            approvedTokens: allowance.approvedTokens, usedTokens: allowance.usedTokens,
            approvedCostUSD: allowance.approvedCostUSD, usedCostUSD: allowance.usedCostUSD)
        let destination = request.target.provider.displayName
        return request.isLimitReached ? TaskModeText.limitReached(figures, destination: destination)
            : TaskModeText.approval(figures, destination: destination)
    }
}
