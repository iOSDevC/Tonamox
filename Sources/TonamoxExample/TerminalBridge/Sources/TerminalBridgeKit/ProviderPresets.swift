import Foundation

// Pure parts of TonamoxTerminal's «Proveedores» form: the fixed cloud presets, the one «Otro compatible con OpenAI»
// entry and the rule that binds that entry's key to the origin it was typed for. No network, no keychain.

/// The cloud providers the form offers with a fixed address, in display order.
public enum ProviderPresetID: String, CaseIterable, Codable, Hashable, Sendable {
    case anthropic
    case openAI = "openai"
    case gemini
    case xAI = "xai"
    case mistral
    case deepSeek = "deepseek"
    case miniMax = "minimax"
    case openRouter = "openrouter"
    case orcaRouter = "orcarouter"
    case silkCompute = "silkcompute"
    case zAI = "zai"
    case morse
    case venice
    case bedrock

    /// Image set in TonamoxTerminal's `ProviderIcons.xcassets`; nil shows ``ProviderPreset/cardSymbol`` instead.
    /// The logos are their owners' trademarks, shown only to identify each provider.
    public var iconName: String? {
        switch self {
        case .anthropic: "ProviderAnthropic"
        case .openAI: "ProviderOpenAI"
        case .gemini: "ProviderGemini"
        case .xAI: "ProviderXAI"
        case .mistral: "ProviderMistral"
        case .deepSeek: "ProviderDeepSeek"
        case .miniMax: "ProviderMiniMax"
        case .openRouter: "ProviderOpenRouter"
        case .orcaRouter: "ProviderOrcaRouter"
        case .silkCompute: "ProviderSilkCompute"
        case .zAI: "ProviderZAI"
        case .morse: "ProviderMorse"
        case .venice: "ProviderVenice"
        case .bedrock: "ProviderBedrock"
        }
    }
}

/// The request format a preset speaks.
public enum ProviderDialect: Hashable, Sendable {
    case anthropic
    case openAICompatible
}

// Endpoints, default models and console pages were checked against each provider's official documentation on
// 2026-11-25. Model ids change often: a stale one fails with the provider's error in the chat.
public struct ProviderPreset: Hashable, Sendable, Identifiable {
    public let id: ProviderPresetID
    public let displayName: String
    /// Keychain account (service `dev.auralocal.remote`) and also the provider id the cost ledger prices by.
    public let keychainAccount: String
    /// Display-only for Claude and OpenAI: their requests go through the SDK's own providers.
    public let baseURL: URL
    public let dialect: ProviderDialect
    /// nil: the row stays locked until a model is chosen. Claude's and OpenAI's are the SDK's own defaults.
    public let defaultModel: String?
    public let suggestions: [String]
    /// Shown in the form and in the consent sheet.
    public var retentionNote: String { retention.text }
    let retention: LocalizedCopy
    /// Only the SDK's default model of a priced preset has a price; every other model is «Coste desconocido».
    public let isPriced: Bool
    public let modelDefaultsKey: String
    public let streaming: Bool
    /// The provider's own page for creating a key, opened in Safari.
    public let keyConsoleURL: URL
    /// Generic SF Symbol, shown when ``iconName`` is nil.
    public let symbol: String
    /// false: the provider ignores or rejects `temperature`, so none is sent and «Repetir fallidas» would change
    /// nothing.
    public let honoursTemperature: Bool
    /// Extra string fields of the request body, never one the provider sets itself.
    public let extraBodyFields: [String: String]
    /// How the provider behaves differently from the others; nil when it does not.
    public var behaviourNote: String? { behaviour?.text }
    let behaviour: LocalizedCopy?
    /// The provider's full model list, fetched only on the owner's tap; nil for a provider without a safe one.
    public let modelCatalog: ProviderModelListEndpoint?
    /// Floor for the request's output tokens, for a model whose always-on reasoning spends them; nil: none.
    public let minimumReplyTokens: Int?

    public var iconName: String? { id.iconName }

    /// The output tokens a request asks for when `planned` were chosen; only ``minimumReplyTokens`` raises them.
    public func requestMaxTokens(_ planned: Int) -> Int {
        max(planned, minimumReplyTokens ?? 0)
    }

    /// The model sheet's row id; Claude's and OpenAI's predate the presets and are kept.
    public var choiceID: String { "remote:" + id.rawValue }

    /// The name without the company in parentheses: "Claude (Anthropic)" → "Claude".
    public var shortName: String {
        guard let open = displayName.range(of: " (") else { return displayName }
        return String(displayName[..<open.lowerBound])
    }

    public static let cardSymbol = "cloud"

    init(
        id: ProviderPresetID, displayName: String, baseURL: String, dialect: ProviderDialect = .openAICompatible,
        defaultModel: String?, suggestions: [String] = [], retention: LocalizedCopy, isPriced: Bool = false,
        streaming: Bool = true, keyConsoleURL: String, honoursTemperature: Bool = true,
        extraBodyFields: [String: String] = [:], behaviour: LocalizedCopy? = nil,
        modelCatalog: ProviderModelListEndpoint? = nil, minimumReplyTokens: Int? = nil
    ) {
        self.id = id
        self.displayName = displayName
        keychainAccount = "cloud." + id.rawValue
        self.baseURL = Self.url(baseURL)
        self.dialect = dialect
        self.defaultModel = defaultModel
        self.suggestions = suggestions
        self.retention = retention
        self.isPriced = isPriced
        modelDefaultsKey = "remote." + id.rawValue + ".model"
        self.streaming = streaming
        self.keyConsoleURL = Self.url(keyConsoleURL)
        symbol = Self.cardSymbol
        self.honoursTemperature = honoursTemperature
        self.extraBodyFields = extraBodyFields
        self.behaviour = behaviour
        self.modelCatalog = modelCatalog
        self.minimumReplyTokens = minimumReplyTokens
    }

    public static let anthropic = ProviderPreset(
        id: .anthropic, displayName: "Claude (Anthropic)", baseURL: "https://api.anthropic.com",
        dialect: .anthropic, defaultModel: "claude-sonnet-5-5",
        suggestions: ["claude-haiku-5-5", "claude-sonnet-5-5", "claude-opus-5-5", "claude-fable-5-2"],
        retention: LocalizedCopy(
            es: "Se envía a la API de Anthropic. Consulta su política de conservación de datos.",
            en: "Sent to the Anthropic API. Check its data retention policy.",
            ko: "Anthropic API로 전송됩니다. Anthropic의 데이터 보관 정책을 확인하십시오.", zh: "将发送到Anthropic API。请查看其数据保留政策。"),
        isPriced: true, keyConsoleURL: "https://platform.claude.com/settings/keys")

    public static let openAI = ProviderPreset(
        id: .openAI, displayName: "OpenAI", baseURL: "https://api.openai.com/v1", defaultModel: "gpt-4o",
        retention: LocalizedCopy(
            es: "Se envía a la API de OpenAI. Consulta su política de conservación de datos.",
            en: "Sent to the OpenAI API. Check its data retention policy.",
            ko: "OpenAI API로 전송됩니다. OpenAI의 데이터 보관 정책을 확인하십시오.", zh: "将发送到OpenAI API。请查看其数据保留政策。"),
        isPriced: true, keyConsoleURL: "https://platform.openai.com/api-keys")

