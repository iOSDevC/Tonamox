import Foundation
import TerminalBridgeKit
import TonamoxCore

/// Per-model «Pensamiento» and «Esfuerzo»: the capability, found without loading weights, the stored choice, and
/// what each engine is sent. The rules live in the Kit (`ReasoningResolution`); this is the app's storage and glue.
enum ReasoningControls {
    static func engineKind(of choice: ModelChoice) -> ReasoningEngineKind? {
        switch choice.kind {
        case .onDisk(let weights): localEngineKind(of: weights)
        case .remote: .remote
        case .appleIntelligence: nil
        #if DEBUG
        case .echo: nil
        #endif
        }
    }

    static func localEngineKind(of weights: Model) -> ReasoningEngineKind {
        .local(isGGUF: weights.format == .gguf, isTextModel: weights.category == .text)
    }

    /// A preset's choice id is shared by all its models, so the model id goes with it.
    static func choiceKey(for choice: ModelChoice) -> String {
        guard case .remote(.preset(let id)) = choice.kind,
              let model = RemoteTargets.modelID(for: ProviderPreset.preset(id)) else { return choice.id }
        return choice.id + "#" + model
    }

    static func storedChoice(for choice: ModelChoice, defaults: UserDefaults = .standard) -> ReasoningChoice {
        ReasoningChoiceArchive.decode(defaults.data(forKey: ReasoningChoiceArchive.defaultsKey))[choiceKey(for: choice)]
            ?? .modelDefault
    }

