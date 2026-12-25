import Foundation

// MARK: - GGUFExpertPlacement

/// Where a GGUF mixture of experts keeps its routed-expert tensors.
///
/// With the experts on the CPU, llama.cpp leaves them as pages mapped from the file instead of Metal buffers:
/// each token reads the experts it routes to from flash, and the attention and shared weights stay on the GPU.
/// Decode is slower and depends on the storage; prompt processing runs the experts on the CPU.
public enum GGUFExpertPlacement: Sendable, Hashable {
    /// Experts on the CPU when the whole model does not fit but everything else does
    /// (``ModelCompatibility/expertOffload``); otherwise as ``gpu``.
    case automatic
    /// Every weight in Metal buffers, or layer streaming when the model does not fit: the routing before expert
    /// offload existed.
    case gpu
    /// Every routed-expert tensor on the CPU (llama.cpp's `--cpu-moe`). A dense model matches no tensor.
    case cpu
    /// The routed experts of the first `n` blocks on the CPU (llama.cpp's `--n-cpu-moe n`).
    case cpuFirstLayers(Int)
}

// MARK: - ExpertOffloadPlan

/// How a mixture of experts fits a device with its routed experts mapped from the file. Not measured on a device:
/// it assumes mapped expert pages count neither toward the app's footprint nor toward the Metal working set.
public struct ExpertOffloadPlan: Sendable, Equatable {
    /// What counts against the budget: ``residentWeightsGB`` + ``cacheGB`` + compute buffers and overhead, plus
    /// ``expertCacheGB`` and its staging buffer.
    public let residentGB: Double
    /// Weights in GPU buffers: every tensor but the routed experts and the input embedding.
    public let residentWeightsGB: Double
    /// Routed-expert weights left mapped from the file and read per token.
    public let mappedExpertsGB: Double
    /// KV cache and recurrent state at ``contextLength``.
    public let cacheGB: Double
    /// The reduced context the plan is sized for.
    public let contextLength: Int
    /// llama.cpp's expert cache (``Model/expertCache``), without its staging buffer; 0 when off.
    public internal(set) var expertCacheGB: Double = 0
}

// MARK: - ExpertFootprint

/// A GGUF's bytes split the way expert offload places them.
public struct ExpertFootprint: Sendable, Equatable {
    /// Routed-expert tensors (``expertTensorPattern``): mapped from the file with expert offload.
    public let expertBytes: Int64
    /// `token_embd.weight`, which llama.cpp keeps mapped on the CPU whatever the placement.
    public let inputEmbeddingBytes: Int64
    /// Everything else: attention, routers, shared experts, norms, the output head.
    public let residentBytes: Int64
    /// The per-layer embedding table, when llama.cpp reads it from storage row by row; in none of the other figures.
    public let lookupTableBytes: Int64

    public init(expertBytes: Int64, inputEmbeddingBytes: Int64, residentBytes: Int64, lookupTableBytes: Int64 = 0) {
        self.expertBytes = expertBytes
        self.inputEmbeddingBytes = inputEmbeddingBytes
        self.residentBytes = residentBytes
        self.lookupTableBytes = lookupTableBytes
    }

    /// The weights without ``lookupTableBytes``.
    public var totalBytes: Int64 { [expertBytes, inputEmbeddingBytes, residentBytes].saturatingSum() }

    /// llama.cpp's `LLM_FFN_EXPS_REGEX` (`common/common.h`); the fork's `LlamaClient.ExpertPlacement` uses the same.
    public static let expertTensorPattern = #"\.ffn_(up|down|gate|gate_up)_(ch|)exps"#
    static let inputEmbeddingTensor = "token_embd.weight"

    static func isRoutedExpert(_ name: String) -> Bool {
        name.range(of: expertTensorPattern, options: .regularExpression) != nil
    }

