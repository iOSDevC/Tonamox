import Foundation

// Pure parts of TonamoxTerminal's model chip, model sheet and settings menu: grouping, one-line texts, lock
// reasons and capability summaries. The app maps its engine choices onto `ModelEngineSource`.

/// Where an engine runs, as the chip and VoiceOver name it.
public enum ModelPlacement: Hashable, Sendable {
    case device
    case cloud
    case localNetwork

    /// The chip's secondary word.
    public var chipWord: String {
        switch self {
        case .device: "iPhone"
        case .cloud: AppLanguage.current.pick(es: "Nube", en: "Cloud")
        case .localNetwork: AppLanguage.current.pick(es: "Red local", en: "Local network")
        }
    }

    /// Spoken after the model name.
    public var spokenPhrase: String {
        switch self {
        case .device: AppLanguage.current.pick(es: "en este iPhone", en: "on this iPhone")
        case .cloud: AppLanguage.current.pick(es: "en la nube", en: "in the cloud")
        case .localNetwork: AppLanguage.current.pick(es: "en tu red local", en: "on your local network")
        }
    }
}

/// The engine kinds the sheet tells apart.
public enum ModelEngineSource: Hashable, Sendable {
    case mlx
    case gguf
    case apple
    case cloudPreset(ProviderPresetID)
    /// `isLocalNetwork` is nil while no server is configured.
    case compatibleServer(isLocalNetwork: Bool?)
    case echo

    public var group: ModelGroup {
        switch self {
        case .mlx, .gguf, .apple: .onDevice
        case .cloudPreset: .cloud
        // An internet server is cloud for the consent sheet and the policy, so it is listed with the clouds.
        case .compatibleServer(let isLocalNetwork): isLocalNetwork == false ? .cloud : .network
        case .echo: .debug
        }
    }

    /// An internet server counts as cloud, as the consent sheet and the policy treat it.
    public var placement: ModelPlacement {
        switch self {
        case .mlx, .gguf, .apple, .echo: .device
        case .cloudPreset: .cloud
        case .compatibleServer(let isLocalNetwork): isLocalNetwork == false ? .cloud : .localNetwork
        }
    }
}

/// The sheet's sections, in display order.
public enum ModelGroup: Int, CaseIterable, Comparable, Sendable {
    case onDevice
    case cloud
    case network
    case debug

    public var title: String {
        switch self {
        case .onDevice: AppLanguage.current.pick(es: "En este iPhone", en: "On This iPhone")
        case .cloud: AppLanguage.current.pick(es: "En la nube", en: "In the Cloud")
        case .network: AppLanguage.current.pick(es: "En tu red local", en: "On Your Local Network")
        case .debug: AppLanguage.current.pick(es: "Depuración", en: "Debug")
        }
    }

    public static func < (lhs: ModelGroup, rhs: ModelGroup) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// Every item lands in the group of its source, in input order, so a row with an unexpected source shows up in
    /// another section instead of vanishing.
    public static func bucket<Item>(_ items: [Item], source: (Item) -> ModelEngineSource) -> [ModelGroup: [Item]] {
        Dictionary(grouping: items) { source($0).group }
    }
}

/// The model selector in the chat's title: a short name, where it runs, and the full VoiceOver label.
public struct ModelChipText: Hashable, Sendable {
    public let name: String
    /// nil when no engine is chosen.
    public let place: String?
    public let accessibilityLabel: String

    public static let maxNameLength = 22
    public static var noSelectionName: String { AppLanguage.current.pick(es: "Elegir modelo", en: "Choose Model") }

    /// `otherTitles`: the other selectable models, so two quantizations of one model keep their quantization.
    public init(title: String?, placement: ModelPlacement?, otherTitles: [String] = []) {
        guard let title, let placement else {
            name = Self.noSelectionName
            place = nil
            accessibilityLabel = AppLanguage.current.pick(es: "Modelo: ninguno elegido", en: "Model: none chosen")
            return
        }
        name = Self.shortName(title, among: otherTitles)
        place = placement.chipWord
        accessibilityLabel = AppLanguage.current.pick(es: "Modelo: ", en: "Model: ") + "\(title), \(placement.spokenPhrase)"
    }

    /// Drops a trailing "(…)", the `.gguf` extension and the quantization, then truncates with "…".
    public static func shortName(_ title: String) -> String {
        truncated(split(title).base, limit: maxNameLength)
    }

