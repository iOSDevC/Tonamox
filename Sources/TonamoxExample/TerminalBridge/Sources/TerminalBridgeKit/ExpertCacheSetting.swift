import Foundation

/// llama.cpp's experimental expert cache for one local mixture of experts: off, or a size and a read mode.
public enum ExpertCacheSetting: Hashable, Sendable {
    case off
    case cache(bytes: Int, reads: ReadMode)

    /// How experts missing from the cache are read. The raw values are TonamoxCore's `ExpertCacheOptions.ReadMode`.
    public enum ReadMode: String, CaseIterable, Hashable, Sendable {
        case automatic, mapped, direct
    }

    /// The sizes offered, smallest first: 2, 3 and 4 GiB.
    public static let sizes = [2 << 30, 3 << 30, 4 << 30]

    /// Nil when off.
    public var bytes: Int? {
        if case .cache(let bytes, _) = self { return bytes }
        return nil
    }

    /// Nil when off.
    public var reads: ReadMode? {
        if case .cache(_, let reads) = self { return reads }
        return nil
    }

    /// The same size with another read mode; off stays off.
    public func reading(_ mode: ReadMode) -> ExpertCacheSetting {
        bytes.map { .cache(bytes: $0, reads: mode) } ?? .off
    }

    /// `"off"`, or the size in bytes and the read mode: `"2147483648:direct"`.
    public var rawValue: String {
        switch self {
        case .off: Self.offRaw
        case .cache(let bytes, let reads): "\(bytes):" + reads.rawValue
        }
    }

    /// Only off and the listed sizes and read modes decode.
    public init?(rawValue: String) {
        if rawValue == Self.offRaw {
            self = .off
            return
        }
        let parts = rawValue.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let bytes = Int(parts[0]), Self.sizes.contains(bytes),
              let reads = ReadMode(rawValue: String(parts[1])) else { return nil }
        self = .cache(bytes: bytes, reads: reads)
    }

    private static let offRaw = "off"
}

/// What the expert cache control shows for one model.
public struct ExpertCacheSummary: Equatable, Sendable {
    /// Off, the sizes that fit, and the selected one even when it does not; all in the selected read mode.
    public let options: [ExpertCacheSetting]
    public let selected: ExpertCacheSetting
    /// Nil when off.
    public let memoryNote: String?
    /// Set when the selected size does not fit. It stays selected: turning it off silently would change what is
    /// being measured.
    public let warning: String?

    /// `fits` tells whether a size and read mode fit with the model's current context window.
    public init(stored: ExpertCacheSetting?, fits: (_ bytes: Int, _ reads: ExpertCacheSetting.ReadMode) -> Bool) {
        let current = stored ?? .off
        let reads = current.reads ?? .automatic
        let fitting = ExpertCacheSetting.sizes.filter { fits($0, reads) }
        options = [.off] + ExpertCacheSetting.sizes.filter { fitting.contains($0) || $0 == current.bytes }
            .map { .cache(bytes: $0, reads: reads) }
        selected = current
        memoryNote = current.bytes.map(ExpertCacheText.memoryNote(bytes:))
        warning = current.bytes.flatMap { fitting.contains($0) ? nil : ExpertCacheText.doesNotFit }
    }
}

/// What the engine said about the cache when the model was last unloaded, as plain values: the Kit does not import
/// TonamoxCore.
public enum ExpertCacheLastUse: Equatable, Sendable {
    /// Not unloaded yet, the app ended first, or the engine's text was not understood.
    case noData
    case notUsed
    /// Looked up only by the message's tokens, never while replying.
    case notUsedInReply
    /// `hits`, `misses` and `uploadedBytes` count the reply only.
    case used(hits: Int, misses: Int, uploadedBytes: Int, directReadBytes: Int?, directReadsFailed: Bool)
}

/// Copy for the expert cache control and its load errors.
public enum ExpertCacheText {
    public static var title: String {
        AppLanguage.current.pick(es: "Caché de expertos (experimental)", en: "Expert cache (experimental)")
    }
    public static var readsTitle: String { AppLanguage.current.pick(es: "Lectura", en: "Reads") }
    public static var footer: String {
        AppLanguage.current.pick(
            es: "Guarda en memoria los expertos más usados. Puede acelerar la respuesta, no los mensajes largos. "
                + "Se aplica al recargar el modelo.",
            en: "Keeps the most used experts in memory. It may speed up the reply, not long messages. Applies when "
                + "the model reloads.")
    }
    public static var doesNotFit: String {
        AppLanguage.current.pick(es: "No cabe con este contexto. Elige un tamaño menor o desactívala.",
                                 en: "Does not fit with this context. Choose a smaller size or turn it off.")
    }
    public static var engineRefused: String {
        AppLanguage.current.pick(
            es: "El motor no pudo crear la caché. Desactívala o elige otro tamaño.",
            en: "The engine could not create the cache. Turn it off or choose another size.")
    }