    // The app cannot tell a free key from a paid one, so the note names the free tier's terms.
    public static let gemini = ProviderPreset(
        id: .gemini, displayName: "Gemini (Google)", baseURL: "https://generativelanguage.googleapis.com/v1beta/openai/",
        defaultModel: "gemini-3.5-flash-lite",
        suggestions: ["gemini-3.8-flash", "gemini-3.6-flash", "gemini-3.1-flash-lite"],
        retention: LocalizedCopy(
            es: "Se envía a la API de Gemini de Google. Con una clave gratuita, Google puede usar tus mensajes y sus "
                + "respuestas para mejorar sus productos y personas revisoras pueden leerlos: no envíes datos "
                + "sensibles, confidenciales ni personales. Tonamox no puede saber si tu clave es gratuita o de pago.",
            en: "Sent to Google's Gemini API. With a free key, Google may use your messages and its replies to improve "
                + "its products and human reviewers may read them: do not send sensitive, confidential or personal "
                + "data. Tonamox cannot tell whether your key is free or paid.",
            ko: """
                Google의 Gemini API로 전송됩니다. 무료 키를 사용하면 Google이 사용자의 메시지와 그 답변을 자사 제품 개선에 사용할 수 있으며 검토 담당자가 이를 읽을 수 \
                있습니다. 민감한 정보, 기밀 정보 또는 개인 정보를 보내지 마십시오. Tonamox는 사용자의 키가 무료인지 유료인지 알 수 없습니다.
                """,
            zh: """
                将发送到Google的Gemini API。使用免费密钥时，Google可能会将你的消息及其回答用于改进其产品，人工审核员也可能会阅读这些内容：请勿发送敏感、机密或个人数据。Tonamox无法判断你的密钥是\
                免费还是付费。
                """),
        keyConsoleURL: "https://aistudio.google.com/apikey", honoursTemperature: false)

    // Chat Completions is xAI's documented OpenAI-compatible endpoint; no sunset date is published.
    public static let xAI = ProviderPreset(
        id: .xAI, displayName: "Grok (xAI)", baseURL: "https://api.x.ai/v1",
        defaultModel: "grok-4.20-0309-non-reasoning", suggestions: ["grok-4.3", "grok-4.7"],
        retention: LocalizedCopy(
            es: "Se envía a la API de xAI. Según xAI, guarda las peticiones y las respuestas cifradas durante 30 días "
                + "para auditoría, no las usa para entrenar y después las borra; los equipos con retención cero quedan "
                + "fuera.",
            en: "Sent to the xAI API. According to xAI, it keeps requests and replies encrypted for 30 days for "
                + "auditing, does not train on them and then deletes them; zero-retention teams are excluded.",
            ko: """
                xAI API로 전송됩니다. xAI에 따르면 감사 목적으로 요청과 답변을 암호화하여 30일 동안 보관하고, 학습에 사용하지 않으며, 이후 삭제합니다. 데이터를 보관하지 않도록 설정된 \
                팀은 예외입니다.
                """,
            zh: "将发送到xAI API。据xAI称，它会出于审计目的将请求和回答加密保存30天，不会用于训练，之后将其删除；零数据保留的团队除外。"),
        keyConsoleURL: "https://console.x.ai/team/default/api-keys")

    // The native endpoint: generally available, unlike the /openai/v1 preview. Its schema has no `stream_options`,
    // so the reply is requested whole.
    public static let mistral = ProviderPreset(
        id: .mistral, displayName: "Mistral", baseURL: "https://api.mistral.ai/v1",
        defaultModel: "mistral-small-latest", suggestions: ["mistral-medium-latest"],
        retention: LocalizedCopy(
            es: "Se envía a la API de Mistral AI. Consulta su política de conservación de datos; en su consola puedes "
                + "desactivar el uso de tus datos para mejorar sus servicios.",
            en: "Sent to the Mistral AI API. Check its data retention policy; in its console you can turn off the use "
                + "of your data to improve its services.",
            ko: "Mistral AI API로 전송됩니다. Mistral AI의 데이터 보관 정책을 확인하십시오. Mistral AI 콘솔에서 서비스 개선을 위한 사용자 데이터 사용을 끌 수 있습니다.",
            zh: "将发送到Mistral AI API。请查看其数据保留政策；你可以在其控制台中关闭将你的数据用于改进其服务的选项。"),
        streaming: false, keyConsoleURL: "https://console.mistral.ai/api-keys",
        behaviour: LocalizedCopy(es: "La respuesta llega entera al final, sin ir apareciendo.",
                                 en: "The reply arrives whole at the end, without appearing as it goes.",
                                 ko: "답변이 작성되는 동안 표시되지 않고 완료된 후 한 번에 표시됩니다.", zh: "回答不会逐步显示，而是在最后一次性完整返回。"))

    // Thinking is on by default and would spend the reply budget; the app sends it off unless «Pensamiento» is on
    // (``reasoningDialect``). Temperature only counts without it.
    public static let deepSeek = ProviderPreset(
        id: .deepSeek, displayName: "DeepSeek", baseURL: "https://api.deepseek.com",
        defaultModel: "deepseek-flash", suggestions: ["deepseek-v4-pro"],
        retention: LocalizedCopy(
            es: "Se envía a la API de DeepSeek. Según su política de privacidad, los datos se guardan en servidores "
                + "de la República Popular China; no indica durante cuánto tiempo.",
            en: "Sent to the DeepSeek API. According to its privacy policy, the data is stored on servers in the "
                + "People's Republic of China; it does not say for how long.",
            ko: "DeepSeek API로 전송됩니다. DeepSeek의 개인정보 처리방침에 따르면 데이터는 중화인민공화국에 있는 서버에 저장되며, 보관 기간은 명시되어 있지 않습니다.",
            zh: "将发送到DeepSeek API。根据其隐私政策，数据存储在中华人民共和国境内的服务器上；未说明保存多长时间。"),
        keyConsoleURL: "https://platform.deepseek.com/api_keys",
        behaviour: LocalizedCopy(
            es: "Tonamox le pide que no razone salvo que actives «Pensamiento», para que el razonamiento no se coma la "
                + "respuesta.",
            en: "Tonamox asks it not to reason unless you turn on “Thinking”, so the reasoning does not eat up the "
                + "reply.",
            ko: "‘생각하기’ 설정을 켜지 않으면 Tonamox는 모델에 추론하지 말라고 요청합니다. 추론이 답변 길이를 모두 차지하는 것을 막기 위해서입니다.",
            zh: "除非你打开“思考”，否则Tonamox会要求它不进行推理，以免推理占用回答的长度。"))

    public static let miniMax = ProviderPreset(
        id: .miniMax, displayName: "MiniMax", baseURL: "https://api.minimax.io/v1",
        defaultModel: "MiniMax-M3.1-Flash", suggestions: ["MiniMax-M3"],
        retention: LocalizedCopy(
            es: "Se envía a la API internacional de MiniMax. Consulta su política de conservación de datos.",
            en: "Sent to the international MiniMax API. Check its data retention policy.",
            ko: "MiniMax의 국제 API로 전송됩니다. MiniMax의 데이터 보관 정책을 확인하십시오.", zh: "将发送到MiniMax的国际版API。请查看其数据保留政策。"),
        keyConsoleURL: "https://platform.minimax.io/user-center/basic-information/interface-key",
        honoursTemperature: false,
        behaviour: LocalizedCopy(
            es: "Ignora la temperatura, y su razonamiento cuenta dentro de la longitud de la respuesta: con una "
                + "longitud corta puede quedar poca respuesta.",
            en: "It ignores the temperature, and its reasoning counts within the reply length: with a short length "
                + "little reply may be left.",
            ko: "온도 설정을 무시하며, 추론이 답변 길이에 포함됩니다. 길이를 짧게 설정하면 답변이 거의 남지 않을 수 있습니다.",
            zh: "它会忽略温度设置，且其推理计入回答长度：如果长度较短，留给回答的部分可能很少。"))