    /// The split of `tensorBytes`; `nil` when no tensor is a routed expert. `lookupTableBytes` is the part of them
    /// llama.cpp leaves in the file.
    public static func measure(tensorBytes: [String: Int64], lookupTableBytes: Int64 = 0) -> ExpertFootprint? {
        let experts = tensorBytes.filter { isRoutedExpert($0.key) }.values.saturatingSum()
        guard experts > 0 else { return nil }
        // Without `output.weight` the head is a duplicate of `token_embd` placed on the GPU, so it stays resident.
        let embedding = tensorBytes["output.weight"] == nil ? 0 : (tensorBytes[inputEmbeddingTensor] ?? 0)
        let total = tensorBytes.values.saturatingSum()
        return ExpertFootprint(expertBytes: experts, inputEmbeddingBytes: embedding,
                               residentBytes: max(0, total - experts - embedding - lookupTableBytes),
                               lookupTableBytes: lookupTableBytes)
    }

    /// Routing with the offload sizes, scaled to a quant of `scaledBytes` (another quant of the same model: its
    /// share of expert bytes is assumed equal); `nil` when the counts are implausible.
    func routing(routedExperts: Int, expertsPerToken: Int, scaledBytes: Int64? = nil) -> ExpertRouting? {
        guard routedExperts > 1, routedExperts <= 1 << 16, (1...routedExperts).contains(expertsPerToken),
              totalBytes > 0 else { return nil }
        let scale = Double(scaledBytes ?? totalBytes) / Double(totalBytes)
        let mebibyte = 1_048_576.0
        let experts = Double(expertBytes) * scale
        let other = Double(residentBytes + inputEmbeddingBytes) * scale
        let active = other + experts * Double(expertsPerToken) / Double(routedExperts)
        return ExpertRouting(routedExperts: routedExperts, expertsPerToken: expertsPerToken,
                             activeSizeMB: Int((active / mebibyte).rounded()),
                             expertSizeMB: Int((experts / mebibyte).rounded()),
                             offloadResidentSizeMB: Int((Double(residentBytes) * scale / mebibyte).rounded()))
    }
}

// MARK: - Local files

extension Model {

    /// This GGUF with its expert footprint read from the file on disk, plus the size, layer count and KV shape a
    /// user-supplied file lacks; `nil` when it is not a GGUF on disk, is dense, or already carries the footprint.
    func withLocalExpertFootprint() -> Model? {
        guard format == .gguf, experts?.expertSizeMB == nil, let file = resolvedFileURL,
              FileManager.default.fileExists(atPath: file.path(percentEncoded: false)),
              let local = LocalGGUF(fileAt: file), let routing = local.expertRouting else { return nil }
        let header = local.header
        // The header's per-layer cache only when the entry has no KV metadata of its own, so the two never mix.
        let cache = kvLayers == nil && kvHeads == 0 ? KVCacheLayout.derive(gguf: header) : nil
        var sized = Model(
            id: id, repoID: repoID, displayName: displayName, category: category, domain: domain, docTags: docTags,
            format: format,
            approximateSizeMB: approximateSizeMB > 0 ? approximateSizeMB : Int(local.fileSize / 1_048_576),
            isUncensored: isUncensored, license: license, ggufFilename: ggufFilename,
            defaultDocumentPrompt: defaultDocumentPrompt,
            numLayers: numLayers > 0 ? numLayers : header.blockCount ?? 0,
            kvHeads: kvHeads > 0 ? kvHeads : cache?.kvHeads ?? header.headCountKV ?? 0,
            headDim: kvHeads > 0 ? headDim : cache?.headDim ?? header.headDimension ?? 0,
            kvLayers: kvLayers ?? cache?.layout, experts: routing, maxContextLength: maxContextLength,
            downloadURL: downloadURL, localFileURL: localFileURL, recommendedTemperature: recommendedTemperature,
            recommendedTopP: recommendedTopP, thinkingByDefault: thinkingByDefault, baseName: baseName,
            contextWindowOverride: contextWindowOverride)
        sized.lookupTableSizeMB = lookupTableSizeMB ?? local.lookupTableBytes.map { Int($0 / 1_048_576) }
        sized.headerRecurrentState = headerRecurrentState ?? header.hasRecurrentState
        sized.expertCache = expertCache
        return sized
    }
}
