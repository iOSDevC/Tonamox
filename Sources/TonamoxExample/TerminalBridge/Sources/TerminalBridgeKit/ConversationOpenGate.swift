import Foundation

/// Decides whether a history open may still land. The load waits behind earlier store work, so a switch or delete
/// made after the tap must win: otherwise a deleted conversation reopens and is saved again, or a new chat is replaced.
public struct ConversationOpenGate: Sendable {
    private var pending: (token: Int, id: UUID)?
    private var lastToken = 0

    public init() {}

    /// The conversation an open is still loading.
    public var pendingID: UUID? { pending?.id }

    /// A newer open supersedes the one still pending.
    public mutating func begin(_ id: UUID) -> Int {
        lastToken += 1
        pending = (lastToken, id)
        return lastToken
    }

    /// New, temporary, delete-all and any swap on screen drop the pending open.
    public mutating func cancel() {
        pending = nil
    }

    /// Deleting another row leaves the pending open alone.
    public mutating func cancel(ifOpening id: UUID) {
        if pending?.id == id { pending = nil }
    }

    /// True once, for the open still pending; the load then swaps its conversation in.
    public mutating func claim(_ token: Int) -> Bool {
        guard pending?.token == token else { return false }
        pending = nil
        return true
    }
}
