import Synchronization
import XCTest
import LocalLLMClientLlama
@testable import TonamoxCore

/// Runs llama.cpp's real expert cache on a synthetic mixture of experts, at temperature 0.
@MainActor
class ExpertCacheLiveTestCase: XCTestCase {

    /// Environment variable with the path of the model.
    class var modelVariable: String { "TONAMOX_MOE_TEST_MODEL" }
    static let replyTokens = 48
    static let greedy = SamplingSettings(temperature: 0, topP: 0.95)
    /// More than all the experts of any synthetic model.
    static let everyExpertMiB = 80
    private static let words = [
        "river", "stone", "cloud", "green", "paper", "seven", "night", "horse", "table", "light"
    ]

    /// Loaded instead of the variable's model.
    var replacementURL: URL?

    // MARK: - Engine log

    /// What llama.cpp logs about the cache during one reply, and what the parser made of it.
    func closingLog(cacheMiB: Int, reads: ExpertCacheOptions.ReadMode,
                    defaults: UserDefaults) async throws -> (lines: [String], reading: ExpertCacheReading) {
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
        let closing = text.filter { $0.hasPrefix("llama_moe_cache: ") }
        XCTAssertFalse(closing.isEmpty)
        XCTAssertFalse(closing.contains { ExpertCacheLogLine($0) == .unreadClosing })
        XCTAssertNotNil(load.reading.allocatedBytes)
        XCTAssertEqual(load.reading.isInDecodeGraph, true)
        return (text, load.reading)
    }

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
        _ = try await engine.respond(to: [.user(prompt)], sampling: Self.greedy, maxTokens: Self.replyTokens,
                                     shouldStop: nil) { _ in }
        try await (engine as? LlamaTurnEngine)?.waitForDecoder()
    }

    // MARK: - Runs

    struct Run {
        let replies: [[String]]
        /// Per prompt, a hash of the bits of every logit after each decode.
        let logits: [[Int]]
        /// Tokens decoded in all, prompts included.
        let decodedTokens: Int
        let report: BackendRuntimeReport
        let use: ExpertCacheUse?
    }

    /// Each prompt opens a conversation of its own, decoded twice: by the backend, and one step at a time to read the
    /// logits, which the backend's decoding task would overwrite.
    func run(cacheMiB: Int?, reads: ExpertCacheOptions.ReadMode = .mapped, experts: GGUFExpertPlacement = .cpu,
             prompts: [String]) async throws -> Run {
        let model = try model(cacheMiB: cacheMiB, reads: reads)
        ExpertCacheLog.shared.lastUse.set(nil, for: model.id)
        let backend = LlamaCppBackend(model: model, sampling: Self.greedy, experts: experts)
        XCTAssertEqual(backend.allocatesExpertCache, cacheMiB != nil)
        try await backend.load { _ in }
        var replies: [[String]] = []
        var logits: [[Int]] = []
        var decodedTokens = 0
        for prompt in prompts {
            let words = prompt.split(separator: " ").count
            var lengths = [0]
            let text = try await backend.generate(prompt: prompt, systemPrompt: nil, maxTokens: Self.replyTokens) {
                lengths.append($0.count)
            }
            let context = try XCTUnwrap((backend.turnEngine as? LlamaTurnEngine)?.contextForTesting)
            // The last sampled token is never decoded.
            XCTAssertEqual(Int(context.position), words + Self.replyTokens - 1, "each word is one token")
            replies.append(Self.pieces(of: text, endingAt: lengths))
            let steps = try await Self.steps(of: prompt, in: context)
            XCTAssertEqual(steps.pieces, replies.last, "the second decode repeats the first")
            logits.append(steps.logits)
            decodedTokens += 2 * (words + Self.replyTokens)
        }
        let report = try XCTUnwrap(backend.runtimeReport)
        backend.unload()
        let release = await backend.awaitRelease()
        XCTAssertEqual(release, .released)
        // Every decode but the last also flushes the token the one before it left queued.
        return Run(replies: replies, logits: logits, decodedTokens: decodedTokens - 1, report: report,
                   use: ExpertCacheUse.last(for: model))
    }

    /// Decodes `prompt` and its reply on an idle engine's context.
    private static func steps(
        of prompt: String, in context: LocalLLMClientLlama.Context
    ) async throws -> (pieces: [String], logits: [Int]) {
        try LlamaTurnCore.reset(context)
        try context.decode(text: prompt)
        var generator = context.pieces()
        var pieces: [String] = []
        var logits: [Int] = []
        while pieces.count < replyTokens, let piece = try await generator.next() {
            pieces.append(piece)
            logits.append(try XCTUnwrap(context.lastLogitsHash))
        }
        return (pieces, logits)
    }

    /// The logits show a wrong expert that changes no token.
    func assertSameOutput(_ run: Run, _ reference: Run, _ message: String = "", file: StaticString = #filePath,
                          line: UInt = #line) {
        XCTAssertEqual(run.replies, reference.replies, message, file: file, line: line)
        XCTAssertEqual(run.logits.count, reference.logits.count, message, file: file, line: line)
        for (index, (steps, expected)) in zip(run.logits, reference.logits).enumerated() {
            let changed = zip(steps, expected).filter { $0 != $1 }.count
            XCTAssertEqual(changed, 0, "rows of logits changed, prompt \(index). \(message)", file: file, line: line)
        }
    }

    private static func pieces(of text: String, endingAt lengths: [Int]) -> [String] {
        zip(lengths, lengths.dropFirst()).map { String(text.dropFirst($0).prefix($1 - $0)) }
    }

    func assertAllocated(_ run: Run, mebibytes: Int) throws {
        XCTAssertEqual(run.report.expertCacheBytes, mebibytes << 20)
        let allocated = try XCTUnwrap(run.report.expertCacheAllocatedBytes)
        XCTAssertGreaterThan(allocated, (mebibytes << 20) / 2)
        XCTAssertLessThanOrEqual(allocated, (mebibytes + 1) << 20)
    }

    /// Each word is one token of Qwen 2's vocabulary.
    func prompt(tokens: Int) -> String {
        (0..<tokens).map { Self.words[($0 * $0 + $0 / 10) % Self.words.count] }.joined(separator: " ")
    }

    func model(cacheMiB: Int?, reads: ExpertCacheOptions.ReadMode) throws -> Model {
        // Outside XCTUnwrap, which would turn the skip into a failure.
        let url = try modelURL()
        let file = try XCTUnwrap(Model.from(.localFile(url)))
        let sized = try XCTUnwrap(file.withLocalExpertFootprint()).withContextWindow(1024)
        addTeardownBlock { ExpertCacheLog.shared.lastUse.set(nil, for: sized.id) }
        return sized.withExpertCache(cacheMiB.flatMap { ExpertCacheOptions(bytes: $0 << 20, reads: reads) })
    }

    func modelURL() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment[Self.modelVariable], !path.isEmpty else {
            throw XCTSkip("Set \(Self.modelVariable) to a small GGUF mixture of experts to run the expert cache tests.")
        }
        guard FileManager.default.fileExists(atPath: path) else {
            throw XCTSkip("\(Self.modelVariable) points at a missing file: \(path)")
        }
        return replacementURL ?? URL(fileURLWithPath: path)
    }
}
