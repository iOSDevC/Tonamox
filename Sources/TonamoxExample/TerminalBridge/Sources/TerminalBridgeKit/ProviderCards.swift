import Foundation

// Pure parts of the «Proveedores» cards and of the «Remoto» tab: each card's state, the fixed card order and which
// remote rows the model sheet lists. The app reads the keychain and passes only whether a key exists.

/// What a provider card says about itself. Nothing is tested against the network: «Conectado» means a key is saved
/// (or, for the «Otro» entry, that it has an address and a model).
public enum ProviderCardState: Hashable, Sendable {
    case connected
    /// The «Otro» entry is configured and has no key: nothing is saved in the keychain.
    case configured
    case noKey
    /// The «Otro» entry without an address that parses or without a model.
    case notConfigured
    /// The «Otro» entry's key was typed for another origin; it is never sent.
    case keyForOtherAddress

    /// A custom entry's key is optional, so it counts as configured (or connected, with a key) once it has an address
    /// and a model.
    public static func evaluate(
        hasKey: Bool, isCustom: Bool, isConfigured: Bool, keyMatchesAddress: Bool
    ) -> ProviderCardState {
        guard isCustom else { return hasKey ? .connected : .noKey }
        if !isConfigured { return .notConfigured }
        if hasKey && !keyMatchesAddress { return .keyForOtherAddress }
        return hasKey ? .connected : .configured
    }

    public var title: String {
        switch (self, AppLanguage.current) {
        case (.connected, .es): "Conectado"
        case (.connected, .en): "Connected"
        case (.configured, .es): "Configurado"
        case (.configured, .en): "Configured"
        case (.noKey, .es): "Sin clave"
        case (.noKey, .en): "No Key"
        case (.notConfigured, .es): "Sin configurar"
        case (.notConfigured, .en): "Not Configured"
        case (.keyForOtherAddress, .es): "Clave de otra dirección"
        case (.keyForOtherAddress, .en): "Key for Another Address"
        }
    }

    public var symbol: String {
        switch self {
        case .connected: "checkmark.circle.fill"
        case .configured: "checkmark.circle"
        case .noKey: "key"
        case .notConfigured, .keyForOtherAddress: "exclamationmark.circle"
        }
    }

    /// VoiceOver says what «Conectado» rests on, since nothing checked the key.
    public var spokenTitle: String {
        switch self {
        case .connected:
            AppLanguage.current.pick(es: "Conectado, clave guardada sin comprobar",
                                     en: "Connected, key saved but not checked")
        case .configured, .noKey, .notConfigured, .keyForOtherAddress: title
        }
    }

    /// One VoiceOver element per card header: "Mistral, Sin clave".
    public func spokenLabel(name: String) -> String {
        name + ", " + spokenTitle
    }
}

/// One card of the «Proveedores» list.
public struct ProviderCardSummary: Hashable, Sendable, Identifiable {
    public let choice: ProviderFormChoice
    public let title: String
    public let state: ProviderCardState
    /// The model in use, or what is missing.
    public let detail: String

    public var id: String { choice.id }

    public var symbol: String {
        switch choice {
        case .preset(let preset): ProviderPreset.preset(preset).symbol
        case .other: ProviderCardList.customSymbol
        }
    }

    /// The provider's logo; nil for the «Otro» entry, which may be any server.
    public var iconName: String? {
        switch choice {
        case .preset(let preset): preset.iconName
        case .other: nil
        }
    }

    /// Accessibility identifier suffix, as in `providers.card.<id>`.
    public var identifierSuffix: String { choice.id }
}

/// The «Otro» entry as the card list needs it.
public struct CustomProviderStatus: Hashable, Sendable {
    public let entry: CustomProvider?
    public let hasKey: Bool
    /// The «+» was tapped or the form opened on this card: show it even before anything is saved.
    public let isRequested: Bool

    public init(entry: CustomProvider?, hasKey: Bool, isRequested: Bool = false) {
        self.entry = entry
        self.hasKey = hasKey
        self.isRequested = isRequested
    }

    /// Something of it is stored: an address, a model or a key.
    public var exists: Bool { entry != nil || hasKey }
}

