import Foundation

/// The model cache the chat and the web server share, as ``SingleResidentLoad`` sees it. The app maps
/// ModelManager onto it, so this package never imports the SDK.
@MainActor
public protocol ResidentModelCache {
    associatedtype Weights
    associatedtype Instance

    /// Whether `load` returns an instance of `weights` without reading them again. A loaded GGUF does at any sampling,
    /// an MLX model only at the one it was loaded with.
    func isResident(_ weights: Weights) -> Bool
    /// Unloads every cached instance and returns once their memory is freed, or `false` when the wait gave up
    /// (timeout or cancellation) with a decode still holding one.
    func releaseAll() async -> Bool
    /// Keeps only the most recently used instance.
    func releaseAllButMostRecent()
    /// Returns an instance of a resident model and marks it most recently used; loads the model otherwise.
    func load(_ weights: Weights) async throws -> Instance
}

/// The outgoing model was still in memory when the wait for its release ran out, so the new one was not loaded:
/// both together could exhaust the GPU memory.
public struct OutgoingModelStillResident: LocalizedError, Equatable {
    public init() {}

    public var errorDescription: String? {
        AppLanguage.current.pick(
            es: "El modelo anterior aún no ha liberado la memoria. Vuelve a intentarlo en unos segundos.",
            en: "The previous model has not freed its memory yet. Try again in a few seconds.",
            ko: "이전 모델이 아직 메모리를 해제하지 않았습니다. 몇 초 후에 다시 시도하십시오.",
            zh: "上一个模型尚未释放内存。请过几秒钟再试。")
    }
}

/// Loads a model with no other one resident. A model that has to be loaded starts after every cached instance is
/// unloaded and its memory freed; a cached one is kept and the others are released.
@MainActor
public enum SingleResidentLoad {
    /// `report` gets the load's own time, without the wait for the outgoing model, or that there was no load; nothing
    /// when the load fails. `willLoad` runs right before a load starts, which `report` cannot tell once it is cut.
    public static func load<Cache: ResidentModelCache>(
        _ weights: Cache.Weights,
        in cache: Cache,
        now: () -> ContinuousClock.Instant = { .now },
        availableMemory: () -> Int? = { nil },
        willLoad: () -> Void = {},
        report: (BatteryModelLoad) -> Void = { _ in }
    ) async throws -> Cache.Instance {
        let wasResident = cache.isResident(weights)
        if !wasResident {
            let freed = await cache.releaseAll()
            try Task.checkCancellation()
            guard freed else { throw OutgoingModelStillResident() }
            willLoad()
        }
        let availableBefore = wasResident ? nil : availableMemory()
        let start = now()
        let instance = try await cache.load(weights)
        if wasResident {
            report(.alreadyLoaded)
        } else {
            let seconds = start.duration(to: now()) / .seconds(1)
            report(.measured(ModelLoadFigures(seconds: seconds, availableBeforeBytes: availableBefore,
                                              availableAfterBytes: availableMemory())))
        }
        cache.releaseAllButMostRecent()
        return instance
    }
}
