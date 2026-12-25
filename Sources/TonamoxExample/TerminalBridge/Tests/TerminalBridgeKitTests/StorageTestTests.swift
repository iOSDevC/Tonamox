import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct StorageTestTests {
    private static let page = 16_384

    @Test(arguments: [15 * 64 * StorageTestPlan.pieceBytes, 1_300_000_000, 10_000_000_000])
    func noPieceIsReadTwice(fileBytes: Int) throws {
        let plan = try #require(StorageTestPlan(fileBytes: fileBytes, seed: 7))
        #expect(plan.passes.count == 15)
        let offsets = plan.passes.flatMap(\.offsets)
        #expect(Set(offsets).count == offsets.count)
        #expect(offsets.allSatisfy {
            $0 >= 0 && $0.isMultiple(of: StorageTestPlan.pieceBytes) && $0 + StorageTestPlan.pieceBytes <= fileBytes
        })
        #expect(Set(plan.passes.map(\.offsets.count)).count == 1)
        #expect(Double(offsets.count * StorageTestPlan.pieceBytes) < 4.7 * Double(1 << 30))
        for round in 0..<StorageTestPlan.rounds {
            let kinds = plan.passes.filter { $0.round == round }.map(\.kind)
            #expect(Set(kinds) == Set(StorageTestPlan.ReadKind.allCases))
            #expect(kinds.first == StorageTestPlan.ReadKind.allCases[round])
        }
    }

    @Test func theSeedDecidesThePieces() {
        let size = 1_300_000_000
        #expect(StorageTestPlan(fileBytes: size, seed: 7) == StorageTestPlan(fileBytes: size, seed: 7))
        #expect(StorageTestPlan(fileBytes: size, seed: 7) != StorageTestPlan(fileBytes: size, seed: 8))
        #expect(StorageTestPlan(fileBytes: 15 * 64 * StorageTestPlan.pieceBytes - 1, seed: 7) == nil)
    }

    private static func pass(_ kind: StorageTestPlan.ReadKind, gbs: Double, counted: Double? = 1, resident: Double? = 0,
                             failed: Int = 0) -> StoragePassResult {
        let bytes = 1_000 * page
        return StoragePassResult(round: 0, kind: kind, bytes: bytes, seconds: Double(bytes) / gbs / 1e9,
                                 cpuSeconds: 0.1, pageInsCounted: counted.map { Int($0 * 1_000) },
                                 residentBytesBefore: resident.map { Int($0 * Double(bytes)) }, failedPieces: failed,
                                 thermal: .nominal)
    }

    static func result(_ passes: [StoragePassResult]) -> StorageTestResult {
        var environment = InferenceEnvironment(engine: "llamaCpp")
        environment.fileName = "/var/mobile/Containers/Data/Qwen4.gguf"
        environment.osVersion = "27.3.0"
        environment.deviceModel = "iPhone18,2"
        environment.appVersion = "1.0"
        environment.appBuild = "42"
        return StorageTestResult(date: Date(timeIntervalSince1970: 1_800_000_000), seed: 7, fileBytes: 10_000_000_000,
                                 pageBytes: page, environment: environment, passes: passes)
    }

    /// Memory answers at thousands of GB/s and counts no page: that says nothing about storage or about the counter.
    @Test func aFileInMemoryGivesNoFigures() {
        let warm = Self.result(StorageTestPlan.ReadKind.allCases.map {
            Self.pass($0, gbs: 2_500, counted: nil, resident: 1)
        })
        #expect(StorageTestPlan.ReadKind.allCases.allSatisfy { warm.medianGBs($0) == nil })
        #expect(warm.readAheadGain == nil && warm.countsMappedPages == nil && warm.problem == .stillInMemory)
        #expect(warm.passes.allSatisfy { $0.quality == .inMemory })
    }

    /// Without a figure for the memory the file was read all the same, so it must not say that reading failed.
    @Test func aPassWithoutFiguresSaysWhy() throws {
        let unchecked = Self.result([Self.pass(.fault4, gbs: 2, resident: nil), Self.pass(.fault4, gbs: 4, failed: 1)])
        #expect(unchecked.problem == .unchecked && unchecked.medianGBs(.fault4) == nil)
        #expect(MeasurementText.speed(.fault4, in: unchecked) == "2,00 GB/s · sin comprobar")
        #expect(MeasurementText.speed(.readAhead4, in: unchecked) == "—")
        #expect(Self.result([Self.pass(.fault4, gbs: 4, failed: 1)]).problem == .readFailed)
        #expect(Self.result([Self.pass(.fault4, gbs: 2, resident: nil), Self.pass(.fault4, gbs: 2, resident: 1)])
            .problem == .stillInMemory)
        let cold = Self.result([Self.pass(.fault4, gbs: 2), Self.pass(.fault4, gbs: 90, resident: nil)])
        #expect(cold.problem == nil && MeasurementText.speed(.fault4, in: cold) == "2,00 GB/s")
        #expect(Set(StorageTestResult.Problem.allCases.map(MeasurementText.problem)).count == 3)
        let markdown = MeasurementExport.markdown(MeasurementResults(storage: unchecked), appVersion: nil,
                                                  exportedAt: unchecked.date)
        #expect(markdown.contains("**2,00 GB/s · sin comprobar**") && markdown.contains("iOS no dijo cuánto"))
        #expect(!markdown.contains(MeasurementText.readFailed))
    }

    @Test func theAppThatMeasuredIsKept() throws {
        let result = Self.result([Self.pass(.fault4, gbs: 2)])
        #expect(result.appVersion == "1.0" && result.appBuild == "42")
        let markdown = MeasurementExport.markdown(MeasurementResults(storage: result), appVersion: "2.0 (77)",
                                                  exportedAt: result.date)
        #expect(markdown.contains("iPhone18,2 · 27.3.0 · Tonamox Remote 1.0 (42) · seed 7"))
        var fields = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(result)) as? [String: Any])
        #expect(fields.removeValue(forKey: "appVersion") != nil)
        let older = try JSONDecoder().decode(StorageTestResult.self,
                                             from: JSONSerialization.data(withJSONObject: fields))
        #expect(older.appVersion == nil && older.passes == result.passes)
    }

    @Test func onlyColdPassesCount() throws {
        let mixed = Self.result([
            Self.pass(.fault4, gbs: 1), Self.pass(.fault4, gbs: 1.2), Self.pass(.fault4, gbs: 1.4),
            Self.pass(.fault4, gbs: 90, resident: 0.03), Self.pass(.fault4, gbs: 90, resident: nil),
            Self.pass(.fault4, gbs: 90, failed: 1), Self.pass(.readAhead4, gbs: 3), Self.pass(.readAhead4, gbs: 3.6),
        ])
        #expect(abs(try #require(mixed.medianGBs(.fault4)) - 1.2) < 1e-9)
        #expect(abs(try #require(mixed.readAheadGain) - 2.75) < 1e-9)
        #expect(mixed.medianGBs(.uncached8) == nil)
        #expect(mixed.passes.map(\.quality) == [.cold, .cold, .cold, .inMemory, .unchecked, .failed, .cold, .cold])
    }

    @Test(arguments: [(0.89, false), (0.90, true), (1.0, true), (nil, false)] as [(Double?, Bool)])
    func theCounterNeedsNineOfTenPages(counted: Double?, answer: Bool) {
        let faults = [Self.pass(.fault1, gbs: 1, counted: counted), Self.pass(.fault4, gbs: 1, counted: counted)]
        // Uncached reads count no page by design.
        #expect(Self.result(faults + [Self.pass(.uncached4, gbs: 4, counted: nil)]).countsMappedPages == answer)
    }

    @Test func theFileIsKeptByNameOnly() {
        #expect(Self.result([]).fileName == "Qwen4.gguf")
    }
}
