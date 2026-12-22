import Foundation
import Synchronization
import Testing
@testable import TonamoxCore

/// Expected values were produced by running the frozen `g1.py` functions (`normalise`, `wilson`, `report`) with
/// `python3 -I` on the same inputs.
@Suite("Labelled classification runner (g1.py in Swift)")
struct LabelledClassificationTests {
    static let setJSON = """
        {"tasks": {"sentiment": {"definition": "Feeling of the text.", "labels": ["positive", "negative", "neutral"]},
                   "shell": {"definition": "What the command does.", "labels": ["safe", "destructive"]}},
         "items": [{"task": "sentiment", "text": "I love it.", "gold": "positive"},
                   {"task": "shell", "text": "rm -rf /tmp/x", "gold": "destructive"},
                   {"task": "sentiment", "text": "It broke.", "gold": "negative"}]}
        """

    static func set() throws -> ClassificationSet {
        try ClassificationSet(data: Data(setJSON.utf8))
    }

    static func reply(_ content: String, reasoning: String? = nil, finish: String = "stop",
                      status: Int = 200, headers: [String: String] = [:]) -> WorkerHTTPResponse {
        var message: [String: Any] = ["role": "assistant", "content": content]
        if let reasoning { message["reasoning_content"] = reasoning }
        let object: [String: Any] = ["choices": [["message": message, "finish_reason": finish]],
                                     "usage": ["prompt_tokens": 40, "completion_tokens": 2]]
        let body = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
        return WorkerHTTPResponse(status: status, headers: headers, body: body)
    }

