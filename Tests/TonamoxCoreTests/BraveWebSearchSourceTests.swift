import Foundation
import Synchronization
import Testing
@testable import TonamoxCore

@Suite("BraveWebSearchSource")
struct BraveWebSearchSourceTests {
    private static let fakeKey = "BSA-test-key-not-real-0123456789"

    // MARK: Request shape

    @Test func firstPageRequestHasDocumentedShape() async throws {
        let stub = BraveStub(.json(Self.fixture(more: true)))
        _ = try await stub.source().page(query: "swift testing", cursor: nil)
        let request = try #require(stub.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.path == "/res/v1/web/search")
        #expect(request.value(forHTTPHeaderField: "X-Subscription-Token") == Self.fakeKey)
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
        let items = Self.queryItems(request)
        #expect(items["q"] == "swift testing")
        #expect(items["count"] == "10")
        #expect(items["offset"] == "0")
        #expect(items["text_decorations"] == "false")
    }

    @Test func cursorMapsToOffsetPageIndex() async throws {
        let stub = BraveStub(.json(Self.fixture(more: true)))
        let page = try await stub.source().page(query: "q", cursor: WebSearchCursor(token: "1"))
        #expect(Self.queryItems(try #require(stub.requests.first))["offset"] == "1")
        #expect(page.next == WebSearchCursor(token: "2"))
    }

