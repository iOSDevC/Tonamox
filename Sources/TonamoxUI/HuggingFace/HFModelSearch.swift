import Foundation
import Observation
import TonamoxCore

/// Which weights to search for.
enum HFWeightFilter: String, CaseIterable, Identifiable {
    case any, mlx, gguf

    var id: String { rawValue }

    var title: String {
        switch self {
        case .any: "MLX + GGUF"
        case .mlx: "MLX"
        case .gguf: "GGUF"
        }
    }

    /// Hugging Face search tag; `nil` searches everything.
    var tag: String? { self == .any ? nil : rawValue }

    /// MLX can't run on the Simulator, so it starts on GGUF there.
    static var preferred: HFWeightFilter {
        #if targetEnvironment(simulator)
        .gguf
        #else
        .any
        #endif
    }
}

/// Hugging Face search state for ``HFModelSearchList`` and ``HFRepoDetailView``: the query, the device each repo
/// is judged against and a per-repo cache of fetched snapshots. A snapshot is device-independent, so changing the
/// device re-evaluates the cache without touching the network.
///
/// ```swift
/// @State private var search = HFModelSearch(devices: [DevicePreset.thisDevice()], compatibleOnly: true)
/// ```
@MainActor
@Observable
public final class HFModelSearch {
    var query: String
    var formatChoice = HFWeightFilter.preferred
    var ordering = HuggingFaceSearch.Sort.downloads
    var compatibleOnly: Bool
    var deviceID: String {
        didSet { reevaluate() }
    }

    private(set) var matches: [HFModelHit] = []
    private(set) var searchError: String?
    private(set) var reports: [String: CompatibilityReport] = [:]
    /// Closed while Hugging Face limits requests; the rows not checked yet then wait for its next round.
    private(set) var pause = HuggingFaceRequestPause()

    let devices: [DevicePreset]
    /// Hides results whose declared pipeline it does not admit; `nil` shows every pipeline.
    let pipelineFilter: HFPipelineFilter?
    private var snapshots: [String: RepoSnapshot] = [:]
    private var fetches: [String: SnapshotFetch] = [:]
    private var searchTask: Task<Void, Never>?
    /// The last search itself was limited, so resuming repeats it.
    private var needsSearch = false
    private let inspector = ModelCompatibilityChecker()

    /// - Parameters:
    ///   - query: the first search text.
    ///   - devices: the devices to judge against; with one, the list shows no device picker. Starts on this
    ///     device when it is in the list.
    ///   - compatibleOnly: hide repos already rated Won't run.
    ///   - pipelineFilter: keep only repos whose pipeline tag it admits, such as ``HFPipelineFilter/chat`` for a
    ///     chat's model finder; `nil` keeps every pipeline.
    public init(query: String = "qwen 4bit", devices: [DevicePreset] = DevicePreset.all(),
                compatibleOnly: Bool = false, pipelineFilter: HFPipelineFilter? = nil) {
        let targets = devices.isEmpty ? [DevicePreset.thisDevice()] : devices
        self.query = query
        self.devices = targets
        self.compatibleOnly = compatibleOnly
        self.pipelineFilter = pipelineFilter
        self.deviceID = targets.contains { $0.id == DevicePreset.thisDeviceID } ? DevicePreset.thisDeviceID
            : targets[0].id
    }

    var isSearching: Bool { searchTask != nil }

    var currentTarget: DevicePreset {
        devices.first { $0.id == deviceID } ?? devices[0]
    }

    /// ``visibleMatches`` grouped by verdict, best first; rows still being checked come after the runnable ones.
    var sections: [(status: CompatibilityVerdict?, matches: [HFModelHit])] {
        CompatibilityVerdict.sections(of: visibleMatches) { reports[$0.id]?.status }
    }

    /// Results the pipeline filter admits, minus the ones already known not to run when Compatible only is on.
    var visibleMatches: [HFModelHit] {
        guard compatibleOnly else { return admittedMatches }
        return admittedMatches.filter { reports[$0.id].map { $0.status != .notRunnable } ?? true }
    }

    /// Admitted results that Compatible only hides because they are rated Won't run; 0 while it is off.
    var hiddenCount: Int {
        compatibleOnly ? admittedMatches.count - visibleMatches.count : 0
    }

    /// Why ``hiddenCount`` results are hidden.
    var hiddenReasons: HiddenResultReasons {
        HiddenResultReasons(compatibleOnly ? admittedMatches.compactMap { reports[$0.id] } : [])
    }

    private var admittedMatches: [HFModelHit] {
        pipelineFilter.map { filter in matches.filter(filter.admits) } ?? matches
    }

