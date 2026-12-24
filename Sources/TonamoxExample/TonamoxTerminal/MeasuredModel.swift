import Foundation
import TerminalBridgeKit
import TonamoxCore
import TonamoxServer

/// Every file of a GGUF model. Its calls read or drop gigabytes, so they leave the main actor.
nonisolated struct ModelFileParts: Sendable {
    struct Part: Sendable {
        let url: URL
        let bytes: Int
    }

    let parts: [Part]

    /// Nil unless every part is on the phone.
    init?(_ first: URL) {
        let folder = first.deletingLastPathComponent()
        let names = GGUFSplitName(first.lastPathComponent)?.allParts ?? [first.lastPathComponent]
        let found = names.compactMap { name -> Part? in
            let url = folder.appending(path: name, directoryHint: .notDirectory)
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
            guard let bytes = (attributes?[.size] as? NSNumber)?.intValue, bytes > 0 else { return nil }
            return Part(url: url, bytes: bytes)
        }
        guard found.count == names.count else { return nil }
        parts = found
    }

    var bytes: Int { parts.reduce(0) { $0 + $1.bytes } }
    var largest: Part? { parts.max { $0.bytes < $1.bytes } }

    /// How much of the model is in memory; nil when iOS does not say.
    func residentBytes() async -> Int? {
        await Task.detached { [parts] in
            parts.reduce(0 as Int?) { sum, part in
                sum.flatMap { total in FilePages.residentBytes(of: part.url).map { total + $0 } }
            }
        }.value
    }

    func drop() async {
        await Task.detached { [parts] in
            for part in parts { FilePages.drop(part.url) }
        }.value
    }
}

/// A GGUF model on the phone, as a measurement uses it.
struct MeasuredModel {
    let choice: ModelChoice
    let weights: Model
    let files: ModelFileParts

    init?(_ choice: ModelChoice?) {
        guard let choice, case .onDisk(let weights) = choice.kind, weights.format == .gguf,
              let first = weights.resolvedFileURL, let files = ModelFileParts(first) else { return nil }
        self.choice = choice
        self.weights = weights
        self.files = files
    }

    private var sizing: Model { LocalModelCatalog.sizingModel(for: weights, catalogueID: choice.catalogueID) }

    var takesExpertCache: Bool { LocalModelCatalog.offersExpertCache(sizing, profile: .current()) }

    /// The sizes that fit with the model's context.
    var fittingCacheSizes: [Int] {
        let (sizing, profile) = (sizing, HardwareProfile.current())
        return ExpertCacheSetting.sizes.filter { bytes in
            let options = ExpertCacheOptions(.cache(bytes: bytes, reads: .automatic))
            return HardwareAnalyzer.expertCacheFits(sizing.withExpertCache(options), profile: profile)
        }
    }

    /// What a load with `cache` would reserve now, or the window the user chose. The loads without the cache ask for
    /// the same: by themselves they could take up to 4,096 tokens where the cache leaves room for 2,048.
    func contextWindow(with cache: ExpertCacheSetting) -> Int {
        if let chosen = weights.contextWindowOverride {
            return HardwareAnalyzer.chosenContextWindow(chosen, for: sizing)
        }
        return HardwareAnalyzer.offloadContextWindow(for: sizing.withExpertCache(ExpertCacheOptions(cache)))
    }

    /// What the engine is and where it runs, without the stored cache setting: each load says its own.
    var environment: InferenceEnvironment? {
        InferenceEnvironmentMapping.environment(for: choice)?.requestingExpertCache(bytes: nil, reads: nil)
    }

    /// The same engine as the chat's with everything fixed: 128 tokens, temperature 0, no reasoning where the model
    /// can go without it, whatever the user has set. Without `contextWindow` the load sizes its own.
    func engine(cache: ExpertCacheSetting, contextWindow: Int? = nil,
                turnstile: GenerationTurnstile) -> TonamoxReplyEngine {
        let kind = ReasoningControls.localEngineKind(of: weights)
        let reasoning = ReasoningResolution.resolve(
            capability: ReasoningControls.capability(for: choice), choice: ReasoningChoice(thinking: false),
            level: .medium, engine: kind)
        return TonamoxReplyEngine(choiceID: choice.id, turnstile: turnstile, reasoning: reasoning, engine: kind,
                                  answerTokens: 128, temperature: 0, cacheOverride: cache,
                                  windowOverride: contextWindow)
    }
}

extension ArmEngineState {
    /// Read `use` once the model was freed: the engine counts then.
    init(_ report: BackendRuntimeReport, use: ExpertCacheUse?) {
        self.init(requestedBytes: report.expertCacheBytes, reads: report.expertCacheReads,
                  allocatedBytes: report.expertCacheAllocatedBytes, contextWindow: report.contextWindow,
                  lastUse: use.map { CacheUse($0) })
    }
}

private extension ArmEngineState.CacheUse {
    init(_ use: ExpertCacheUse) {
        let reply = use.decodeLookups
        self.init(recordedAt: use.recordedAt, wasUsed: use.result == .used && reply != nil, hits: reply?.hits,
                  misses: reply?.misses, uploadedBytes: reply?.uploadedBytes, directReadBytes: use.directReadBytes,
                  directReadsFailed: use.directReadsFailed)
    }
}