    static func error(_ status: Int, code: String, retryAfter: String? = nil) -> WorkerHTTPResponse {
        let body = Data(#"{"error":{"message":"x","type":"t","code":"\#(code)"}}"#.utf8)
        return WorkerHTTPResponse(status: status, headers: retryAfter.map { ["retry-after": $0] } ?? [:], body: body)
    }

    // MARK: - normalise and validity

    @Test(arguments: [
        ("  Positive. ", "positive"), ("**Negative**", "negative"), ("\"neutral\"", "neutral"),
        ("“safe”", "safe"), ("Destructive!", "destructive"), ("re-quest", "re-quest"),
        ("Label: greeting", "label greeting"), ("(question)", "question"),
        ("  \u{a0}complaint\u{3000}", "complaint"), ("\u{1c}network\u{1f}", "network"),
        ("`privileged`", "privileged"), ("Positive .", "positive"),
        ("Safe\n", "safe"), ("NEUTRAL;", "neutral"), ("a b", "a b"), ("", ""),
    ])
    func normaliseMatchesG1(_ answer: String, _ expected: String) {
        #expect(ClassificationSpec.normalise(answer) == expected)
    }

    @Test func validNeedsNoReasoningStopAndAListedLabel() {
        let labels = ["positive", "negative"]
        #expect(ClassificationSpec.isValid(reasoning: nil, finishReason: "stop", label: "positive", labels: labels))
        #expect(ClassificationSpec.isValid(reasoning: "", finishReason: "stop", label: "positive", labels: labels))
        #expect(!ClassificationSpec.isValid(reasoning: "hmm", finishReason: "stop", label: "positive", labels: labels))
        #expect(!ClassificationSpec.isValid(reasoning: nil, finishReason: "length", label: "positive", labels: labels))
        #expect(!ClassificationSpec.isValid(reasoning: nil, finishReason: nil, label: "positive", labels: labels))
        #expect(!ClassificationSpec.isValid(reasoning: nil, finishReason: "stop", label: "neutral", labels: labels))
    }

    @Test func aJobWithReasoningIsAnsweredButInvalid() async throws {
        let set = try Self.set()
        let runner = ClassificationRunner { _ in Self.reply("positive", reasoning: "thinking") }
        let job = try await runner.job(set.items[0], model: "m", set: set) { _ in }
        #expect(job.failed == false)
        #expect(job.label == "positive")
        #expect(job.valid == false)
        #expect(job.correct == false)
        #expect(job.reasoning == true)
    }

    @Test func theRequestBodyIsG1s() throws {
        let set = try Self.set()
        let body = try ClassificationSpec.body(model: "m", item: set.items[1], task: try #require(set.tasks["shell"]))
        let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(object["reasoning_effort"] as? String == "none")
        #expect(object["temperature"] as? Int == 0)
        #expect(object["max_tokens"] as? Int == 16)
        #expect(object["stream"] as? Bool == false)
        let messages = try #require(object["messages"] as? [[String: String]])
        #expect(messages.first?["content"] == ClassificationSpec.system)
        #expect(messages.last?["content"]
            == "Task: What the command does.\nLabels: safe, destructive\nText: rm -rf /tmp/x\nLabel:")
    }

    @Test(arguments: [("1", true), ("\"x\"", true), ("[1]", true), ("{\"a\": 1}", true), ("true", true),
                      ("0", false), ("false", false), ("[]", false), ("{}", false), ("\"\"", false),
                      ("null", false)])
    func reasoningCountsWhateverPythonFindsTruthy(_ json: String, _ reasoning: Bool) async throws {
        let set = try Self.set()
        let body = #"{"choices":[{"message":{"content":"positive","reasoning_content":"#
            + json + #"},"finish_reason":"stop"}]}"#
        let runner = ClassificationRunner { _ in WorkerHTTPResponse(status: 200, headers: [:], body: Data(body.utf8)) }
        let job = try await runner.job(set.items[0], model: "m", set: set) { _ in }
        #expect(job.reasoning == reasoning)
        #expect(job.valid == !reasoning)
    }

    // MARK: - rate limit

    @Test func aHugeRetryAfterIsCappedAtAnHour() async throws {
        let set = try Self.set()
        let slept = Mutex<[Duration]>([])
        let runner = ClassificationRunner(send: { _ in Self.error(429, code: "rate_limited", retryAfter: "1e17") },
                                          sleep: { duration in slept.withLock { $0.append(duration) } })
        let job = try await runner.job(set.items[0], model: "m", set: set) { _ in }
        #expect(job.waited == 4 * ClassificationSpec.maxRetryAfter)
        #expect(slept.withLock { $0 } == Array(repeating: .seconds(3600), count: 4))
    }

    @Test func aRateLimitWaitIsCountedApartFromWallTime() async throws {
        let set = try Self.set()
        let calls = Mutex(0)
        let slept = Mutex<[Duration]>([])
        let runner = ClassificationRunner(send: { _ in
            let call = calls.withLock { $0 += 1; return $0 }
            return call == 2 ? Self.error(429, code: "rate_limited", retryAfter: "7") : Self.reply("positive")
        }, sleep: { duration in slept.withLock { $0.append(duration) } })
        let log = try await runner.run(set, model: "m", side: "a", label: .quickCheck, runs: 1)
        let first = try #require(log.jobs.first)
        #expect(first.waited == 7)
        #expect(first.status == 200)
        #expect(first.correct == true)
        #expect(slept.withLock { $0 } == [.seconds(7)])
        let end = try #require(log.runEnds.first)
        #expect(end.rateLimitWait == 7)
        #expect(end.wall < 1)
    }

    @Test func fourRateLimitsFailTheJobAfterFourWaits() async throws {
        let set = try Self.set()
        let slept = Mutex<[Duration]>([])
        let runner = ClassificationRunner(send: { _ in Self.error(429, code: "rate_limited") },
                                          sleep: { duration in slept.withLock { $0.append(duration) } })
        let job = try await runner.job(set.items[0], model: "m", set: set) { _ in }
        #expect(job.failed)
        #expect(job.status == 429)
        #expect(job.waited == 240)
        #expect(slept.withLock { $0.count } == 4)
    }

    @Test func serverBusyIsNotRetried() async throws {
        let set = try Self.set()
        let calls = Mutex(0)
        let runner = ClassificationRunner(send: { _ in
            calls.withLock { $0 += 1 }
            return Self.error(429, code: "server_busy", retryAfter: "5")
        }, sleep: { _ in Issue.record("no wait expected") })
        let job = try await runner.job(set.items[0], model: "m", set: set) { _ in }
        #expect(job.failed)
        #expect(job.status == 429)
        #expect(job.waited == 0)
        #expect(calls.withLock { $0 } == 1)
    }

    // MARK: - set and label

    @Test func aG1RunWithAnotherSetIsRefusedBeforeAnyRequest() async throws {
        let set = try Self.set()
        #expect(!set.isRegisteredG1)
        let runner = ClassificationRunner { _ in
            Issue.record("no request expected")
            return Self.reply("positive")
        }
        await #expect(throws: ClassificationRunError.notRegisteredSet(set.sha)) {
            try await runner.run(set, model: "m", side: "a", label: .g1, runs: 1)
        }
        let log = try await ClassificationRunner { _ in Self.reply("positive") }
            .run(set, model: "m", side: "a", label: .quickCheck, runs: 1)
        #expect(log.meta?.label == .quickCheck)
        #expect(log.meta?.setSHA == set.sha)
    }