    public static let openRouter = ProviderPreset(
        id: .openRouter, displayName: "OpenRouter", baseURL: "https://openrouter.ai/api/v1", defaultModel: nil,
        retention: LocalizedCopy(
            es: "Se envía a OpenRouter, que lo reenvía al proveedor del modelo que elijas. Consulta la política de "
                + "conservación de datos de OpenRouter y la de ese proveedor.",
            en: "Sent to OpenRouter, which forwards it to the provider of the model you choose. Check the data "
                + "retention policy of OpenRouter and that of that provider.",
            ko: "OpenRouter로 전송되며, OpenRouter는 이를 사용자가 선택한 모델의 제공업체로 전달합니다. OpenRouter와 해당 제공업체의 데이터 보관 정책을 확인하십시오.",
            zh: "将发送到OpenRouter，再由其转发给你所选模型的提供商。请查看OpenRouter以及该提供商的数据保留政策。"),
        keyConsoleURL: "https://openrouter.ai/keys")

    // OpenAI-compatible per https://www.orcarouter.ai (2026-11-26): base https://api.orcarouter.ai/v1, model
    // "orcarouter/auto" routes automatically. Its key page sits behind the console login.
    public static let orcaRouter = ProviderPreset(
        id: .orcaRouter, displayName: "OrcaRouter", baseURL: "https://api.orcarouter.ai/v1",
        defaultModel: "orcarouter/auto",
        retention: LocalizedCopy(
            es: "Se envía a OrcaRouter, que lo reenvía al proveedor del modelo elegido. Consulta su política de "
                + "conservación de datos y la de ese proveedor.",
            en: "Sent to OrcaRouter, which forwards it to the provider of the chosen model. Check its data retention "
                + "policy and that of that provider.",
            ko: "OrcaRouter로 전송되며, OrcaRouter는 이를 선택한 모델의 제공업체로 전달합니다. OrcaRouter와 해당 제공업체의 데이터 보관 정책을 확인하십시오.",
            zh: "将发送到OrcaRouter，再由其转发给所选模型的提供商。请查看其数据保留政策以及该提供商的政策。"),
        keyConsoleURL: "https://www.orcarouter.ai/login")

    // Per silkcompute.com/docs (quickstart, models, reasoning, security; read 2026-12-03): base
    // https://api.silkcompute.com, Bearer key, streaming with include_usage. Every model thinks, effort defaults to
    // "high" and thinking counts toward max_tokens; the effort is chosen in «Pensamiento» (RemoteReasoningTable).
    // Every listed id ends in "-uncensored", so none is offered by default: the owner chooses.
    public static let silkCompute = ProviderPreset(
        id: .silkCompute, displayName: "Silk Compute", baseURL: "https://api.silkcompute.com", defaultModel: nil,
        retention: LocalizedCopy(
            es: "Se envía a la API de Silk Compute. Según su documentación, las peticiones y las respuestas pasan por "
                + "sus servidores sin guardarse; sí guarda el modelo, los tokens y el coste de cada petición, y "
                + "registros técnicos con la IP. No dice si las usa para entrenar.",
            en: "Sent to the Silk Compute API. According to its documentation, requests and replies pass through its "
                + "servers without being stored; it does keep the model, the tokens and the cost of each request, and "
                + "technical logs with the IP. It does not say whether it trains on them.",
            ko: """
                Silk Compute API로 전송됩니다. Silk Compute 문서에 따르면 요청과 답변은 저장되지 않고 서버를 거쳐 갑니다. 단, 각 요청의 모델, 토큰 수 및 비용과 IP가 \
                포함된 기술 로그는 보관합니다. 학습에 사용하는지는 명시되어 있지 않습니다.
                """,
            zh: "将发送到Silk Compute API。根据其文档，请求和回答会经过其服务器但不会被存储；但它会保存每次请求的模型、token数量和费用，以及包含IP的技术日志。未说明是否会将请求和回答用于训练。"),
        keyConsoleURL: "https://platform.silkcompute.com/api-keys",
        behaviour: LocalizedCopy(
            es: "Todos sus modelos razonan y el razonamiento cuenta dentro de la longitud de la respuesta. El esfuerzo "
                + "se elige en «Pensamiento»; por defecto, «Mínimo del modelo», que lo reduce pero no lo apaga. Sus "
                + "modelos no tienen filtros de contenido.",
            en: "All its models reason and the reasoning counts within the reply length. The effort is chosen in "
                + "“Thinking”; by default, “Model minimum”, which reduces it but does not turn it off. Its models have "
                + "no content filters.",
            ko: """
                모든 모델이 추론하며, 추론은 답변 길이에 포함됩니다. 추론 강도는 ‘생각하기’에서 선택합니다. 기본값은 ‘모델 최소’이며, 추론을 줄이지만 끄지는 않습니다. 이 제공업체의 모델에는 \
                콘텐츠 필터가 없습니다.
                """,
            zh: "其所有模型都会推理，且推理计入回答长度。推理强度在“思考”中选择；默认为“模型最低”，它会减少推理，但不会将其关闭。其模型没有内容过滤器。"))

    // Per docs.z.ai (api-reference/introduction, llm/chat-completion, capabilities/thinking-mode; read 2026-12-03):
    // general base https://api.z.ai/api/paas/v4 (not the Coding Plan one), Bearer key. GLM-5.4 and GLM-5.3-Flash
    // always think, with effort "max" by default; the effort is chosen in «Pensamiento». The schema documents no `stream_options` and caps
    // temperature at 1.0 (the app's slider reaches 1.2), so the reply is requested whole and no temperature is sent.
    public static let zAI = ProviderPreset(
        id: .zAI, displayName: "GLM (Z.ai)", baseURL: "https://api.z.ai/api/paas/v4",
        defaultModel: "glm-5.3-flash", suggestions: ["glm-5.4"],
        retention: LocalizedCopy(
            es: "Se envía a la API de Z.ai, que según su política trata los datos en Singapur en tiempo real y no "
                + "guarda el contenido de las peticiones ni de las respuestas. No dice si las usa para entrenar.",
            en: "Sent to the Z.ai API, which according to its policy processes the data in Singapore in real time "
                + "and does not keep the content of requests or replies. It does not say whether it trains on them.",
            ko: """
                Z.ai API로 전송됩니다. Z.ai의 정책에 따르면 데이터는 싱가포르에서 실시간으로 처리되며, 요청과 답변의 내용은 보관하지 않습니다. 학습에 사용하는지는 명시되어 있지 않습니다.
                """,
            zh: "将发送到Z.ai API。根据其政策，数据在新加坡实时处理，不会保存请求或回答的内容。未说明是否将其用于训练。"),
        streaming: false, keyConsoleURL: "https://z.ai/manage-apikey/apikey-list", honoursTemperature: false,
        behaviour: LocalizedCopy(
            es: "La respuesta llega entera al final. Ignora la temperatura de Tonamox. Sus modelos GLM siempre razonan "
                + "y el razonamiento cuenta dentro de la longitud: el esfuerzo se elige en «Pensamiento», «Bajo» por "
                + "defecto. Usa una clave estándar, no la del Coding Plan.",
            en: "The reply arrives whole at the end. It ignores Tonamox's temperature. Its GLM models always reason "
                + "and the reasoning counts within the length: the effort is chosen in “Thinking”, “Low” by default. "
                + "Use a standard key, not the Coding Plan one.",
            ko: """
                답변은 완료된 후 한 번에 표시됩니다. Tonamox의 온도 설정을 무시합니다. GLM 모델은 항상 추론하며, 추론은 길이에 포함됩니다. 추론 강도는 ‘생각하기’에서 선택하며 기본값은 \
                ‘낮음’입니다. Coding Plan 키가 아닌 표준 키를 사용하십시오.
                """,
            zh: "回答会在最后一次性完整返回。它会忽略Tonamox的温度设置。其GLM模型始终会推理，且推理计入长度：推理强度在“思考”中选择，默认为“低”。请使用标准密钥，而不是Coding Plan的密钥。"))

