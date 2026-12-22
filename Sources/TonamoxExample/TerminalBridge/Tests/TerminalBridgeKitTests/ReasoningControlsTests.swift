import Foundation
import Testing
@testable import TerminalBridgeKit

private enum Capabilities {
    static let qwen = ReasoningCapability(thinking: .switchable(defaultOn: true), origin: .template)
    static let gemma = ReasoningCapability(thinking: .switchable(defaultOn: false), origin: .template)
    static let miniCPM = ReasoningCapability(thinking: .switchable(defaultOn: nil), origin: .template)
    static let lfm25 = ReasoningCapability(thinking: .unavailable, origin: .template)
    static let thinkTagOnly = ReasoningCapability(
        thinking: .switchable(defaultOn: true), offMechanism: .closeBlock, origin: .template)
    static let inkling = ReasoningCapability(
        thinking: .switchable(defaultOn: true), offMechanism: .effortValue,
        effort: EffortControl(values: ["none", "minimal", "low", "medium", "high", "max"], defaultValue: "high",
                              offValue: "none"),
        origin: .template)
    static let hy3 = ReasoningCapability(
        thinking: .switchable(defaultOn: false), offMechanism: .effortValue,
        effort: EffortControl(values: ["no_think", "low", "high"], defaultValue: "no_think", offValue: "no_think"),
        effortIgnoredWithTools: true, origin: .template)
}

@Suite struct ReasoningCapabilityTests {
    @Test func chipAndEffortRowFollowTheCapability() {
        #expect(Capabilities.qwen.showsChip && !Capabilities.qwen.showsEffort)
        #expect(!Capabilities.lfm25.showsChip)
        #expect(!ReasoningCapability.unknown.showsChip && !ReasoningCapability.unknown.showsEffort)
        #expect(Capabilities.inkling.showsEffort)
        #expect(Capabilities.inkling.effort?.pickerValues == ["minimal", "low", "medium", "high", "max"])
        let locked = ReasoningCapability(thinking: .alwaysOn, origin: .providerTable)
        #expect(locked.showsChip && locked.modelDefaultOn == true)
        #expect(Capabilities.miniCPM.modelDefaultOn == nil)
    }

    @Test func capabilityRoundTripsThroughJSON() throws {
        let data = try JSONEncoder().encode(Capabilities.inkling)
        #expect(try JSONDecoder().decode(ReasoningCapability.self, from: data) == Capabilities.inkling)
    }
}

@Suite struct ReasoningChoiceArchiveTests {
    @Test func archiveRoundTripsAndDropsDefaultChoices() {
        let entries = ["gguf:inkling": ReasoningChoice(thinking: true, effort: "low"),
                       "mlx:qwen": ReasoningChoice(thinking: false),
                       "remote:x": .modelDefault]
        let decoded = ReasoningChoiceArchive.decode(ReasoningChoiceArchive.encode(entries))
        #expect(decoded == ["gguf:inkling": ReasoningChoice(thinking: true, effort: "low"),
                            "mlx:qwen": ReasoningChoice(thinking: false)])
    }

    @Test func unreadableArchiveIsEmpty() {
        #expect(ReasoningChoiceArchive.decode(nil).isEmpty)
        #expect(ReasoningChoiceArchive.decode(Data("basura".utf8)).isEmpty)
        #expect(ReasoningChoiceArchive.defaultsKey == "terminal.reasoningChoices")
    }

    @Test func updatingWithTheDefaultRemovesTheEntry() {
        let start = ["a": ReasoningChoice(thinking: false)]
        #expect(ReasoningChoiceArchive.updating(start, modelID: "a", choice: .modelDefault).isEmpty)
        #expect(ReasoningChoiceArchive.updating(start, modelID: "b", choice: ReasoningChoice(effort: "max"))
            == ["a": ReasoningChoice(thinking: false), "b": ReasoningChoice(effort: "max")])
    }

    @Test func capabilitySnapshotAppliesOnlyToItsModel() {
        let data = ReasoningCapabilityArchive.encode(Capabilities.inkling, modelID: "zai-org-glm-5-1")
        #expect(ReasoningCapabilityArchive.decode(data, modelID: "zai-org-glm-5-1") == Capabilities.inkling)
        #expect(ReasoningCapabilityArchive.decode(data, modelID: "kimi-k2-6") == nil)
        #expect(ReasoningCapabilityArchive.decode(Data("{}".utf8), modelID: "zai-org-glm-5-1") == nil)
        #expect(ReasoningCapabilityArchive.defaultsKey(for: .venice) == "remote.venice.reasoningCapability")
    }
}

