import Foundation
import Testing
@testable import TonamoxCore

@MainActor
@Suite struct ModelReleaseTests {
    @Test func anIdleEngineIsFreedAsSoonAsItIsHeld() async {
        let tracker = ModelReleaseTracker()
        weak var probe: FakeWeights?
        do {
            let weights = FakeWeights()
            probe = weights
            tracker.hold(FakeTurnEngine(decode: FakeDecode(running: false), resources: weights))
        }
        #expect(probe == nil)
        #expect(tracker.pendingCount == 0)
        #expect(await tracker.awaitRelease(timeout: .zero) == .released)
    }

    @Test func aBusyEngineIsFreedOnlyAfterItsDecodeEnds() async {
        let tracker = ModelReleaseTracker()
        let decode = FakeDecode(running: true)
        weak var probe: FakeWeights?
        do {
            let weights = FakeWeights()
            probe = weights
            tracker.hold(FakeTurnEngine(decode: decode, resources: weights))
        }
        #expect(await tracker.awaitRelease(timeout: .milliseconds(20)) == .timedOut)
        #expect(probe != nil)
        #expect(tracker.pendingCount == 1)
        #expect(tracker.hasUnreleasedModels)

        let waiting = Task { await tracker.awaitRelease(timeout: .seconds(5)) }
        decode.running = false
        #expect(await waiting.value == .released)
        #expect(probe == nil)
        #expect(!tracker.hasUnreleasedModels)
        #expect(tracker.pendingCount == 0)
    }

    @Test func anEngineDroppedAtItsDeadlineIsWatchedUntilItsDecoderLetsGo() async {
        let tracker = ModelReleaseTracker()
        weak var probe: FakeWeights?
        // The detached decoder's own reference, as it holds a `LlamaTurnCore`.
        var decoderReference: FakeWeights?
        do {
            let weights = FakeWeights()
            probe = weights
            decoderReference = weights
            tracker.hold(FakeTurnEngine(decode: FakeDecode(running: true), resources: weights), for: .zero)
        }
        #expect(tracker.pendingCount == 0)
        #expect(decoderReference != nil)
        #expect(await tracker.awaitRelease(timeout: .milliseconds(20)) == .timedOut)

        decoderReference = nil
        #expect(probe == nil)
        #expect(await tracker.awaitRelease(timeout: .zero) == .released)
    }

    @Test func aDedicatedClientStillDecodingKeepsTheReleasePending() async {
        let tracker = ModelReleaseTracker()
        var client: FakeWeights? = FakeWeights()
        if let client { tracker.watched.watch(client) }
        #expect(await tracker.awaitRelease(timeout: .milliseconds(10)) == .timedOut)
        client = nil
        #expect(client == nil)
        #expect(await tracker.awaitRelease(timeout: .zero) == .released)
    }

    @Test func aCancelledWaitSaysSoAndLeavesTheEngineHeld() async {
        let tracker = ModelReleaseTracker()
        tracker.hold(FakeTurnEngine(decode: FakeDecode(running: true), resources: FakeWeights()))
        let waiting = Task { await tracker.awaitRelease(timeout: .seconds(5)) }
        waiting.cancel()
        #expect(await waiting.value == .cancelled)
        #expect(tracker.pendingCount == 1)
    }

    @Test func nothingUnloadedIsAlreadyReleased() async {
        #expect(await ModelReleaseTracker().awaitRelease(timeout: .zero) == .released)
        let backend = LlamaCppBackend(model: .abliterated_qwen35_4b_gguf)
        #expect(await backend.unloadAndAwaitRelease(timeout: .zero) == .released)
        #expect(await DefaultReleaseBackend().awaitRelease(timeout: .zero) == .released)
    }

    @Test func combiningKeepsTheWorstOutcome() {
        #expect(ModelRelease.released.combined(with: .released) == .released)
        #expect(ModelRelease.released.combined(with: .timedOut) == .timedOut)
        #expect(ModelRelease.timedOut.combined(with: .cancelled) == .cancelled)
        #expect(ModelRelease.cancelled.combined(with: .released) == .cancelled)
    }

