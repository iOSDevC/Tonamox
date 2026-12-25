import XCTest
@testable import TonamoxCore

/// Locks the fix behind "the model fails on several files": the context window was
/// HARDCODED per platform (2048 iOS / 8192 macOS), collapsing every model to the
/// same tier regardless of its real KV cost. It is now derived from the model's own
/// GQA-aware KV math and the memory left after weights.
///
/// (The companion fix — teaching the RAG library to index code files — lives in
/// TonamoxDocs, which this target can't import: adding it pulls swift-numerics and
/// breaks the Cxx-interop test build. It is compile-verified only.)
final class ContextWindowTests: XCTestCase {

    // MARK: - Honest memory budget

    #if os(macOS)
    /// macOS used to assume 60 % of RAM was free regardless of what was running.
    /// It must now read the kernel, so a Mac busy with Xcode reports the truth.
    func testMacBudgetIsMeasuredNotGuessed() throws {
        let measured = try XCTUnwrap(HardwareProfile.macReclaimableMemoryGB(),
                                     "kernel VM query must succeed on macOS")
        let profile  = HardwareProfile.current()
        let oldGuess = profile.totalMemoryGB * 0.6

        XCTAssertGreaterThan(measured, 0)
        XCTAssertLessThan(measured, profile.totalMemoryGB, "can't have more free than total")
        XCTAssertGreaterThan(profile.availableMemoryGB, 0)
        XCTAssertLessThanOrEqual(profile.availableMemoryGB, profile.totalMemoryGB)

        print(String(format: "measured available %.1f GB vs old 60%% guess %.1f GB (total %.1f GB)",
                     measured, oldGuess, profile.totalMemoryGB))
    }
    #endif

    // MARK: - KV-aware context window

    /// The core of the fix: at the SAME memory, a KV-light model must get a much
    /// larger window than a KV-heavy one. The old hardcode gave both the same tier.
    func testContextWindowIsModelAware() {
        // security_slm_1_5b: 1066 MB, 28 layers x 2 kv-heads x 128 dim → ~28 KB/token
        // granite4_2_3b_gguf: 2140 MB, 40 layers x 8 kv-heads x 64 dim → ~80 KB/token
        let light = HardwareAnalyzer.recommendedContextWindow(for: .security_slm_1_5b_gguf, availableGB: 4)
        let heavy = HardwareAnalyzer.recommendedContextWindow(for: .granite4_2_3b_gguf, availableGB: 4)

        XCTAssertGreaterThan(light, heavy,
            "a KV-light model must earn a larger window than a KV-heavy one at the same memory")
        XCTAssertGreaterThan(light, 8192, "the KV-light model should exceed the old hardcoded tier")
    }

    /// More memory must never shrink the window.
    func testContextWindowScalesWithMemory() {
        let tight = HardwareAnalyzer.recommendedContextWindow(for: .granite4_2_3b_gguf, availableGB: 4)
        let roomy = HardwareAnalyzer.recommendedContextWindow(for: .granite4_2_3b_gguf, availableGB: 12)
        XCTAssertGreaterThanOrEqual(roomy, tight)
    }

    /// Weights alone exceed memory → degrade to the floor, never a negative/huge value.
    func testContextWindowFloorsWhenWeightsExceedMemory() {
        XCTAssertGreaterThan(Double(Model.gemma4_e2b_gguf.approximateSizeMB) / 1024, 3,
                             "precondition: the weights alone exceed 3 GB")
        let ctx = HardwareAnalyzer.recommendedContextWindow(for: .gemma4_e2b_gguf, availableGB: 3)
        XCTAssertEqual(ctx, 1024)
    }

    /// Models without KV metadata (kvHeads == 0 — user-supplied GGUFs, MLX entries)
    /// fall back to the platform tier instead of inviting dishonest math.
    func testContextWindowFallsBackWithoutKVMetadata() throws {
        let user = try XCTUnwrap(Model.fromURL("https://example.com/models/custom.gguf"))
        XCTAssertEqual(user.kvHeads, 0, "precondition: user-supplied models carry no KV metadata")
        let ctx = HardwareAnalyzer.recommendedContextWindow(for: user, availableGB: 16)
        #if os(macOS)
        XCTAssertTrue([4096, 8192].contains(ctx), "expected the macOS platform tier, got \(ctx)")
        #else
        XCTAssertTrue([1024, 2048].contains(ctx))
        #endif
    }

    // MARK: - maxContextLength ceiling

    /// A model whose weights only support a short window must never be handed a bigger one,
    /// no matter how much memory is free — GPT-2-family position tables have no rows past their
    /// trained length, so overshooting breaks generation instead of degrading it.
    func testDeclaredMaxContextCapsTheMemoryDerivedWindow() {
        // No bundled model declares a ceiling this low any more (Phi-3-medium did).
        let phi = model(.qwen35_4b_gguf, maxContextLength: 4096)

        let uncapped = HardwareAnalyzer.recommendedContextWindow(
            for: model(phi, maxContextLength: nil), availableGB: 24)
        XCTAssertGreaterThan(uncapped, 4096, "precondition: memory alone would grant more than 4k")

        XCTAssertEqual(HardwareAnalyzer.recommendedContextWindow(for: phi, availableGB: 24), 4096)
    }

    /// The cap must not inflate a window that memory already constrained below it.
    func testDeclaredMaxContextNeverRaisesTheWindow() {
        let granite = Model.granite4_2_3b_gguf
        XCTAssertGreaterThan(granite.maxContextLength ?? 0, 8192, "precondition: the declared ceiling is above 8k")
        let ctx = HardwareAnalyzer.recommendedContextWindow(for: granite, availableGB: 3)
        XCTAssertLessThanOrEqual(ctx, 8192)
        XCTAssertEqual(ctx, HardwareAnalyzer.recommendedContextWindow(
            for: model(granite, maxContextLength: nil), availableGB: 3))
    }

    /// Models that declare no ceiling keep the pure memory-derived behaviour.
    func testUndeclaredMaxContextLeavesWindowUntouched() {
        // Every bundled entry now declares a ceiling, so drop it from one.
        let uncapped = model(.qwen35_4b_gguf, maxContextLength: nil)
        XCTAssertNil(uncapped.maxContextLength)
        let ctx = HardwareAnalyzer.recommendedContextWindow(for: uncapped, availableGB: 12)
        XCTAssertGreaterThan(ctx, 1024)
    }

    private func model(_ model: Model, maxContextLength: Int?) -> Model {
        Model(id: model.id, repoID: model.repoID, displayName: model.displayName,
              category: model.category, domain: model.domain, docTags: model.docTags,
              format: model.format, approximateSizeMB: model.approximateSizeMB,
              isUncensored: model.isUncensored, license: model.license, ggufFilename: model.ggufFilename,
              defaultDocumentPrompt: model.defaultDocumentPrompt, numLayers: model.numLayers,
              kvHeads: model.kvHeads, headDim: model.headDim, kvLayers: model.kvLayers, experts: model.experts,
              maxContextLength: maxContextLength,
              downloadURL: model.downloadURL, localFileURL: model.localFileURL)
    }
}
