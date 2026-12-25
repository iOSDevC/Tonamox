import LocalLLMClientLlama
import XCTest
@testable import TonamoxCore

/// The runtime report describes only a loaded backend, and the llama.cpp facts come from the loaded image.
@MainActor
final class BackendRuntimeReportTests: XCTestCase {
    func testUnloadedBackendsReportNothing() {
        XCTAssertNil(LlamaCppBackend(model: .abliterated_qwen35_4b_gguf).runtimeReport)
    }

    func testLlamaBinaryFactsAreReadWithoutAContext() {
        let uuid = LlamaBinaryInfo.imageUUID
        XCTAssertNotNil(uuid)
        XCTAssertNotNil(uuid.flatMap(UUID.init(uuidString:)))
        let features = LlamaBinaryInfo.systemInfo
        XCTAssertNotNil(features)
        XCTAssertFalse(features?.contains("/") ?? true)
    }

    func testShortHashIsTheFirstSixteenHexDigits() {
        // SHA-256("abc") = ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
        XCTAssertEqual(BackendRuntimeReport.shortHash("abc"), "ba7816bf8f01cfea")
    }
}

@MainActor
final class LlamaRuntimeReportMappingTests: XCTestCase {
    private let parameter = LlamaCppBackend(model: .abliterated_qwen35_4b_gguf).loadParameter()

    func testSamplingIsStoredWithoutFloatNoise() {
        let report = LlamaCppBackend.runtimeReport(parameter: parameter, sampling: .warm, expertsOnCPU: false,
                                                   template: nil)
        XCTAssertEqual(report.topP, 0.95)
        XCTAssertEqual(report.minP, 0.05)
        XCTAssertEqual(report.repeatPenalty, 1.1)
        XCTAssertEqual(report.typicalP, 1)
        XCTAssertEqual(report.topK, 40)
        XCTAssertEqual(report.repeatLastN, 64)
        XCTAssertEqual(report.seed, "random")
        XCTAssertEqual(report.contextWindow, parameter.context)
        XCTAssertNil(report.microBatch)
        XCTAssertEqual(report.expertsOnCPU, false)
    }

    /// The context can be loaded by a handle at other values.
    func testTheReportHasTheHandlesSampling() {
        var loaded = parameter
        loaded.temperature = 0.2
        let own = SamplingSettings(temperature: 0.9, topP: 0.5)
        let report = LlamaCppBackend.runtimeReport(parameter: loaded, sampling: own, expertsOnCPU: false, template: nil)
        XCTAssertEqual(report.temperature, 0.9)
        XCTAssertEqual(report.topP, 0.5)
        XCTAssertEqual(report.minP, 0.5)
    }

    func testForkDefaultsAreLabelledAsConfigured() {
        let report = LlamaCppBackend.runtimeReport(parameter: parameter, sampling: .warm, expertsOnCPU: false,
                                                   template: nil)
        XCTAssertEqual(report.flashAttention, "auto")
        XCTAssertEqual(report.kvCacheType, "f16")
        XCTAssertEqual(report.speculative, "none")
        XCTAssertEqual(report.gpuLayers, "default")
        XCTAssertEqual(report.backend, BackendKind.llamaCpp.rawValue)
    }

    func testTemplateSourceAndHash() {
        let fallback = LlamaCppBackend.runtimeReport(parameter: parameter, sampling: .warm, expertsOnCPU: false,
                                                     template: nil)
        XCTAssertEqual(fallback.chatTemplateSource, "fallback")
        XCTAssertNil(fallback.chatTemplateSHA256)
        let own = LlamaCppBackend.runtimeReport(parameter: parameter, sampling: .warm, expertsOnCPU: false,
                                                template: "abc")
        XCTAssertEqual(own.chatTemplateSource, "gguf")
        XCTAssertEqual(own.chatTemplateSHA256, "ba7816bf8f01cfea")
    }

