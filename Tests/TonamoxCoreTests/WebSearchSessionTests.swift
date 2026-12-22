import Foundation
import Testing
@testable import TonamoxCore

/// Answers approval requests in order; once the script runs out it accepts what was proposed.
@MainActor
final class RecordingWebSearchApprover: WebSearchApprover {
    typealias Answer = @Sendable (WebSearchApprovalRequest) -> WebSearchApproval?

    static let accept: Answer = { WebSearchApproval(accepting: $0) }
    static let deny: Answer = { _ in nil }

    private(set) var requests: [WebSearchApprovalRequest] = []
    private var answers: [Answer]

    init(_ answers: [Answer] = []) {
        self.answers = answers
    }

    func approve(_ request: WebSearchApprovalRequest) async -> WebSearchApproval? {
        requests.append(request)
        await Task.yield()
        guard !answers.isEmpty else { return Self.accept(request) }
        return answers.removeFirst()(request)
    }
}

/// Collects what a session hands to its log sink.
actor WebSearchSinkRecorder {
    private(set) var entries: [WebSearchLogEntry] = []
    func append(_ entry: WebSearchLogEntry) { entries.append(entry) }
}

/// Cancels the calling task after its first page, so the session's check between pages is what stops it.
struct CancellingWebSearchSource: WebSearchSource {
    let inner: ScriptedWebSearchSource
    var info: WebSearchSourceInfo { inner.info }

    func page(query: String, cursor: WebSearchCursor?) async throws -> WebSearchPage {
        let page = try await inner.page(query: query, cursor: cursor)
        withUnsafeCurrentTask { $0?.cancel() }
        return page
    }
}

/// Cancels `target` from inside the approval prompt, then approves: the user taps Approve after the run was cancelled.
@MainActor
final class CancellingWebSearchApprover: WebSearchApprover {
    var target: Task<WebSearchOutcome, Never>?

    func approve(_ request: WebSearchApprovalRequest) async -> WebSearchApproval? {
        target?.cancel()
        return WebSearchApproval(accepting: request)
    }
}

/// Holds the prompt open until its task is cancelled or a deadline passes, and records which happened.
@MainActor
final class HoldingWebSearchApprover: WebSearchApprover {
    private(set) var started = false
    private(set) var sawCancellation = false

    func approve(_ request: WebSearchApprovalRequest) async -> WebSearchApproval? {
        started = true
        do {
            try await Task.sleep(for: .seconds(5))
        } catch {
            sawCancellation = true
            return nil
        }
        return WebSearchApproval(accepting: request)
    }
}

func webSearchLimits(searchLimit: Int = 5, pagesPerSearch: Int = 2, maxQueryScalars: Int = 256,
                     maxOutputScalars: Int = 1_600) -> WebSearchLimits {
    WebSearchLimits(searchLimit: searchLimit, pagesPerSearch: pagesPerSearch, maxResultsPerPage: 10,
                    maxRenderedResults: 8, maxOutputScalars: maxOutputScalars, maxQueryScalars: maxQueryScalars)
}

@Suite("Web search session")
struct WebSearchSessionTests {

    private func makeSession(
        source: any WebSearchSource, approver: any WebSearchApprover,
        limits: WebSearchLimits = webSearchLimits(), sink: WebSearchSinkRecorder? = nil
    ) -> WebSearchSession {
        let configuration = WebSearchConfiguration(source: source, approver: approver, limits: limits)
        guard let sink else { return WebSearchSession(taskTitle: "Task", configuration: configuration) }
        return WebSearchSession(taskTitle: "Task", configuration: configuration) { await sink.append($0) }
    }

    private func digest(_ outcome: WebSearchOutcome) -> WebSearchDigest? {
        if case .results(let digest) = outcome { return digest }
        return nil
    }

    // MARK: Pages

    @Test func fetchesTwoPagesAndCountsOneSearch() async throws {
        let source = ScriptedWebSearchSource(generatedPageCount: 5)
        let session = await makeSession(source: source, approver: RecordingWebSearchApprover())

        let result = try #require(digest(await session.search("swift actors")))

        let sent = await source.sentRequests
        #expect(sent.map(\.cursor) == [nil, WebSearchCursor(token: "1")])
        #expect(result.pagesFetched == 2)
        #expect(result.results.count == 6)
        #expect(await session.state == .active(remaining: 4))
        #expect(await session.log.first?.pagesRequested == 2)
    }

    @Test func singlePageSourceContinuesAndIsLogged() async throws {
        let source = ScriptedWebSearchSource(generatedPageCount: 1)
        let session = await makeSession(source: source, approver: RecordingWebSearchApprover())

        let result = try #require(digest(await session.search("rare topic")))

        #expect(await source.sentRequests.count == 1)
        #expect(result.singlePageSource)
        #expect(result.results.count == 3)
        let entry = try #require(await session.log.first)
        #expect(entry.singlePageSource)
        #expect(entry.error == nil)
        #expect(entry.logLine.contains("single-page source"))
    }