    // Per trymorse.ai/inference/docs (overview, openai-compatibility, streaming, privacy-tiers, model pages; read
    // 2026-12-03): base https://inference.trymorse.ai/v1, Bearer key, streaming with include_usage, temperature
    // forwarded. Without a privacy floor a request runs below TEE; deepseek-v4.1-flash and kimi-k3.1-pro are sold
    // at the Private tier. Its public /v1/models response shape is undocumented, so no model list is fetched.
    public static let morse = ProviderPreset(
        id: .morse, displayName: "Morse", baseURL: "https://inference.trymorse.ai/v1",
        defaultModel: "deepseek/deepseek-v4.1-flash", suggestions: ["moonshotai/kimi-k3.1-pro"],
        retention: LocalizedCopy(
            es: "Se envía a Morse, que lo reenvía al proveedor del modelo elegido. Según su documentación, Morse no "
                + "guarda las peticiones ni las respuestas y no dice al proveedor quién eres; Morse ve el modelo, la "
                + "hora y los tokens para facturar. Con el nivel «Private», el proveedor se compromete por contrato o "
                + "política a no guardar nada, sin que Morse pueda demostrarlo.",
            en: "Sent to Morse, which forwards it to the provider of the chosen model. According to its "
                + "documentation, Morse keeps neither requests nor replies and does not tell the provider who you are; "
                + "Morse sees the model, the time and the tokens for billing. With the “Private” tier, the provider "
                + "commits by contract or policy to keep nothing, without Morse being able to prove it.",
            ko: """
                Morse로 전송되며, Morse는 이를 선택한 모델의 제공업체로 전달합니다. Morse 문서에 따르면 Morse는 요청과 답변을 보관하지 않으며 사용자가 누구인지 제공업체에 알리지 \
                않습니다. 단, Morse는 청구를 위해 모델, 시간 및 토큰 수를 보게 됩니다. ‘Private’ 등급에서는 제공업체가 계약이나 정책에 따라 아무것도 보관하지 않기로 약속하지만, \
                Morse가 이를 증명할 수는 없습니다.
                """,
            zh: """
                将发送到Morse，再由其转发给所选模型的提供商。根据其文档，Morse既不保存请求也不保存回答，也不会告诉提供商你是谁；Morse会看到模型、时间和token数量，用于计费。使用“Private”级别时，\
                提供商通过合同或政策承诺不保存任何内容，但Morse无法证明这一点。
                """),
        keyConsoleURL: "https://console.trymorse.ai",
        behaviour: LocalizedCopy(
            es: "Sus modelos pueden razonar antes de responder, y el razonamiento puede ocupar parte de la longitud de "
                + "la respuesta. En los modelos sugeridos, el esfuerzo se elige en «Pensamiento», «Bajo» por defecto.",
            en: "Its models may reason before replying, and the reasoning may take part of the reply length. On the "
                + "suggested models, the effort is chosen in “Thinking”, “Low” by default.",
            ko: """
                이 제공업체의 모델은 답변하기 전에 추론할 수 있으며, 추론이 답변 길이의 일부를 차지할 수 있습니다. 제안된 모델에서는 ‘생각하기’에서 추론 강도를 선택하며 기본값은 ‘낮음’입니다.
                """,
            zh: "其模型可能会在回答前进行推理，推理可能会占用部分回答长度。对于建议的模型，推理强度在“思考”中选择，默认为“低”。"))

    // Checked against docs.venice.ai/data/model-catalog.json on 2026-11-30: all three are «private» and not scheduled
    // for removal. The full list (uncensored models included) comes from its public /models endpoint, which per
    // docs.venice.ai/api-reference/endpoint/models/list (2026-12-01) needs no key.
    public static let venice = ProviderPreset(
        id: .venice, displayName: "Venice AI", baseURL: "https://api.venice.ai/api/v1",
        defaultModel: "z-ai-glm-5-3", suggestions: ["zai-org-glm-5-2", "kimi-k2-6"],
        retention: LocalizedCopy(
            es: "Se envía a la API de Venice AI. Según su documentación, no guarda ni registra el contenido de las "
                + "peticiones ni de las respuestas en la inferencia normal, pero sí trata metadatos (cuenta, clave, "
                + "hora, tokens, IP) sin indicar durante cuánto tiempo. Con un modelo anonimizado el texto llega a "
                + "otro proveedor, y Venice no dice qué guarda ese proveedor.",
            en: "Sent to the Venice AI API. According to its documentation, it neither stores nor logs the content of "
                + "requests or replies in normal inference, but it does process metadata (account, key, time, tokens, "
                + "IP) without saying for how long. With an anonymized model the text reaches another provider, and "
                + "Venice does not say what that provider keeps.",
            ko: """
                Venice AI API로 전송됩니다. Venice 문서에 따르면 일반 추론에서는 요청과 답변의 내용을 저장하거나 기록하지 않지만, 메타데이터(계정, 키, 시간, 토큰 수, IP)는 \
                처리하며 그 기간은 명시하지 않습니다. 익명화된 모델을 사용하면 텍스트가 다른 제공업체에 전달되며, Venice는 해당 제공업체가 무엇을 보관하는지 알려 주지 않습니다.
                """,
            zh: """
                将发送到Venice AI API。根据其文档，在普通推理中，它既不存储也不记录请求或回答的内容，但会处理元数据（账户、密钥、时间、token数量、IP），且未说明保留多长时间。使用匿名化模型时，文本会到达\
                另一家提供商，而Venice未说明该提供商会保存什么。
                """),
        keyConsoleURL: "https://venice.ai/settings/api",
        modelCatalog: ProviderModelListEndpoint(
            url: url("https://api.venice.ai/api/v1/models?type=text"), listFormat: .venice, sendsKey: false))