public enum ProviderCardList {
    /// Generic, never a logo; the server may be a Mac on the local network.
    public static let customSymbol = "server.rack"
    public static var noKeyDetail: String {
        AppLanguage.current.pick(es: "Añade una clave para usarlo", en: "Add a key to use it")
    }
    public static var customUnconfiguredDetail: String {
        AppLanguage.current.pick(es: "Falta la dirección o el modelo", en: "The address or the model is missing")
    }
    public static var keyForOtherAddressDetail: String {
        AppLanguage.current.pick(es: "La clave guardada es de otra dirección y no se envía",
                                 en: "The saved key is for another address and is not sent")
    }

    /// Presets in ``ProviderPreset/all`` order, then the «Otro» entry, so the VoiceOver order never shifts.
    /// `modelIDs` holds the model each keyed preset would use; a missing one reads «Sin modelo elegido».
    public static func cards(
        keyed: Set<ProviderPresetID>, modelIDs: [ProviderPresetID: String], custom: CustomProviderStatus
    ) -> [ProviderCardSummary] {
        let presets = ProviderPreset.all.map { preset in
            let hasKey = keyed.contains(preset.id)
            let detail = hasKey ? (modelIDs[preset.id] ?? ModelPickerText.noModelChosenDetail) : noKeyDetail
            return ProviderCardSummary(
                choice: .preset(preset.id), title: preset.displayName,
                state: .evaluate(hasKey: hasKey, isCustom: false, isConfigured: true, keyMatchesAddress: true),
                detail: detail)
        }
        guard custom.exists || custom.isRequested else { return presets }
        return presets + [customCard(custom)]
    }

    static func customCard(_ custom: CustomProviderStatus) -> ProviderCardSummary {
        let entry = custom.entry
        let state = ProviderCardState.evaluate(
            hasKey: custom.hasKey, isCustom: true, isConfigured: entry?.isConfigured ?? false,
            keyMatchesAddress: entry?.keyMatchesAddress ?? false)
        let detail: String
        switch state {
        case .connected, .configured:
            if let entry, let address = entry.parsedAddress {
                detail = ModelPickerText.serverDetail(
                    modelID: entry.modelID.trimmingCharacters(in: .whitespacesAndNewlines),
                    hostLabel: address.hostLabel, isLocalNetwork: address.isLocalNetwork)
            } else {
                detail = customUnconfiguredDetail
            }
        case .notConfigured, .noKey: detail = customUnconfiguredDetail
        case .keyForOtherAddress: detail = keyForOtherAddressDetail
        }
        return ProviderCardSummary(choice: .other, title: ProvidersFormText.otherTitle, state: state, detail: detail)
    }
}

/// Which remote rows the «Remoto» tab lists, and its empty state.
public enum RemoteTabContent {
    public static var emptyTitle: String {
        AppLanguage.current.pick(es: "Sin proveedores conectados", en: "No Providers Connected")
    }
    public static var emptyDetail: String {
        AppLanguage.current.pick(
            es: "Añade la clave de un proveedor o un servidor compatible con OpenAI. Cada mensaje pedirá permiso "
                + "antes de salir del iPhone.",
            en: "Add a provider's key or an OpenAI-compatible server. Each message asks for permission before "
                + "leaving the iPhone.")
    }
    public static let emptySymbol = "cloud"
    public static var addProvider: String { AppLanguage.current.pick(es: "Añadir proveedor", en: "Add Provider") }
    public static var addProviderHint: String {
        AppLanguage.current.pick(es: "Abre «Proveedores» para guardar una clave.",
                                 en: "Opens “Providers” to save a key.")
    }
    public static var manageDetail: String {
        AppLanguage.current.pick(es: "Añade o cambia claves y servidores", en: "Add or change keys and servers")
    }
    public static let manageSymbol = "key"

    /// Presets with a saved key, in ``ProviderPreset/all`` order.
    public static func visiblePresets(keyed: Set<ProviderPresetID>) -> [ProviderPreset] {
        ProviderPreset.all.filter { keyed.contains($0.id) }
    }

    /// The «Otro» entry once it is configured or has a key.
    public static func showsCustom(_ custom: CustomProviderStatus) -> Bool {
        custom.hasKey || custom.entry?.isConfigured == true
    }

    public static func isEmpty(keyed: Set<ProviderPresetID>, custom: CustomProviderStatus) -> Bool {
        visiblePresets(keyed: keyed).isEmpty && !showsCustom(custom)
    }
}