    @Test func pagesPerSearchBelowTwoIsRaisedToTwo() async throws {
        #expect(webSearchLimits(pagesPerSearch: 1).pagesPerSearch == 2)
        let source = ScriptedWebSearchSource(generatedPageCount: 5)
        let approver = await RecordingWebSearchApprover([{
            WebSearchApproval(searchLimit: 3, pagesPerSearch: 1, sourceName: $0.info.name)
        }])
        let session = makeSession(source: source, approver: approver)

        _ = await session.search("query")

        #expect(await source.sentRequests.count == 2)
    }

    @Test func approvalCanAskForMorePages() async throws {
        let source = ScriptedWebSearchSource(generatedPageCount: 5)
        let approver = await RecordingWebSearchApprover([{
            WebSearchApproval(searchLimit: 3, pagesPerSearch: 3, sourceName: $0.info.name)
        }])
        let session = makeSession(source: source, approver: approver)

        let result = try #require(digest(await session.search("query")))

        #expect(result.pagesFetched == 3)
        #expect(await session.state == .active(remaining: 2))
    }

    // MARK: Approval

    @Test func approvalAskedOnceForManySearches() async throws {
        let source = ScriptedWebSearchSource()
        let approver = await RecordingWebSearchApprover()
        let session = makeSession(source: source, approver: approver)

        for query in ["one", "two", "three"] {
            #expect(digest(await session.search(query)) != nil)
        }

        let requests = await approver.requests
        #expect(requests.count == 1)
        #expect(requests.first?.reason == .taskStart)
        #expect(requests.first?.searchLimit == 5)
        #expect(requests.first?.pagesPerSearch == 2)
        #expect(requests.first?.info == ScriptedWebSearchSource.defaultInfo)
        #expect(requests.first?.taskTitle == "Task")
    }

    @Test func limitReachedAsksAgainWithLimitReachedReason() async throws {
        let source = ScriptedWebSearchSource()
        let approver = await RecordingWebSearchApprover([RecordingWebSearchApprover.accept,
                                                         RecordingWebSearchApprover.deny])
        let session = makeSession(source: source, approver: approver, limits: webSearchLimits(searchLimit: 2))

        #expect(digest(await session.search("one")) != nil)
        #expect(digest(await session.search("two")) != nil)
        #expect(await session.state == .needsApproval)
        #expect(await session.search("three") == .notApproved)

        let requests = await approver.requests
        #expect(requests.map(\.reason) == [.taskStart, .limitReached(searchesSoFar: 2)])
        #expect(await source.sentRequests.allSatisfy { $0.query != "three" })
        #expect(await session.state == .declined)
    }

    @Test func newApprovalResetsAllowance() async throws {
        let source = ScriptedWebSearchSource()
        let approver = await RecordingWebSearchApprover()
        let session = makeSession(source: source, approver: approver, limits: webSearchLimits(searchLimit: 2))

        for query in ["one", "two", "three"] {
            #expect(digest(await session.search(query)) != nil)
        }

        #expect(await approver.requests.count == 2)
        #expect(await session.state == .active(remaining: 1))
        #expect(await session.log.map(\.approvalIndex) == [1, 1, 2])
    }

    @Test func deniedApprovalLatchesWithoutReprompt() async throws {
        let source = ScriptedWebSearchSource()
        let approver = await RecordingWebSearchApprover([RecordingWebSearchApprover.deny])
        let session = makeSession(source: source, approver: approver)

        #expect(await session.search("one") == .notApproved)
        #expect(await session.search("two") == .notApproved)

        #expect(await approver.requests.count == 1)
        #expect(await source.sentRequests.isEmpty)
        #expect(await session.log.isEmpty)
        #expect(await session.state == .declined)
    }

    @Test func denyingApproverIsTheFailClosedDefault() async throws {
        let source = ScriptedWebSearchSource()
        let configuration = WebSearchConfiguration(source: source, approver: DenyingWebSearchApprover())
        let session = WebSearchSession(taskTitle: "Task", configuration: configuration)

        #expect(await session.search("one") == .notApproved)
        #expect(await source.sentRequests.isEmpty)
        #expect(configuration.limits == .agentDefault)
    }

    @Test func approvalForOtherSourceIsDenied() async throws {
        let source = ScriptedWebSearchSource()
        let approver = await RecordingWebSearchApprover([{ _ in
            WebSearchApproval(searchLimit: 5, pagesPerSearch: 2, sourceName: "Other")
        }])
        let session = makeSession(source: source, approver: approver)

        #expect(await session.search("one") == .notApproved)
        #expect(await source.sentRequests.isEmpty)
        #expect(await session.state == .declined)
    }

