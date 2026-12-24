import XCTest
@testable import TonamoxCore

/// Needs TONAMOX_LOOP_MOE_TEST_MODEL: a synthetic inkling2_loop GGUF that is not in the repository, 76 MiB of random
/// experts of three type pairs in 10 blocks. Blocks 2 to 7 run three times, so one token looks up the cache 22 times.
@MainActor
final class ExpertCacheLoopLiveTests: ExpertCacheLiveTestCase {

    override class var modelVariable: String { "TONAMOX_LOOP_MOE_TEST_MODEL" }
    private static let blocks = 10
    private static let visits = 22
    private static let expertsPerBlock = 64
    private static let expertsPerToken = 8
    /// Holds half of the experts, and the 64 of a 32-token micro-batch in every group of layers.
    private static let evictingMiB = 40

    // MARK: - The right experts

    /// Every micro-batch goes through the cache, and no group of blocks has more than 1,024 slots, so every kernel is
    /// the one of an all-Metal load.
    func testCachedRepliesMatchAnAllMetalLoad() async throws {
        let prompts = [1, 5, 20, 32].map { prompt(tokens: $0) }
        let metal = try await run(cacheMiB: nil, experts: .gpu, prompts: prompts)
        for (cacheMiB, reads) in [(Self.everyExpertMiB, .mapped), (Self.evictingMiB, .mapped),
                                  (Self.evictingMiB, .direct)] as [(Int, ExpertCacheOptions.ReadMode)] {
            let cached = try await run(cacheMiB: cacheMiB, reads: reads, prompts: prompts)
            assertSameOutput(cached, metal, "\(cacheMiB) MiB, \(reads)")
            XCTAssertEqual(cached.use?.uncachedLayers, 0)
        }
    }

    /// A model with two experts' down tensors swapped, as if the cache had mixed up two slots. On an M1 Pro four of
    /// these five replies keep their text.
    func testLogitsShowTwoSwappedExperts() async throws {
        let prompts = [1, 2, 6, 7, 11].map { prompt(tokens: $0) }
        let right = try await run(cacheMiB: Self.evictingMiB, prompts: prompts)
        replacementURL = try swappingExperts(2, 3, of: "blk.9.ffn_down_exps.weight")
        let wrong = try await run(cacheMiB: Self.evictingMiB, prompts: prompts)
        let changed = zip(right.logits, wrong.logits).map { zip($0, $1).filter { $0 != $1 }.count }
        let replies = zip(right.replies, wrong.replies).map(!=)
        print("rows of logits changed per prompt: \(changed); replies changed: \(replies)")
        XCTAssertFalse(changed.contains(0))
    }

