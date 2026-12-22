import Foundation

/// Web search for one task: asks for approval on the first search, enforces the per-approval search limit, fetches at
/// least two pages per search (counted as one), deduplicates, frames the results as untrusted text and logs every
/// search. Use one session per task; a denial holds for the rest of it.
public actor WebSearchSession {
    public typealias LogSink = @Sendable (WebSearchLogEntry) async -> Void

    public static let minimumPagesPerSearch = 2

    private let taskTitle: String
    private let configuration: WebSearchConfiguration
    private let logSink: LogSink?

    private var grant: WebSearchApproval?
    private var usedInGrant = 0
    private var approvalIndex = 0
    private var totalSearches = 0
    private var declined = false
    private var pendingApproval: Task<Void, Never>?

    public private(set) var log: [WebSearchLogEntry] = []

    public init(taskTitle: String, configuration: WebSearchConfiguration, logSink: LogSink? = nil) {
        self.taskTitle = taskTitle
        self.configuration = configuration
        self.logSink = logSink
    }

    public var state: WebSearchBudgetState {
        if declined { return .declined }
        guard let grant else { return .unapproved }
        let remaining = grant.searchLimit - usedInGrant
        return remaining > 0 ? .active(remaining: remaining) : .needsApproval
    }

    public func search(_ query: String) async -> WebSearchOutcome {
        let prepared = Self.prepare(query, maxScalars: configuration.limits.maxQueryScalars)
        guard !prepared.text.isEmpty else { return .emptyQuery }
        guard !Task.isCancelled else { return .failed("Cancelled") }
        guard let slot = await reserveSlot(query: prepared.text) else {
            return Task.isCancelled ? .failed("Cancelled") : .notApproved
        }
        // An approver may ignore the forwarded cancel and still approve; nothing is sent then either.
        guard !Task.isCancelled else {
            releaseSlot()
            return .failed("Cancelled")
        }
        let fetch = await fetchPages(query: prepared.text, pagesWanted: slot.pagesPerSearch)
        return await finish(query: prepared.text, redactions: prepared.redactions, slot: slot, fetch: fetch)
    }

    // MARK: Approval and budget

    private struct Slot {
        let pagesPerSearch: Int
        let approvalIndex: Int
    }

    /// Takes one search from the current allowance, asking for one when there is none. Concurrent callers share the
    /// in-flight prompt, and the slot is taken before any request so parallel calls cannot overspend.
    private func reserveSlot(query: String) async -> Slot? {
        while !declined {
            if let slot = takeSlot() { return slot }
            if let pendingApproval {
                await pendingApproval.value
                continue
            }
            let prompt = startApprovalPrompt(query: query)
            pendingApproval = prompt
            // The prompt is unstructured, so the caller's cancel is forwarded by hand: an approver that checks
            // cancellation can then decline even a prompt it has not shown yet.
            await withTaskCancellationHandler {
                await prompt.value
            } onCancel: {
                prompt.cancel()
            }
        }
        return nil
    }

    private func takeSlot() -> Slot? {
        guard let grant, usedInGrant < grant.searchLimit else { return nil }
        usedInGrant += 1
        totalSearches += 1
        return Slot(pagesPerSearch: grant.pagesPerSearch, approvalIndex: approvalIndex)
    }

    /// Only valid before the first request of the slot: a search that sent nothing does not count.
    private func releaseSlot() {
        usedInGrant = max(usedInGrant - 1, 0)
        totalSearches = max(totalSearches - 1, 0)
    }

    private func startApprovalPrompt(query: String) -> Task<Void, Never> {
        let request = approvalRequest(query: query)
        let approver = configuration.approver
        // The answer is applied inside the task, so every waiter sees the new state when `value` returns.
        return Task {
            let answer = await approver.approve(request)
            self.resolveApproval(answer)
        }
    }

    private func resolveApproval(_ answer: WebSearchApproval?) {
        pendingApproval = nil
        accept(answer)
    }

    private func approvalRequest(query: String) -> WebSearchApprovalRequest {
        let reason: WebSearchApprovalRequest.Reason = grant == nil
            ? .taskStart : .limitReached(searchesSoFar: totalSearches)
        return WebSearchApprovalRequest(
            taskTitle: taskTitle, info: configuration.source.info,
            searchLimit: configuration.limits.searchLimit,
            pagesPerSearch: configuration.limits.pagesPerSearch, reason: reason, query: query)
    }

    private func accept(_ answer: WebSearchApproval?) {
        guard let answer, answer.searchLimit >= 1, answer.sourceName == configuration.source.info.name else {
            declined = true
            return
        }
        grant = WebSearchApproval(
            searchLimit: answer.searchLimit,
            pagesPerSearch: max(answer.pagesPerSearch, Self.minimumPagesPerSearch),
            sourceName: answer.sourceName)
        usedInGrant = 0
        approvalIndex += 1
    }

    // MARK: Fetching

    private struct Fetch {
        var pages: [WebSearchPage] = []
        var error: String?
        var cancelled = false
        var singlePageSource = false
    }

    private func fetchPages(query: String, pagesWanted: Int) async -> Fetch {
        let source = configuration.source
        let perPage = configuration.limits.maxResultsPerPage
        var fetch = Fetch()
        var cursor: WebSearchCursor?
        repeat {
            if !fetch.pages.isEmpty, Task.isCancelled {
                fetch.error = "Cancelled"
                fetch.cancelled = true
                break
            }
            do {
                let page = try await source.page(query: query, cursor: cursor)
                fetch.pages.append(Self.capped(page, maxResults: perPage))
                cursor = page.next
            } catch {
                fetch.error = Self.describe(error)
                break
            }
        } while cursor != nil && fetch.pages.count < pagesWanted
        fetch.singlePageSource = fetch.pages.count == 1 && fetch.error == nil && cursor == nil
        return fetch
    }

    private func finish(query: String, redactions: Int, slot: Slot, fetch: Fetch) async -> WebSearchOutcome {
        let merged = WebSearchMerge.merge(fetch.pages)
        let info = configuration.source.info
        let entry = WebSearchLogEntry(
            date: Date(), query: query, sourceName: info.name, egress: info.egress,
            pagesRequested: slot.pagesPerSearch, pagesFetched: fetch.pages.count,
            singlePageSource: fetch.singlePageSource, resultCount: merged.results.count,
            duplicatesRemoved: merged.duplicates, droppedResults: merged.dropped, redactions: redactions,
            approvalIndex: slot.approvalIndex, error: fetch.error)
        log.append(entry)
        await logSink?(entry)

        if fetch.pages.isEmpty || fetch.cancelled {
            return .failed(fetch.error ?? "No results")
        }
        let remaining: Int
        if case .active(let left) = state { remaining = left } else { remaining = 0 }
        let rendered = WebSearchRenderer.render(
            query: query, results: merged.results, sourceName: info.name, pagesFetched: fetch.pages.count,
            singlePageSource: fetch.singlePageSource, partialError: fetch.error, searchesLeft: remaining,
            limits: configuration.limits)
        return .results(WebSearchDigest(
            query: query, results: merged.results,
            shownResults: WebSearchRenderer.shownResults(merged.results, limits: configuration.limits),
            pagesFetched: fetch.pages.count,
            singlePageSource: fetch.singlePageSource, rendered: rendered))
    }

    // MARK: Helpers

    /// Strips escapes and invisible characters, redacts before capping so a cut never keeps half a secret.
    static func prepare(_ query: String, maxScalars: Int) -> (text: String, redactions: Int) {
        let cleaned = TerminalSanitizer.clean(query).text
            .components(separatedBy: .newlines).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let redacted = PIIRedactor().redact(cleaned)
        let capped = String(String.UnicodeScalarView(redacted.redacted.unicodeScalars.prefix(maxScalars)))
        return (capped.trimmingCharacters(in: .whitespacesAndNewlines), redacted.count)
    }

    static func capped(_ page: WebSearchPage, maxResults: Int) -> WebSearchPage {
        guard page.results.count > maxResults else { return page }
        return WebSearchPage(results: Array(page.results.prefix(maxResults)), next: page.next)
    }

    static func describe(_ error: any Error) -> String {
        let text = TerminalSanitizer.clean(String(describing: error)).text
            .components(separatedBy: .newlines).joined(separator: " ")
        return UntrustedFraming.prefix(text, maxScalars: 200)
    }
}

