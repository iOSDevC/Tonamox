import Foundation
import Testing
@testable import TerminalBridgeKit

private enum Facts {
    static let qwen = TemplateReasoningFacts(canDisableThinking: true, opensReasoningBlock: true)
    static let gemma = TemplateReasoningFacts(canEnableThinking: true)
    static let miniCPM = TemplateReasoningFacts(canDisableThinking: true, canEnableThinking: true)
    static let inkling = TemplateReasoningFacts(effortValues: ["none", "minimal", "low", "medium", "high", "max"],
                                                effortDefault: "high")
    static let hy3 = TemplateReasoningFacts(effortValues: ["no_think", "low", "high"], effortDefault: "no_think",
                                            effortIgnoredWithTools: true)
    static let deepSeekV4 = TemplateReasoningFacts(canDisableThinking: true, effortValues: ["none", "max"],
                                                   effortDefault: "none", effortRequiresThinking: true)
    static let qwen4 = TemplateReasoningFacts(canDisableThinking: true, effortValues: ["low", "high", "xhigh", "off"],
                                              effortDefault: "high", opensReasoningBlock: true)
    static let thinkTag = TemplateReasoningFacts(opensReasoningBlock: true)
}

private func local(_ facts: TemplateReasoningFacts?, catalogue: Bool? = nil,
                   engine: ReasoningEngineKind = .gguf) -> ReasoningCapability {
    ReasoningCapability.local(template: facts, catalogueThinkingByDefault: catalogue, engine: engine)
}

@Suite struct LocalReasoningCapabilityTests {
    @Test func templateSwitchGivesTheDefaultTheRendersShowed() {
        #expect(local(Facts.qwen).thinking == .switchable(defaultOn: true))
        #expect(local(Facts.qwen).offMechanism == .switchField && local(Facts.qwen).origin == .template)
        #expect(local(Facts.gemma).thinking == .switchable(defaultOn: false))
        #expect(local(Facts.miniCPM).thinking == .switchable(defaultOn: nil))
    }

    @Test func effortOffValueBecomesTheSwitch() {
        let inkling = local(Facts.inkling)
        #expect(inkling.thinking == .switchable(defaultOn: true) && inkling.offMechanism == .effortValue)
        #expect(inkling.effort == EffortControl(values: Facts.inkling.effortValues, defaultValue: "high",
                                                offValue: "none"))
        let hy3 = local(Facts.hy3)
        #expect(hy3.thinking == .switchable(defaultOn: false) && hy3.effort?.offValue == "no_think")
        #expect(hy3.effortIgnoredWithTools)
    }

    @Test func anOffLevelNextToASwitchIsNotOfferedAsALevel() {
        let qwen4 = local(Facts.qwen4)
        #expect(qwen4.thinking == .switchable(defaultOn: true) && qwen4.offMechanism == .switchField)
        #expect(qwen4.effort?.offValue == "off" && qwen4.effort?.pickerValues == ["low", "high", "xhigh"])
    }

    @Test func effortThatNeedsThinkingOffersTheModelDefaultInsteadOfNone() throws {
        let v4 = local(Facts.deepSeekV4)
        #expect(v4.effort == EffortControl(values: ["max"]))
        #expect(ReasoningControlText.effortOptions(try #require(v4.effort)).map(\.title)
            == [ReasoningControlText.modelDefaultEffort, "Máximo"])
    }

    @Test func reasoningWithoutASwitchIsClosedOnLocalEngines() {
        #expect(local(Facts.thinkTag).thinking == .switchable(defaultOn: true))
        #expect(local(Facts.thinkTag).offMechanism == .closeBlock)
        #expect(local(Facts.thinkTag, engine: .mlx).thinking == .switchable(defaultOn: true))
        #expect(local(Facts.thinkTag, engine: .mlx).offMechanism == .closeBlock)
        #expect(local(Facts.thinkTag, engine: .remote).thinking == .alwaysOn)
        #expect(local(Facts.thinkTag, engine: .mlxVision).thinking == .alwaysOn)
        #expect(local(nil, catalogue: true, engine: .mlxVision).thinking == .alwaysOn)
        #expect(local(TemplateReasoningFacts(), catalogue: true).origin == .catalogue)
        #expect(local(TemplateReasoningFacts(), catalogue: true).offMechanism == .closeBlock)
    }

    @Test func onDiskEngineKindFollowsCoresTextGate() {
        #expect(ReasoningEngineKind.local(isGGUF: true, isTextModel: false) == .gguf)
        #expect(ReasoningEngineKind.local(isGGUF: false, isTextModel: true) == .mlx)
        #expect(ReasoningEngineKind.local(isGGUF: false, isTextModel: false) == .mlxVision)
        #expect(!ReasoningEngineKind.mlxVision.closesReasoningBlock && ReasoningEngineKind.mlx.closesReasoningBlock)
    }

    @Test func noTemplateUsesOnlyTheCatalogue() {
        #expect(local(nil) == .unknown)
        #expect(local(nil, catalogue: false) == .unknown)
        #expect(local(nil, catalogue: true).thinking == .switchable(defaultOn: true))
        #expect(local(nil, catalogue: true, engine: .mlx).thinking == .switchable(defaultOn: true))
    }

    @Test func templateWithoutControlsShowsNothingButSaysWhenItUsesAnUnsupportedOne() {
        let plain = local(TemplateReasoningFacts())
        #expect(plain.thinking == .unavailable && plain.origin == .template && !plain.showsChip)
        #expect(local(TemplateReasoningFacts(hasUnsupportedControl: true)).hasUnsupportedControl)
    }
}

