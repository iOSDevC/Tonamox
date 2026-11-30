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

    #if canImport(MLXLLM)
    func testMedGemmaTurnTerminatorMatchesItsModelCard() {
        XCTAssertEqual(
            MLXBackend.configuration(for: .medgemma_1_5_4b).extraEOSTokens,
            ["<end_of_turn>"]
        )
    }
    #endif
}
