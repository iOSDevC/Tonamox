import Foundation
import LocalLLMClientLlama
import Testing
@testable import TonamoxCore

/// What ``ModelManager`` does with the copies a load with an expert cache replaces. Nothing here reaches llama.cpp.
@MainActor
struct ExpertCacheReplacementTests {

    private nonisolated static let gibibyte = 1 << 30

    private let folder: SparseGGUFFolder
    /// About 2.3 GiB with its experts on the CPU, before the cache.
    private let mixture: Model
    private let device = FakeDevice()

    init() throws {
        folder = try SparseGGUFFolder()
        mixture = try Self.mixture(in: folder, named: "mixture.gguf")
    }

    /// A file with no readable header, so nothing replaces the figures given here.
    private static func mixture(in folder: SparseGGUFFolder, named name: String) throws -> Model {
        let file = folder.root.appendingPathComponent(name)
        try Data("placeholder".utf8).write(to: file)
        let routing = ExpertRouting(routedExperts: 128, expertsPerToken: 8, activeSizeMB: 2309, expertSizeMB: 10_240,
                                    offloadResidentSizeMB: 1669)
        return try #require(Model.from(.localFile(file))).loadedInPlace(from: CompatibilityEvaluator.sizingModel(
            format: .gguf, bytes: 12_000 << 20, layers: 24, kvHeads: 8, headDim: 128, experts: routing))
    }

    private func cached(_ gibibytes: Int, of model: Model? = nil) throws -> Model {
        (model ?? mixture).withExpertCache(try #require(ExpertCacheOptions(bytes: gibibytes * Self.gibibyte,
                                                                           reads: .mapped)))
    }

    private func newManager() -> ModelManager {
        let device = device
        return ModelManager { model, sampling, _, _ in
            let name = model.expertCache.map { "\($0.bytes / Self.gibibyte)" } ?? "off"
            return Tonamox(engine: TonamoxEngine(model: model, backend: FakeCopy(name: name, device: device)),
                           sampling: sampling)
        }
    }

    /// The OS reports 9 GiB free, less 6 for each copy in memory.
    private func withFakeMemory<Result>(_ body: () async throws -> Result) async rethrows -> Result {
        let device = device
        return try await HardwareProfile.$availableMemoryReaderOverride.withValue({
            max(0, 9 - 6 * device.copies) * Self.gibibyte
        }, operation: body)
    }

    @Test(arguments: ["evictAll", "evict", "release"])
    func aCopyEvictedEarlierIsStillWaitedFor(by call: String) async throws {
        let manager = newManager()
        let copy = try await HardwareProfile.$availableMemoryReaderOverride.withValue({ 32 << 30 }) {
            try await manager.load(mixture, experts: .cpu)
        }
        switch call {
        case "evictAll": manager.evictAll()
        case "evict": manager.evict(mixture)
        default: manager.release(copy)
        }

        device.release = .timedOut
        #expect(await manager.evictAllAndWait(timeout: .zero) == .timedOut)
        #expect(await manager.evictAllButMostRecentAndWait(timeout: .zero) == .timedOut)
        #expect(manager.state(for: mixture) == .idle && manager.hasInstancesInMemory)
        device.release = .released
        #expect(await manager.evictAllAndWait(timeout: .zero) == .released)
        #expect(!manager.hasInstancesInMemory)
        #expect(device.events == ["load off", "unload off", "freed off"])

        device.release = .timedOut
        #expect(await manager.evictAllAndWait(timeout: .zero) == .released)
    }

    @Test(arguments: [true, false])
    func aLoadInProgressIsCancelledAndWaitedFor(abandonedBefore: Bool) async throws {
        let manager = newManager()
        let (finish, gate) = AsyncStream<Void>.makeStream()
        device.pauses["off"] = finish
        let load = Task {
            try await HardwareProfile.$availableMemoryReaderOverride.withValue({ 32 << 30 }) {
                try await manager.load(mixture, experts: .cpu)
            }
        }
        while device.events.isEmpty { await Task.yield() }
        if abandonedBefore { manager.cancelLoad(mixture) }
        #expect(manager.hasRunningLoads && !manager.hasInstancesInMemory)

        #expect(await manager.cancelLoadsAndEvictAllAndWait(timeout: .milliseconds(20)) == .timedOut)
        #expect(manager.state(for: mixture) == .idle)
        let release = Task { await manager.cancelLoadsAndEvictAllAndWait(timeout: .seconds(30)) }
        try await Task.sleep(for: .milliseconds(20))
        gate.finish()
        #expect(await release.value == .released)
        #expect(!manager.hasRunningLoads && !manager.hasInstancesInMemory)
        #expect(device.events == ["load off", "unload off", "freed off"])
        await #expect(throws: CancellationError.self) { _ = try await load.value }
        #expect(!manager.isLoaded(mixture))
    }

    @Test func aLoadRequestedAfterACancelledOneOutlivesIt() async throws {
        let manager = newManager()
        let (finish, gate) = AsyncStream<Void>.makeStream()
        device.pauses["off"] = finish
        try await HardwareProfile.$availableMemoryReaderOverride.withValue({ 32 << 30 }) {
            let first = Task { try await manager.load(mixture, experts: .cpu) }
            while device.events.isEmpty { await Task.yield() }
            let release = Task { await manager.cancelLoadsAndEvictAllAndWait(timeout: .seconds(30)) }
            await #expect(throws: Never.self) { try await Task.sleep(for: .milliseconds(20)) }
            let (finishSecond, secondGate) = AsyncStream<Void>.makeStream()
            device.pauses["off"] = finishSecond
            let second = Task { try await manager.load(mixture, experts: .cpu) }
            while device.events.count < 2 { await Task.yield() }
            gate.finish()
            await #expect(throws: CancellationError.self) { _ = try await first.value }
            #expect(await release.value == .released)
            let third = Task { try await manager.load(mixture, experts: .cpu) }
            await #expect(throws: Never.self) { try await Task.sleep(for: .milliseconds(20)) }
            secondGate.finish()
            let (kept, joined) = try await (second.value, third.value)
            #expect(kept === joined)
            #expect(device.events.filter { $0 == "load off" }.count == 2)
        }
    }

    @Test func weightsACachedInstanceKeepsAreNotWaitedFor() async throws {
        let manager = newManager()
        device.release = .timedOut
        try await HardwareProfile.$availableMemoryReaderOverride.withValue({ 32 << 30 }) {
            let base = try await manager.load(mixture, experts: .cpu)
            weak var released: Tonamox?
            do {
                let other = try await manager.loadUncached(mixture, temperature: nil)
                (other.engine.backend as? FakeCopy)?.sharedWith = base.engine.backend as? FakeCopy
                released = other
                manager.release(other)
            }
            #expect(released == nil)
            #expect(await manager.evictAllButMostRecentAndWait(timeout: .zero) == .released)
            #expect(await manager.evictAllAndWait(timeout: .zero) == .timedOut)
        }
    }

    @Test func aSmallerCacheReplacesACopyThatFillsTheMemory() async throws {
        let manager = newManager()
        try await withFakeMemory {
            _ = try await manager.load(cached(3), experts: .cpu)
            _ = try await manager.load(cached(2), experts: .cpu)
        }
        #expect(device.events == ["load 3", "unload 3", "freed 3", "load 2"])
    }

    @Test func aCopyThatIsNotFreedRefusesTheNewCache() async throws {
        let manager = newManager()
        device.release = .timedOut
        let tooLarge = ExpertCacheError.tooLarge(requestedBytes: 2 * Self.gibibyte)
        try await withFakeMemory {
            _ = try await manager.load(cached(3), experts: .cpu)
            await #expect(throws: tooLarge) { _ = try await manager.load(cached(2), experts: .cpu) }
        }
        #expect(device.events == ["load 3", "unload 3"])
        #expect(manager.state(for: mixture) == .failed(tooLarge.localizedDescription))
    }

    @Test func theLeastRecentlyUsedCopyIsWaitedForToo() async throws {
        let other = try Self.mixture(in: folder, named: "other.gguf")
        let manager = HardwareProfile.$availableMemoryReaderOverride.withValue({ nil }) { newManager() }
        #expect(manager.memoryBudget == 1, "precondition: one copy at a time")
        try await HardwareProfile.$availableMemoryReaderOverride.withValue({ 32 << 30 }) {
            _ = try await manager.load(cached(3, of: other), experts: .cpu)
            _ = try await manager.load(cached(2), experts: .cpu)
        }
        #expect(device.events == ["load 3", "unload 3", "freed 3", "load 2"])
    }

    @Test func aHopelessCacheLeavesTheLoadedCopyAlone() async throws {
        let manager = newManager()
        try await withFakeMemory {
            _ = try await manager.load(cached(3), experts: .cpu)
            await #expect(throws: ExpertCacheError.self) { _ = try await manager.load(cached(1 << 20), experts: .cpu) }
        }
        #expect(device.events == ["load 3"])
        #expect(manager.state(for: mixture) == .ready)
    }

    @Test func turningTheCacheOffWaitsForNothing() async throws {
        let manager = newManager()
        try await withFakeMemory {
            _ = try await manager.load(cached(3), experts: .cpu)
        }
        try await HardwareProfile.$availableMemoryReaderOverride.withValue({ 32 << 30 }) {
            _ = try await manager.load(mixture, experts: .cpu)
        }
        #expect(device.events == ["load 3", "unload 3", "load off"])
    }

    @Test func aSupersededLoadEndsBeforeTheNewOneStarts() async throws {
        let manager = newManager()
        device.freesOnUnload = true
        let (finish, gate) = AsyncStream<Void>.makeStream()
        device.pauses["3"] = finish
        try await withFakeMemory {
            let (old, new) = try (cached(3), cached(2))
            let first = Task { try await manager.load(old, experts: .cpu) }
            while device.events.isEmpty { await Task.yield() }
            let second = Task { try await manager.load(new, experts: .cpu) }
            // Long enough for a load that does not wait to reach the engine.
            try await Task.sleep(for: .milliseconds(100))
            #expect(device.events == ["load 3"])
            gate.finish()
            await #expect(throws: CancellationError.self) { _ = try await first.value }
            _ = try await second.value
        }
        #expect(device.events == ["load 3", "unload 3", "freed 3", "load 2"])
        #expect(manager.state(for: mixture) == .ready)
    }

    /// Each cancels the other before it runs: neither may wait for the other.
    @Test(.timeLimit(.minutes(1))) func loadsRequestedTogetherNeverWaitForEachOther() async throws {
        let manager = newManager()
        device.freesOnUnload = true
        let (old, new) = try (cached(3), cached(2))
        await withFakeMemory {
            let loads = [old, new].map { model in Task { try await manager.load(model, experts: .cpu) } }
            for load in loads { _ = await load.result }
        }
        #expect(device.copies <= 1)
    }

    @Test func onlyAReadingOfFreeMemoryIgnoresTheCopyBeingReplaced() {
        let measured = HardwareProfile(totalMemoryGB: 32, availableMemoryGB: 3, deviceName: "test")
        func available(replacesCopy: Bool, isMemoryLimit: Bool) -> Double {
            ModelManager.profileBeforeEviction(replacesCopy: replacesCopy, measured: measured,
                                               isMemoryLimit: isMemoryLimit).availableMemoryGB
        }
        #expect(available(replacesCopy: true, isMemoryLimit: false) == 32)
        #expect(available(replacesCopy: true, isMemoryLimit: true) == 3)
        #expect(available(replacesCopy: false, isMemoryLimit: false) == 3)
    }

    // MARK: Routing

    @Test func aModelLeftWithoutExpertOffloadIsRefusedInsteadOfDroppingItsCache() async throws {
        func backend(_ model: Model, availableGB: Double, experts: GGUFExpertPlacement = .automatic)
            -> any InferenceBackend {
            BackendRouter.selectBackend(
                for: model, profile: HardwareProfile(totalMemoryGB: 12, availableMemoryGB: availableGB,
                                                     deviceName: "test"), experts: experts)
        }
        // 5 GiB streams its layers without a cache; 1 GiB fits nothing.
        let routing = ExpertRouting(routedExperts: 128, expertsPerToken: 8, activeSizeMB: 5200, expertSizeMB: 3800,
                                    offloadResidentSizeMB: 5000)
        let streaming = mixture.loadedInPlace(from: CompatibilityEvaluator.sizingModel(
            format: .gguf, bytes: 9000 << 20, layers: 24, kvHeads: 8, headDim: 128, experts: routing))
        #expect(backend(streaming, availableGB: 5) is LayerStreamingBackend)
        for available in [5.0, 1] {
            await #expect(throws: ExpertCacheError.tooLarge(requestedBytes: Self.gibibyte)) {
                try await backend(cached(1, of: streaming), availableGB: available).load { _ in }
            }
        }
        #expect(try backend(cached(1, of: streaming), availableGB: 5, experts: .gpu) is LayerStreamingBackend,
                "experts asked for on the GPU ignore the cache")

        let dense = mixture.loadedInPlace(from: CompatibilityEvaluator.sizingModel(
            format: .gguf, bytes: 9000 << 20, layers: 24, kvHeads: 8, headDim: 128))
        #expect(try backend(cached(1, of: dense), availableGB: 5) is LayerStreamingBackend)
    }

    // MARK: Loaded backend

    private func loadedBackend(_ model: Model, _ placement: GGUFExpertPlacement) async throws -> LlamaCppBackend {
        let backend = LlamaCppBackend(model: model, experts: placement) { _, _, _, load in
            [ExpertCacheLogText.allocated, ExpertCacheLogText.graph].compactMap { ExpertCacheLogLine($0) }
                .forEach { load?.record($0) }
            return IdleTurnEngine()
        }
        try await HardwareProfile.$availableMemoryReaderOverride.withValue({ 32 << 30 }) {
            try await backend.load { _ in }
        }
        return backend
    }

    @Test func theReportOfALoadedModelCarriesItsCache() async throws {
        let report = try #require(await loadedBackend(cached(2), .cpu).runtimeReport)
        #expect(report.expertCacheBytes == 2 * Self.gibibyte)
        #expect(report.expertCacheReads == "mapped")
        #expect(report.expertCacheAllocatedBytes == 4095 * ExpertCacheLogText.mebibyte / 2)
        #expect(report.expertCacheInDecodeGraph == true)

        let ignored = try #require(await loadedBackend(cached(2), .gpu).runtimeReport)
        #expect(ignored.expertCacheBytes == 2 * Self.gibibyte)
        #expect(ignored.expertCacheAllocatedBytes == 0)
        let off = try #require(await loadedBackend(mixture, .cpu).runtimeReport)
        #expect(off.expertCacheBytes == nil && off.expertCacheAllocatedBytes == nil)
    }

    /// The memory another load takes after the first check, while this one waits for the variables.
    @Test func memoryIsReadAgainWhenTheContextIsCreated() async throws {
        let device = device
        let backend = LlamaCppBackend(model: try cached(2), experts: .cpu) { _, _, _, load in
            device.copies = 1
            try load?.creatingContext {}
            Issue.record("the context must not be created")
            return IdleTurnEngine()
        }
        await withFakeMemory {
            await #expect(throws: ExpertCacheError.tooLarge(requestedBytes: 2 * Self.gibibyte)) {
                try await backend.load { _ in }
            }
        }
        #expect(!backend.isLoaded)
    }

    @Test func readModesKeepTheNamesReportsAndSettingsStore() {
        #expect(ExpertCacheOptions.ReadMode.allCases.map(\.rawValue) == ["automatic", "mapped", "direct"])
    }
}