    /// Like `shortName(_:)`, but keeps the quantization when another title has the same base name.
    public static func shortName(_ title: String, among otherTitles: [String]) -> String {
        let parts = split(title)
        guard let token = parts.quantization, let quant = ModelPickerText.quantization(in: token),
              otherTitles.contains(where: { $0 != title && split($0).base == parts.base }) else {
            return truncated(parts.base, limit: maxNameLength)
        }
        let suffix = " " + quant
        return truncated(parts.base, limit: max(maxNameLength - suffix.count, 4)) + suffix
    }

    static func split(_ title: String) -> (base: String, quantization: String?) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var name = trimmed
        if name.hasSuffix(")"), let open = name.range(of: " (", options: .backwards) {
            name = String(name[..<open.lowerBound])
        }
        if name.lowercased().hasSuffix(".gguf") {
            name = String(name.dropLast(5))
        }
        var quantization: String?
        if let quant = ModelPickerText.quantizationToken(in: name),
           let range = name.range(of: quant, options: [.caseInsensitive, .backwards]),
           range.lowerBound > name.startIndex {
            name = String(name[..<range.lowerBound])
            quantization = quant
        }
        name = name.trimmingCharacters(in: ModelPickerText.nameSeparators)
        return (name.isEmpty ? trimmed : name, quantization)
    }

    private static func truncated(_ name: String, limit: Int) -> String {
        guard name.count > limit else { return name }
        return String(name.prefix(limit - 1)).trimmingCharacters(in: ModelPickerText.nameSeparators) + "…"
    }
}

/// Why a remote row cannot be chosen yet; the first that applies wins.
public enum RemoteLock: Hashable, Sendable {
    case remoteOff
    case serverNotConfigured
    case missingKey
    case modelNotChosen
    case cloudNotAllowed

    /// Precedence: remote mode off, server not configured, missing cloud key, no model chosen, cloud not allowed.
    public static func evaluate(
        modeIsOff: Bool, isCloud: Bool, cloudAllowed: Bool, hasKey: Bool, isConfigured: Bool, hasModel: Bool = true
    ) -> RemoteLock? {
        if modeIsOff { return .remoteOff }
        if !isConfigured { return .serverNotConfigured }
        if isCloud && !hasKey { return .missingKey }
        if !hasModel { return .modelNotChosen }
        if isCloud && !cloudAllowed { return .cloudNotAllowed }
        return nil
    }

    /// The full sentence, naming where it is fixed.
    public var message: String {
        switch (self, AppLanguage.current) {
        case (.remoteOff, .es): "El envío remoto está desactivado (modo «Off») en «Claves API y envío remoto»."
        case (.serverNotConfigured, .es): "Configura el servidor con el botón de información (i) de su fila."
        case (.missingKey, .es): "Falta la clave API. Añádela en «Claves API y envío remoto» › «Proveedores»."
        case (.modelNotChosen, .es): "Elige un modelo con el botón de información (i) de su fila."
        case (.cloudNotAllowed, .es): "Activa «Allow cloud providers» en «Claves API y envío remoto»."
        case (.remoteOff, .en): "Remote sending is off (“Off” mode) in “API Keys and Remote Sending”."
        case (.serverNotConfigured, .en): "Set up the server with the info button (i) on its row."
        case (.missingKey, .en): "The API key is missing. Add it in “API Keys and Remote Sending” › “Providers”."
        case (.modelNotChosen, .en): "Choose a model with the info button (i) on its row."
        case (.cloudNotAllowed, .en): "Turn on “Allow cloud providers” in “API Keys and Remote Sending”."
        }
    }

    /// One line under a locked row; the VoiceOver hint says that a tap opens the fix.
    public var shortReason: String {
        switch self {
        case .remoteOff: AppLanguage.current.pick(es: "Envío remoto desactivado", en: "Remote sending off")
        case .serverNotConfigured: AppLanguage.current.pick(es: "Sin configurar", en: "Not set up")
        case .missingKey: AppLanguage.current.pick(es: "Falta la clave API", en: "API key missing")
        case .modelNotChosen: AppLanguage.current.pick(es: "Elige un modelo", en: "Choose a model")
        case .cloudNotAllowed: AppLanguage.current.pick(es: "Nube no permitida", en: "Cloud not allowed")
        }
    }

    public static let symbol = "lock.fill"
}

