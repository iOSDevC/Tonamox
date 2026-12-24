import Foundation

// MARK: - ExpertCacheUse

/// What llama.cpp said about the expert cache of a model's last load, kept across launches. The counts arrive when
/// the model is freed, so while it is loaded, or when the app ended first, ``result`` is ``Outcome/noData``.
public struct ExpertCacheUse: Sendable, Hashable, Codable {
    public enum Outcome: String, Sendable, Codable {
        /// The model has not been freed, or the app ended before it was.
        case noData
        /// The model was freed, but llama.cpp's closing text was not understood.
        case unconfirmed
        /// Allocated, but no expert was ever looked up in it.
        case notUsed
        case used
    }

    /// Experts looked up in the cache.
    public struct Lookups: Sendable, Hashable, Codable {
        public internal(set) var hits: Int
        public internal(set) var misses: Int
        /// Copied from the file into the cache.
        public internal(set) var uploadedBytes: Int

        /// From 0 to 1.
        public var hitRate: Double { hits + misses > 0 ? Double(hits) / Double(hits + misses) : 0 }

        static func + (one: Self, other: Self) -> Self {
            Self(hits: one.hits + other.hits, misses: one.misses + other.misses,
                 uploadedBytes: one.uploadedBytes + other.uploadedBytes)
        }
    }

    /// ``Model/id``.
    public let modelID: String
    public let options: ExpertCacheOptions
    /// When the model was freed; when it was loaded while ``result`` is ``Outcome/noData``.
    public internal(set) var recordedAt: Date
    public internal(set) var result: Outcome = .noData
    /// Lookups of micro-batches of up to 8 tokens: the reply, plus very short prompt tails.
    public internal(set) var decodeLookups: Lookups?
    /// Lookups of larger micro-batches. Never add them to ``decodeLookups``.
    public internal(set) var promptLookups: Lookups?
    /// Read past the page cache; `nil` when no direct reader existed.
    public internal(set) var directReadBytes: Int?
    /// A direct read failed, and llama.cpp went back to mapped reads.
    public internal(set) var directReadsFailed = false
    /// Layers left out because the cache is too small for them; one that a looped model runs several times counts once.
    public internal(set) var uncachedLayers = 0

    /// The last load of `model` with an expert cache; `nil` when there was none.
    public static func last(for model: Model) -> ExpertCacheUse? {
        ExpertCacheLog.shared.lastUse.value(for: model.id)
    }
}

// MARK: - ExpertCacheUseStore

/// The last ``ExpertCacheUse`` of each model, in `UserDefaults`.
// The reason for @unchecked: UserDefaults is thread-safe per call but not marked Sendable in this SDK; the lock
// covers each read-modify-write.
final class ExpertCacheUseStore: @unchecked Sendable {
    static let defaultsKey = "dev.auralocal.expertCache.lastUse"

    private let defaults: UserDefaults
    private let lock = NSLock()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func value(for modelID: String) -> ExpertCacheUse? {
        lock.withLock { stored()[modelID] }
    }

    /// Returns the value it replaces.
    @discardableResult
    func set(_ use: ExpertCacheUse?, for modelID: String) -> ExpertCacheUse? {
        lock.withLock {
            var uses = stored()
            let previous = uses[modelID]
            uses[modelID] = use
            if uses.isEmpty {
                defaults.removeObject(forKey: Self.defaultsKey)
            } else if let data = try? JSONEncoder().encode(uses) {
                defaults.set(data, forKey: Self.defaultsKey)
            }
            return previous
        }
    }

    private func stored() -> [String: ExpertCacheUse] {
        defaults.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode([String: ExpertCacheUse].self, from: $0) } ?? [:]
    }
}
