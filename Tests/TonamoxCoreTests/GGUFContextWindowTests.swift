import XCTest
@testable import TonamoxCore

/// A GGUF loaded as a local file carried no KV metadata, so every one got the fallback window.
final class GGUFContextWindowTests: XCTestCase {

    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("GGUF Context \(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: Catalogue entry loaded in place

    func testCatalogueGGUFLoadedInPlaceNoLongerGetsTheFallback() throws {
        let entry = Model.qwen35_4b_gguf
        let url = folder.appendingPathComponent(try XCTUnwrap(entry.ggufFilename))
        let local = try XCTUnwrap(Model.from(.localFile(url)))
        let fallback = HardwareAnalyzer.recommendedContextWindow(for: local, availableGB: 12)

        let inPlace = local.loadedInPlace(from: entry)

        XCTAssertEqual(inPlace.id, local.id, "caches and records stay keyed by the local file")
        XCTAssertEqual(inPlace.localFileURL, url)
        XCTAssertEqual(inPlace.kvHeads, entry.kvHeads)
        let window = HardwareAnalyzer.recommendedContextWindow(for: inPlace, availableGB: 12)
        XCTAssertEqual(window, HardwareAnalyzer.recommendedContextWindow(for: entry, availableGB: 12))
        XCTAssertNotEqual(window, fallback)
    }

    func testLoadedInPlaceKeepsTheChosenWindow() throws {
        let url = folder.appendingPathComponent("Inkling-2-Mini-UD-IQ1_S.gguf")
        let local = try XCTUnwrap(Model.from(.localFile(url))).withContextWindow(4096)
        let inPlace = local.loadedInPlace(from: .inkling2_mini_gguf)
        XCTAssertEqual(inPlace.contextWindowOverride, 4096)
        XCTAssertEqual(inPlace.experts?.offloadResidentSizeMB, Model.inkling2_mini_gguf.experts?.offloadResidentSizeMB)
    }

    // MARK: Header on disk

    func testHeaderFillsKVShapeAndCapsAtTheTrainedContext() throws {
        let url = try denseFile(contextLength: 3072)
        let local = try XCTUnwrap(Model.from(.localFile(url)))
        XCTAssertEqual(local.kvHeads, 0, "precondition: a local file has no KV metadata")

        let sized = try XCTUnwrap(local.withLocalHeaderMetadata())

        XCTAssertEqual(sized.id, local.id)
        XCTAssertEqual(sized.kvHeads, 8)
        XCTAssertEqual(sized.headDim, 64)
        XCTAssertEqual(sized.numLayers, 16)
        XCTAssertEqual(sized.maxContextLength, 3072)
        XCTAssertEqual(sized.approximateSizeMB, 512)
        XCTAssertEqual(HardwareAnalyzer.recommendedContextWindow(for: sized, availableGB: 16), 3072,
                       "the fallback tiers are 1024 to 8192 tokens, never 3072")
    }

    @MainActor
    func testRouterSizesTheLlamaWindowFromTheHeader() throws {
        let local = try XCTUnwrap(Model.from(.localFile(try denseFile(contextLength: 3072))))
        let roomy = HardwareProfile(totalMemoryGB: 64, availableMemoryGB: 48, deviceName: "Test", memoryBandwidthGBs: 400)
        let backend = try XCTUnwrap(BackendRouter.selectBackend(for: local, profile: roomy) as? LlamaCppBackend)
        XCTAssertEqual(backend.experts, .gpu)
        XCTAssertEqual(backend.loadParameter().context, 3072)
    }

    func testHeaderReadLeavesAFileWithEveryFigureAlone() throws {
        let url = try denseFile(contextLength: 3072)
        let full = try XCTUnwrap(Model.from(.localFile(url))).loadedInPlace(from: .qwen35_4b_gguf)
        XCTAssertNil(full.withLocalHeaderMetadata(), "a dense entry with size, KV and ceiling needs no read")
    }

    // MARK: Chosen window

    @MainActor
    func testChosenWindowReplacesTheComputedOne() {
        let dense = LlamaCppBackend(model: Model.qwen35_4b_gguf.withContextWindow(4096))
        XCTAssertEqual(dense.loadParameter().context, 4096)

        let offloaded = LlamaCppBackend(model: Model.inkling2_mini_gguf.withContextWindow(8192), experts: .cpu)
        XCTAssertEqual(offloaded.loadParameter().context, 8192, "expert offload's 1,024–2,048 range is automatic only")
    }

    @MainActor
    func testChosenWindowIsClampedToThePlatformAndTheModel() {
        let huge = LlamaCppBackend(model: Model.qwen35_4b_gguf.withContextWindow(10_000_000))
        XCTAssertEqual(huge.loadParameter().context, HardwareAnalyzer.platformContextCeiling)
        let tiny = LlamaCppBackend(model: Model.qwen35_4b_gguf.withContextWindow(16))
        XCTAssertEqual(tiny.loadParameter().context, 512)
        XCTAssertEqual(HardwareAnalyzer.chosenContextWindow(8192, for: limited(.qwen35_4b_gguf, to: 2048)), 2048)
        XCTAssertNil(Model.qwen35_4b_gguf.withContextWindow(4096).withContextWindow(0).contextWindowOverride)
    }

    func testAutomaticWindowFollowsExpertOffload() {
        let phone = HardwareProfile(totalMemoryGB: 12, availableMemoryGB: 6.4, deviceName: "Test", memoryBandwidthGBs: 60)
        let inkling = Model.inkling2_mini_gguf
        XCTAssertNotNil(HardwareAnalyzer.assess(inkling, profile: phone).expertOffload, "precondition")
        XCTAssertEqual(HardwareAnalyzer.automaticContextWindow(for: inkling, profile: phone, availableGB: 6.4),
                       HardwareAnalyzer.offloadContextWindow(for: inkling, availableGB: 6.4))
        XCTAssertEqual(HardwareAnalyzer.automaticContextWindow(for: .qwen35_4b_gguf, profile: phone, availableGB: 6.4),
                       HardwareAnalyzer.recommendedContextWindow(for: .qwen35_4b_gguf, availableGB: 6.4))
    }

    func testKVEstimateInMegabytes() throws {
        let inkling = Model.inkling2_mini_gguf
        let at2048 = try XCTUnwrap(inkling.estimatedKVCacheMB(contextLength: 2048))
        let at8192 = try XCTUnwrap(inkling.estimatedKVCacheMB(contextLength: 8192))
        XCTAssertGreaterThan(at2048, 300)
        XCTAssertGreaterThan(at8192, 3 * at2048)
        XCTAssertNil(Model.fromURL("https://example.com/custom.gguf")?.estimatedKVCacheMB(contextLength: 2048))
    }

    // MARK: Memory admission

    func testRuntimeEstimateCountsTheChosenWindow() {
        let dense = CompatibilityEvaluator.sizingModel(format: .gguf, bytes: 2000 * 1_048_576, layers: 32, kvHeads: 8,
                                                       headDim: 128)
        XCTAssertEqual(dense.withContextWindow(8192).estimatedRuntimeMemoryGB - dense.estimatedRuntimeMemoryGB,
                       dense.estimatedKVCacheGB(contextLength: 8192) - dense.estimatedKVCacheGB(contextLength: 2048),
                       accuracy: 0.001)
    }

    func testChosenWindowThatTipsADenseModelOutOfMemoryIsRefused() {
        let dense = CompatibilityEvaluator.sizingModel(format: .gguf, bytes: 2000 * 1_048_576, layers: 32, kvHeads: 8,
                                                       headDim: 128)
        let phone = HardwareProfile(totalMemoryGB: 12, availableMemoryGB: 2.8, deviceName: "Test")
        XCTAssertEqual(HardwareAnalyzer.assess(dense, profile: phone).fitLevel, .marginal, "precondition")
        XCTAssertFalse(HardwareAnalyzer.chosenContextWindowFits(dense.withContextWindow(8192), profile: phone),
                       "layer streaming would ignore the window")
        XCTAssertTrue(HardwareAnalyzer.chosenContextWindowFits(dense.withContextWindow(4096), profile: phone))
        XCTAssertTrue(HardwareAnalyzer.chosenContextWindowFits(dense, profile: phone))
    }

    func testAdmissionSizesALocalFileFromItsHeader() throws {
        let local = try XCTUnwrap(Model.from(.localFile(try denseFile(contextLength: 8192)))).withContextWindow(8192)
        let sized = BackendRouter.headerSized(local)
        XCTAssertEqual(sized.contextWindowOverride, 8192)
        XCTAssertGreaterThan(sized.estimatedRuntimeMemoryGB, local.estimatedRuntimeMemoryGB + 0.4,
                             "the 512 MB file and its 8,192-token cache, not a flat 0.15 GB")
    }

    // MARK: Cache key

    @MainActor
    func testCacheKeyTellsChosenWindowsApart() {
        let model = Model.qwen35_4b_gguf
        let sampling = SamplingSettings.defaults(for: model)
        let automatic = ModelManager.InstanceKey(base: model, sampling: sampling)
        let chosen = ModelManager.InstanceKey(base: model.withContextWindow(4096), sampling: sampling)
        XCTAssertNotEqual(automatic, chosen)
        XCTAssertEqual(chosen, ModelManager.InstanceKey(base: model.withContextWindow(4096), sampling: sampling))
    }

    @MainActor
    func testCacheKeyTellsSamplingsApartOnlyForMLX() throws {
        let mlx = try XCTUnwrap(ModelRegistry.shared.models.first { $0.format == .mlx })
        let samplings = [SamplingSettings(temperature: 0.2, topP: 0.95), SamplingSettings(temperature: 0.7, topP: 0.95)]
        let keys = { (model: Model) in Set(samplings.map { ModelManager.InstanceKey(base: model, sampling: $0) }) }
        XCTAssertEqual(keys(.qwen35_4b_gguf).count, 1)
        XCTAssertEqual(keys(mlx).count, 2)
        for sampling in samplings {
            XCTAssertTrue(keys(.qwen35_4b_gguf).allSatisfy { $0.serves(.qwen35_4b_gguf, sampling: sampling) })
            XCTAssertEqual(keys(mlx).filter { $0.serves(mlx, sampling: sampling) }.count, 1)
        }
    }

    // MARK: Fixtures

    /// A sparse 512 MiB dense GGUF: 16 blocks, 8 KV heads of 64, trained on `contextLength` tokens.
    private func denseFile(contextLength: Int) throws -> URL {
        var file = GGUFBytes()
        file.key("general.architecture", .string) { $0.string("llama") }
        file.key("llama.block_count", .uint32) { $0.int(UInt32(16)) }
        file.key("llama.context_length", .uint32) { $0.int(UInt32(contextLength)) }
        file.key("llama.embedding_length", .uint32) { $0.int(UInt32(2048)) }
        file.key("llama.attention.head_count", .uint32) { $0.int(UInt32(32)) }
        file.key("llama.attention.head_count_kv", .uint32) { $0.int(UInt32(8)) }
        file.key("llama.attention.key_length", .uint32) { $0.int(UInt32(64)) }
        let url = folder.appendingPathComponent("Dense-1B-Q4_K_M.gguf")
        XCTAssertTrue(FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: file.encoded))
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: 512 * 1_048_576)
        try handle.close()
        return url
    }

    private func limited(_ model: Model, to tokens: Int) -> Model {
        Model(id: model.id, repoID: model.repoID, displayName: model.displayName, category: model.category,
              domain: model.domain, docTags: model.docTags, format: model.format,
              approximateSizeMB: model.approximateSizeMB, isUncensored: model.isUncensored, license: model.license,
              ggufFilename: model.ggufFilename, defaultDocumentPrompt: model.defaultDocumentPrompt,
              numLayers: model.numLayers, kvHeads: model.kvHeads, headDim: model.headDim, kvLayers: model.kvLayers,
              experts: model.experts, maxContextLength: tokens, downloadURL: nil, localFileURL: nil)
    }
}
