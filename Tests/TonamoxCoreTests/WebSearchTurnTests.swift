import Foundation
import Testing
@testable import TonamoxCore

@Suite("Web search chat turn")
struct WebSearchTurnTests {

    private func configuration(source: ScriptedWebSearchSource, approver: RecordingWebSearchApprover,
                               limits: WebSearchLimits = .chatTurn) -> WebSearchConfiguration {
        WebSearchConfiguration(source: source, approver: approver, limits: limits)
    }

    @Test func toggleOffNeverCallsSourceOrApprover() async {
        let source = ScriptedWebSearchSource()
        let approver = await RecordingWebSearchApprover()

        let result = await WebSearchTurn.run(enabled: false, query: "swift actors", title: "Chat",
                                             configuration: configuration(source: source, approver: approver))

        #expect(result == .skipped)
        #expect(await source.sentRequests.isEmpty)
        #expect(await approver.requests.isEmpty)
    }

    @Test func missingConfigurationSkips() async {
        let result = await WebSearchTurn.run(enabled: true, query: "swift actors", title: "Chat", configuration: nil)
        #expect(result == .skipped)
    }

    @Test func enabledSearchFetchesTwoPagesAsOneSearch() async throws {
        let source = ScriptedWebSearchSource(generatedPageCount: 5)
        let approver = await RecordingWebSearchApprover()

        let result = await WebSearchTurn.run(enabled: true, query: "swift actors", title: "Chat",
                                             configuration: configuration(source: source, approver: approver))

        guard case .searched(.results(let digest), let entry) = result else {
            Issue.record("expected results, got \(result)")
            return
        }
        #expect(await source.sentRequests.map(\.cursor) == [nil, WebSearchCursor(token: "1")])
        #expect(digest.pagesFetched == 2)
        let logged = try #require(entry)
        #expect(logged.pagesRequested == 2)
        #expect(logged.pagesFetched == 2)
        #expect(await approver.requests.count == 1)
    }

    @Test func deniedTurnSendsNothing() async {
        let source = ScriptedWebSearchSource()
        let approver = await RecordingWebSearchApprover([RecordingWebSearchApprover.deny])

        let result = await WebSearchTurn.run(enabled: true, query: "swift actors", title: "Chat",
                                             configuration: configuration(source: source, approver: approver))

        #expect(result == .searched(.notApproved, nil))
        #expect(await source.sentRequests.isEmpty)
    }

    @Test func approvalRequestCarriesPreparedQuery() async throws {
        let source = ScriptedWebSearchSource()
        let approver = await RecordingWebSearchApprover()
        let limits = WebSearchLimits(searchLimit: 1, pagesPerSearch: 2, maxResultsPerPage: 10, maxRenderedResults: 6,
                                     maxOutputScalars: 1_600, maxQueryScalars: 30)

        _ = await WebSearchTurn.run(
            enabled: true, query: "write to jane.doe@example.com about the release notes please", title: "Chat",
            configuration: configuration(source: source, approver: approver, limits: limits))

        let request = try #require(await approver.requests.first)
        let shown = try #require(request.query)
        #expect(shown.contains("[REDACTED_EMAIL]"))
        #expect(!shown.contains("jane.doe"))
        #expect(shown.unicodeScalars.count <= 30)
        #expect(await source.sentRequests.first?.query == shown)
    }

    @Test func chatTurnLimitsAllowOneSearch() {
        #expect(WebSearchLimits.chatTurn.searchLimit == 1)
        #expect(WebSearchLimits.chatTurn.pagesPerSearch == 2)
    }

    @Test func eachTurnAsksAgain() async {
        let source = ScriptedWebSearchSource()
        let approver = await RecordingWebSearchApprover()
        let shared = configuration(source: source, approver: approver)

        _ = await WebSearchTurn.run(enabled: true, query: "first", title: "Chat", configuration: shared)
        _ = await WebSearchTurn.run(enabled: true, query: "second", title: "Chat", configuration: shared)

        #expect(await approver.requests.map(\.query) == ["first", "second"])
        #expect(await source.sentRequests.count == 4)
    }
}
