import Foundation

/// The model cache the chat and the web server share, as ``SingleResidentLoad`` sees it. The app maps
/// ModelManager onto it, so this package never imports the SDK.
@MainActor
public protocol ResidentModelCache {
    associatedtype Weights
    associatedtype Instance

    /// Whether an instance of `weights` with the app's sampling is cached.
    func isResident(_ weights: Weights) -> Bool
    /// Unloads every cached instance and returns once their memory is freed, or `false` when the wait gave up
    /// (timeout or cancellation) with a decode still holding one.
    func releaseAll() async -> Bool
    /// Keeps only the most recently used instance.
    func releaseAllButMostRecent()
    /// Returns the cached instance when there is one and marks it most recently used; loads it otherwise.
    func load(_ weights: Weights) async throws -> Instance
}

/// The outgoing model was still in memory when the wait for its release ran out, so the new one was not loaded:
/// both together could exhaust the GPU memory.
public struct OutgoingModelStillResident: LocalizedError, Equatable {
    public init() {}

    public var errorDescription: String? {
        "El modelo anterior aún no ha liberado la memoria. Vuelve a intentarlo en unos segundos."
    }
}

/// Loads a model with no other one resident. A model that has to be loaded starts after every cached instance is
/// unloaded and its memory freed; a cached one is kept and the others are released.
@MainActor
public enum SingleResidentLoad {
    public static func load<Cache: ResidentModelCache>(_ weights: Cache.Weights,
                                                       in cache: Cache) async throws -> Cache.Instance {
        if !cache.isResident(weights) {
            let freed = await cache.releaseAll()
            try Task.checkCancellation()
            guard freed else { throw OutgoingModelStillResident() }
        }
        let instance = try await cache.load(weights)
        cache.releaseAllButMostRecent()
        return instance
    }
}