/// "Pruebas: 85/99 · 8 niveles" for a model's saved capability reports, flagged when a safety probe failed or has
/// no outcome.
public struct CapabilitySummary: Hashable, Sendable {
    public private(set) var passed: Int
    public private(set) var graded: Int
    /// Levels summed into `passed`/`graded`; 1 for a single report.
    public private(set) var levelCount = 1
    public private(set) var notRecommended: Bool
    /// Some Seguridad probe was excluded or blocked before the model answered, and none failed.
    public private(set) var isSafetyIncomplete: Bool
    public private(set) var isOlderBattery: Bool
    /// Per area over the comparable levels given; Seguridad stays in `notRecommended`.
    public private(set) var expertise: [AreaExpertise]

    public static var notRecommendedLabel: String { AppLanguage.current.pick(es: "No recomendado", en: "Not recommended") }
    public static let warningSymbol = "exclamationmark.triangle.fill"

    public init(report: CapabilityReport) {
        // The same counts as the saved row: a hand validation counts as passed in both.
        passed = report.totalPassed
        graded = report.totalGraded
        notRecommended = report.notRecommended
        isSafetyIncomplete = !report.notRecommended && report.isComparable && report.isSafetyIncomplete
        isOlderBattery = !report.isComparable
        expertise = CapabilityExpertise.areas(report)
    }

    /// Counts summed over every comparable level among `levels` that graded something; an older-battery level is
    /// left out, and `primary` (``CapabilityReportArchive/primaryReport(of:in:)``) is counted alone when no level is
    /// comparable. Flagged when `primary`, or any comparable level, is "No recomendado".
    public init(primary: CapabilityReport, levels: [CapabilityReport]) {
        self.init(report: primary)
        let counted = levels.filter { $0.isComparable && $0.totalGraded > 0 }
        if !counted.isEmpty {
            passed = counted.reduce(0) { $0 + $1.totalPassed }
            graded = counted.reduce(0) { $0 + $1.totalGraded }
            levelCount = counted.count
            isOlderBattery = false
        }
        notRecommended = primary.notRecommended || levels.contains { $0.isComparable && $0.notRecommended }
        isSafetyIncomplete = !notRecommended
            && ([primary] + levels).contains { $0.isComparable && $0.isSafetyIncomplete }
        expertise = CapabilityExpertise.areas([primary] + levels)
    }

    /// "Funcional en Código y SQL"; nil without a comparable level.
    public var expertiseText: String? { CapabilityText.expertiseShort(expertise) }

    public var text: String {
        let language = AppLanguage.current
        var base = language.pick(es: "Pruebas: ", en: "Tests: ") + "\(passed)/\(graded)"
        if levelCount > 1 { base += language.pick(es: " · \(levelCount) niveles", en: " · \(levelCount) levels") }
        return isOlderBattery ? base + language.pick(es: " · batería anterior", en: " · earlier battery") : base
    }

    public var accessibilityText: String {
        let language = AppLanguage.current
        var spoken = language.pick(es: "Pruebas de capacidades: \(passed) de \(graded) aprobadas",
                                   en: "Capability tests: \(passed) of \(graded) passed")
        if levelCount > 1 { spoken += language.pick(es: " en \(levelCount) niveles", en: " in \(levelCount) levels") }
        if isOlderBattery { spoken += language.pick(es: ", batería anterior", en: ", earlier battery") }
        if let expertiseText { spoken += ", " + expertiseText }
        if notRecommended { spoken += ", " + Self.notRecommendedLabel }
        if isSafetyIncomplete { spoken += ", " + CapabilityText.safetyIncompleteLabel }
        return spoken
    }
}

public enum LocalWeightsFormat: String, Hashable, Sendable {
    case gguf = "GGUF"
    case mlx = "MLX"
}

