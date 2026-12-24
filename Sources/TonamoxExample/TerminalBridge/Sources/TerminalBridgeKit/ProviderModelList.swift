import Foundation

// Pure parts of a provider's full model list: where it is fetched, how its JSON is read, which entries are shown and
// how they read in Spanish. The app does the one GET; nothing here touches the network.

/// A model-list endpoint a preset can be asked for safely, only when the owner taps for it.
public struct ProviderModelListEndpoint: Hashable, Sendable {
    public enum Format: Hashable, Sendable {
        /// `GET /models?type=text`, documented at docs.venice.ai/api-reference/endpoint/models/list.
        case venice
    }

    public let url: URL
    public let listFormat: Format
    /// false: the endpoint is public, so the stored key never leaves the keychain for it.
    public let sendsKey: Bool
    /// Host named in the footer, so the owner knows who receives the request.
    public var host: String { url.host() ?? url.absoluteString }

    public init(url: URL, listFormat: Format, sendsKey: Bool) {
        self.url = url
        self.listFormat = listFormat
        self.sendsKey = sendsKey
    }
}

public enum ProviderModelPrivacy: String, Hashable, Sendable {
    case privateInference = "private"
    case anonymized
    case unknown
}

/// One entry of a provider's list, with every optional field the provider may leave out.
public struct ProviderModelEntry: Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String?
    public let privacy: ProviderModelPrivacy
    public let inputUSDPerMillion: Double?
    public let outputUSDPerMillion: Double?
    public let contextTokens: Int?
    public let supportsVision: Bool
    public let supportsReasoning: Bool
    /// Venice: whether `reasoning_effort` is taken, its options in Venice's order (empty when not given) and default.
    public let supportsReasoningEffort: Bool
    public let reasoningEffortOptions: [String]
    public let defaultReasoningEffort: String?
    public let supportsTools: Bool
    public let isUncensored: Bool
    public let isOffline: Bool
    public let isBeta: Bool
    /// Venice's `e2ee-*` models: Tonamox never does their client-side encryption, so a send goes in clear
    /// (``VenicePlaintextSend``).
    public let offersEndToEndEncryption: Bool
    public let removalDate: Date?
    public let replacementID: String?
    public let traits: [String]

    public init(
        id: String, name: String? = nil, privacy: ProviderModelPrivacy = .unknown, inputUSDPerMillion: Double? = nil,
        outputUSDPerMillion: Double? = nil, contextTokens: Int? = nil, supportsVision: Bool = false,
        supportsReasoning: Bool = false, supportsTools: Bool = false, isUncensored: Bool = false,
        isOffline: Bool = false, isBeta: Bool = false, offersEndToEndEncryption: Bool = false,
        removalDate: Date? = nil, replacementID: String? = nil, traits: [String] = [],
        supportsReasoningEffort: Bool = false, reasoningEffortOptions: [String] = [],
        defaultReasoningEffort: String? = nil
    ) {
        self.id = id
        self.name = name
        self.privacy = privacy
        self.inputUSDPerMillion = inputUSDPerMillion
        self.outputUSDPerMillion = outputUSDPerMillion
        self.contextTokens = contextTokens
        self.supportsVision = supportsVision
        self.supportsReasoning = supportsReasoning
        self.supportsReasoningEffort = supportsReasoningEffort
        self.reasoningEffortOptions = reasoningEffortOptions
        self.defaultReasoningEffort = defaultReasoningEffort
        self.supportsTools = supportsTools
        self.isUncensored = isUncensored
        self.isOffline = isOffline
        self.isBeta = isBeta
        self.offersEndToEndEncryption = offersEndToEndEncryption
        self.removalDate = removalDate
        self.replacementID = replacementID
        self.traits = traits
    }

    /// Removed models and offline ones cannot answer, so the list leaves them out.
    public func isSelectable(at now: Date) -> Bool {
        guard !isOffline else { return false }
        guard let removalDate else { return true }
        return removalDate > now
    }

    public var isDeprecated: Bool { removalDate != nil }
}

public enum ProviderModelListError: Error, Equatable, Sendable {
    case unreadable
    case empty
    case tooLarge
}

