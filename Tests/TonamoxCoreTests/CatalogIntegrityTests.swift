import XCTest
@testable import TonamoxCore

/// Every `Model` constant is `registry.model(id:) ?? models.first(where: { $0.format == .gguf })!`.
/// That `??` is silent: while the MLX products were undeclared, `canImport(MLXLLM)` was false,
/// ModelRegistry filtered all 32 MLX entries out, and all 32 MLX constants resolved to the SAME
/// arbitrary GGUF — the first in file order. The `qwen3_0_6b` entry of that catalogue, a 400 MB model, WAS a
/// 4.7 GB Llama 3.1 8B. Nothing failed; the app just quietly sized memory and picked backends off a
/// model the caller never asked for. These tests make that fallback loud.
final class CatalogIntegrityTests: XCTestCase {

    /// The canary. If MLX ever gets un-declared again, this fails instead of lying.
    func testModelConstantsResolveToTheModelTheyName() {
        XCTAssertEqual(Model.qwen35_2b_slim_text.id, "qwen35_2b_slim_text",
            "qwen35_2b_slim_text resolved to '\(Model.qwen35_2b_slim_text.id)' — the silent GGUF fallback is back")
        XCTAssertEqual(Model.qwen35_2b_slim_text.format, .mlx)
        XCTAssertLessThan(Model.qwen35_2b_slim_text.approximateSizeMB, 1_500,
            "a slim 2B 4-bit model cannot weigh \(Model.qwen35_2b_slim_text.approximateSizeMB) MB")
    }

    /// No two distinct constants may collapse onto one model — that is the fallback's signature.
    func testDistinctConstantsAreDistinctModels() {
        let ids = [Model.qwen35_2b_slim_text.id, Model.granite4_2_3b.id, Model.qwen35_4b.id, Model.qwen35_4b_gguf.id]
        XCTAssertEqual(Set(ids).count, ids.count, "constants collapsed onto one model: \(ids)")
    }

    /// The bundled catalog must reach users, not be filtered down to a third of itself.
    func testCatalogIsNotSilentlyHidden() {
        let models = ModelRegistry.shared.models
        let mlx = models.filter { $0.format == .mlx }
        #if canImport(MLXLLM)
        XCTAssertGreaterThan(mlx.count, 0, "MLX is linked, so MLX models must be offered")
        XCTAssertEqual(Model.mlxModels.count, mlx.filter { !$0.isUncensored }.count)
        #else
        XCTAssertEqual(mlx.count, 0, "no MLX backend linked — unrunnable entries must stay hidden")
        #endif
        XCTAssertGreaterThan(models.filter { $0.format == .gguf }.count, 0)
    }

    /// Uncensored models are in the registry but only `uncensoredModels` lists them; the pickers and the hardware
    /// recommendations read the other collections.
    func testUncensoredModelsAreListedOnlyOnRequest() {
        let uncensored = Model.uncensoredModels
        XCTAssertFalse(uncensored.isEmpty, "the bundled catalog has uncensored entries")
        XCTAssertTrue(uncensored.allSatisfy(\.isUncensored))
        XCTAssertTrue(Set(uncensored).isSubset(of: Set(Model.allModels)))

        let listed: [String: [Model]] = [
            "listedModels": Model.listedModels, "textModels": Model.textModels, "visionModels": Model.visionModels,
            "specializedModels": Model.specializedModels, "ggufModels": Model.ggufModels,
            "mlxModels": Model.mlxModels, "runnableModels": Model.runnableModels,
            "compatibleModels()": HardwareAnalyzer.compatibleModels().map(\.model),
        ]
        for (name, models) in listed {
            XCTAssertFalse(models.contains(where: \.isUncensored), "\(name) lists an uncensored model")
        }
        for domain in Model.Domain.allCases {
            XCTAssertFalse(Model.models(in: domain).contains(where: \.isUncensored), domain.rawValue)
        }
        XCTAssertEqual(Model.listedModels.count + uncensored.count, Model.allModels.count)
    }