@Suite struct TemplateReasoningArchiveTests {
    @Test func entryIsReusedOnlyForTheSameFileAndProbeVersion() {
        let date = Date(timeIntervalSince1970: 1_800_000_000.5)
        let print = TemplateReasoningArchive.fingerprint(size: 42, modified: date, probeVersion: 1)
        #expect(print == "42/1800000000500/v1")
        let entries = ["gguf": TemplateReasoningArchive.Entry(fingerprint: print, facts: Facts.qwen),
                       "bare": TemplateReasoningArchive.Entry(fingerprint: print, facts: nil)]
        let decoded = TemplateReasoningArchive.decode(TemplateReasoningArchive.encode(entries))
        #expect(decoded == entries)
        #expect(TemplateReasoningArchive.entry(in: decoded, id: "gguf", fingerprint: print)?.facts == Facts.qwen)
        let newer = TemplateReasoningArchive.fingerprint(size: 42, modified: date, probeVersion: 2)
        #expect(TemplateReasoningArchive.entry(in: decoded, id: "gguf", fingerprint: newer) == nil)
        #expect(TemplateReasoningArchive.decode(Data("x".utf8)).isEmpty)
    }
}

@Suite struct ReasoningChoiceEditingTests {
    private let qwen = local(Facts.qwen)
    private let inkling = local(Facts.inkling)

    @Test func toggleStoresOnlyADifferenceFromTheDefault() {
        let off = ReasoningChoice.modelDefault.toggled(capability: qwen, globalThinkingOff: false, level: .medium)
        #expect(off == ReasoningChoice(thinking: false))
        #expect(off.toggled(capability: qwen, globalThinkingOff: false, level: .medium) == .modelDefault)
    }

    @Test func toggleUnderTheGlobalOffStoresOn() {
        let on = ReasoningChoice.modelDefault.toggled(capability: qwen, globalThinkingOff: true, level: .medium)
        #expect(on == ReasoningChoice(thinking: true))
        #expect(on.toggled(capability: qwen, globalThinkingOff: true, level: .medium) == .modelDefault)
    }