@Suite struct ReasoningResolutionTests {
    private func resolve(
        _ capability: ReasoningCapability, _ choice: ReasoningChoice = .modelDefault, globalOff: Bool = false,
        level: ReasoningSetting = .medium, engine: ReasoningEngineKind = .gguf, hasTools: Bool = false
    ) -> ResolvedReasoning {
        ReasoningResolution.resolve(capability: capability, choice: choice, globalThinkingOff: globalOff,
                                    level: level, engine: engine, hasTools: hasTools)
    }

    @Test func defaultChoiceSendsNothingAndKeepsTheGGUFLimit() {
        let resolved = resolve(Capabilities.qwen)
        #expect(resolved == ResolvedReasoning(thinking: .automatic, isOn: true, budget: 512))
    }

    @Test func effortWithoutASwitchGetsTheLimitOnMLXAndAnAllowanceRemotely() {
        let facts = TemplateReasoningFacts(effortValues: ["low", "medium", "high"], effortDefault: "medium")
        let gptOSS = ReasoningCapability.local(template: facts, catalogueThinkingByDefault: nil, engine: .mlx)
        #expect(gptOSS.thinking == .unavailable && gptOSS.effort != nil)
        let mlx = resolve(gptOSS, ReasoningChoice(effort: "high"), engine: .mlx)
        #expect(mlx.budget == 512 && mlx.allowance == nil)
        #expect(resolve(gptOSS, ReasoningChoice(effort: "high"), engine: .remote).allowance == ReasoningAllowance.high)
    }

    @Test func explicitChoicesAgainstTheDefaultAreSent() {
        #expect(resolve(Capabilities.qwen, ReasoningChoice(thinking: false)).thinking == .disabled)
        #expect(resolve(Capabilities.qwen, ReasoningChoice(thinking: false)).budget == nil)
        let gemmaOn = resolve(Capabilities.gemma, ReasoningChoice(thinking: true), level: .long)
        #expect(gemmaOn.thinking == .enabled && gemmaOn.budget == 1024)
        #expect(resolve(Capabilities.gemma, ReasoningChoice(thinking: false)).thinking == .automatic)
        #expect(resolve(Capabilities.miniCPM).thinking == .automatic)
        #expect(resolve(Capabilities.miniCPM, ReasoningChoice(thinking: true)).thinking == .enabled)
    }

    @Test func migratedGlobalOffAppliesOnlyWithoutAPerModelChoice() {
        #expect(resolve(Capabilities.qwen, globalOff: true).thinking == .disabled)
        #expect(resolve(Capabilities.qwen, ReasoningChoice(thinking: true), globalOff: true).thinking == .automatic)
        #expect(resolve(Capabilities.qwen, level: .disabled).isOn == false)
        let locked = ReasoningCapability(thinking: .alwaysOn, origin: .providerTable)
        #expect(resolve(locked, globalOff: true, engine: .remote).isOn == true)
    }

    @Test func lockedModelIgnoresAStoredOffWithANote() {
        let locked = ReasoningCapability(thinking: .alwaysOn, origin: .veniceModels)
        let resolved = resolve(locked, ReasoningChoice(thinking: false), engine: .remote)
        #expect(resolved.isOn == true && resolved.thinking == .automatic)
        #expect(resolved.notes == [.lockedOn])
        #expect(resolved.allowance == ReasoningAllowance.high)
    }