    @Test func queryIsPercentEncoded() async throws {
        let stub = BraveStub(.json(Self.fixture(more: false)))
        let query = "año & c++ #1 a=b?"
        _ = try await stub.source().page(query: query, cursor: nil)
        let url = try #require(stub.requests.first?.url)
        let raw = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedQuery)
        #expect(raw.contains("q=a%C3%B1o%20%26%20c%2B%2B%20%231%20a%3Db%3F"))
        #expect(Self.queryItems(try #require(stub.requests.first))["q"] == query)
    }

    @Test func resultsPerPageIsClampedToDocumentedRange() async throws {
        let stub = BraveStub(.json(Self.fixture(more: false)))
        _ = try await stub.source(resultsPerPage: 50).page(query: "q", cursor: nil)
        _ = try await stub.source(resultsPerPage: 0).page(query: "q", cursor: nil)
        #expect(stub.requests.map { Self.queryItems($0)["count"] } == ["20", "1"])
    }

    @Test func keyIsReadForEveryRequest() async throws {
        let stub = BraveStub(.json(Self.fixture(more: true)))
        let reads = Mutex(0)
        let source = stub.source(apiKey: {
            reads.withLock { $0 += 1 }
            return Self.fakeKey
        })
        _ = try await source.page(query: "q", cursor: nil)
        _ = try await source.page(query: "q", cursor: WebSearchCursor(token: "1"))
        #expect(reads.withLock { $0 } == 2)
    }

    @Test func responsesAreNotLeftInTheURLCache() async throws {
        let stub = BraveStub(.json(Self.fixture(more: false)))
        let cache = URLCache(memoryCapacity: 1 << 20, diskCapacity: 0)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [BraveStubProtocol.self]
        configuration.urlCache = cache
        let source = stub.source(session: URLSession(configuration: configuration))
        _ = try await source.page(query: "q", cursor: nil)
        let request = try #require(stub.requests.first)
        #expect(cache.cachedResponse(for: request) == nil)
    }

    @Test func defaultSessionKeepsNoCacheOrCookies() {
        let configuration = BraveWebSearchSource(apiKey: { nil }).session.configuration
        #expect(configuration.urlCache == nil)
        #expect(configuration.httpCookieStorage == nil)
        #expect(configuration.httpShouldSetCookies == false)
        #expect(configuration.httpCookieAcceptPolicy == .never)
        #expect(configuration.requestCachePolicy == .reloadIgnoringLocalCacheData)
    }

    // MARK: Parsing

    @Test func parsesDocumentedResponse() async throws {
        let stub = BraveStub(.json(Self.fixture(more: true)))
        let page = try await stub.source().page(query: "q", cursor: nil)
        #expect(page.results.count == 2)
        #expect(page.results.first == WebSearchResult(
            title: "Swift Testing", url: URL(string: "https://developer.apple.com/xcode/swift-testing/")!,
            snippet: "Write tests with expressive APIs."))
        #expect(page.next == WebSearchCursor(token: "1"))
    }

    @Test func noMoreResultsMeansNoNextCursor() async throws {
        let stub = BraveStub(.json(Self.fixture(more: false)))
        #expect(try await stub.source().page(query: "q", cursor: nil).next == nil)
    }

    @Test func lastDocumentedPageHasNoNextCursor() async throws {
        let stub = BraveStub(.json(Self.fixture(more: true)))
        let page = try await stub.source().page(query: "q", cursor: WebSearchCursor(token: "9"))
        #expect(page.next == nil)
        #expect(Self.queryItems(try #require(stub.requests.first))["offset"] == "9")
    }

    @Test func emptyResultsAndMissingWebBlock() async throws {
        let empty = BraveStub(.json(#"{"type":"search","query":{"more_results_available":false},"web":{"results":[]}}"#))
        #expect(try await empty.source().page(query: "q", cursor: nil).results.isEmpty)
        let missing = BraveStub(.json(#"{"type":"search","query":{"original":"q"}}"#))
        let page = try await missing.source().page(query: "q", cursor: nil)
        #expect(page.results.isEmpty)
        #expect(page.next == nil)
    }

    @Test func htmlIsStrippedFromTitlesAndSnippets() async throws {
        let body = #"""
            {"web":{"results":[{"title":"Tom &amp; Jerry <strong>cartoon</strong>",
            "url":"https://example.com/a",
            "description":"It&#39;s <strong>fun</strong> &lt;3 &quot;yes&quot;&#x21;<br>next   line &nbsp;end"}]}}
            """#
        let page = try await BraveStub(.json(body)).source().page(query: "q", cursor: nil)
        let result = try #require(page.results.first)
        #expect(result.title == "Tom & Jerry cartoon")
        #expect(result.snippet == "It's fun <3 \"yes\"! next line end")
    }

    @Test func nonWebURLsAreDropped() async throws {
        let body = #"""
            {"web":{"results":[
            {"title":"ftp","url":"ftp://example.com/file","description":""},
            {"title":"js","url":"javascript:alert(1)","description":""},
            {"title":"relative","url":"/relative/path","description":""},
            {"title":"no url","description":""},
            {"title":"","url":"http://example.org/ok","description":"kept"}]}}
            """#
        let page = try await BraveStub(.json(body)).source().page(query: "q", cursor: nil)
        #expect(page.results.map(\.url.absoluteString) == ["http://example.org/ok"])
        #expect(page.results.first?.title == "example.org")
    }

    @Test func malformedJSONThrows() async {
        let stub = BraveStub(.json("<html>not json</html>"))
        await #expect(throws: BraveWebSearchError.malformedResponse) {
            _ = try await stub.source().page(query: "q", cursor: nil)
        }
    }

    // MARK: Refusals before any request

    @Test(arguments: [nil, "", "   \n"])
    func missingKeySendsNothing(key: String?) async {
        let stub = BraveStub(.json(Self.fixture(more: false)))
        await #expect(throws: BraveWebSearchError.missingKey) {
            _ = try await stub.source(apiKey: { key }).page(query: "q", cursor: nil)
        }
        #expect(stub.requests.isEmpty)
    }

    @Test func invalidQueriesAndCursorsSendNothing() async {
        let stub = BraveStub(.json(Self.fixture(more: false)))
        let source = stub.source()
        await #expect(throws: BraveWebSearchError.emptyQuery) { _ = try await source.page(query: "  ", cursor: nil) }
        await #expect(throws: BraveWebSearchError.queryTooLong) {
            _ = try await source.page(query: String(repeating: "a", count: 601), cursor: nil)
        }
        await #expect(throws: BraveWebSearchError.queryTooLong) {
            _ = try await source.page(query: String(repeating: "e\u{0301}", count: 300) + "a", cursor: nil)
        }
        await #expect(throws: BraveWebSearchError.queryTooLong) {
            _ = try await source.page(query: Array(repeating: "w", count: 76).joined(separator: " "), cursor: nil)
        }
        let cursors = ["10", "-1", "x", ""].map(WebSearchCursor.init(token:))
        for cursor in cursors {
            await #expect(throws: BraveWebSearchError.invalidCursor) {
                _ = try await source.page(query: "q", cursor: cursor)
            }
        }
        #expect(stub.requests.isEmpty)
    }

    // MARK: HTTP errors

    @Test(arguments: [
        (401, "", BraveWebSearchError.invalidKey),
        (403, "", .invalidKey),
        (422, Self.errorBody(422, "SUBSCRIPTION_TOKEN_INVALID"), .invalidKey),
        (422, Self.errorBody(422, "VALIDATION"), .http(422)),
        (404, Self.errorBody(404, "SUBSCRIPTION_NOT_FOUND"), .noSubscription),
        (404, "", .http(404)),
        (402, Self.errorBody(402, "CREDIT_EXHAUSTED"), .billing),
        (429, Self.errorBody(429, "RATE_LIMITED"), .rateLimited),
        (429, Self.errorBody(429, "QUOTA_LIMITED"), .quotaExhausted),
        (429, "", .rateLimited),
        (429, Self.errorBody(429, "USAGE_LIMIT_EXCEEDED"), .quotaExhausted),
        (429, Self.errorBody(429, "CREDIT_EXHAUSTED"), .billing),
        (402, Self.errorBody(402, "USAGE_LIMIT_EXCEEDED"), .quotaExhausted),
        (402, "", .billing),
        (307, "", .redirected(307)),
        (500, "", .server(500)),
        (503, "oops", .server(503)),
        (418, "", .http(418)),
    ])
    func httpStatusMapsToTypedError(status: Int, body: String, expected: BraveWebSearchError) async {
        let stub = BraveStub(.reply(status: status, body: body))
        await #expect(throws: expected) {
            _ = try await stub.source().page(query: "q", cursor: nil)
        }
        #expect(stub.requests.count == 1)
    }

    @Test func errorDescriptionsAreSpanishAndNeverCarryTheKeyOrQuery() {
        let all: [BraveWebSearchError] = [
            .missingKey, .emptyQuery, .queryTooLong, .invalidCursor, .invalidKey, .noSubscription, .billing,
            .rateLimited, .quotaExhausted, .redirected(307), .server(500), .http(418), .malformedResponse,
            .network(code: -1009),
        ]
        for error in all {
            let text = error.description
            #expect(!text.isEmpty)
            #expect(!text.contains(Self.fakeKey))
            #expect(!text.contains("secret query"))
        }
        #expect(BraveWebSearchError.rateLimited.description.contains("Brave"))
    }

    // MARK: Transport

    @Test func networkFailureKeepsOnlyTheCode() async {
        let stub = BraveStub(.fail(URLError(.notConnectedToInternet)))
        await #expect(throws: BraveWebSearchError.network(code: URLError.notConnectedToInternet.rawValue)) {
            _ = try await stub.source().page(query: "q", cursor: nil)
        }
    }

    @Test func cancellingAnInFlightRequestThrowsCancellation() async throws {
        let stub = BraveStub(.hang)
        let source = stub.source()
        let task = Task { try await source.page(query: "q", cursor: nil) }
        try await stub.waitForRequest()
        task.cancel()
        await #expect(throws: CancellationError.self) { _ = try await task.value }
    }

    // MARK: Through WebSearchSession

    @Test @MainActor func sessionFetchesTwoPagesAtOffsetsZeroAndOne() async throws {
        let stub = BraveStub { request in
            let offset = Self.queryItems(request)["offset"] ?? "?"
            let body = #"{"query":{"more_results_available":true},"web":{"results":["#
                + #"{"title":"Page \#(offset)","url":"https://example.com/\#(offset)","description":"d"}]}}"#
            return .json(body)
        }
        let session = WebSearchSession(
            taskTitle: "t",
            configuration: WebSearchConfiguration(source: stub.source(), approver: RecordingWebSearchApprover()))
        let outcome = await session.search("brave")
        guard case .results(let digest) = outcome else {
            Issue.record("Expected results, got \(outcome)")
            return
        }
        #expect(digest.pagesFetched == 2)
        #expect(digest.results.map(\.title) == ["Page 0", "Page 1"])
        #expect(stub.requests.map { Self.queryItems($0)["offset"] } == ["0", "1"])
    }

    @Test func infoNamesBraveAndItsHost() {
        let info = BraveWebSearchSource(apiKey: { nil }).info
        #expect(info.name == "Brave Search")
        #expect(info.egress.contains("api.search.brave.com"))
        #expect(info.retentionNote?.isEmpty == false)
    }

    // MARK: Helpers

    private static func fixture(more: Bool) -> String {
        #"""
        {"type":"search",
         "query":{"original":"swift testing","more_results_available":\#(more)},
         "mixed":{"type":"mixed","main":[]},
         "web":{"type":"search","family_friendly":true,"results":[
           {"type":"search_result","title":"Swift Testing","url":"https://developer.apple.com/xcode/swift-testing/",
            "description":"Write tests with expressive APIs.","language":"en","family_friendly":true},
           {"type":"search_result","title":"swift-testing on GitHub","url":"https://github.com/swiftlang/swift-testing",
            "description":"A modern testing library for Swift.","extra_snippets":["x"]}]}}
        """#
    }

    static func errorBody(_ status: Int, _ code: String) -> String {
        #"{"type":"ErrorResponse","error":{"id":"0","status":\#(status),"code":"\#(code)","detail":"d"},"time":1}"#
    }

    static func queryItems(_ request: URLRequest) -> [String: String] {
        guard let url = request.url,
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        else { return [:] }
        return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
    }
}

/// One stubbed Brave host per test, so parallel tests never share handlers or captured requests.
private struct BraveStub {
    enum Reply: Sendable {
        case reply(status: Int, body: String)
        case fail(URLError)
        case hang

        static func json(_ body: String) -> Reply { .reply(status: 200, body: body) }
    }

    let host = UUID().uuidString.lowercased() + ".brave.invalid"

    init(_ reply: Reply) {
        self.init { _ in reply }
    }

    init(_ handler: @escaping @Sendable (URLRequest) -> Reply) {
        BraveStubProtocol.register(host: host, handler: handler)
    }

    var requests: [URLRequest] { BraveStubProtocol.requests(host: host) }

    func source(session: URLSession = BraveStubProtocol.session, resultsPerPage: Int = 10,
                apiKey: @escaping @Sendable () async -> String? = { "BSA-test-key-not-real-0123456789" })
        -> BraveWebSearchSource {
        BraveWebSearchSource(
            apiKey: apiKey, session: session, resultsPerPage: resultsPerPage, timeout: 5,
            endpoint: URL(string: "https://\(host)/res/v1/web/search")!)
    }

    func waitForRequest() async throws {
        for _ in 0..<200 where requests.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(!requests.isEmpty)
    }
}

private final class BraveStubProtocol: URLProtocol, @unchecked Sendable {
    private static let handlers = Mutex<[String: @Sendable (URLRequest) -> BraveStub.Reply]>([:])
    private static let captured = Mutex<[String: [URLRequest]]>([:])

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [BraveStubProtocol.self]
        return URLSession(configuration: configuration)
    }()

    static func register(host: String, handler: @escaping @Sendable (URLRequest) -> BraveStub.Reply) {
        handlers.withLock { $0[host] = handler }
    }

    static func requests(host: String) -> [URLRequest] {
        captured.withLock { $0[host] ?? [] }
    }

    private static func headers(status: Int) -> [String: String] {
        var headers = ["Content-Type": "application/json", "Cache-Control": "max-age=3600"]
        if (300..<400).contains(status) { headers["Location"] = "https://elsewhere.invalid/" }
        return headers
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let host = url.host else { return }
        let request = self.request
        Self.captured.withLock { $0[host, default: []].append(request) }
        guard let handler = Self.handlers.withLock({ $0[host] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        switch handler(request) {
        case .hang:
            break
        case .fail(let error):
            client?.urlProtocol(self, didFailWithError: error)
        case .reply(let status, let body):
            if let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                              headerFields: Self.headers(status: status)) {
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .allowed)
            }
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}
