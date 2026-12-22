/// Time an attempt spends with the app active: spans while it is inactive (a call) or in the background do not
/// count, because `ContinuousClock` keeps advancing through them.
public struct ProbeActiveClock: Sendable, Equatable {
    public let start: ContinuousClock.Instant
    private var pausedSince: ContinuousClock.Instant?
    private var pausedTotal: Duration = .zero
    /// False once any span was paused: LocalLLMClient parks the decode while the app is not active, and the
    /// engine's stats count that gap, so its perf figures would not describe the model.
    public private(set) var measuresPerf = true

    /// `paused` for an attempt that starts while the app is not active.
    public init(start: ContinuousClock.Instant, paused: Bool = false) {
        self.start = start
        pausedSince = paused ? start : nil
        measuresPerf = !paused
    }

    public var isPaused: Bool { pausedSince != nil }

    /// Idempotent: `.inactive` followed by `.background` is one span.
    public mutating func pause(at instant: ContinuousClock.Instant) {
        guard pausedSince == nil else { return }
        pausedSince = max(instant, start)
        measuresPerf = false
    }

    public mutating func resume(at instant: ContinuousClock.Instant) {
        guard let since = pausedSince else { return }
        pausedTotal += max(.zero, instant - since)
        pausedSince = nil
    }

    public func elapsed(at now: ContinuousClock.Instant) -> Duration {
        let open = pausedSince.map { max(.zero, now - $0) } ?? .zero
        return max(.zero, now - start - pausedTotal - open)
    }
}

/// The two time limits of a battery attempt, in active time.
public enum ProbeTimeLimit {
    /// `firstDeltaAt` is the active time of the first delta; before it only `firstDeltaLimit` applies.
    public static func isPast(elapsed: Duration, firstDeltaAt: Duration?, replyLimit: Duration,
                              firstDeltaLimit: Duration) -> Bool {
        if let firstDeltaAt { return elapsed - firstDeltaAt > replyLimit }
        return elapsed > firstDeltaLimit
    }
}