    @Test func effortBackedOffSendsTheOffValue() {
        let off = resolve(Capabilities.inkling, ReasoningChoice(thinking: false, effort: "low"))
        #expect(off == ResolvedReasoning(thinking: .automatic, isOn: false, effort: "none"))
        let byDefault = resolve(Capabilities.inkling)
        #expect(byDefault.effort == "high" && byDefault.thinking == .automatic && byDefault.isOn == true)
        #expect(resolve(Capabilities.inkling, ReasoningChoice(effort: "low")).effort == "low")
    }

    @Test func turningOnAModelWhoseDefaultIsOffPicksALevel() {
        let resolved = resolve(Capabilities.hy3, ReasoningChoice(thinking: true))
        #expect(resolved.isOn == true && resolved.effort == "low" && resolved.thinking == .automatic)
        #expect(resolve(Capabilities.hy3, ReasoningChoice(thinking: true, effort: "high")).effort == "high")
        #expect(resolve(Capabilities.hy3).effort == "no_think")
    }

    @Test func toolsHideAnEffortTheTemplateIgnoresThen() {
        #expect(resolve(Capabilities.hy3, ReasoningChoice(thinking: true), hasTools: true).effort == nil)
        #expect(resolve(Capabilities.inkling, hasTools: true).effort == "high")
    }

    @Test func storedEffortNoLongerListedFallsBackWithANote() {
        let resolved = resolve(Capabilities.inkling, ReasoningChoice(effort: "xhigh"))
        #expect(resolved.effort == "high")
        #expect(resolved.notes == [.storedEffortUnavailable("xhigh")])
        #expect(resolve(Capabilities.inkling, ReasoningChoice(effort: "none")).notes
            == [.storedEffortUnavailable("none")])
    }

    @Test func thinkingOffCapsTheEffortWhereTheModelRequiresIt() {
        let opus5 = RemoteReasoningTable.capability(preset: .anthropic, model: "claude-opus-5")
        let resolved = resolve(opus5, ReasoningChoice(thinking: false, effort: "max"), engine: .remote)
        #expect(resolved.thinking == .disabled && resolved.effort == "high")
        #expect(resolved.notes == [.effortLowered("high")])
        #expect(resolved.allowance == nil)
        let enabled = resolve(opus5, ReasoningChoice(effort: "max"), engine: .remote)
        #expect(enabled.effort == "max" && enabled.notes.isEmpty && enabled.allowance == ReasoningAllowance.high)
    }

    @Test func offNotesForCloseBlockAndMinimalReasoning() {
        #expect(resolve(Capabilities.thinkTagOnly, ReasoningChoice(thinking: false)).notes == [.offClosesBlock])
        #expect(resolve(Capabilities.thinkTagOnly, ReasoningChoice(thinking: false)).thinking == .disabled)
    }

    @Test func unknownCapabilityKeepsTodaysBehaviour() {
        #expect(resolve(.unknown) == ResolvedReasoning(budget: 512))
        #expect(resolve(.unknown, level: .disabled) == ResolvedReasoning(thinking: .disabled, isOn: false))
        #expect(resolve(.unknown, ReasoningChoice(thinking: true, effort: "max"), engine: .remote)
            == ResolvedReasoning())
        #expect(resolve(.unknown, engine: .mlx) == ResolvedReasoning(budget: 512))
    }

    @Test func noSwitchModelKeepsTheLocalLimitAndGetsNoAllowance() {
        #expect(resolve(Capabilities.lfm25) == ResolvedReasoning(budget: 512))
        #expect(resolve(Capabilities.lfm25, engine: .mlx) == ResolvedReasoning(budget: 512))
    }

    @Test func mlxGetsTheLimitLikeGGUF() {
        let on = resolve(Capabilities.gemma, ReasoningChoice(thinking: true), engine: .mlx)
        #expect(on.budget == 512 && on.allowance == nil)
        #expect(resolve(Capabilities.gemma, engine: .mlx).budget == nil, "off by default")
        #expect(resolve(Capabilities.inkling, ReasoningChoice(effort: "low"), level: .long, engine: .mlx).budget
            == 1024)
    }

    @Test func allowanceFollowsTheEffortOnEnginesWithoutABudget() {
        #expect(resolve(Capabilities.gemma, ReasoningChoice(thinking: true), engine: .remote).allowance == 8192)
        #expect(resolve(Capabilities.gemma, engine: .remote).allowance == nil)
        #expect(resolve(Capabilities.inkling, ReasoningChoice(effort: "low"), engine: .remote).allowance == 1024)
        #expect(resolve(Capabilities.inkling, engine: .remote).budget == nil)
        #expect(ReasoningAllowance.tokens(effort: "xhigh") == 8192)
        #expect(ReasoningAllowance.tokens(effort: nil) == 4096)
    }
}

