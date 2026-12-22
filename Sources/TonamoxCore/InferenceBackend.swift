import Foundation

// MARK: - InferenceBackend

/// Abstraction over different inference engines (MLX, llama.cpp, layer-streaming).
///
/// Each backend handles model loading, token generation, and resource cleanup.
/// ``TonamoxEngine`` delegates to a backend chosen by ``BackendRouter`` based on
/// the model format and device capabilities.
@MainActor
public protocol InferenceBackend: AnyObject {

    /// Whether the backend has a model loaded and ready for inference.
    var isLoaded: Bool { get }

    /// Load the model into memory, reporting progress via `onProgress`.
    func load(onProgress: @escaping @MainActor (String) -> Void) async throws

    /// Generate text from a prompt with optional system prompt.
    func generate(
        prompt: String,
        systemPrompt: String?,
        maxTokens: Int,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String

    /// Generate text whose output must satisfy `constraint`. Backends that cannot enforce it throw
    /// ``GenerationConstraintError/unsupportedBackend(_:)`` rather than ignore it.
    func generate(
        prompt: String,
        systemPrompt: String?,
        maxTokens: Int,
        constraint: GenerationConstraint,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String

    /// Generate text from a vision input (image + prompt).
    func generate(
        prompt: String,
        image: PlatformImage?,
        maxTokens: Int,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String

    /// Generate text from a multi-turn conversation history.
    func generate(
        messages: [[String: String]],
        maxTokens: Int,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String

    /// Release all model resources from memory.
    func unload()

    /// Counts and timings of the last generation that returned. Defaults to `nil`, so conformers that cannot
    /// measure need not implement it.
    var lastGenerationStats: GenerationStats? { get }

    /// Set when the last generation outgrew a KV cache that drops history silently (MLX); `nil` otherwise.
    var lastContextOverflow: ContextWindowOverflow? { get }

    /// The KV window, in tokens, the loaded model was given on this device; `nil` before a load and for backends
    /// that do not set one (remote models, Apple Intelligence).
    var contextWindow: Int? { get }

    /// Waits at most `timeout` until the memory of every model ``unload()`` dropped is freed: weights, contexts
    /// and any decode still running on them. ``unload()`` alone may leave a decode holding the model.
    func awaitRelease(timeout: Duration) async -> ModelRelease

    /// Whether memory of a model ``unload()`` dropped is still held. ``ModelManager`` keeps waiting for such a model
    /// after its eviction; a backend that implements ``awaitRelease(timeout:)`` implements this too.
    var hasUnreleasedModels: Bool { get }
}

public extension InferenceBackend {
    var lastGenerationStats: GenerationStats? { nil }
    var lastContextOverflow: ContextWindowOverflow? { nil }
    var contextWindow: Int? { nil }

    /// For backends whose ``unload()`` frees everything before it returns.
    func awaitRelease(timeout: Duration) async -> ModelRelease { .released }

    var hasUnreleasedModels: Bool { false }

    /// ``unload()``, then ``awaitRelease(timeout:)``.
    func unloadAndAwaitRelease(timeout: Duration) async -> ModelRelease {
        unload()
        return await awaitRelease(timeout: timeout)
    }
}

// MARK: - ModelRelease

/// How a wait for an unloaded model's memory ended.
public enum ModelRelease: Sendable, Equatable {
    /// Nothing of the unloaded models is left in memory.
    case released
    /// A decode still held a model when the wait ran out; the model is freed when that decode ends.
    case timedOut
    /// The waiting task was cancelled first; the release goes on in the background.
    case cancelled

    /// The worse of two outcomes: a cancellation outranks a timeout, which outranks a release.
    func combined(with other: ModelRelease) -> ModelRelease {
        switch (self, other) {
        case (.cancelled, _), (_, .cancelled): .cancelled
        case (.timedOut, _), (_, .timedOut): .timedOut
        default: .released
        }
    }
}

// MARK: - BackendKind

/// Identifies which inference engine is in use.
public enum BackendKind: String, Sendable {
    /// Apple MLX framework — loads full model into unified memory.
    case mlx
    /// llama.cpp C library — GGUF format, Metal compute.
    case llamaCpp
    /// Layer-streaming via llama.cpp — loads one transformer layer at a time.
    case layerStreaming
    /// Remote provider (cloud or the user's own llama-server/Ollama box).
    case remote
    /// Local backend that can escalate individual requests to a remote provider.
    case hybrid
}