    // Amazon Ergo-1.0 through Bedrock's OpenAI-compatible runtime, per AWS's model card, Chat Completions and API
    // keys pages (read 2026-12-01). The runtime host has no GET /models. Ergo always reasons, rejects
    // reasoning_effort "none" with a 400 (RemoteReasoningTable leaves it out) and spends max_completion_tokens on
    // it; AWS advises 8192 or more. Its
    // streaming example uses the bedrock-mantle host, so the reply is requested whole until a live test.
    public static let bedrockMinimumReplyTokens = 8192

    public static let bedrock = ProviderPreset(
        id: .bedrock, displayName: "Amazon Bedrock",
        baseURL: "https://bedrock-runtime.us-east-1.amazonaws.com/openai/v1",
        defaultModel: "global.amazon.ergo-1.0", suggestions: ["us.amazon.ergo-1.0"],
        retention: LocalizedCopy(
            es: "Se envía a Amazon Bedrock (AWS). Según la ficha del modelo (consultada el 1 de diciembre de 2026), "
                + "Bedrock no conserva las peticiones ni las respuestas de Ergo-1.0 y los operadores de AWS no tienen "
                + "acceso a ellas, pero el titular de la cuenta de AWS puede activar el registro de invocaciones, que "
                + "sí las guarda.",
            en: "Sent to Amazon Bedrock (AWS). According to the model card (checked on December 1, 2026), Bedrock "
                + "keeps neither the requests nor the replies of Ergo-1.0 and AWS operators have no access to them, "
                + "but the AWS account holder can turn on invocation logging, which does store them.",
            ko: """
                Amazon Bedrock(AWS)으로 전송됩니다. 모델 카드(2026년 12월 1일 확인)에 따르면 Bedrock은 Ergo-1.0의 요청과 답변을 보관하지 않으며 AWS 운영자는 \
                이에 접근할 수 없습니다. 단, AWS 계정 소유자가 호출 로깅을 켤 수 있으며, 이 경우 요청과 답변이 저장됩니다.
                """,
            zh: """
                将发送到Amazon Bedrock（AWS）。根据模型卡片（2026年12月1日查阅），Bedrock既不保留Ergo-1.0的请求也不保留其回答，AWS运维人员也无法访问这些内容，但AWS账户持有者可以\
                打开调用日志记录，该功能会存储这些内容。
                """),
        streaming: false, keyConsoleURL: "https://docs.aws.amazon.com/bedrock/latest/userguide/api-keys.html",
        behaviour: LocalizedCopy(
            es: "La respuesta llega entera al final. Siempre razona (el esfuerzo se elige en «Pensamiento», «Bajo» por "
                + "defecto) y el razonamiento cuenta dentro de la longitud, así que Tonamox pide al menos "
                + "\(bedrockMinimumReplyTokens) tokens de salida. Usa la región us-east-1: para otra, añade su "
                + "dirección regional en «" + ProvidersFormText.otherTitleSpanish + "». Las claves de corta duración "
                + "caducan como máximo a las 12 horas y solo valen en la región donde se crearon.",
            en: "The reply arrives whole at the end. It always reasons (the effort is chosen in “Thinking”, “Low” by "
                + "default) and the reasoning counts within the length, so Tonamox asks for at least "
                + "\(bedrockMinimumReplyTokens) output tokens. It uses the us-east-1 region: for another, add its "
                + "regional address in “" + ProvidersFormText.otherTitleEnglish + "”. Short-term keys expire after 12 "
                + "hours at most and only work in the region where they were created.",
            ko: """
                답변은 완료된 후 한 번에 표시됩니다. 항상 추론하며(추론 강도는 ‘생각하기’에서 선택하고 기본값은 ‘낮음’) 추론이 길이에 포함되므로, Tonamox는 최소 \
                \(bedrockMinimumReplyTokens)토큰의 출력을 요청합니다. us-east-1 리전을 사용합니다. 다른 리전을 사용하려면 ‘\
                \(ProvidersFormText.otherTitleKorean)’에 해당 리전의 주소를 추가하십시오. 단기 키는 최대 12시간 후에 만료되며 생성한 리전에서만 유효합니다.
                """,
            zh: """
                回答会在最后一次性完整返回。它始终会推理（推理强度在“思考”中选择，默认为“低”），且推理计入长度，因此Tonamox会请求至少\(bedrockMinimumReplyTokens)个输出token。它使\
                用us-east-1区域：若要使用其他区域，请在“\(ProvidersFormText.otherTitleChinese)”中添加该区域的地址。短期密钥最多12小时后过期，且仅在创建它的区域有效。
                """),
        minimumReplyTokens: bedrockMinimumReplyTokens)

    public static let all: [ProviderPreset] = [
        .anthropic, .openAI, .gemini, .xAI, .mistral, .deepSeek, .miniMax, .openRouter, .orcaRouter, .silkCompute,
        .zAI, .morse, .venice, .bedrock,
    ]

    public static func preset(_ id: ProviderPresetID) -> ProviderPreset {
        switch id {
        case .anthropic: .anthropic
        case .openAI: .openAI
        case .gemini: .gemini
        case .xAI: .xAI
        case .mistral: .mistral
        case .deepSeek: .deepSeek
        case .miniMax: .miniMax
        case .openRouter: .openRouter
        case .orcaRouter: .orcaRouter
        case .silkCompute: .silkCompute
        case .zAI: .zAI
        case .morse: .morse
        case .venice: .venice
        case .bedrock: .bedrock
        }
    }

    /// The preset whose provider id (its keychain account) is `providerID`, for the consent sheet's note.
    public static func preset(providerID: String) -> ProviderPreset? {
        all.first { $0.keychainAccount == providerID }
    }

    /// The model id sent: the saved one, else the default; nil when neither exists.
    public func modelID(saved: String?) -> String? {
        modelID(saved: saved, fallback: defaultModel)
    }

    /// Same rule with the caller's default; the app passes the SDK's priced ids for Claude and OpenAI.
    public func modelID(saved: String?, fallback: String?) -> String? {
        let typed = saved?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return typed.isEmpty ? fallback : typed
    }

    private static func url(_ text: String) -> URL {
        guard let url = URL(string: text) else { preconditionFailure("Invalid preset URL: \(text)") }
        return url
    }
}

/// What the form's picker selects: a preset, or the one OpenAI-compatible server.
public enum ProviderFormChoice: Hashable, Sendable, CaseIterable, Identifiable {
    case preset(ProviderPresetID)
    case other

    public static let allCases: [ProviderFormChoice] = ProviderPresetID.allCases.map { .preset($0) } + [.other]

    public var id: String {
        switch self {
        case .preset(let preset): preset.rawValue
        case .other: "other"
        }
    }

    public var title: String {
        switch self {
        case .preset(let preset): ProviderPreset.preset(preset).displayName
        case .other: ProvidersFormText.otherTitle
        }
    }
}