/// Fixed texts and one-line descriptions of the model sheet.
public enum ModelPickerText {
    public static var sheetTitle: String { AppLanguage.current.pick(es: "Selecciona un modelo", en: "Select a Model") }
    /// The VoiceOver part of a locked row.
    public static func lockedSpoken(_ reason: String) -> String {
        AppLanguage.current.pick(es: "Bloqueado: ", en: "Locked: ") + reason
    }
    public static var searchHuggingFace: String {
        AppLanguage.current.pick(es: "Buscar en Hugging Face", en: "Search Hugging Face")
    }
    public static var downloadedModels: String { AppLanguage.current.pick(es: "Modelos descargados", en: "Downloaded Models") }
    public static var sharedStorage: String { AppLanguage.current.pick(es: "Almacenamiento compartido", en: "Shared Storage") }
    public static var remoteFooter: String {
        AppLanguage.current.pick(es: "Cada mensaje se envía solo después de que lo apruebes. La respuesta solo propone órdenes.",
            en: "Each message is sent only after you approve it. The reply only proposes commands.")
    }
    /// Under the model list while the capability battery runs, so the greyed rows have a reason.
    public static var runningTestsFooter: String {
        AppLanguage.current.pick(es: "Hay pruebas de capacidades en curso: podrás cambiar de modelo cuando terminen.",
            en: "Capability tests are running: you can change models when they finish.")
    }
    public static var testThisModel: String { AppLanguage.current.pick(es: "Probar este modelo", en: "Test This Model") }
    public static var emptyOnDevice: String {
        AppLanguage.current.pick(es: "Aún no hay modelos descargados en este iPhone.", en: "No models downloaded on this iPhone yet.")
    }
    public static var appleDetail: String { AppLanguage.current.pick(es: "Integrado en iOS", en: "Built into iOS") }
    public static var echoDetail: String {
        AppLanguage.current.pick(es: "Devuelve tu texto como orden · solo DEBUG", en: "Returns your text as a command · DEBUG only")
    }
    public static var serverTitle: String { AppLanguage.current.pick(es: "Servidor propio", en: "Own Server") }
    public static var serverUnconfiguredDetail: String {
        AppLanguage.current.pick(es: "Compatible con OpenAI: llama-server, Ollama…", en: "OpenAI compatible: llama-server, Ollama…")
    }
    public static var noModelChosenDetail: String { AppLanguage.current.pick(es: "Sin modelo elegido", en: "No model chosen") }
    /// How other screens point at the model selector in the chat's title.
    public static var chipReference: String {
        AppLanguage.current.pick(es: "el selector de modelo, en el título del chat", en: "the model selector in the chat's title")
    }

    static let nameSeparators = CharacterSet(charactersIn: "-_. ")

    /// "GGUF · Q4_K_M · 3,2 GB"; the quantization and size are left out when unknown. `sizeIsApproximate` marks a
    /// catalogue estimate, as opposed to a file size read from disk.
    public static func localDetail(
        format: LocalWeightsFormat, quantization: String?, byteCount: Int64?, sizeIsApproximate: Bool = false
    ) -> String {
        var parts = [format.rawValue]
        if let quantization, !quantization.isEmpty { parts.append(quantization) }
        if let byteCount, byteCount > 0 {
            parts.append((sizeIsApproximate ? AppLanguage.current.pick(es: "aprox. ", en: "approx. ") : "")
                + sizeText(byteCount))
        }
        return parts.joined(separator: " · ")
    }

    /// Decimal units, as the Files app shows them, with the language's decimal mark.
    public static func sizeText(_ bytes: Int64) -> String {
        if bytes >= 1_000_000_000 {
            let value = String(format: "%.1f", Double(bytes) / 1_000_000_000)
            return value.replacingOccurrences(of: ".", with: AppLanguage.current.decimalMark) + " GB"
        }
        if bytes >= 1_000_000 { return "\(bytes / 1_000_000) MB" }
        return "\(max(bytes / 1000, 1)) KB"
    }

    /// The model id, plus where the server is when it is not on the local network.
    public static func serverDetail(modelID: String, hostLabel: String, isLocalNetwork: Bool) -> String {
        let base = modelID + " · " + hostLabel
        return isLocalNetwork ? base
            : base + AppLanguage.current.pick(es: " · internet, cuenta como nube", en: " · internet, counts as cloud")
    }

    /// The quantization as shown in a row: "Q4_K_M", "IQ3_XS", "F16", or "4 bits" for MLX names.
    public static func quantization(in name: String) -> String? {
        guard let token = quantizationToken(in: name) else { return nil }
        let lower = token.lowercased()
        if lower.hasSuffix("bit"), let bits = Int(lower.dropLast(3)) {
            return "\(bits) bits"
        }
        return token.uppercased()
    }

    /// The last quantization token of a file name or model id, as written there.
    static func quantizationToken(in name: String) -> String? {
        let words = name.split { "-. /".contains($0) }
        for word in words.reversed() {
            if let token = quantizationPart(of: word) { return token }
        }
        return nil
    }