// MARK: - Fixtures

/// The copies in memory and what happened to them. Unchecked: every access is on the main actor, the memory reader's
/// included.
private final class FakeDevice: @unchecked Sendable {
    var copies = 0
    var events: [String] = []
    var release = ModelRelease.released
    /// Otherwise a copy is freed when its release is awaited, as one a decode still holds.
    var freesOnUnload = false
    /// A copy's load goes on, deaf to cancellation, until its stream ends.
    var pauses: [String: AsyncStream<Void>] = [:]

    func free(_ name: String) {
        copies -= 1
        events.append("freed " + name)
    }
}

@MainActor
private final class FakeCopy: InferenceBackend, WeightSharingBackend {
    private let name: String
    private let device: FakeDevice
    private(set) var isLoaded = false
    private var isHeld = false
    weak var sharedWith: FakeCopy?

    init(name: String, device: FakeDevice) {
        self.name = name
        self.device = device
    }

    func load(onProgress: @escaping @MainActor (String) -> Void) async throws {
        device.events.append("load " + name)
        device.copies += 1
        if let pause = device.pauses[name] {
            await Task.detached { for await _ in pause {} }.value
        }
        (isLoaded, isHeld) = (true, true)
    }

    func unload() {
        guard isLoaded else { return }
        isLoaded = false
        device.events.append("unload " + name)
        if device.freesOnUnload { free() }
    }