/// Fixed texts of the «Proveedores» form.
public enum ProvidersFormText {
    public static var title: String { AppLanguage.current.pick(es: "Proveedores", en: "Providers",
                                                                 ko: "제공업체", zh: "提供商") }
    /// Both spellings stay addressable: the Bedrock note, built once, names this entry in each language.
    static let otherTitleSpanish = "Otro compatible con OpenAI"
    static let otherTitleEnglish = "Other OpenAI-Compatible"
    static let otherTitleKorean = "기타 OpenAI 호환 제공업체"
    static let otherTitleChinese = "其他OpenAI兼容提供商"
    public static var otherTitle: String {
        AppLanguage.current.pick(es: otherTitleSpanish, en: otherTitleEnglish,
                                 ko: otherTitleKorean, zh: otherTitleChinese)
    }
    public static var savedHeader: String { AppLanguage.current.pick(es: "Guardados", en: "Saved",
                                                                     ko: "저장됨", zh: "已保存") }
    public static var remove: String { AppLanguage.current.pick(es: "Quitar", en: "Remove", ko: "제거", zh: "移除") }
    public static var unknownCost: String { AppLanguage.current.pick(es: "Coste desconocido", en: "Unknown Cost",
                                                                     ko: "비용 알 수 없음", zh: "费用未知") }
    public static var keyFooter: String {
        AppLanguage.current.pick(
            es: "La clave se guarda en el llavero del iPhone, compartido con las otras apps de Tonamox; nunca en "
                + "archivos ni en registros.",
            en: "The key is stored in the iPhone's Keychain, shared with the other Tonamox apps; never in files or "
                + "logs.",
            ko: "키는 iPhone의 키체인에 저장되며 다른 Tonamox 앱과 공유됩니다. 파일이나 로그에는 절대 저장되지 않습니다.",
            zh: "密钥存储在iPhone的钥匙串中，并与其他Tonamox App共享；绝不会存储在文件或日志中。")
    }
    public static var otherNote: String {
        AppLanguage.current.pick(es: "Se envía al servidor que configuraste. Tonamox no sabe qué guarda.",
                                 en: "Sent to the server you set up. Tonamox does not know what it keeps.",
                                 ko: "사용자가 설정한 서버로 전송됩니다. Tonamox는 서버가 무엇을 보관하는지 알 수 없습니다.",
                                 zh: "将发送到你设置的服务器。Tonamox不知道它会保存什么。")
    }
    public static var otherFooter: String {
        AppLanguage.current.pick(
            es: "Por ejemplo llama-server u Ollama en tu Mac: http://192.168.1.20:8080/v1, o un servicio de internet "
                + "con https://. Con http:// solo se admite una IP de tu red local; un servidor de internet cuenta "
                + "como nube. La clave es opcional y solo se envía al servidor para el que la escribiste.",
            en: "For example llama-server or Ollama on your Mac: http://192.168.1.20:8080/v1, or an internet service "
                + "with https://. With http:// only an IP on your local network is accepted; an internet server "
                + "counts as cloud. The key is optional and is only sent to the server you typed it for.",
            ko: """
                예를 들어 Mac의 llama-server 또는 Ollama(http://192.168.1.20:8080/v1)나 https:// 주소의 인터넷 서비스를 사용할 수 있습니다. \
                http:// 주소에는 로컬 네트워크의 IP만 사용할 수 있으며, 인터넷 서버는 클라우드로 간주됩니다. 키는 선택 사항이며, 키를 입력할 때 지정한 서버로만 전송됩니다.
                """,
            zh: """
                例如Mac上的llama-server或Ollama：http://192.168.1.20:8080/v1，或使用https://的互联网服务。使用http://时，仅接受你本地网络中的IP地址；互联网服务器视为\
                云端。密钥为可选项，仅会发送到你输入密钥时所对应的服务器。
                """)
    }
    public static var copilotNote: String {
        AppLanguage.current.pick(
            es: "GitHub Copilot no aparece: no tiene una API oficial que funcione con una clave.",
            en: "GitHub Copilot does not appear: it has no official API that works with a key.",
            ko: "GitHub Copilot은 표시되지 않습니다. 키로 사용할 수 있는 공식 API가 없기 때문입니다.", zh: "GitHub Copilot未列出：它没有可使用密钥的官方API。")
    }
    public static var unpricedNote: String {
        AppLanguage.current.pick(
            es: "Tonamox no conoce su precio: la hoja de aprobación dirá «\(unknownCost)» y el límite de gasto no "
                + "podrá comprobarlo.",
            en: "Tonamox does not know its price: the approval sheet will say “\(unknownCost)” and the spend limit "
                + "will not be able to check it.",
            ko: """
                Tonamox는 이 제공업체의 가격을 알지 못합니다. 승인 화면에 ‘\(unknownCost)’ 문구가 표시되며, 비용 한도를 \
                초과하는지 확인할 수 없습니다.
                """,
            zh: "Tonamox不知道其价格：批准页面会显示“\(unknownCost)”，也无法检查是否超出费用上限。")
    }
    public static var pricedNote: String {
        AppLanguage.current.pick(
            es: "Solo el modelo por defecto tiene precio conocido; con otro, la hoja de aprobación dirá "
                + "«\(unknownCost)».",
            en: "Only the default model has a known price; with another, the approval sheet will say "
                + "“\(unknownCost)”.",
            ko: "기본 모델의 가격만 알려져 있습니다. 다른 모델을 사용하면 승인 화면에 ‘\(unknownCost)’ 문구가 표시됩니다.",
            zh: "只有默认模型的价格是已知的；使用其他模型时，批准页面会显示“\(unknownCost)”。")
    }
    public static var claudePricedNote: String {
        let day = ClaudeJudgePrices.checkedOn
        return AppLanguage.current.pick(
            es: "Los modelos de Claude de la lista tienen precio de tabla (consultado el \(day)); con otro "
                + "identificador, la hoja de aprobación dirá «\(unknownCost)».",
            en: "The Claude models on the list have a table price (checked on \(day)); with another identifier, the "
                + "approval sheet will say “\(unknownCost)”.",
            ko: """
                목록에 있는 Claude 모델의 가격은 가격표에 있습니다(\(day) 확인). 다른 식별자를 사용하면 승인 화면에 \
                ‘\(unknownCost)’ 문구가 표시됩니다.
                """,
            zh: "列表中的Claude模型采用价格表中的价格（\(day)查阅）；使用其他标识符时，批准页面会显示“\(unknownCost)”。")
    }
    public static var venicePricedNote: String {
        AppLanguage.current.pick(
            es: "Venice indica el coste de cada mensaje al responder. Antes de enviar, la hoja de aprobación solo lo "
                + "conoce si elegiste el modelo en «Ver todos los modelos»; si no, dirá «\(unknownCost)».",
            en: "Venice states the cost of each message when it replies. Before sending, the approval sheet only "
                + "knows it if you chose the model in “See All Models”; otherwise it will say “\(unknownCost)”.",
            ko: """
                Venice는 답변할 때 각 메시지의 비용을 알려 줍니다. 전송 전에는 ‘Venice AI의 모든 모델 보기’에서 모델을 선택한 \
                경우에만 승인 화면에 비용이 표시되며, 그렇지 않으면 ‘\(unknownCost)’ 문구가 표시됩니다.
                """,
            zh: """
                Venice会在回答时注明每条消息的费用。发送前，只有当你在“查看所有Venice AI模型”中选择了模型时，批准页面才能显示费用；\
                否则会显示“\(unknownCost)”。
                """)
    }