    func testMicroBatchIsCappedAtTheBatch() {
        var offloaded = parameter
        offloaded.batch = 128
        offloaded.options.physicalBatch = 256
        let report = LlamaCppBackend.runtimeReport(parameter: offloaded, sampling: .warm, expertsOnCPU: true,
                                                   template: nil)
        XCTAssertEqual(report.microBatch, 128)
        XCTAssertEqual(report.expertsOnCPU, true)
    }

    private func cacheFields(_ report: BackendRuntimeReport) -> [AnyHashable?] {
        [report.expertCacheBytes, report.expertCacheReads, report.expertCacheAllocatedBytes,
         report.expertCacheInDecodeGraph]
    }

    func testExpertCacheFieldsAreNilWithoutOne() {
        let report = LlamaCppBackend.runtimeReport(parameter: parameter, sampling: .warm, expertsOnCPU: true,
                                                   template: nil)
        XCTAssertEqual(cacheFields(report), [nil, nil, nil, nil])
    }

    func testExpertCacheIsReportedAsRequestedAndAsLogged() throws {
        let requested = try XCTUnwrap(ExpertCacheOptions(bytes: 2 << 30, reads: .direct))
        var asking = parameter
        asking.options.moeCacheBytes = requested.bytes
        func fields(_ parameter: LlamaClient.Parameter, _ reading: ExpertCacheReading?) -> [AnyHashable?] {
            cacheFields(LlamaCppBackend.runtimeReport(parameter: parameter, sampling: .warm, expertsOnCPU: true,
                                                      template: nil, expertCache: requested, reading: reading))
        }
        var reading = ExpertCacheReading()
        XCTAssertEqual(fields(asking, reading), [2 << 30, "direct", nil, nil], "unconfirmed")

        reading.record(.allocated(bytes: 5 << 20))
        reading.record(.splits(prompt: 82, decode: 6))
        XCTAssertEqual(fields(asking, reading), [2 << 30, "direct", 5 << 20, true])
        XCTAssertEqual(fields(parameter, nil), [2 << 30, "direct", 0, false], "ignored: nothing was asked of llama.cpp")
    }
}

#if canImport(MLXLLM)
import MLXLMCommon

final class MLXRuntimeReportMappingTests: XCTestCase {
    func testSamplingAndCacheAreStoredAsLoaded() {
        var parameters = GenerateParameters()
        parameters.maxKVSize = 4096
        parameters.prefillStepSize = 256
        parameters.temperature = 0.7
        parameters.topP = 0.95
        parameters.topK = 20
        parameters.minP = 0.05
        parameters.repetitionPenalty = 1.1
        parameters.repetitionContextSize = 32
        let report = MLXBackend.runtimeReport(parameters: parameters, foundTemplate: true)
        XCTAssertEqual(report.backend, BackendKind.mlx.rawValue)
        XCTAssertEqual(report.contextWindow, 4096)
        XCTAssertEqual(report.prefillStep, 256)
        XCTAssertEqual(report.kvCacheType, "unquantized")
        XCTAssertEqual(report.temperature, 0.7)
        XCTAssertEqual(report.topP, 0.95)
        XCTAssertEqual(report.topK, 20)
        XCTAssertEqual(report.minP, 0.05)
        XCTAssertEqual(report.repeatPenalty, 1.1)
        XCTAssertEqual(report.repeatLastN, 32)
        XCTAssertEqual(report.chatTemplateSource, "tokenizerConfig")
        XCTAssertNil(report.chatTemplateSHA256)
    }

    func testQuantizedCacheAndNoPenaltyOrTemplate() {
        var parameters = GenerateParameters()
        parameters.kvBits = 4
        parameters.repetitionPenalty = nil
        let report = MLXBackend.runtimeReport(parameters: parameters, foundTemplate: false)
        XCTAssertEqual(report.kvCacheType, "q4")
        XCTAssertNil(report.repeatPenalty)
        XCTAssertNil(report.repeatLastN)
        XCTAssertNil(report.chatTemplateSource)
    }
}
#endif
