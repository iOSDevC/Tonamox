import XCTest
import LocalLLMClientLlama
@testable import TonamoxCore

final class ExpertOffloadTests: XCTestCase {

    private let mebibyte: Int64 = 1_048_576

    // MARK: - Tensor table

    func testTensorTableSizesRunToTheNextOffsetAndTheFileEnd() throws {
        var file = GGUFBytes(tensorCount: 3)
        file.key("general.architecture", .string) { $0.string("llama") }
        file.key("general.alignment", .uint32) { $0.int(UInt32(64)) }
        file.tensor("b.weight", offset: 100)
        file.tensor("a.weight", offset: 0)
        file.tensor("c.weight", offset: 160)
        let data = file.encoded

        let header = try GGUFHeaderParser.parse(data, readsTensorTable: true)
        let table = try XCTUnwrap(header.tensors)

        XCTAssertEqual(table.dataStart, UInt64((data.count + 63) / 64 * 64))
        XCTAssertEqual(table.records.map(\.name), ["b.weight", "a.weight", "c.weight"])
        XCTAssertEqual(table.tensorBytes(fileSize: table.dataStart + 400), ["a.weight": 100, "b.weight": 60, "c.weight": 240])
        XCTAssertNil(table.tensorBytes(fileSize: table.dataStart + 160), "the last offset must lie inside the file")
    }

    func testTensorTableNeedsTheOptInAndTheWholeSection() throws {
        var file = GGUFBytes(tensorCount: 2)
        file.key("general.architecture", .string) { $0.string("llama") }
        file.tensor("a.weight", offset: 0)
        file.tensor("b.weight", offset: 32)
        let data = file.encoded

        XCTAssertNil(try GGUFHeaderParser.parse(data).tensors)
        XCTAssertNil(try GGUFHeaderParser.parse(data.prefix(data.count - 3), readsTensorTable: true).tensors)
        XCTAssertEqual(try GGUFHeaderParser.parse(data, readsTensorTable: true).tensors?.dataStart,
                       UInt64((data.count + 31) / 32 * 32), "32-byte alignment by default")
    }

    // MARK: - Footprint

    func testExpertPatternIsTheForksPattern() {
        XCTAssertEqual(ExpertFootprint.expertTensorPattern, LlamaClient.ExpertPlacement.expertTensorPattern)
    }

    func testFootprintSplitsRoutedExpertsEmbeddingAndTheRest() throws {
        let footprint = try XCTUnwrap(ExpertFootprint.measure(tensorBytes: [
            "token_embd.weight": 10, "output.weight": 6, "blk.0.attn_q.weight": 5, "blk.0.ffn_gate_inp.weight": 1,
            "blk.0.ffn_up_shexp.weight": 4, "blk.0.ffn_gate_up_exps.weight": 70, "blk.0.ffn_down_exps.weight": 30,
        ]))

        XCTAssertEqual(footprint, ExpertFootprint(expertBytes: 100, inputEmbeddingBytes: 10, residentBytes: 16))
        XCTAssertNil(ExpertFootprint.measure(tensorBytes: ["blk.0.ffn_up.weight": 10]), "a dense model has no footprint")
    }

    func testTiedEmbeddingStaysResidentBecauseTheHeadIsADuplicate() throws {
        let footprint = try XCTUnwrap(ExpertFootprint.measure(tensorBytes: [
            "token_embd.weight": 10, "blk.0.attn_q.weight": 5, "blk.0.ffn_down_exps.weight": 100,
        ]))

        XCTAssertEqual(footprint, ExpertFootprint(expertBytes: 100, inputEmbeddingBytes: 0, residentBytes: 15))
    }

    func testNonPositiveFirstLayerCountIsPlainGPUPlacement() {
        XCTAssertEqual(LlamaCppBackend.placement(.cpuFirstLayers(0)), .gpu)
        XCTAssertEqual(LlamaCppBackend.placement(.cpuFirstLayers(-2)), .gpu)
        XCTAssertEqual(LlamaCppBackend.placement(.cpuFirstLayers(3)), .cpuFirstLayers(3))
    }

