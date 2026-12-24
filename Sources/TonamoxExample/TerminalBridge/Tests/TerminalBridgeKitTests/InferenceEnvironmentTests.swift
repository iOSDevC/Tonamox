import Foundation
import Testing
@testable import TerminalBridgeKit

/// Environments and runs shared by the environment suites.
enum EnvironmentFixtures {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)
    static let level = CapabilityLevel.basico
    static let ids = level.probes.map(\.id)

    static func gguf(engineVersion: String = "b12655", appBuild: String = "42", deviceModel: String = "iPhone18,2",
                     osBuild: String = "24A100") -> InferenceEnvironment {
        var environment = InferenceEnvironment(engine: "llamaCpp")
        environment.engineVersion = engineVersion
        environment.engineCommit = "969d7333172c522d6a60fffb8dd35288ce8df236"
        environment.wrapperVersion = "LocalLLMClient 0.5.0 edc39ef + tonamox fork"
        environment.versionSource = .pinned
        environment.engineBinaryUUID = "793A700F-0000-0000-0000-000000000000"
        environment.appVersion = "1.0"
        environment.appBuild = appBuild
        environment.osName = "iOS"
        environment.osVersion = "27.2.0"
        environment.osBuild = osBuild
        environment.deviceModel = deviceModel
        environment.physicalMemoryBytes = 12_884_901_888
        environment.appMemoryLimitBytes = 6_000_000_000
        environment.lowPowerModeAtStart = false
        environment.modelFormat = "gguf"
        environment.fileName = "qwen3-4b-q4_k_m.gguf"
        environment.fileSizeBytes = 2_497_280_256
        environment.contextRequested = 8192
        environment.batch = 512
        environment.threads = 4
        environment.gpuLayers = "all"
        environment.expertsOnCPU = false
        environment.flashAttention = "auto"
        environment.kvCacheType = "f16"
        environment.speculative = "none"
        environment.topP = 0.95
        environment.topK = 40
        environment.minP = 0.05
        environment.seed = "random"
        environment.probeBankHash = level.probeBankHash
        return environment
    }

    static func run(_ id: String, _ environment: InferenceEnvironment = gguf(),
                    offset: TimeInterval = 0) -> BatteryRun {
        BatteryRun(id: id, startedAt: start.addingTimeInterval(offset),
                   endedAt: start.addingTimeInterval(offset + 60), environment: environment,
                   interruptions: ProbeAttempts(busyRetries: 1), ending: .finished)
    }

    /// Every probe of the level, the first `split` rows from run `a`, the rest from run `b`.
    static func report(runs: [BatteryRun], split: Int? = nil) -> CapabilityReport {
        let cut = split ?? ids.count
        let results = ids.enumerated().map { item in
            ProbeResult(probeID: item.element, state: .failed, reason: "r", seconds: 1, reply: "x")
                .produced(at: 0.2)
                .inRun(item.offset < cut ? "a" : "b")
        }
        return CapabilityReport(modelKey: "gguf:qwen3-4b-q4_k_m.gguf:2497280256", modelTitle: "Qwen", level: level,
                                temperature: 0.2, reasoning: "auto:512", answerLength: 400, date: start,
                                results: results, runs: runs)
    }

    static func json(_ value: some Encodable) throws -> [String: Any] {
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(value))
        return try #require(object as? [String: Any])
    }

    static func decode<Value: Decodable>(_ type: Value.Type, from object: Any) throws -> Value {
        try JSONDecoder().decode(type, from: JSONSerialization.data(withJSONObject: object))
    }
}

@Suite struct InferenceEnvironmentTests {
    @Test func environmentAndRunRoundTrip() throws {
        let run = EnvironmentFixtures.run("a")
        let decoded = try JSONDecoder().decode(BatteryRun.self, from: JSONEncoder().encode(run))
        #expect(decoded == run)
        #expect(decoded.environment.fileName == "qwen3-4b-q4_k_m.gguf")
        #expect(decoded.duration == 60)
    }

    @Test func illTypedOptionalFieldsReadAsNil() throws {
        var object = try EnvironmentFixtures.json(EnvironmentFixtures.gguf())
        object["engineVersion"] = 5
        object["contextRequested"] = "huge"
        object["versionSource"] = "fromTheFuture"
        object["lowPowerModeAtStart"] = "no"
        object["someNewField"] = ["x": 1]
        let decoded = try EnvironmentFixtures.decode(InferenceEnvironment.self, from: object)
        #expect(decoded.engineVersion == nil)
        #expect(decoded.contextRequested == nil)
        #expect(decoded.versionSource == nil)
        #expect(decoded.lowPowerModeAtStart == nil)
        #expect(decoded.engine == "llamaCpp")
        #expect(decoded.deviceModel == "iPhone18,2")
        #expect(decoded.topP == 0.95)
    }

