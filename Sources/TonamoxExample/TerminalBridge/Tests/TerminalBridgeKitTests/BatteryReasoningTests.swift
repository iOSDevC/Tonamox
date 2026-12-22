import Foundation
import Testing
@testable import TerminalBridgeKit

private enum Fixtures {
    static let qwen = ReasoningCapability(thinking: .switchable(defaultOn: true), origin: .template)
    static let inkling = ReasoningCapability(
        thinking: .switchable(defaultOn: true), offMechanism: .effortValue,
        effort: EffortControl(values: ["none", "minimal", "low", "medium", "high", "max"], defaultValue: "high",
                              offValue: "none"),
        origin: .template)
    static let gemma = ReasoningCapability(thinking: .switchable(defaultOn: false), origin: .template)

    static func battery(_ capability: ReasoningCapability, _ choice: ReasoningChoice = .modelDefault,
                        level: ReasoningSetting = .medium, engine: ReasoningEngineKind? = .gguf,
                        globalOff: Bool = false) -> BatteryReasoning {
        BatteryReasoning(capability: capability, choice: choice, globalThinkingOff: globalOff, level: level,
                         engine: engine)
    }

    static func settings(_ battery: BatteryReasoning) -> CapabilityRunSettings {
        CapabilityRunSettings(temperature: 0.2, reasoning: battery.labelText,
                              legacyReasoningDefaults: battery.legacyDefaults, answerLength: 400)
    }

    static func saved(reasoning: String?) -> CapabilityReport {
        let results = CapabilityLevel.basico.probes.map {
            ProbeResult(probeID: $0.id, state: .failed, reason: "r", seconds: 1, reply: "x").produced(at: 0.2)
        }
        return CapabilityReport(modelKey: "gguf:q", modelTitle: "Q", level: .basico, temperature: 0.2,
                                reasoning: reasoning, answerLength: 400,
                                date: Date(timeIntervalSince1970: 1_800_000_000), results: results)
    }

    static func reusesAll(saved label: String?, _ battery: BatteryReasoning) -> Bool {
        let ids = CapabilityLevel.basico.probes.map(\.id)
        return CapabilityReusePlan(probeIDs: ids, level: .basico, saved: saved(reasoning: label),
                                   settings: settings(battery)).isEmpty
    }
}

@Suite struct BatteryReasoningTests {
    @Test func labelRecordsTheChatChoiceOnGGUFAndMLX() {
        let low = Fixtures.battery(Fixtures.inkling, ReasoningChoice(effort: "low"))
        #expect(low.labelText == "think=on;effort=low;limit=512")
        #expect(low.resolved.effort == "low")
        let off = Fixtures.battery(Fixtures.qwen, ReasoningChoice(thinking: false), engine: .mlx)
        #expect(off.labelText == "think=off;effort=-;limit=-")
        let gemmaOn = Fixtures.battery(Fixtures.gemma, ReasoningChoice(thinking: true), engine: .mlx)
        #expect(gemmaOn.labelText == "think=on;effort=-;limit=512")
        #expect(gemmaOn.extraTokens == 512)
    }

    @Test func enginesWithoutControlRecordNothing() {
        #expect(Fixtures.battery(Fixtures.qwen, engine: nil).label == nil)
        #expect(Fixtures.battery(.unknown, engine: .remote).label == nil)
        #expect(Fixtures.battery(.unknown, engine: .remote).extraTokens == nil)
        // An unprobed local model keeps the limit, so it is still labelled.
        #expect(Fixtures.battery(.unknown, level: .long).labelText == "think=auto;effort=-;limit=1024")
        #expect(Fixtures.battery(.unknown, level: .long, engine: .mlx).labelText == "think=auto;effort=-;limit=1024")
    }

    @Test func timeLimitTokensAreTheLocalLimit() {
        #expect(Fixtures.battery(Fixtures.qwen, level: .short).extraTokens == 256)
        #expect(Fixtures.battery(Fixtures.qwen, ReasoningChoice(thinking: false)).extraTokens == nil)
        #expect(Fixtures.battery(Fixtures.inkling, ReasoningChoice(effort: "low"), engine: .mlx).extraTokens == 512)
    }