@Suite struct RemoteReasoningTableTests {
    @Test func presetsWithoutDocumentedReasoningHaveNoRows() {
        for preset in [ProviderPresetID.openAI, .gemini, .xAI, .mistral, .miniMax, .openRouter, .orcaRouter, .zAI,
                       .morse, .bedrock] {
            #expect(RemoteReasoningTable.capability(preset: preset, model: "grok-4.3") == .unknown)
        }
        #expect(RemoteReasoningTable.capability(preset: .venice, model: "z-ai-glm-5-3") == .unknown)
        #expect(RemoteReasoningTable.capability(preset: .anthropic, model: "claude-3-opus") == .unknown)
        #expect(RemoteReasoningTable.capability(preset: .deepSeek, model: "deepseek-chat") == .unknown)
    }

    @Test func everyAnthropicSuggestionAndTheDefaultAreCovered() {
        let models = ProviderPreset.anthropic.suggestions + [ProviderPreset.anthropic.defaultModel ?? ""]
        for model in models {
            #expect(RemoteReasoningTable.capability(preset: .anthropic, model: model).origin == .providerTable)
        }
        for model in ProviderPreset.deepSeek.suggestions + [ProviderPreset.deepSeek.defaultModel ?? ""] {
            #expect(RemoteReasoningTable.capability(preset: .deepSeek, model: model).origin == .providerTable)
        }
    }

    @Test func anthropicRowsFollowTheDocumentedModels() {
        func row(_ model: String) -> ReasoningCapability {
            RemoteReasoningTable.capability(preset: .anthropic, model: model)
        }
        #expect(row("claude-opus-5-5").thinking == .alwaysOn)
        #expect(row("claude-opus-5-5").effort?.defaultValue == "medium")
        #expect(row("claude-fable-5-2").thinking == .alwaysOn)
        #expect(row("claude-opus-5").offRequiresEffortAtMost == "high")
        #expect(row("claude-opus-5-20261001").offRequiresEffortAtMost == "high")
        #expect(row("claude-sonnet-5-5").offRequiresEffortAtMost == "high")
        #expect(row("claude-haiku-5-5").effort?.defaultValue == "medium")
        #expect(row("claude-sonnet-5").offRequiresEffortAtMost == nil)
        #expect(row("claude-opus-4-8").thinking == .switchable(defaultOn: false))
        #expect(row("claude-opus-4-6").effort?.values == ["low", "medium", "high", "max"])
        #expect(row("claude-opus-4-5").effort?.values == ["low", "medium", "high"])
        #expect(row("claude-sonnet-4-5").effort == nil)
        #expect(row(" Claude-Haiku-4-5 ").effort == nil && row("claude-haiku-4-5").origin == .providerTable)
    }

