import Foundation

/// One search's results, built after every page was fetched.
public struct WebSearchDigest: Sendable, Equatable {
    /// The query as sent (redacted and capped).
    public let query: String
    /// Deduplicated http(s) results, in page order.
    public let results: [WebSearchResult]
    /// The leading part of `results` that `rendered` holds; the model never sees the rest.
    public let shownResults: [WebSearchResult]
    public let pagesFetched: Int
    public let singlePageSource: Bool
    /// The framed text for a model: a trusted header, then the results as an untrusted block.
    public let rendered: String
}

public enum WebSearchOutcome: Sendable, Equatable {
    case results(WebSearchDigest)
    /// The user denied web search for this task, or denied a new allowance.
    case notApproved
    case emptyQuery
    /// Sanitized, shortened reason; the provider's text is untrusted.
    case failed(String)
}

public enum WebSearchBudgetState: Sendable, Equatable {
    case unapproved
    case active(remaining: Int)
    /// The allowance is spent; the next search asks again.
    case needsApproval
    case declined
}

/// One entry per search that left the device, including failed and partial ones.
public struct WebSearchLogEntry: Sendable, Equatable {
    public let date: Date
    /// The query as sent, after redaction.
    public let query: String
    public let sourceName: String
    public let egress: String
    public let pagesRequested: Int
    public let pagesFetched: Int
    /// The source had no second page; the search continued with one.
    public let singlePageSource: Bool
    public let resultCount: Int
    public let duplicatesRemoved: Int
    /// Results without an http(s) URL.
    public let droppedResults: Int
    public let redactions: Int
    /// 1 for the task's first approval, then one more per new allowance.
    public let approvalIndex: Int
    public let error: String?

    // Configured once and never mutated, so sharing it across threads is safe.
    nonisolated(unsafe) private static let timestampFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    /// One line for a task log.
    public var logLine: String {
        var parts = [
            Self.timestampFormatter.string(from: date),
            "source \(sourceName)",
            "approval \(approvalIndex)",
            "query \"\(query)\"",
            "pages \(pagesFetched)/\(pagesRequested)",
            "results \(resultCount)",
        ]
        if singlePageSource { parts.append("single-page source") }
        if duplicatesRemoved > 0 { parts.append("duplicates \(duplicatesRemoved)") }
        if droppedResults > 0 { parts.append("dropped \(droppedResults)") }
        if redactions > 0 { parts.append("redactions \(redactions)") }
        if let error { parts.append("error \(error)") }
        return parts.joined(separator: " · ")
    }
}
