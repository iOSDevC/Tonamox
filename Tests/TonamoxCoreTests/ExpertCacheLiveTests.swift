import XCTest
@testable import TonamoxCore

/// Needs TONAMOX_MOE_TEST_MODEL: a synthetic GGUF that is not in the repository, 72 MiB of
/// random experts of four types in 10 layers; the cache sizes and one-token words here depend on it. Runs llama.cpp's
/// real expert cache, with the experts on the CPU and everything else on Metal.
@MainActor
final class ExpertCacheLiveTests: ExpertCacheLiveTestCase {

    // MARK: - Tests

    func testCacheOffGeneratesAndReportsNothing() async throws {
        let run = try await run(cacheMiB: nil, prompts: [prompt(tokens: 5)])
        XCTAssertEqual(run.replies[0].count, Self.replyTokens)
        XCTAssertNil(run.report.expertCacheBytes)
        XCTAssertNil(run.report.expertCacheReads)
        XCTAssertNil(run.report.expertCacheAllocatedBytes)
        XCTAssertNil(run.report.expertCacheInDecodeGraph)
        XCTAssertNil(run.use)
    }

    func testMappedReadsAreAllocatedAndUsed() async throws {
        let run = try await run(cacheMiB: 24, reads: .mapped, prompts: [prompt(tokens: 5)])
        try assertAllocated(run, mebibytes: 24)
        let use = try XCTUnwrap(run.use)
        let lookups = try XCTUnwrap(use.decodeLookups)
        XCTAssertEqual(use.result, .used)
        XCTAssertGreaterThan(lookups.hits, 0)
        XCTAssertGreaterThan(lookups.misses, 0)
        XCTAssertGreaterThan(lookups.uploadedBytes, 0)
        XCTAssertNil(use.promptLookups, "the prompt has 5 tokens")
        XCTAssertNil(use.directReadBytes)
    }

    func testDirectReadsAreUsed() async throws {
        let run = try await run(cacheMiB: 24, reads: .direct, prompts: [prompt(tokens: 5)])
        try assertAllocated(run, mebibytes: 24)
        let use = try XCTUnwrap(run.use)
        XCTAssertEqual(use.result, .used)
        XCTAssertGreaterThan(try XCTUnwrap(use.directReadBytes), 0)
        XCTAssertFalse(use.directReadsFailed)
    }

    /// Both modes put the same bytes in the same slots and run the same kernels.
    func testReadModesReplyAlike() async throws {
        let prompts = [prompt(tokens: 5), prompt(tokens: 20), prompt(tokens: 70)]
        let mapped = try await run(cacheMiB: 24, reads: .mapped, prompts: prompts)
        let direct = try await run(cacheMiB: 24, reads: .direct, prompts: prompts)
        assertSameOutput(mapped, direct)
        XCTAssertEqual(mapped.use?.decodeLookups, direct.use?.decodeLookups)
        XCTAssertEqual(mapped.use?.promptLookups, direct.use?.promptLookups)
    }

    /// The cached experts must be the right ones: with up to 1,024 slots per group of layers, every kernel through the
    /// cache is the one an all-Metal load runs, so the logits match bit for bit, evictions included.
    func testCachedRepliesMatchAnAllMetalLoad() async throws {
        let prompts = [prompt(tokens: 5), prompt(tokens: 20), prompt(tokens: 32)]
        let metal = try await run(cacheMiB: nil, experts: .gpu, prompts: prompts)
        let cached = try await run(cacheMiB: Self.everyExpertMiB, prompts: prompts)
        assertSameOutput(cached, metal)
        let evicting = try await run(cacheMiB: 24, prompts: [prompts[0]])
        XCTAssertEqual(evicting.replies, [metal.replies[0]])
        XCTAssertEqual(evicting.logits, [metal.logits[0]])
    }

    /// Prints where the replies part. No equality: llama.cpp's CPU kernels round the activations to 8 bits for
    /// quantized experts and Metal's do not, so only the cache-off reply repeating itself is certain.
    func testRepliesAgainstCacheOff() async throws {
        let sizes = [5, 20, 32, 288]
        let prompts = sizes.map { prompt(tokens: $0) }
        let off = try await run(cacheMiB: nil, prompts: prompts)
        let repeated = try await run(cacheMiB: nil, prompts: prompts)
        let cached = try await run(cacheMiB: Self.everyExpertMiB, prompts: prompts)
        assertSameOutput(off, repeated)
        for (index, size) in sizes.enumerated() {
            let first = zip(off.replies[index], cached.replies[index]).map(!=).firstIndex(of: true)
            print("prompt of \(size) tokens: first piece the cache changes: \(first.map(String.init) ?? "none")")
        }
    }

