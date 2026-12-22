import Foundation
import XCTest
@testable import TonamoxCore

final class RunTraceTests: XCTestCase {

    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("Run Trace \(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("task export", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder.deletingLastPathComponent())
    }

    private func exportedLines(_ trace: RunTrace) throws -> [[String: Any]] {
        let export = try RunTraceExporter().export(trace, to: folder)
        let data = try Data(contentsOf: export.stepsFile)
        return try data.split(separator: 0x0A).map { slice in
            try XCTUnwrap(JSONSerialization.jsonObject(with: Data(slice)) as? [String: Any])
        }
    }

    func testLineNumbersAreMonotonicFromOne() throws {
        var trace = RunTrace()
        trace.recordTask(goal: "Compare two libraries")
        trace.recordStep("draft", origin: .local(engine: "GGUF"), text: "A looks faster.")
        trace.recordLLMCall(stepID: "draft", engine: "GGUF", systemPrompt: "Be brief.", source: .cache)
        trace.recordVerdict(stepID: "draft", rating: .good)
        XCTAssertEqual(trace.lines.map(\.n), [1, 2, 3, 4])
        let lines = try exportedLines(trace)
        XCTAssertEqual(lines.compactMap { $0["n"] as? Int }, [1, 2, 3, 4])
        XCTAssertEqual(lines.compactMap { $0["kind"] as? String }, ["task", "step", "llm", "verdict"])
        XCTAssertTrue(lines.allSatisfy { $0["t"] is String })
    }

    func testLLMLinesCarryCallIDEngineAndSystemPrompt() throws {
        var trace = RunTrace()
        let first = trace.recordLLMCall(
            stepID: "draft", engine: "MLX qwen", systemPrompt: "You are a careful reviewer.",
            source: .engine(ledgerRecordID: nil, usage: nil))
        let second = trace.recordLLMCall(
            stepID: "draft", engine: "MLX qwen", systemPrompt: "You are a careful reviewer.", source: .cache)
        XCTAssertNotEqual(first, second)
        let lines = try exportedLines(trace)
        XCTAssertEqual(lines.map { $0["callID"] as? String }, [first.uuidString, second.uuidString])
        XCTAssertEqual(lines.map { $0["systemPrompt"] as? String },
                       ["You are a careful reviewer.", "You are a careful reviewer."])
        XCTAssertEqual(lines.map { $0["engine"] as? String }, ["MLX qwen", "MLX qwen"])
        XCTAssertEqual(lines.map { $0["stepID"] as? String }, ["draft", "draft"])
    }

    func testUsageKeyIsOmittedWhenNil() throws {
        var trace = RunTrace()
        trace.recordLLMCall(stepID: "a", engine: "Claude", systemPrompt: nil,
                            source: .engine(ledgerRecordID: UUID(), usage: nil))
        trace.recordLLMCall(stepID: "b", engine: "Claude", systemPrompt: nil,
                            source: .engine(ledgerRecordID: UUID(),
                                            usage: TokenUsage(inputTokens: 120, outputTokens: 0)))
        let lines = try exportedLines(trace)
        XCTAssertNil(lines[0]["usage"])
        let usage = try XCTUnwrap(lines[1]["usage"] as? [String: Any])
        XCTAssertEqual(usage["inputTokens"] as? Int, 120)
        XCTAssertEqual(usage["outputTokens"] as? Int, 0)
        XCTAssertNil(usage["reasoningTokens"])
    }

    func testCacheHitIsWrittenFromCacheWithoutLedgerID() throws {
        var trace = RunTrace()
        let ledgerID = UUID()
        trace.recordLLMCall(stepID: "s", engine: "Venice", systemPrompt: "p",
                            source: .engine(ledgerRecordID: ledgerID, usage: TokenUsage(inputTokens: 9, outputTokens: 3)))
        trace.recordLLMCall(stepID: "s", engine: "Venice", systemPrompt: "p", source: .cache)
        let lines = try exportedLines(trace)
        XCTAssertEqual(lines[0]["fromCache"] as? Bool, false)
        XCTAssertEqual(lines[0]["ledgerRecordID"] as? String, ledgerID.uuidString)
        XCTAssertEqual(lines[1]["fromCache"] as? Bool, true)
        XCTAssertNil(lines[1]["ledgerRecordID"])
        XCTAssertNil(lines[1]["usage"])
        XCTAssertNotNil(lines[1]["callID"])
    }

