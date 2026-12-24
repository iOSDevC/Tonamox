import Foundation
import Testing
@testable import TonamoxCore

extension SparseGGUFFolder {
    /// A mixture of experts of about 2.3 GiB with its experts on the CPU, before the cache. The file has no readable
    /// header, so nothing replaces the figures given here.
    func mixture(named name: String) throws -> Model {
        let file = root.appendingPathComponent(name)
        try Data("placeholder".utf8).write(to: file)
        let routing = ExpertRouting(routedExperts: 128, expertsPerToken: 8, activeSizeMB: 2309, expertSizeMB: 10_240,
                                    offloadResidentSizeMB: 1669)
        return try #require(Model.from(.localFile(file))).loadedInPlace(from: CompatibilityEvaluator.sizingModel(
            format: .gguf, bytes: 12_000 << 20, layers: 24, kvHeads: 8, headDim: 128, experts: routing))
    }
}

/// The copies in memory and what happened to them. Unchecked: every access is on the main actor, the memory reader's
/// included.
final class FakeDevice: @unchecked Sendable {
    var copies = 0
    var events: [String] = []
    var release = ModelRelease.released
    /// Otherwise a copy is freed when its release is awaited, as one a decode still holds.
    var freesOnUnload = false
    /// A copy's load goes on, deaf to cancellation, until its stream ends.
    var pauses: [String: AsyncStream<Void>] = [:]

    func free(_ name: String) {
        copies -= 1
        events.append("freed " + name)
    }
}

@MainActor
final class FakeCopy: InferenceBackend, WeightSharingBackend {
    private let name: String
    private let device: FakeDevice
    private(set) var isLoaded = false
    private var isHeld = false
    weak var sharedWith: FakeCopy?

    init(name: String, device: FakeDevice) {
        self.name = name
        self.device = device
    }

    func load(onProgress: @escaping @MainActor (String) -> Void) async throws {
        device.events.append("load " + name)
        device.copies += 1
        if let pause = device.pauses[name] {
            await Task.detached { for await _ in pause {} }.value
        }
        (isLoaded, isHeld) = (true, true)
    }

    func unload() {
        guard isLoaded else { return }
        isLoaded = false
        device.events.append("unload " + name)
        if device.freesOnUnload { free() }
    }

    func awaitRelease(timeout: Duration) async -> ModelRelease {
        if device.release == .released { free() }
        return device.release
    }

    var hasUnreleasedModels: Bool { isHeld && !isLoaded }

    func sharesWeights(with other: any InferenceBackend) -> Bool {
        sharedWith != nil && sharedWith === other as? FakeCopy
    }

    private func free() {
        guard isHeld else { return }
        isHeld = false
        device.free(name)
    }

    func generate(prompt: String, systemPrompt: String?, maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(prompt: String, systemPrompt: String?, maxTokens: Int, constraint: GenerationConstraint,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(prompt: String, image: PlatformImage?, maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(messages: [[String: String]], maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
}