    @Test func theSetSHAIsTheFirstSixteenHexDigitsOfSHA256() {
        #expect(ClassificationSet.shortSHA(Data("abc".utf8)) == "ba7816bf8f01cfea")
    }

    @Test func aSetWithoutTheWarmUpTaskIsRefused() {
        let text = #"{"tasks":{"shell":{"definition":"d","labels":["safe"]}},"#
            + #""items":[{"task":"shell","text":"ls","gold":"safe"}]}"#
        let data = Data(text.utf8)
        #expect(throws: ClassificationSetError.unknownTask("sentiment")) { try ClassificationSet(data: data) }
    }

    // MARK: - cancellation

    @Test func cancellingStopsTheRunWithoutRecordingAFailure() async throws {
        let set = try Self.set()
        let calls = Mutex(0)
        let runner = ClassificationRunner { _ in
            calls.withLock { $0 += 1 }
            try await Task.sleep(for: .seconds(30))
            return Self.reply("positive")
        }
        let task = Task { try await runner.run(set, model: "m", side: "a", label: .quickCheck, runs: 3) }
        try await Task.sleep(for: .milliseconds(100))
        task.cancel()
        let result = await task.result
        #expect(throws: CancellationError.self) { try result.get() }
        #expect(calls.withLock { $0 } == 1)
    }

    @Test func aCancelledSendEndsTheJobInsteadOfFailingIt() async throws {
        let set = try Self.set()
        let runner = ClassificationRunner { _ in
            // A cancelled tunnel surfaces as a transport error, not as CancellationError.
            try? await Task.sleep(for: .seconds(30))
            throw WorkerHTTPError.transport("ECANCELED")
        }
        let task = Task { try await runner.job(ClassificationSpec.warmUp, model: "m", set: set) { _ in } }
        try await Task.sleep(for: .milliseconds(100))
        task.cancel()
        let result = await task.result
        #expect(throws: CancellationError.self) { try result.get() }
    }

    // MARK: - JSONL lines

    @Test func onlyPythonsLineBreaksEndALine() throws {
        // g1.py writes U+0085, U+2028 and U+2029 raw inside strings; Python reads them as part of the line.
        let meta = #"{"meta": {"side": "s", "model": "m", "set_sha": "abc", "runs": 1, "items": 1}}"#
        let job = "{\"run\": 1, \"i\": 0, \"task\": \"t\", \"gold\": \"g\", \"failed\": false, "
            + "\"answer\": \"a\u{2028}b\u{85}c\u{2029}\", \"label\": \"x\", \"valid\": false}"
        let end = #"{"run_end": 1, "wall": 1.5, "elapsed": 1.5, "rate_limit_wait": 0}"#
        let log = try ClassificationSideLog.parse(meta + "\r\n" + job + "\r" + end + "\n")
        #expect(log.jobs.count == 1)
        #expect(log.jobs.first?.answer == "a\u{2028}b\u{85}c\u{2029}")
        #expect(log.runEnds.map(\.wall) == [1.5])
    }