    @Test func defaultAndExplicitEqualChoicesReuseEachOther() {
        let byDefault = Fixtures.battery(Fixtures.inkling)
        let explicit = Fixtures.battery(Fixtures.inkling, ReasoningChoice(thinking: true, effort: "high"))
        #expect(Fixtures.reusesAll(saved: byDefault.labelText, explicit))
        #expect(Fixtures.reusesAll(saved: explicit.labelText, byDefault))
        #expect(!Fixtures.reusesAll(saved: byDefault.labelText, Fixtures.battery(Fixtures.inkling,
                                                                                 ReasoningChoice(effort: "low"))))
    }

    @Test func oldAutoReportsAreReusedOnlyWhereThePromptIsUnchanged() {
        #expect(Fixtures.reusesAll(saved: "auto:512", Fixtures.battery(Fixtures.qwen)))
        #expect(Fixtures.reusesAll(saved: "auto:512", Fixtures.battery(Fixtures.inkling)))
        #expect(Fixtures.reusesAll(saved: "auto:512", Fixtures.battery(.unknown)))
        #expect(!Fixtures.reusesAll(saved: "auto:256", Fixtures.battery(Fixtures.qwen)))
        // A non-default effort sets a template variable the old run never set.
        #expect(!Fixtures.reusesAll(saved: "auto:512", Fixtures.battery(Fixtures.inkling,
                                                                         ReasoningChoice(effort: "low"))))
        // MLX had no label before; its old reports ran without the per-model context.
        #expect(!Fixtures.reusesAll(saved: nil, Fixtures.battery(Fixtures.qwen, engine: .mlx)))
        #expect(!Fixtures.reusesAll(saved: "auto:512", Fixtures.battery(Fixtures.qwen, engine: .mlx)))
    }

    @Test func oldOffReportsAreReusedOnlyForTheSameOff() {
        #expect(Fixtures.reusesAll(saved: "off", Fixtures.battery(Fixtures.qwen, ReasoningChoice(thinking: false))))
        #expect(Fixtures.reusesAll(saved: "off", Fixtures.battery(Fixtures.qwen, globalOff: true)))
        // Inkling's off is now sent as effort «none», which the old off never rendered.
        #expect(!Fixtures.reusesAll(saved: "off", Fixtures.battery(Fixtures.inkling, ReasoningChoice(thinking: false))))
    }

    @Test func enginesWithoutLabelReuseOnlyUnlabelledReports() {
        let apple = Fixtures.battery(Fixtures.qwen, engine: nil)
        #expect(Fixtures.reusesAll(saved: nil, apple))
        #expect(!Fixtures.reusesAll(saved: "auto:512", apple))
    }

    @Test func startLineShowsTheResolvedValues() {
        #expect(Fixtures.battery(Fixtures.inkling, ReasoningChoice(effort: "low")).startLine
            == "Razonamiento: Pensamiento activado, esfuerzo bajo, hasta 512 tokens. "
            + BatteryReasoning.fromChatNote)
        #expect(Fixtures.battery(Fixtures.qwen, engine: nil).startLine == nil)
    }
}

@Suite struct BatteryReasoningReportTests {
    private static func model(_ letter: String, reasoning: String?) -> ComparedModel {
        ComparedModel(letter: letter, title: letter, modelKey: letter, reports: [Fixtures.saved(reasoning: reasoning)])
    }

    @Test func pdfCellReadsNewLabels() {
        #expect(CapabilityPDFContent.reasoningShort("think=on;effort=medium;limit=512")
            == "Pensamiento activado, esfuerzo medio, hasta 512 tokens")
        #expect(CapabilityPDFContent.reasoningShort("off") == "desactivado")
        #expect(CapabilityPDFContent.reasoningShort("auto:256") == "hasta 256 tokens")
    }

    @Test func legacyOffAndTheSameNewLabelAreNotADifference() {
        let compared = [Self.model("A", reasoning: "off"), Self.model("B", reasoning: "think=off;effort=-;limit=-")]
        #expect(CapabilityComparison.differingSettings(compared, level: .basico).isEmpty)
        #expect(CapabilityPDFContent.comparisonNotes(compared).isEmpty)
        let differing = [Self.model("A", reasoning: "off"), Self.model("B", reasoning: "think=on;effort=-;limit=512")]
        #expect(CapabilityComparison.differingSettings(differing, level: .basico) == [.reasoning])
    }

    @Test func exportSettingsLineReadsNewLabels() {
        let report = Fixtures.saved(reasoning: "think=on;effort=low;limit=256")
        #expect(CapabilityExport.settingsLines(report)
            .contains("Razonamiento: Pensamiento activado, esfuerzo bajo, hasta 256 tokens."))
    }
}