    @Test func zeroSearchLimitApprovalIsDenied() async throws {
        let source = ScriptedWebSearchSource()
        let approver = await RecordingWebSearchApprover([{
            WebSearchApproval(searchLimit: 0, pagesPerSearch: 2, sourceName: $0.info.name)
        }])
        let session = makeSession(source: source, approver: approver)

        #expect(await session.search("one") == .notApproved)
        #expect(await source.sentRequests.isEmpty)
    }

    // MARK: Concurrency

    @Test func concurrentSearchesShareOneApprovalPrompt() async throws {
        let source = ScriptedWebSearchSource()
        let approver = await RecordingWebSearchApprover()
        let session = makeSession(source: source, approver: approver)

        let outcomes = await withTaskGroup(of: WebSearchOutcome.self) { group in
            for index in 0..<4 {
                group.addTask { await session.search("query \(index)") }
            }
            return await group.reduce(into: [WebSearchOutcome]()) { $0.append($1) }
        }

        #expect(outcomes.compactMap(digest).count == 4)
        #expect(await approver.requests.count == 1)
        #expect(await session.state == .active(remaining: 1))
    }

    @Test func concurrentSearchesCannotExceedLimit() async throws {
        let source = ScriptedWebSearchSource()
        let approver = await RecordingWebSearchApprover([RecordingWebSearchApprover.accept,
                                                         RecordingWebSearchApprover.deny])
        let session = makeSession(source: source, approver: approver, limits: webSearchLimits(searchLimit: 2))

        let outcomes = await withTaskGroup(of: WebSearchOutcome.self) { group in
            for index in 0..<6 {
                group.addTask { await session.search("query \(index)") }
            }
            return await group.reduce(into: [WebSearchOutcome]()) { $0.append($1) }
        }

        #expect(outcomes.compactMap(digest).count == 2)
        #expect(outcomes.filter { $0 == .notApproved }.count == 4)
        #expect(Set(await source.sentRequests.map(\.query)).count == 2)
        #expect(await approver.requests.count == 2)
        #expect(await session.log.count == 2)
    }

    // MARK: Query

    @Test func emptyQueryUsesNoBudgetAndNoPrompt() async throws {
        let source = ScriptedWebSearchSource()
        let approver = await RecordingWebSearchApprover()
        let session = makeSession(source: source, approver: approver)

        #expect(await session.search("  \n\u{200B} ") == .emptyQuery)

        #expect(await approver.requests.isEmpty)
        #expect(await source.sentRequests.isEmpty)
        #expect(await session.state == .unapproved)
        #expect(await session.log.isEmpty)
    }

    @Test func queryIsRedactedAndCappedBeforeLeaving() async throws {
        let source = ScriptedWebSearchSource()
        let session = await makeSession(source: source, approver: RecordingWebSearchApprover(),
                                        limits: webSearchLimits(maxQueryScalars: 40))

        _ = await session.search("mail jane.doe@example.com key sk-ABCDEFGHIJKLMNOPQRSTUV and much more text after")

        let sent = try #require(await source.sentRequests.first?.query)
        #expect(sent.contains("[REDACTED_EMAIL]"))
        #expect(!sent.contains("jane.doe"))
        #expect(!sent.contains("ABCDEFGH"))
        #expect(sent.unicodeScalars.count <= 40)
        let entry = try #require(await session.log.first)
        #expect(entry.query == sent)
        #expect(entry.redactions == 2)
    }

    @Test func queryEscapesAndNewlinesAreRemovedBeforeLeaving() async throws {
        let source = ScriptedWebSearchSource()
        let session = await makeSession(source: source, approver: RecordingWebSearchApprover())

        _ = await session.search("\u{1B}[31mswift\u{1B}[0m\nactors\u{202E}")

        #expect(await source.sentRequests.first?.query == "swift actors")
    }

    // MARK: Failures

    @Test func firstPageFailureCountsAndLogs() async throws {
        let source = ScriptedWebSearchSource(script: ["boom": [.failure("HTTP 500\nretry later")]])
        let session = await makeSession(source: source, approver: RecordingWebSearchApprover())

        let outcome = await session.search("boom")

        #expect(outcome == .failed("HTTP 500 retry later"))
        #expect(await session.state == .active(remaining: 4))
        let entry = try #require(await session.log.first)
        #expect(entry.pagesFetched == 0)
        #expect(entry.error == "HTTP 500 retry later")
    }

