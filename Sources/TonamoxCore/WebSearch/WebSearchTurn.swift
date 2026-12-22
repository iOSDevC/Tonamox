import Foundation

public enum WebSearchTurnResult: Sendable, Equatable {
    /// Search was off or no source was configured: nothing was asked and nothing was sent.
    case skipped
    /// The session ran; the log entry is nil when no request left the device (denied, empty query, cancelled
    /// before the first page).
    case searched(WebSearchOutcome, WebSearchLogEntry?)
}

/// One web search for one chat turn: a fresh ``WebSearchSession`` per call, so every turn asks for approval again.
public enum WebSearchTurn {
    public static func run(enabled: Bool, query: String, title: String,
                           configuration: WebSearchConfiguration?) async -> WebSearchTurnResult {
        guard enabled, let configuration else { return .skipped }
        let session = WebSearchSession(taskTitle: title, configuration: configuration)
        let outcome = await session.search(query)
        return .searched(outcome, await session.log.last)
    }
}
