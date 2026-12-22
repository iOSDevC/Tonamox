import Foundation
import Synchronization
import Testing
@testable import TonamoxCore

@Suite("Labelled classification comparison: order, title, side names, export")
struct LabelledClassificationComparisonTests {
    static func set() throws -> ClassificationSet {
        try LabelledClassificationTests.set()
    }

    final class Calls: Sendable {
        let count = Mutex(0)
    }

    static func target(_ name: String, calls: Calls? = nil,
                       send: @escaping @Sendable () throws -> WorkerHTTPResponse = {
                           LabelledClassificationTests.reply("positive")
                       }) -> ClassificationComparisonRun.Target {
        ClassificationComparisonRun.Target(name: name, model: "m", runner: ClassificationRunner { _ in
            calls?.count.withLock { $0 += 1 }
            return try send()
        })
    }

    static func outcome(measured: String = "blue", reference: Bool = true, label: ClassificationRunLabel = .quickCheck,
                        sha: String = "abc") throws -> ClassificationOutcome {
        let log = LabelledClassificationTests.log(side: measured, sha: sha, items: 2, walls: [1], correct: [1],
                                                  failed: [0])
        let side = try ClassificationSideResult(name: measured, log: log)
        guard reference else { return ClassificationOutcome(label: label, setSHA: sha, measured: side) }
        let referenceLog = LabelledClassificationTests.log(side: "mac", sha: sha, items: 2, walls: [4],
                                                           correct: [2], failed: [0])
        let referenceSide = try ClassificationSideResult(name: "mac", log: referenceLog)
        return ClassificationOutcome(label: label, setSHA: sha, measured: side, reference: referenceSide,
                                     comparison: try ClassificationReport.compare(side: side.summary,
                                                                                  reference: referenceSide.summary))
    }

    // MARK: - order

