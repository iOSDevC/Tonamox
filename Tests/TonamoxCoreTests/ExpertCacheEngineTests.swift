import Foundation
import LocalLLMClient
import LocalLLMClientLlama
import Synchronization
import Testing
@testable import TonamoxCore

// MARK: - Log lines

/// Lines as the pinned llama.cpp prints them: the `LLAMA_LOG_*` formats of llama-moe-cache.cpp and llama-context.cpp,
/// filled in.
enum ExpertCacheLogText {
    static let allocated =
        "impl:       MTL0 MoE cache size =  2047.50 MiB for 8908.80 MiB of host experts, 0% of the misses on the CPU\n"
    static let group = "impl:  4 layers, iq2_xxs:   512 slots (50.0%, 16.0 tokens worth)\n"
    static let tooSmall = "impl: MoE cache budget is too small for 3 layers, they are not cached\n"
    static let disabled = "impl: no layer has all of its experts in CPU memory, MoE cache is disabled\n"
    static let directOn = "impl: 8.70 GiB of mmap'd host experts, 4.00 GiB of memory available, direct I/O on "
        + "(LLAMA_MOE_CACHE_DIRECT_IO)\n"
    static let graph = "sched_reserve: graph (pp bs=256, tg bs=1): nodes = 4012 / 4100, splits = 82 / 6, "
        + "input objects = 9 / 9, input tensors = 12 / 14\n"
    static let sameSplits = "sched_reserve: graph (pp bs=256, tg bs=1): nodes = 4012 / 4100, splits = 82 / 82, "
        + "input objects = 9 / 9, input tensors = 12 / 14\n"
    static let sameGraph =
        "sched_reserve: graph: nodes = 4012, splits = 82, input objects = 9, input tensors = 12\n"
    static let reallocation = "process_ubatch: graph reallocation: nodes = 4012 (changed = 3), splits = 7, "
        + "n_same = 1, n_diff = 2\n"
    static let failed = "llama_init_from_model: failed to initialize the context: "
        + "MoE cache is too small to hold the experts of one token\n"
    static let decode = "llama_moe_cache: ubatch <= 8: hits = 710, misses = 290 (0 on the CPU), hit rate = 71.00%, "
        + "uploaded = 512.50 MiB\n"
    static let prompt = "llama_moe_cache: ubatch  > 8: hits = 30, misses = 70 (0 on the CPU), hit rate = 30.00%, "
        + "uploaded = 64.00 MiB\n"
    static let largeBatches = "llama_moe_cache: large batches: 12 experts copied from the cache, 3.50 MiB\n"
    static let directReads = "llama_moe_cache: direct I/O: 576.50 MiB read\n"
    static let directReadsFailed = "llama_moe_cache: direct I/O: 1.00 MiB read, disabled after a failed read\n"
    static let borrowed = "llama_moe_cache: MTL0 compute buffer: 2 layers, 128 slots, filled 9 times\n"
    static let unknownClosing = "llama_moe_cache: ubatch <= 8: 710 of 1000 found\n"

    static let mebibyte = 1_048_576
    static let decodeCounts = ExpertCacheUse.Lookups(hits: 710, misses: 290, uploadedBytes: 1025 * mebibyte / 2)
    static let promptCounts = ExpertCacheUse.Lookups(hits: 30, misses: 70, uploadedBytes: 64 * mebibyte)
}

private typealias Text = ExpertCacheLogText

struct ExpertCacheLogLineTests {

    @Test(arguments: [
        (Text.allocated, .allocated(bytes: 4095 * Text.mebibyte / 2)),
        (Text.tooSmall, .uncachedLayers(3)),
        (Text.disabled, .disabled),
        (Text.graph, .splits(prompt: 82, decode: 6)),
        (Text.sameSplits, .splits(prompt: 82, decode: 82)),
        (Text.sameGraph, .splits(prompt: 82, decode: 82)),
        (Text.failed, .contextFailure("MoE cache is too small to hold the experts of one token")),
        (Text.decode, .decodeLookups(Text.decodeCounts)),
        (Text.prompt, .promptLookups(Text.promptCounts)),
        (Text.directReads, .directReads(bytes: 1153 * Text.mebibyte / 2, failed: false)),
        (Text.directReadsFailed, .directReads(bytes: Text.mebibyte, failed: true)),
        (Text.unknownClosing, .unreadClosing),
    ] as [(String, ExpertCacheLogLine)])
    func pinnedLinesAreRead(text: String, expected: ExpertCacheLogLine) {
        #expect(ExpertCacheLogLine(text) == expected)
    }