    /// Same ids and verdicts as Core's `RemoteReasoningWireTests.anthropicIDsSharedWithTheKit`.
    @Test func remoteTableAgreesWithCoreAnthropicMatching() {
        let ids: [(model: String, known: Bool)] = [
            ("claude-fable-5-2", true), ("claude-fable-5-1", true), ("claude-mythos-5-1", true),
            ("claude-fable-5", true), (" Claude-Haiku-4-5 ", true), ("claude-opus-4-7-20260101", true),
            ("claude-opus-5-5", true), ("claude-opus-5-1", false), ("claude-sonnet-4-5-preview", false),
            ("claude-fable-6", false), ("claude-3-opus", false),
        ]
        for (model, known) in ids {
            let capability = RemoteReasoningTable.capability(preset: .anthropic, model: model)
            #expect((capability != .unknown) == known, "\(model)")
        }
    }

    @Test func deepSeekIsOffByDefaultThroughItsSwitch() {
        let capability = RemoteReasoningTable.capability(preset: .deepSeek, model: "deepseek-flash")
        let resolved = ReasoningResolution.resolve(capability: capability, choice: .modelDefault, level: .medium,
                                                   engine: .remote)
        #expect(resolved == ResolvedReasoning(thinking: .disabled, isOn: false))
        let enabled = ReasoningResolution.resolve(capability: capability, choice: ReasoningChoice(thinking: true),
                                             level: .medium, engine: .remote)
        #expect(enabled.thinking == .automatic && enabled.effort == "high" && enabled.allowance == 8192)
    }
}

/// Reasoning fields of `Fixtures/Venice/models-text.json` (fetched 2026-12-01).
@Suite struct VeniceReasoningTests {
    private func entry(_ id: String) throws -> ProviderModelEntry {
        let url = try #require(Bundle.module.url(forResource: "models-text", withExtension: "json",
                                                 subdirectory: "Fixtures/Venice"))
        let entries = try ProviderModelListDecoder.decode(Data(contentsOf: url), format: .venice)
        return try #require(entries.first { $0.id == id })
    }

    @Test func effortFieldsAreDecoded() throws {
        let glm51 = try entry("zai-org-glm-5-1")
        #expect(glm51.supportsReasoningEffort)
        #expect(glm51.reasoningEffortOptions == ["none", "low", "medium", "high"])
        #expect(glm51.defaultReasoningEffort == "low")
        let glm53 = try entry("z-ai-glm-5-3")
        #expect(glm53.supportsReasoning && !glm53.supportsReasoningEffort)
        #expect(glm53.reasoningEffortOptions.isEmpty && glm53.defaultReasoningEffort == nil)
    }

    @Test func reasoningWithoutEffortOptionsIsLockedOn() throws {
        let capability = RemoteReasoningTable.capability(venice: try entry("z-ai-glm-5-3"))
        #expect(capability.thinking == .alwaysOn && capability.effort == nil)
        #expect(RemoteReasoningTable.capability(venice: try entry("claude-opus-4-5")).thinking == .alwaysOn)
    }

    @Test func noneAmongTheOptionsIsTheOffSwitch() throws {
        let capability = RemoteReasoningTable.capability(venice: try entry("deepseek-v4-1-flash-1017-uncensored"))
        #expect(capability.thinking == .switchable(defaultOn: true))
        #expect(capability.offMechanism == .effortValue && capability.offMayKeepMinimalReasoning)
        #expect(capability.effort == EffortControl(values: ["none", "low", "high", "max"], defaultValue: "high",
                                                   offValue: "none"))
        let off = ReasoningResolution.resolve(capability: capability, choice: ReasoningChoice(thinking: false),
                                              level: .medium, engine: .remote)
        #expect(off.effort == "none" && off.notes == [.providerMayKeepMinimalReasoning])
    }

    @Test func optionsWithoutNoneAreLockedOnWithEffort() throws {
        let capability = RemoteReasoningTable.capability(venice: try entry("gemini-4-carbon"))
        #expect(capability.thinking == .alwaysOn)
        #expect(capability.effort == EffortControl(values: ["low", "medium", "high"], defaultValue: "medium"))
    }

    @Test func modelsWithoutReasoningShowNothing() throws {
        let capability = RemoteReasoningTable.capability(venice: try entry("venice-uncensored-1-2"))
        #expect(!capability.showsChip && !capability.showsEffort)
    }

    @Test func storedSnapshotIsWhatTheTableReturns() throws {
        let capability = RemoteReasoningTable.capability(venice: try entry("qwen-3-8-27b"))
        let data = ReasoningCapabilityArchive.encode(capability, modelID: "qwen-3-8-27b")
        let restored = ReasoningCapabilityArchive.decode(data, modelID: "qwen-3-8-27b")
        #expect(RemoteReasoningTable.capability(preset: .venice, model: "qwen-3-8-27b", veniceSnapshot: restored)
            == capability)
        #expect(capability.effort?.defaultValue == "xhigh")
    }
}

