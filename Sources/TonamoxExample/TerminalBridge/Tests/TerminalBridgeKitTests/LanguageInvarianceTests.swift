import Foundation
import Testing
@testable import TerminalBridgeKit

/// What a model reads and what a program parses must not follow the app's language.
@Suite struct LanguageInvarianceTests {
    private static func isTheSameInEveryLanguage<Value: Equatable>(_ make: () throws -> Value) rethrows -> Bool {
        let values = try AppLanguage.allCases.map { try AppLanguage.$override.withValue($0, operation: make) }
        return values.dropFirst().allSatisfy { $0 == values[0] }
    }

    private static let failing = "macos.ls-ocultos"

    private static func reports() -> [CapabilityReport] {
        [CapabilityExportTests.report(.terminal, states: [failing: .failed], reasoning: "low", temperature: 0.7),
         CapabilityExportTests.report(.avanzado)]
    }

    @Test func batteryPromptsAndBankHashes() {
        #expect(Self.isTheSameInEveryLanguage(BatteryPromptsSnapshotTests.liveSnapshot))
        #expect(Self.isTheSameInEveryLanguage { CapabilityLevel.allCases.map(\.probeBankHash) })
    }

    /// `allProbes` is built once, in one language, so the paste prompts are built again here.
    @Test func pastePromptsOfTheBattery() throws {
        for (identifier, fixture) in CapabilityBattery.fixtures {
            let output = try PastedOutput.sanitize(fixture.output).get()
            #expect(Self.isTheSameInEveryLanguage {
                PastedOutputPrompt.make(output: output, question: fixture.question, command: fixture.command,
                                        nonce: CapabilityBattery.nonce)
            }, "\(identifier.rawValue)")
        }
    }

    @Test func judgePrompts() throws {
        let report = CapabilityExportTests.report(states: [Self.failing: .failed])
        let probe = try #require(CapabilityBattery.probe(withID: Self.failing))
        let result = try #require(report.result(for: Self.failing))
        let question = TestModeQuestions.all[1]
        #expect(try Self.isTheSameInEveryLanguage {
            let row = try #require(ClaudeJudgeSubject(probe: probe, result: result))
            let chat = try #require(ClaudeJudgeSubject(question: question, grade: .incorrect(reason: "se esperaba 391"),
                                                       answer: SavedProbeReply(reply: "390")))
            return [ClaudeJudgePrompt.system(boundary: "tnx-x")]
                + [row, chat].map { ClaudeJudgePrompt.user($0, boundary: "tnx-x") }
        })
    }

    @Test func generatorPrompts() throws {
        let request = try #require(GeneratedTestRequest(area: .calculo, count: 3))
        #expect(Self.isTheSameInEveryLanguage { GeneratedTestPrompt.system + GeneratedTestPrompt.user(request) })
    }

    @Test func fixedSystemPromptsAndTestModePrompts() {
        #expect(Self.isTheSameInEveryLanguage { [TerminalSystemPrompt.text, TerminalSystemPrompt.neutral] })
        #expect(Self.isTheSameInEveryLanguage {
            TestModeQuestions.all.map { [$0.systemPrompt, $0.prompt, $0.expected] }
        })
    }

    @Test func comparisonCSV() {
        let models = Self.reports().map { [$0] }
        #expect(Self.isTheSameInEveryLanguage {
            CapabilityComparisonCSV.make(models, exportedAt: CapabilityExportTests.exportDate, includesLetters: true)
        })
    }

    /// Only the prose of `diagnosis` may follow the language.
    @Test func reportJSONKeysAndRawValues() throws {
        let reports = Self.reports()
        #expect(try Self.isTheSameInEveryLanguage {
            let data = try CapabilityExport.json(reports, options: .init(),
                                                 exportedAt: CapabilityExportTests.exportDate)
            return try #require(Self.withoutProse(try JSONSerialization.jsonObject(with: data)) as? NSDictionary)
        })
    }

    private static func withoutProse(_ value: Any) -> Any {
        if let object = value as? [String: Any] {
            return object.filter { $0.key != "diagnosis" }.mapValues(withoutProse) as NSDictionary
        }
        if let array = value as? [Any] { return array.map(withoutProse) as NSArray }
        return value
    }
}
