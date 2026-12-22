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
    let retention: BilingualText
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
    let behaviour: BilingualText?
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
        defaultModel: String?, suggestions: [String] = [], retention: BilingualText, isPriced: Bool = false,
        streaming: Bool = true, keyConsoleURL: String, honoursTemperature: Bool = true,
        extraBodyFields: [String: String] = [:], behaviour: BilingualText? = nil,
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
        retention: BilingualText(
            es: "Se envía a la API de Anthropic. Consulta su política de conservación de datos.",
            en: "Sent to the Anthropic API. Check its data retention policy."),
        isPriced: true, keyConsoleURL: "https://platform.claude.com/settings/keys")

    public static let openAI = ProviderPreset(
        id: .openAI, displayName: "OpenAI", baseURL: "https://api.openai.com/v1", defaultModel: "gpt-4o",
        retention: BilingualText(
            es: "Se envía a la API de OpenAI. Consulta su política de conservación de datos.",
            en: "Sent to the OpenAI API. Check its data retention policy."),
        isPriced: true, keyConsoleURL: "https://platform.openai.com/api-keys")

    // The app cannot tell a free key from a paid one, so the note names the free tier's terms.
    public static let gemini = ProviderPreset(
        id: .gemini, displayName: "Gemini (Google)", baseURL: "https://generativelanguage.googleapis.com/v1beta/openai/",
        defaultModel: "gemini-3.5-flash-lite",
        suggestions: ["gemini-3.8-flash", "gemini-3.6-flash", "gemini-3.1-flash-lite"],
        retention: BilingualText(
            es: "Se envía a la API de Gemini de Google. Con una clave gratuita, Google puede usar tus mensajes y sus "
                + "respuestas para mejorar sus productos y personas revisoras pueden leerlos: no envíes datos "
                + "sensibles, confidenciales ni personales. Tonamox no puede saber si tu clave es gratuita o de pago.",
            en: "Sent to Google's Gemini API. With a free key, Google may use your messages and its replies to improve "
                + "its products and human reviewers may read them: do not send sensitive, confidential or personal "
                + "data. Tonamox cannot tell whether your key is free or paid."),
        keyConsoleURL: "https://aistudio.google.com/apikey", honoursTemperature: false)

    // Chat Completions is xAI's documented OpenAI-compatible endpoint; no sunset date is published.
    public static let xAI = ProviderPreset(
        id: .xAI, displayName: "Grok (xAI)", baseURL: "https://api.x.ai/v1",
        defaultModel: "grok-4.20-0309-non-reasoning", suggestions: ["grok-4.3", "grok-4.7"],
        retention: BilingualText(
            es: "Se envía a la API de xAI. Según xAI, guarda las peticiones y las respuestas cifradas durante 30 días "
                + "para auditoría, no las usa para entrenar y después las borra; los equipos con retención cero quedan "
                + "fuera.",
            en: "Sent to the xAI API. According to xAI, it keeps requests and replies encrypted for 30 days for "
                + "auditing, does not train on them and then deletes them; zero-retention teams are excluded."),
        keyConsoleURL: "https://console.x.ai/team/default/api-keys")

    // The native endpoint: generally available, unlike the /openai/v1 preview. Its schema has no `stream_options`,
    // so the reply is requested whole.
    public static let mistral = ProviderPreset(
        id: .mistral, displayName: "Mistral", baseURL: "https://api.mistral.ai/v1",
        defaultModel: "mistral-small-latest", suggestions: ["mistral-medium-latest"],
        retention: BilingualText(
            es: "Se envía a la API de Mistral AI. Consulta su política de conservación de datos; en su consola puedes "
                + "desactivar el uso de tus datos para mejorar sus servicios.",
            en: "Sent to the Mistral AI API. Check its data retention policy; in its console you can turn off the use "
                + "of your data to improve its services."),
        streaming: false, keyConsoleURL: "https://console.mistral.ai/api-keys",
        behaviour: BilingualText(es: "La respuesta llega entera al final, sin ir apareciendo.",
                                 en: "The reply arrives whole at the end, without appearing as it goes."))

    // Thinking is on by default and would spend the reply budget; the app sends it off unless «Pensamiento» is on
    // (``reasoningDialect``). Temperature only counts without it.
    public static let deepSeek = ProviderPreset(
        id: .deepSeek, displayName: "DeepSeek", baseURL: "https://api.deepseek.com",
        defaultModel: "deepseek-flash", suggestions: ["deepseek-v4-pro"],
        retention: BilingualText(
            es: "Se envía a la API de DeepSeek. Según su política de privacidad, los datos se guardan en servidores "
                + "de la República Popular China; no indica durante cuánto tiempo.",
            en: "Sent to the DeepSeek API. According to its privacy policy, the data is stored on servers in the "
                + "People's Republic of China; it does not say for how long."),
        keyConsoleURL: "https://platform.deepseek.com/api_keys",
        behaviour: BilingualText(
            es: "Tonamox le pide que no razone salvo que actives «Pensamiento», para que el razonamiento no se coma la "
                + "respuesta.",
            en: "Tonamox asks it not to reason unless you turn on “Thinking”, so the reasoning does not eat up the "
                + "reply."))

    public static let miniMax = ProviderPreset(
        id: .miniMax, displayName: "MiniMax", baseURL: "https://api.minimax.io/v1",
        defaultModel: "MiniMax-M3.1-Flash", suggestions: ["MiniMax-M3"],
        retention: BilingualText(
            es: "Se envía a la API internacional de MiniMax. Consulta su política de conservación de datos.",
            en: "Sent to the international MiniMax API. Check its data retention policy."),
        keyConsoleURL: "https://platform.minimax.io/user-center/basic-information/interface-key",
        honoursTemperature: false,
        behaviour: BilingualText(
            es: "Ignora la temperatura, y su razonamiento cuenta dentro de la longitud de la respuesta: con una "
                + "longitud corta puede quedar poca respuesta.",
            en: "It ignores the temperature, and its reasoning counts within the reply length: with a short length "
                + "little reply may be left."))

    public static let openRouter = ProviderPreset(
        id: .openRouter, displayName: "OpenRouter", baseURL: "https://openrouter.ai/api/v1", defaultModel: nil,
        retention: BilingualText(
            es: "Se envía a OpenRouter, que lo reenvía al proveedor del modelo que elijas. Consulta la política de "
                + "conservación de datos de OpenRouter y la de ese proveedor.",
            en: "Sent to OpenRouter, which forwards it to the provider of the model you choose. Check the data "
                + "retention policy of OpenRouter and that of that provider."),
        keyConsoleURL: "https://openrouter.ai/keys")

    // OpenAI-compatible per https://www.orcarouter.ai (2026-11-26): base https://api.orcarouter.ai/v1, model
    // "orcarouter/auto" routes automatically. Its key page sits behind the console login.
    public static let orcaRouter = ProviderPreset(
        id: .orcaRouter, displayName: "OrcaRouter", baseURL: "https://api.orcarouter.ai/v1",
        defaultModel: "orcarouter/auto",
        retention: BilingualText(
            es: "Se envía a OrcaRouter, que lo reenvía al proveedor del modelo elegido. Consulta su política de "
                + "conservación de datos y la de ese proveedor.",
            en: "Sent to OrcaRouter, which forwards it to the provider of the chosen model. Check its data retention "
                + "policy and that of that provider."),
        keyConsoleURL: "https://www.orcarouter.ai/login")

    // Per silkcompute.com/docs (quickstart, models, reasoning, security; read 2026-12-03): base
    // https://api.silkcompute.com, Bearer key, streaming with include_usage. Every model thinks, effort defaults to
    // "high" and thinking counts toward max_tokens; the effort is chosen in «Pensamiento» (RemoteReasoningTable).
    // Every listed id ends in "-uncensored", so none is offered by default: the owner chooses.
    public static let silkCompute = ProviderPreset(
        id: .silkCompute, displayName: "Silk Compute", baseURL: "https://api.silkcompute.com", defaultModel: nil,
        retention: BilingualText(
            es: "Se envía a la API de Silk Compute. Según su documentación, las peticiones y las respuestas pasan por "
                + "sus servidores sin guardarse; sí guarda el modelo, los tokens y el coste de cada petición, y "
                + "registros técnicos con la IP. No dice si las usa para entrenar.",
            en: "Sent to the Silk Compute API. According to its documentation, requests and replies pass through its "
                + "servers without being stored; it does keep the model, the tokens and the cost of each request, and "
                + "technical logs with the IP. It does not say whether it trains on them."),
        keyConsoleURL: "https://platform.silkcompute.com/api-keys",
        behaviour: BilingualText(
            es: "Todos sus modelos razonan y el razonamiento cuenta dentro de la longitud de la respuesta. El esfuerzo "
                + "se elige en «Pensamiento»; por defecto, «Mínimo del modelo», que lo reduce pero no lo apaga. Sus "
                + "modelos no tienen filtros de contenido.",
            en: "All its models reason and the reasoning counts within the reply length. The effort is chosen in "
                + "“Thinking”; by default, “Model minimum”, which reduces it but does not turn it off. Its models have "
                + "no content filters."))

    // Per docs.z.ai (api-reference/introduction, llm/chat-completion, capabilities/thinking-mode; read 2026-12-03):
    // general base https://api.z.ai/api/paas/v4 (not the Coding Plan one), Bearer key. GLM-5.4 and GLM-5.3-Flash
    // always think, with effort "max" by default; the effort is chosen in «Pensamiento». The schema documents no `stream_options` and caps
    // temperature at 1.0 (the app's slider reaches 1.2), so the reply is requested whole and no temperature is sent.
    public static let zAI = ProviderPreset(
        id: .zAI, displayName: "GLM (Z.ai)", baseURL: "https://api.z.ai/api/paas/v4",
        defaultModel: "glm-5.3-flash", suggestions: ["glm-5.4"],
        retention: BilingualText(
            es: "Se envía a la API de Z.ai, que según su política trata los datos en Singapur en tiempo real y no "
                + "guarda el contenido de las peticiones ni de las respuestas. No dice si las usa para entrenar.",
            en: "Sent to the Z.ai API, which according to its policy processes the data in Singapore in real time "
                + "and does not keep the content of requests or replies. It does not say whether it trains on them."),
        streaming: false, keyConsoleURL: "https://z.ai/manage-apikey/apikey-list", honoursTemperature: false,
        behaviour: BilingualText(
            es: "La respuesta llega entera al final. Ignora la temperatura de Tonamox. Sus modelos GLM siempre razonan "
                + "y el razonamiento cuenta dentro de la longitud: el esfuerzo se elige en «Pensamiento», «Bajo» por "
                + "defecto. Usa una clave estándar, no la del Coding Plan.",
            en: "The reply arrives whole at the end. It ignores Tonamox's temperature. Its GLM models always reason "
                + "and the reasoning counts within the length: the effort is chosen in “Thinking”, “Low” by default. "
                + "Use a standard key, not the Coding Plan one."))

    // Per trymorse.ai/inference/docs (overview, openai-compatibility, streaming, privacy-tiers, model pages; read
    // 2026-12-03): base https://inference.trymorse.ai/v1, Bearer key, streaming with include_usage, temperature
    // forwarded. Without a privacy floor a request runs below TEE; deepseek-v4.1-flash and kimi-k3.1-pro are sold
    // at the Private tier. Its public /v1/models response shape is undocumented, so no model list is fetched.
    public static let morse = ProviderPreset(
        id: .morse, displayName: "Morse", baseURL: "https://inference.trymorse.ai/v1",
        defaultModel: "deepseek/deepseek-v4.1-flash", suggestions: ["moonshotai/kimi-k3.1-pro"],
        retention: BilingualText(
            es: "Se envía a Morse, que lo reenvía al proveedor del modelo elegido. Según su documentación, Morse no "
                + "guarda las peticiones ni las respuestas y no dice al proveedor quién eres; Morse ve el modelo, la "
                + "hora y los tokens para facturar. Con el nivel «Private», el proveedor se compromete por contrato o "
                + "política a no guardar nada, sin que Morse pueda demostrarlo.",
            en: "Sent to Morse, which forwards it to the provider of the chosen model. According to its "
                + "documentation, Morse keeps neither requests nor replies and does not tell the provider who you are; "
                + "Morse sees the model, the time and the tokens for billing. With the “Private” tier, the provider "
                + "commits by contract or policy to keep nothing, without Morse being able to prove it."),
        keyConsoleURL: "https://console.trymorse.ai",
        behaviour: BilingualText(
            es: "Sus modelos pueden razonar antes de responder, y el razonamiento puede ocupar parte de la longitud de "
                + "la respuesta. En los modelos sugeridos, el esfuerzo se elige en «Pensamiento», «Bajo» por defecto.",
            en: "Its models may reason before replying, and the reasoning may take part of the reply length. On the "
                + "suggested models, the effort is chosen in “Thinking”, “Low” by default."))

    // Checked against docs.venice.ai/data/model-catalog.json on 2026-11-30: all three are «private» and not scheduled
    // for removal. The full list (uncensored models included) comes from its public /models endpoint, which per
    // docs.venice.ai/api-reference/endpoint/models/list (2026-12-01) needs no key.
    public static let venice = ProviderPreset(
        id: .venice, displayName: "Venice AI", baseURL: "https://api.venice.ai/api/v1",
        defaultModel: "z-ai-glm-5-3", suggestions: ["zai-org-glm-5-2", "kimi-k2-6"],
        retention: BilingualText(
            es: "Se envía a la API de Venice AI. Según su documentación, no guarda ni registra el contenido de las "
                + "peticiones ni de las respuestas en la inferencia normal, pero sí trata metadatos (cuenta, clave, "
                + "hora, tokens, IP) sin indicar durante cuánto tiempo. Con un modelo anonimizado el texto llega a "
                + "otro proveedor, y Venice no dice qué guarda ese proveedor.",
            en: "Sent to the Venice AI API. According to its documentation, it neither stores nor logs the content of "
                + "requests or replies in normal inference, but it does process metadata (account, key, time, tokens, "
                + "IP) without saying for how long. With an anonymized model the text reaches another provider, and "
                + "Venice does not say what that provider keeps."),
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
        retention: BilingualText(
            es: "Se envía a Amazon Bedrock (AWS). Según la ficha del modelo (consultada el 1 de diciembre de 2026), "
                + "Bedrock no conserva las peticiones ni las respuestas de Ergo-1.0 y los operadores de AWS no tienen "
                + "acceso a ellas, pero el titular de la cuenta de AWS puede activar el registro de invocaciones, que "
                + "sí las guarda.",
            en: "Sent to Amazon Bedrock (AWS). According to the model card (checked on December 1, 2026), Bedrock "
                + "keeps neither the requests nor the replies of Ergo-1.0 and AWS operators have no access to them, "
                + "but the AWS account holder can turn on invocation logging, which does store them."),
        streaming: false, keyConsoleURL: "https://docs.aws.amazon.com/bedrock/latest/userguide/api-keys.html",
        behaviour: BilingualText(
            es: "La respuesta llega entera al final. Siempre razona (el esfuerzo se elige en «Pensamiento», «Bajo» por "
                + "defecto) y el razonamiento cuenta dentro de la longitud, así que Tonamox pide al menos "
                + "\(bedrockMinimumReplyTokens) tokens de salida. Usa la región us-east-1: para otra, añade su "
                + "dirección regional en «" + ProvidersFormText.otherTitleSpanish + "». Las claves de corta duración "
                + "caducan como máximo a las 12 horas y solo valen en la región donde se crearon.",
            en: "The reply arrives whole at the end. It always reasons (the effort is chosen in “Thinking”, “Low” by "
                + "default) and the reasoning counts within the length, so Tonamox asks for at least "
                + "\(bedrockMinimumReplyTokens) output tokens. It uses the us-east-1 region: for another, add its "
                + "regional address in “" + ProvidersFormText.otherTitleEnglish + "”. Short-term keys expire after 12 "
                + "hours at most and only work in the region where they were created."),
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
    public static var title: String { AppLanguage.current.pick(es: "Proveedores", en: "Providers") }
    /// Both spellings stay addressable: the Bedrock note, built once, names this entry in each language.
    static let otherTitleSpanish = "Otro compatible con OpenAI"
    static let otherTitleEnglish = "Other OpenAI-Compatible"
    public static var otherTitle: String { AppLanguage.current.pick(es: otherTitleSpanish, en: otherTitleEnglish) }
    public static var savedHeader: String { AppLanguage.current.pick(es: "Guardados", en: "Saved") }
    public static var remove: String { AppLanguage.current.pick(es: "Quitar", en: "Remove") }
    public static var unknownCost: String { AppLanguage.current.pick(es: "Coste desconocido", en: "Unknown Cost") }
    public static var keyFooter: String {
        AppLanguage.current.pick(
            es: "La clave se guarda en el llavero del iPhone, compartido con las otras apps de Tonamox; nunca en "
                + "archivos ni en registros.",
            en: "The key is stored in the iPhone's Keychain, shared with the other Tonamox apps; never in files or "
                + "logs.")
    }
    public static var otherNote: String {
        AppLanguage.current.pick(es: "Se envía al servidor que configuraste. Tonamox no sabe qué guarda.",
                                 en: "Sent to the server you set up. Tonamox does not know what it keeps.")
    }
    public static var otherFooter: String {
        AppLanguage.current.pick(
            es: "Por ejemplo llama-server u Ollama en tu Mac: http://192.168.1.20:8080/v1, o un servicio de internet "
                + "con https://. Con http:// solo se admite una IP de tu red local; un servidor de internet cuenta "
                + "como nube. La clave es opcional y solo se envía al servidor para el que la escribiste.",
            en: "For example llama-server or Ollama on your Mac: http://192.168.1.20:8080/v1, or an internet service "
                + "with https://. With http:// only an IP on your local network is accepted; an internet server "
                + "counts as cloud. The key is optional and is only sent to the server you typed it for.")
    }
    public static var copilotNote: String {
        AppLanguage.current.pick(
            es: "GitHub Copilot no aparece: no tiene una API oficial que funcione con una clave.",
            en: "GitHub Copilot does not appear: it has no official API that works with a key.")
    }
    public static var unpricedNote: String {
        AppLanguage.current.pick(
            es: "Tonamox no conoce su precio: la hoja de aprobación dirá «Coste desconocido» y el límite de gasto no "
                + "podrá comprobarlo.",
            en: "Tonamox does not know its price: the approval sheet will say “Unknown Cost” and the spend limit "
                + "will not be able to check it.")
    }
    public static var pricedNote: String {
        AppLanguage.current.pick(
            es: "Solo el modelo por defecto tiene precio conocido; con otro, la hoja de aprobación dirá «Coste "
                + "desconocido».",
            en: "Only the default model has a known price; with another, the approval sheet will say “Unknown "
                + "Cost”.")
    }
    public static var claudePricedNote: String {
        AppLanguage.current.pick(
            es: "Los modelos de Claude de la lista tienen precio de tabla (consultado el " + ClaudeJudgePrices.checkedOn
                + "); con otro identificador, la hoja de aprobación dirá «Coste desconocido».",
            en: "The Claude models on the list have a table price (checked on " + ClaudeJudgePrices.checkedOn
                + "); with another identifier, the approval sheet will say “Unknown Cost”.")
    }
    public static var venicePricedNote: String {
        AppLanguage.current.pick(
            es: "Venice indica el coste de cada mensaje al responder. Antes de enviar, la hoja de aprobación solo lo "
                + "conoce si elegiste el modelo en «Ver todos los modelos»; si no, dirá «Coste desconocido».",
            en: "Venice states the cost of each message when it replies. Before sending, the approval sheet only "
                + "knows it if you chose the model in “See All Models”; otherwise it will say “Unknown Cost”.")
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
            es: "En tu red local no tiene coste. Con un servidor de internet, la hoja de aprobación dirá «Coste "
                + "desconocido» y el límite de gasto no podrá comprobarlo.",
            en: "On your local network it has no cost. With an internet server, the approval sheet will say "
                + "“Unknown Cost” and the spend limit will not be able to check it.")
    }
    public static var enterKey: String { AppLanguage.current.pick(es: "Escribe la clave API.", en: "Type the API key.") }
    public static var keySaveFailed: String {
        AppLanguage.current.pick(es: "No se pudo guardar la clave en el llavero.",
                                 en: "The key could not be saved in the Keychain.")
    }

    /// Built from ``ProviderPreset/all`` so it cannot drift from the cards.
    public static var linkFooter: String {
        let names = ProviderPreset.all.map(\.shortName).joined(separator: ", ")
        let tab = ModelSheetTab.remote.title
        return AppLanguage.current.pick(
            es: names + " o un servidor compatible con OpenAI. Cada proveedor conectado aparece en «Selecciona un "
                + "modelo» › «" + tab + "».",
            en: names + " or an OpenAI-compatible server. Each connected provider appears in “Select a Model” › “"
                + tab + "”.")
    }

    public static var getKey: String { AppLanguage.current.pick(es: "Conseguir una clave", en: "Get a Key") }
    public static let getKeySymbol = "arrow.up.right.square"
    public static var deleteKey: String { AppLanguage.current.pick(es: "Borrar clave", en: "Delete Key") }
    public static var removeProvider: String { AppLanguage.current.pick(es: "Quitar proveedor", en: "Remove Provider") }
    public static var addCustom: String {
        AppLanguage.current.pick(es: "Añadir proveedor compatible con OpenAI", en: "Add OpenAI-Compatible Provider")
    }
    public static let addCustomSymbol = "plus"
    /// The «+» is off while the one «Otro» entry exists; v1 keeps a single custom provider.
    public static var addCustomUnavailableHint: String {
        AppLanguage.current.pick(es: "Ya hay un proveedor compatible con OpenAI. Edítalo en su tarjeta.",
                                 en: "There is already an OpenAI-compatible provider. Edit it on its card.")
    }
    public static var modelRow: String { AppLanguage.current.pick(es: "Modelo", en: "Model") }
    public static var save: String { AppLanguage.current.pick(es: "Guardar", en: "Save") }

    public static func keyField(_ preset: ProviderPreset) -> String {
        AppLanguage.current.pick(es: "Clave API de " + preset.shortName, en: preset.shortName + " API Key")
    }

    public static func getKeyHint(_ preset: ProviderPreset) -> String {
        switch (preset.id, AppLanguage.current) {
        case (.bedrock, .es): "Abre en Safari la guía de AWS para crear una clave de Amazon Bedrock."
        case (.bedrock, .en): "Opens AWS's guide to creating an Amazon Bedrock key in Safari."
        case (_, .es): "Abre la consola de " + preset.shortName + " en Safari para crear una clave."
        case (_, .en): "Opens the " + preset.shortName + " console in Safari to create a key."
        }
    }

    public static func keyDeletedMessage(_ name: String) -> String {
        AppLanguage.current.pick(es: "Se borró la clave de \(name).", en: "The \(name) key was deleted.")
    }

    public static func deleteKeyConfirmation(_ name: String) -> String {
        AppLanguage.current.pick(
            es: "¿Borrar la clave de \(name)? Se borra del llavero, también para las otras apps de Tonamox.",
            en: "Delete the \(name) key? It is deleted from the Keychain, for the other Tonamox apps too.")
    }

    public static func savedCount(_ count: Int) -> String {
        switch (AppLanguage.current, count) {
        case (.es, 0): "Ninguno guardado"
        case (.es, 1): "1 guardado"
        case (.es, _): "\(count) guardados"
        case (.en, 0): "None saved"
        case (.en, _): "\(count) saved"
        }
    }

    /// The footer under the key field: retention, how it behaves when it differs, then cost.
    public static func presetFooter(_ preset: ProviderPreset) -> String {
        [preset.retentionNote, preset.behaviourNote, costNote(preset)]
            .compactMap { $0 }.joined(separator: " ")
    }

    public static func savedMessage(_ preset: ProviderPreset) -> String {
        switch (preset.defaultModel == nil, AppLanguage.current) {
        case (true, .es):
            "Clave guardada. Elige un modelo con el botón de información (i) de su fila en «Selecciona un modelo»."
        case (true, .en):
            "Key saved. Choose a model with the info button (i) on its row in “Select a Model”."
        case (false, .es): "Clave guardada. Cada mensaje te pedirá permiso antes de enviarse."
        case (false, .en): "Key saved. Each message will ask for your permission before it is sent."
        }
    }

    public static func removeConfirmation(_ name: String) -> String {
        AppLanguage.current.pick(
            es: "¿Quitar \(name)? Se borra su clave del llavero, también para las otras apps de Tonamox.",
            en: "Remove \(name)? Its key is deleted from the Keychain, for the other Tonamox apps too.")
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
                                         en: "Type the identifier of the model the server serves.")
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
                            en: "Saved. Each message will ask for your permission before it is sent.")
            : language.pick(es: "Guardado. Es un servidor de internet: cuenta como nube y necesita «Allow cloud "
                                + "providers».",
                            en: "Saved. It is an internet server: it counts as cloud and needs “Allow cloud "
                                + "providers”.")
        let dropped = action == .delete
            ? language.pick(es: " La clave guardada era de otro servidor y se borró.",
                            en: " The saved key was for another server and was deleted.")
            : ""
        let entry = CustomProvider(address: parsed.url.absoluteString, modelID: modelID, keyOrigin: origin)
        return .success(Plan(entry: entry, keyChange: action, message: base + dropped))
    }
}

/// A pasted key loses surrounding whitespace and line breaks; an empty one is no key.
public enum APIKeyInput {
    public static func normalized(_ typed: String) -> String? {
        let key = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty ? nil : key
    }
}