    func testRoutingScalesToAnotherQuant() throws {
        let footprint = ExpertFootprint(expertBytes: 800 * mebibyte, inputEmbeddingBytes: 100 * mebibyte,
                                        residentBytes: 100 * mebibyte)
        let routing = try XCTUnwrap(footprint.routing(routedExperts: 128, expertsPerToken: 8,
                                                      scaledBytes: 2000 * mebibyte))

        XCTAssertEqual(routing.expertSizeMB, 1600)
        XCTAssertEqual(routing.offloadResidentSizeMB, 200)
        XCTAssertEqual(routing.activeSizeMB, 400 + 100)
        XCTAssertNil(footprint.routing(routedExperts: 1, expertsPerToken: 1))
    }

    func testExpertRoutingDecodesEntriesWrittenBeforeOffload() throws {
        let old = Data(#"{"routedExperts": 62, "expertsPerToken": 6, "activeSizeMB": 747}"#.utf8)
        let routing = try JSONDecoder().decode(ExpertRouting.self, from: old)

        XCTAssertEqual(routing, ExpertRouting(routedExperts: 62, expertsPerToken: 6, activeSizeMB: 747))
        XCTAssertNil(routing.expertSizeMB)
        let measured = ExpertRouting(routedExperts: 128, expertsPerToken: 8, activeSizeMB: 1656, expertSizeMB: 5234,
                                     offloadResidentSizeMB: 1080)
        XCTAssertEqual(try JSONDecoder().decode(ExpertRouting.self, from: JSONEncoder().encode(measured)), measured)
    }

    // MARK: - Inkling 2 Mini (inkling2_loop)

    func testInklingLoopSlotsAndConvolutionStateSizeTheCache() throws {
        let header = try InklingFixture.header()
        let shape = try XCTUnwrap(KVCacheLayout.derive(gguf: header))

        XCTAssertEqual(header.loopSlotBlocks?.count, 48)
        XCTAssertEqual(shape.layout.fullAttentionLayers, 8)
        XCTAssertEqual(shape.layout.slidingLayers, 40)
        XCTAssertEqual(shape.layout.recurrentLayers, 0)
        XCTAssertEqual(shape.layout.recurrentStateBytes, 48 * (2 * 8 * 128 + 2 * 2304) * 3 * 4)
        XCTAssertEqual(shape.kvHeads, 8)
        XCTAssertEqual(shape.headDim, 128)
    }

    func testInklingWithoutTheLoopKeysKeepsOneSlotPerBlock() throws {
        let header = try InklingFixture.header(loop: false, architecture: "inkling2")
        let shape = try XCTUnwrap(KVCacheLayout.derive(gguf: header))

        XCTAssertNil(header.loopSlotBlocks)
        XCTAssertEqual(shape.layout.cachedLayers, 24)
        XCTAssertEqual(shape.layout.recurrentStateBytes, 24 * (2 * 8 * 128 + 2 * 2304) * 3 * 4)
    }

    func testInklingIQ1SFitsWithExpertOffloadOnIPhone17Pro() throws {
        let report = CompatibilityEvaluator.evaluate(try InklingFixture.snapshot(), on: .iPhone17Pro)
        let fit = try XCTUnwrap(report.quantFits.first { $0.option.label == "IQ1_S" }?.memory)
        let plan = try XCTUnwrap(fit.expertOffload)

        XCTAssertEqual(fit.rating, .marginal)
        XCTAssertEqual(fit.requiredGB, plan.residentGB)
        XCTAssertEqual(plan.mappedExpertsGB, 5234.0 / 1024, accuracy: 0.01)
        XCTAssertEqual(plan.residentWeightsGB, 1080.0 / 1024, accuracy: 0.01)
        XCTAssertEqual(plan.contextLength, 2048)
        XCTAssertEqual(plan.residentGB, 1.9, accuracy: 0.1)
        XCTAssertTrue(fit.summary.hasPrefix("Expert offload · 1.9 of 6.4 GB (+5.1 GB mapped)"), fit.summary)

        let finding = try XCTUnwrap(report.findings.first { $0.rule == "fit" })
        XCTAssertEqual(finding.level, .caveat)
        XCTAssertEqual(finding.title, "Fits with expert offload on iPhone 17 Pro (12 GB)")
        XCTAssertTrue(finding.detail.contains("0 of 2 single-file versions load fully, 2 only with expert offload."),
                      finding.detail)
        XCTAssertTrue(finding.detail.contains("Not measured on a device."))
        XCTAssertEqual(report.status, .runnableWithCaveats)
        XCTAssertEqual(report.suggestedEntry?.experts?.expertSizeMB, 5234)
        XCTAssertEqual(report.suggestedEntry?.experts?.offloadResidentSizeMB, 1080)
    }

    func testWithoutTheTensorTableInklingNeedsLayerStreamingWhichTheIPhoneDoesNotOffer() throws {
        let report = CompatibilityEvaluator.evaluate(try InklingFixture.snapshot(withTable: false), on: .iPhone17Pro)
        let fit = try XCTUnwrap(report.quantFits.first { $0.option.label == "IQ1_S" }?.memory)

        XCTAssertNil(fit.expertOffload)
        XCTAssertEqual(fit.rating, .tooLarge)
        XCTAssertTrue(fit.needsLayerStreaming)
    }

    // MARK: - Decision

    private func moe(sizeMB: Int, residentMB: Int, expertsMB: Int, maxContext: Int? = nil) -> Model {
        let routing = ExpertRouting(routedExperts: 128, expertsPerToken: 8, activeSizeMB: residentMB + expertsMB / 16,
                                    expertSizeMB: expertsMB, offloadResidentSizeMB: residentMB)
        let base = CompatibilityEvaluator.sizingModel(format: .gguf, bytes: Int64(sizeMB) * mebibyte, layers: 24,
                                                      kvHeads: 8, headDim: 128, experts: routing)
        guard let maxContext else { return base }
        return Model(id: base.id, repoID: base.repoID, displayName: base.displayName, category: base.category,
                     domain: nil, docTags: false, format: .gguf, approximateSizeMB: base.approximateSizeMB,
                     isUncensored: false, license: nil, ggufFilename: nil, defaultDocumentPrompt: nil, numLayers: 24,
                     kvHeads: 8, headDim: 128, kvLayers: nil, experts: routing, maxContextLength: maxContext,
                     downloadURL: nil, localFileURL: nil)
    }

    private func profile(_ availableGB: Double) -> HardwareProfile {
        HardwareProfile(totalMemoryGB: 12, availableMemoryGB: availableGB, deviceName: "test")
    }

    func testMoEThatFitsWholeNeedsNoOffload() {
        let assessment = HardwareAnalyzer.assess(moe(sizeMB: 2000, residentMB: 400, expertsMB: 1500), profile: profile(6.4))

        XCTAssertNil(assessment.expertOffload)
        XCTAssertLessThanOrEqual(assessment.fitLevel, .good)
    }

    func testOffloadHasNoGPUBandwidthDecodeEstimate() throws {
        let assessment = HardwareAnalyzer.assess(moe(sizeMB: 6563, residentMB: 1080, expertsMB: 5234), profile: profile(6.4))

        XCTAssertNotNil(assessment.expertOffload)
        XCTAssertNil(assessment.estimatedDecodeTokensPerSecond)
        XCTAssertNil(assessment.estimatedDecodeTokensPerSecondRange)
    }

    func testDenseModelTooLargeStillStreams() {
        let dense = CompatibilityEvaluator.sizingModel(format: .gguf, bytes: 8000 * mebibyte, layers: 32, kvHeads: 8,
                                                       headDim: 128)
        let assessment = HardwareAnalyzer.assess(dense, profile: profile(6.4))

        XCTAssertNil(assessment.expertOffload)
        XCTAssertEqual(assessment.fitLevel, .streamingRequired)
    }

    func testResidentPartTooLargeFallsBackToStreaming() {
        let assessment = HardwareAnalyzer.assess(moe(sizeMB: 9000, residentMB: 5000, expertsMB: 3800),
                                                 profile: profile(6.4))

        XCTAssertNil(assessment.expertOffload)
        XCTAssertEqual(assessment.fitLevel, .streamingRequired)
    }

    func testWeightsPastThreeTimesTheBudgetAreTooLarge() {
        let assessment = HardwareAnalyzer.assess(moe(sizeMB: 21_000, residentMB: 800, expertsMB: 20_000),
                                                 profile: profile(6.4))

        XCTAssertNil(assessment.expertOffload)
        XCTAssertEqual(assessment.fitLevel, .tooLarge)
    }

    func testOffloadIsOffWhenAskedForTodaysRouting() {
        let model = moe(sizeMB: 6563, residentMB: 1080, expertsMB: 5234)

        XCTAssertNotNil(HardwareAnalyzer.assess(model, profile: profile(6.4)).expertOffload)
        XCTAssertNil(HardwareAnalyzer.assess(model, profile: profile(6.4), allowsExpertOffload: false).expertOffload)
    }

    func testOffloadWindowStaysWithin1024And2048Tokens() {
        let model = moe(sizeMB: 6563, residentMB: 1080, expertsMB: 5234)

        XCTAssertEqual(HardwareAnalyzer.offloadContextWindow(for: model, availableGB: 64), 2048)
        XCTAssertEqual(HardwareAnalyzer.offloadContextWindow(for: model, availableGB: 2.15), 1536)
        XCTAssertEqual(HardwareAnalyzer.offloadContextWindow(for: model, availableGB: 1.0), 1024)
        XCTAssertEqual(HardwareAnalyzer.offloadContextWindow(for: moe(sizeMB: 6563, residentMB: 1080, expertsMB: 5234,
                                                                      maxContext: 512), availableGB: 64), 512)
    }

    // MARK: - Routing

    @MainActor
    func testRouterKeepsTheExpertsOnTheCPUWhenOnlyTheRestFits() throws {
        let model = moe(sizeMB: 6563, residentMB: 1080, expertsMB: 5234)
        let backend = try XCTUnwrap(BackendRouter.selectBackend(for: model, profile: profile(6.4)) as? LlamaCppBackend)

        XCTAssertEqual(backend.experts, .cpu)
        XCTAssertEqual(BackendRouter.recommendedBackend(for: model, profile: profile(6.4)), .llamaCpp)
        XCTAssertTrue(BackendRouter.selectBackend(for: model, profile: profile(6.4), experts: .gpu)
                      is LayerStreamingBackend)
        let forced = try XCTUnwrap(BackendRouter.selectBackend(for: model, profile: profile(64), experts: .cpuFirstLayers(4))
                                   as? LlamaCppBackend)
        XCTAssertEqual(forced.experts, .cpuFirstLayers(4))
    }

    @MainActor
    func testConstrainedClientCarriesTheLoadedPlacement() {
        let backend = LlamaCppBackend(model: moe(sizeMB: 6563, residentMB: 1080, expertsMB: 5234), experts: .cpu)
        let loaded = backend.loadParameter()
        let constrained = backend.constrainedParameter(window: 1024, format: .json)

        for parameter in [loaded, constrained] {
            XCTAssertEqual(parameter.options.experts, .cpu)
            XCTAssertEqual(parameter.options.offloadHostOps, false)
            XCTAssertEqual(parameter.options.physicalBatch, LlamaCppBackend.offloadPhysicalBatch)
            XCTAssertLessThanOrEqual(parameter.batch, LlamaCppBackend.offloadBatch)
        }
        XCTAssertTrue((1024...2048).contains(loaded.context))
        XCTAssertEqual(LlamaCppBackend(model: .qwen35_4b_gguf).constrainedParameter(window: 1024, format: .json).options.experts,
                       .gpu)
    }

    @MainActor
    func testRouterSizesAUserSuppliedMoEFromItsFile() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("Expert Offload \(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Inkling-2-Mini-AD-IQ1_S.gguf")
        let fixture = try InklingFixture.file()
        XCTAssertTrue(FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: fixture.bytes))
        // Sparse: the data section is never written.
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: fixture.fileSize)
        try handle.close()
        let local = try XCTUnwrap(Model.from(.localFile(url)))

        let sized = try XCTUnwrap(local.withLocalExpertFootprint())
        XCTAssertEqual(sized.experts?.expertSizeMB, 5234)
        XCTAssertEqual(sized.approximateSizeMB, Int(fixture.fileSize / 1_048_576))
        XCTAssertEqual(sized.kvLayers?.cachedLayers, 48)
        let backend = try XCTUnwrap(BackendRouter.selectBackend(for: local, profile: profile(6.4)) as? LlamaCppBackend)
        XCTAssertEqual(backend.experts, .cpu)
        XCTAssertEqual(try XCTUnwrap(BackendRouter.selectBackend(for: local, profile: profile(64)) as? LlamaCppBackend)
                       .experts, .gpu, "a file that fits whole keeps today's load")
    }
}

