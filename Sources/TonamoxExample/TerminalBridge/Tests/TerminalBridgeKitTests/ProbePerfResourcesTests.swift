import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct ProbePerfResourcesTests {
    static let resources: ProbeResources = {
        var used = ProbeResources()
        used.cpuSeconds = 12.4
        used.mappedReadBytes = 1_200_000_000
        used.pagesVerified = true
        used.cachedPromptBytes = 512
        used.availableBytesAtStart = 3_100_000_000
        used.availableBytesAtEnd = 2_900_000_000
        used.freeBytesAtStart = 400_000_000
        used.freeBytesAtEnd = 300_000_000
        used.wiredBytesAtStart = 4_000_000_000
        return used
    }()

    static func perf(_ resources: ProbeResources?) -> ProbePerf {
        ProbePerf(source: .measured, backend: "llamaCpp", timeToFirstToken: 1, prefillTokensPerSecond: nil,
                  decodeTokensPerSecond: 10, promptTokens: 10, generatedTokens: 96, resources: resources)
    }

    /// Written by the build before `resources` existed.
    private static func oldReport() throws -> Data {
        let name = "capability-report-before-resources"
        let url = try #require(Bundle.module.url(forResource: "Fixtures/" + name, withExtension: "json"))
        return try Data(contentsOf: url)
    }

    private static func perfKeys(_ archive: Data) throws -> Set<String> {
        let json = try #require(try JSONSerialization.jsonObject(with: archive) as? [String: [String: [String: Any]]])
        let results = try #require(json["k"]?["nivel2"]?["results"] as? [[String: Any]])
        return Set(try #require(results.first?["perf"] as? [String: Any]).keys)
    }

    @Test func anOldReportDecodesAndKeepsItsKeys() throws {
        let data = try Self.oldReport()
        let decoded = CapabilityReportArchive.decode(v2: data, legacy: nil)
        let perf = try #require(decoded["k"]?["nivel2"]?.results.first?.perf)
        #expect(perf.resources == nil)
        #expect(perf.decodeTokensPerSecond == 7.5 && perf.thermalPeak == .serious && perf.intervals?.sampleCount == 95)
        #expect(ProbePerfText.lines(perf).count == 3)
        let again = try #require(CapabilityReportArchive.encode(decoded))
        #expect(try Self.perfKeys(again) == Self.perfKeys(data))
    }

    @Test func aDamagedFigureIsLostAlone() throws {
        let head = #"{"source":"measured","backend":"x","timeToFirstToken":1,"promptTokens":3,"generatedTokens":4,"#
        let damaged = try JSONDecoder().decode(
            ProbePerf.self, from: Data((head + #""resources":{"cpuSeconds":"much","cachedPromptBytes":7}}"#).utf8))
        #expect(damaged.resources?.cpuSeconds == nil && damaged.resources?.cachedPromptBytes == 7)
        let lost = try JSONDecoder().decode(ProbePerf.self, from: Data((head + #""resources":"none"}"#).utf8))
        #expect(lost.resources == nil && lost.generatedTokens == 4)
    }

    @Test func theLineNamesEveryFigureInFourLanguages() {
        let expected: [AppLanguage: String] = [
            .es: "CPU 12,4 s · disponible 3,1 → 2,9 GB · libre en el iPhone 0,4 → 0,3 GB · leído del archivo 1,2 GB"
                + " · prompt reutilizado 512 bytes",
            .en: "CPU 12.4 s · available 3.1 → 2.9 GB · free on the iPhone 0.4 → 0.3 GB · read from the file 1.2 GB"
                + " · prompt reused 512 bytes",
            .ko: "CPU 12.4초 · 사용 가능 3.1 → 2.9 GB · iPhone 여유 0.4 → 0.3 GB · 파일에서 읽음 1.2 GB"
                + " · 재사용된 프롬프트 512바이트",
            .zhHans: "CPU 12.4秒 · 可用3.1 → 2.9 GB · iPhone空闲0.4 → 0.3 GB · 从文件读取1.2 GB · 复用提示词512字节",
        ]
        for (language, line) in expected {
            AppLanguage.$override.withValue(language) {
                #expect(ProbePerfText.resourcesLine(Self.perf(Self.resources)) == line)
            }
        }
        #expect(ProbePerfText.resourcesLine(Self.perf(nil)) == nil)
        #expect(ProbePerfText.resourcesLine(Self.perf(ProbeResources())) == nil)
    }

    @Test func pagesNotVerifiedSaySo() {
        for answer in [nil, false] {
            var used = ProbeResources()
            used.mappedReadBytes = 1_200_000_000
            used.pagesVerified = answer
            #expect(ProbePerfText.resourcesLine(Self.perf(used)) == "leído del archivo 1,2 GB (sin comprobar)")
        }
    }

    @Test func theSpokenLabelHasNoSymbols() {
        for language in AppLanguage.allCases {
            AppLanguage.$override.withValue(language) {
                let plain = ProbePerfText.spokenLabel(Self.perf(nil))
                let label = ProbePerfText.spokenLabel(Self.perf(Self.resources))
                #expect(label.hasPrefix(plain) && label.count > plain.count)
                #expect(label.contains("CPU") && !label.contains("→") && !label.contains("·"))
            }
        }
    }

    @Test func theBatteryExportsThem() throws {
        let probe = try #require(CapabilityLevel.terminal.probes.first)
        let result = ProbeResult(probeID: probe.id, state: .failed, reason: "r", seconds: 1)
            .measured(Self.perf(Self.resources))
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let report = CapabilityReport(modelKey: "k", modelTitle: "t", temperature: 0.2, date: date, results: [result])
        let markdown = CapabilityExport.markdown([report], options: .init(), exportedAt: date)
        #expect(markdown.contains("- CPU 12,4 s · disponible 3,1 → 2,9 GB"))
        let json = try CapabilityExport.json([report], options: .init(), exportedAt: date)
        #expect(String(decoding: json, as: UTF8.self).contains(#""mappedReadBytes" : 1200000000"#))
    }
}