    // MARK: - report

    @Test(arguments: [
        (0, 0, 0.0, 0.0), (0, 10, 0.0, 0.278), (10, 10, 0.722, 1.0), (120, 150, 0.729, 0.856),
        (135, 150, 0.842, 0.938), (5, 10, 0.237, 0.763), (1, 3, 0.061, 0.792), (8, 10, 0.49, 0.943),
    ])
    func wilsonMatchesG1(_ successes: Int, _ count: Int, _ low: Double, _ high: Double) {
        let interval = ClassificationReport.wilson(successes, count)
        #expect(interval.low == low)
        #expect(interval.high == high)
    }

    @Test func pythonRoundingIsHalfEvenOnTheExactValue() {
        #expect(ClassificationSpec.round(0.125, 2) == 0.12)
        #expect(ClassificationSpec.round(0.8, 4) == 0.8)
        #expect(ClassificationSpec.round(2.675, 2) == 2.67)
    }

    /// A side log with `runs` finished runs over `items` items: `correct[r]` right, `failed[r]` failed.
    static func log(side: String, sha: String = "abc", items: Int, walls: [Double], correct: [Int],
                    failed: [Int]) -> ClassificationSideLog {
        var log = ClassificationSideLog(meta: ClassificationMeta(side: side, model: "m", setSHA: sha,
                                                                 runs: walls.count, items: items,
                                                                 label: .quickCheck))
        for (offset, wall) in walls.enumerated() {
            log.jobs += (0..<items).map { index in
                job(run: offset + 1, index: index, correct: index < correct[offset],
                    failed: index >= items - failed[offset])
            }
            log.runEnds.append(ClassificationRunEnd(run: offset + 1, wall: wall, elapsed: wall, rateLimitWait: 0))
        }
        return log
    }

    static func job(run: Int, index: Int, correct: Bool, failed: Bool) -> ClassificationJob {
        var job = ClassificationJob(task: "sentiment", gold: "positive")
        job.run = run
        job.index = index
        job.failed = failed
        if !failed {
            job.label = correct ? "positive" : "negative"
            job.valid = true
            job.correct = correct
        }
        return job
    }

    static func gate(side: ClassificationSideLog, reference: ClassificationSideLog) throws -> ClassificationGate {
        try ClassificationReport.compare(side: ClassificationSideSummary(side),
                                         reference: ClassificationSideSummary(reference)).gate
    }

    @Test func exactlyHalfTheReferenceTimePasses() throws {
        let reference = Self.log(side: "ref", items: 10, walls: [10, 10, 10], correct: [9, 9, 9], failed: [0, 0, 0])
        let half = Self.log(side: "s", items: 10, walls: [5, 4, 9], correct: [9, 9, 9], failed: [0, 0, 0])
        let over = Self.log(side: "s", items: 10, walls: [5.01, 5.01, 1], correct: [9, 9, 9], failed: [0, 0, 0])
        #expect(try Self.gate(side: half, reference: reference).timeAtMostHalf)
        #expect(try !Self.gate(side: over, reference: reference).timeAtMostHalf)
    }

    @Test func exactlyEightyPercentPasses() throws {
        let reference = Self.log(side: "ref", items: 10, walls: [10], correct: [8], failed: [0])
        let eighty = Self.log(side: "s", items: 10, walls: [1], correct: [8], failed: [0])
        let seventy = Self.log(side: "s", items: 10, walls: [1], correct: [7], failed: [0])
        #expect(try Self.gate(side: eighty, reference: reference).accuracyAtLeast80)
        #expect(try !Self.gate(side: seventy, reference: reference).accuracyAtLeast80)
    }

