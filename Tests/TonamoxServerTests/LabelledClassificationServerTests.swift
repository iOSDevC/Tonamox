import Foundation
import Network
import Synchronization
import Testing
@testable import TonamoxCore
@testable import TonamoxServer
import TonamoxTestSupport

/// The labelled-classification runner against a real server with a scripted model. The set is synthetic: the
/// gold set of the reference classification run (G1) is not in the repository.
@Suite("Labelled classification over HTTP", .serialized)
@MainActor
struct LabelledClassificationServerTests {
    static let setJSON = """
        {"tasks": {"sentiment": {"definition": "Feeling of the text.", "labels": ["positive", "negative", "neutral"]},
                   "intent": {"definition": "What the writer wants.", "labels": ["question", "request"]}},
         "items": [{"task": "sentiment", "text": "I love it.", "gold": "positive"},
                   {"task": "intent", "text": "Can you help?", "gold": "question"},
                   {"task": "sentiment", "text": "It broke.", "gold": "negative"}]}
        """

    private static func runner(_ harness: ServerHarness, sleep: @escaping ClassificationRunner.Sleep = {
        try await Task.sleep(for: $0)
    }) -> ClassificationRunner {
        let port = harness.port
        let key = harness.secret
        let api = WorkerAPI(http: WorkerHTTPClient(hostPort: port, timeout: .seconds(10))) {
            try await RawHTTPClient.connected(port: port).connection
        }
        return ClassificationRunner(send: { try await api.chatCompletion(body: $0, apiKey: key) }, sleep: sleep)
    }

    @Test func aSyntheticSetRunsEndToEnd() async throws {
        let model = ScriptedChatModel(pieces: ["Positive", "."])
        let harness = try await ServerHarness.started(model: model)
        defer { Task { await harness.server.stop() } }
        let set = try ClassificationSet(data: Data(Self.setJSON.utf8))
        let log = try await Self.runner(harness).run(set, model: "scripted", side: "test", label: .quickCheck, runs: 2)

        #expect(log.warmUp?.status == 200)
        #expect(log.jobs.count == 6)
        #expect(log.jobs.allSatisfy { $0.status == 200 && $0.finish == "stop" && $0.reasoning == false })
        #expect(log.jobs.map(\.label) == Array(repeating: "positive", count: 6))
        #expect(log.jobs.map(\.correct) == [true, false, false, true, false, false])
        #expect(log.jobs.map(\.valid) == [true, false, true, true, false, true])
        #expect(log.jobs.first?.promptTokens == 5)
        let request = try #require(model.requests.last)
        #expect(request.maxTokens == ClassificationSpec.maxTokens)
        #expect(request.stream == false)

        let summary = try ClassificationSideSummary(ClassificationSideLog.parse(try log.jsonLines()))
        #expect(summary.runs == 2)
        #expect(summary.accuracyMedian == 0.3333)
        #expect(summary.invalidMedian == 1)
        await harness.server.stop()
    }

    @Test func theServersRateLimitIsWaitedOutAndCountedApart() async throws {
        let harness = try await ServerHarness.started(model: ScriptedChatModel(pieces: ["positive"])) {
            $0.limits.chatRequestsPerMinute = 1
        }
        defer { Task { await harness.server.stop() } }
        let set = try ClassificationSet(data: Data(Self.setJSON.utf8))
        let slept = Mutex<[Duration]>([])
        let runner = Self.runner(harness) { duration in slept.withLock { $0.append(duration) } }
        let warm = try await runner.job(ClassificationSpec.warmUp, model: "scripted", set: set) { _ in }
        let limited = try await runner.job(set.items[0], model: "scripted", set: set) { _ in }

        #expect(warm.status == 200)
        #expect(limited.status == 429)
        #expect(limited.failed)
        #expect(limited.waited == 240)
        #expect(slept.withLock { $0 } == Array(repeating: .seconds(60), count: 4))
        #expect((limited.seconds ?? 99) < 5)
        await harness.server.stop()
    }

    // MARK: - Parity check with g1.py (opt-in)

    private nonisolated static let environment = ProcessInfo.processInfo.environment

    /// Opt-in: runs the runner against a `tonamox serve --scripted` started by hand. TONAMOX_G1_PARITY_PORT,
    /// _KEY_FILE (the scratch server's header file), _SET, _OUT (JSONL written here), _SIDE, _MODEL, _RUNS.
    @Test(.enabled(if: environment["TONAMOX_G1_PARITY_PORT"] != nil))
    func parityRunAgainstTonamoxServe() async throws {
        let env = Self.environment
        let port = try #require(env["TONAMOX_G1_PARITY_PORT"].flatMap(UInt16.init))
        let key = try LocalServe.readKey(at: URL(filePath: try #require(env["TONAMOX_G1_PARITY_KEY_FILE"])))
        let set = try ClassificationSet.load(from: URL(filePath: try #require(env["TONAMOX_G1_PARITY_SET"])))
        let api = WorkerAPI(http: WorkerHTTPClient(hostPort: port, timeout: ClassificationSpec.timeout)) {
            try await LocalServe.connect(port: port)
        }
        let models = try await api.models(apiKey: key)
        let model = env["TONAMOX_G1_PARITY_MODEL"] ?? models.first?.id ?? ""
        try #require(models.contains { $0.id == model })
        let runner = ClassificationRunner { try await api.chatCompletion(body: $0, apiKey: key) }
        let log = try await runner.run(set, model: model, side: env["TONAMOX_G1_PARITY_SIDE"] ?? "swift",
                                       label: set.isRegisteredG1 ? .g1 : .quickCheck,
                                       runs: env["TONAMOX_G1_PARITY_RUNS"].flatMap(Int.init) ?? 1)
        let out = URL(filePath: try #require(env["TONAMOX_G1_PARITY_OUT"]))
        try Data(try log.jsonLines().utf8).write(to: out)
    }

    /// Opt-in: the Swift report over `g1-<side>.jsonl` files in TONAMOX_G1_REPORT_DIR, written to _OUT, for the
    /// script to compare with `g1.py report` on the same files. _REFERENCE names the reference, _SIDES the others.
    @Test(.enabled(if: environment["TONAMOX_G1_REPORT_DIR"] != nil))
    func parityReportOverJSONLFiles() throws {
        let env = Self.environment
        let directory = URL(filePath: try #require(env["TONAMOX_G1_REPORT_DIR"]), directoryHint: .isDirectory)
        let summary: (String) throws -> ClassificationSideSummary = { side in
            let text = try String(contentsOf: directory.appending(path: "g1-\(side).jsonl"), encoding: .utf8)
            return try ClassificationSideSummary(ClassificationSideLog.parse(text))
        }
        let reference = try summary(try #require(env["TONAMOX_G1_REPORT_REFERENCE"]))
        let sides = try #require(env["TONAMOX_G1_REPORT_SIDES"]).split(separator: ",").map(String.init)
        let comparisons = try sides.map {
            try ClassificationReport.compare(side: try summary($0), reference: reference)
        }
        let json = try ClassificationReport.json(reference: reference, comparisons: comparisons)
        try json.write(to: URL(filePath: try #require(env["TONAMOX_G1_REPORT_OUT"])))
    }
}
