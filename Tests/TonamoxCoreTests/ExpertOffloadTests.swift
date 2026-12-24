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

    func testInklingCountsItsLoopSlotsAndItsExpertCacheOnce() throws {
        let model = try XCTUnwrap(CompatibilityEvaluator.evaluate(try InklingFixture.snapshot(), on: .iPhone17Pro)
            .suggestedEntry?.decodedModel())
        let window = 1024
        let perSlotKV = 2 * 2 * 8 * 128 * window
        let convolution = 48 * (2 * 8 * 128 + 2 * 2304) * 3 * 4
        let withoutCache = 1080.0 / 1024 + Double(48 * perSlotKV + convolution) / 1_073_741_824 + 0.5
        XCTAssertEqual(HardwareAnalyzer.expertCacheResidentGB(model, placement: .cpu, window: window), withoutCache,
                       accuracy: 0.001)

        let cached = model.withExpertCache(ExpertCacheOptions(bytes: 2 << 30, reads: .mapped))
        XCTAssertEqual(HardwareAnalyzer.expertCacheResidentGB(cached, placement: .cpu, window: window),
                       withoutCache + 2, accuracy: 0.001)
        let larger = model.withExpertCache(ExpertCacheOptions(bytes: 4 << 30, reads: .mapped))
        let phone = HardwareProfile(totalMemoryGB: 12, availableMemoryGB: 6.4, deviceName: "test")
        XCTAssertTrue(HardwareAnalyzer.expertCacheFits(cached, profile: phone))
        XCTAssertFalse(HardwareAnalyzer.expertCacheFits(larger, profile: phone))
    }

    /// The fit is judged against the app's whole limit and the load against the memory still free.
    func testInklingThreeGiBCacheFitsTheLimitButNotTheMemoryLeft() throws {
        let model = try XCTUnwrap(CompatibilityEvaluator.evaluate(try InklingFixture.snapshot(), on: .iPhone17Pro)
            .suggestedEntry?.decodedModel())
        let cached = model.withExpertCache(ExpertCacheOptions(bytes: 3 << 30))
        let phone = HardwareProfile(totalMemoryGB: 12, availableMemoryGB: 6.4, deviceName: "test")
        XCTAssertTrue(HardwareAnalyzer.expertCacheFits(cached, profile: phone))
        XCTAssertEqual(HardwareAnalyzer.offloadContextWindow(for: model, availableGB: 6.4), 4096)
        XCTAssertEqual(HardwareAnalyzer.offloadContextWindow(for: cached, availableGB: 6.4), 2560)

        func refusal(freeGiB: Double) -> ExpertCacheError? {
            LlamaCppBackend.expertCacheRefusal(
                for: cached, placement: .cpu,
                window: HardwareAnalyzer.offloadContextWindow(for: cached, availableGB: freeGiB),
                availableBytes: Int(freeGiB * 1_073_741_824))
        }
        XCTAssertEqual(refusal(freeGiB: 6.1), .tooLarge(requestedBytes: 3 << 30))
        XCTAssertNil(refusal(freeGiB: 6.3))
    }

    func testCacheFitAgainstFreeMemoryAgreesWithTheLoad() throws {
        let cached = try XCTUnwrap(CompatibilityEvaluator.evaluate(try InklingFixture.snapshot(), on: .iPhone17Pro)
            .suggestedEntry?.decodedModel()).withExpertCache(ExpertCacheOptions(bytes: 3 << 30))
        let readings: [Double?] = [6.4, 6.25, 6.07, 6.0, nil]
        let fits = readings.map { reading in
            HardwareAnalyzer.expertCacheFits(cached, placement: .cpu, profile: profile(reading ?? 0))
        }
        let loads = readings.map { reading in
            let window = HardwareAnalyzer.offloadContextWindow(for: cached, availableGB: reading ?? 0)
            return LlamaCppBackend.expertCacheRefusal(for: cached, placement: .cpu, window: window,
                                                      availableBytes: reading.map { Int($0 * 1_073_741_824) }) == nil
        }
        XCTAssertEqual(fits, loads)
        XCTAssertEqual(fits, [true, true, false, false, false])
    }

    func testInklingIQ1SFitsWithExpertOffloadOnIPhone17Pro() throws {
        let report = CompatibilityEvaluator.evaluate(try InklingFixture.snapshot(), on: .iPhone17Pro)
        let fit = try XCTUnwrap(report.quantFits.first { $0.option.label == "IQ1_S" }?.memory)
        let plan = try XCTUnwrap(fit.expertOffload)

        XCTAssertEqual(fit.rating, .marginal)
        XCTAssertEqual(fit.requiredGB, plan.residentGB)
        XCTAssertEqual(plan.mappedExpertsGB, 5234.0 / 1024, accuracy: 0.01)
        XCTAssertEqual(plan.residentWeightsGB, 1080.0 / 1024, accuracy: 0.01)
        XCTAssertEqual(plan.contextLength, 4096)
        XCTAssertEqual(plan.residentGB, 2.31, accuracy: 0.01)
        XCTAssertTrue(fit.summary.hasPrefix("Expert offload · 2.3 of 6.4 GB (+5.1 GB mapped)"), fit.summary)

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

    private func fastProfile(_ availableGB: Double) -> HardwareProfile {
        HardwareProfile(totalMemoryGB: 64, availableMemoryGB: availableGB, deviceName: "test", memoryBandwidthGBs: 100)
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

    func testOffloadWindowStaysWithin1024And4096Tokens() {
        let model = moe(sizeMB: 6563, residentMB: 1080, expertsMB: 5234)

        XCTAssertEqual(HardwareAnalyzer.offloadContextWindow(for: model, availableGB: 64), 4096)
        XCTAssertEqual(HardwareAnalyzer.offloadContextWindow(for: model, availableGB: 2.15), 1536)
        XCTAssertEqual(HardwareAnalyzer.offloadContextWindow(for: model, availableGB: 1.0), 1024)
        XCTAssertEqual(HardwareAnalyzer.offloadContextWindow(for: moe(sizeMB: 6563, residentMB: 1080, expertsMB: 5234,
                                                                      maxContext: 512), availableGB: 64), 512)
    }

    func testChosenWindowSizesTheOffloadPlanAndIsRefusedPastTheBudget() throws {
        let model = moe(sizeMB: 6563, residentMB: 1080, expertsMB: 5234)
        let roomy = try XCTUnwrap(HardwareAnalyzer.assess(model.withContextWindow(8192), profile: profile(6.4))
            .expertOffload)
        XCTAssertEqual(roomy.contextLength, 8192)
        XCTAssertEqual(roomy.cacheGB, model.estimatedKVCacheGB(contextLength: 8192), accuracy: 0.001)

        let tight = profile(2.6)
        XCTAssertEqual(HardwareAnalyzer.assess(model, profile: tight).fitLevel, .marginal, "precondition")
        let chosen = HardwareAnalyzer.assess(model.withContextWindow(8192), profile: tight)
        XCTAssertNotNil(chosen.expertOffload, "the route stays expert offload")
        XCTAssertEqual(chosen.fitLevel, .tooLarge)
        XCTAssertFalse(HardwareAnalyzer.chosenContextWindowFits(model.withContextWindow(8192), profile: tight))
        XCTAssertTrue(HardwareAnalyzer.chosenContextWindowFits(model.withContextWindow(2048), profile: tight))
    }

    // MARK: - Expert cache

    /// 1.63 GiB resident, 10 GiB of experts: offloads at 6.4 GiB.
    private var cacheable: Model { moe(sizeMB: 12_000, residentMB: 1669, expertsMB: 10_240) }

    private func cache(_ gibibytes: Int, _ reads: ExpertCacheOptions.ReadMode = .direct) throws -> ExpertCacheOptions {
        try XCTUnwrap(ExpertCacheOptions(bytes: gibibytes << 30, reads: reads))
    }

    func testExpertCacheCountsInTheOffloadPlanAndKeepsItsWindow() throws {
        let plain = try XCTUnwrap(HardwareAnalyzer.assess(cacheable, profile: profile(6.4)).expertOffload)
        XCTAssertEqual(plain.expertCacheGB, 0)
        XCTAssertEqual(plain.residentGB, 1669.0 / 1024 + plain.cacheGB + 0.5, accuracy: 0.0001)

        for (reads, staging) in [(ExpertCacheOptions.ReadMode.mapped, 0), (.direct, 0.0625), (.automatic, 0.0625)] {
            let cached = cacheable.withExpertCache(try cache(2, reads))
            let plan = try XCTUnwrap(HardwareAnalyzer.assess(cached, profile: profile(6.4)).expertOffload)
            XCTAssertEqual(plan.expertCacheGB, 2)
            XCTAssertEqual(plan.residentGB, plain.residentGB + 2 + staging, accuracy: 0.0001, "\(reads)")
            XCTAssertEqual(plan.contextLength, plain.contextLength)
            XCTAssertEqual(plan.cacheGB, plain.cacheGB)
        }
    }

    func testExpertCacheFitsUpToTheBudgetShare() throws {
        let phone = profile(6.4)
        XCTAssertTrue(HardwareAnalyzer.expertCacheFits(cacheable.withExpertCache(try cache(2)), profile: phone))
        XCTAssertFalse(HardwareAnalyzer.expertCacheFits(cacheable.withExpertCache(try cache(3)), profile: phone))
        XCTAssertEqual(HardwareAnalyzer.assess(cacheable.withExpertCache(try cache(3)), profile: phone).fitLevel,
                       .tooLarge)
        XCTAssertTrue(HardwareAnalyzer.expertCacheFits(cacheable, profile: phone))
    }

    func testForcedCPUPlacementCountsTheCacheOfAModelThatFitsWhole() throws {
        let small = moe(sizeMB: 3000, residentMB: 700, expertsMB: 2200).withExpertCache(try cache(4))
        let phone = profile(6.4)
        XCTAssertNil(HardwareAnalyzer.assess(small, profile: phone).expertOffload, "precondition: fits whole")

        XCTAssertTrue(HardwareAnalyzer.expertCacheFits(small, profile: phone), "the option is ignored")
        XCTAssertTrue(HardwareAnalyzer.expertCacheFits(small, placement: .gpu, profile: phone))
        XCTAssertTrue(HardwareAnalyzer.expertCacheFits(small, placement: .cpuFirstLayers(0), profile: phone))
        XCTAssertFalse(HardwareAnalyzer.expertCacheFits(small, placement: .cpu, profile: phone))
        XCTAssertFalse(HardwareAnalyzer.expertCacheFits(small, placement: .cpuFirstLayers(4), profile: phone))
    }

    func testExpertCacheResidentSumLeavesTheExpertsOutOnlyWhenMeasured() throws {
        let model = cacheable.withExpertCache(try cache(2))
        let rest = model.estimatedKVCacheGB(contextLength: 1024) + 0.5 + 2.0625
        XCTAssertEqual(HardwareAnalyzer.expertCacheResidentGB(model, placement: .cpu, window: 1024),
                       1669.0 / 1024 + rest, accuracy: 0.0001)
        XCTAssertEqual(HardwareAnalyzer.expertCacheResidentGB(model, placement: .cpuFirstLayers(4), window: 1024),
                       12_000.0 / 1024 + rest, accuracy: 0.0001)
    }

    func testModelThatWouldStreamLayersIsRefusedOnlyWithACache() throws {
        let streaming = moe(sizeMB: 9000, residentMB: 5000, expertsMB: 3800)
        XCTAssertEqual(HardwareAnalyzer.assess(streaming, profile: profile(6.4)).fitLevel, .streamingRequired)
        XCTAssertTrue(HardwareAnalyzer.expertCacheFits(streaming, profile: profile(6.4)))
        XCTAssertFalse(HardwareAnalyzer.expertCacheFits(streaming.withExpertCache(try cache(1)), profile: profile(6.4)))
    }

    func testWindowIsBlamedBeforeTheCache() throws {
        let tight = profile(2.6)
        let model = moe(sizeMB: 6563, residentMB: 1080, expertsMB: 5234)
        let cached = model.withExpertCache(try cache(2))
        func refusal(_ model: Model) -> (any Error)? {
            ModelManager.memoryRefusal(for: model, experts: .automatic, profile: tight)
        }

        XCTAssertNil(refusal(model))
        XCTAssertEqual(refusal(cached) as? ExpertCacheError, .tooLarge(requestedBytes: 2 << 30))
        guard case .modelTooLarge(let message)? = refusal(cached.withContextWindow(8192)) as? TonamoxError else {
            return XCTFail("the window does not fit even without the cache")
        }
        XCTAssertTrue(message.contains("8192-token"), message)
    }

    func testAutomaticWindowShrinksInsteadOfRefusingTheCache() throws {
        let cached = cacheable.withExpertCache(try cache(2))
        let free = (1669.0 / 1024 + 0.5 + cached.estimatedKVCacheGB(contextLength: 3072)
            + (cached.expertCache?.allocatedGB ?? 0)) / HardwareAnalyzer.offloadBudgetShare

        XCTAssertEqual(HardwareAnalyzer.offloadContextWindow(for: cacheable, availableGB: free), 4096)
        XCTAssertEqual(HardwareAnalyzer.offloadContextWindow(for: cached, availableGB: free), 2560)
        XCTAssertTrue(HardwareAnalyzer.expertCacheFits(cached, profile: profile(free)))
    }

    func testCacheIsBlamedWhenTheWindowFitsWithoutIt() throws {
        let phone = profile(5)
        let model = moe(sizeMB: 6563, residentMB: 1080, expertsMB: 5234).withExpertCache(try cache(2))
        let wide = model.withContextWindow(8192)
        XCTAssertTrue(HardwareAnalyzer.expertCacheFits(model, profile: phone), "precondition: fits at the automatic window")

        XCTAssertNil(ModelManager.memoryRefusal(for: model, experts: .automatic, profile: phone))
        XCTAssertEqual(ModelManager.memoryRefusal(for: wide, experts: .automatic, profile: phone) as? ExpertCacheError,
                       .tooLarge(requestedBytes: 2 << 30))
    }

    func testLiveMemoryCheckRefusesALowOrUnknownReading() throws {
        let model = cacheable.withExpertCache(try cache(2))
        func refusal(_ model: Model, _ gibibytes: Double?) -> ExpertCacheError? {
            LlamaCppBackend.expertCacheRefusal(for: model, placement: .cpu, window: 2048,
                                               availableBytes: gibibytes.map { Int($0 * 1_073_741_824) })
        }

        XCTAssertNil(refusal(model, 6.4))
        XCTAssertEqual(refusal(model, 5), .tooLarge(requestedBytes: 2 << 30))
        XCTAssertEqual(refusal(model, nil), .tooLarge(requestedBytes: 2 << 30))
        XCTAssertNil(refusal(cacheable, 5))
        XCTAssertNil(refusal(cacheable, nil))
    }

    @MainActor
    func testLoadChecksLiveMemoryOnlyWithACache() async throws {
        let folder = try SparseGGUFFolder()
        let file = folder.root.appendingPathComponent("not a model.gguf")
        try Data("placeholder".utf8).write(to: file)
        let local = try XCTUnwrap(Model.from(.localFile(file))).loadedInPlace(from: cacheable)
        let cached = local.withExpertCache(try cache(2))

        for reading in [nil, 5 << 30] as [Int?] {
            let refused = await loadError(of: cached, reading: reading)
            XCTAssertEqual(refused as? ExpertCacheError, .tooLarge(requestedBytes: 2 << 30))
            let plain = await loadError(of: local, reading: reading)
            XCTAssertNotNil(plain, "llama.cpp rejects the placeholder")
            XCTAssertFalse(plain is ExpertCacheError)
        }
        let roomy = await loadError(of: cached, reading: 32 << 30)
        XCTAssertNotNil(roomy)
        XCTAssertFalse(roomy is ExpertCacheError)
    }

    @MainActor
    func testMissingPartIsReportedBeforeTheCache() async throws {
        let folder = try SparseGGUFFolder()
        let first = folder.root.appendingPathComponent("m-Q4_0-00001-of-00002.gguf")
        try Data("part".utf8).write(to: first)
        let model = try XCTUnwrap(Model.from(.localFile(first))).loadedInPlace(from: cacheable)
            .withExpertCache(try cache(2))

        let error = await loadError(of: model, reading: nil)
        XCTAssertTrue(error?.localizedDescription.contains("is missing (part 2 of 2)") == true, "\(String(describing: error))")
    }

    @MainActor
    private func loadError(of model: Model, reading: Int?) async -> (any Error)? {
        await HardwareProfile.$availableMemoryReaderOverride.withValue({ reading }) {
            do {
                try await LlamaCppBackend(model: model, experts: .cpu).load { _ in }
                return nil
            } catch {
                return error
            }
        }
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
        XCTAssertTrue((1024...4096).contains(loaded.context))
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

    // MARK: - Lookup table

    func testTableOverFourGiBLeavesTheResidentBytes() throws {
        let folder = try SparseGGUFFolder()
        let table = (Qwen4Fixture.table, Qwen4Fixture.tableBytes)
        let part = try Qwen4Fixture.part(tensors: Qwen4Fixture.weights + [table])
        let local = try XCTUnwrap(Model.from(.localFile(try folder.write(part, as: "q-Q4_0.gguf"))))

        let sized = try XCTUnwrap(local.withLocalExpertFootprint())

        XCTAssertEqual(sized.lookupTableSizeMB, 10_956)
        XCTAssertEqual(sized.experts?.offloadResidentSizeMB, 2560)
        XCTAssertEqual(sized.experts?.expertSizeMB, 9216)
        XCTAssertEqual(sized.approximateSizeMB, Int(part.fileSize >> 20), "the size shown stays the whole file")
        XCTAssertEqual(Double(sized.weightsInMemoryMB), 11.7 * 1024, accuracy: 2)
    }

    func testSplitFileIsSizedPerPart() throws {
        let folder = try SparseGGUFFolder()
        let parts = try Qwen4Fixture.set()

        let sized = try XCTUnwrap(folder.model(of: parts).withLocalHeaderMetadata())

        XCTAssertEqual(sized.approximateSizeMB, Int((parts[0].fileSize + parts[1].fileSize) >> 20))
        XCTAssertEqual(sized.lookupTableSizeMB, 10_956)
        XCTAssertEqual(sized.experts?.expertSizeMB, 9216, "the last tensor of part 1 ends with part 1")
        XCTAssertEqual(sized.experts?.offloadResidentSizeMB, 2560)
        XCTAssertEqual(sized.kvLayers?.indexerBytesPerToken, 5120)
    }

    func testQwen4ShapeFitsAMacAndOffloadsOnAnIPhone() throws {
        let folder = try SparseGGUFFolder()
        let sized = try XCTUnwrap(folder.model(of: Qwen4Fixture.set()).withLocalHeaderMetadata())

        let mac = HardwareAnalyzer.assess(sized, profile: profile(20))
        let phone = HardwareAnalyzer.assess(sized, profile: profile(6.4))

        XCTAssertNil(mac.expertOffload)
        XCTAssertEqual(mac.fitLevel, .good)
        XCTAssertEqual(mac.requiredMemoryGB, 12.01, accuracy: 0.01)
        let plan = try XCTUnwrap(phone.expertOffload)
        XCTAssertEqual(plan.contextLength, 4096)
        XCTAssertEqual(plan.residentGB, 2.5 + 0.5 + 0.16, accuracy: 0.01, "weights, framework and KV")
        XCTAssertNotEqual(phone.fitLevel, .tooLarge)
    }

    func testModelRebuildersKeepTheTable() throws {
        let folder = try SparseGGUFFolder()
        let dense = try Qwen4Fixture.set(experts: false)
        let local = try folder.model(of: dense)
        let sized = try XCTUnwrap(local.withLocalHeaderMetadata())
        XCTAssertEqual(sized.lookupTableSizeMB, 10_956)
        XCTAssertEqual(local.loadedInPlace(from: sized).lookupTableSizeMB, 10_956)
        XCTAssertEqual(sized.withContextWindow(4096).lookupTableSizeMB, 10_956)

        let mixture = try folder.model(of: Qwen4Fixture.set())
        XCTAssertEqual(mixture.withLocalExpertFootprint()?.lookupTableSizeMB, 10_956)
    }

    func testHeaderMetadataReportsATableThatIsTheOnlyChange() throws {
        // Without a trained context the ceiling stays nil, so the second call reads the header again.
        let first = try Qwen4Fixture.part(tensors: Qwen4Fixture.weights, split: (0, 2), experts: false,
                                          contextLength: false)
        let local = try SparseGGUFFolder()
        var sized = try XCTUnwrap(local.model(of: [first, Qwen4Fixture.set()[1]]).withLocalHeaderMetadata())
        XCTAssertNil(sized.withLocalHeaderMetadata(), "precondition: nothing else changes")

        sized.lookupTableSizeMB = nil

        XCTAssertEqual(sized.withLocalHeaderMetadata()?.lookupTableSizeMB, 10_956)
    }

    func testEveryEstimateLeavesTheTableOut() throws {
        func model(gib: Int64, tableGiB: Int64?, routing: ExpertRouting? = nil) -> Model {
            CompatibilityEvaluator.sizingModel(format: .gguf, bytes: gib << 30, layers: 40, kvHeads: 2, headDim: 256,
                                               experts: routing, lookupTableBytes: tableGiB.map { $0 << 30 })
        }
        let dense = (model(gib: 22, tableGiB: 10), model(gib: 12, tableGiB: nil))
        let routing = ExpertRouting(routedExperts: 256, expertsPerToken: 8, activeSizeMB: 3053, expertSizeMB: 9216,
                                    offloadResidentSizeMB: 2560)
        let mixture = (model(gib: 22, tableGiB: 10, routing: routing), model(gib: 12, tableGiB: nil, routing: routing))

        for (tabled, plain) in [dense, mixture] {
            XCTAssertEqual(tabled.estimatedStreamingMemoryGB, plain.estimatedStreamingMemoryGB)
            for gigabytes in [4.5, 6.4, 14, 20, 48] {
                let device = fastProfile(gigabytes)
                let found = HardwareAnalyzer.assess(tabled, profile: device)
                let expected = HardwareAnalyzer.assess(plain, profile: device)
                XCTAssertEqual(found.fitLevel, expected.fitLevel, "\(gigabytes)")
                XCTAssertEqual(found.requiredMemoryGB, expected.requiredMemoryGB, "\(gigabytes)")
                XCTAssertEqual(found.expertOffload, expected.expertOffload, "\(gigabytes)")
                XCTAssertEqual(HardwareAnalyzer.decodeTokensPerSecondRange(for: tabled, profile: device),
                               HardwareAnalyzer.decodeTokensPerSecondRange(for: plain, profile: device))
                XCTAssertEqual(HardwareAnalyzer.recommendedContextWindow(for: tabled, availableGB: gigabytes),
                               HardwareAnalyzer.recommendedContextWindow(for: plain, availableGB: gigabytes))
            }
        }
    }

    func testATableNotSmallerThanTheDownloadIsIgnored() throws {
        func inMemory(_ table: Int64?) -> Int {
            CompatibilityEvaluator.sizingModel(format: .gguf, bytes: 1000 << 20, layers: 1, kvHeads: 1, headDim: 1,
                                               lookupTableBytes: table).weightsInMemoryMB
        }
        XCTAssertEqual(inMemory(nil), 1000)
        XCTAssertEqual(inMemory(400 << 20), 600)
        XCTAssertEqual(inMemory(1000 << 20), 1000)
        XCTAssertEqual(inMemory(.max), 1000)
        XCTAssertEqual(inMemory(-(5 << 20)), 1000)

        func groupInMemory(_ table: Int64?) -> Int64 {
            GGUFQuantGroup(paths: ["q.gguf"], label: nil, totalBytes: 1000, lookupTableBytes: table).bytesInMemory
        }
        XCTAssertEqual([nil, 400, 1000, .max, .min].map(groupInMemory), [1000, 600, 1000, 1000, 1000])
    }

    func testAWholeFileWithAPartNameIgnoresTheFileBesideIt() throws {
        let folder = try SparseGGUFFolder()
        let whole = try Qwen4Fixture.part(tensors: Qwen4Fixture.weights)
        let local = try folder.model(of: [whole, Qwen4Fixture.set()[1]])

        let sized = try XCTUnwrap(local.withLocalHeaderMetadata())

        XCTAssertEqual(sized.approximateSizeMB, Int(whole.fileSize >> 20))
        XCTAssertNil(sized.lookupTableSizeMB)
        XCTAssertEqual(sized.experts?.expertSizeMB, 9216)
    }

    func testReplacingQuantTakesTheNewQuantsTable() throws {
        let entry = CatalogEntry(id: "m_q4_0_gguf", repoID: "o/m", displayName: "M (Q4_0 GGUF)", modelCategory: .text,
                                 weightFormat: .gguf, approximateSizeMB: 20_000, isUncensored: false,
                                 ggufFilename: "m-Q4_0.gguf", numLayers: 4, kvHeads: 2,
                                 headDim: 8, maxContextLength: 4096, lookupTableSizeMB: 9000)
        func quant(table: Int64?) -> GGUFQuantGroup {
            GGUFQuantGroup(paths: ["m-Q8_0.gguf"], label: "Q8_0", totalBytes: 30_000 << 20, lookupTableBytes: table)
        }

        let tabled = try XCTUnwrap(entry.replacingQuant(quant(table: 12_000 << 20)))

        XCTAssertEqual(tabled.lookupTableSizeMB, 12_000)
        XCTAssertEqual(tabled.decodedModel()?.lookupTableSizeMB, 12_000)
        XCTAssertNil(try XCTUnwrap(entry.replacingQuant(quant(table: nil))).lookupTableSizeMB)
    }

    func testTableOfExactlyFourGiBStillCounts() throws {
        let folder = try SparseGGUFFolder()
        let table = (Qwen4Fixture.table, 4 * Qwen4Fixture.gibibyte)
        let part = try Qwen4Fixture.part(tensors: Qwen4Fixture.weights + [table])
        let local = try XCTUnwrap(Model.from(.localFile(try folder.write(part, as: "q-Q4_0.gguf"))))

        let sized = try XCTUnwrap(local.withLocalExpertFootprint())

        XCTAssertEqual(sized.experts?.offloadResidentSizeMB, 2560 + 4096)
        XCTAssertEqual(sized.estimatedRuntimeMemoryGB - sized.estimatedKVCacheGB(contextLength: 2048) - 0.2, 15.7,
                       accuracy: 0.01)
    }

    func testTheSameModelWithoutTheFieldIsTooLarge() throws {
        let routing = ExpertRouting(routedExperts: 256, expertsPerToken: 8, activeSizeMB: 3053, expertSizeMB: 9216,
                                    offloadResidentSizeMB: 2560)
        let model = CompatibilityEvaluator.sizingModel(format: .gguf, bytes: Int64(22.4 * 1_073_741_824), layers: 41,
                                                       kvHeads: 2, headDim: 256, experts: routing)

        XCTAssertEqual(HardwareAnalyzer.assess(model, profile: profile(6.4)).fitLevel, .tooLarge)
        XCTAssertNotNil(HardwareAnalyzer.assess(model, profile: profile(20)).expertOffload, "past the Mac's GPU budget")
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