    @Test func aLlamaBackendReportsAModelADecodeStillHolds() async throws {
        let decode = FakeDecode(running: true)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("release-\(UUID().uuidString).gguf")
        try Data("placeholder".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let model = try #require(Model.from(.localFile(url)))
        let backend = LlamaCppBackend(model: model) { _, _, _, _ in
            FakeTurnEngine(decode: decode, resources: FakeWeights())
        }
        try await backend.load { _ in }
        #expect(!backend.hasUnreleasedModels)
        backend.unload()
        #expect(backend.hasUnreleasedModels)
        decode.running = false
        #expect(!backend.hasUnreleasedModels)
    }

    @Test func evictionWaitsForEveryInstanceWithinOneDeadline() async {
        let backends = [ScriptedReleaseBackend(outcome: .released), ScriptedReleaseBackend(outcome: .timedOut),
                        ScriptedReleaseBackend(outcome: .released)]
        let outcome = await ModelManager.awaitRelease(of: backends.map(Self.instance), timeout: .seconds(1))
        #expect(outcome == .timedOut)
        #expect(backends.allSatisfy { $0.waits.count == 1 })
        #expect(backends.flatMap(\.waits).allSatisfy { $0 <= .seconds(1) })
    }

    @Test func aCancelledEvictionWaitStopsAtOnce() async {
        let backends = [ScriptedReleaseBackend(outcome: .cancelled), ScriptedReleaseBackend(outcome: .released)]
        let outcome = await ModelManager.awaitRelease(of: backends.map(Self.instance), timeout: .seconds(1))
        #expect(outcome == .cancelled)
        #expect(backends[1].waits.isEmpty)
    }

    private static func instance(_ backend: ScriptedReleaseBackend) -> Tonamox {
        Tonamox(engine: TonamoxEngine(model: .abliterated_qwen35_4b_gguf, backend: backend))
    }
}

// MARK: - Fixtures

/// Stands for a model's weights and contexts.
private final class FakeWeights {}

/// Whether the fake engine's background decode is still running; shared so a test can end it without holding the
/// engine.
@MainActor
private final class FakeDecode {
    var running: Bool

    init(running: Bool) {
        self.running = running
    }
}

@MainActor
private final class FakeTurnEngine: GGUFTurnEngine {
    let renderer = LlamaPromptRenderer(template: nil)
    let lastHistory: [LlamaChatMessage] = []
    let rebuildCount = 0
    private let decode: FakeDecode
    private let resources: FakeWeights

    init(decode: FakeDecode, resources: FakeWeights) {
        self.decode = decode
        self.resources = resources
    }

    var isIdle: Bool { !decode.running }
    var modelResources: AnyObject? { resources }

    func respond(to messages: [LlamaChatMessage], sampling: SamplingSettings, maxTokens: Int,
                 reasoning: ReasoningPlan, toolLoop: ToolLoopContext, shouldStop: ((Int) -> Bool)?,
                 onPiece: (String) -> Void) async throws -> GGUFTurnReply {
        GGUFTurnReply(text: "", prompt: "", history: [])
    }
}

/// Answers every release wait with `outcome` and records the timeout it was given.
@MainActor
private final class ScriptedReleaseBackend: InferenceBackend {
    private let outcome: ModelRelease
    private(set) var waits: [Duration] = []

    init(outcome: ModelRelease) {
        self.outcome = outcome
    }

    var isLoaded: Bool { false }
    func load(onProgress: @escaping @MainActor (String) -> Void) async throws {}
    func generate(prompt: String, systemPrompt: String?, maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(prompt: String, systemPrompt: String?, maxTokens: Int, constraint: GenerationConstraint,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(prompt: String, image: PlatformImage?, maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(messages: [[String: String]], maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func unload() {}

    func awaitRelease(timeout: Duration) async -> ModelRelease {
        waits.append(timeout)
        return outcome
    }
}

/// Implements only what `InferenceBackend` required before `awaitRelease(timeout:)`.
@MainActor
private final class DefaultReleaseBackend: InferenceBackend {
    var isLoaded: Bool { false }
    func load(onProgress: @escaping @MainActor (String) -> Void) async throws {}
    func generate(prompt: String, systemPrompt: String?, maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(prompt: String, systemPrompt: String?, maxTokens: Int, constraint: GenerationConstraint,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(prompt: String, image: PlatformImage?, maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(messages: [[String: String]], maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func unload() {}
}
