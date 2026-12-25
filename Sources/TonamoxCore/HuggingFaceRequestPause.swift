import Foundation

/// When a model search may ask Hugging Face again after a 429: it waits for the reset, retries once by itself, and
/// leaves any further try to the user. A value type with the time passed in, so a view model only stores it.
///
/// ```swift
/// let round = pause.round
/// // … a request started in `round` answered 429:
/// pause.recordRateLimit(startedIn: round, retryAfter: 249, now: .now)
/// // … at `pause.retryDate`:
/// if pause.resume(now: .now) { /* ask again for what is pending */ }
/// ```
public struct HuggingFaceRequestPause: Sendable, Equatable {
    public enum State: Sendable, Equatable {
        case open
        /// Waiting to retry by itself. `isExact` is `false` when the server gave no time.
        case waiting(until: Date, isExact: Bool)
        /// The automatic retry was limited too: only ``restart()`` asks again.
        case stopped
    }

    public private(set) var phase = State.open
    /// Grows each time a pause ends. Tag requests with it: a 429 from an earlier round says nothing
    /// about this one. Also a key to restart pending work, e.g. in `task(id:)`.
    public private(set) var round = 0
    private var resumedAt: Date?

    /// The server counts whole seconds, so asking at the exact reset can still land in the old window.
    static let margin: TimeInterval = 1

    public init() {}

    public var allowsRequests: Bool { phase == .open }

    public var retryDate: Date? {
        if case .waiting(let date, _) = phase { return date }
        return nil
    }

    /// Several requests in flight answer 429 together: only the first one counts.
    public mutating func recordRateLimit(startedIn requestRound: Int, retryAfter: TimeInterval?, now: Date) {
        guard requestRound == round, allowsRequests else { return }
        if let resumedAt, now.timeIntervalSince(resumedAt) < HuggingFaceRateLimit.window {
            phase = .stopped
            return
        }
        let wait = (retryAfter ?? HuggingFaceRateLimit.window) + Self.margin
        phase = .waiting(until: now.addingTimeInterval(wait), isExact: retryAfter != nil)
    }

    /// The automatic retry. `false`, changing nothing, before ``retryDate`` or when none is due.
    public mutating func resume(now: Date) -> Bool {
        guard let retryDate, now >= retryDate else { return false }
        open()
        resumedAt = now
        return true
    }

    /// A new search or "Try again": forgets the wait and allows one automatic retry again.
    public mutating func restart() {
        if !allowsRequests { open() }
        resumedAt = nil
    }

    private mutating func open() {
        phase = .open
        round += 1
    }
}