    /// "Desactivada" or "2 GiB".
    public static func optionTitle(_ setting: ExpertCacheSetting) -> String {
        setting.bytes.map(size) ?? AppLanguage.current.pick(es: "Desactivada", en: "Off")
    }

    public static func readsOption(_ mode: ExpertCacheSetting.ReadMode) -> String {
        let language = AppLanguage.current
        return switch mode {
        case .automatic: language.pick(es: "Automática", en: "Automatic")
        case .mapped: language.pick(es: "Mapeada", en: "Mapped")
        case .direct: language.pick(es: "Directa", en: "Direct")
        }
    }

    public static func memoryNote(bytes: Int) -> String {
        let amount = size(bytes)
        return AppLanguage.current.pick(
            es: "Usa \(amount) más de memoria; con poca memoria iOS puede cerrar la app.",
            en: "Uses \(amount) more memory; when memory is low, iOS may close the app.")
    }

    /// "Último uso: 71 % de aciertos, 3,2 GiB cargados, 3,2 GiB con lectura directa".
    public static func lastUse(_ use: ExpertCacheLastUse) -> String {
        let language = AppLanguage.current
        let detail = switch use {
        case .noData: language.pick(es: "sin datos", en: "no data")
        case .notUsed: language.pick(es: "la caché no se usó", en: "the cache was not used")
        case .notUsedInReply:
            language.pick(es: "la caché no se usó en la respuesta", en: "the cache was not used for the reply")
        case .used(let hits, let misses, let uploadedBytes, let directReadBytes, let directReadsFailed):
            [language.percent(hitPercent(hits: hits, misses: misses)) + language.pick(es: " de aciertos", en: " hits"),
             size(uploadedBytes) + language.pick(es: " cargados", en: " loaded"),
             directReads(directReadBytes, failed: directReadsFailed)].compactMap { $0 }.joined(separator: ", ")
        }
        return language.pick(es: "Último uso: ", en: "Last use: ") + detail
    }

    /// Nil when no direct read happened.
    private static func directReads(_ bytes: Int?, failed: Bool) -> String? {
        let language = AppLanguage.current
        if failed { return language.pick(es: "la lectura directa falló", en: "direct reads failed") }
        guard let bytes, bytes > 0 else { return nil }
        return size(bytes) + language.pick(es: " con lectura directa", en: " with direct reads")
    }

    private static func hitPercent(hits: Int, misses: Int) -> Int {
        let lookups = Double(hits) + Double(misses)
        return lookups > 0 ? Int((Double(hits) / lookups * 100).rounded()) : 0
    }

    /// "2 GiB", "3,2 GiB" or, under one, "512 MiB". Binary, unlike the decimal gigabytes of files and RAM: the sizes
    /// offered are exact powers.
    static func size(_ bytes: Int) -> String {
        let gibibyte = 1 << 30
        if bytes < gibibyte { return "\(bytes >> 20) MiB" }
        if bytes.isMultiple(of: gibibyte) { return "\(bytes / gibibyte) GiB" }
        return ProbePerfText.oneDecimal(Double(bytes) / Double(gibibyte)) + " GiB"
    }
}

/// The chosen expert cache per local model, keyed like ``ContextWindowPreferences``.
public struct ExpertCachePreferences {
    public static let defaultsKey = "terminal.expertCache.v1"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func setting(for modelID: String) -> ExpertCacheSetting? {
        stored()[modelID].flatMap(ExpertCacheSetting.init(rawValue:))
    }

    /// Off removes the entry.
    public func set(_ setting: ExpertCacheSetting, for modelID: String) {
        var values = stored()
        values[modelID] = setting == .off ? nil : setting.rawValue
        defaults.set(values, forKey: Self.defaultsKey)
    }

    private func stored() -> [String: String] {
        defaults.dictionary(forKey: Self.defaultsKey) as? [String: String] ?? [:]
    }
}
