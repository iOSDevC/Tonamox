import Foundation

/// A deterministic ``WebSearchSource`` for tests and fixtures: canned pages and scripted failures, no network code.
/// A query without a script gets `generatedPageCount` pages of three synthetic results on `example.test`.
public actor ScriptedWebSearchSource: WebSearchSource {
    public enum Reply: Sendable, Equatable {
        case results([WebSearchResult])
        case failure(String)
    }

    public struct SentRequest: Sendable, Equatable {
        public let query: String
        public let cursor: WebSearchCursor?
    }

    public struct ScriptedError: Error, Sendable, CustomStringConvertible {
        public let message: String
        public var description: String { message }
    }

    public static let defaultInfo = WebSearchSourceInfo(
        name: "Scripted", egress: "Nothing: canned results, no network request.")

    public nonisolated let info: WebSearchSourceInfo
    private let script: [String: [Reply]]
    private let generatedPageCount: Int

    /// Every `page` call, in order.
    public private(set) var sentRequests: [SentRequest] = []

    public init(info: WebSearchSourceInfo = ScriptedWebSearchSource.defaultInfo,
                script: [String: [Reply]] = [:], generatedPageCount: Int = 2) {
        self.info = info
        self.script = script
        self.generatedPageCount = max(generatedPageCount, 1)
    }

    public func page(query: String, cursor: WebSearchCursor?) async throws -> WebSearchPage {
        sentRequests.append(SentRequest(query: query, cursor: cursor))
        let index = cursor.flatMap { Int($0.token) } ?? 0
        let replies = script[query] ?? generatedReplies(for: query)
        guard replies.indices.contains(index) else { return WebSearchPage(results: [], next: nil) }
        let next = index + 1 < replies.count ? WebSearchCursor(token: String(index + 1)) : nil
        switch replies[index] {
        case .results(let results):
            return WebSearchPage(results: results, next: next)
        case .failure(let message):
            throw ScriptedError(message: message)
        }
    }

    private func generatedReplies(for query: String) -> [Reply] {
        (0..<generatedPageCount).map { .results(Self.generatedResults(query: query, page: $0)) }
    }

    /// Three results per page whose URLs are unique per query and page.
    public static func generatedResults(query: String, page: Int) -> [WebSearchResult] {
        let slug = String(query.lowercased().unicodeScalars.filter { $0.isASCII && $0.properties.isAlphabetic
            || ("0"..."9").contains($0) }.map(Character.init))
        return (1...3).compactMap { item in
            URL(string: "https://example.test/\(slug.isEmpty ? "q" : slug)/\(page + 1)/\(item)").map {
                WebSearchResult(title: "Result \(page + 1).\(item) for \(query)", url: $0,
                                snippet: "Synthetic snippet \(page + 1).\(item).")
            }
        }
    }
}