    private static let measuredLoad = BatteryModelLoad.measured(
        ModelLoadFigures(seconds: 12.34, availableBeforeBytes: 8_100_000_000, availableAfterBytes: 3_200_000_000))

    @Test(arguments: [measuredLoad, .alreadyLoaded, .unfinished, .measured(ModelLoadFigures(seconds: 0.5))])
    func theLoadOfARunRoundTrips(_ load: BatteryModelLoad) throws {
        var run = EnvironmentFixtures.run("a")
        run.recordLoad(load)
        let decoded = try JSONDecoder().decode(BatteryRun.self, from: JSONEncoder().encode(run))
        #expect(decoded == run && decoded.firstLoad == load)
    }

    @Test func aRunSavedWithoutALoadOrWithADamagedOneStillOpens() throws {
        let run = EnvironmentFixtures.run("a")
        var object = try EnvironmentFixtures.json(run)
        #expect(object["firstLoad"] == nil)
        #expect(try EnvironmentFixtures.decode(BatteryRun.self, from: object) == run)
        let damaged: [Any] = ["12 s", ["alreadyLoaded": false], ["measured": ["seconds": "x"]]]
        for value in damaged {
            object["firstLoad"] = value
            #expect(try EnvironmentFixtures.decode(BatteryRun.self, from: object).firstLoad == nil)
        }
    }

    @Test func aRunKeepsItsFirstLoad() {
        var run = EnvironmentFixtures.run("a")
        run.recordLoad(nil)
        #expect(run.firstLoad == nil)
        run.recordLoad(Self.measuredLoad)
        run.recordLoad(.alreadyLoaded)
        run.recordLoad(.measured(ModelLoadFigures(seconds: 2)))
        run.recordLoad(nil)
        #expect(run.firstLoad == Self.measuredLoad)
    }

    @Test func aReloadIsNotTheLoadOfARunThatFoundTheModelLoaded() {
        var run = EnvironmentFixtures.run("a")
        run.recordLoad(.alreadyLoaded)
        run.recordLoad(Self.measuredLoad)
        #expect(run.firstLoad == .alreadyLoaded)
    }

    @Test func aReloadAfterACutLoadIsNotTheLoadOfTheRun() {
        var run = EnvironmentFixtures.run("a")
        run.recordLoad(.unfinished)
        run.recordLoad(Self.measuredLoad)
        #expect(run.firstLoad == .unfinished)
    }

    @Test func environmentWithoutAnEngineDoesNotDecode() throws {
        var object = try EnvironmentFixtures.json(EnvironmentFixtures.gguf())
        object["engine"] = 7
        #expect(throws: (any Error).self) { try EnvironmentFixtures.decode(InferenceEnvironment.self, from: object) }
        object["engine"] = " "
        #expect(throws: (any Error).self) { try EnvironmentFixtures.decode(InferenceEnvironment.self, from: object) }
    }

    @Test func runWithABadEngineIsDroppedAndTheReportSurvives() throws {
        let report = EnvironmentFixtures.report(
            runs: [EnvironmentFixtures.run("a"), EnvironmentFixtures.run("b", offset: 120)], split: 2)
        var object = try EnvironmentFixtures.json(report)
        var runs = try #require(object["runs"] as? [[String: Any]])
        var environment = try #require(runs[0]["environment"] as? [String: Any])
        environment["engine"] = 7
        runs[0]["environment"] = environment
        object["runs"] = runs
        let decoded = try EnvironmentFixtures.decode(CapabilityReport.self, from: object)
        #expect(decoded.runs.map(\.id) == ["b"])
        #expect(decoded.results.count == EnvironmentFixtures.ids.count)
        #expect(decoded.run(of: decoded.results[0]) == nil)
    }

    @Test func runsThatAreNotAnArrayReadAsEmpty() throws {
        var object = try EnvironmentFixtures.json(EnvironmentFixtures.report(runs: [EnvironmentFixtures.run("a")]))
        object["runs"] = "corrupt"
        let decoded = try EnvironmentFixtures.decode(CapabilityReport.self, from: object)
        #expect(decoded.runs.isEmpty)
        #expect(decoded.results.count == EnvironmentFixtures.ids.count)
    }

    @Test func reportsSavedBeforeRunsDecodeWithoutThem() throws {
        let json = #"{"modelKey":"k","modelTitle":"A","level":"nivel1","batteryVersion":1,"temperature":0.2,"#
            + #""date":800000000,"results":[{"probeID":"a","state":"passed","reason":""}]}"#
        let report = try JSONDecoder().decode(CapabilityReport.self, from: Data(json.utf8))
        #expect(report.runs.isEmpty)
        #expect(report.latestEnvironment == nil)
        #expect(!report.hasMixedEnvironments)
        #expect(report.results.first?.runID == nil)
        #expect(report.results.first?.attempts == nil)
    }