    @Test(arguments: [
        Text.group, Text.directOn, Text.reallocation, Text.largeBatches, Text.borrowed, "",
        "impl: MoE cache size: 2 GiB\n", "llama_context: n_ctx = 2048\n",
        "impl: MTL0: the MoE cache does not use the compute buffer: it has a size limit\n",
    ])
    func otherLinesSayNothing(text: String) {
        #expect(ExpertCacheLogLine(text) == nil)
    }

    private func reading(_ texts: String...) -> ExpertCacheReading {
        var reading = ExpertCacheReading()
        for line in texts.compactMap({ ExpertCacheLogLine($0) }) { reading.record(line) }
        return reading
    }

    @Test func allocationAloneIsNotUse() {
        let loaded = reading(Text.allocated, Text.tooSmall, Text.tooSmall, Text.graph)
        #expect(loaded.allocatedBytes == 4095 * Text.mebibyte / 2)
        #expect(loaded.uncachedLayers == 6, "one line per group of layers")
        #expect(loaded.isInDecodeGraph == true)
        #expect(loaded.outcome(freed: false) == .noData)
        #expect(loaded.outcome(freed: true) == .notUsed)
    }

    @Test func equalGraphsAreNotInTheDecodeGraph() {
        #expect(reading(Text.sameSplits).isInDecodeGraph == false)
        #expect(reading(Text.sameGraph).isInDecodeGraph == false)
        #expect(reading(Text.allocated).isInDecodeGraph == nil)
    }

    @Test func bothLookupLinesStayApart() {
        let closed = reading(Text.allocated, Text.decode, Text.prompt, Text.largeBatches, Text.directReads)
        #expect(closed.outcome(freed: true) == .used)
        #expect(closed.decodeLookups == Text.decodeCounts)
        #expect(closed.decodeLookups?.hitRate == 0.71)
        #expect(closed.promptLookups == Text.promptCounts)
        #expect(closed.directReadBytes == 1153 * Text.mebibyte / 2)
        #expect(!closed.directReadsFailed)
        #expect(reading(Text.directReadsFailed).directReadsFailed)
    }

    @Test func unknownTextIsUnconfirmed() {
        let changed = reading("impl: MoE cache size: 2 GiB\n")
        #expect(changed.allocatedBytes == nil)
        #expect(changed.outcome(freed: true) == .unconfirmed)
        #expect(reading(Text.allocated, Text.unknownClosing).outcome(freed: true) == .unconfirmed)
    }
}

// MARK: - Loads

/// Serialized: the variables belong to the process.
@Suite(.serialized)
struct ExpertCacheLoadTests {

    /// llama.cpp's side: the installed callback, and what a context saw when it was created.
    final class Engine: Sendable {
        struct State {
            var callback: ExpertCacheLog.Callback?
            var restores = 0
            var environments: [[String?]] = []
        }

        private let seen = Mutex(State())

        var restores: Int { seen.withLock { $0.restores } }
        var environments: [[String?]] { seen.withLock { $0.environments } }
        var hasCallback: Bool { seen.withLock { $0.callback != nil } }

        func install(_ callback: @escaping ExpertCacheLog.Callback) { seen.withLock { $0.callback = callback } }
        /// As a new `LlamaClient` does.
        func replaceCallback() { seen.withLock { $0.callback = nil } }
        func restore() {
            seen.withLock {
                $0.restores += 1
                $0.callback = nil
            }
        }

        func recordEnvironment() {
            let variables = ExpertCacheLoadTests.environment()
            seen.withLock { $0.environments.append(variables) }
        }

        func log(_ texts: [String], level: LlamaLogLevel = .info) {
            let callback = seen.withLock { $0.callback }
            for text in texts { callback?(level, text) }
        }
    }

    /// Calls `onFree` when freed. Its first `failingResets` decodes throw, or every prompt when `isDead`, so the core
    /// replaces it.
    final class FakeContext: GGUFTurnCache {
        struct Pieces: AsyncIteratorProtocol {
            mutating func next() async throws -> String? { nil }
        }

        private let onFree: () -> Void
        private var failingResets: Int
        private let isDead: Bool