    private func swappingExperts(_ first: Int, _ second: Int, of tensor: String) throws -> URL {
        let source = try modelURL()
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("swapped \(UUID().uuidString).gguf")
        try FileManager.default.copyItem(at: source, to: copy)
        addTeardownBlock { try FileManager.default.removeItem(at: copy) }
        let table = try XCTUnwrap(LocalGGUF.readHeader(of: source, readsTensorTable: true)?.tensors)
        let fileBytes = try XCTUnwrap(source.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        let tensorBytes = try XCTUnwrap(table.tensorBytes(fileSize: UInt64(fileBytes))?[tensor])
        let start = table.dataStart + (try XCTUnwrap(table.records.first { $0.name == tensor })).offset
        let expertBytes = Int(tensorBytes) / Self.expertsPerBlock
        let handle = try FileHandle(forUpdating: copy)
        defer { try? handle.close() }
        func read(_ expert: Int) throws -> Data {
            try handle.seek(toOffset: start + UInt64(expert * expertBytes))
            return try XCTUnwrap(handle.read(upToCount: expertBytes))
        }
        let (one, other) = (try read(first), try read(second))
        XCTAssertNotEqual(one, other)
        for (expert, data) in [(first, other), (second, one)] {
            try handle.seek(toOffset: start + UInt64(expert * expertBytes))
            try handle.write(contentsOf: data)
        }
        return copy
    }

    /// Longer prompts run on the CPU, which rounds differently from Metal, so the reference is a cache without
    /// evictions.
    func testEvictionsChangeNoReplyToALongPrompt() async throws {
        let prompts = [33, 100, 256, 256 + 32, 300].map { prompt(tokens: $0) }
        let whole = try await run(cacheMiB: Self.everyExpertMiB, prompts: prompts)
        for reads in [ExpertCacheOptions.ReadMode.mapped, .direct] {
            let evicting = try await run(cacheMiB: Self.evictingMiB, reads: reads, prompts: prompts)
            assertSameOutput(evicting, whole, "\(reads)")
            XCTAssertGreaterThan(try XCTUnwrap(evicting.use?.decodeLookups).misses, Self.blocks * Self.expertsPerBlock)
        }
    }

    /// Room for one token's experts and little more: each pass evicts what the pass before it read in the same graph.
    func testSmallestCacheStillServesEveryPass() async throws {
        let metal = try await run(cacheMiB: nil, experts: .gpu, prompts: [prompt(tokens: 1)])
        let small = try await run(cacheMiB: 4, prompts: [prompt(tokens: 1)])
        assertSameOutput(small, metal)
        let use = try XCTUnwrap(small.use)
        let lookups = try XCTUnwrap(use.decodeLookups)
        XCTAssertEqual(use.uncachedLayers, 0)
        XCTAssertEqual(lookups.hits + lookups.misses, small.decodedTokens * Self.visits * Self.expertsPerToken)
        XCTAssertGreaterThan(lookups.misses, lookups.hits)
    }

    // MARK: - Counts

    func testPassesShareTheEntriesOfTheirBlock() async throws {
        let run = try await run(cacheMiB: Self.everyExpertMiB, prompts: [prompt(tokens: 1)])
        let lookups = try XCTUnwrap(run.use?.decodeLookups)
        XCTAssertEqual(lookups.hits + lookups.misses, run.decodedTokens * Self.visits * Self.expertsPerToken)
        XCTAssertLessThanOrEqual(lookups.misses, Self.blocks * Self.expertsPerBlock, "each expert is read once")
    }

    func testEngineCountsTheBytesOfALoopedBlockOnce() async throws {
        let suite = "ExpertCacheLoopLiveTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let (lines, reading) = try await closingLog(cacheMiB: Self.everyExpertMiB, reads: .mapped, defaults: defaults)
        XCTAssertTrue(lines.contains { $0.contains("for 75.94 MiB of host experts") }, lines.joined(separator: "\n"))
        let layers = lines.compactMap { line in
            line.contains(" slots (") ? line.split(separator: " ").dropFirst().first.flatMap { Int($0) } : nil
        }
        XCTAssertEqual(layers.reduce(0, +), Self.blocks)
        XCTAssertLessThan(try XCTUnwrap(reading.allocatedBytes), 77 << 20)
    }

    /// 3 MiB leave out two groups of three blocks; the third group has two blocks of the core and two outside it.
    func testBlocksLeftOutCountOncePerBlock() async throws {
        let run = try await run(cacheMiB: 3, prompts: [prompt(tokens: 1)])
        let use = try XCTUnwrap(run.use)
        XCTAssertEqual(use.uncachedLayers, 6)
        let lookups = try XCTUnwrap(use.decodeLookups)
        XCTAssertEqual(lookups.hits + lookups.misses, run.decodedTokens * (2 * 3 + 2) * Self.expertsPerToken)
    }

    func testCacheTooSmallForOneTokenIsRefused() async throws {
        let backend = LlamaCppBackend(model: try model(cacheMiB: 1, reads: .mapped), experts: .cpu)
        do {
            try await backend.load { _ in }
            XCTFail("the load must be refused")
        } catch let ExpertCacheError.engineRefused(detail) {
            XCTAssertEqual(detail, "MoE cache is too small to hold the experts of one token")
        }
        XCTAssertFalse(backend.isLoaded)
    }

    // MARK: - Leaving the app

    func testAPausedCachedReplyFreesItsModelAndRecordsItsUse() async throws {
        let model = try model(cacheMiB: Self.evictingMiB, reads: .direct)
        let backend = LlamaCppBackend(model: model, sampling: Self.greedy, experts: .cpu)
        try await backend.load { _ in }
        try await assertAPausedReplyFreesItsModel(on: backend)
        XCTAssertEqual(ExpertCacheUse.last(for: model)?.result, .used)
    }
}

/// Needs TONAMOX_LOOP_SCALES_TEST_MODEL: the same model with the layout of unsloth's Inkling 2 Mini, where most blocks
/// scale each expert by a value the cache must keep next to it, and some experts are NVFP4.
@MainActor
final class ExpertCacheLoopScalesLiveTests: ExpertCacheLiveTestCase {