    @Test func illTypedRowRunFieldsReadAsNil() throws {
        let json = #"{"modelKey":"k","modelTitle":"A","level":"nivel1","batteryVersion":1,"temperature":0.2,"#
            + #""date":800000000,"results":[{"probeID":"a","state":"passed","reason":"","runID":12,"#
            + #""attempts":"many"}]}"#
        let report = try JSONDecoder().decode(CapabilityReport.self, from: Data(json.utf8))
        let row = try #require(report.results.first)
        #expect(row.runID == nil)
        #expect(row.attempts == nil)
    }

    @Test func reportWithoutRunsKeepsTodaysKeySet() throws {
        let results = EnvironmentFixtures.ids.map { id in
            ProbeResult(probeID: id, state: .failed, reason: "r", seconds: 1, reply: "x").attempted(ProbeAttempts())
        }
        let report = CapabilityReport(modelKey: "mlx:q", modelTitle: "Q", level: EnvironmentFixtures.level,
                                      temperature: 0.2, reasoning: "auto:512", answerLength: 400,
                                      date: EnvironmentFixtures.start, results: results)
        let object = try EnvironmentFixtures.json(report)
        #expect(Set(object.keys) == ["modelKey", "modelTitle", "level", "batteryVersion", "temperature", "reasoning",
                                     "answerLength", "date", "results"])
        let rows = try #require(object["results"] as? [[String: Any]])
        #expect(rows.allSatisfy { Set($0.keys) == ["probeID", "state", "reason", "seconds", "savedReply"] })
    }

    @Test func attemptsAreWrittenOnlyWhenCounted() throws {
        let row = ProbeResult(probeID: "a", state: .passed, reason: "", seconds: 1)
        #expect(row.attempted(ProbeAttempts()).attempts == nil)
        let counted = row.attempted(ProbeAttempts(backgroundCuts: 1, thermalPauses: 2)).inRun("abcd1234")
        let decoded = try JSONDecoder().decode(ProbeResult.self, from: JSONEncoder().encode(counted))
        #expect(decoded.attempts == ProbeAttempts(backgroundCuts: 1, thermalPauses: 2))
        #expect(decoded.runID == "abcd1234")
        #expect(ProbeAttempts(busyRetries: -3).isEmpty)
        #expect(ProbeAttempts(busyRetries: 1) + ProbeAttempts(thermalPauses: 1)
            == ProbeAttempts(busyRetries: 1, thermalPauses: 1))
    }

    @Test func runIDsAreShortAndRandom() {
        let ids = Set((0..<20).map { _ in BatteryRun.newID() })
        #expect(ids.count > 1)
        #expect(ids.allSatisfy { $0.count == BatteryRun.idLength && $0.allSatisfy(\.isASCII) })
    }

    @Test func probeBankHashIsStableShortAndLanguageIndependent() {
        let spanish = AppLanguage.$override.withValue(.es) { CapabilityLevel.allCases.map(\.probeBankHash) }
        let english = AppLanguage.$override.withValue(.en) { CapabilityLevel.allCases.map(\.probeBankHash) }
        #expect(spanish == english)
        #expect(Set(spanish).count == CapabilityLevel.allCases.count)
        #expect(spanish.allSatisfy { hash in hash.count == 16 && hash.allSatisfy { $0.isHexDigit } })
        #expect(CapabilityLevel.allCases.map(\.probeBankHash) == spanish)
    }

    @Test func probeBankHashChangesWhenAProbeIsEdited() {
        let probes = CapabilityLevel.razonamientoAplicado.probes
        let original = CapabilityBattery.probeBankHash(probes)
        let edited = probes.enumerated().map { item in
            item.offset == 0
                ? LanguageReasoningBankTests.syntheticProbe(0, .number(value: 1, rejected: [])) : item.element
        }
        #expect(CapabilityBattery.probeBankHash(edited) != original)
        let answerOnly = [LanguageReasoningBankTests.syntheticProbe(0, .number(value: 1, rejected: []))]
        let otherAnswer = [LanguageReasoningBankTests.syntheticProbe(0, .number(value: 2, rejected: []))]
        #expect(CapabilityBattery.probeBankHash(answerOnly) != CapabilityBattery.probeBankHash(otherAnswer))
    }

    @Test func probeBankHashCoversWhatIsSentButNotTheTitle() throws {
        let probe = try #require(CapabilityBattery.allProbes.first { $0.image != nil })
        func copy(title: String? = nil, turnPrompt: String? = nil,
                  contextGroup: TerminalContextGroup? = nil) -> CapabilityProbe {
            var edited = CapabilityProbe(
                id: probe.id, area: probe.area, level: probe.level, title: title ?? probe.title,
                turnPrompt: turnPrompt ?? probe.turnPrompt, pastedOutputBytes: probe.pastedOutputBytes,
                request: probe.request, expectation: probe.expectation,
                contextGroup: contextGroup ?? probe.contextGroup)
            edited.image = probe.image
            edited.topic = probe.topic
            edited.answerKey = probe.answerKey
            edited.generatedRule = probe.generatedRule
            return edited
        }
        let original = CapabilityBattery.probeBankHash([probe])
        #expect(CapabilityBattery.probeBankHash([copy()]) == original)
        #expect(CapabilityBattery.probeBankHash([copy(title: "Otro título")]) == original)
        #expect(CapabilityBattery.probeBankHash([copy(turnPrompt: probe.turnPrompt + " ")]) != original)
        let otherGroup: TerminalContextGroup = probe.contextGroup == .terminal ? .logic : .terminal
        #expect(CapabilityBattery.probeBankHash([copy(contextGroup: otherGroup)]) != original)
        var withoutImage = copy()
        withoutImage.image = nil
        #expect(CapabilityBattery.probeBankHash([withoutImage]) != original)
    }

    @Test func environmentWithoutAnExpertCacheWritesNoNewKey() throws {
        let object = try EnvironmentFixtures.json(EnvironmentFixtures.gguf())
        #expect(!object.keys.contains { $0.hasPrefix("expertCache") })
        #expect(object.count == 31)
    }

    @Test func expertCacheFieldsRoundTrip() throws {
        let environment = EnvironmentFixtures.gguf().requestingExpertCache(bytes: 2 << 30, reads: "direct")
            .loggingExpertCache(allocatedBytes: 2_147_000_000, inDecodeGraph: true)
        let object = try EnvironmentFixtures.json(environment)
        #expect(object["expertCacheBytes"] as? Int == 2_147_483_648)
        #expect(object["expertCacheReads"] as? String == "direct")
        #expect(object["expertCacheAllocatedBytes"] as? Int == 2_147_000_000)
        #expect(object["expertCacheInDecodeGraph"] as? Bool == true)
        let decoded = try EnvironmentFixtures.decode(InferenceEnvironment.self, from: object)
        #expect(decoded == environment)
        #expect(decoded.expertCacheInDecodeGraph == true)
    }

    @Test func illTypedExpertCacheFieldsReadAsNil() throws {
        var object = try EnvironmentFixtures.json(EnvironmentFixtures.gguf())
        object["expertCacheBytes"] = "2 GiB"
        object["expertCacheReads"] = 1
        object["expertCacheAllocatedBytes"] = "all"
        object["expertCacheInDecodeGraph"] = "yes"
        #expect(try EnvironmentFixtures.decode(InferenceEnvironment.self, from: object) == EnvironmentFixtures.gguf())
    }

    @Test func requestingNoExpertCacheIsTheSameAsNeverAsking() {
        let plain = EnvironmentFixtures.gguf()
        #expect(plain.requestingExpertCache(bytes: nil, reads: nil) == plain)
        #expect(plain.requestingExpertCache(bytes: 0, reads: "direct") == plain)
        let cached = plain.requestingExpertCache(bytes: 2 << 30, reads: "direct")
        #expect(cached.requestingExpertCache(bytes: nil, reads: "direct") == plain)
    }

    @Test func engineLogFieldsLeaveTheFingerprintAlone() {
        let requested = EnvironmentFixtures.gguf().requestingExpertCache(bytes: 2 << 30, reads: "mapped")
        #expect(requested.fingerprint.expertCache == "2147483648:mapped")
        let loaded = requested.loggingExpertCache(allocatedBytes: 0, inDecodeGraph: false)
        #expect(loaded.expertCacheAllocatedBytes == 0 && loaded.expertCacheInDecodeGraph == false)
        #expect(loaded.fingerprint == requested.fingerprint)
        #expect(loaded.identityDifferences(from: requested).isEmpty)
    }

    @Test func expertCacheOffAndOnAreDifferentEnvironments() {
        let off = EnvironmentFixtures.gguf()
        let mapped = off.requestingExpertCache(bytes: 2 << 30, reads: "mapped")
        #expect(off.identityDifferences(from: mapped) == [.expertCache])
        #expect(mapped.identityDifferences(from: off) == [.expertCache])
        #expect(mapped.identityDifferences(from: off.requestingExpertCache(bytes: 2 << 30, reads: "direct"))
            == [.expertCache])
        #expect(mapped.identityDifferences(from: off.requestingExpertCache(bytes: 3 << 30, reads: "mapped"))
            == [.expertCache])
        #expect(mapped.identityDifferences(from: mapped).isEmpty)
    }
}
