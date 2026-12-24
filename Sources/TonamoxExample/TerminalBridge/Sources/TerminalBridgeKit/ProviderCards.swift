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
        case (.connected, .ko): "연결됨"
        case (.connected, .zhHans): "已连接"
        case (.configured, .es): "Configurado"
        case (.configured, .en): "Configured"
        case (.configured, .ko): "설정됨"
        case (.configured, .zhHans): "已设置"
        case (.noKey, .es): "Sin clave"
        case (.noKey, .en): "No Key"
        case (.noKey, .ko): "키 없음"
        case (.noKey, .zhHans): "无密钥"
        case (.notConfigured, .es): "Sin configurar"
        case (.notConfigured, .en): "Not Configured"
        case (.notConfigured, .ko): "설정되지 않음"
        case (.notConfigured, .zhHans): "未设置"
        case (.keyForOtherAddress, .es): "Clave de otra dirección"
        case (.keyForOtherAddress, .en): "Key for Another Address"
        case (.keyForOtherAddress, .ko): "다른 주소의 키"
        case (.keyForOtherAddress, .zhHans): "其他地址的密钥"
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
                                     en: "Connected, key saved but not checked",
                                     ko: "연결됨, 저장된 키는 확인하지 않음", zh: "已连接，密钥已保存但未验证")
        case .configured, .noKey, .notConfigured, .keyForOtherAddress: title
        }
    }

    /// One VoiceOver element per card header: "Mistral, Sin clave".
    public func spokenLabel(name: String) -> String {
        name + AppLanguage.current.clauseComma + spokenTitle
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
        AppLanguage.current.pick(es: "Añade una clave para usarlo", en: "Add a key to use it",
                                 ko: "사용하려면 키를 추가하십시오", zh: "添加密钥后即可使用")
    }
    public static var customUnconfiguredDetail: String {
        AppLanguage.current.pick(es: "Falta la dirección o el modelo", en: "The address or the model is missing",
                                 ko: "주소 또는 모델이 없음", zh: "缺少地址或模型")
    }
    public static var keyForOtherAddressDetail: String {
        AppLanguage.current.pick(es: "La clave guardada es de otra dirección y no se envía",
                                 en: "The saved key is for another address and is not sent",
                                 ko: "저장된 키는 다른 주소용이므로 전송되지 않음", zh: "已保存的密钥属于其他地址，不会发送")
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
        AppLanguage.current.pick(es: "Sin proveedores conectados", en: "No Providers Connected",
                                 ko: "연결된 제공업체 없음", zh: "没有已连接的提供商")
    }
    public static var emptyDetail: String {
        AppLanguage.current.pick(
            es: "Añade la clave de un proveedor o un servidor compatible con OpenAI. Cada mensaje pedirá permiso "
                + "antes de salir del iPhone.",
            en: "Add a provider's key or an OpenAI-compatible server. Each message asks for permission before "
                + "leaving the iPhone.",
            ko: "제공업체의 키 또는 OpenAI 호환 서버를 추가하십시오. 메시지가 iPhone 외부로 나가기 전에 매번 사용자의 승인을 요청합니다.",
            zh: "添加提供商的密钥或与OpenAI兼容的服务器。每条消息在离开iPhone之前都会请求你的批准。")
    }
    public static let emptySymbol = "cloud"
    public static var addProvider: String { AppLanguage.current.pick(es: "Añadir proveedor", en: "Add Provider",
                                                                     ko: "제공업체 추가", zh: "添加提供商") }
    public static var addProviderHint: String {
        let screen = ProvidersFormText.title
        return AppLanguage.current.pick(es: "Abre «\(screen)» para guardar una clave.",
                                        en: "Opens “\(screen)” to save a key.",
                                        ko: "키를 저장할 수 있도록 ‘\(screen)’ 화면을 엽니다.",
                                        zh: "打开“\(screen)”以保存密钥。")
    }
    public static var manageDetail: String {
        AppLanguage.current.pick(es: "Añade o cambia claves y servidores", en: "Add or change keys and servers",
                                 ko: "키 및 서버 추가 또는 변경", zh: "添加或更改密钥和服务器")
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