    override class var modelVariable: String { "TONAMOX_LOOP_SCALES_TEST_MODEL" }

    func testCachedRepliesMatchAnAllMetalLoad() async throws {
        let prompts = [1, 5, 20, 32].map { prompt(tokens: $0) }
        let metal = try await run(cacheMiB: nil, experts: .gpu, prompts: prompts)
        for (cacheMiB, reads) in [(Self.everyExpertMiB, .mapped), (40, .mapped), (40, .direct)]
            as [(Int, ExpertCacheOptions.ReadMode)] {
            let cached = try await run(cacheMiB: cacheMiB, reads: reads, prompts: prompts)
            assertSameOutput(cached, metal, "\(cacheMiB) MiB, \(reads)")
            XCTAssertEqual(cached.use?.uncachedLayers, 0)
        }
    }

    func testSmallestCacheStillServesEveryPass() async throws {
        let metal = try await run(cacheMiB: nil, experts: .gpu, prompts: [prompt(tokens: 1)])
        let small = try await run(cacheMiB: 6, prompts: [prompt(tokens: 1)])
        assertSameOutput(small, metal)
        let use = try XCTUnwrap(small.use)
        let lookups = try XCTUnwrap(use.decodeLookups)
        XCTAssertEqual(use.uncachedLayers, 0)
        XCTAssertEqual(lookups.hits + lookups.misses, small.decodedTokens * 22 * 8, "no layer is skipped")
        XCTAssertGreaterThan(lookups.misses, lookups.hits)
    }
}

/// Needs TONAMOX_LOOP_CHAT_TEST_MODEL: the same model with a template and a vocabulary that let it end its replies,
/// so the next turn decodes only its own message.
@MainActor
final class ExpertCacheLoopChatLiveTests: ExpertCacheLiveTestCase {

    override class var modelVariable: String { "TONAMOX_LOOP_CHAT_TEST_MODEL" }

    func testTurnsThatReuseThePromptMatchAnAllMetalLoad() async throws {
        let metal = try await chat(cacheMiB: nil, experts: .gpu)
        XCTAssertEqual(metal.reused, 3, "precondition: every turn after the first reuses the prompt")
        for (cacheMiB, reads) in [(Self.everyExpertMiB, .mapped), (40, .mapped), (40, .direct)]
            as [(Int, ExpertCacheOptions.ReadMode)] {
            let cached = try await chat(cacheMiB: cacheMiB, reads: reads)
            XCTAssertEqual(cached.replies, metal.replies, "\(cacheMiB) MiB, \(reads)")
            XCTAssertEqual(cached.logits, metal.logits, "after each reply, \(cacheMiB) MiB, \(reads)")
            XCTAssertEqual(cached.reused, metal.reused)
        }
    }

    private struct Chat {
        var replies: [String] = []
        /// After each reply.
        var logits: [Int] = []
        var reused = 0
    }