/// Reads a response body up to `limit` bytes and stops there, so an oversized body is never held whole in memory.
public enum ProviderModelListBody {
    public static func collect<Bytes: AsyncSequence>(
        _ bytes: Bytes, expectedLength: Int64 = -1, limit: Int
    ) async throws -> Data where Bytes.Element == UInt8 {
        guard expectedLength <= Int64(limit) else { throw ProviderModelListError.tooLarge }
        var data = Data()
        data.reserveCapacity(expectedLength > 0 ? Int(expectedLength) : 0)
        for try await byte in bytes {
            guard data.count < limit else { throw ProviderModelListError.tooLarge }
            data.append(byte)
        }
        return data
    }
}

/// Reads a provider's list; one malformed entry is skipped, never the whole list.
public enum ProviderModelListDecoder {
    public static func decode(_ data: Data, format: ProviderModelListEndpoint.Format) throws -> [ProviderModelEntry] {
        switch format {
        case .venice: try decodeVenice(data)
        }
    }

    static func decodeVenice(_ data: Data) throws -> [ProviderModelEntry] {
        guard let page = try? JSONDecoder().decode(VenicePage.self, from: data) else {
            throw ProviderModelListError.unreadable
        }
        let entries = page.data.compactMap { $0.decoded?.entry }
        guard !entries.isEmpty else { throw ProviderModelListError.empty }
        return entries
    }

    private struct VenicePage: Decodable {
        let data: [Lenient<VeniceModel>]
    }

    private struct Lenient<Value: Decodable>: Decodable {
        let decoded: Value?
        init(from decoder: any Decoder) throws {
            decoded = try? Value(from: decoder)
        }
    }

    private struct VeniceModel: Decodable {
        let id: String
        let type: String?
        let context_length: Int?
        let model_spec: Spec?

        struct Spec: Decodable {
            let name: String?
            let privacy: String?
            let availableContextTokens: Int?
            let offline: Bool?
            let beta: Bool?
            let betaModel: Bool?
            let uncensored: Bool?
            let traits: [String]?
            let prices: Pricing?
            let features: Capabilities?
            let retirement: Deprecation?

            enum CodingKeys: String, CodingKey {
                case name, privacy, availableContextTokens, offline, beta, betaModel, uncensored, traits
                case prices = "pricing"
                case features = "capabilities"
                case retirement = "deprecation"
            }
        }

        struct Pricing: Decodable {
            let input: Price?
            let output: Price?
        }

        struct Price: Decodable {
            let usd: Double?
        }

        struct Capabilities: Decodable {
            let supportsVision: Bool?
            let supportsReasoning: Bool?
            let supportsReasoningEffort: Bool?
            let reasoningEffortOptions: [String]?
            let defaultReasoningEffort: String?
            let supportsFunctionCalling: Bool?
            let supportsE2EE: Bool?
        }

        struct Deprecation: Decodable {
            let removesAt: String?
            let date: String?
            let replacementModelId: String?
        }

        /// nil for a non-text entry or an empty id.
        var entry: ProviderModelEntry? {
            let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, type == nil || type == "text" else { return nil }
            let spec = model_spec
            let capabilities = spec?.features
            let removal = (spec?.retirement?.removesAt ?? spec?.retirement?.date).flatMap(ProviderModelListDecoder.date)
            return ProviderModelEntry(
                id: trimmed, name: spec?.name, privacy: spec?.privacy.flatMap { ProviderModelPrivacy(rawValue: $0) } ?? .unknown,
                inputUSDPerMillion: spec?.prices?.input?.usd, outputUSDPerMillion: spec?.prices?.output?.usd,
                contextTokens: spec?.availableContextTokens ?? context_length,
                supportsVision: capabilities?.supportsVision ?? false,
                supportsReasoning: capabilities?.supportsReasoning ?? false,
                supportsTools: capabilities?.supportsFunctionCalling ?? false,
                isUncensored: spec?.uncensored ?? false, isOffline: spec?.offline ?? false,
                isBeta: (spec?.beta ?? false) || (spec?.betaModel ?? false),
                offersEndToEndEncryption: capabilities?.supportsE2EE ?? false,
                // A deprecation without a readable date is still a deprecation; the distant future keeps it listed.
                removalDate: spec?.retirement == nil ? nil : (removal ?? .distantFuture),
                replacementID: spec?.retirement?.replacementModelId, traits: spec?.traits ?? [],
                supportsReasoningEffort: capabilities?.supportsReasoningEffort ?? false,
                reasoningEffortOptions: capabilities?.reasoningEffortOptions ?? [],
                defaultReasoningEffort: capabilities?.defaultReasoningEffort)
        }
    }

