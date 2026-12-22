import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct CapabilityReuseTests {
    private static let level = CapabilityLevel.basico
    private static let ids = level.probes.map(\.id)
    private static let settings = CapabilityRunSettings(temperature: 0.2, reasoning: "auto:512", answerLength: 400)

    private static func saved(
        temperature: Double = 0.2,
        version: Int? = nil,
        reasoning: String? = "auto:512",
        answerLength: Int? = 400,
        rows: [String: Double] = [:],
        state: ProbeRunState = .failed,
        legacy: Bool = false,
        dropping dropped: Set<String> = []
    ) -> CapabilityReport {
        let results = ids.filter { !dropped.contains($0) }.map { id in
            ProbeResult(probeID: id, state: state, reason: "r", seconds: 1, reply: "x")
                .produced(at: legacy ? nil : rows[id] ?? temperature)
        }
        return CapabilityReport(modelKey: "mlx:q", modelTitle: "Q", level: level, batteryVersion: version,
                                temperature: temperature, reasoning: reasoning, answerLength: answerLength,
                                date: Date(timeIntervalSince1970: 1_800_000_000), results: results)
    }

    private static func plan(_ saved: CapabilityReport?, settings: CapabilityRunSettings = settings,
                             reusingSaved: Bool = true) -> CapabilityReusePlan {
        CapabilityReusePlan(probeIDs: ids, level: level, saved: saved, settings: settings, reusingSaved: reusingSaved)
    }

    @Test func sameTemperatureIsReused() {
        let plan = Self.plan(Self.saved())
        #expect(plan.isEmpty)
        #expect(Set(plan.reused.keys) == Set(Self.ids))
        #expect(plan.reused.values.allSatisfy { $0.temperature == 0.2 })
    }

    @Test func differentTemperatureRunsAgain() {
        let plan = Self.plan(Self.saved(), settings: CapabilityRunSettings(temperature: 0.7, reasoning: "auto:512",
                                                                           answerLength: 400))
        #expect(plan.reused.isEmpty)
        #expect(plan.toRun == Self.ids)
    }

    @Test func rowsRetriedAtAnotherTemperatureFollowTheirOwn() {
        let retried = Self.ids[1]
        let saved = Self.saved(rows: [retried: 0.7])
        #expect(saved.hasMixedTemperatures)
        #expect(Self.plan(saved).toRun == [retried])
        let atRetry = Self.plan(saved, settings: CapabilityRunSettings(temperature: 0.7, reasoning: "auto:512",
                                                                       answerLength: 400))
        #expect(Set(atRetry.reused.keys) == [retried])
        #expect(atRetry.toRun == Self.ids.filter { $0 != retried })
    }

    @Test func differentLengthOrReasoningRunsAgain() {
        #expect(Self.plan(Self.saved(answerLength: 800)).toRun == Self.ids)
        #expect(Self.plan(Self.saved(answerLength: nil)).toRun == Self.ids)
        #expect(Self.plan(Self.saved(reasoning: "off")).toRun == Self.ids)
        #expect(Self.plan(Self.saved(reasoning: nil)).toRun == Self.ids)
    }

    @Test func olderBatteryVersionRunsAgain() {
        let older = Self.saved(version: Self.level.version - 1)
        #expect(!older.isComparable)
        #expect(Self.plan(older).toRun == Self.ids)
    }

    @Test func missingResultOrReportRunsAgain() {
        let missing = Self.ids[0]
        let plan = Self.plan(Self.saved(dropping: [missing]))
        #expect(plan.toRun == [missing])
        #expect(plan.reused[missing] == nil)
        #expect(Self.plan(nil).toRun == Self.ids)
    }

    @Test func timedOutRowsRunAgain() {
        #expect(Self.plan(Self.saved(state: .timedOut)).toRun == Self.ids)
    }

    @Test func legacyRowsWithoutTemperatureAreReusedOnlyWhenPassed() {
        #expect(Self.plan(Self.saved(state: .failed, legacy: true)).toRun == Self.ids)
        #expect(Self.plan(Self.saved(state: .unrecognised, legacy: true)).toRun == Self.ids)
        let passed = Self.plan(Self.saved(state: .passed, legacy: true))
        #expect(passed.isEmpty)
        #expect(passed.reused.values.allSatisfy { $0.temperature == 0.2 })
        let noTemperature = CapabilityRunSettings(temperature: nil, reasoning: "auto:512", answerLength: 400)
        #expect(Self.plan(Self.saved(legacy: true), settings: noTemperature).isEmpty)
    }

    @Test func presetWithoutTemperatureReusesRegardlessOfTheSlider() {
        let noTemperature = CapabilityRunSettings(temperature: nil, reasoning: "auto:512", answerLength: 400)
        #expect(Self.plan(Self.saved(temperature: 0.7), settings: noTemperature).isEmpty)
    }

    @Test func rowsFromAnotherEnvironmentRunAgain() {
        let saved = EnvironmentFixtures.report(
            runs: [EnvironmentFixtures.run("a"),
                   EnvironmentFixtures.run("b", EnvironmentFixtures.gguf(appBuild: "41"), offset: 60)], split: 2)
        let settings = CapabilityRunSettings(temperature: 0.2, reasoning: "auto:512", answerLength: 400,
                                             environmentFingerprint: EnvironmentFixtures.gguf().fingerprint)
        let plan = Self.plan(saved, settings: settings)
        #expect(Set(plan.reused.keys) == Set(Self.ids.prefix(2)))
        #expect(plan.toRun == Array(Self.ids.dropFirst(2)))
        var newer = EnvironmentFixtures.gguf()
        newer.engineVersion = "b13000"
        let upgraded = CapabilityRunSettings(temperature: 0.2, reasoning: "auto:512", answerLength: 400,
                                             environmentFingerprint: newer.fingerprint)
        #expect(Self.plan(saved, settings: upgraded).toRun == Self.ids)
    }

    @Test func rowsWithoutARunStillMatchAnyEnvironment() {
        let settings = CapabilityRunSettings(temperature: 0.2, reasoning: "auto:512", answerLength: 400,
                                             environmentFingerprint: EnvironmentFixtures.gguf().fingerprint)
        #expect(Self.plan(Self.saved(), settings: settings).isEmpty)
        let saved = EnvironmentFixtures.report(
            runs: [EnvironmentFixtures.run("a", EnvironmentFixtures.gguf(deviceModel: "iPhone17,1"))])
        #expect(Self.plan(saved).isEmpty)
    }

    @Test func rowsFromAnotherExpertCacheRunAgain() {
        let off = EnvironmentFixtures.gguf()
        let direct = off.requestingExpertCache(bytes: 2 << 30, reads: "direct")
        let others = [off, off.requestingExpertCache(bytes: 3 << 30, reads: "direct"),
                      off.requestingExpertCache(bytes: 2 << 30, reads: "mapped")]
        let toRun = { (environment: InferenceEnvironment, current: InferenceEnvironment) in
            Self.plan(EnvironmentFixtures.report(runs: [EnvironmentFixtures.run("a", environment)]),
                      settings: CapabilityRunSettings(temperature: 0.2, reasoning: "auto:512", answerLength: 400,
                                                      environmentFingerprint: current.fingerprint)).toRun
        }
        for other in others {
            #expect(toRun(other, direct) == Self.ids)
            #expect(toRun(direct, other) == Self.ids)
        }
        let loaded = direct.loggingExpertCache(allocatedBytes: 2 << 30, inDecodeGraph: true)
        #expect(toRun(loaded, direct).isEmpty)
    }

    @Test func rowsSavedBeforeTheExpertCacheMatchOff() throws {
        let object = try EnvironmentFixtures.json(EnvironmentFixtures.gguf())
        let old = try EnvironmentFixtures.decode(InferenceEnvironment.self, from: object)
        let saved = EnvironmentFixtures.report(runs: [EnvironmentFixtures.run("a", old)])
        let settings = CapabilityRunSettings(temperature: 0.2, reasoning: "auto:512", answerLength: 400,
                                             environmentFingerprint: EnvironmentFixtures.gguf().fingerprint)
        #expect(Self.plan(saved, settings: settings).isEmpty)
    }

    @Test func rowsOfAnotherExpertCacheAreNotContinued() {
        let off = EnvironmentFixtures.gguf()
        let mapped = off.requestingExpertCache(bytes: 2 << 30, reads: "mapped")
        let direct = off.requestingExpertCache(bytes: 2 << 30, reads: "direct")
        let first: Set = [Self.ids[0]]
        let every = Set(Self.ids)
        for ran in [off, mapped, direct] {
            let report = EnvironmentFixtures.report(runs: [EnvironmentFixtures.run("a", ran)])
            for current in [off, mapped, direct] {
                #expect(report.canContinue(in: current.fingerprint, repeating: first) == (ran == current))
                #expect(report.canContinue(in: current.fingerprint, repeating: every), "no row stays")
            }
            #expect(report.canContinue(in: nil, repeating: first), "an engine without an environment")
        }
        #expect(EnvironmentFixtures.report(runs: []).canContinue(in: mapped.fingerprint, repeating: first))
    }

    @Test func rowsWithoutAGradeNeverBlockContinuing() {
        let off = EnvironmentFixtures.gguf()
        let mapped = off.requestingExpertCache(bytes: 2 << 30, reads: "mapped")
        func report(_ state: ProbeRunState) -> CapabilityReport {
            CapabilityReport(modelKey: "k", modelTitle: "Q", level: Self.level, temperature: 0.2, reasoning: nil,
                             answerLength: 400, date: EnvironmentFixtures.start,
                             results: Self.ids.map {
                                 ProbeResult(probeID: $0, state: state, reason: "", seconds: nil).inRun("a")
                             }, runs: [EnvironmentFixtures.run("a", mapped)])
        }
        for state in [ProbeRunState.notRun, .error, .notApplicable] {
            #expect(report(state).canContinue(in: off.fingerprint, repeating: []))
        }
        for state in [ProbeRunState.passed, .failed, .timedOut] {
            #expect(!report(state).canContinue(in: off.fingerprint, repeating: []))
        }
    }

    @Test func repeatAllIgnoresSavedResults() {
        let plan = Self.plan(Self.saved(), reusingSaved: false)
        #expect(plan.reused.isEmpty)
        #expect(plan.toRun == Self.ids)
    }

    @Test func rowsWithoutAnOutcomeAreNeverReused() {
        let results = Self.ids.map { ProbeResult(probeID: $0, state: .notRun, reason: "", seconds: nil) }
        let saved = CapabilityReport(modelKey: "mlx:q", modelTitle: "Q", level: Self.level, temperature: 0.2,
                                     reasoning: "auto:512", answerLength: 400, date: .now, results: results)
        #expect(Self.plan(saved).toRun == Self.ids)
    }

    @Test func otherLevelIsNotReused() {
        let other = CapabilityReport(modelKey: "mlx:q", modelTitle: "Q", level: .terminal, temperature: 0.2,
                                     reasoning: "auto:512", answerLength: 400, date: .now, results: [])
        #expect(Self.plan(other).toRun == Self.ids)
    }

    @Test func reportsSavedBeforePerRowTemperatureDecodeWithTheReportsOwn() throws {
        let json = #"{"modelKey":"k","modelTitle":"A","level":"nivel1","batteryVersion":1,"temperature":0.2,"#
            + #""date":800000000,"results":[{"probeID":"a","state":"passed","reason":""}]}"#
        let report = try JSONDecoder().decode(CapabilityReport.self, from: Data(json.utf8))
        let row = try #require(report.results.first)
        #expect(row.temperature == nil)
        #expect(report.temperature(of: row) == 0.2)
        #expect(!report.hasMixedTemperatures)
        let encoded = try #require(String(data: JSONEncoder().encode(row), encoding: .utf8))
        #expect(!encoded.contains("temperature"))
        let roundTrip = try JSONDecoder().decode(ProbeResult.self, from: JSONEncoder().encode(row.produced(at: 0.7)))
        #expect(roundTrip.temperature == 0.7)
    }

    @Test func mixedTemperaturesStayTruthfulInExports() throws {
        let saved = Self.saved(rows: [Self.ids[0]: 0.7])
        let others = Self.ids.count - 1
        #expect(TemperatureText.reportValue(saved) == "mixta: 0,2 (\(others) pruebas), 0,7 (1 prueba)")
        #expect(TemperatureText.mixedNote(saved)?.hasPrefix("Temperatura mixta: 0,2") == true)
        #expect(TemperatureText.reportValue(Self.saved()) == "0,2")
        #expect(TemperatureText.mixedNote(Self.saved()) == nil)
        #expect(CapabilityComparisonCSV.temperatureCell(saved) == "0.2;0.7")
        #expect(CapabilityComparisonCSV.temperatureCell(Self.saved()) == "0.2")
        #expect(CapabilityExport.settingsLines(saved).contains("Temperatura: mixta: 0,2 (\(others) pruebas), 0,7 (1 prueba)"))
        #expect(CapabilityPDFContent.settingsLines(saved).last?.hasPrefix("Temperatura: mixta") == true)
        let compared = CapabilityComparison.differingSettings(
            CapabilityPDFContent.comparedModels([[Self.saved()], [saved]]), level: Self.level)
        #expect(compared == [.temperature])
    }

    @Test func reuseCopy() {
        #expect(TemperatureText.reuseSummary(reused: 5, toRun: 1, temperature: 0.2)
            == "Se conservan 5 resultados guardados a temperatura 0,2; se ejecuta 1 prueba.")
        #expect(TemperatureText.reuseSummary(reused: 1, toRun: 3, temperature: nil)
            == "Se conserva 1 resultado guardado; se ejecutan 3 pruebas.")
        #expect(TemperatureText.nothingToRun(temperature: 0.4).contains("a temperatura 0,4"))
        #expect(TemperatureText.nothingToRun(temperature: 0.4).contains("«Repetir todas»"))
        #expect(TemperatureText.reusedRow(0.7) == "Resultado guardado, a temperatura 0,7: no se repite.")
        #expect(CapabilityText.header(levels: [.basico], answerTokens: 400, temperature: 0.5)
            .contains("· temperatura 0,5 ·"))
        #expect(CapabilityText.header(levels: [.basico], answerTokens: 400, temperature: nil)
            .contains("· temperatura no aplica ·"))
    }
}
