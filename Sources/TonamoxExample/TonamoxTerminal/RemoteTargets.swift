import Foundation
import TerminalBridgeKit
import TonamoxCore

/// The remote engines' targets. Keys live only in the keychain (App Group access group, never logged); model ids and
/// the «Otro» server's address live in `UserDefaults`.
enum RemoteTargets {
    static let cloudAllowedKey = "remote.allowCloud"

    /// The SDK's defaults where it has a preset (Claude's and OpenAI's are the only ids the cost ledger prices);
    /// the other presets carry their own, and OpenRouter has none.
    static func defaultModel(for preset: ProviderPreset) -> String? {
        switch preset.id {
        case .anthropic: RemoteTarget.defaultAnthropicModel
        case .openAI: RemoteTarget.defaultOpenAIModel
        case .gemini: RemoteTarget.defaultGeminiModel
        case .xAI, .mistral, .deepSeek, .miniMax, .openRouter, .orcaRouter, .silkCompute, .zAI, .morse, .venice,
             .bedrock: preset.defaultModel
        }
    }

    /// The model id sent: the one the owner chose, or the default; nil for OpenRouter until one is chosen.
    static func modelID(for preset: ProviderPreset, defaults: UserDefaults = .standard) -> String? {
        preset.modelID(saved: defaults.string(forKey: preset.modelDefaultsKey), fallback: defaultModel(for: preset))
    }

    static func hasKey(_ preset: ProviderPreset) -> Bool {
        KeychainStore.hasKey(for: preset.keychainAccount)
    }

    /// The presets with a saved key; only whether one exists is read, never the key.
    static func keyedPresets() -> Set<ProviderPresetID> {
        Set(ProviderPreset.all.filter(hasKey).map(\.id))
    }

    /// The «Otro» entry and whether a key is saved for it. `isRequested` shows its card before anything is saved.
    static func customStatus(defaults: UserDefaults = .standard, isRequested: Bool = false) -> CustomProviderStatus {
        CustomProviderStatus(entry: CustomProvider.stored(in: defaults),
                             hasKey: KeychainStore.hasKey(for: CustomProvider.keychainAccount),
                             isRequested: isRequested)
    }

    /// The owner chose to keep the cloud switch across launches; every message still asks before it leaves.
    @MainActor static func restoreCloudPermission(defaults: UserDefaults = .standard) {
        HybridSettings.shared.policy.allowCloud = defaults.bool(forKey: cloudAllowedKey)
    }

    @MainActor static func saveCloudPermission(defaults: UserDefaults = .standard) {
        defaults.set(HybridSettings.shared.policy.allowCloud, forKey: cloudAllowedKey)
    }

    struct ServerConfig: Equatable {
        let address: CompatibleServerAddress
        let modelID: String
    }

