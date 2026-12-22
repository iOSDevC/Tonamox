import Foundation

/// What the user is asked to approve for one task: the source, what leaves the device, the search limit and the pages
/// fetched per search.
public struct WebSearchApprovalRequest: Sendable, Equatable {
    public enum Reason: Sendable, Equatable {
        /// The task's first search.
        case taskStart
        /// The current allowance is spent; `searchesSoFar` counts every search in the task.
        case limitReached(searchesSoFar: Int)
    }

    public let taskTitle: String
    public let info: WebSearchSourceInfo
    public let searchLimit: Int
    public let pagesPerSearch: Int
    public let reason: Reason
    /// The search that opened this prompt, exactly as it will be sent (redacted and capped); nil when the caller
    /// did not set it.
    public let query: String?

    /// Session-written, unlike `info.egress`: the user must know the model, not they, writes the queries.
    public var queryDisclosure: String { Self.modelWrittenQueries }

    public static let modelWrittenQueries = "The model writes each search query. A query can contain text from your "
        + "documents, past tasks or earlier web results; emails, phone numbers and keys are redacted, other details "
        + "are not."

    public init(taskTitle: String, info: WebSearchSourceInfo, searchLimit: Int, pagesPerSearch: Int, reason: Reason,
                query: String? = nil) {
        self.taskTitle = taskTitle
        self.info = info
        self.searchLimit = searchLimit
        self.pagesPerSearch = pagesPerSearch
        self.reason = reason
        self.query = query
    }
}

/// The user's yes. `sourceName` must match the session's source, or the answer counts as a denial; `pagesPerSearch`
/// below 2 is raised to 2.
public struct WebSearchApproval: Sendable, Equatable {
    public let searchLimit: Int
    public let pagesPerSearch: Int
    public let sourceName: String

    public init(searchLimit: Int, pagesPerSearch: Int, sourceName: String) {
        self.searchLimit = searchLimit
        self.pagesPerSearch = pagesPerSearch
        self.sourceName = sourceName
    }

    /// Accepts the request as proposed.
    public init(accepting request: WebSearchApprovalRequest) {
        self.init(searchLimit: request.searchLimit, pagesPerSearch: request.pagesPerSearch,
                  sourceName: request.info.name)
    }
}

/// Asks the user to approve web search for a task. Tonamox ships no presenting conformer; the app shows the request.
@MainActor
public protocol WebSearchApprover: Sendable {
    /// Return nil to deny. A denial holds for the rest of the task.
    func approve(_ request: WebSearchApprovalRequest) async -> WebSearchApproval?
}

/// The fail-closed default: never approves.
public struct DenyingWebSearchApprover: WebSearchApprover {
    nonisolated public init() {}
    public func approve(_ request: WebSearchApprovalRequest) async -> WebSearchApproval? { nil }
}

public struct WebSearchLimits: Sendable, Equatable {
    /// Searches per approval; reaching it asks again.
    public let searchLimit: Int
    /// Result pages fetched per search, all counted as one search; at least 2.
    public let pagesPerSearch: Int
    public let maxResultsPerPage: Int
    public let maxRenderedResults: Int
    /// Unicode scalars of rendered results, before the preamble and boundary lines.
    public let maxOutputScalars: Int
    /// Unicode scalars of the query as sent.
    public let maxQueryScalars: Int

    public init(searchLimit: Int, pagesPerSearch: Int, maxResultsPerPage: Int, maxRenderedResults: Int,
                maxOutputScalars: Int, maxQueryScalars: Int) {
        self.searchLimit = max(searchLimit, 1)
        self.pagesPerSearch = max(pagesPerSearch, WebSearchSession.minimumPagesPerSearch)
        self.maxResultsPerPage = max(maxResultsPerPage, 1)
        self.maxRenderedResults = max(maxRenderedResults, 1)
        self.maxOutputScalars = max(maxOutputScalars, 200)
        self.maxQueryScalars = max(maxQueryScalars, 1)
    }

    /// The proposal for agents: 5 searches per approval, 2 pages, 10 results per page, 8 shown, 1,600 scalars,
    /// 256-scalar queries.
    public static let agentDefault = WebSearchLimits(
        searchLimit: 5, pagesPerSearch: 2, maxResultsPerPage: 10, maxRenderedResults: 8,
        maxOutputScalars: 1_600, maxQueryScalars: 256)

    /// One chat turn: a single search (so each turn asks again), 2 pages, 10 results per page, 6 shown, 1,600
    /// scalars, 256-scalar queries.
    public static let chatTurn = WebSearchLimits(
        searchLimit: 1, pagesPerSearch: 2, maxResultsPerPage: 10, maxRenderedResults: 6,
        maxOutputScalars: 1_600, maxQueryScalars: 256)
}

/// What a host hands to a task that may search the web.
public struct WebSearchConfiguration: Sendable {
    public let source: any WebSearchSource
    public let approver: any WebSearchApprover
    public let limits: WebSearchLimits

    public init(source: any WebSearchSource, approver: any WebSearchApprover,
                limits: WebSearchLimits = .agentDefault) {
        self.source = source
        self.approver = approver
        self.limits = limits
    }
}