    // Configured once and never mutated, so sharing it across threads is safe.
    nonisolated(unsafe) private static let fractionalDates: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    nonisolated(unsafe) private static let wholeSecondDates: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func date(_ text: String) -> Date? {
        fractionalDates.date(from: text) ?? wholeSecondDates.date(from: text)
    }
}

/// Which entries the searchable list shows, and in which order.
public enum ProviderModelListFilter {
    /// Selectable entries matching every word of `query` (id, name or badge), the provider's defaults first, then by
    /// id. The model in use stays listed even when it no longer is selectable, so the checkmark never vanishes.
    public static func visible(
        _ entries: [ProviderModelEntry], query: String, now: Date, keeping current: String? = nil
    ) -> [ProviderModelEntry] {
        let words = folded(query).split(whereSeparator: \.isWhitespace).map(String.init)
        return entries
            .filter { $0.isSelectable(at: now) || $0.id == current }
            .filter { entry in words.allSatisfy { searchText(entry).contains($0) } }
            .sorted(by: order)
    }

    private static func searchText(_ entry: ProviderModelEntry) -> String {
        let text = ([entry.id, entry.name ?? "", ProviderModelListText.privacyLabel(entry.privacy)]
            + ProviderModelListText.badges(entry)).joined(separator: " ")
        return folded(text)
    }

    /// «vision» finds «Visión»: the badges are accented Spanish, the ids and many queries are not.
    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private static func order(_ lhs: ProviderModelEntry, _ rhs: ProviderModelEntry) -> Bool {
        let lhsDefault = lhs.traits.contains("default")
        let rhsDefault = rhs.traits.contains("default")
        if lhsDefault != rhsDefault { return lhsDefault }
        return lhs.id.localizedStandardCompare(rhs.id) == .orderedAscending
    }
}

/// One feature badge of a provider model row.
public enum ProviderModelBadge: Hashable, Sendable, CaseIterable {
    case uncensored
    case vision
    case reasoning
    case tools
    case beta

    public var title: String {
        switch self {
        case .uncensored: ProviderModelListText.uncensored
        case .vision: ProviderModelListText.vision
        case .reasoning: ProviderModelListText.reasoning
        case .tools: ProviderModelListText.tools
        case .beta: ProviderModelListText.beta
        }
    }
}