    func testExportMasksEmailKeyAndIPv4InPastedTerminalEntry() throws {
        var trace = RunTrace()
        let pasted = """
        $ curl -H "Authorization: Bearer abcdefghijklmnop1234" http://192.168.1.20:8080/v1
        owner: dev.person@example.org key sk-ABCDEFGHIJKLMNOP1234 version 1.2.3.4.5
        """
        trace.recordStep(nil, origin: .tool(name: "terminal"), text: pasted)
        trace.recordLLMCall(stepID: "s", engine: "LAN 10.0.0.7", systemPrompt: "Server at 10.0.0.7",
                            source: .cache)
        trace.recordVerdict(stepID: "s", rating: .partial, note: "mail me at a.b@example.com")
        let export = try RunTraceExporter().export(trace, to: folder)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))
        let steps = try String(contentsOf: export.stepsFile, encoding: .utf8)
        let review = try String(contentsOf: export.reviewFile, encoding: .utf8)
        for secret in ["dev.person@example.org", "sk-ABCDEFGHIJKLMNOP1234", "192.168.1.20", "10.0.0.7",
                       "abcdefghijklmnop1234", "a.b@example.com"] {
            XCTAssertFalse(steps.contains(secret), secret)
            XCTAssertFalse(review.contains(secret), secret)
        }
        XCTAssertTrue(steps.contains("[REDACTED_EMAIL]"))
        XCTAssertTrue(steps.contains("[REDACTED_KEY]"))
        XCTAssertTrue(steps.contains("[REDACTED_IPV4]"))
        XCTAssertTrue(steps.contains("1.2.3.4.5"), "a five-part version is not an address")
        // The note is masked in steps.jsonl and in review.json.
        XCTAssertEqual(export.maskedCount, 8)
        // The in-memory trace keeps the original text; only the export is masked.
        XCTAssertTrue(trace.lines.contains { line in
            if case let .step(event) = line.event { return event.text.contains("192.168.1.20") }
            return false
        })
    }

    func testEgressLineCarriesManifestAndConsent() throws {
        let entries = [
            TaskEntry(id: TaskEntryID(1), origin: .user, labels: .trustedShareable, text: "Compare A and B.",
                      estimatedTokens: 4, stepID: nil, derivedFrom: [], egress: []),
            TaskEntry(id: TaskEntryID(2), origin: .local(engine: "GGUF"), labels: .trustedShareable,
                      text: "A is faster.", estimatedTokens: 3, stepID: "draft", derivedFrom: [TaskEntryID(1)],
                      egress: []),
        ]
        let target = RemoteTarget(provider: TraceStubProvider(), modelID: "stub", contextLength: 8192, origin: .cloud)
        let plan = try EgressPlanBuilder().build(
            entries: entries, question: "Which one?", target: target, policy: EscalationPolicy().forTaskEgress)
        var trace = RunTrace()
        trace.recordEgress(stepID: "review", plan: plan, consent: .declined)
        let line = try XCTUnwrap(exportedLines(trace).first)
        XCTAssertEqual(line["kind"] as? String, "egress")
        XCTAssertEqual(line["consent"] as? String, "declined")
        XCTAssertEqual(line["redactionEnabled"] as? Bool, true)
        let manifest = try XCTUnwrap(line["manifest"] as? [[String: Any]])
        XCTAssertEqual(manifest.count, 2)
        XCTAssertEqual(manifest.map { $0["disposition"] as? String }, ["whole", "whole"])
        XCTAssertEqual(manifest.map { $0["sentTokens"] as? Int }, plan.manifest.map(\.sentTokens))
        let destination = try XCTUnwrap(line["destination"] as? [String: Any])
        XCTAssertEqual(destination["modelID"] as? String, "stub")
        XCTAssertEqual(line["stepID"] as? String, "review")
        XCTAssertEqual(manifest.map { $0["entryID"] as? Int }, [1, 2])
    }

    func testReviewHoldsLatestVerdictPerStep() throws {
        var trace = RunTrace()
        trace.recordVerdict(stepID: "draft", rating: .good)
        trace.recordVerdict(stepID: "review", rating: .partial, note: "too long")
        trace.recordVerdict(stepID: "draft", rating: .bad, note: "wrong library")
        XCTAssertEqual(trace.verdicts.map(\.stepID), ["draft", "review"])
        XCTAssertEqual(trace.verdicts.map(\.outcome), [.bad, .partial])
        let export = try RunTraceExporter().export(trace, to: folder)
        let review = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: export.reviewFile)) as? [String: Any])
        XCTAssertEqual(review["taskID"] as? String, trace.taskID.uuidString)
        let verdicts = try XCTUnwrap(review["verdicts"] as? [[String: Any]])
        XCTAssertEqual(verdicts.map { $0["stepID"] as? String }, ["draft", "review"])
        XCTAssertEqual(verdicts.map { $0["verdict"] as? String }, ["bad", "partial"])
        XCTAssertEqual(verdicts.first?["note"] as? String, "wrong library")
        let lines = try exportedLines(trace)
        XCTAssertEqual(lines.filter { $0["kind"] as? String == "verdict" }.count, 3)
    }

    func testExportedLinesDecodeBackToTheTrace() throws {
        var trace = RunTrace()
        let date = Date(timeIntervalSince1970: 1_780_000_000)
        trace.recordTask(goal: "Plan the release", at: date)
        trace.recordStep("draft", origin: .web(source: "Brave"), text: "Line one\nLine \"two\"",
                         entryID: TaskEntryID(3), at: date)
        trace.recordLLMCall(stepID: "draft", engine: "GGUF", systemPrompt: nil,
                            source: .engine(ledgerRecordID: nil, usage: TokenUsage(inputTokens: 5, outputTokens: 7)),
                            at: date)
        trace.recordVerdict(stepID: "draft", rating: .good, at: date)
        let export = try RunTraceExporter().export(trace, to: folder)
        XCTAssertEqual(export.maskedCount, 0)
        let decoded = try RunTraceExporter.decodeLines(Data(contentsOf: export.stepsFile))
        XCTAssertEqual(decoded, trace.lines)
    }

    func testFractionalTimesSurviveTheRoundTrip() throws {
        var trace = RunTrace()
        let date = Date(timeIntervalSince1970: 1_780_000_000.123_456)
        trace.recordTask(goal: "Plan the release", at: date)
        trace.recordVerdict(stepID: "draft", rating: .good, at: date)
        let export = try RunTraceExporter().export(trace, to: folder)
        let decoded = try RunTraceExporter.decodeLines(Data(contentsOf: export.stepsFile))
        XCTAssertEqual(decoded, trace.lines)
        XCTAssertEqual(try XCTUnwrap(decoded.first).t.timeIntervalSince1970, date.timeIntervalSince1970,
                       accuracy: 0.001)
        let review = try String(contentsOf: export.reviewFile, encoding: .utf8)
        XCTAssertTrue(review.contains(".123Z"), review)
    }

    func testIPv4BeforeASentencePeriodIsMasked() {
        let masked = RunTraceExporter().mask("Connected to 10.0.0.7. Then ping 192.168.1.20.")
        XCTAssertEqual(masked.text, "Connected to [REDACTED_IPV4]. Then ping [REDACTED_IPV4].")
        XCTAssertEqual(masked.count, 2)
        XCTAssertEqual(RunTraceExporter().mask("version 1.2.3.4.5").count, 0)
    }

    func testTokensSplitByEscapesOrInvisibleCharactersAreMasked() throws {
        var trace = RunTrace()
        let pasted = "$ env | grep TOKEN\nTOKEN=ghp_\u{1B}[01;31mABCDEFGHIJKLMNOPQRSTUVWX\u{1B}[0m\n"
            + "owner alice\u{200B}@corp.example"
        trace.recordStep(nil, origin: .tool(name: "terminal"), text: pasted)
        let export = try RunTraceExporter().export(trace, to: folder)
        let steps = try String(contentsOf: export.stepsFile, encoding: .utf8)
        XCTAssertFalse(steps.contains("ABCDEFGHIJKLMNOPQRSTUVWX"), steps)
        XCTAssertFalse(steps.contains("corp.example"), steps)
        XCTAssertEqual(export.maskedCount, 2)
    }
}

private struct TraceStubProvider: RemoteLLMProvider {
    let id = "test.trace-stub"
    let displayName = "Stub"
    let retentionNote = "test"

    func stream(_ request: RemoteRequest) -> AsyncThrowingStream<RemoteEvent, Error> {
        AsyncThrowingStream { $0.finish(throwing: URLError(.notConnectedToInternet)) }
    }
}
