import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct ContextWindowSettingTests {
    /// Inkling 2 Mini's catalogue KV cost: about 0.19 MB per token.
    private func inklingKV(_ tokens: Int) -> Int? { tokens * 192 / 1024 }

    @Test func optionsStopAtTheCeiling() {
        #expect(ContextWindowSetting.options(ceiling: 8192) == [.automatic, .tokens(2048), .tokens(4096), .tokens(8192)])
        #expect(ContextWindowSetting.options(ceiling: 4096) == [.automatic, .tokens(2048), .tokens(4096)])
        #expect(ContextWindowSetting.options(ceiling: 1024) == [.automatic])
    }

    @Test func storedTierAboveTheCeilingFallsBackToAutomatic() {
        #expect(ContextWindowSetting.resolved(.tokens(8192), ceiling: 4096) == .automatic)
        #expect(ContextWindowSetting.resolved(.tokens(4096), ceiling: 4096) == .tokens(4096))
        #expect(ContextWindowSetting.resolved(nil, ceiling: 8192) == .automatic)
    }

    @Test func rawValueRoundTripsOnlyListedTiers() {
        let options = ContextWindowSetting.options(ceiling: 8192)
        #expect(options.map(\.rawValue).compactMap(ContextWindowSetting.init(rawValue:)) == options)
        #expect(ContextWindowSetting.automatic.rawValue == "auto")
        #expect(ContextWindowSetting(rawValue: "3000") == nil)
        #expect(ContextWindowSetting(rawValue: "") == nil)
    }

    @Test func largerWindowNotesTheExtraMemoryAndWarns() {
        let summary = ContextWindowSummary(stored: .tokens(8192), automatic: 2048, ceiling: 8192,
                                           kvMegabytes: inklingKV)
        #expect(summary.effectiveTokens == 8192)
        #expect(summary.memoryNote == "Usa ~1152 MB más de memoria; con poca memoria iOS puede cerrar la app.")
        #expect(summary.warning == "Por encima de lo recomendado para este iPhone (2048 tokens).")
    }

    @Test func smallerWindowNotesTheSavingWithoutWarning() {
        let summary = ContextWindowSummary(stored: .tokens(2048), automatic: 4096, ceiling: 8192,
                                           kvMegabytes: inklingKV)
        #expect(summary.memoryNote == "Usa ~384 MB menos de memoria.")
        #expect(summary.warning == nil)
    }

    @Test func automaticHasNoNoteAndUsesTheComputedWindow() {
        let summary = ContextWindowSummary(stored: nil, automatic: 2048, ceiling: 8192, kvMegabytes: inklingKV)
        #expect(summary.selected == .automatic)
        #expect(summary.effectiveTokens == 2048)
        #expect(summary.memoryNote == nil)
        #expect(summary.warning == nil)
        #expect(ContextWindowText.optionTitle(.automatic, automatic: 2048) == "Automático (2048 tokens)")
    }

    @Test func withoutKVEstimateOnlyTheWarningRemains() {
        let summary = ContextWindowSummary(stored: .tokens(4096), automatic: 2048, ceiling: 8192) { _ in nil }
        #expect(summary.memoryNote == nil)
        #expect(summary.warning != nil)
    }

    @Test(arguments: [(nil, 2048, 8192, true), (.tokens(8192), 2048, 8192, false), (.tokens(4096), 2048, 8192, true),
                      (nil, 8192, 8192, false)] as [(ContextWindowSetting?, Int, Int, Bool)])
    func aLargerOptionIsOneOverTheWindowInUse(stored: ContextWindowSetting?, automatic: Int, ceiling: Int,
                                              isLarger: Bool) {
        let summary = ContextWindowSummary(stored: stored, automatic: automatic, ceiling: ceiling) { _ in nil }
        #expect(summary.hasLargerOption == isLarger)
    }

    @Test func preferencesAreKeptPerModel() throws {
        let suite = "ContextWindowSettingTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = ContextWindowPreferences(defaults: defaults)

        preferences.set(.tokens(4096), for: "local__Inkling-2-Mini-UD-IQ1_S.gguf")
        #expect(preferences.setting(for: "local__Inkling-2-Mini-UD-IQ1_S.gguf") == .tokens(4096))
        #expect(preferences.setting(for: "local__other.gguf") == nil)
        preferences.set(.automatic, for: "local__Inkling-2-Mini-UD-IQ1_S.gguf")
        #expect(preferences.setting(for: "local__Inkling-2-Mini-UD-IQ1_S.gguf") == nil)
    }

    /// The battery's long answer with long reasoning: at 2048 tokens the reasoning is cut; a larger window lets the
    /// whole budget through and the note goes away.
    @Test func largerWindowLiftsTheReasoningLimit() {
        let prompt = 250
        let at2048 = ReplyBudget.planned(answer: ReplyLength.long.tokens, reasoning: .long, enforcesBudget: true,
                                         window: 2048, promptTokens: prompt)
        let room = 2048 - prompt - ReplyBudget.closeAllowance - ReplyLength.long.tokens
        #expect(at2048.budget.limit?.note == "Razonamiento limitado a \(room) tokens por el contexto del modelo.")
        #expect(at2048.reasoningRequest == room)

        for window in [4096, 8192] {
            let plan = ReplyBudget.planned(answer: ReplyLength.long.tokens, reasoning: .long, enforcesBudget: true,
                                           window: window, promptTokens: prompt)
            #expect(plan.budget.limit == nil)
            #expect(plan.reasoningRequest == ReasoningSetting.long.budget)
        }
    }
}
