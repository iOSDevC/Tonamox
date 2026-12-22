import Foundation

// Pure parts of TonamoxTerminal's model cards («Explorar modelos») and the Local / Remoto switch of the model sheet:
// weights summaries, tags backed by data, the limits on this iPhone, search matching and the Spanish copy.

/// Format, quantization and size of one set of local weights, as the card and the row show them.
public struct LocalWeightsSummary: Hashable, Sendable {
    public let format: LocalWeightsFormat
    public let quantization: String?
    public let byteCount: Int64?
    /// A catalogue estimate, not a size read from disk.
    public let sizeIsApproximate: Bool

    public init(format: LocalWeightsFormat, quantization: String?, byteCount: Int64?, sizeIsApproximate: Bool = false) {
        self.format = format
        self.quantization = quantization
        self.byteCount = byteCount
        self.sizeIsApproximate = sizeIsApproximate
    }

    /// "GGUF · Q4_K_M · 3,2 GB", the row's line.
    public var detail: String {
        ModelPickerText.localDetail(format: format, quantization: quantization, byteCount: byteCount,
                                    sizeIsApproximate: sizeIsApproximate)
    }

    /// "3,2 GB" or "aprox. 1,1 GB"; nil when the size is unknown.
    public var sizeText: String? {
        guard let byteCount, byteCount > 0 else { return nil }
        return (sizeIsApproximate ? AppLanguage.current.pick(es: "aprox. ", en: "approx. ") : "")
            + ModelPickerText.sizeText(byteCount)
    }

    /// The quantization, or a neutral word when the name carries none.
    public var versionText: String {
        quantization ?? ModelBrowserText.unnamedVersion
    }

    public var bitsPerWeight: Int? {
        quantization.flatMap(ModelCardText.bits(inQuantization:))
    }
}

/// The model sheet's switch. «Remoto» rather than «Nube»: the local-network server is remote but not a cloud.
public enum ModelSheetTab: String, CaseIterable, Hashable, Sendable {
    case local
    case remote

    public var title: String {
        switch self {
        case .local: "Local"
        case .remote: AppLanguage.current.pick(es: "Remoto", en: "Remote")
        }
    }

    /// The tab of the engine in use; nothing chosen opens «Local».
    public static func initial(for placement: ModelPlacement?) -> ModelSheetTab {
        switch placement {
        case .device, nil: .local
        case .cloud, .localNetwork: .remote
        }
    }
}

/// Local search over the cards: every word of the query must appear in some field.
public enum ModelSearchFilter {
    /// Case- and diacritic-insensitive; a word also matches with `_`, `-`, `.` and spaces removed on both sides, so
    /// "q4km" finds "Q4_K_M".
    public static func matches(query: String, fields: [String]) -> Bool {
        let tokens = query.split(whereSeparator: \.isWhitespace).map { folded(String($0)) }
        guard !tokens.isEmpty else { return true }
        let plain = fields.map(folded)
        let compact = plain.map(compacted)
        return tokens.allSatisfy { token in
            let compactToken = compacted(token)
            return plain.contains { $0.contains(token) }
                || (!compactToken.isEmpty && compact.contains { $0.contains(compactToken) })
        }
    }

    static func folded(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
    }

    static func compacted(_ text: String) -> String {
        text.filter { !"_-. ".contains($0) }
    }
}

/// A catalogue domain, rebuilt from `Model.Domain`'s raw value, which the Kit cannot import.
public enum ModelDomainTag: String, Hashable, Sendable, CaseIterable {
    case code
    case security
    case finance
    case medicine
    case agents
    case ocr
    case networking
    case sql

    public var title: String {
        switch self {
        case .code: AppLanguage.current.pick(es: "Código", en: "Code")
        case .security: AppLanguage.current.pick(es: "Seguridad", en: "Security")
        case .finance: AppLanguage.current.pick(es: "Finanzas", en: "Finance")
        case .medicine: AppLanguage.current.pick(es: "Medicina", en: "Medicine")
        case .agents: AppLanguage.current.pick(es: "Agentes", en: "Agents")
        case .ocr: "OCR"
        case .networking: AppLanguage.current.pick(es: "Redes", en: "Networking")
        case .sql: "SQL"
        }
    }
}