// MARK: - Fixture

/// The header of `AtomicChat/Inkling-2-Mini-GGUF`'s `Inkling-2-Mini-AD-IQ1_S.gguf` (keys read 2026-11-25), with a
/// synthetic tensor table carrying the sizes the checker measured from the real one: 5234 MiB of routed experts,
/// 249 MiB of `token_embd`, 1080 MiB of everything else.
enum InklingFixture {
    static let mebibyte: UInt64 = 1_048_576
    static let tensors: [(String, UInt64)] = [
        ("token_embd.weight", 249), ("output.weight", 249), ("blk.0.attn_q.weight", 751),
        ("blk.0.ffn_gate_inp.weight", 80),
        ("blk.0.ffn_gate_up_exps.weight", 3000), ("blk.0.ffn_down_exps.weight", 2234),
    ]

    static func bytes(loop: Bool = true, architecture: String = "inkling2_loop", withTable: Bool = true) -> GGUFBytes {
        let arch = architecture
        var file = GGUFBytes(tensorCount: UInt64(tensors.count))
        file.key("general.architecture", .string) { $0.string(arch) }
        file.key("\(arch).block_count", .uint32) { $0.int(UInt32(24)) }
        file.key("\(arch).context_length", .uint32) { $0.int(UInt32(1_048_576)) }
        file.key("\(arch).embedding_length", .uint32) { $0.int(UInt32(2304)) }
        file.key("\(arch).attention.head_count", .array) {
            $0.array(of: .uint32, Array(repeating: GGUFBytes.uint32Value(24), count: 24))
        }
        file.key("\(arch).attention.head_count_kv", .array) {
            $0.array(of: .uint32, Array(repeating: GGUFBytes.uint32Value(8), count: 24))
        }
        file.key("\(arch).expert_count", .uint32) { $0.int(UInt32(128)) }
        file.key("\(arch).expert_used_count", .uint32) { $0.int(UInt32(8)) }
        file.key("\(arch).attention.key_length", .uint32) { $0.int(UInt32(128)) }
        if loop {
            file.key("\(arch).loop.count", .uint32) { $0.int(UInt32(3)) }
            file.key("\(arch).loop.start", .uint32) { $0.int(UInt32(6)) }
            file.key("\(arch).loop.end", .uint32) { $0.int(UInt32(18)) }
        }
        file.key("\(arch).attention.key_length_swa", .uint32) { $0.int(UInt32(128)) }
        file.key("\(arch).attention.sliding_window", .uint32) { $0.int(UInt32(1024)) }
        file.key("\(arch).attention.sliding_window_pattern", .array) {
            $0.array(of: .bool, (0..<24).map { block in GGUFBytes.uint8Value(block % 6 == 5 ? 0 : 1) })
        }
        file.key("\(arch).shortconv.l_cache", .uint32) { $0.int(UInt32(4)) }
        guard withTable else { return file }
        var offset: UInt64 = 0
        for (name, sizeMB) in tensors {
            file.tensor(name, offset: offset)
            offset += sizeMB * mebibyte
        }
        return file
    }

    static func header(loop: Bool = true, architecture: String = "inkling2_loop") throws -> GGUFHeader {
        try GGUFHeaderParser.parse(bytes(loop: loop, architecture: architecture).encoded, readsTensorTable: true)
    }

    /// The header bytes and the size of the file they start.
    static func file() throws -> (bytes: Data, fileSize: UInt64) {
        let data = bytes().encoded
        let table = try XCTUnwrap(try GGUFHeaderParser.parse(data, readsTensorTable: true).tensors)
        return (data, table.dataStart + tensors.map(\.1).reduce(0, +) * mebibyte)
    }

    /// A two-quant listing whose IQ1_S file is the fixture; the larger quant has no header of its own.
    static func snapshot(withTable: Bool = true) throws -> RepoSnapshot {
        let size = try Int64(file().fileSize)
        let data = bytes(withTable: withTable).encoded
        let header = try GGUFHeaderParser.parse(data, readsTensorTable: true)
        return Fixture.gguf(header: header, architecture: "inkling2_loop",
                            files: [("Inkling-2-Mini-AD-IQ1_S.gguf", size), ("Inkling-2-Mini-AD-IQ1_M.gguf", size * 105 / 100)])
    }
}