    /// AppState sizes its memory budget from these two; under the fallback both were a GGUF it never loads.
    func testModelsUsedForMemoryBudgetingAreReal() {
        XCTAssertEqual(Model.qwen35_2b_slim_text.id, "qwen35_2b_slim_text")
        XCTAssertLessThan(Model.qwen35_2b_slim_text.approximateSizeMB, 3_000)
        XCTAssertEqual(Model.qwen35_2b_ocr.id, "qwen35_2b_ocr")
        XCTAssertLessThan(Model.qwen35_2b_ocr.approximateSizeMB, 3_000)
    }

    func testEntriesWithoutATableEncodeTheSameJSON() throws {
        let entry = CatalogEntry(
            id: "m_q4_0_gguf", repoID: "o/m", displayName: "M", modelCategory: .text, weightFormat: .gguf,
            approximateSizeMB: 700, isUncensored: false, ggufFilename: "m-Q4_0.gguf", numLayers: 4, kvHeads: 2,
            headDim: 8, maxContextLength: 4096, kvLayers: KVCacheLayout(fullAttentionLayers: 4))
        XCTAssertEqual(entry.jsonText(), """
            {
              "id": "m_q4_0_gguf",
              "repoID": "o/m",
              "displayName": "M",
              "category": "text",
              "docTags": false,
              "format": "gguf",
              "approximateSizeMB": 700,
              "isUncensored": false,
              "ggufFilename": "m-Q4_0.gguf",
              "defaultDocumentPrompt": null,
              "numLayers": 4,
              "kvHeads": 2,
              "headDim": 8,
              "maxContextLength": 4096,
              "kvLayers": {"fullAttentionLayers": 4, "slidingLayers": 0, "slidingWindow": 0, "recurrentLayers": 0, \
            "recurrentStateBytes": 0}
            }
            """)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let model = try XCTUnwrap(entry.decodedModel())
        XCTAssertEqual(String(decoding: try encoder.encode(model), as: UTF8.self),
                       #"{"approximateSizeMB":700,"category":"text","displayName":"M","docTags":false,"format":"gguf","#
                           + #""ggufFilename":"m-Q4_0.gguf","headDim":8,"id":"m_q4_0_gguf","isUncensored":false,"#
                           + #""kvHeads":2,"kvLayers":{"fullAttentionLayers":4,"recurrentLayers":0,"recurrentStateBytes":0,"#
                           + #""slidingLayers":0,"slidingWindow":0},"maxContextLength":4096,"numLayers":4,"repoID":"o\/m"}"#)
    }

    func testDomainCandidatesUseTheirVerifiedBackendsAndArtifacts() throws {
        let medGemma15 = try XCTUnwrap(ModelRegistry.shared.model(id: "medgemma_1_5_4b"))
        XCTAssertEqual(medGemma15.repoID, "mlx-community/medgemma-1.5-4b-it-4bit")
        XCTAssertEqual(medGemma15.format, .mlx)
        XCTAssertNil(medGemma15.ggufFilename)
        XCTAssertEqual(medGemma15.domain, .medicine)

        let securitySLM = try XCTUnwrap(ModelRegistry.shared.model(id: "security_slm_1_5b_gguf"))
        XCTAssertEqual(securitySLM.repoID, "Nguuma/security-slm-unsloth-1.5b")
        XCTAssertEqual(securitySLM.format, .gguf)
        XCTAssertEqual(securitySLM.ggufFilename, "security-slm-finetuned.gguf")
        XCTAssertEqual(securitySLM.domain, .security)

        let securityGemma = try XCTUnwrap(ModelRegistry.shared.model(id: "security_gemma_e2b_gguf"))
        XCTAssertEqual(securityGemma.repoID, "entrick/Security-SLM-Gemma-4-E2B-it-GGUF")
        XCTAssertEqual(securityGemma.format, .gguf)
        XCTAssertEqual(securityGemma.ggufFilename, "security-gemma-4-e2b-it.Q4_K_M.gguf")
        XCTAssertEqual(securityGemma.domain, .security)
    }

    func testCatalogDecodesSamplingRecommendationsAndNewDomains() throws {
        let granite = try XCTUnwrap(ModelRegistry.shared.model(id: "granite4_2_3b"))
        XCTAssertEqual(granite.recommendedTemperature, 1.0)
        XCTAssertEqual(granite.recommendedTopP, 0.95)
        XCTAssertEqual(granite.thinkingByDefault, true)

        let lfm3 = try XCTUnwrap(ModelRegistry.shared.model(id: "lfm3_1_7b_gguf"))
        XCTAssertEqual(lfm3.recommendedTemperature, 0.1)
        XCTAssertEqual(lfm3.domain, .agents)

        let securityGemma = try XCTUnwrap(ModelRegistry.shared.model(id: "security_gemma_e2b_gguf"))
        XCTAssertEqual(securityGemma.thinkingByDefault, false)

        let receiptOCR = try XCTUnwrap(ModelRegistry.shared.model(id: "qwen35_2b_ocr"))
        XCTAssertEqual(receiptOCR.domain, .ocr)
        XCTAssertEqual(receiptOCR.category, .visionSpecialized)
    }

    func testSmallModelsAddedOn20261130ResolveWithTheirFiles() throws {
        let constants: [(Model, String, ModelFormat)] = [
            (.qwen35_0_8b, "qwen35_0_8b", .mlx), (.qwen35_9b_gguf, "qwen35_9b_gguf", .gguf),
            (.gemma4_e4b_gguf, "gemma4_e4b_gguf", .gguf), (.ministral3_3b_gguf, "ministral3_3b_gguf", .gguf),
            (.granite4_2_8b_gguf, "granite4_2_8b_gguf", .gguf), (.lfm2_5_230m_gguf, "lfm2_5_230m_gguf", .gguf),
            (.lfm2_5_350m_gguf, "lfm2_5_350m_gguf", .gguf), (.nemotron3_nano_4b, "nemotron3_nano_4b", .mlx),
        ]
        #if canImport(MLXLLM)
        let expected = constants
        #else
        let expected = constants.filter { $0.2 == .gguf }
        #endif
        for (model, id, format) in expected {
            XCTAssertEqual(model.id, id)
            XCTAssertEqual(model.format, format, id)
            XCTAssertEqual(model.ggufFilename == nil, format == .mlx, id)
        }
        XCTAssertEqual(Model.qwen35_9b_gguf.ggufFilename, "Qwen3.5-9B-Q3_K_M.gguf")
        XCTAssertEqual(Model.lfm2_5_230m_gguf.domain, .agents)
        XCTAssertNil(Model.lfm2_5_350m_gguf.domain)
        XCTAssertEqual(Model.ministral3_3b_gguf.recommendedTemperature, 0.1)
        XCTAssertNil(Model.ministral3_3b_gguf.recommendedTopP)
        XCTAssertNil(Model.ministral3_3b_gguf.thinkingByDefault)
        XCTAssertEqual(try XCTUnwrap(Model.qwen35_9b_gguf.kvLayers).recurrentLayers, 24)
        #if canImport(MLXLLM)
        XCTAssertEqual(Model.qwen35_0_8b.category, .vision)
        XCTAssertEqual(try XCTUnwrap(Model.nemotron3_nano_4b.kvLayers).recurrentStateBytes, 42_513_408)
        #endif
    }

    /// llama.cpp keeps a cache on every fourth trunk layer, none for the next-token-prediction block (the 33rd of
    /// `qwen35_4b_gguf`), and an f32 state on the rest.
    func testQwen35GGUFEntriesDeclareTheirHybridCache() {
        let layout = KVCacheLayout(fullAttentionLayers: 8, recurrentLayers: 24, recurrentStateBytes: 52_690_944)
        for model in [Model.qwen35_4b_gguf, .abliterated_qwen35_4b_gguf, .qwen35_9b_gguf] {
            XCTAssertEqual(model.kvLayers, layout, model.id)
            XCTAssertEqual(model.estimatedKVCacheGB(contextLength: 2048),
                           (8.0 * 2 * 4 * 256 * 2 * 2048 + 52_690_944) / 1_073_741_824, accuracy: 1e-9, model.id)
        }
        #if canImport(MLXLLM)
        XCTAssertEqual(Model.qwen35_4b.kvLayers?.recurrentStateBytes, 52_690_944 / 2, "MLX keeps the state at 2 bytes")
        #endif
    }

    func testMuseGlimmerAddedOn20261221ResolvesToItsIQ2XXSFile() throws {
        let muse = Model.muse_glimmer_1_5_30b_gguf
        XCTAssertEqual(muse.id, "muse_glimmer_1_5_30b_gguf")
        XCTAssertEqual(muse.repoID, "aimlapi/Muse-Glimmer-1.5-30B-Uncensored-GGUF")
        XCTAssertEqual(muse.format, .gguf)
        XCTAssertEqual(muse.category, .text)
        XCTAssertEqual(muse.ggufFilename, "Muse-Glimmer-1.5-30B-Uncensored-IQ2_XXS.gguf")
        XCTAssertEqual(muse.approximateSizeMB, 7_587)
        XCTAssertEqual(muse.license, "apache-2.0")
        XCTAssertEqual(muse.maxContextLength, 1_048_576)
        XCTAssertEqual(muse.recommendedTemperature, 1.0)
        XCTAssertEqual(muse.recommendedTopP, 0.95)
        XCTAssertEqual(muse.thinkingByDefault, true)
        XCTAssertNil(muse.domain)
        XCTAssertNil(muse.experts)
        let kv = try XCTUnwrap(muse.kvLayers)
        XCTAssertEqual(kv.fullAttentionLayers + kv.slidingLayers, muse.numLayers)
        XCTAssertEqual(kv.slidingLayers, 39)
        // llama.cpp's default swa_full sizes the 2048-token sliding layers for the whole context.
        XCTAssertEqual(kv.slidingWindow, 0)
        XCTAssertEqual(muse.estimatedKVCacheGB(contextLength: 8192), 52.0 * 2 * 2 * 128 * 2 * 8192 / 1_073_741_824,
                       accuracy: 1e-9)

        XCTAssertTrue(muse.isUncensored)
        XCTAssertTrue(Model.uncensoredModels.contains(muse))
        XCTAssertFalse(Model.textModels.contains(muse))
        XCTAssertFalse(Model.ggufModels.contains(muse))
    }

    /// 7.4 GiB of weights: past every iPhone budget, where layer streaming is off; fine on the Mac presets.
    func testMuseGlimmerFitPerDevicePreset() {
        let expected: [String: ModelFitLevel] = [
            "iphone-4gb": .tooLarge, "iphone-6gb": .tooLarge, "iphone-8gb": .tooLarge, "iphone-17-pro": .tooLarge,
            "mac-16gb": .good, "mac-32gb": .excellent, "mac-64gb": .excellent,
        ]
        for preset in DevicePreset.classes {
            let fit = HardwareAnalyzer.assess(.muse_glimmer_1_5_30b_gguf, profile: preset.memoryProfile).fitLevel
            XCTAssertEqual(fit.on(preset.platform), expected[preset.id], preset.id)
        }
        XCTAssertEqual(HardwareAnalyzer.assess(.muse_glimmer_1_5_30b_gguf,
                                               profile: DevicePreset.iPhone17Pro.memoryProfile).fitLevel,
                       .streamingRequired)
    }

    #if canImport(MLXLLM)
    func testMedGemmaTurnTerminatorMatchesItsModelCard() {
        XCTAssertEqual(
            MLXBackend.configuration(for: .medgemma_1_5_4b).extraEOSTokens,
            ["<end_of_turn>"]
        )
    }
    #endif
}