        init(failingResets: Int = 0, isDead: Bool = false, onFree: @escaping () -> Void = {}) {
            self.failingResets = failingResets
            self.isDead = isDead
            self.onFree = onFree
        }

        deinit { onFree() }

        var position: Int32 { 0 }
        func removeCache(from start: Int32) -> Bool { false }
        func decode(text: String) throws {
            if isDead { throw LLMError.failedToDecode(reason: "batch decode failed") }
        }
        func clear() {}
        func resetSampling() {}
        func setSampling(temperature: Float, topP: Float) {}
        func pieces() -> Pieces { Pieces() }

        func decode() throws -> Int32 {
            guard failingResets == 0 else {
                failingResets -= 1
                throw LLMError.failedToDecode(reason: "batch decode failed")
            }
            return 0
        }
    }

    private typealias Core = GGUFTurnCore<FakeContext>

    private static let names = [ExpertCacheEnvironment.directReadsVariable, ExpertCacheEnvironment.warmupVariable]
    private static let missing = URL(fileURLWithPath: "/nonexistent/model.gguf")

    static func environment() -> [String?] { names.map(ExpertCacheEnvironment.value(of:)) }

    private let llama = Engine()
    private let store: ExpertCacheUseStore
    private let log: ExpertCacheLog
    private let direct: ExpertCacheOptions

    init() throws {
        let llama = llama
        store = ExpertCacheUseStore(defaults: MemoryDefaults())
        log = ExpertCacheLog(lastUse: store, install: { llama.install($0) }, restore: { llama.restore() })
        direct = try #require(ExpertCacheOptions(bytes: 2 << 30, reads: .direct))
        for name in Self.names { unsetenv(name) }
    }

    private func newLoad(_ id: String = "m") -> ExpertCacheLoad {
        ExpertCacheLoad(modelID: id, options: direct, log: log)
    }

    private func context(_ creation: [String] = [Text.allocated, Text.graph], closing: [String],
                         failingResets: Int = 0) -> FakeContext {
        let llama = llama
        llama.recordEnvironment()
        llama.log(creation)
        return FakeContext(failingResets: failingResets) { llama.log(closing) }
    }

    private func load(_ expertCache: ExpertCacheLoad?, makeContext: @escaping () throws -> FakeContext) async throws
        -> Core {
        try await Core.load(url: Self.missing, parameter: .default, reuse: .init(boundaries: []),
                            expertCache: expertCache) { _, _ in
            try makeContext()
        }
    }

    private func runTurn(on core: Core) async throws {
        let (events, sink) = AsyncThrowingStream<Core.Event, any Error>.makeStream()
        await core.run(.init(messages: [.user("Hi")], sampling: .greedy, maxTokens: 8,
                             renderer: .init(template: nil, tools: [])), into: sink)
        for try await _ in events {}
    }

    // MARK: Variables

    @Test(arguments: [(ExpertCacheOptions.ReadMode.automatic, nil), (.mapped, "0"), (.direct, "1")])
    func variablesFollowTheReadMode(reads: ExpertCacheOptions.ReadMode, value: String?) throws {
        let options = try #require(ExpertCacheOptions(bytes: 1, reads: reads))
        #expect(ExpertCacheEnvironment.withVariables(for: options) { Self.environment() } == [value, "0"])
        #expect(Self.environment() == [nil, nil])
    }

    @Test func variablesAreRestoredToTheirValues() throws {
        defer { Self.names.forEach { unsetenv($0) } }
        setenv(Self.names[0], "7", 1)
        setenv(Self.names[1], "1", 1)
        #expect(ExpertCacheEnvironment.withVariables(for: direct) { Self.environment() } == ["1", "1"],
                "a warm-up value already set wins")
        #expect(Self.environment() == ["7", "1"])