    /// nil until the form saved an address that still parses and a model id.
    static func serverConfig(defaults: UserDefaults = .standard) -> ServerConfig? {
        guard let entry = CustomProvider.stored(in: defaults), entry.isConfigured,
              let address = entry.parsedAddress else { return nil }
        return ServerConfig(address: address, modelID: entry.modelID.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// A non-2xx reply as the chat shows it: the provider's name, its console for a 402, and its own message
    /// sanitized and capped by the Kit, with the stored key redacted in case the provider echoes it.
    static func httpFailure(kind: RemoteEngineKind, status: Int, body: String) -> RemoteHTTPFailure {
        switch kind {
        case .preset(let id):
            let preset = ProviderPreset.preset(id)
            return RemoteHTTPFailure(
                status: status, providerName: preset.displayName, consoleURL: preset.keyConsoleURL, body: body,
                redacting: KeychainStore.read(for: preset.keychainAccount).map { [$0] } ?? [])
        case .compatibleServer:
            return RemoteHTTPFailure(status: status, body: body, redacting: serverKey().map { [$0] } ?? [])
        }
    }

    /// The saved key, only while the address still has the origin the key was saved for.
    static func serverKey(defaults: UserDefaults = .standard) -> String? {
        guard CustomProvider.stored(in: defaults)?.keyMatchesAddress == true else { return nil }
        return KeychainStore.read(for: CustomProvider.keychainAccount)
    }

    /// Presets once their key is saved, and the «Otro» server once it is configured or has a key; none at all is
    /// the «Remoto» tab's empty state.
    static func rows(policy: EscalationPolicy) -> [RemoteChoiceRow] {
        let presets = RemoteTabContent.visiblePresets(keyed: keyedPresets()).map { presetRow($0, policy: policy) }
        guard RemoteTabContent.showsCustom(customStatus()) else { return presets }
        return presets + [serverRow(policy: policy)]
    }

    private static func presetRow(_ preset: ProviderPreset, policy: EscalationPolicy) -> RemoteChoiceRow {
        let model = modelID(for: preset)
        let lock = RemoteLock.evaluate(
            modeIsOff: policy.mode == .off, isCloud: true, cloudAllowed: policy.allowCloud,
            hasKey: hasKey(preset), isConfigured: true, hasModel: model != nil)
        let choice = ModelChoice(
            id: preset.choiceID, title: preset.displayName, detail: model ?? ModelPickerText.noModelChosenDetail,
            kind: .remote(.preset(preset.id)), source: .cloudPreset(preset.id))
        return RemoteChoiceRow(choice: choice, lock: lock)
    }

    private static func serverRow(policy: EscalationPolicy) -> RemoteChoiceRow {
        let config = serverConfig()
        let isCloud = !(config?.address.isLocalNetwork ?? true)
        let detail = config.map {
            ModelPickerText.serverDetail(modelID: $0.modelID, hostLabel: $0.address.hostLabel,
                                         isLocalNetwork: $0.address.isLocalNetwork)
        } ?? ModelPickerText.serverUnconfiguredDetail
        // The key is optional: local servers usually take none.
        let lock = RemoteLock.evaluate(
            modeIsOff: policy.mode == .off, isCloud: isCloud, cloudAllowed: policy.allowCloud,
            hasKey: true, isConfigured: config != nil)
        let choice = ModelChoice(
            id: CustomProvider.choiceID, title: ModelPickerText.serverTitle, detail: detail,
            kind: .remote(.compatibleServer), source: .compatibleServer(isLocalNetwork: config?.address.isLocalNetwork))
        return RemoteChoiceRow(choice: choice, lock: lock)
    }

    /// Derived at send time from the provider and the model id, plus the session's list flag when it is loaded.
    @MainActor static func sendsInClearToEncryptedModel(providerID: String, modelID: String) -> Bool {
        var entries: [ProviderModelEntry]?
        if case .loaded(let loaded) = ProviderModelListStore.shared.phase(.venice) { entries = loaded }
        return VenicePlaintextSend.applies(
            providerID: providerID, modelID: modelID,
            listedEncryption: VenicePlaintextSend.listedEncryption(of: modelID, in: entries))
    }

    static func title(for kind: RemoteEngineKind) -> String {
        switch kind {
        case .preset(let id): ProviderPreset.preset(id).displayName
        case .compatibleServer: ModelPickerText.serverTitle
        }
    }

    /// Read at send time, so a key removed after the choice fails here instead of sending without it.
    static func target(for kind: RemoteEngineKind) throws -> RemoteTarget {
        switch kind {
        case .preset(let id):
            return try presetTarget(ProviderPreset.preset(id))
        case .compatibleServer:
            guard let config = serverConfig() else { throw RemoteReplyError.serverNotConfigured }
            let provider = OpenAICompatibleProvider(
                id: CustomProvider.providerID,
                displayName: String(localized: "Servidor compatible (\(config.address.hostLabel))"),
                baseURL: config.address.url,
                apiKey: serverKey(),
                retentionNote: ProvidersFormText.otherNote
            )
            return RemoteTarget(
                provider: provider,
                modelID: config.modelID,
                contextLength: nil,
                origin: config.address.isLocalNetwork ? .localNetwork(.llamaServer) : .cloud
            )
        }
    }

    private static func presetTarget(_ preset: ProviderPreset) throws -> RemoteTarget {
        guard let model = modelID(for: preset) else { throw RemoteReplyError.modelNotChosen(provider: preset.displayName) }
        switch preset.id {
        case .anthropic, .openAI:
            // The SDK's own providers, so the ledger keeps pricing their default models.
            guard let target = HybridEscalator.cloudTargets(
                allowCloud: true,
                anthropicModel: modelID(for: .anthropic) ?? RemoteTarget.defaultAnthropicModel,
                openAIModel: modelID(for: .openAI) ?? RemoteTarget.defaultOpenAIModel
            ).first(where: { $0.provider.id == preset.keychainAccount }) else {
                throw RemoteReplyError.missingKey(provider: preset.displayName)
            }
            return target
        case .gemini:
            guard let key = KeychainStore.read(for: preset.keychainAccount) else {
                throw RemoteReplyError.missingKey(provider: preset.displayName)
            }
            // The SDK preset, which leaves out the temperature Google deprecated.
            return RemoteTarget.gemini(apiKey: key, model: model)
        case .xAI, .mistral, .deepSeek, .miniMax, .openRouter, .orcaRouter, .silkCompute, .zAI, .morse, .venice,
             .bedrock:
            guard let key = KeychainStore.read(for: preset.keychainAccount) else {
                throw RemoteReplyError.missingKey(provider: preset.displayName)
            }
            // The keychain account is the provider id, so the ledger leaves these unpriced («Coste desconocido»).
            let provider = OpenAICompatibleProvider(
                id: preset.keychainAccount, displayName: preset.displayName, baseURL: preset.baseURL, apiKey: key,
                streaming: preset.streaming, sendsTemperature: preset.honoursTemperature,
                extraBodyFields: preset.extraBodyFields,
                reasoningDialect: OpenAICompatibleProvider.ReasoningWire(rawValue: preset.reasoningDialect.rawValue)
                    ?? .omitted,
                defaultReasoning: preset.defaultRemoteReasoning(model: model)
                    .map { RemoteReasoning(thinking: $0.thinking, effort: $0.effort) },
                retentionNote: preset.retentionNote)
            return RemoteTarget(provider: provider, modelID: model, contextLength: nil, origin: .cloud)
        }
    }
}