    @Test func lockedModelKeepsItsChoice() {
        let locked = ReasoningCapability(thinking: .alwaysOn, origin: .veniceModels)
        #expect(ReasoningChoice.modelDefault.toggled(capability: locked, globalThinkingOff: false, level: .medium)
            == .modelDefault)
    }

    @Test func choosingALevelWhileOffTurnsThinkingOnAndTheDefaultLevelIsNotStored() {
        let off = ReasoningChoice(thinking: false)
        #expect(off.choosingEffort("low", capability: inkling, globalThinkingOff: false, level: .medium)
            == ReasoningChoice(effort: "low"))
        #expect(ReasoningChoice(effort: "low").choosingEffort("high", capability: inkling, globalThinkingOff: false,
                                                              level: .medium) == .modelDefault)
    }

    @Test func choosingALevelWhileTheModelDecidesTurnsThinkingOn() {
        let facts = TemplateReasoningFacts(canDisableThinking: true, canEnableThinking: true, effortValues: ["max"],
                                           effortRequiresThinking: true)
        let triState = ReasoningCapability.local(template: facts, catalogueThinkingByDefault: nil, engine: .gguf)
        let chosen = ReasoningChoice.modelDefault.choosingEffort("max", capability: triState,
                                                                 globalThinkingOff: false, level: .medium)
        #expect(chosen == ReasoningChoice(thinking: true, effort: "max"))
        let resolved = ReasoningResolution.resolve(capability: triState, choice: chosen, level: .medium, engine: .gguf)
        #expect(resolved.thinking == .enabled && resolved.effort == "max")
    }

    @Test func effortThatAppliesWhenOffLeavesThinkingOff() {
        let opus5 = RemoteReasoningTable.capability(preset: .anthropic, model: "claude-opus-5")
        let off = ReasoningChoice(thinking: false)
        #expect(off.choosingEffort("low", capability: opus5, globalThinkingOff: false, level: .medium)
            == ReasoningChoice(thinking: false, effort: "low"))
    }
}

@Suite struct LocalReasoningRequestTests {
    private func plan(_ resolved: ResolvedReasoning, engine: ReasoningEngineKind = .gguf, enforces: Bool = true,
                      window: Int? = nil) -> (budget: ReplyBudget, request: LocalReasoningRequest) {
        ReplyBudget.planned(answer: 512, resolved: resolved, engine: engine, enforcesBudget: enforces,
                            window: window, promptTokens: 200)
    }

    @Test(arguments: ReasoningSetting.allCases)
    func unknownModelPlansAsBefore(_ level: ReasoningSetting) {
        let resolved = ReasoningResolution.resolve(capability: .unknown, choice: .modelDefault, level: level,
                                                   engine: .gguf)
        let old = ReplyBudget.planned(answer: 512, reasoning: level, enforcesBudget: true, window: 900,
                                      promptTokens: 200)
        let new = plan(resolved, window: 900)
        #expect(new.budget == old.budget)
        #expect(new.request.budget == old.reasoningRequest)
        #expect(new.request.thinking == (old.reasoningRequest == nil ? .disabled : .automatic))
    }

    @Test func offIsSentAsDisabledWithTheOffEffort() {
        let resolved = ReasoningResolution.resolve(capability: local(Facts.inkling),
                                                   choice: ReasoningChoice(thinking: false), level: .medium,
                                                   engine: .gguf)
        #expect(plan(resolved).request == LocalReasoningRequest(thinking: .disabled, budget: nil, effort: "none"))
    }