/// Texts of the full model list.
public enum ProviderModelListText {
    public static var privateLabel: String { AppLanguage.current.pick(es: "Privado", en: "Private",
                                                                      ko: "비공개", zh: "私密") }
    public static var anonymizedLabel: String { AppLanguage.current.pick(es: "Anonimizado", en: "Anonymized",
                                                                         ko: "익명화됨", zh: "已匿名化") }
    public static var uncensored: String { AppLanguage.current.pick(es: "Sin censura", en: "Uncensored",
                                                                    ko: "필터 없음", zh: "无过滤") }
    public static var vision: String { AppLanguage.current.pick(es: "Visión", en: "Vision", ko: "비전", zh: "视觉") }
    public static var reasoning: String { AppLanguage.current.pick(es: "Razonamiento", en: "Reasoning",
                                                                   ko: "추론", zh: "推理") }
    public static var tools: String { AppLanguage.current.pick(es: "Herramientas", en: "Tools", ko: "도구", zh: "工具") }
    public static let beta = "Beta"
    public static var searchPrompt: String { AppLanguage.current.pick(es: "Buscar modelo", en: "Search Model",
                                                                      ko: "모델 검색", zh: "搜索模型") }
    public static var loading: String { AppLanguage.current.pick(es: "Cargando la lista…", en: "Loading the list…",
                                                                 ko: "목록 로드 중…", zh: "正在加载列表…") }
    public static var noMatches: String {
        AppLanguage.current.pick(es: "Ningún modelo coincide con la búsqueda.", en: "No model matches the search.",
                                 ko: "검색과 일치하는 모델이 없습니다.", zh: "没有与搜索匹配的模型。")
    }
    public static var unknownPrice: String { AppLanguage.current.pick(es: "Precio no indicado", en: "Price not stated",
                                                                      ko: "가격 정보 없음", zh: "未注明价格") }
    public static var endToEndNote: String {
        AppLanguage.current.pick(
            es: "Admite cifrado de extremo a extremo, pero Tonamox no lo usa: la petición va sin cifrar y Venice ve "
                + "el texto.",
            en: "It supports end-to-end encryption, but Tonamox does not use it: the request goes unencrypted and "
                + "Venice sees the text.",
            ko: "종단간 암호화를 지원하지만 Tonamox는 이를 사용하지 않습니다. 요청은 암호화되지 않은 상태로 전송되며 Venice가 텍스트를 보게 됩니다.",
            zh: "支持端到端加密，但Tonamox不使用该功能：请求以未加密方式发送，Venice会看到文本。")
    }
    public static var privacyExplanation: String {
        AppLanguage.current.pick(
            es: "Privado: según Venice, se procesa sin guardar el contenido. Anonimizado: lo atiende otro proveedor "
                + "sin tu identidad de Venice, pero ese proveedor ve el texto y Venice no dice qué guarda.",
            en: "Private: according to Venice, it is processed without keeping the content. Anonymized: another "
                + "provider serves it without your Venice identity, but that provider sees the text and Venice does "
                + "not say what it keeps.",
            ko: """
                비공개: Venice에 따르면 내용을 저장하지 않고 처리합니다. 익명화됨: 다른 제공업체가 사용자의 Venice 신원 정보 없이 처리하지만, 해당 제공업체는 텍스트를 보게 되며 \
                Venice는 그 제공업체가 무엇을 보관하는지 알려 주지 않습니다.
                """,
            zh: "私密：据Venice称，处理时不会保存内容。已匿名化：由另一家提供商处理，不包含你的Venice身份信息，但该提供商会看到文本，且Venice未说明其会保存什么。")
    }

    public static func showAll(_ preset: ProviderPreset) -> String {
        let name = preset.shortName
        return AppLanguage.current.pick(es: "Ver todos los modelos de \(name)", en: "See All \(name) Models",
                                        ko: "\(name)의 모든 모델 보기", zh: "查看所有\(name)模型")
    }

    public static func listTitle(_ preset: ProviderPreset) -> String {
        let name = preset.shortName
        return AppLanguage.current.pick(es: "Modelos de \(name)", en: "\(name) Models",
                                        ko: "\(name) 모델", zh: "\(name)模型")
    }

    public static func footer(_ endpoint: ProviderModelListEndpoint) -> String {
        switch AppLanguage.current {
        case .es:
            "Al pulsarlo, Tonamox pide la lista a \(endpoint.host): es una petición de red al proveedor, "
                + (endpoint.sendsKey ? "con tu clave. " : "sin tu clave. ") + "No se envía ningún mensaje."
        case .en:
            "When tapped, Tonamox asks \(endpoint.host) for the list: it is a network request to the provider, "
                + (endpoint.sendsKey ? "with your key. " : "without your key. ") + "No message is sent."
        case .ko:
            endpoint.sendsKey
                ? """
                    탭하면 Tonamox가 \(endpoint.host)에 목록을 요청합니다. 이는 제공업체로 보내는 네트워크 요청이며 사용자의 \
                    키가 포함됩니다. 메시지는 전송되지 않습니다.
                    """
                : """
                    탭하면 Tonamox가 \(endpoint.host)에 목록을 요청합니다. 이는 제공업체로 보내는 네트워크 요청이며 사용자의 \
                    키는 포함되지 않습니다. 메시지는 전송되지 않습니다.
                    """
        case .zhHans:
            endpoint.sendsKey
                ? "轻点后，Tonamox会向\(endpoint.host)请求列表：这是发给提供商的网络请求，包含你的密钥。不会发送任何消息。"
                : "轻点后，Tonamox会向\(endpoint.host)请求列表：这是发给提供商的网络请求，不包含你的密钥。不会发送任何消息。"
        }
    }

