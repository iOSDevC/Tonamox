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
    /// Set when the selected size does not fit, or not in the memory free now. It stays selected: turning it off
    /// silently would change what is being measured.
    public let warning: String?

    public typealias FitCheck = (_ bytes: Int, _ reads: ExpertCacheSetting.ReadMode) -> Bool

    /// `fits` tells whether a size and read mode fit the app's memory limit with the model's current context window.
    /// `fitsNow` asks the same of the memory free now; nil while a model is in memory, whose own share counts as used.
    public init(stored: ExpertCacheSetting?, fitsNow: FitCheck? = nil, fits: FitCheck) {
        let current = stored ?? .off
        let reads = current.reads ?? .automatic
        let fitting = ExpertCacheSetting.sizes.filter { fits($0, reads) }
        options = [.off] + ExpertCacheSetting.sizes.filter { fitting.contains($0) || $0 == current.bytes }
            .map { .cache(bytes: $0, reads: reads) }
        selected = current
        memoryNote = current.bytes.map(ExpertCacheText.memoryNote(bytes:))
        warning = current.bytes.flatMap { bytes in
            guard fitting.contains(bytes) else { return ExpertCacheText.doesNotFit }
            return fitsNow?(bytes, reads) == false ? ExpertCacheText.doesNotFitNow : nil
        }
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
        AppLanguage.current.pick(es: "Caché de expertos (experimental)", en: "Expert cache (experimental)",
                                 ko: "전문가 캐시(실험적 기능)", zh: "专家缓存（实验性）")
    }
    public static var readsTitle: String {
        AppLanguage.current.pick(es: "Lectura", en: "Reads", ko: "읽기 방식", zh: "读取方式")
    }
    public static var footer: String {
        AppLanguage.current.pick(
            es: "Guarda en memoria los expertos más usados. Puede acelerar la respuesta, no los mensajes largos. "
                + "Se aplica al recargar el modelo.",
            en: "Keeps the most used experts in memory. It may speed up the reply, not long messages. Applies when "
                + "the model reloads.",
            ko: "가장 많이 사용하는 전문가를 메모리에 보관합니다. 답변 속도는 빨라질 수 있지만 긴 메시지 처리는 빨라지지 않습니다. 모델을 다시 로드할 때 적용됩니다.",
            zh: "将最常用的专家保留在内存中。可能会加快回答速度，但不会加快长消息的处理。重新加载模型时生效。")
    }
    public static var doesNotFit: String {
        AppLanguage.current.pick(es: "No cabe con este contexto. Elige un tamaño menor o desactívala.",
                                 en: "Does not fit with this context. Choose a smaller size or turn it off.",
                                 ko: "이 컨텍스트에서는 메모리에 맞지 않습니다. 더 작은 크기를 선택하거나 끄십시오.", zh: "当前上下文设置下，内存容纳不下此缓存。请选择更小的容量，或将其关闭。")
    }
    /// The size fits the app's memory limit, but the load would refuse it with the memory free now.
    public static var doesNotFitNow: String {
        AppLanguage.current.pick(
            es: "Ahora no hay memoria libre suficiente para este tamaño y el modelo no se cargaría. Elige uno menor "
                + "o desactiva la caché.",
            en: "There is not enough free memory for this size right now, so the model would not load. Choose a "
                + "smaller size or turn the cache off.",
            ko: "지금은 이 크기를 사용하기에 여유 메모리가 부족하여 모델이 로드되지 않습니다. 더 작은 크기를 선택하거나 캐시를 끄십시오.",
            zh: "目前空闲内存不足，无法使用此容量，模型将无法加载。请选择更小的容量，或关闭缓存。")
    }
    public static var engineRefused: String {
        AppLanguage.current.pick(
            es: "El motor no pudo crear la caché. Desactívala o elige otro tamaño.",
            en: "The engine could not create the cache. Turn it off or choose another size.",
            ko: "실행 엔진에서 캐시를 생성할 수 없습니다. 끄거나 다른 크기를 선택하십시오.",
            zh: "运行引擎无法创建缓存。请将其关闭，或选择其他大小。")
    }

    /// "Desactivada" or "2 GiB".
    public static func optionTitle(_ setting: ExpertCacheSetting) -> String {
        setting.bytes.map(size) ?? AppLanguage.current.pick(es: "Desactivada", en: "Off", ko: "끔", zh: "关闭")
    }

    public static func readsOption(_ mode: ExpertCacheSetting.ReadMode) -> String {
        let language = AppLanguage.current
        return switch mode {
        case .automatic: language.pick(es: "Automática", en: "Automatic", ko: "자동", zh: "自动")
        case .mapped: language.pick(es: "Mapeada", en: "Mapped", ko: "매핑", zh: "映射")
        case .direct: language.pick(es: "Directa", en: "Direct", ko: "직접", zh: "直接")
        }
    }

    public static func memoryNote(bytes: Int) -> String {
        let amount = size(bytes)
        return AppLanguage.current.pick(
            es: "Usa \(amount) más de memoria; con poca memoria iOS puede cerrar la app.",
            en: "Uses \(amount) more memory; when memory is low, iOS may close the app.",
            ko: "메모리를 \(amount) 더 사용합니다. 메모리가 부족하면 iOS에서 앱을 종료할 수 있습니다.",
            zh: "多占用\(amount)内存；内存不足时，iOS可能会关闭App。")
    }

    /// "Último uso: 71 % de aciertos, 3,2 GiB cargados, 3,2 GiB con lectura directa".
    public static func lastUse(_ use: ExpertCacheLastUse) -> String {
        let language = AppLanguage.current
        let detail = switch use {
        case .noData: language.pick(es: "sin datos", en: "no data", ko: "데이터 없음", zh: "无数据")
        case .notUsed: language.pick(es: "la caché no se usó", en: "the cache was not used",
                                     ko: "캐시가 사용되지 않음", zh: "未使用缓存")
        case .notUsedInReply:
            language.pick(es: "la caché no se usó en la respuesta", en: "the cache was not used for the reply",
                          ko: "답변에 캐시가 사용되지 않음", zh: "回答时未使用缓存")
        case .used(let hits, let misses, let uploadedBytes, let directReadBytes, let directReadsFailed):
            [hitRate(language.percent(hitPercent(hits: hits, misses: misses))), loaded(size(uploadedBytes)),
             directReads(directReadBytes, failed: directReadsFailed)]
                .compactMap { $0 }.joined(separator: language.clauseComma)
        }
        return language.pick(es: "Último uso: ", en: "Last use: ", ko: "마지막 사용: ", zh: "上次使用：") + detail
    }

    private static func hitRate(_ percent: String) -> String {
        AppLanguage.current.pick(es: "\(percent) de aciertos", en: "\(percent) hits",
                                 ko: "적중률 \(percent)", zh: "命中率\(percent)")
    }

    private static func loaded(_ amount: String) -> String {
        AppLanguage.current.pick(es: "\(amount) cargados", en: "\(amount) loaded",
                                 ko: "\(amount) 로드됨", zh: "已加载\(amount)")
    }

    /// Nil when no direct read happened.
    private static func directReads(_ bytes: Int?, failed: Bool) -> String? {
        let language = AppLanguage.current
        if failed {
            return language.pick(es: "la lectura directa falló", en: "direct reads failed",
                                 ko: "직접 읽기 실패", zh: "直接读取失败")
        }
        guard let bytes, bytes > 0 else { return nil }
        let amount = size(bytes)
        return language.pick(es: "\(amount) con lectura directa", en: "\(amount) with direct reads",
                             ko: "직접 읽기 \(amount)", zh: "直接读取\(amount)")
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