    func awaitRelease(timeout: Duration) async -> ModelRelease {
        if device.release == .released { free() }
        return device.release
    }

    var hasUnreleasedModels: Bool { isHeld && !isLoaded }

    func sharesWeights(with other: any InferenceBackend) -> Bool {
        sharedWith != nil && sharedWith === other as? FakeCopy
    }

    private func free() {
        guard isHeld else { return }
        isHeld = false
        device.free(name)
    }

    func generate(prompt: String, systemPrompt: String?, maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(prompt: String, systemPrompt: String?, maxTokens: Int, constraint: GenerationConstraint,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(prompt: String, image: PlatformImage?, maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(messages: [[String: String]], maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
}

@MainActor
private final class IdleTurnEngine: GGUFTurnEngine {
    let renderer = LlamaPromptRenderer(template: nil)
    let lastHistory: [LlamaChatMessage] = []
    let rebuildCount = 0
    let isIdle = true
    let modelResources: AnyObject? = nil

    func respond(to messages: [LlamaChatMessage], maxTokens: Int, reasoning: ReasoningPlan,
                 toolLoop: ToolLoopContext, shouldStop: ((Int) -> Bool)?,
                 onPiece: (String) -> Void) async throws -> GGUFTurnReply {
        GGUFTurnReply(text: "", prompt: "", history: [])
    }
}