    static func globalThinkingOff(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: ReasoningSetting.thinkingOffDefaultsKey)
    }

    /// What `choice`'s engine is asked for, from the stored choice; read when the engine is made.
    static func resolved(for choice: ModelChoice, level: ReasoningSetting) -> ResolvedReasoning {
        guard let engine = engineKind(of: choice) else { return ResolvedReasoning() }
        return ReasoningResolution.resolve(
            capability: capability(for: choice), choice: storedChoice(for: choice),
            globalThinkingOff: globalThinkingOff(), level: level, engine: engine)
    }

    /// The battery's reasoning for `choice` (owner Q3). `capability` overrides the lookup, for a view body that must
    /// not probe.
    static func battery(for choice: ModelChoice, level: ReasoningSetting,
                        capability known: ReasoningCapability? = nil) -> BatteryReasoning {
        let engine = engineKind(of: choice)
        return BatteryReasoning(
            capability: engine == nil ? .unknown : known ?? capability(for: choice),
            choice: storedChoice(for: choice), globalThinkingOff: globalThinkingOff(), level: level, engine: engine)
    }

    // MARK: Capability

    /// nil only for an on-disk model whose template was not probed for its current file yet.
    static func cachedCapability(for choice: ModelChoice) -> ReasoningCapability? {
        switch choice.kind {
        case .onDisk(let weights):
            guard let file = ChatTemplateReasoningProbe.templateFile(of: weights) else { return .unknown }
            let entries = TemplateReasoningArchive.decode(
                UserDefaults.standard.data(forKey: TemplateReasoningArchive.defaultsKey))
            guard let entry = TemplateReasoningArchive.entry(in: entries, id: choice.id,
                                                             fingerprint: fingerprint(of: file)) else { return nil }
            return localCapability(choice, weights: weights, facts: entry.facts)
        case .remote(let kind):
            return remoteCapability(kind)
        case .appleIntelligence:
            return .unknown
        #if DEBUG
        case .echo:
            return .unknown
        #endif
        }
    }

    /// Probes the template on a cache miss (header pages of the GGUF, or the snapshot's JSON); never the weights.
    static func capability(for choice: ModelChoice) -> ReasoningCapability {
        if let cached = cachedCapability(for: choice) { return cached }
        guard case .onDisk(let weights) = choice.kind else { return .unknown }
        let entry = probeEntry(weights)
        remember(entry, id: choice.id)
        return localCapability(choice, weights: weights, facts: entry?.facts)
    }

    /// ``capability(for:)`` with the probe off the main actor, for the chip and the settings rows.
    static func capabilityProbingInBackground(for choice: ModelChoice) async -> ReasoningCapability {
        if let cached = cachedCapability(for: choice) { return cached }
        guard case .onDisk(let weights) = choice.kind else { return .unknown }
        let entry = await Task.detached(priority: .userInitiated) { probeEntry(weights) }.value
        remember(entry, id: choice.id)
        return localCapability(choice, weights: weights, facts: entry?.facts)
    }

    /// Venice publishes per-model reasoning in its list; kept for the model picked from it (owner Q4).
    static func rememberVeniceCapability(of entry: ProviderModelEntry, defaults: UserDefaults = .standard) {
        let capability = RemoteReasoningTable.capability(venice: entry)
        defaults.set(ReasoningCapabilityArchive.encode(capability, modelID: entry.id),
                     forKey: ReasoningCapabilityArchive.defaultsKey(for: .venice))
    }

    private static func localCapability(
        _ choice: ModelChoice, weights: Model, facts: TemplateReasoningFacts?
    ) -> ReasoningCapability {
        // A catalogue GGUF is rebuilt as a local file without the catalogue fields, so its entry is looked up by id.
        let catalogue = choice.catalogueID.flatMap { ModelRegistry.shared.model(id: $0) }?.thinkingByDefault
            ?? weights.thinkingByDefault
        return ReasoningCapability.local(template: facts, catalogueThinkingByDefault: catalogue,
                                         engine: localEngineKind(of: weights))
    }

    private static func remoteCapability(_ kind: RemoteEngineKind) -> ReasoningCapability {
        guard case .preset(let id) = kind, let model = RemoteTargets.modelID(for: ProviderPreset.preset(id)) else {
            return .unknown
        }
        let snapshot = ReasoningCapabilityArchive.decode(
            UserDefaults.standard.data(forKey: ReasoningCapabilityArchive.defaultsKey(for: .venice)), modelID: model)
        return RemoteReasoningTable.capability(preset: id, model: model, veniceSnapshot: snapshot)
    }

    private static func remember(_ entry: TemplateReasoningArchive.Entry?, id: String) {
        guard let entry else { return }
        let defaults = UserDefaults.standard
        var entries = TemplateReasoningArchive.decode(defaults.data(forKey: TemplateReasoningArchive.defaultsKey))
        entries[id] = entry
        defaults.set(TemplateReasoningArchive.encode(entries), forKey: TemplateReasoningArchive.defaultsKey)
    }

    nonisolated private static func probeEntry(_ weights: Model) -> TemplateReasoningArchive.Entry? {
        guard let file = ChatTemplateReasoningProbe.templateFile(of: weights) else { return nil }
        return TemplateReasoningArchive.Entry(
            fingerprint: fingerprint(of: file),
            facts: ChatTemplateReasoningProbe.probe(downloaded: weights).map(facts))
    }

    nonisolated private static func fingerprint(of file: URL) -> String {
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.resolvingSymlinksInPath().path)
        return TemplateReasoningArchive.fingerprint(
            size: (attributes?[.size] as? NSNumber)?.int64Value, modified: attributes?[.modificationDate] as? Date,
            probeVersion: ChatTemplateReasoning.probeVersion)
    }

    nonisolated private static func facts(_ probed: ChatTemplateReasoning) -> TemplateReasoningFacts {
        TemplateReasoningFacts(
            canDisableThinking: probed.canDisableThinking, canEnableThinking: probed.canEnableThinking,
            effortValues: probed.effortValues, effortDefault: probed.effortDefault,
            effortRequiresThinking: probed.effortRequiresThinking,
            effortIgnoredWithTools: probed.effortIgnoredWithTools, opensReasoningBlock: probed.openedTag != nil,
            hasUnsupportedControl: !probed.unsupportedVariables.isEmpty)
    }

    // MARK: Engine requests

    static func options(_ request: LocalReasoningRequest) -> ReasoningOptions {
        let mode: ReasoningOptions.ThinkingMode = switch request.thinking {
        case .automatic: .automatic
        case .disabled: .disabled
        case .enabled: .enabled
        }
        return ReasoningOptions(thinking: mode, budget: request.budget, effort: request.effort)
    }

    static func remoteReasoning(_ resolved: ResolvedReasoning) -> RemoteReasoning? {
        resolved.remoteFields.map { RemoteReasoning(thinking: $0.thinking, effort: $0.effort) }
    }
}