        setenv(Self.names[1], "", 1)
        #expect(throws: CancellationError.self) {
            try ExpertCacheEnvironment.withVariables(for: direct) {
                #expect(Self.environment() == ["1", "0"], "llama.cpp takes an empty value as unset")
                throw CancellationError()
            }
        }
        #expect(Self.environment() == ["7", ""])
    }

    @Test func loadWithoutACacheTouchesNothing() async throws {
        defer { unsetenv(Self.names[0]) }
        setenv(Self.names[0], "7", 1)
        var core: Core? = try await load(nil) { self.context(closing: []) }
        try await runTurn(on: #require(core))
        core = nil
        #expect(llama.environments == [["7", nil]])
        #expect(!llama.hasCallback)
        #expect(llama.restores == 0)
    }

    @Test func rebuiltContextGetsTheVariablesAgain() async throws {
        var resets = [1, 0]
        let core = try await load(newLoad()) { self.context(closing: [], failingResets: resets.removeFirst()) }
        #expect(Self.environment() == [nil, nil])
        try await runTurn(on: core)
        #expect(llama.environments == [["1", "0"], ["1", "0"]])
        #expect(Self.environment() == [nil, nil])
    }

    @Test func callbackInsideTheVariablesLockDoesNotDeadlock() {
        let done = DispatchSemaphore(value: 0)
        let (llama, load) = (llama, newLoad())
        Thread.detachNewThread {
            _ = try? load.creatingContext { llama.log([Text.allocated]) }
            done.signal()
        }
        #expect(done.wait(timeout: .now() + 10) == .success)
        #expect(load.reading.allocatedBytes != nil)
    }

    // MARK: Free memory

    private func newLoad(checkMemory: @escaping @Sendable () throws -> Void) -> ExpertCacheLoad {
        ExpertCacheLoad(modelID: "m", options: direct, log: log, checkMemory: checkMemory)
    }

    @Test func memoryIsCheckedOnceTheLoadBeforeHasItsContext() {
        let free = Mutex(8)
        let seen = Mutex<Int?>(nil)
        let (creating, done) = (DispatchSemaphore(value: 0), DispatchSemaphore(value: 0))
        let first = newLoad("first")
        let second = newLoad(checkMemory: {
            let now = free.withLock { $0 }
            seen.withLock { $0 = now }
        })
        Thread.detachNewThread {
            _ = try? first.creatingContext {
                creating.signal()
                Thread.sleep(forTimeInterval: 0.1)
                free.withLock { $0 = 1 }
            }
        }
        creating.wait()
        Thread.detachNewThread {
            _ = try? second.creatingContext {}
            done.signal()
        }
        #expect(done.wait(timeout: .now() + 10) == .success)
        #expect(seen.withLock { $0 } == 1)
    }

    @Test func rebuiltContextIsRefusedWithoutMemory() async throws {
        let checks = Mutex(0)
        let tooLarge = ExpertCacheError.tooLarge(requestedBytes: 2 << 30)
        let load = newLoad(checkMemory: {
            let count = checks.withLock { $0 += 1; return $0 }
            if count > 1 { throw tooLarge }
        })
        let core = try await self.load(load) { self.context(closing: [], failingResets: 1) }
        await #expect(throws: tooLarge) { try await runTurn(on: core) }
        #expect(llama.environments.count == 1, "no second context")
        #expect(Self.environment() == [nil, nil])
    }

    @Test func memoryForARebuildIsCheckedOnceTheDeadContextIsFreed() async throws {
        let freed = Mutex(0)
        let freedAtCheck = Mutex<[Int]>([])
        let load = newLoad(checkMemory: {
            let now = freed.withLock { $0 }
            freedAtCheck.withLock { $0.append(now) }
        })
        var dead = [true, false]
        let core = try await self.load(load) {
            FakeContext(isDead: dead.removeFirst()) { freed.withLock { $0 += 1 } }
        }
        try await runTurn(on: core)
        #expect(freedAtCheck.withLock { $0 } == [0, 1])
    }

    // MARK: Refusals

    @Test func refusedContextIsWrappedWithItsReason() async throws {
        let before = newLoad()
        var core: Core? = try await load(before) { self.context(closing: [Text.decode]) }
        _ = core
        core = nil
        let previous = try #require(store.value(for: "m"))

        await #expect(throws: ExpertCacheError.engineRefused(
            detail: "MoE cache is too small to hold the experts of one token")) {
            _ = try await load(newLoad()) {
                llama.log([Text.failed], level: .error)
                throw LLMError.invalidParameter(reason: "Failed to create context")
            }
        }
        #expect(llama.restores == 2)
        #expect(Self.environment() == [nil, nil])
        #expect(store.value(for: "m") == previous, "a refused load used nothing")

        await #expect(throws: ExpertCacheError.engineRefused(detail: nil)) {
            _ = try await load(newLoad("other")) { throw LLMError.invalidParameter(reason: "Failed to create context") }
        }
        #expect(store.value(for: "other") == nil)
    }

    @Test func badFileIsNotBlamedOnTheCache() async throws {
        do {
            _ = try await load(newLoad()) { throw LLMError.failedToLoad(reason: "Failed to load model from file") }
            Issue.record("the load must fail")
        } catch LLMError.failedToLoad {
            #expect(llama.restores == 1)
        }
    }

    @Test func disabledCacheIsRefusedAndItsContextFreed() async throws {
        weak var created: FakeContext?
        await #expect(throws: ExpertCacheError.engineRefused(
            detail: "no layer has all of its experts in CPU memory, MoE cache is disabled")) {
            _ = try await load(newLoad()) {
                let context = self.context([Text.disabled], closing: [])
                created = context
                return context
            }
        }
        #expect(created == nil)
        #expect(llama.restores == 1)
    }

    @MainActor
    @Test func toolFormatOfAnotherEngineIsRefused() async throws {
        let refusing = "{%- if tools %}{%- endif %}{%- for message in messages %}{%- if message.tool_calls %}"
            + "{{ raise_exception('no calls') }}{%- endif %}{{- message.content }}{%- endfor %}"
        let renderer = LlamaPromptRenderer(template: refusing, tools: [AnyLLMTool(IdleTool())])
        await #expect(throws: ExpertCacheError.toolFormat) {
            _ = try await GGUFTurnEngines.engine(url: Self.missing, parameter: .default, renderer: renderer,
                                                 expertCache: newLoad())
        }
        #expect(!llama.hasCallback)
        do {
            _ = try await GGUFTurnEngines.engine(url: Self.missing, parameter: .default, renderer: renderer)
            Issue.record("there is no file")
        } catch {
            #expect(!(error is ExpertCacheError))
        }
    }

    // MARK: Last use

    @Test func countsArriveWhenTheModelIsFreed() async throws {
        let load = newLoad()
        var core: Core? = try await self.load(load) {
            self.context(closing: [Text.decode, Text.prompt, Text.directReads])
        }
        #expect(load.reading.allocatedBytes == 4095 * Text.mebibyte / 2)
        #expect(store.value(for: "m")?.result == .noData, "an earlier load's counts must not pass for this one's")
        try await runTurn(on: #require(core))
        #expect(llama.restores == 0)

        // A constrained reply's client replaces the callback.
        llama.replaceCallback()
        core = nil
        let use = try #require(store.value(for: "m"))
        #expect(use.result == .used)
        #expect(use.options == direct)
        #expect(use.decodeLookups == Text.decodeCounts)
        #expect(use.promptLookups == Text.promptCounts)
        #expect(use.directReadBytes == 1153 * Text.mebibyte / 2)
        #expect(llama.restores == 1)
        #expect(!llama.hasCallback)
    }

    @Test func countsOfARebuiltContextAreAdded() async throws {
        var resets = [1, 0]
        let load = newLoad()
        var core: Core? = try await self.load(load) {
            self.context(closing: [Text.decode], failingResets: resets.removeFirst())
        }
        llama.replaceCallback()
        try await runTurn(on: #require(core))
        #expect(llama.environments.count == 2)
        #expect(load.reading.allocatedBytes == 4095 * Text.mebibyte / 2, "only the live context's")
        core = nil
        #expect(store.value(for: "m")?.decodeLookups?.hits == 1420)
        #expect(store.value(for: "m")?.decodeLookups?.hitRate == 0.71)
    }

    @Test func freedWithoutLookupsIsNotUsed() async throws {
        var core: Core? = try await load(newLoad()) { self.context(closing: [Text.directReads]) }
        _ = core
        core = nil
        #expect(store.value(for: "m")?.result == .notUsed)
    }

    @Test func contextStillInUseHasNoData() async throws {
        var kept: FakeContext?
        var core: Core? = try await load(newLoad()) {
            let context = self.context(closing: [Text.decode])
            kept = context
            return context
        }
        _ = core
        core = nil
        #expect(store.value(for: "m")?.result == .noData)
        _ = kept
        kept = nil
    }

    @Test func linesOfAnotherThreadAreNotThisLoads() {
        let (llama, load) = (llama, newLoad())
        let done = DispatchSemaphore(value: 0)
        _ = try? load.creatingContext {
            Thread.detachNewThread {
                llama.log([Text.allocated])
                done.signal()
            }
            #expect(done.wait(timeout: .now() + 10) == .success)
            llama.log([Text.graph])
        }
        #expect(load.reading.allocatedBytes == nil)
        #expect(load.reading.isInDecodeGraph == true)
    }

    @Test func linesGoToTheLoadOfTheirThread() async throws {
        let (one, other) = (newLoad("one"), newLoad("other"))
        var first: Core? = try await load(one) { self.context(closing: [Text.decode]) }
        var second: Core? = try await load(other) { self.context([Text.allocated], closing: []) }
        _ = (first, second)
        llama.log([Text.tooSmall])
        #expect(one.reading.isInDecodeGraph == true)
        #expect(other.reading.isInDecodeGraph == nil)
        #expect(one.reading.uncachedLayers + other.reading.uncachedLayers == 0, "this thread works on neither")

        first = nil
        #expect(llama.restores == 0, "the second load still needs the log")
        second = nil
        #expect(llama.restores == 1)
        #expect(store.value(for: "one")?.result == .used)
        #expect(store.value(for: "other")?.result == .notUsed)
    }
}

/// Leaves no preferences file behind.
private final class MemoryDefaults: UserDefaults {
    private let values = Mutex<[String: Data]>([:])

    override func data(forKey defaultName: String) -> Data? { values.withLock { $0[defaultName] } }
    override func set(_ value: Any?, forKey defaultName: String) {
        let data = value as? Data
        values.withLock { $0[defaultName] = data }
    }
}

private struct IdleTool: LLMTool {
    struct Arguments: Decodable, ToolSchemaGeneratable {
        static var argumentsSchema: LLMToolArgumentsSchema { [:] }
    }

    let name = "idle"
    let description = "Does nothing."

    func call(arguments: Arguments) async throws -> ToolOutput { ToolOutput(data: [:]) }
}

// MARK: - Refusals before the load

@MainActor
struct ExpertCacheSupportTests {
    private let folder: SparseGGUFFolder
    private let inkling: Model
    private let roomy: HardwareProfile

    init() throws {
        folder = try SparseGGUFFolder()
        let file = folder.root.appendingPathComponent("inkling.gguf")
        let (bytes, size) = try InklingFixture.file()
        try bytes.write(to: file)
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: size)
        try handle.close()
        inkling = try #require(Model.from(.localFile(file)))
            .withExpertCache(ExpertCacheOptions(bytes: 1 << 30))
        roomy = HardwareProfile(totalMemoryGB: 64, availableMemoryGB: 48, deviceName: "test")
    }

    @Test func onlyTheSimulatorIsBlamedBeforeTheSize() throws {
        let huge = inkling.withExpertCache(ExpertCacheOptions(bytes: 1 << 50))
        func refusal(_ model: Model, _ placement: GGUFExpertPlacement, onSimulator: Bool = false) -> ExpertCacheError? {
            ModelManager.memoryRefusal(for: model, experts: placement, profile: roomy, onSimulator: onSimulator)
                as? ExpertCacheError
        }
        #expect(refusal(inkling, .cpu) == nil)
        #expect(refusal(huge, .cpu) == .tooLarge(requestedBytes: 1 << 50))
        #expect(refusal(huge, .cpu, onSimulator: true) == .unavailableHere)
        #expect(refusal(huge, .automatic) == nil, "fits whole, so the option is ignored")
        #expect(refusal(huge, .automatic, onSimulator: true) == nil)

        let qwen = try folder.model(of: Qwen4Fixture.set()).withExpertCache(ExpertCacheOptions(bytes: 1 << 30))
        #expect(refusal(qwen, .cpu) == nil)
        #expect(refusal(qwen, .cpu, onSimulator: true) == .unavailableHere)
    }

    @Test func loadRefusesALoopedModelOnlyForItsSize() async throws {
        let sized = try #require(inkling.withLocalHeaderMetadata())
        let model = sized.withLocalExpertFootprint() ?? sized
        let backend = LlamaCppBackend(model: model, experts: .cpu)
        #expect(backend.allocatesExpertCache, "precondition: the option is not ignored")
        await HardwareProfile.$availableMemoryReaderOverride.withValue({ 2 << 30 }) {
            await #expect(throws: ExpertCacheError.tooLarge(requestedBytes: 1 << 30)) {
                try await backend.load { _ in }
            }
        }
        #expect(!backend.isLoaded)
    }
}