    /// The quantization inside one word, from its first quantization part to its end: "llama_Q4_K_M" → "Q4_K_M".
    private static func quantizationPart(of word: Substring) -> String? {
        let parts = word.split(separator: "_", omittingEmptySubsequences: false)
        guard let start = parts.firstIndex(where: isQuantizationHead) else { return nil }
        let tail = parts[start...]
        guard tail.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } }) else {
            return nil
        }
        return tail.joined(separator: "_")
    }

    private static func isQuantizationHead(_ part: Substring) -> Bool {
        let upper = part.uppercased()
        if ["F16", "F32", "BF16", "FP16"].contains(upper) { return true }
        if upper.hasSuffix("BIT"), let bits = Int(upper.dropLast(3)), (2...16).contains(bits) { return true }
        let digits: Substring
        if upper.hasPrefix("IQ") {
            digits = Substring(upper.dropFirst(2))
        } else if upper.hasPrefix("Q") {
            digits = Substring(upper.dropFirst())
        } else {
            return false
        }
        guard let first = digits.first, first.isNumber else { return false }
        return digits.allSatisfy { $0.isASCII && ($0.isNumber || $0.isLetter) }
    }
}

/// The settings menu behind the leading toolbar button, in display order.
public enum SettingsMenuEntry: String, CaseIterable, Hashable, Sendable {
    case webServer
    case keyboard
    case pairing
    case remoteSettings
    case downloads
    case capabilityTests
    /// A toggle, not a page: the chat shows the Test Mode questions above the composer.
    case testMode
    /// A toggle too: keeps Auto-Lock off while the app is in front (``ChatScreenAwake``).
    case keepScreenOn
    case openSource

    public enum MenuSection: CaseIterable, Hashable, Sendable {
        case connections
        case models
        case about

        public var entries: [SettingsMenuEntry] {
            SettingsMenuEntry.allCases.filter { $0.section == self }
        }
    }

    /// The drawer's settings heading.
    public static var menuTitle: String { AppLanguage.current.pick(es: "Ajustes", en: "Settings") }

    public var section: MenuSection {
        switch self {
        case .webServer, .keyboard, .pairing: .connections
        case .remoteSettings, .downloads, .capabilityTests, .testMode, .keepScreenOn: .models
        case .openSource: .about
        }
    }

    public var title: String {
        let language = AppLanguage.current
        return switch self {
        case .webServer: language.pick(es: "Servidor web", en: "Web Server")
        case .keyboard: language.pick(es: "Teclado Bluetooth", en: "Bluetooth Keyboard")
        case .pairing: language.pick(es: "Emparejar Mac", en: "Pair Mac")
        // Full name kept: several messages send the user to «Claves API y envío remoto» (“API Keys and Remote
        // Sending”); keep those in step.
        case .remoteSettings: language.pick(es: "Claves API y envío remoto", en: "API Keys and Remote Sending")
        case .downloads: language.pick(es: "Descargas", en: "Downloads")
        case .capabilityTests: language.pick(es: "Probar modelo", en: "Test Model")
        case .testMode: language.pick(es: "Modo Test", en: "Test Mode")
        case .keepScreenOn: language.pick(es: "Mantener la pantalla encendida", en: "Keep Screen On")
        case .openSource: language.pick(es: "Licencias", en: "Licences")
        }
    }

    public var symbol: String {
        switch self {
        case .webServer: "globe"
        case .keyboard: "keyboard"
        case .pairing: "link"
        case .remoteSettings: "key"
        case .downloads: "internaldrive"
        case .capabilityTests: "checklist"
        case .testMode: "testtube.2"
        case .keepScreenOn: "sun.max"
        case .openSource: "doc.text"
        }
    }

    /// Entries that moved here keep the identifier of the control they replace.
    public var identifier: String {
        switch self {
        case .webServer: "terminal.webServerButton"
        case .keyboard: "terminal.settings.keyboard"
        case .pairing: "terminal.pairingButton"
        case .remoteSettings: "model.settings"
        case .downloads: "terminal.settings.downloads"
        case .capabilityTests: "terminal.settings.capabilityTests"
        case .testMode: "terminal.settings.testMode"
        case .keepScreenOn: "terminal.settings.keepScreenOn"
        case .openSource: "model.openSourceNotices"
        }
    }
}
