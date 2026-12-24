import Foundation

/// Left in the defaults while a model with an expert cache is loading or loaded. Found at launch, the app ended
/// meanwhile: closed by iOS or by hand, a crash or a stop from Xcode, which it cannot tell apart.
public struct ExpertCacheMark: Codable, Hashable, Sendable {
    public let modelID: String
    public let modelTitle: String
    public let startedAt: Date

    public init(modelID: String, modelTitle: String, startedAt: Date) {
        self.modelID = modelID
        self.modelTitle = modelTitle
        self.startedAt = startedAt
    }
}

/// One mark at most: the app keeps one model in memory.
public struct ExpertCacheMarkStore {
    public static let defaultsKey = "terminal.expertCache.mark.v1"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func write(_ mark: ExpertCacheMark) {
        guard let data = try? JSONEncoder().encode(mark) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }

    public func clear() {
        defaults.removeObject(forKey: Self.defaultsKey)
    }

    /// The mark an earlier launch left, once. Call it before any load.
    public func takeLeftover() -> ExpertCacheMark? {
        defer { clear() }
        return defaults.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode(ExpertCacheMark.self, from: $0) }
    }
}

/// An expert cache the app turned off by itself, with what it takes to turn it on again.
public struct ExpertCacheTurnedOff: Codable, Hashable, Sendable {
    public enum Cause: String, Codable, Sendable {
        case appClosed, memoryWarning, memoryCritical
    }

    public let modelTitle: String
    /// ``ExpertCacheSetting/rawValue``: size and read mode.
    public let savedSetting: String
    public let reason: Cause
    /// The notice above the composer was closed; the one beside the control stays.
    public internal(set) var isDismissed: Bool

    /// Nil when this build does not offer that size or read mode.
    public var setting: ExpertCacheSetting? { ExpertCacheSetting(rawValue: savedSetting) }
}

/// The caches the app turned off, by model id like ``ExpertCachePreferences``.
public struct ExpertCacheTurnedOffStore {
    public static let defaultsKey = "terminal.expertCache.turnedOff.v1"
    private let defaults: UserDefaults
    private let preferences: ExpertCachePreferences

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.preferences = ExpertCachePreferences(defaults: defaults)
    }

    /// Moves the model's setting here; false when it was already off.
    @discardableResult
    public func turnOff(modelID: String, title: String, reason: ExpertCacheTurnedOff.Cause) -> Bool {
        guard let setting = preferences.setting(for: modelID), setting != .off else { return false }
        var values = all
        values[modelID] = ExpertCacheTurnedOff(modelTitle: title, savedSetting: setting.rawValue, reason: reason,
                                               isDismissed: false)
        // Stored first: a kill between the two writes must not lose the user's setting.
        store(values)
        preferences.set(.off, for: modelID)
        return true
    }

    public func value(for modelID: String) -> ExpertCacheTurnedOff? { all[modelID] }

    /// Every cache turned off, for the notice above the composer.
    public var all: [String: ExpertCacheTurnedOff] {
        defaults.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode([String: ExpertCacheTurnedOff].self, from: $0) } ?? [:]
    }

    public func dismiss(modelID: String) {
        var values = all
        values[modelID]?.isDismissed = true
        store(values)
    }

    /// The size and the read mode it had.
    public func turnOnAgain(modelID: String) {
        if let setting = value(for: modelID)?.setting { preferences.set(setting, for: modelID) }
        forget(modelID: modelID)
    }

    /// The user chose a value in the control.
    public func forget(modelID: String) {
        var values = all
        values[modelID] = nil
        store(values)
    }

    private func store(_ values: [String: ExpertCacheTurnedOff]) {
        guard let data = try? JSONEncoder().encode(values) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }
}