    @Test func ggufAndMLXOnGetTheLimit() {
        let gemma = local(Facts.gemma)
        let on = ReasoningChoice(thinking: true)
        let gguf = plan(ReasoningResolution.resolve(capability: gemma, choice: on, level: .long, engine: .gguf))
        #expect(gguf.request == LocalReasoningRequest(thinking: .enabled, budget: 1024, effort: nil))
        let resolved = ReasoningResolution.resolve(capability: local(Facts.gemma, engine: .mlx), choice: on,
                                                   level: .long, engine: .mlx)
        let mlx = plan(resolved, engine: .mlx)
        #expect(mlx.request == LocalReasoningRequest(thinking: .enabled, budget: 1024, effort: nil))
        #expect(mlx.budget.answerTokens == 512 && mlx.budget.reasoningTokens == 1024)
        // A vision model reports no enforced budget: Core adds the limit to the reply instead, nothing is reserved.
        let vision = plan(resolved, engine: .mlx, enforces: false)
        #expect(vision.request == LocalReasoningRequest(thinking: .enabled, budget: 1024, effort: nil))
        #expect(vision.budget.reasoningTokens == nil)
    }

    @Test func mlxVisionGetsTheAllowanceAndNoCloseWhenOff() {
        let thinkTag = local(Facts.thinkTag, engine: .mlxVision)
        let on = ReasoningResolution.resolve(capability: thinkTag, choice: .modelDefault, level: .long,
                                             engine: .mlxVision)
        #expect(on.budget == nil && on.allowance == ReasoningAllowance.tokens(effort: nil, engine: .mlxVision))
        let off = ReasoningResolution.resolve(capability: thinkTag, choice: ReasoningChoice(thinking: false),
                                              level: .long, engine: .mlxVision)
        #expect(off.notes == [.lockedOn] && !off.notes.contains(.offClosesBlock))
        #expect(plan(off, engine: .mlxVision, enforces: false).request.thinking != .disabled)
    }
}

@Suite struct RemoteReasoningFieldsTests {
    @Test func deepSeekDefaultIsSentOffAndVeniceOffAsItsEffort() {
        let deepSeek = RemoteReasoningTable.capability(preset: .deepSeek, model: "deepseek-flash")
        #expect(ReasoningResolution.resolve(capability: deepSeek, choice: .modelDefault, level: .medium,
                                            engine: .remote).remoteFields == RemoteReasoningFields(thinking: false))
        let venice = ReasoningCapability(
            thinking: .switchable(defaultOn: true), offMechanism: .effortValue,
            effort: EffortControl(values: ["none", "low", "high"], defaultValue: "low", offValue: "none"),
            origin: .veniceModels)
        let off = ReasoningResolution.resolve(capability: venice, choice: ReasoningChoice(thinking: false),
                                              level: .medium, engine: .remote)
        #expect(off.remoteFields == RemoteReasoningFields(effort: "none") && off.allowance == nil)
    }

    @Test func unknownModelSendsNothing() {
        let resolved = ReasoningResolution.resolve(capability: .unknown, choice: ReasoningChoice(thinking: false),
                                                   level: .medium, engine: .remote)
        #expect(resolved.remoteFields == nil && resolved.allowance == nil)
    }

    @Test func remoteBudgetsAnUnknownDefaultLikeCore() {
        #expect(ReasoningAllowance.tokens(effort: nil, engine: .remote) == 8192)
        #expect(ReasoningAllowance.tokens(effort: nil, engine: .mlx) == 4096)
        let sonnet45 = RemoteReasoningTable.capability(preset: .anthropic, model: "claude-sonnet-4-5")
        let on = ReasoningResolution.resolve(capability: sonnet45, choice: ReasoningChoice(thinking: true),
                                             level: .medium, engine: .remote)
        #expect(on.remoteFields == RemoteReasoningFields(thinking: true) && on.allowance == 8192)
    }

    @Test func consentNamesTheAddedTokens() {
        let lines = RemoteTurnDisclosure.lines(pastedOutputBytes: nil, isCloud: true, reasoningAllowance: 4096)
        #expect(lines.contains(ReasoningControlText.consentAllowanceLine(tokens: 4096)))
        #expect(lines.contains { $0.contains("4096 tokens de margen") })
        #expect(RemoteTurnDisclosure.lines(pastedOutputBytes: nil, isCloud: true, reasoningAllowance: 0)
            == RemoteTurnDisclosure.lines(pastedOutputBytes: nil, isCloud: true))
    }
}

