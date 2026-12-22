import Synchronization
import XCTest
import LocalLLMClientLlama
@testable import TonamoxCore

/// Needs TONAMOX_MOE_TEST_MODEL: a synthetic GGUF that is not in the repository, 72 MiB of
/// random experts of four types in 10 layers; the cache sizes and one-token words here depend on it. Runs llama.cpp's
/// real expert cache, with the experts on the CPU and everything else on Metal.
@MainActor
final class ExpertCacheLiveTests: XCTestCase {

    private static let modelVariable = "TONAMOX_MOE_TEST_MODEL"
    private static let replyTokens = 48
    private static let greedy = SamplingSettings(temperature: 0, topP: 0.95)
    /// More than all the experts of the model.
    private static let everyExpertMiB = 80
    private static let words = [
        "river", "stone", "cloud", "green", "paper", "seven", "night", "horse", "table", "light"
    ]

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
        XCTAssertEqual(mapped.replies, direct.replies)
        XCTAssertEqual(mapped.use?.decodeLookups, direct.use?.decodeLookups)
        XCTAssertEqual(mapped.use?.promptLookups, direct.use?.promptLookups)
    }

    /// The cached experts must be the right ones: through the cache every kernel is the one an all-Metal load runs, so
    /// the replies match token for token, evictions included.
    func testCachedRepliesMatchAnAllMetalLoad() async throws {
        let prompts = [prompt(tokens: 5), prompt(tokens: 20), prompt(tokens: 32)]
        let metal = try await run(cacheMiB: nil, experts: .gpu, prompts: prompts)
        let cached = try await run(cacheMiB: Self.everyExpertMiB, prompts: prompts)
        XCTAssertEqual(cached.replies, metal.replies)
        let evicting = try await run(cacheMiB: 24, prompts: [prompts[0]])
        XCTAssertEqual(evicting.replies, [metal.replies[0]])
    }

    /// Prints where the replies part. No equality: llama.cpp's CPU kernels round the activations to 8 bits for
    /// quantized experts and Metal's do not, so only the cache-off reply repeating itself is certain.
    func testRepliesAgainstCacheOff() async throws {
        let sizes = [5, 20, 32, 288]
        let prompts = sizes.map { prompt(tokens: $0) }
        let off = try await run(cacheMiB: nil, prompts: prompts)
        let repeated = try await run(cacheMiB: nil, prompts: prompts)
        let cached = try await run(cacheMiB: Self.everyExpertMiB, prompts: prompts)
        XCTAssertEqual(off.replies, repeated.replies)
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
            try await assertClosingLinesAreRead(cacheMiB: cacheMiB, reads: reads, defaults: defaults)
        }
    }

    private func assertClosingLinesAreRead(cacheMiB: Int, reads: ExpertCacheOptions.ReadMode,
                                           defaults: UserDefaults) async throws {
        let lines = Lines()
        let log = ExpertCacheLog(lastUse: ExpertCacheUseStore(defaults: defaults), install: { sink in
            setLlamaLog { level, text in
                lines.add(text)
                sink(level, text)
            }
        }, restore: { setLlamaVerbose(false) })
        let model = try model(cacheMiB: cacheMiB, reads: reads)
        let load = ExpertCacheLoad(modelID: model.id, options: try XCTUnwrap(model.expertCache), log: log)
        try await reply(to: prompt(tokens: 20), model: model, load: load)
        let text = lines.about
        print("---- \(cacheMiB) MiB, \(reads.rawValue)\n" + text.joined(separator: "\n"))
        let closing = text.filter { $0.hasPrefix("llama_moe_cache: ") }
        XCTAssertFalse(closing.isEmpty)
        XCTAssertFalse(closing.contains { ExpertCacheLogLine($0) == .unreadClosing })
        XCTAssertNotNil(load.reading.allocatedBytes)
        XCTAssertEqual(load.reading.isInDecodeGraph, true)
        XCTAssertEqual(load.reading.directReadBytes != nil, reads == .direct)
    }

    // MARK: - Helpers

    private final class Lines: Sendable {
        private static let markers = ["moe_cache", "MOE_CACHE", "MoE cache", "splits = ", " slots ("]
        private let all = Mutex<[String]>([])

        func add(_ text: String) { all.withLock { $0.append(text) } }

        var about: [String] {
            all.withLock { $0 }.filter { line in Self.markers.contains { line.contains($0) } }
                .map { $0.trimmingCharacters(in: .newlines) }
        }
    }

    /// One reply on an engine of its own, freed before this returns.
    private func reply(to prompt: String, model: Model, load: ExpertCacheLoad) async throws {
        let parameter = LlamaCppBackend(model: model, sampling: Self.greedy, experts: .cpu).loadParameter()
        let engine = try await GGUFTurnEngines.load(url: try modelURL(), parameter: parameter, tools: [],
                                                    expertCache: load)
        _ = try await engine.respond(to: [.user(prompt)], maxTokens: Self.replyTokens, shouldStop: nil) { _ in }
        try await (engine as? LlamaTurnEngine)?.waitForDecoder()
    }

    private struct Run {
        let replies: [[String]]
        let report: BackendRuntimeReport
        let use: ExpertCacheUse?
    }

    private func run(cacheMiB: Int?, reads: ExpertCacheOptions.ReadMode = .mapped,
                     experts: GGUFExpertPlacement = .cpu, prompts: [String]) async throws -> Run {
        let model = try model(cacheMiB: cacheMiB, reads: reads)
        ExpertCacheLog.shared.lastUse.set(nil, for: model.id)
        let backend = LlamaCppBackend(model: model, sampling: Self.greedy, experts: experts)
        XCTAssertEqual(backend.allocatesExpertCache, cacheMiB != nil)
        try await backend.load { _ in }
        var replies: [[String]] = []
        for prompt in prompts {
            var lengths = [0]
            let text = try await backend.generate(prompt: prompt, systemPrompt: nil, maxTokens: Self.replyTokens) {
                lengths.append($0.count)
            }
            let context = try XCTUnwrap((backend.turnEngine as? LlamaTurnEngine)?.contextForTesting)
            // The last sampled token is never decoded.
            XCTAssertEqual(Int(context.position), prompt.split(separator: " ").count + Self.replyTokens - 1,
                           "each word is one token")
            replies.append(Self.pieces(of: text, endingAt: lengths))
        }
        let report = try XCTUnwrap(backend.runtimeReport)
        backend.unload()
        let release = await backend.awaitRelease()
        XCTAssertEqual(release, .released)
        return Run(replies: replies, report: report, use: ExpertCacheUse.last(for: model))
    }

    private static func pieces(of text: String, endingAt lengths: [Int]) -> [String] {
        zip(lengths, lengths.dropFirst()).map { String(text.dropFirst($0).prefix($1 - $0)) }
    }

    private func assertAllocated(_ run: Run, mebibytes: Int) throws {
        XCTAssertEqual(run.report.expertCacheBytes, mebibytes << 20)
        let allocated = try XCTUnwrap(run.report.expertCacheAllocatedBytes)
        XCTAssertGreaterThan(allocated, (mebibytes << 20) / 2)
        XCTAssertLessThanOrEqual(allocated, (mebibytes + 1) << 20)
    }

    /// Each word is one token of Qwen 2's vocabulary.
    private func prompt(tokens: Int) -> String {
        (0..<tokens).map { Self.words[($0 * $0 + $0 / 10) % Self.words.count] }.joined(separator: " ")
    }

    private func model(cacheMiB: Int?, reads: ExpertCacheOptions.ReadMode) throws -> Model {
        // Outside XCTUnwrap, which would turn the skip into a failure.
        let url = try modelURL()
        let file = try XCTUnwrap(Model.from(.localFile(url)))
        let sized = try XCTUnwrap(file.withLocalExpertFootprint()).withContextWindow(1024)
        addTeardownBlock { ExpertCacheLog.shared.lastUse.set(nil, for: sized.id) }
        return sized.withExpertCache(cacheMiB.flatMap { ExpertCacheOptions(bytes: $0 << 20, reads: reads) })
    }

    private func modelURL() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment[Self.modelVariable], !path.isEmpty else {
            throw XCTSkip("Set \(Self.modelVariable) to a small GGUF mixture of experts to run the expert cache tests.")
        }
        guard FileManager.default.fileExists(atPath: path) else {
            throw XCTSkip("\(Self.modelVariable) points at a missing file: \(path)")
        }
        return URL(fileURLWithPath: path)
    }
}
