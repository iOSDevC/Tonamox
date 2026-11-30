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
    /// What counts against the budget: ``residentWeightsGB`` + ``cacheGB`` + compute buffers and overhead.
    public let residentGB: Double
    /// Weights in GPU buffers: every tensor but the routed experts and the input embedding.
    public let residentWeightsGB: Double
    /// Routed-expert weights left mapped from the file and read per token.
    public let mappedExpertsGB: Double
    /// KV cache and recurrent state at ``contextLength``.
    public let cacheGB: Double
    /// The reduced context the plan is sized for.
    public let contextLength: Int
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

    public init(expertBytes: Int64, inputEmbeddingBytes: Int64, residentBytes: Int64) {
        self.expertBytes = expertBytes
        self.inputEmbeddingBytes = inputEmbeddingBytes
        self.residentBytes = residentBytes
    }

    public var totalBytes: Int64 { expertBytes + inputEmbeddingBytes + residentBytes }

    /// llama.cpp's `LLM_FFN_EXPS_REGEX` (`common/common.h`); the fork's `LlamaClient.ExpertPlacement` uses the same.
    public static let expertTensorPattern = #"\.ffn_(up|down|gate|gate_up)_(ch|)exps"#
    static let inputEmbeddingTensor = "token_embd.weight"

    static func isRoutedExpert(_ name: String) -> Bool {
        name.range(of: expertTensorPattern, options: .regularExpression) != nil
    }

    /// The split of `tensorBytes`; `nil` when no tensor is a routed expert.
    public static func measure(tensorBytes: [String: Int64]) -> ExpertFootprint? {
        let experts = tensorBytes.filter { isRoutedExpert($0.key) }.values.reduce(Int64(0), +)
        guard experts > 0 else { return nil }
        // Without `output.weight` the head is a duplicate of `token_embd` placed on the GPU, so it stays resident.
        let embedding = tensorBytes["output.weight"] == nil ? 0 : (tensorBytes[inputEmbeddingTensor] ?? 0)
        let total = tensorBytes.values.reduce(Int64(0), +)
        return ExpertFootprint(expertBytes: experts, inputEmbeddingBytes: embedding,
                               residentBytes: max(0, total - experts - embedding))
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

    /// Routing from a header parsed with its tensor table, for a file of `fileSize` bytes.
    static func routing(header: GGUFHeader, fileSize: UInt64, scaledBytes: Int64? = nil) -> ExpertRouting? {
        guard let experts = header.expertCount, experts > 1, let used = header.expertUsedCount,
              let sizes = header.tensors?.tensorBytes(fileSize: fileSize),
              let footprint = measure(tensorBytes: sizes) else { return nil }
        return footprint.routing(routedExperts: experts, expertsPerToken: used, scaledBytes: scaledBytes)
    }
}

// MARK: - Local files

extension ExpertFootprint {

    /// First read of a local GGUF: enough for the architecture keys and `expert_count`.
    static let localProbeBytes = 8 << 20
    /// Second read, only for a mixture of experts: the tokenizer and the whole tensor table.
    static let localTableBytes = 64 << 20

    /// The header of a local GGUF with its tensor table when it is a mixture of experts, and the file size.
    static func localHeader(fileAt url: URL) -> (header: GGUFHeader, fileSize: UInt64)? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false)),
              let size = (attributes[.size] as? NSNumber)?.uint64Value, size > 0,
              let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let probe = try? handle.read(upToCount: localProbeBytes),
              let header = try? GGUFHeaderParser.parse(probe, readsTensorTable: true) else { return nil }
        guard (header.expertCount ?? 0) > 1, header.tensors == nil, probe.count < size else {
            return (header, size)
        }
        guard (try? handle.seek(toOffset: UInt64(probe.count))) != nil,
              let rest = try? handle.read(upToCount: localTableBytes - probe.count),
              let full = try? GGUFHeaderParser.parse(probe + rest, readsTensorTable: true) else { return (header, size) }
        return (full, size)
    }
}

extension Model {

    /// This GGUF with its expert footprint read from the file on disk, plus the size, layer count and KV shape a
    /// user-supplied file lacks; `nil` when it is not a GGUF on disk, is dense, or already carries the footprint.
    func withLocalExpertFootprint() -> Model? {
        guard format == .gguf, experts?.expertSizeMB == nil, let file = resolvedFileURL,
              FileManager.default.fileExists(atPath: file.path(percentEncoded: false)),
              let local = ExpertFootprint.localHeader(fileAt: file),
              let routing = ExpertFootprint.routing(header: local.header, fileSize: local.fileSize) else { return nil }
        let header = local.header
        // The header's per-layer cache only when the entry has no KV metadata of its own, so the two never mix.
        let cache = kvLayers == nil && kvHeads == 0 ? KVCacheLayout.derive(gguf: header) : nil
        return Model(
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
            recommendedTopP: recommendedTopP, thinkingByDefault: thinkingByDefault)
    }
}