    private func chat(cacheMiB: Int?, reads: ExpertCacheOptions.ReadMode = .mapped,
                      experts: GGUFExpertPlacement = .cpu) async throws -> Chat {
        let model = try model(cacheMiB: cacheMiB, reads: reads)
        let backend = LlamaCppBackend(model: model, sampling: Self.greedy, experts: experts)
        try await backend.load { _ in }
        var history: [[String: String]] = []
        var chat = Chat()
        for question in [prompt(tokens: 5), "river stone", "cloud green paper", "horse table"] {
            history.append(["role": "user", "content": question])
            let reply = try await backend.generate(messages: history, maxTokens: 200) { _ in }
            history.append(["role": "assistant", "content": reply])
            chat.replies.append(reply)
            let engine = try XCTUnwrap(backend.turnEngine as? LlamaTurnEngine)
            try await engine.waitForDecoder()
            chat.logits.append(try XCTUnwrap(engine.contextForTesting?.lastLogitsHash))
        }
        chat.reused = try XCTUnwrap(backend.turnEngine as? LlamaTurnEngine).reusedPrefills
        backend.unload()
        let release = await backend.awaitRelease()
        XCTAssertEqual(release, .released)
        return chat
    }
}

/// Needs TONAMOX_LOOP_SLOTS_TEST_MODEL: the blocks, loop and expert count of Inkling 2 Mini with small experts of one
/// type pair, 24 blocks of 128, so one group of slots holds them all.
@MainActor
final class ExpertCacheLoopSlotsLiveTests: ExpertCacheLiveTestCase {

    override class var modelVariable: String { "TONAMOX_LOOP_SLOTS_TEST_MODEL" }

    /// Past 1,024 slots Metal takes the vector kernel for a micro-batch of 32 tokens where an all-Metal load takes the
    /// matrix one, so the reference for it is a cache without evictions. Smaller micro-batches still match Metal.
    func testMoreThan1024SlotsReadTheRightExperts() async throws {
        let prompts = [1, 17, 31, 32].map { prompt(tokens: $0) }
        let metal = try await run(cacheMiB: nil, experts: .gpu, prompts: prompts)
        let whole = try await run(cacheMiB: Self.everyExpertMiB, prompts: prompts)
        for (cacheMiB, reads) in [(16, .mapped), (16, .direct)] as [(Int, ExpertCacheOptions.ReadMode)] {
            let evicting = try await run(cacheMiB: cacheMiB, reads: reads, prompts: prompts)
            assertSameOutput(evicting, whole, "\(cacheMiB) MiB, \(reads)")
        }
        XCTAssertEqual(Array(whole.logits.prefix(3)), Array(metal.logits.prefix(3)))
        print("the 32-token prompt matches all-Metal: \(whole.logits[3] == metal.logits[3])")
    }

    func testUpTo1024SlotsMatchAnAllMetalLoad() async throws {
        let prompts = [1, 17, 31, 32].map { prompt(tokens: $0) }
        let metal = try await run(cacheMiB: nil, experts: .gpu, prompts: prompts)
        assertSameOutput(try await run(cacheMiB: 12, prompts: prompts), metal)
    }

    func testCacheSizesFallOnBothSidesOf1024Slots() async throws {
        let suite = "ExpertCacheLoopSlotsLiveTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for (cacheMiB, isPast) in [(12, false), (16, true)] {
            let (lines, _) = try await closingLog(cacheMiB: cacheMiB, reads: .mapped, defaults: defaults)
            let slots = lines.filter { $0.contains(" slots (") }
            print(lines.joined(separator: "\n"))
            let count = try XCTUnwrap(slots.first?.firstMatch(of: /(\d+) slots \(/).flatMap { Int($0.output.1) })
            XCTAssertEqual(slots.count, 1)
            XCTAssertEqual(count > 1024, isPast, "\(cacheMiB) MiB: \(count) slots")
        }
    }
}