    /// Starts a search and cancels the one in flight, so an older query can never overwrite a newer one.
    public func search() {
        // The rows a pause left pending belong to the old results: they must not use up requests now.
        if !pause.allowsRequests { matches = [] }
        pause.restart()
        runSearch()
    }

    /// Asks again after the automatic retry was limited too.
    func tryAgain() {
        pause.restart()
        if needsSearch { runSearch() }
    }

    /// Waits for the reset, then retries once: the search if it failed, else the pending rows, which follow
    /// ``pause``'s round. Views run it in a `task(id:)`, so nothing retries once they are all gone.
    func retryAfterPause() async {
        while let date = pause.retryDate {
            do {
                try await Task.sleep(for: .seconds(max(date.timeIntervalSinceNow, 0)))
            } catch {
                return
            }
            if pause.resume(now: .now), needsSearch { runSearch() }
        }
    }

    private func runSearch() {
        // An empty query lists the top models for the chosen order instead of searching.
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        searchTask?.cancel()
        searchError = nil
        needsSearch = false
        let sort = ordering
        let tag = formatChoice.tag
        searchTask = Task {
            let found: [HFModelHit]
            let failure: (any Error)?
            do {
                found = try await HuggingFaceSearch.search(text, limit: 40, sort: sort, tag: tag)
                failure = nil
            } catch {
                found = []
                failure = error
            }
            // Runs on the main actor, so a newer search() either cancelled this one already or has not started.
            guard !Task.isCancelled else { return }
            matches = found
            searchTask = nil
            if case .rateLimited(let wait)? = failure as? HuggingFaceRepo.RepoError {
                needsSearch = true
                // Nothing else repeats the latest search, so its 429 counts whatever round it started in.
                stopAsking(startedIn: pause.round, retryAfter: wait)
            } else {
                searchError = failure?.localizedDescription
            }
        }
    }

    private func stopAsking(startedIn round: Int, retryAfter wait: TimeInterval?) {
        pause.recordRateLimit(startedIn: round, retryAfter: wait, now: .now)
        guard !pause.allowsRequests else { return }
        fetches.values.forEach { $0.work.cancel() }
        fetches = [:]
    }

    /// Fetches one repo's snapshot the first time a row or the detail asks. Every caller waits on the same
    /// fetch; it is cancelled only when all of them have gone away or Hugging Face limits requests, and a finished
    /// fetch is cached unless it was limited.
    func loadReport(for repoID: String) async {
        guard snapshots[repoID] == nil, pause.allowsRequests else { return }
        let fetch = join(repoID)
        let token = fetch.token
        let snapshot = await withTaskCancellationHandler {
            await fetch.work.value
        } onCancel: {
            Task { @MainActor in self.leave(repoID, token: token) }
        }
        if fetches[repoID]?.token == token { fetches[repoID] = nil }
        guard !fetch.work.isCancelled, snapshots[repoID] == nil else { return }
        if let limited = snapshot.rateLimitProblem {
            stopAsking(startedIn: fetch.round, retryAfter: limited.retryAfter)
            return
        }
        snapshots[repoID] = snapshot
        reports[repoID] = CompatibilityEvaluator.evaluate(snapshot, on: currentTarget)
    }

    private func join(_ repoID: String) -> SnapshotFetch {
        if var running = fetches[repoID], running.round == pause.round {
            running.waiters += 1
            fetches[repoID] = running
            return running
        }
        let inspector = inspector
        let started = SnapshotFetch(work: Task { await inspector.snapshot(of: repoID) }, token: UUID(),
                                    round: pause.round, waiters: 1)
        fetches[repoID] = started
        return started
    }

    private func leave(_ repoID: String, token: UUID) {
        guard var running = fetches[repoID], running.token == token else { return }
        running.waiters -= 1
        if running.waiters > 0 {
            fetches[repoID] = running
        } else {
            running.work.cancel()
            fetches[repoID] = nil
        }
    }

    private func reevaluate() {
        let target = currentTarget
        reports = snapshots.mapValues { CompatibilityEvaluator.evaluate($0, on: target) }
    }
}

/// Identifies a row's or page's check: a new round starts the ones a pause left pending.
struct ReportRequest: Hashable {
    let repoID: String
    let round: Int
}

/// One in-flight snapshot fetch and how many views wait on it.
private struct SnapshotFetch {
    let work: Task<RepoSnapshot, Never>
    let token: UUID
    /// ``HuggingFaceRequestPause/round`` when it started.
    let round: Int
    var waiters: Int
}
