import Foundation

/// Who answers the searches and what leaves the device. Shown in the approval and copied into every log entry.
public struct WebSearchSourceInfo: Sendable, Equatable {
    public let name: String
    /// Plain text for the user, for example "The search query and your IP address are sent to example.com."
    public let egress: String
    public let retentionNote: String?

    public init(name: String, egress: String, retentionNote: String? = nil) {
        self.name = name
        self.egress = egress
        self.retentionNote = retentionNote
    }
}

/// One hit as the source returned it: nothing here is trusted.
public struct WebSearchResult: Sendable, Equatable {
    public let title: String
    public let url: URL
    public let snippet: String

    public init(title: String, url: URL, snippet: String) {
        self.title = title
        self.url = url
        self.snippet = snippet
    }
}

/// Opaque position of the next result page; offset-based and token-based providers both fit.
public struct WebSearchCursor: Sendable, Hashable {
    public let token: String

    public init(token: String) {
        self.token = token
    }
}

public struct WebSearchPage: Sendable, Equatable {
    public let results: [WebSearchResult]
    /// nil when the source has no further page for the query.
    public let next: WebSearchCursor?

    public var hasMore: Bool { next != nil }

    public init(results: [WebSearchResult], next: WebSearchCursor?) {
        self.results = results
        self.next = next
    }
}

/// A web-search provider. Each `page` call is one request off the device; the first page passes a nil cursor.
/// Callers go through ``WebSearchSession``, which enforces approval, the per-task limit and the page policy.
public protocol WebSearchSource: Sendable {
    var info: WebSearchSourceInfo { get }
    func page(query: String, cursor: WebSearchCursor?) async throws -> WebSearchPage
}