    /// 32 is the largest micro-batch the cache serves and the smallest that takes Metal's matrix kernel, which asserts
    /// on its threadgroup size. One token more runs the prompt on the CPU.
    func testMicroBatchOfExactly32TokensGoesThroughTheCache() async throws {
        for (tokens, isCached) in [(32, true), (33, false), (256 + 32, true), (256 + 33, false)] {
            let run = try await run(cacheMiB: Self.everyExpertMiB, prompts: [prompt(tokens: tokens)])
            XCTAssertEqual(run.replies[0].count, Self.replyTokens, "\(tokens) tokens")
            XCTAssertEqual(run.use?.promptLookups != nil, isCached, "\(tokens) tokens")
            XCTAssertEqual(run.use?.result, .used, "\(tokens) tokens")
        }
    }

    func testBudgetTooSmallForSomeLayersSaysHowMany() async throws {
        let run = try await run(cacheMiB: 3, prompts: [prompt(tokens: 5)])
        let use = try XCTUnwrap(run.use)
        XCTAssertGreaterThan(use.uncachedLayers, 0)
        XCTAssertEqual(use.result, .used, "the other layers are still cached")
        XCTAssertEqual(run.replies[0].count, Self.replyTokens)
    }

    func testBudgetTooSmallForOneTokenIsRefused() async throws {
        let model = try model(cacheMiB: 1, reads: .mapped)
        let backend = LlamaCppBackend(model: model, experts: .cpu)
        do {
            try await backend.load { _ in }
            XCTFail("the load must be refused")
        } catch let ExpertCacheError.engineRefused(detail) {
            XCTAssertEqual(detail, "MoE cache is too small to hold the experts of one token")
        }
        XCTAssertFalse(backend.isLoaded)
        XCTAssertNil(ExpertCacheUse.last(for: model))
    }

    /// A constrained reply creates a client of its own, which replaces the log callback.
    func testUseIsRecordedAfterAConstrainedReply() async throws {
        let backend = LlamaCppBackend(model: try model(cacheMiB: 24, reads: .mapped), sampling: Self.greedy,
                                      experts: .cpu)
        try await backend.load { _ in }
        _ = try await backend.generate(prompt: prompt(tokens: 5), systemPrompt: nil, maxTokens: 8) { _ in }
        let reply = try await backend.generate(prompt: prompt(tokens: 5), systemPrompt: nil, maxTokens: 8,
                                               constraint: .grammar(gbnf: #"root ::= "yes""#, root: "root")) { _ in }
        XCTAssertEqual(reply, "yes")
        try await assertUseIsRecorded(unloading: backend)
    }

    func testUseIsRecordedWhenUnloadedDuringAReply() async throws {
        let backend = LlamaCppBackend(model: try model(cacheMiB: 24, reads: .mapped), sampling: Self.greedy,
                                      experts: .cpu)
        try await backend.load { _ in }
        let prompt = prompt(tokens: 5)
        let (started, signal) = AsyncStream<Void>.makeStream()
        let reply = Task { @MainActor in
            try await backend.generate(prompt: prompt, systemPrompt: nil, maxTokens: 400) { _ in signal.yield() }
        }
        for await _ in started.prefix(3) {}
        XCTAssertEqual(backend.turnEngine?.isIdle, false)
        reply.cancel()
        try await assertUseIsRecorded(unloading: backend)
        _ = try? await reply.value
    }

    private func assertUseIsRecorded(unloading backend: LlamaCppBackend) async throws {
        let model = try model(cacheMiB: 24, reads: .mapped)
        XCTAssertEqual(ExpertCacheUse.last(for: model)?.result, .noData)
        backend.unload()
        let release = await backend.awaitRelease()
        XCTAssertEqual(release, .released)
        let use = try XCTUnwrap(ExpertCacheUse.last(for: model))
        XCTAssertEqual(use.result, .used)
        XCTAssertNotNil(use.decodeLookups)
    }

    /// Prints what llama.cpp really logs about the cache, and checks that the parser reads its closing lines.
    func testEveryClosingLineIsRead() async throws {
        let suite = "ExpertCacheLiveTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for (cacheMiB, reads) in [(24, .mapped), (24, .direct), (24, .automatic), (3, .mapped)]
            as [(Int, ExpertCacheOptions.ReadMode)] {
            let (text, reading) = try await closingLog(cacheMiB: cacheMiB, reads: reads, defaults: defaults)
            XCTAssertEqual(reading.directReadBytes != nil, reads == .direct)
            print("---- \(cacheMiB) MiB, \(reads.rawValue)\n" + text.joined(separator: "\n"))
        }
    }
}
