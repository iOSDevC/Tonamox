import Foundation

/// What the app was doing with the model when it left the screen.
public enum BackgroundReleaseActivity: String, Codable, Hashable, Sendable {
    case idle, reply, load
}

public enum BackgroundReleaseOutcome: String, Codable, Hashable, Sendable {
    case released, timedOut, cancelled
}

/// The models' state as the app leaves the screen, read before anything there cancels a load or a reply.
public struct BackgroundReleaseContext: Hashable, Sendable {
    public let hasLoadedModel: Bool
    public let isLoading: Bool
    public let isReplying: Bool

    public init(hasLoadedModel: Bool, isLoading: Bool, isReplying: Bool) {
        self.hasLoadedModel = hasLoadedModel
        self.isLoading = isLoading
        self.isReplying = isReplying
    }

    /// Nil when there is nothing to free: ordinary app switches would push out the releases that matter.
    public var loggedActivity: BackgroundReleaseActivity? {
        if isLoading { return .load }
        guard hasLoadedModel else { return nil }
        return isReplying ? .reply : .idle
    }
}

/// One release of the models on leaving the app, saved before it starts.
public struct BackgroundRelease: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    /// The launch that started it; nil for the record kept before launches were told apart.
    public let launchID: UUID?
    public let startedAt: Date
    /// Nil when not recorded.
    public let activity: BackgroundReleaseActivity?
    public let availableBeforeBytes: Int?
    /// Nil until the release ends.
    public private(set) var outcome: BackgroundReleaseOutcome?
    public private(set) var milliseconds: Int?
    public private(set) var availableAfterBytes: Int?

    public init(id: UUID = UUID(), launchID: UUID?, startedAt: Date, activity: BackgroundReleaseActivity?,
                availableBeforeBytes: Int?) {
        self.id = id
        self.launchID = launchID
        self.startedAt = startedAt
        self.activity = activity
        self.availableBeforeBytes = availableBeforeBytes
    }

    func finished(_ outcome: BackgroundReleaseOutcome, milliseconds: Int?,
                  availableAfterBytes: Int?) -> BackgroundRelease {
        var copy = self
        copy.outcome = outcome
        copy.milliseconds = milliseconds
        copy.availableAfterBytes = availableAfterBytes
        return copy
    }
}

/// The last releases, newest first.
public struct BackgroundReleaseLog: Hashable, Sendable {
    public static let limit = 10
    public static let defaultsKey = "terminal.backgroundReleases.v2"
    /// The single record earlier builds overwrote on every release.
    static let singleRecordKey = "terminal.backgroundRelease.v1"

    public private(set) var entries: [BackgroundRelease]

    public init(entries: [BackgroundRelease] = []) {
        self.entries = Array(entries.prefix(Self.limit))
    }

    /// Damaged data reads as empty, and an entry this build cannot read is left out.
    public init(data: Data?) {
        let decoded = data.flatMap { try? JSONDecoder().decode([LenientElement<BackgroundRelease>].self, from: $0) }
        self.init(entries: (decoded ?? []).compactMap(\.value))
    }

    public mutating func begin(_ entry: BackgroundRelease) {
        entries = Array(([entry] + entries).prefix(Self.limit))
    }

    /// By id: a second release can start before the first one ends. Nothing when the entry is already gone.
    public mutating func finish(_ id: UUID, outcome: BackgroundReleaseOutcome, milliseconds: Int,
                                availableAfterBytes: Int?) {
        entries = entries.map { entry in
            guard entry.id == id else { return entry }
            return entry.finished(outcome, milliseconds: milliseconds, availableAfterBytes: availableAfterBytes)
        }
    }

    // MARK: Storage

    public static func stored(in defaults: UserDefaults) -> BackgroundReleaseLog {
        BackgroundReleaseLog(data: defaults.data(forKey: defaultsKey))
    }

    public func store(in defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }

    /// Moves the single record of earlier builds into the log, once.
    public static func importSingleRecord(in defaults: UserDefaults) {
        guard let record = defaults.dictionary(forKey: singleRecordKey) else { return }
        defaults.removeObject(forKey: singleRecordKey)
        guard let startedAt = record["began"] as? Date else { return }
        // That build wrote 0 when the memory was unknown.
        let bytes = { (key: String) in (record[key] as? Int).flatMap { $0 > 0 ? $0 : nil } }
        var imported = BackgroundRelease(launchID: nil, startedAt: startedAt, activity: nil,
                                         availableBeforeBytes: bytes("availableBefore"))
        if let outcome = (record["outcome"] as? String).flatMap(BackgroundReleaseOutcome.init(rawValue:)) {
            imported = imported.finished(outcome, milliseconds: record["milliseconds"] as? Int,
                                         availableAfterBytes: bytes("availableAfter"))
        }
        BackgroundReleaseLog(entries: stored(in: defaults).entries + [imported]).store(in: defaults)
    }
}