    /// What the form says about cost for `preset`.
    public static func costNote(_ preset: ProviderPreset) -> String {
        switch preset.id {
        case .anthropic: claudePricedNote
        case .venice: venicePricedNote
        default: preset.isPriced ? pricedNote : unpricedNote
        }
    }
    public static var otherCostNote: String {
        AppLanguage.current.pick(
            es: "En tu red local no tiene coste. Con un servidor de internet, la hoja de aprobación dirá "
                + "«\(unknownCost)» y el límite de gasto no podrá comprobarlo.",
            en: "On your local network it has no cost. With an internet server, the approval sheet will say "
                + "“\(unknownCost)” and the spend limit will not be able to check it.",
            ko: """
                로컬 네트워크에서는 비용이 없습니다. 인터넷 서버를 사용하면 승인 화면에 ‘\(unknownCost)’ 문구가 표시되며, \
                비용 한도를 초과하는지 확인할 수 없습니다.
                """,
            zh: "在你的本地网络上没有费用。使用互联网服务器时，批准页面会显示“\(unknownCost)”，也无法检查是否超出费用上限。")
    }
    public static var enterKey: String { AppLanguage.current.pick(es: "Escribe la clave API.", en: "Type the API key.",
                                                                  ko: "API 키를 입력하십시오.", zh: "请输入API密钥。") }
    public static var keySaveFailed: String {
        AppLanguage.current.pick(es: "No se pudo guardar la clave en el llavero.",
                                 en: "The key could not be saved in the Keychain.",
                                 ko: "키체인에 키를 저장할 수 없습니다.", zh: "无法将密钥保存到钥匙串。")
    }

    /// Built from ``ProviderPreset/all`` so it cannot drift from the cards.
    public static var linkFooter: String {
        let language = AppLanguage.current
        let names = ProviderPreset.all.map(\.shortName)
            .joined(separator: language.pick(es: ", ", en: ", ", ko: ", ", zh: "、"))
        let sheet = ModelPickerText.sheetTitle
        let tab = ModelSheetTab.remote.title
        return language.pick(
            es: "\(names) o un servidor compatible con OpenAI. Cada proveedor conectado aparece en «\(sheet)» › "
                + "«\(tab)».",
            en: "\(names) or an OpenAI-compatible server. Each connected provider appears in “\(sheet)” › “\(tab)”.",
            ko: "\(names) 또는 OpenAI 호환 서버. 연결된 각 제공업체는 ‘\(sheet)’ › ‘\(tab)’에 표시됩니다.",
            zh: "\(names)或与OpenAI兼容的服务器。每个已连接的提供商都会显示在“\(sheet)”›“\(tab)”中。")
    }

    public static var getKey: String { AppLanguage.current.pick(es: "Conseguir una clave", en: "Get a Key",
                                                                ko: "키 받기", zh: "获取密钥") }
    public static let getKeySymbol = "arrow.up.right.square"
    public static var deleteKey: String { AppLanguage.current.pick(es: "Borrar clave", en: "Delete Key",
                                                                   ko: "키 삭제", zh: "删除密钥") }
    public static var removeProvider: String { AppLanguage.current.pick(es: "Quitar proveedor", en: "Remove Provider",
                                                                        ko: "제공업체 제거", zh: "移除提供商") }
    public static var addCustom: String {
        AppLanguage.current.pick(es: "Añadir proveedor compatible con OpenAI", en: "Add OpenAI-Compatible Provider",
                                 ko: "OpenAI 호환 제공업체 추가", zh: "添加OpenAI兼容提供商")
    }
    public static let addCustomSymbol = "plus"
    /// The «+» is off while the one «Otro» entry exists; v1 keeps a single custom provider.
    public static var addCustomUnavailableHint: String {
        AppLanguage.current.pick(es: "Ya hay un proveedor compatible con OpenAI. Edítalo en su tarjeta.",
                                 en: "There is already an OpenAI-compatible provider. Edit it on its card.",
                                 ko: "OpenAI 호환 제공업체가 이미 있습니다. 해당 카드에서 편집하십시오.", zh: "已有一个OpenAI兼容提供商。请在其卡片上编辑。")
    }
    public static var modelRow: String { AppLanguage.current.pick(es: "Modelo", en: "Model", ko: "모델", zh: "模型") }
    public static var save: String { AppLanguage.current.pick(es: "Guardar", en: "Save", ko: "저장", zh: "保存") }

    public static func keyField(_ preset: ProviderPreset) -> String {
        let name = preset.shortName
        return AppLanguage.current.pick(es: "Clave API de \(name)", en: "\(name) API Key",
                                        ko: "\(name) API 키", zh: "\(name) API密钥")
    }

    public static func getKeyHint(_ preset: ProviderPreset) -> String {
        switch (preset.id, AppLanguage.current) {
        case (.bedrock, .es): "Abre en Safari la guía de AWS para crear una clave de Amazon Bedrock."
        case (.bedrock, .en): "Opens AWS's guide to creating an Amazon Bedrock key in Safari."
        case (_, .es): "Abre la consola de " + preset.shortName + " en Safari para crear una clave."
        case (_, .en): "Opens the " + preset.shortName + " console in Safari to create a key."
        case (.bedrock, .ko): "Amazon Bedrock 키 생성 방법에 대한 AWS 설명서를 Safari에서 엽니다."
        case (.bedrock, .zhHans): "在Safari中打开AWS关于创建Amazon Bedrock密钥的指南。"
        case (_, .ko): "Safari에서 \(preset.shortName) 콘솔을 열어 키를 생성합니다."
        case (_, .zhHans): "在Safari中打开\(preset.shortName)控制台以创建密钥。"
        }
    }

    public static func keyDeletedMessage(_ name: String) -> String {
        AppLanguage.current.pick(es: "Se borró la clave de \(name).", en: "The \(name) key was deleted.",
                                 ko: "\(name)의 키를 삭제했습니다.", zh: "已删除\(name)的密钥。")
    }

    public static func deleteKeyConfirmation(_ name: String) -> String {
        AppLanguage.current.pick(
            es: "¿Borrar la clave de \(name)? Se borra del llavero, también para las otras apps de Tonamox.",
            en: "Delete the \(name) key? It is deleted from the Keychain, for the other Tonamox apps too.",
            ko: "\(name)의 키를 삭제하겠습니까? 키체인에서 삭제되며, 다른 Tonamox 앱에서도 삭제됩니다.",
            zh: "要删除\(name)的密钥吗？密钥将从钥匙串中删除，其他Tonamox App也会一并失去该密钥。")
    }

    public static func savedCount(_ count: Int) -> String {
        switch (AppLanguage.current, count) {
        case (.es, 0): "Ninguno guardado"
        case (.es, 1): "1 guardado"
        case (.es, _): "\(count) guardados"
        case (.en, 0): "None saved"
        case (.en, _): "\(count) saved"
        case (.ko, 0): "저장된 항목 없음"
        case (.ko, _): "\(count)개 저장됨"
        case (.zhHans, 0): "无已保存项"
        case (.zhHans, _): "已保存\(count)个"
        }
    }

    /// The footer under the key field: retention, how it behaves when it differs, then cost.
    public static func presetFooter(_ preset: ProviderPreset) -> String {
        AppLanguage.current.sentences(
            [preset.retentionNote, preset.behaviourNote, costNote(preset)].compactMap { $0 })
    }

