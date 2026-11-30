import Testing
import TerminalBridgeKit

/// An LRU cache of names, most recently used first, that records what was resident when each load began.
@MainActor
private final class FakeModelCache: ResidentModelCache {
    var resident: [String]
    var failure: (any Error)?
    private(set) var residentWhenLoading: [[String]] = []
    private(set) var loads: [String] = []

    init(resident: [String]) {
        self.resident = resident
    }

    func isResident(_ weights: String) -> Bool {
        resident.contains(weights)
    }

    func releaseAll() async -> Bool {
        resident = []
        return true
    }

    func releaseAllButMostRecent() {
        resident = Array(resident.prefix(1))
    }

    func load(_ weights: String) async throws -> String {
        if let index = resident.firstIndex(of: weights) {
            resident.remove(at: index)
            resident.insert(weights, at: 0)
            return weights
        }
        residentWhenLoading.append(resident)
        loads.append(weights)
        if let failure { throw failure }
        resident.insert(weights, at: 0)
        return weights
    }
}

/// Holds released models as freeing until the test ends their release, the way a decode still running on the
/// outgoing model delays its free.
@MainActor
private final class DeferredReleaseCache: ResidentModelCache {
    private(set) var resident: [String]
    private(set) var freeing: [String] = []
    private(set) var freeingWhenLoading: [[String]] = []
    private var pendingRelease: CheckedContinuation<Bool, Never>?
    let releaseStarted: AsyncStream<Void>
    private let releaseStartedSink: AsyncStream<Void>.Continuation

    init(resident: [String]) {
        self.resident = resident
        (releaseStarted, releaseStartedSink) = AsyncStream<Void>.makeStream()
    }

    func isResident(_ weights: String) -> Bool {
        resident.contains(weights)
    }

    func releaseAll() async -> Bool {
        freeing += resident
        resident = []
        return await withCheckedContinuation { continuation in
            pendingRelease = continuation
            releaseStartedSink.yield()
        }
    }

    /// Ends the release `releaseAll` is waiting for; `freed` false is a wait that ran out with the model resident.
    func finishRelease(freed: Bool) {
        if freed { freeing = [] }
        pendingRelease?.resume(returning: freed)
        pendingRelease = nil
    }

    func releaseAllButMostRecent() {
        resident = Array(resident.prefix(1))
    }

    func load(_ weights: String) async throws -> String {
        if let index = resident.firstIndex(of: weights) {
            resident.remove(at: index)
        } else {
            freeingWhenLoading.append(freeing)
        }
        resident.insert(weights, at: 0)
        return weights
    }

    func waitForReleaseToStart() async {
        for await _ in releaseStarted { return }
    }
}

private struct LoadFailed: Error {}

@MainActor
@Suite struct SingleResidentLoadTests {
    @Test func switchingReleasesTheOutgoingModelBeforeLoading() async throws {
        let cache = FakeModelCache(resident: ["qwen-4b"])
        let served = try await SingleResidentLoad.load("bonsai-27b", in: cache)
        #expect(served == "bonsai-27b")
        #expect(cache.residentWhenLoading == [[]])
        #expect(cache.resident == ["bonsai-27b"])
    }

    @Test func everyStaleModelIsReleasedBeforeLoading() async throws {
        let cache = FakeModelCache(resident: ["qwen-4b", "gemma-e2b", "lfm-1b"])
        _ = try await SingleResidentLoad.load("bonsai-27b", in: cache)
        #expect(cache.residentWhenLoading == [[]])
        #expect(cache.resident == ["bonsai-27b"])
    }

    @Test func aCachedModelIsKeptAndTheOthersReleased() async throws {
        let cache = FakeModelCache(resident: ["gemma-e2b", "qwen-4b"])
        let served = try await SingleResidentLoad.load("qwen-4b", in: cache)
        #expect(served == "qwen-4b")
        #expect(cache.loads.isEmpty)
        #expect(cache.resident == ["qwen-4b"])
    }

    @Test func theOnlyCachedModelIsReusedWithoutALoad() async throws {
        let cache = FakeModelCache(resident: ["qwen-4b"])
        _ = try await SingleResidentLoad.load("qwen-4b", in: cache)
        #expect(cache.loads.isEmpty)
        #expect(cache.resident == ["qwen-4b"])
    }

    @Test func anEmptyCacheLoadsTheModel() async throws {
        let cache = FakeModelCache(resident: [])
        _ = try await SingleResidentLoad.load("bonsai-27b", in: cache)
        #expect(cache.loads == ["bonsai-27b"])
        #expect(cache.resident == ["bonsai-27b"])
    }

    @Test func aFailedLoadLeavesNothingResidentAndRethrows() async {
        let cache = FakeModelCache(resident: ["qwen-4b"])
        cache.failure = LoadFailed()
        await #expect(throws: LoadFailed.self) {
            _ = try await SingleResidentLoad.load("bonsai-27b", in: cache)
        }
        #expect(cache.residentWhenLoading == [[]])
        #expect(cache.resident.isEmpty)
    }

    @Test func theLoadWaitsUntilTheOutgoingModelIsFreed() async throws {
        let cache = DeferredReleaseCache(resident: ["qwen-4b"])
        let switching = Task { try await SingleResidentLoad.load("bonsai-27b", in: cache) }
        await cache.waitForReleaseToStart()
        #expect(cache.freeingWhenLoading.isEmpty)
        #expect(cache.freeing == ["qwen-4b"])

        cache.finishRelease(freed: true)
        #expect(try await switching.value == "bonsai-27b")
        #expect(cache.freeingWhenLoading == [[]])
        #expect(cache.resident == ["bonsai-27b"])
    }

    @Test func aReleaseThatRunsOutRefusesTheLoad() async {
        let cache = DeferredReleaseCache(resident: ["qwen-4b"])
        let switching = Task { try await SingleResidentLoad.load("bonsai-27b", in: cache) }
        await cache.waitForReleaseToStart()
        cache.finishRelease(freed: false)
        await #expect(throws: OutgoingModelStillResident.self) { try await switching.value }
        #expect(cache.freeingWhenLoading.isEmpty)
        #expect(cache.resident.isEmpty)
    }

    @Test func aLoadCancelledDuringTheReleaseNeverStarts() async {
        let cache = DeferredReleaseCache(resident: ["qwen-4b"])
        let switching = Task { try await SingleResidentLoad.load("bonsai-27b", in: cache) }
        await cache.waitForReleaseToStart()
        switching.cancel()
        cache.finishRelease(freed: false)
        await #expect(throws: CancellationError.self) { try await switching.value }
        #expect(cache.freeingWhenLoading.isEmpty)
    }

    @Test func aCachedModelDoesNotWaitForAnyRelease() async throws {
        let cache = DeferredReleaseCache(resident: ["gemma-e2b", "qwen-4b"])
        #expect(try await SingleResidentLoad.load("qwen-4b", in: cache) == "qwen-4b")
        #expect(cache.freeing.isEmpty)
        #expect(cache.resident == ["qwen-4b"])
    }
}