    public static func loadFailed(_ preset: ProviderPreset, reason: String) -> String {
        AppLanguage.current.pick(
            es: "No se pudo cargar la lista de \(preset.shortName) (\(reason)). Se muestran las sugerencias.",
            en: "The \(preset.shortName) list could not be loaded (\(reason)). The suggestions are shown.",
            ko: "\(preset.shortName) 목록을 로드할 수 없습니다(\(reason)). 제안된 모델을 표시합니다.",
            zh: "无法加载\(preset.shortName)列表（\(reason)）。将显示建议的模型。")
    }

    public static func failureReason(_ error: ProviderModelListError) -> String {
        let language = AppLanguage.current
        return switch error {
        case .unreadable: language.pick(es: "respuesta ilegible", en: "unreadable response",
                                        ko: "읽을 수 없는 응답", zh: "响应无法读取")
        case .empty: language.pick(es: "lista vacía", en: "empty list", ko: "빈 목록", zh: "列表为空")
        case .tooLarge: language.pick(es: "respuesta demasiado grande", en: "response too large",
                                      ko: "응답이 너무 큼", zh: "响应过大")
        }
    }

    public static func failureReason(status: Int) -> String {
        AppLanguage.current.pick(es: "código \(status)", en: "code \(status)", ko: "코드 \(status)", zh: "代码\(status)")
    }

    public static var offlineReason: String { AppLanguage.current.pick(es: "sin conexión", en: "offline",
                                                                       ko: "오프라인", zh: "离线") }
    public static var networkReason: String { AppLanguage.current.pick(es: "error de red", en: "network error",
                                                                       ko: "네트워크 오류", zh: "网络错误") }

    public static func privacyLabel(_ privacy: ProviderModelPrivacy) -> String {
        switch privacy {
        case .privateInference: privateLabel
        case .anonymized: anonymizedLabel
        case .unknown: AppLanguage.current.pick(es: "Privacidad no indicada", en: "Privacy not stated",
                                                ko: "개인정보 보호 정보 없음", zh: "未注明隐私情况")
        }
    }

    /// Short labels in a fixed order; «Sin censura» first so it is never cut off.
    public static func badges(_ entry: ProviderModelEntry) -> [String] {
        badgeKinds(entry).map(\.title)
    }

    /// The badges as values, so a view can leave one out without comparing display text.
    public static func badgeKinds(_ entry: ProviderModelEntry) -> [ProviderModelBadge] {
        var kinds: [ProviderModelBadge] = []
        if entry.isUncensored { kinds.append(.uncensored) }
        if entry.supportsVision { kinds.append(.vision) }
        if entry.supportsReasoning { kinds.append(.reasoning) }
        if entry.supportsTools { kinds.append(.tools) }
        if entry.isBeta { kinds.append(.beta) }
        return kinds
    }

    /// "Entrada US$ 1,75 · Salida US$ 5,50 por millón de tokens".
    public static func price(_ entry: ProviderModelEntry) -> String {
        guard let input = entry.inputUSDPerMillion, let output = entry.outputUSDPerMillion else { return unknownPrice }
        return AppLanguage.current.pick(
            es: "Entrada US$ \(usd(input)) · Salida US$ \(usd(output)) por millón de tokens",
            en: "Input $\(usd(input)) · Output $\(usd(output)) per million tokens",
            ko: "100만 토큰당 입력 $\(usd(input)) · 출력 $\(usd(output))", zh: "每百万个token：输入$\(usd(input)) · 输出$\(usd(output))")
    }

