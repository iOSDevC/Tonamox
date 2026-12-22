import Foundation

/// A value about the last reply that only that reply may write. A reply cut off by a timeout can finish in the
/// background after the next one started; its late write must not land on the next reply's slot.
public struct LatestReplySlot<Wrapped: Sendable>: Sendable {
    public private(set) var latest: Wrapped?
    private var currentReply = UUID()

    public init() {}

    /// Starts a reply: clears the slot and returns the token that reply writes with.
    public mutating func begin() -> UUID {
        currentReply = UUID()
        latest = nil
        return currentReply
    }

    /// Ignored unless `reply` is still the latest reply begun.
    public mutating func publish(_ newValue: Wrapped?, for reply: UUID) {
        guard reply == currentReply else { return }
        latest = newValue
    }
}
