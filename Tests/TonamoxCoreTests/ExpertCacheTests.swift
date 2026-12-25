import Foundation
import LocalLLMClientLlama
import Testing
@testable import TonamoxCore

@MainActor
struct ExpertCacheTests {

    private static let twoGiB = 2 << 30
    private let cached: ExpertCacheOptions
    private let mixture: Model

    init() throws {
        cached = try #require(ExpertCacheOptions(bytes: Self.twoGiB, reads: .direct))
        let routing = ExpertRouting(routedExperts: 128, expertsPerToken: 8, activeSizeMB: 2309, expertSizeMB: 10_240,
                                    offloadResidentSizeMB: 1669)
        mixture = CompatibilityEvaluator.sizingModel(format: .gguf, bytes: 12_000 << 20, layers: 24, kvHeads: 8,
                                                     headDim: 128, experts: routing)
    }

    // MARK: Option

    @Test func optionNeedsAPositiveSize() throws {
        #expect(ExpertCacheOptions(bytes: 0) == nil)
        #expect(ExpertCacheOptions(bytes: -1) == nil)
        #expect(ExpertCacheOptions(bytes: 1)?.reads == .automatic)
        #expect(try JSONDecoder().decode(ExpertCacheOptions.self, from: JSONEncoder().encode(cached)) == cached)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(ExpertCacheOptions.self, from: Data(#"{"bytes": 0, "reads": "mapped"}"#.utf8))
        }
    }

    @Test func everyRebuilderKeepsTheOption() throws {
        let folder = try SparseGGUFFolder()
        let local = try folder.model(of: Qwen4Fixture.set()).withExpertCache(cached)

        #expect(local.expertCache == cached)
        #expect(local.withContextWindow(4096).expertCache == cached)
        #expect(local.loadedInPlace(from: mixture).expertCache == cached)
        #expect(try #require(local.withLocalHeaderMetadata()).expertCache == cached)
        #expect(try #require(local.withLocalExpertFootprint()).expertCache == cached)
        #expect(local.withExpertCache(nil).expertCache == nil)
    }

    @Test func optionAloneIsNoReasonToResize() throws {
        let folder = try SparseGGUFFolder()
        let sized = try #require(folder.model(of: Qwen4Fixture.set()).withLocalHeaderMetadata())
        #expect(sized.withExpertCache(cached).withLocalHeaderMetadata() == nil)
    }

    // MARK: Client options

    private func backend(_ model: Model, _ placement: GGUFExpertPlacement) -> LlamaCppBackend {
        LlamaCppBackend(model: model, experts: placement)
    }

    @Test func offPassesNoCache() {
        let options = LlamaCppBackend(model: mixture, experts: .cpu).loadParameter().options
        #expect(options.moeCacheBytes == 0)
        #expect(options.physicalBatch == 256)
        #expect(options.offloadHostOps == false)
        #expect(!LlamaCppBackend(model: mixture, experts: .cpu).allocatesExpertCache)
    }

    @Test func onlyExpertsOnTheCPUGetTheCache() {
        let model = mixture.withExpertCache(cached)
        for placement in [GGUFExpertPlacement.cpu, .cpuFirstLayers(4)] {
            let backend = backend(model, placement)
            let options = backend.loadParameter().options
            #expect(options.moeCacheBytes == Self.twoGiB)
            #expect(options.physicalBatch == 256)
            #expect(options.offloadHostOps == false)
            #expect(backend.allocatesExpertCache)
        }
        let whole = LlamaCppBackend(model: model, experts: .gpu)
        #expect(whole.loadParameter().options.moeCacheBytes == 0)
        #expect(!whole.allocatesExpertCache)
    }

    @Test func constrainedClientGetsNoCacheBesideALoadedOne() {
        let backend = LlamaCppBackend(model: mixture.withExpertCache(cached), experts: .cpu)
        #expect(backend.loadParameter().options.moeCacheBytes == Self.twoGiB)
        #expect(backend.constrainedParameter(window: 1024, format: .json).options.moeCacheBytes == 0)
    }

    @Test func denseModelWithForcedCPUPlacementGetsNoCache() {
        let dense = CompatibilityEvaluator.sizingModel(format: .gguf, bytes: 2000 << 20, layers: 32, kvHeads: 8,
                                                       headDim: 128)
        let backend = LlamaCppBackend(model: dense.withExpertCache(cached), experts: .cpu)
        #expect(backend.loadParameter().options.moeCacheBytes == 0)
    }

    @Test func everyContextAsksForOneOutputRow() {
        var parameters = [LayerStreamingBackend(model: mixture).loadParameter()]
        for model in [mixture, mixture.withExpertCache(cached)] {
            for placement in [GGUFExpertPlacement.gpu, .cpu] {
                let backend = backend(model, placement)
                parameters += [backend.loadParameter(), backend.constrainedParameter(window: 1024, format: .json)]
            }
        }
        #expect(parameters.map(\.options.maxOutputRows) == Array(repeating: 1, count: 9))
    }

    // MARK: Instances

    private func variants() throws -> [Model] {
        [mixture, mixture.withExpertCache(cached),
         mixture.withExpertCache(try #require(ExpertCacheOptions(bytes: 3 << 30, reads: .direct))),
         mixture.withExpertCache(try #require(ExpertCacheOptions(bytes: Self.twoGiB, reads: .mapped)))]
    }

    private func key(_ model: Model) -> ModelManager.InstanceKey {
        ModelManager.InstanceKey(base: model, sampling: .defaults(for: mixture))
    }

    @Test func instanceKeysDifferBySizeAndReadMode() throws {
        #expect(Set(try variants().map(key)).count == 4)
    }

    @Test func anotherSizeOrModeIsNotLoadedAndReplacesTheCopy() throws {
        let sampling = SamplingSettings.defaults(for: mixture)
        let models = try variants()
        for (index, loaded) in models.enumerated() {
            let key = key(loaded)
            for (other, asked) in models.enumerated() {
                #expect(key.serves(asked, sampling: sampling) == (index == other))
                #expect(key.isReplaced(by: asked) == (index != other))
            }
            #expect(!key.serves(loaded.withContextWindow(4096), sampling: sampling))
            #expect(key.isReplaced(by: loaded.withContextWindow(4096)))
            #expect(!key.isReplaced(by: .qwen35_4b_gguf), "another model is left alone")
        }
    }

    @Test func refusedCacheIsReportedBeforeTheDownload() async throws {
        let huge = try #require(ExpertCacheOptions(bytes: 1 << 50))
        // An absent local file never reaches the network, even if the check is gone.
        let absent = FileManager.default.temporaryDirectory.appendingPathComponent("absent \(UUID().uuidString).gguf")
        let model = try #require(Model.from(.localFile(absent))).loadedInPlace(from: mixture).withExpertCache(huge)
        await #expect(throws: ExpertCacheError.tooLarge(requestedBytes: 1 << 50)) {
            _ = try await ModelManager.shared.load(model, experts: .cpu)
        }
        guard case .failed = ModelManager.shared.state(for: model) else {
            Issue.record("the refusal must show in the model's state")
            return
        }
        ModelManager.shared.evict(model)
    }

    @Test func evictedCopiesAreWaitedFor() async throws {
        func release(_ outcomes: ModelRelease...) async throws {
            let evicted = outcomes.map {
                Tonamox(engine: TonamoxEngine(model: mixture, backend: ScriptedEviction(outcome: $0)))
            }
            try await ModelManager.releaseBeforeExpertCache(evicted, requestedBytes: Self.twoGiB, timeout: .zero)
        }

        try await release()
        try await release(.released, .released)
        await #expect(throws: ExpertCacheError.tooLarge(requestedBytes: Self.twoGiB)) {
            try await release(.released, .timedOut)
        }
        await #expect(throws: CancellationError.self) { try await release(.cancelled) }
    }

    // MARK: Support

    @Test func anyMixtureOfExpertsOnDiskAcceptsACache() throws {
        let folder = try SparseGGUFFolder()
        #expect(try folder.model(of: Qwen4Fixture.set()).acceptsExpertCache())
        #expect(try !folder.model(of: Qwen4Fixture.set(experts: false)).acceptsExpertCache())

        let inkling = folder.root.appendingPathComponent("inkling.gguf")
        try InklingFixture.bytes().encoded.write(to: inkling)
        #expect(try #require(Model.from(.localFile(inkling))).acceptsExpertCache())
        let absent = folder.root.appendingPathComponent("absent.gguf")
        #expect(try !#require(Model.from(.localFile(absent))).acceptsExpertCache())
    }
}

@MainActor
private final class ScriptedEviction: InferenceBackend {
    private let outcome: ModelRelease
    let isLoaded = false

    init(outcome: ModelRelease) {
        self.outcome = outcome
    }

    func awaitRelease(timeout: Duration) async -> ModelRelease { outcome }
    func load(onProgress: @escaping @MainActor (String) -> Void) async throws {}
    func unload() {}

    func generate(prompt: String, systemPrompt: String?, maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(prompt: String, systemPrompt: String?, maxTokens: Int, constraint: GenerationConstraint,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(prompt: String, image: PlatformImage?, maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(messages: [[String: String]], maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
}
