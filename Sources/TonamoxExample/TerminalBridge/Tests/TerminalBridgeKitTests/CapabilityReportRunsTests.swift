import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct CapabilityReportRunsTests {
    private typealias Fixtures = EnvironmentFixtures

    @Test func unreferencedRunsArePrunedOnInitAndDecode() throws {
        let report = Fixtures.report(runs: [Fixtures.run("a"), Fixtures.run("z", offset: 30), Fixtures.run("a")])
        #expect(report.runs.map(\.id) == ["a"])
        var object = try Fixtures.json(report)
        let stray = try Fixtures.json(Fixtures.run("z", offset: 30))
        object["runs"] = try #require(object["runs"] as? [Any]) + [stray]
        let decoded = try Fixtures.decode(CapabilityReport.self, from: object)
        #expect(decoded.runs.map(\.id) == ["a"])
    }

    @Test func reusedRowsKeepTheirRunAndOnlyReferencedRunsStay() throws {
        let saved = Fixtures.report(runs: [Fixtures.run("a")])
        let settings = CapabilityRunSettings(temperature: 0.2, reasoning: "auto:512", answerLength: 400,
                                             environmentFingerprint: Fixtures.gguf().fingerprint)
        let plan = CapabilityReusePlan(probeIDs: Fixtures.ids, level: Fixtures.level, saved: saved, settings: settings)
        #expect(plan.isEmpty)
        #expect(plan.reused.values.allSatisfy { $0.runID == "a" })
        // A second session reruns one row; the first session's run stays for the rows it still owns.
        let rerun = Fixtures.ids[0]
        let rows = Fixtures.ids.map { id in
            id == rerun ? ProbeResult(probeID: id, state: .passed, reason: "", seconds: 1).inRun("b") : plan.reused[id]
        }.compactMap { $0 }
        let next = CapabilityReport(modelKey: saved.modelKey, modelTitle: saved.modelTitle, level: Fixtures.level,
                                    temperature: 0.2, reasoning: "auto:512", answerLength: 400, date: .now,
                                    results: rows,
                                    runs: saved.runs + [Fixtures.run("b", offset: 600), Fixtures.run("c")])
        #expect(next.runs.map(\.id) == ["a", "b"])
        #expect(next.run(of: next.results[0])?.id == "b")
        #expect(next.run(of: next.results[1])?.id == "a")
        #expect(next.latestEnvironment == next.run(withID: "b")?.environment)
    }

    @Test func differentEngineVersionsMakeAMixedReport() {
        let report = Fixtures.report(
            runs: [Fixtures.run("a"), Fixtures.run("b", Fixtures.gguf(engineVersion: "b13000"), offset: 60)], split: 3)
        #expect(report.hasMixedEnvironments)
        let first = report.runs[0].environment
        #expect(first.identityDifferences(from: report.runs[1].environment) == [.engineVersion])
    }

    @Test func volatileFieldsNeverMakeAMixedReport() {
        var other = Fixtures.gguf()
        other.appMemoryLimitBytes = 3_000_000_000
        other.contextRequested = 4096
        other.lowPowerModeAtStart = true
        other.topP = 0.8
        let report = Fixtures.report(runs: [Fixtures.run("a"), Fixtures.run("b", other, offset: 60)], split: 3)
        #expect(report.runs.count == 2)
        #expect(!report.hasMixedEnvironments)
        #expect(Fixtures.gguf().fingerprint == other.fingerprint)
    }

    @Test func identityFieldsUnknownOnOneSideDoNotDiffer() {
        var unknown = Fixtures.gguf()
        unknown.engineBinaryUUID = nil
        unknown.osBuild = nil
        #expect(Fixtures.gguf().identityDifferences(from: unknown).isEmpty)
        var mlx = InferenceEnvironment(engine: "mlx")
        mlx.engineVersion = "3.31.3"
        mlx.repoID = "mlx-community/Qwen3-4B-4bit"
        #expect(Fixtures.gguf().identityDifferences(from: mlx) == [.engine, .model])
    }

    @Test func binaryUUIDsAreComparedOnlyOnTheSameOS() {
        var mac = Fixtures.gguf()
        mac.osName = "macOS"
        mac.engineBinaryUUID = "7F7C9B90-0000-0000-0000-000000000000"
        #expect(!Fixtures.gguf().identityDifferences(from: mac).contains(.engineBinary))
        var rebuilt = Fixtures.gguf()
        rebuilt.engineBinaryUUID = "CDFD5EBE-0000-0000-0000-000000000000"
        #expect(Fixtures.gguf().identityDifferences(from: rebuilt) == [.engineBinary])
    }

    @Test func validatingAndJudgingKeepRuns() {
        let report = Fixtures.report(runs: [Fixtures.run("a")])
        let probeID = Fixtures.ids[0]
        #expect(report.validating(probeID, on: Fixtures.start).runs == report.runs)
        let judgment = ClaudeJudgment(verdict: .correcta, formattingOnly: false, reason: "r", judgeModel: "m",
                                      date: Fixtures.start)
        let judged = report.judging(probeID, with: judgment)
        #expect(judged.result(for: probeID)?.secondOpinion == judgment)
        #expect(judged.runs == report.runs)
        #expect(judged.result(for: probeID)?.runID == "a")
    }

    @Test func archiveRoundTripKeepsRuns() throws {
        let report = Fixtures.report(runs: [Fixtures.run("a"), Fixtures.run("b", offset: 60)], split: 2)
        let archive = try #require(CapabilityReportArchive.encode([report.modelKey: [report.level.rawValue: report]]))
        let decoded = CapabilityReportArchive.decode(v2: archive, legacy: nil)
        #expect(decoded[report.modelKey]?[report.level.rawValue] == report)
    }
}