@Suite struct ReasoningControlRowsTests {
    private func rows(_ capability: ReasoningCapability, _ choice: ReasoningChoice = .modelDefault,
                      engine: ReasoningEngineKind? = .gguf, hasTools: Bool = false) -> ReasoningControlRows {
        let resolved = ReasoningResolution.resolve(capability: capability, choice: choice, level: .medium,
                                                   engine: engine ?? .gguf, hasTools: hasTools)
        return ReasoningControlRows(capability: capability, resolved: resolved, engine: engine, hasTools: hasTools)
    }

    @Test func ggufSwitchShowsTheLimitOnlyWhileOn() {
        let on = rows(local(Facts.qwen))
        #expect(on.showsThinking && !on.thinkingLocked && on.showsLimit && !on.showsEffort)
        #expect(on.footer == ReasoningControlText.footer(engine: .gguf))
        #expect(!rows(local(Facts.qwen), ReasoningChoice(thinking: false)).showsLimit)
    }

    @Test func mlxShowsTheLimitWithTheGGUFFooter() {
        let on = rows(local(Facts.qwen, engine: .mlx), engine: .mlx)
        #expect(on.showsLimit)
        #expect(on.footer == ReasoningControlText.footer(engine: .gguf))
        #expect(!rows(local(Facts.qwen, engine: .mlx), ReasoningChoice(thinking: false), engine: .mlx).showsLimit)
    }

    @Test func mlxVisionShowsNoLimitAndItsOwnFooter() {
        let vision = rows(local(Facts.qwen, engine: .mlxVision), engine: .mlxVision)
        #expect(!vision.showsLimit && vision.showsThinking)
        #expect(vision.footer == ReasoningControlText.footer(engine: .mlxVision))
        #expect(vision.footer != ReasoningControlText.footer(engine: .gguf))
    }

    @Test func lockedModelSaysItCannotBeTurnedOff() {
        let locked = rows(ReasoningCapability(thinking: .alwaysOn, origin: .veniceModels), engine: .remote)
        #expect(locked.thinkingLocked && locked.notes == [ReasoningControlText.lockedOnNote] && !locked.showsLimit)
        let stored = rows(ReasoningCapability(thinking: .alwaysOn, origin: .veniceModels),
                          ReasoningChoice(thinking: false), engine: .remote)
        #expect(stored.notes == [ReasoningControlText.lockedOnNote])
    }

    @Test func effortRowFollowsTheStateAndTheTools() {
        #expect(rows(local(Facts.inkling)).showsEffort)
        #expect(!rows(local(Facts.inkling), ReasoningChoice(thinking: false)).showsEffort)
        #expect(rows(local(Facts.hy3), ReasoningChoice(thinking: true)).showsEffort)
        #expect(!rows(local(Facts.hy3), ReasoningChoice(thinking: true), hasTools: true).showsEffort)
        let opus5 = RemoteReasoningTable.capability(preset: .anthropic, model: "claude-opus-5")
        #expect(rows(opus5, ReasoningChoice(thinking: false), engine: .remote).showsEffort)
    }

    @Test func enginesWithoutControlsShowNothing() {
        let none = ReasoningControlRows(showsThinking: false, thinkingLocked: false, showsEffort: false,
                                        showsLimit: false, notes: [], footer: nil)
        #expect(rows(.unknown, engine: .remote) == none)
        #expect(rows(local(Facts.qwen), engine: nil) == none)
        #expect(rows(.unknown).showsLimit && rows(.unknown).footer != nil)
        #expect(rows(local(TemplateReasoningFacts(hasUnsupportedControl: true)))
            .notes == [ReasoningControlText.unsupportedControlNote])
    }
}
