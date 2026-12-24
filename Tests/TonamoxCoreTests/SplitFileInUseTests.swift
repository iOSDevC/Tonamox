import Foundation
import Testing
@testable import TonamoxCore

/// ``ModelManager/isUsingFile(_:)`` for a split: deleting a part that a loaded model maps must be refused.
@MainActor
struct SplitFileInUseTests {

    @Test func everyPartOfALoadedSplitIsInUse() async throws {
        let folder = try SparseGGUFFolder()
        let placeholder = Data("part".utf8)
        for name in ["m-Q4_0-00001-of-00002.gguf", "m-Q4_0-00002-of-00002.gguf", "n-Q4_0-00002-of-00002.gguf"] {
            try placeholder.write(to: folder.root.appendingPathComponent(name))
        }
        let first = folder.root.appendingPathComponent("m-Q4_0-00001-of-00002.gguf")
        let second = folder.root.appendingPathComponent("m-Q4_0-00002-of-00002.gguf")
        let other = folder.root.appendingPathComponent("n-Q4_0-00002-of-00002.gguf")
        let model = try #require(Model.from(.localFile(first)))
        let manager = ModelManager { model, sampling, _, _ in
            Tonamox(engine: TonamoxEngine(model: model, backend: IdleBackend()), sampling: sampling)
        }
        #expect(!manager.isUsingFile(second))

        _ = try await HardwareProfile.$availableMemoryReaderOverride.withValue({ 32 << 30 }) {
            try await manager.load(model)
        }
        #expect(manager.isUsingFile(first) && manager.isUsingFile(second))
        #expect(!manager.isUsingFile(other))

        manager.evict(model)
        #expect(!manager.isUsingFile(second))
    }
}

@MainActor
private final class IdleBackend: InferenceBackend {
    private(set) var isLoaded = false

    func load(onProgress: @escaping @MainActor (String) -> Void) async throws { isLoaded = true }
    func unload() { isLoaded = false }
    func generate(prompt: String, systemPrompt: String?, maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(prompt: String, systemPrompt: String?, maxTokens: Int, constraint: GenerationConstraint,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(prompt: String, image: PlatformImage?, maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(messages: [[String: String]], maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
}
