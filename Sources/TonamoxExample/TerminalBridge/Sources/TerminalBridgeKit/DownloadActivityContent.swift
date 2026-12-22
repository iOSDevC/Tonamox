import Foundation

/// What the download Live Activity shows: the ActivityKit content state, kept free of ActivityKit so it is tested here.
public struct DownloadActivityContent: Codable, Hashable, Sendable {
    public enum Stage: String, Codable, Hashable, Sendable, CaseIterable {
        case downloading
        case waitingForNetwork
        case paused
        case verifying
        case finished
        case failed
        case cancelled

        /// A download that no longer moves; its activity is ended.
        public var isFinal: Bool {
            switch self {
            case .finished, .failed, .cancelled: true
            case .downloading, .waitingForNetwork, .paused, .verifying: false
            }
        }

        /// A state that moves on its own, so a missing update means the app is suspended; a paused or Wi-Fi-waiting
        /// download gets no updates and must keep its words.
        public var expectsUpdates: Bool {
            switch self {
            case .downloading, .verifying: true
            case .waitingForNetwork, .paused, .finished, .failed, .cancelled: false
            }
        }
    }

    public var name: String
    /// «GGUF» or «MLX».
    public var format: String
    public var done: Int64
    /// 0 until the server reported the size.
    public var total: Int64
    public var state: Stage
    /// Why it failed, for `.failed`.
    public var message: String?

    public init(name: String, format: String, done: Int64, total: Int64, state: Stage, message: String? = nil) {
        self.name = name
        self.format = format
        self.done = done
        self.total = total
        self.state = state
        self.message = message
    }

    /// Done over total, from 0 to 1; `nil` while the size is unknown.
    public var fraction: Double? {
        guard total > 0 else { return state == .finished ? 1 : nil }
        return min(max(Double(done) / Double(total), 0), 1)
    }
}

/// How long the activity stays and when it reads as stale.
public enum DownloadActivityPolicy {
    /// No push server moves a suspended app's activity, so an update older than this reads «En segundo plano».
    public static let staleAfter: TimeInterval = 60

    /// When `state`'s activity reads as stale: `staleAfter` from `now` while it should move, never otherwise.
    public static func staleDate(for state: DownloadActivityContent.Stage, now: Date) -> Date? {
        state.expectsUpdates ? now.addingTimeInterval(staleAfter) : nil
    }

    /// When an ended activity leaves the Lock Screen: `nil` at once, else after the delay.
    public static func dismissalDelay(for state: DownloadActivityContent.Stage) -> TimeInterval? {
        switch state {
        case .finished: 5 * 60
        case .failed: 30 * 60
        case .cancelled, .downloading, .waitingForNetwork, .paused, .verifying: nil
        }
    }
}