/// Filters non-web URLs and removes duplicates; the first occurrence wins, in page order.
enum WebSearchMerge {
    static func merge(_ pages: [WebSearchPage]) -> (results: [WebSearchResult], duplicates: Int, dropped: Int) {
        var seen = Set<String>()
        var kept: [WebSearchResult] = []
        var duplicates = 0
        var dropped = 0
        for result in pages.flatMap(\.results) {
            guard let key = normalizedKey(result.url) else {
                dropped += 1
                continue
            }
            if seen.insert(key).inserted {
                kept.append(result)
            } else {
                duplicates += 1
            }
        }
        return (kept, duplicates, dropped)
    }

    /// Lowercased scheme and host, default port and fragment removed, one trailing `/` removed, query kept. nil for
    /// anything that is not an http(s) URL with a host.
    static func normalizedKey(_ url: URL) -> String? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = components.host?.lowercased(), !host.isEmpty
        else { return nil }
        let defaultPort = scheme == "http" ? 80 : 443
        let port = components.port.flatMap { $0 == defaultPort ? nil : ":\($0)" } ?? ""
        var path = components.percentEncodedPath
        if path.hasSuffix("/") { path.removeLast() }
        let query = components.percentEncodedQuery.map { "?" + $0 } ?? ""
        return scheme + "://" + host + port + path + query
    }
}