    @Test func secondPageFailureKeepsFirstPage() async throws {
        let first = ScriptedWebSearchSource.generatedResults(query: "partial", page: 0)
        let source = ScriptedWebSearchSource(script: ["partial": [.results(first), .failure("timeout")]])
        let session = await makeSession(source: source, approver: RecordingWebSearchApprover())

        let result = try #require(digest(await session.search("partial")))

        #expect(result.results == first)
        #expect(result.pagesFetched == 1)
        #expect(!result.singlePageSource)
        #expect(result.rendered.contains("A later page failed"))
        let entry = try #require(await session.log.first)
        #expect(entry.error == "timeout")
        #expect(entry.pagesFetched == 1)
        #expect(await session.state == .active(remaining: 4))
    }

    @Test func cancellationStopsBetweenPages() async throws {
        let inner = ScriptedWebSearchSource(generatedPageCount: 3)
        let session = await makeSession(source: CancellingWebSearchSource(inner: inner),
                                        approver: RecordingWebSearchApprover())

        let outcome = await Task { await session.search("cancel me") }.value

        #expect(outcome == .failed("Cancelled"))
        #expect(await inner.sentRequests.count == 1)
        let entry = try #require(await session.log.first)
        #expect(entry.error == "Cancelled")
        #expect(entry.pagesFetched == 1)
    }

    @Test func cancelledBeforeStartSendsNothing() async throws {
        let source = ScriptedWebSearchSource()
        let approver = await RecordingWebSearchApprover()
        let session = makeSession(source: source, approver: approver)

        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await session.search("never")
        }

        #expect(await task.value == .failed("Cancelled"))
        #expect(await approver.requests.isEmpty)
        #expect(await source.sentRequests.isEmpty)
    }

    @MainActor @Test func cancelledWhileAwaitingApprovalSendsNothing() async throws {
        let source = ScriptedWebSearchSource(generatedPageCount: 3)
        let approver = CancellingWebSearchApprover()
        let session = makeSession(source: source, approver: approver)

        let task = Task { await session.search("late") }
        approver.target = task

        #expect(await task.value == .failed("Cancelled"))
        #expect(await source.sentRequests.isEmpty)
        #expect(await session.log.isEmpty)
        #expect(await session.state == .active(remaining: 5))
    }

    @MainActor @Test func cancellingTheCallerCancelsTheOpenPrompt() async throws {
        let source = ScriptedWebSearchSource(generatedPageCount: 3)
        let approver = HoldingWebSearchApprover()
        let session = makeSession(source: source, approver: approver)

        let task = Task { await session.search("stopped") }
        var spins = 0
        while !approver.started, spins < 100_000 {
            spins += 1
            await Task.yield()
        }
        try #require(approver.started)
        task.cancel()

        #expect(await task.value == .failed("Cancelled"))
        #expect(approver.sawCancellation)
        #expect(await source.sentRequests.isEmpty)
        #expect(await session.log.isEmpty)
    }

    @Test func shownResultsAreTheRenderedSubset() async throws {
        let results = try (0..<10).map { index in
            WebSearchResult(title: "R\(index)", url: try #require(URL(string: "https://h\(index).test/")),
                            snippet: "s")
        }
        let source = ScriptedWebSearchSource(script: ["many": [
            .results(Array(results.prefix(5))), .results(Array(results.suffix(5))),
        ]])
        let limits = WebSearchLimits(searchLimit: 1, pagesPerSearch: 2, maxResultsPerPage: 10,
                                     maxRenderedResults: 6, maxOutputScalars: 1_600, maxQueryScalars: 256)
        let session = await makeSession(source: source, approver: RecordingWebSearchApprover(), limits: limits)

        let found = try #require(digest(await session.search("many")))

        #expect(found.results.count == 10)
        #expect(found.shownResults == Array(results.prefix(6)))
        #expect(found.rendered.contains("[6] R5"))
        #expect(!found.rendered.contains("[7]"))
    }

    // MARK: Log

    @Test func everySearchProducesOneLogEntryAndCallsSink() async throws {
        let source = ScriptedWebSearchSource(script: ["boom": [.failure("down")]])
        let sink = WebSearchSinkRecorder()
        let session = await makeSession(source: source, approver: RecordingWebSearchApprover(), sink: sink)

        _ = await session.search("one")
        _ = await session.search("boom")
        _ = await session.search("")
        _ = await session.search("two")

        let log = await session.log
        #expect(log.map(\.query) == ["one", "boom", "two"])
        #expect(await sink.entries == log)
        #expect(log.allSatisfy { $0.sourceName == "Scripted" && $0.egress == ScriptedWebSearchSource.defaultInfo.egress })
        #expect(log[0].logLine.contains("query \"one\""))
        #expect(log[1].logLine.contains("error down"))
    }
}