@Suite struct ReasoningControlTextTests {
    @Test func copyIsSpanish() {
        #expect(ReasoningControlText.chipTitle == "Pensamiento")
        #expect(ReasoningControlText.effortTitle == "Esfuerzo")
        #expect(ReasoningControlText.lockedOnNote == "No se puede desactivar el razonamiento en este modelo")
        #expect(["none", "minimal", "low", "medium", "high", "xhigh", "max", "light", "moderate", "deep", "no_think"]
            .map(ReasoningControlText.levelName) == ["Sin razonamiento", "Mínimo", "Bajo", "Medio", "Alto",
                                                     "Muy alto", "Máximo", "Ligero", "Moderado", "Profundo",
                                                     "no_think"])
    }

    @Test func chipAndVoiceOverCarryTheLevel() {
        let enabled = ResolvedReasoning(isOn: true, effort: "medium")
        #expect(ReasoningControlText.chipLabel(enabled) == "Pensamiento · Medio")
        #expect(ReasoningControlText.accessibilityLabel(enabled) == "Pensamiento, activado, esfuerzo medio")
        let off = ResolvedReasoning(isOn: false, effort: "none")
        #expect(ReasoningControlText.chipLabel(off) == "Pensamiento")
        #expect(ReasoningControlText.accessibilityLabel(off) == "Pensamiento, desactivado")
        #expect(ReasoningControlText.accessibilityLabel(ResolvedReasoning()) == "Pensamiento, lo decide el modelo")
    }

    @Test func pickerMarksTheDefaultAndNotesRead() {
        let control = EffortControl(values: ["low", "high"], defaultValue: "high")
        #expect(ReasoningControlText.pickerTitle("high", control: control) == "Alto (predeterminado)")
        #expect(ReasoningControlText.pickerTitle("low", control: control) == "Bajo")
        #expect(ReasoningControlText.note(.effortLowered("high"))
            == "Sin pensamiento, este modelo admite como máximo el esfuerzo Alto.")
        #expect(ReasoningControlText.note(.lockedOn) == ReasoningControlText.lockedOnNote)
    }
}

@Suite struct ReasoningLabelTests {
    @Test func defaultAndExplicitEqualChoiceProduceTheSameLabel() {
        let byDefault = ReasoningResolution.resolve(capability: Capabilities.inkling, choice: .modelDefault,
                                                    level: .medium, engine: .gguf)
        let explicit = ReasoningResolution.resolve(capability: Capabilities.inkling,
                                                   choice: ReasoningChoice(thinking: true, effort: "high"),
                                                   level: .medium, engine: .gguf)
        let first = ReasoningLabel(resolved: byDefault, capability: Capabilities.inkling)
        #expect(first == ReasoningLabel(resolved: explicit, capability: Capabilities.inkling))
        #expect(first.text == "think=on;effort=high;limit=512")
    }

