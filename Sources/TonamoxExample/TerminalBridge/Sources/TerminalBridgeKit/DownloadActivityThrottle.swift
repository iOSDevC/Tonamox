import Foundation

/// Lets a Live Activity update through at most every 2 s and only when the fraction moved by 1 % or more; a change of
/// state (paused, waiting, verifying, finished…) or of download always passes. ActivityKit budgets updates, and a
/// progress callback fires many times a second.
public struct DownloadActivityThrottle: Sendable {
    public static let minimumInterval: TimeInterval = 2
    public static let minimumStep = 0.01

    private var last: (content: DownloadActivityContent, at: Date)?

    public init() {}

    public mutating func admits(_ content: DownloadActivityContent, now: Date) -> Bool {
        guard let last else {
            self.last = (content, now)
            return true
        }
        let changedState = last.content.state != content.state || last.content.name != content.name
        let step = abs((content.fraction ?? 0) - (last.content.fraction ?? 0))
        let sizeAppeared = last.content.total == 0 && content.total > 0
        guard changedState || sizeAppeared
                || (now.timeIntervalSince(last.at) >= Self.minimumInterval && step >= Self.minimumStep) else {
            return false
        }
        self.last = (content, now)
        return true
    }

    /// Forgets the last update, so the next download's first update passes.
    public mutating func reset() {
        last = nil
    }
}