    @Test func aReferenceThatIsNotReadyStopsTheRunBeforeTheMeasuredSide() async throws {
        let calls = Calls()
        await #expect(throws: ClassificationReferenceError(message: LocalServe.message(for: WorkerFailure.noModels))) {
            try await ClassificationComparisonRun.run(try Self.set(), label: .quickCheck, runs: 1,
                                                      measured: Self.target("blue", calls: calls),
                                                      reference: { throw WorkerFailure.noModels })
        }
        #expect(calls.count.withLock { $0 } == 0)
    }

    @Test func aReferenceFailingAfterTheMeasuredSideKeepsItsLog() async throws {
        // Transport errors become failed jobs; only an error outside a job (here the rate-limit wait) ends a run.
        let failing = ClassificationRunner(send: { _ in
            LabelledClassificationTests.error(429, code: "rate_limited", retryAfter: "1")
        }, sleep: { _ in throw WorkerHTTPError.timedOut })
        let outcome = try await ClassificationComparisonRun.run(
            try Self.set(), label: .quickCheck, runs: 1, measured: Self.target("blue"),
            reference: { ClassificationComparisonRun.Target(name: "mac", model: "m", runner: failing) })
        #expect(outcome.measured.log.jobs.count == 3)
        #expect(outcome.reference == nil)
        #expect(outcome.comparison == nil)
        #expect(outcome.referenceProblem == "«tonamox serve» no respondió a tiempo.")
    }

    @Test func referenceErrorsAreWordedForTonamoxServe() {
        let text = ClassificationComparisonRun.describeReference(WorkerHTTPError.timedOut)
        #expect(text == "«tonamox serve» no respondió a tiempo.")
        #expect(ClassificationComparisonRun.describeReference(WorkerFailure.keyNotRequired).contains("tonamox serve"))
    }

    @Test func bothSidesRunAndAreCompared() async throws {
        let outcome = try await ClassificationComparisonRun.run(
            try Self.set(), label: .quickCheck, runs: 1, measured: Self.target("blue"),
            reference: { Self.target("mac") })
        #expect(outcome.reference?.name == "mac")
        #expect(outcome.comparison?.agreement == 1)
        #expect(outcome.referenceProblem == nil)
    }

    @Test func cancellingDuringTheReferenceIsACancellationNotAProblem() async throws {
        let set = try Self.set()
        let slow = ClassificationComparisonRun.Target(name: "mac", model: "m", runner: ClassificationRunner { _ in
            try? await Task.sleep(for: .seconds(30))
            throw WorkerHTTPError.transport("ECANCELED")
        })
        let task = Task {
            try await ClassificationComparisonRun.run(set, label: .quickCheck, runs: 1, measured: Self.target("blue"),
                                                      reference: { slow })
        }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        let result = await task.result
        #expect(throws: CancellationError.self) { try result.get() }
    }

    // MARK: - title

    @Test func g1NeedsTheLabelTheRegisteredSetAReferenceAndParity() {
        let sha = ClassificationSet.registeredG1SHA
        let g1 = ClassificationRunLabel.g1.title
        let quick = ClassificationRunLabel.quickCheckTitle
        #expect(ClassificationOutcome.title(label: .g1, setSHA: sha, hasReference: true, parity: "ev") == g1)
        #expect(ClassificationOutcome.title(label: .g1, setSHA: sha, hasReference: false, parity: "ev") == quick)
        #expect(ClassificationOutcome.title(label: .g1, setSHA: sha, hasReference: true, parity: nil) == quick)
        #expect(ClassificationOutcome.title(label: .g1, setSHA: "abc", hasReference: true, parity: "ev") == quick)
        #expect(ClassificationOutcome.title(label: .quickCheck, setSHA: sha, hasReference: true, parity: "ev") == quick)
    }

    @Test func aPhoneOnlyOutcomeIsAQuickCheck() throws {
        let outcome = try Self.outcome(reference: false, label: .g1, sha: ClassificationSet.registeredG1SHA)
        #expect(outcome.title == ClassificationRunLabel.quickCheckTitle)
    }

    // MARK: - side names

    @Test(arguments: ["iphone-spark", "iphone_apple.2", "B1"])
    func usableSideNames(_ name: String) {
        #expect(ClassificationSideName.problem(name) == nil)
        #expect(ClassificationSideName.usable(name) == name)
    }

    @Test(arguments: ["", "mac", "MAC", "Mac", "a/b", "../x", ".hidden", "año", "a b", "a:b",
                      String(repeating: "x", count: 41)])
    func refusedSideNames(_ name: String) {
        #expect(ClassificationSideName.problem(name) != nil)
        #expect(ClassificationSideName.usable(name) == ClassificationSideName.fallback)
    }

    // MARK: - export

    static func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "tnx export \(UUID().uuidString.prefix(8))",
                                                                   directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func exportWritesBothSidesAndTheReport() throws {
        let directory = try Self.directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let outcome = try Self.outcome()
        try ClassificationExport.write(outcome, to: directory)
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false)).sorted()
        #expect(names == ["g1-blue.jsonl", "g1-mac.jsonl", "report.json"])
        let text = try String(contentsOf: directory.appending(path: "g1-blue.jsonl"), encoding: .utf8)
        #expect(try ClassificationSideLog.parse(text) == outcome.measured.log)
    }

    @Test func anExistingFileStopsTheExportBeforeAnyWrite() throws {
        let directory = try Self.directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data("keep".utf8).write(to: directory.appending(path: "report.json"))
        #expect(throws: ClassificationExport.Failure.exists("report.json")) {
            try ClassificationExport.write(try Self.outcome(), to: directory)
        }
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
        #expect(names == ["report.json"])
    }

    @Test func aMeasuredSideNamedLikeTheReferenceIsRefusedBeforeAnyWrite() throws {
        let directory = try Self.directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(throws: ClassificationExport.Failure.self) {
            try ClassificationExport.write(try Self.outcome(measured: "Mac"), to: directory)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false)).isEmpty)
    }

    @Test func duplicateNamesAreRefusedEvenWhenTheSideNameCheckPasses() throws {
        // A reference not named `mac` cannot come from the run, but the file list is checked on its own.
        let log = LabelledClassificationTests.log(side: "blue", items: 2, walls: [1], correct: [1], failed: [0])
        let side = try ClassificationSideResult(name: "blue", log: log)
        let twin = try ClassificationSideResult(name: "BLUE", log: log)
        let outcome = ClassificationOutcome(label: .quickCheck, setSHA: "abc", measured: side, reference: twin)
        #expect(throws: ClassificationExport.Failure.duplicate("g1-BLUE.jsonl")) {
            try ClassificationExport.files(for: outcome)
        }
    }
}