    @Test func unknownDefaultsReadAutoAndDefault() {
        let capability = ReasoningCapability(thinking: .switchable(defaultOn: nil),
                                             effort: EffortControl(values: ["low", "high"]), origin: .template)
        let resolved = ReasoningResolution.resolve(capability: capability, choice: .modelDefault, level: .short,
                                                   engine: .gguf)
        #expect(ReasoningLabel(resolved: resolved, capability: capability).text
            == "think=auto;effort=default;limit=256")
        let off = ReasoningResolution.resolve(capability: Capabilities.qwen, choice: ReasoningChoice(thinking: false),
                                              level: .short, engine: .gguf)
        #expect(ReasoningLabel(resolved: off, capability: Capabilities.qwen).text == "think=off;effort=-;limit=-")
    }

    @Test func labelsRoundTripAndGarbageIsRejected() {
        let texts = ["think=on;effort=high;limit=512", "think=off;effort=-;limit=-",
                     "think=auto;effort=default;limit=-"]
        for text in texts {
            #expect(ReasoningLabel.parse(text)?.text == text)
        }
        #expect(ReasoningLabel.parse("think=maybe;effort=-;limit=-") == nil)
        #expect(ReasoningLabel.parse("think=on;effort=-;limit=mucho") == nil)
        #expect(ReasoningLabel.parse("think=on") == nil)
        #expect(ReasoningLabel.parse(nil) == nil)
    }

    @Test func legacyLabelsParseOnlyWhereTheRenderIsUnchanged() {
        #expect(ReasoningLabel.parse("off") == ReasoningLabel(think: .disabled))
        #expect(ReasoningLabel.parse("auto:512") == nil)
        let defaults = ReasoningLabel(think: .enabled)
        #expect(ReasoningLabel.parse("auto:512", legacyDefaults: defaults)
            == ReasoningLabel(think: .enabled, limit: 512))
        #expect(ReasoningLabel.sameRun(saved: "auto:512", current: ReasoningLabel(think: .enabled, limit: 512),
                                       legacyDefaults: defaults))
        #expect(!ReasoningLabel.sameRun(saved: "auto:512", current: ReasoningLabel(think: .enabled, limit: 512)))
        #expect(!ReasoningLabel.sameRun(saved: "off",
                                        current: ReasoningLabel(think: .disabled, effort: .level("none"))))
    }

    @Test func reportTextReadsNewLabels() {
        #expect(ReasoningSetting.reportText("think=on;effort=medium;limit=512")
            == "Razonamiento: Pensamiento activado, esfuerzo medio, hasta 512 tokens.")
        #expect(ReasoningSetting.reportText("think=off;effort=-;limit=-") == "Razonamiento: Pensamiento desactivado.")
        #expect(ReasoningSetting.reportText("off") == "Razonamiento: desactivado.")
    }
}

@Suite struct ReasoningSettingMigrationTests {
    @Test func storedDisabledBecomesMediumPlusGlobalOff() {
        #expect(ReasoningSetting.perModelMigration("disabled") == ("medium", true))
        #expect(ReasoningSetting.perModelMigration("automatic") == ("medium", false))
        #expect(ReasoningSetting.perModelMigration("long") == (nil, false))
        #expect(ReasoningSetting.perModelMigration(nil) == (nil, false))
        #expect(ReasoningSetting.limitCases == [.short, .medium, .long])
    }

    @Test func migrationWritesOnceAndIsIdempotent() throws {
        let suite = "ReasoningSettingMigrationTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("disabled", forKey: ReasoningSetting.defaultsKey)
        ReasoningSetting.migrateToPerModelThinking(defaults)
        #expect(defaults.string(forKey: ReasoningSetting.defaultsKey) == "medium")
        #expect(defaults.bool(forKey: ReasoningSetting.thinkingOffDefaultsKey))
        defaults.set(false, forKey: ReasoningSetting.thinkingOffDefaultsKey)
        ReasoningSetting.migrateToPerModelThinking(defaults)
        #expect(!defaults.bool(forKey: ReasoningSetting.thinkingOffDefaultsKey))
    }
}