    /// "Contexto 128 K tokens" / "Context 128K tokens"; nil when the provider does not say.
    public static func context(_ entry: ProviderModelEntry) -> String? {
        guard let tokens = entry.contextTokens, tokens > 0 else { return nil }
        let language = AppLanguage.current
        if tokens >= 1_000_000 {
            let figure = millions.string(from: NSNumber(value: Double(tokens) / 1_000_000)) ?? ""
            return language.pick(es: "Contexto \(figure) M tokens", en: "Context \(figure)M tokens",
                                 ko: "컨텍스트 \(figure)M 토큰", zh: "上下文\(figure)M个token")
        }
        if tokens >= 1_000 {
            let figure = wholeNumbers.string(from: NSNumber(value: Double(tokens) / 1_000)) ?? ""
            return language.pick(es: "Contexto \(figure) K tokens", en: "Context \(figure)K tokens",
                                 ko: "컨텍스트 \(figure)K 토큰", zh: "上下文\(figure)K个token")
        }
        return language.pick(es: "Contexto \(tokens) tokens", en: "Context \(tokens) tokens",
                             ko: "컨텍스트 \(tokens)토큰", zh: "上下文\(tokens)个token")
    }

    public static func deprecation(_ entry: ProviderModelEntry) -> String? {
        guard let removal = entry.removalDate else { return nil }
        let isSoon = removal == .distantFuture
        switch AppLanguage.current {
        case .es:
            let when = isSoon ? "pronto" : "el " + removalDates.string(from: removal)
            let replacement = entry.replacementID.map { "; lo sustituye \($0)" } ?? ""
            return "Se retira \(when)\(replacement)."
        case .en:
            let when = isSoon ? "soon" : "on " + removalDates.string(from: removal)
            let replacement = entry.replacementID.map { "; replaced by \($0)" } ?? ""
            return "Retiring \(when)\(replacement)."
        case .ko:
            let ending = isSoon ? "곧 지원이 종료됩니다." : "\(removalDates.string(from: removal))에 지원이 종료됩니다."
            return AppLanguage.ko.sentences([ending] + (entry.replacementID.map { ["대체 모델: \($0)."] } ?? []))
        case .zhHans:
            let ending = isSoon ? "即将停用" : "将于\(removalDates.string(from: removal))停用"
            return ending + (entry.replacementID.map { "；由\($0)取代。" } ?? "。")
        }
    }

    /// VoiceOver reads one sentence per row instead of each fragment.
    public static func accessibilityLabel(_ entry: ProviderModelEntry) -> String {
        let names = entry.name.map { [$0, entry.id] } ?? [entry.id]
        let note = entry.offersEndToEndEncryption ? [endToEndNote] : []
        return (names + [privacyLabel(entry.privacy), price(entry)] + [context(entry)].compactMap { $0 }
            + badges(entry) + [deprecation(entry)].compactMap { $0 } + note)
            .joined(separator: AppLanguage.current.clauseComma)
    }

    static func usd(_ value: Double) -> String { prices.string(from: NSNumber(value: value)) ?? String(value) }

    private static let pricesES: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 4
        return formatter
    }()

    private static let pricesEN: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 4
        return formatter
    }()

    private static var prices: NumberFormatter {
        AppLanguage.current.select(es: pricesES, en: pricesEN, ko: pricesEN, zh: pricesEN)
    }

    private static let millionsES: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 2
        return formatter
    }()

    private static let millionsEN: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 2
        return formatter
    }()

    private static var millions: NumberFormatter {
        AppLanguage.current.select(es: millionsES, en: millionsEN, ko: millionsEN, zh: millionsEN)
    }

    private static let wholeNumbersES: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter
    }()

    private static let wholeNumbersEN: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter
    }()

    private static var wholeNumbers: NumberFormatter {
        AppLanguage.current.select(es: wholeNumbersES, en: wholeNumbersEN, ko: wholeNumbersEN, zh: wholeNumbersEN)
    }

    private static let removalDatesES: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "d MMM yyyy"
        return formatter
    }()

    private static let removalDatesEN: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "d MMM yyyy"
        return formatter
    }()

    private static let removalDatesKO: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.ko.formattingLocale
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy년 M월 d일"
        return formatter
    }()

    private static let removalDatesZH: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.zhHans.formattingLocale
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy年M月d日"
        return formatter
    }()

    private static var removalDates: DateFormatter {
        AppLanguage.current.select(es: removalDatesES, en: removalDatesEN, ko: removalDatesKO, zh: removalDatesZH)
    }
}