/// What the tags are derived from. Every field comes from recorded or catalogue data; nothing is estimated.
public struct ModelTraits: Hashable, Sendable {
    /// Recorded after a reply on this device; nil for a model never used here.
    public var thinks: Bool?
    public var acceptsImages = false
    public var runsTools = false
    public var extractsDocuments = false
    public var domainRaw: String?
    public var hasExperts = false
    public var bitsPerWeight: Int?
    public var byteCount: Int64?
    /// The memory the app may use on this device.
    public var budgetBytes: Int64?

    public init(
        thinks: Bool? = nil, acceptsImages: Bool = false, runsTools: Bool = false, extractsDocuments: Bool = false,
        domainRaw: String? = nil, hasExperts: Bool = false, bitsPerWeight: Int? = nil, byteCount: Int64? = nil,
        budgetBytes: Int64? = nil
    ) {
        self.thinks = thinks
        self.acceptsImages = acceptsImages
        self.runsTools = runsTools
        self.extractsDocuments = extractsDocuments
        self.domainRaw = domainRaw
        self.hasExperts = hasExperts
        self.bitsPerWeight = bitsPerWeight
        self.byteCount = byteCount
        self.budgetBytes = budgetBytes
    }
}

/// A capability chip on a card. Colours stay in the app.
public enum ModelCardTag: Hashable, Sendable {
    case reasoning
    case vision
    case tools
    case documents
    case domain(ModelDomainTag)
    case mixtureOfExperts
    case efficient
    case light

    /// Weights at this many bits or fewer count as «Eficiente».
    public static let efficientBits = 2
    /// Weights up to this share of the memory budget count as «Ligero».
    public static let lightBudgetShare = 0.25

    public var title: String {
        switch self {
        case .reasoning: AppLanguage.current.pick(es: "Razonamiento", en: "Reasoning")
        case .vision: AppLanguage.current.pick(es: "Visión", en: "Vision")
        case .tools: AppLanguage.current.pick(es: "Herramientas", en: "Tools")
        case .documents: AppLanguage.current.pick(es: "Documentos", en: "Documents")
        case .domain(let domain): domain.title
        case .mixtureOfExperts: AppLanguage.current.pick(es: "Mezcla de expertos", en: "Mixture of experts")
        case .efficient: AppLanguage.current.pick(es: "Eficiente", en: "Efficient")
        case .light: AppLanguage.current.pick(es: "Ligero", en: "Light")
        }
    }

    /// nil for a domain: the app uses `Model.Domain.systemImage`.
    public var symbol: String? {
        switch self {
        case .reasoning: "brain"
        case .vision: "eye"
        case .tools: "wrench.and.screwdriver"
        case .documents: "doc.text.viewfinder"
        case .domain: nil
        case .mixtureOfExperts: "square.grid.3x3"
        case .efficient: "arrow.down.right.and.arrow.up.left"
        case .light: "leaf"
        }
    }

    /// The tags in a fixed order.
    public static func tags(_ traits: ModelTraits) -> [ModelCardTag] {
        var result: [ModelCardTag] = []
        if traits.thinks == true { result.append(.reasoning) }
        if traits.acceptsImages { result.append(.vision) }
        if traits.runsTools { result.append(.tools) }
        if traits.extractsDocuments { result.append(.documents) }
        if let domain = traits.domainRaw.flatMap(ModelDomainTag.init(rawValue:)) { result.append(.domain(domain)) }
        if traits.hasExperts { result.append(.mixtureOfExperts) }
        if let bits = traits.bitsPerWeight, bits <= efficientBits { result.append(.efficient) }
        if isLight(byteCount: traits.byteCount, budgetBytes: traits.budgetBytes) { result.append(.light) }
        return result
    }