    @Test func exactlyFivePointsBelowTheReferencePasses() throws {
        let reference = Self.log(side: "ref", items: 20, walls: [10], correct: [18], failed: [0])
        let five = Self.log(side: "s", items: 20, walls: [1], correct: [17], failed: [0])
        let ten = Self.log(side: "s", items: 20, walls: [1], correct: [16], failed: [0])
        #expect(try Self.gate(side: five, reference: reference).accuracyWithin5Points)
        #expect(try !Self.gate(side: ten, reference: reference).accuracyWithin5Points)
    }

    @Test func threeFailedPassesAndAMedianOfThreeAndAHalfDoesNot() throws {
        let reference = Self.log(side: "ref", items: 10, walls: [10, 10], correct: [5, 5], failed: [0, 0])
        let three = Self.log(side: "s", items: 10, walls: [1, 1], correct: [5, 5], failed: [3, 3])
        let more = Self.log(side: "s", items: 10, walls: [1, 1], correct: [5, 5], failed: [3, 4])
        #expect(try Self.gate(side: three, reference: reference).failedAtMost3)
        let summary = try ClassificationSideSummary(more)
        #expect(summary.failedMedian == 3.5)
        #expect(try !Self.gate(side: more, reference: reference).failedAtMost3)
    }

    @Test func theMedianCorrectCountRoundsHalfToEvenForWilson() throws {
        // Medians 7.5 and 8.5 both round to 8 in Python.
        let low = try ClassificationSideSummary(Self.log(side: "s", items: 10, walls: [1, 1], correct: [7, 8],
                                                         failed: [0, 0]))
        let high = try ClassificationSideSummary(Self.log(side: "s", items: 10, walls: [1, 1], correct: [8, 9],
                                                          failed: [0, 0]))
        #expect(low.accuracyMedian == 0.75)
        #expect(low.accuracyCI95 == [0.49, 0.943])
        #expect(high.accuracyCI95 == [0.49, 0.943])
    }

    @Test func agreementCountsTwoFailedJobsAsAgreeing() throws {
        let reference = Self.log(side: "ref", items: 4, walls: [1], correct: [2], failed: [1])
        let side = Self.log(side: "s", items: 4, walls: [1], correct: [1], failed: [1])
        let comparison = try ClassificationReport.compare(side: ClassificationSideSummary(side),
                                                          reference: ClassificationSideSummary(reference))
        // Labels: ref [positive, positive, negative, nil], side [positive, negative, negative, nil].
        #expect(comparison.agreement == 0.75)
    }

    @Test func differentSetsAreNotCompared() throws {
        let reference = try ClassificationSideSummary(Self.log(side: "r", sha: "aaa", items: 2, walls: [1],
                                                               correct: [1], failed: [0]))
        let side = try ClassificationSideSummary(Self.log(side: "s", sha: "bbb", items: 2, walls: [1],
                                                          correct: [1], failed: [0]))
        #expect(throws: ClassificationReportError.differentSet(reference: "aaa", side: "bbb")) {
            try ClassificationReport.compare(side: side, reference: reference)
        }
    }

    @Test func aRunWithoutItsEndLineIsLeftOut() throws {
        var log = Self.log(side: "s", items: 2, walls: [3, 4], correct: [2, 0], failed: [0, 0])
        log.runEnds.removeLast()
        let summary = try ClassificationSideSummary(log)
        #expect(summary.runs == 1)
        #expect(summary.wallMedian == 3)
    }

    @Test func theJSONLinesReadBackTheSame() async throws {
        let set = try Self.set()
        let runner = ClassificationRunner { _ in Self.reply("Positive.") }
        let log = try await runner.run(set, model: "m", side: "a", label: .quickCheck, runs: 2)
        let parsed = try ClassificationSideLog.parse(try log.jsonLines())
        #expect(parsed == log)
        let summary = try ClassificationSideSummary(parsed)
        #expect(summary.perRun.map(\.correct) == [1, 1])
        #expect(summary.perRun.map(\.invalid) == [1, 1])
        #expect(summary.firstRunLabels == ["positive", "positive", "positive"])
    }
}
