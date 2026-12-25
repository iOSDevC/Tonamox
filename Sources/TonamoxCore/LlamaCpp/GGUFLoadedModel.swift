import Foundation
import LocalLLMClientLlama

// MARK: - GGUFLoadedModel

/// One GGUF in memory: its engine, with the KV cache, and the gate that orders its turns. The backends attached to it
/// are its handles; each keeps its own sampling and statistics, and the last one to leave frees the engine.
@MainActor
final class GGUFLoadedModel {
    typealias EngineLoader = @MainActor (URL, LlamaClient.Parameter, [any LLMTool], ExpertCacheLoad?) async throws
        -> any GGUFTurnEngine

    struct Contents {
        let engine: any GGUFTurnEngine
        /// Dedicated constrained clients map the same file.
        let fileURL: URL
        /// What the engine was built with, the sampling of the handle that loaded it included.
        let parameter: LlamaClient.Parameter
        /// The load whose expert cache llama.cpp was asked for; `nil` without one.
        let expertCache: ExpertCacheLoad?
        /// Read from the template once per load.
        let reasoningProfile: GGUFReasoningProfile

        @MainActor
        init(engine: any GGUFTurnEngine, fileURL: URL, parameter: LlamaClient.Parameter,
             expertCache: ExpertCacheLoad? = nil) {
            self.engine = engine
            self.fileURL = fileURL
            self.parameter = parameter
            self.expertCache = expertCache
            reasoningProfile = GGUFReasoningProfile(renderer: engine.renderer)
        }
    }

    /// Orders turns and dedicated constrained clients. A turn cut short can leave its decode finishing in the
    /// background; the engine waits for it before the next turn touches the context.
    let turns = DecodeGate()
    /// Engines dropped while a decode may still hold their model.
    let releases = ModelReleaseTracker()
    private(set) var contents: Contents?
    private var handleCount = 0

    /// Keeps `loaded`, unless another load of the same model ended first: then its engine is freed.
    func open(_ loaded: Contents) {
        guard contents == nil else { return releases.hold(loaded.engine) }
        contents = loaded
    }

    func attach() { handleCount += 1 }

    func detach() {
        handleCount -= 1
        guard handleCount == 0, let engine = contents?.engine else { return }
        contents = nil
        releases.hold(engine)
    }
}