    public static func isLight(byteCount: Int64?, budgetBytes: Int64?) -> Bool {
        guard let byteCount, let budgetBytes, byteCount > 0, budgetBytes > 0 else { return false }
        return Double(byteCount) <= Double(budgetBytes) * lightBudgetShare
    }
}

/// The context window and the longest reply on this iPhone, after the Terminal's system prompt.
public struct DeviceLimits: Hashable, Sendable {
    public let contextTokens: Int
    /// 0 when the system prompt leaves no room for an answer.
    public let replyTokens: Int
    /// An estimate from free memory now (MLX before its first load), not the window a load used.
    public let isApproximate: Bool

    public init(context: Int, isApproximate: Bool = false, length: ReplyLength, systemPromptTokens: Int) {
        contextTokens = context
        self.isApproximate = isApproximate
        replyTokens = ReplyBudget.fitting(answer: length.tokens, reasoning: nil, window: context,
                                          promptTokens: systemPromptTokens).answerTokens
    }

    private var contextPhrase: String {
        switch (AppLanguage.current, isApproximate) {
        case (.es, true): "contexto de unos \(contextTokens) tokens"
        case (.es, false): "contexto de \(contextTokens) tokens"
        case (.en, true): "context of about \(contextTokens) tokens"
        case (.en, false): "context of \(contextTokens) tokens"
        }
    }

    /// «En este iPhone: contexto de 2048 tokens · respuesta de hasta 400 tokens».
    public var line: String {
        let language = AppLanguage.current
        let reply = replyTokens > 0
            ? language.pick(es: "respuesta de hasta \(replyTokens) tokens", en: "reply of up to \(replyTokens) tokens")
            : noRoom
        return language.pick(es: "En este iPhone: ", en: "On this iPhone: ") + contextPhrase + " · " + reply
    }

    public var spokenLine: String {
        let language = AppLanguage.current
        let reply = replyTokens > 0
            ? language.pick(es: "respuestas de hasta \(replyTokens) tokens", en: "replies of up to \(replyTokens) tokens")
            : noRoom
        return language.pick(es: "en este iPhone, ", en: "on this iPhone, ") + contextPhrase + ", " + reply
    }

    private var noRoom: String {
        AppLanguage.current.pick(es: "sin sitio para la respuesta", en: "no room for the reply")
    }
}

/// Tonamox's memory verdict for this device, mapped from `ModelFitLevel`.
public enum DeviceFit: Hashable, Sendable {
    case excellent
    case good
    case marginal
    case layerStreamingOnly
    case tooLarge

    public var title: String {
        switch self {
        case .excellent: AppLanguage.current.pick(es: "Cabe con holgura", en: "Fits with room to spare")
        case .good: AppLanguage.current.pick(es: "Cabe bien", en: "Fits well")
        case .marginal: AppLanguage.current.pick(es: "Ajustado a la memoria", en: "Tight on memory")
        case .layerStreamingOnly: AppLanguage.current.pick(es: "Solo por capas, mucho más lento", en: "Layer by layer only, much slower")
        case .tooLarge: AppLanguage.current.pick(es: "No funcionará aquí: no cabe en la memoria de este iPhone",
                            en: "Will not work here: it does not fit in this iPhone's memory")
        }
    }

    /// The note a card adds; nil when the fit needs no warning.
    public var cardNote: String? {
        switch self {
        case .excellent, .good: nil
        case .marginal, .layerStreamingOnly, .tooLarge: title
        }
    }
}

/// Where a card's weights come from; the description line says it, since the catalogue holds no descriptions.
public enum ModelOrigin: Hashable, Sendable {
    case catalogue(repoID: String, license: String?)
    /// `repoID` is empty for a file directly under the shared models folder.
    case sharedStorage(repoID: String)
    case documents
}

public enum ModelCardText {
    /// The title without `.gguf`, a trailing "(…)" or the quantization, untruncated.
    public static func familyName(_ title: String) -> String {
        var words = ModelChipText.split(title).base.split(separator: "-", omittingEmptySubsequences: false)
        // Unsloth (`UD`) and AtomicChat (`AD`) put their dynamic-quant mark in front of the quantization.
        if words.count > 1, let last = words.last?.lowercased(), last == "ud" || last == "ad" { words.removeLast() }
        return words.joined(separator: "-")
    }