/// «Memoria al salir de la app», on the files page.
public enum BackgroundReleaseText {
    public static var section: String {
        AppLanguage.current.pick(es: "Memoria al salir de la app", en: "Memory When Leaving the App",
                                 ko: "앱에서 나갈 때의 메모리", zh: "离开App时的内存")
    }
    public static var empty: String {
        AppLanguage.current.pick(es: "Aún no hay ninguna salida con un modelo en memoria.",
                                 en: "The app has not been left with a model in memory yet.",
                                 ko: "모델이 메모리에 있는 상태로 앱에서 나간 기록이 아직 없습니다.", zh: "还没有在模型驻留内存时离开App的记录。")
    }
    public static var footer: String {
        let limit = BackgroundReleaseLog.limit
        return AppLanguage.current.pick(
            es: "Al salir de la app, el modelo se descarga de la memoria. Aquí quedan las \(limit) últimas veces.",
            en: "Leaving the app unloads the model from memory. The last \(limit) times are listed here.",
            ko: "앱에서 나가면 모델이 메모리에서 해제됩니다. 최근 \(limit)번의 기록이 여기에 표시됩니다.",
            zh: "离开App时，模型会从内存中卸载。这里列出最近\(limit)次的记录。")
    }

    /// "23 dic 2026, 10:15:03".
    public static func title(_ entry: BackgroundRelease) -> String {
        time(entry.startedAt)
    }

    static func time(_ date: Date) -> String {
        AppLanguage.current.select(es: timesES, en: timesEN, ko: timesKO, zh: timesZH).string(from: date)
    }

    /// `launchID` is the current launch: only its own unfinished release can still be running.
    public static func outcome(_ entry: BackgroundRelease, launchID: UUID) -> String {
        let language = AppLanguage.current
        guard let outcome = entry.outcome else {
            return entry.launchID == launchID
                ? language.pick(es: "En curso", en: "In progress", ko: "진행 중", zh: "正在进行")
                : language.pick(es: "La app terminó antes de acabar", en: "The app ended before it finished",
                                ko: "완료되기 전에 앱이 종료됨", zh: "完成之前App已终止")
        }
        let result = switch outcome {
        case .released: language.pick(es: "Memoria liberada", en: "Memory freed", ko: "메모리 해제됨", zh: "内存已释放")
        case .timedOut: language.pick(es: "Sin liberar del todo al agotarse la espera",
                                      en: "Not fully freed when the wait ran out",
                                      ko: "대기 시간이 끝날 때까지 완전히 해제되지 않음", zh: "等待结束时仍未完全释放")
        case .cancelled: language.pick(es: "Espera interrumpida", en: "Wait interrupted", ko: "대기 중단됨", zh: "等待已中断")
        }
        return result + (entry.milliseconds.map { " · " + duration($0) } ?? "")
    }

    /// "Durante una respuesta · memoria disponible: antes 1,2 GB, después 7,9 GB"; nil when nothing was recorded.
    public static func detail(_ entry: BackgroundRelease) -> String? {
        let language = AppLanguage.current
        let activity = entry.activity.map { activity in
            switch activity {
            case .idle: language.pick(es: "Sin respuesta ni carga en marcha", en: "No reply or load running",
                                      ko: "진행 중인 답변이나 로드 없음", zh: "没有正在进行的回答或加载")
            case .reply: language.pick(es: "Durante una respuesta", en: "During a reply", ko: "답변 중", zh: "回答期间")
            case .load: language.pick(es: "Durante la carga del modelo", en: "During a model load",
                                      ko: "모델 로드 중", zh: "模型加载期间")
            }
        }
        let figures = [
            entry.availableBeforeBytes.map { language.pick(es: "antes ", en: "before ",
                                                           ko: "이전 ", zh: "之前") + gigabytes($0) },
            entry.availableAfterBytes.map { language.pick(es: "después ", en: "after ",
                                                          ko: "이후 ", zh: "之后") + gigabytes($0) },
        ].compactMap { $0 }.joined(separator: language.clauseComma)
        let memory = figures.isEmpty
            ? nil : language.pick(es: "memoria disponible: ", en: "available memory: ",
                                  ko: "사용 가능한 메모리: ", zh: "可用内存：") + figures
        let parts = [activity, memory].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func duration(_ milliseconds: Int) -> String {
        guard milliseconds >= 1000 else { return "\(milliseconds) ms" }
        return CapabilityText.secondsText(Double(milliseconds) / 1000) ?? ""
    }

    private static func gigabytes(_ bytes: Int) -> String { InferenceEnvironmentText.gigabytes(bytes) }

    private static let timesES: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.es.formattingLocale
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        return formatter
    }()

    private static let timesEN: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.en.formattingLocale
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        return formatter
    }()

    private static let timesKO: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.ko.formattingLocale
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        return formatter
    }()

    private static let timesZH: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.zhHans.formattingLocale
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        return formatter
    }()
}
