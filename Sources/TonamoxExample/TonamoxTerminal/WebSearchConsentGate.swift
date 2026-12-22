import Combine
import Foundation
import TonamoxCore

/// Asks for one chat web search on a sheet and suspends until the user answers. Fail-closed like `UIConsentGate`:
/// one request at a time, and cancelling the waiting task declines.
@MainActor
final class WebSearchConsentGate: ObservableObject, WebSearchApprover {
    struct Prompt: Identifiable {
        let id = UUID()
        let request: WebSearchApprovalRequest
    }

    static let shared = WebSearchConsentGate()

    @Published private(set) var pending: Prompt?
    private var continuation: CheckedContinuation<WebSearchApproval?, Never>?

    func approve(_ request: WebSearchApprovalRequest) async -> WebSearchApproval? {
        guard pending == nil, !Task.isCancelled else { return nil }
        let shown = Prompt(request: request)
        let id = shown.id
        let approved = await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                self.continuation = cont
                self.pending = shown
            }
        } onCancel: {
            Task { @MainActor in self.resolve(false, requestID: id) }
        }
        return approved
    }

    /// Called by the sheet with the id it shows; a stale id is ignored.
    func resolve(_ approved: Bool, requestID: UUID) {
        guard let pending, pending.id == requestID, let continuation else { return }
        self.pending = nil
        self.continuation = nil
        continuation.resume(returning: approved ? WebSearchApproval(accepting: pending.request) : nil)
    }

    func declinePending() {
        guard let pending else { return }
        resolve(false, requestID: pending.id)
    }
}