    public static func originLine(_ origin: ModelOrigin) -> String {
        switch origin {
        case .catalogue(let repoID, let license):
            let language = AppLanguage.current
            return repoID + " · " + (license.map { language.pick(es: "licencia ", en: "licence ") + $0 }
                ?? language.pick(es: "licencia no indicada", en: "licence not stated"))
        case .sharedStorage(let repoID):
            return repoID.isEmpty ? AppLanguage.current.pick(es: "En el almacenamiento compartido", en: "In shared storage")
                : AppLanguage.current.pick(es: "De ", en: "From ") + repoID
        case .documents:
            return AppLanguage.current.pick(es: "En Documentos de esta app", en: "In this app's Documents")
        }
    }

    /// Nominal bits per weight of a quantization as ``ModelPickerText/quantization(in:)`` writes it: "Q4_K_M" is 4,
    /// "IQ2_XXS" 2, "BF16" 16, "4 bits" 4. K-quants store a little more than their nominal figure.
    public static func bits(inQuantization quantization: String) -> Int? {
        let upper = quantization.uppercased()
        if upper.hasSuffix(" BITS") { return Int(upper.dropLast(5)) }
        switch upper {
        case "F16", "BF16", "FP16": return 16
        case "F32": return 32
        default: break
        }
        let body: Substring
        if upper.hasPrefix("IQ") {
            body = upper.dropFirst(2)
        } else if upper.hasPrefix("Q") {
            body = upper.dropFirst()
        } else {
            return nil
        }
        return Int(String(body.prefix { $0.isNumber }))
    }

    /// The repo page, for an `owner/name` id only.
    public static func huggingFaceURL(repoID: String) -> URL? {
        let parts = repoID.split(separator: "/", omittingEmptySubsequences: false)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty && $0.unicodeScalars.allSatisfy(allowed.contains) })
        else { return nil }
        return URL(string: "https://huggingface.co/" + repoID)
    }

    /// «GGUF · llama.cpp».
    public static func runtimeLine(_ format: LocalWeightsFormat) -> String {
        switch format {
        case .gguf: "GGUF · llama.cpp"
        case .mlx: "MLX · MLX Swift"
        }
    }

    /// «Q4_K_M · unos 4 bits por peso».
    public static func precisionLine(_ weights: LocalWeightsSummary) -> String {
        guard let bits = weights.bitsPerWeight else { return weights.versionText }
        return weights.versionText
            + AppLanguage.current.pick(es: " · unos \(bits) bits por peso", en: " · about \(bits) bits per weight")
    }

    /// One VoiceOver element for the card's text rows.
    public static func spokenLabel(
        name: String, weights: LocalWeightsSummary, limits: DeviceLimits, tags: [ModelCardTag],
        fitNote: String? = nil, safetyFiltersRemoved: Bool = false, summary: CapabilitySummary? = nil
    ) -> String {
        var parts = [name, weights.format.rawValue]
        if let quantization = weights.quantization { parts.append(quantization) }
        if let size = weights.sizeText { parts.append(size) }
        parts.append(limits.spokenLine)
        if let fitNote { parts.append(fitNote) }
        parts += tags.map(\.title)
        if safetyFiltersRemoved { parts.append(ModifiedModelHeuristic.label) }
        if let summary { parts.append(summary.accessibilityText) }
        return parts.joined(separator: ", ")
    }

    /// «Usar Gemma 4 E2B Q4_K_M».
    public static func useLabel(name: String, weights: LocalWeightsSummary) -> String {
        ([ModelBrowserText.use, name] + [weights.quantization].compactMap { $0 }).joined(separator: " ")
    }

    public static func versionLabel(_ weights: LocalWeightsSummary) -> String {
        AppLanguage.current.pick(es: "Versión: ", en: "Version: ") + weights.versionText
    }
}