    public static func savedMessage(_ preset: ProviderPreset) -> String {
        let sheet = ModelPickerText.sheetTitle
        return switch (preset.defaultModel == nil, AppLanguage.current) {
        case (true, .es):
            "Clave guardada. Elige un modelo con el botón de información (i) de su fila en «\(sheet)»."
        case (true, .en):
            "Key saved. Choose a model with the info button (i) on its row in “\(sheet)”."
        case (true, .ko):
            "키가 저장되었습니다. ‘\(sheet)’의 해당 행에 있는 정보 버튼(i)으로 모델을 선택하십시오."
        case (true, .zhHans):
            "密钥已保存。请在“\(sheet)”中轻点该提供商所在行的信息按钮（i），然后选择模型。"
        case (false, .es): "Clave guardada. Cada mensaje te pedirá permiso antes de enviarse."
        case (false, .en): "Key saved. Each message will ask for your permission before it is sent."
        case (false, .ko): "키가 저장되었습니다. 메시지를 보내기 전에 매번 사용자의 승인을 요청합니다."
        case (false, .zhHans): "密钥已保存。每条消息在发送前都会请求你的批准。"
        }
    }

    public static func removeConfirmation(_ name: String) -> String {
        AppLanguage.current.pick(
            es: "¿Quitar \(name)? Se borra su clave del llavero, también para las otras apps de Tonamox.",
            en: "Remove \(name)? Its key is deleted from the Keychain, for the other Tonamox apps too.",
            ko: "\(name)을(를) 제거하겠습니까? 해당 키가 키체인에서 삭제되며, 다른 Tonamox 앱에서도 삭제됩니다.",
            zh: "要移除\(name)吗？其密钥将从钥匙串中删除，其他Tonamox App也会一并失去该密钥。")
    }
}

/// The «Otro compatible con OpenAI» entry. v1 keeps exactly one, stored where the old «Servidor propio» lived.
public struct CustomProvider: Codable, Hashable, Sendable {
    public var address: String
    public var modelID: String
    /// Origin the stored key was typed for; nil when no key belongs to this entry.
    public var keyOrigin: String?

    public static let choiceID = "remote:server"
    public static let keychainAccount = "terminal.compatible-server"
    /// Never a `cloud.*` id: the ledger would price it as that cloud's model.
    public static let providerID = "custom.server"
    public static let urlKey = "remoteServer.url"
    public static let modelKey = "remoteServer.model"
    public static let keyOriginKey = "remoteServer.keyOrigin"

    public init(address: String, modelID: String, keyOrigin: String? = nil) {
        self.address = address
        self.modelID = modelID
        self.keyOrigin = keyOrigin
    }

    /// The saved address, when it still parses.
    public var parsedAddress: CompatibleServerAddress? {
        if case .success(let parsed) = CompatibleServerAddress.parse(address) { return parsed }
        return nil
    }

    /// Usable: the address parses and a model id is set.
    public var isConfigured: Bool {
        parsedAddress != nil && !modelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The stored key may be attached only while the address keeps the origin it was typed for.
    public var keyMatchesAddress: Bool {
        guard let keyOrigin, let parsed = parsedAddress else { return false }
        return keyOrigin == parsed.origin
    }

    /// The entry under the pre-preset keys; nil when nothing was saved there.
    public static func stored(in defaults: UserDefaults) -> CustomProvider? {
        let address = defaults.string(forKey: urlKey) ?? ""
        let model = defaults.string(forKey: modelKey) ?? ""
        let origin = defaults.string(forKey: keyOriginKey)
        guard !address.isEmpty || !model.isEmpty || origin != nil else { return nil }
        return CustomProvider(address: address, modelID: model, keyOrigin: origin)
    }

    public func store(in defaults: UserDefaults) {
        defaults.set(address, forKey: Self.urlKey)
        defaults.set(modelID, forKey: Self.modelKey)
        if let keyOrigin {
            defaults.set(keyOrigin, forKey: Self.keyOriginKey)
        } else {
            defaults.removeObject(forKey: Self.keyOriginKey)
        }
    }

    public static func clear(in defaults: UserDefaults) {
        for key in [urlKey, modelKey, keyOriginKey] { defaults.removeObject(forKey: key) }
    }
}

/// Saving the «Otro» entry: what to store and what to do with the key.
public enum CustomProviderSave {
    public enum KeyChange: Hashable, Sendable {
        case keep
        case store(String)
        /// The stored key was typed for another origin and must not follow the address.
        case delete
    }

    public struct Plan: Hashable, Sendable {
        public let entry: CustomProvider
        public let keyChange: KeyChange
        public let message: String
    }

    public enum Refusal: Error, Hashable, Sendable {
        case address(ServerAddressRefusal)
        case missingModel

        public var message: String {
            switch self {
            case .address(let refusal): refusal.message
            case .missingModel:
                AppLanguage.current.pick(es: "Escribe el identificador del modelo que sirve el servidor.",
                                         en: "Type the identifier of the model the server serves.",
                                         ko: "서버에서 제공하는 모델의 식별자를 입력하십시오.", zh: "请输入服务器所提供模型的标识符。")
            }
        }
    }

    public static func plan(
        address: String, model: String, typedKey: String, hasStoredKey: Bool, storedKeyOrigin: String?
    ) -> Result<Plan, Refusal> {
        let parsed: CompatibleServerAddress
        switch CompatibleServerAddress.parse(address) {
        case .failure(let refusal): return .failure(.address(refusal))
        case .success(let value): parsed = value
        }
        let modelID = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !modelID.isEmpty else { return .failure(.missingModel) }
        let key = APIKeyInput.normalized(typedKey)
        let action: KeyChange
        let origin: String?
        if let key {
            action = .store(key)
            origin = parsed.origin
        } else if hasStoredKey && storedKeyOrigin != parsed.origin {
            action = .delete
            origin = nil
        } else {
            action = .keep
            origin = hasStoredKey ? storedKeyOrigin : nil
        }
        let language = AppLanguage.current
        let base = parsed.isLocalNetwork
            ? language.pick(es: "Guardado. Cada mensaje te pedirá permiso antes de enviarse.",
                            en: "Saved. Each message will ask for your permission before it is sent.",
                            ko: "저장되었습니다. 메시지를 보내기 전에 매번 사용자의 승인을 요청합니다.", zh: "已保存。每条消息在发送前都会请求你的批准。")
            : language.pick(es: "Guardado. Es un servidor de internet: cuenta como nube y necesita «Permitir "
                                + "proveedores en la nube».",
                            en: "Saved. It is an internet server: it counts as cloud and needs “Allow cloud "
                                + "providers”.",
                            ko: "저장되었습니다. 인터넷 서버이므로 클라우드로 간주되며 ‘클라우드 제공업체 허용’ 설정이 필요합니다.",
                            zh: "已保存。这是互联网服务器：视为云端，需要打开“允许云端提供商”。")
        let dropped = action == .delete
            ? [language.pick(es: "La clave guardada era de otro servidor y se borró.",
                             en: "The saved key was for another server and was deleted.",
                             ko: "저장된 키는 다른 서버용이었으므로 삭제되었습니다.",
                             zh: "已保存的密钥属于其他服务器，已被删除。")]
            : []
        let entry = CustomProvider(address: parsed.url.absoluteString, modelID: modelID, keyOrigin: origin)
        return .success(Plan(entry: entry, keyChange: action, message: language.sentences([base] + dropped)))
    }
}

/// A pasted key loses surrounding whitespace and line breaks; an empty one is no key.
public enum APIKeyInput {
    public static func normalized(_ typed: String) -> String? {
        let key = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty ? nil : key
    }
}
