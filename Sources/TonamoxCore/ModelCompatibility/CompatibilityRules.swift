import Foundation

// MARK: - RuleInput

/// A snapshot plus the facts every rule derives from it, computed once.
struct RuleInput: Sendable {
    let source: RepoSnapshot
    let target: DevicePreset
    let weightFormat: DetectedFormat
    /// Tensor names from the weight map, else from the shipped files' headers; `nil` when neither was read.
    let tensorNames: [String]?
    /// Model quants only: adapters and auxiliary files (``artifact``) are never versions of the model.
    let quantGroups: [GGUFQuantGroup]
    let artifact: ArtifactClassification
    /// llama.cpp's per-layer cache from the GGUF header; `nil` for other formats and uniform headers.
    let ggufCache: GGUFCacheShape?
    /// The sample GGUF's expert footprint, from its tensor table and listed size; `nil` for dense models, other
    /// formats, or when the table was not read.
    let ggufExperts: GGUFExpertSample?

    init(snapshot: RepoSnapshot, target: DevicePreset) {
        source = snapshot
        self.target = target
        tensorNames = snapshot.liveWeightMap.map { Array($0.keys) } ?? snapshot.singleFileHeader?.tensorNames
        let classified = ModelArtifactClassifier.classify(snapshot)
        let excluded = Set(classified.excludedFiles.map(\.path))
        artifact = classified
        let detected = DetectedFormat.detect(snapshot)
        // The GGUF model next to an MLX draft is what chats, so the repo is judged by it.
        let isModelNextToDraft = detected == .mlx && classified.kind.isStandaloneModel
            && snapshot.configuration?.draftArchitecture != nil
        weightFormat = isModelNextToDraft ? .gguf : detected
        let groups = GGUFQuantGroup.groups(in: (snapshot.listing?.files ?? []).filter { !excluded.contains($0.path) })
            .map { $0.withLookupTable(Self.lookupTableBytes(of: $0, in: snapshot)) }
        quantGroups = groups
        ggufCache = weightFormat == .gguf ? snapshot.ggufMetadata.flatMap(KVCacheLayout.derive(gguf:)) : nil
        let sampleSize = snapshot.ggufSamplePath.flatMap { path in
            snapshot.listing?.files.first { $0.path == path }?.sizeBytes
        }
        ggufExperts = weightFormat == .gguf
            ? snapshot.ggufMetadata.flatMap { header in
                let group = groups.first { $0.paths.contains(snapshot.ggufSamplePath ?? "") }
                return GGUFExpertSample(header: header, fileBytes: sampleSize,
                                        isTableElsewhere: group.map { $0.isSplit && $0.lookupTableBytes != nil } ?? false)
            } : nil
    }

    /// A local GGUF file. The parsed magic already proves the format, so no repository listing is needed.
    init(localGGUF header: GGUFHeader, path: String, target: DevicePreset) {
        source = RepoSnapshot(repoID: path, ggufMetadata: header, ggufSamplePath: path)
        self.target = target
        weightFormat = .gguf
        tensorNames = nil
        quantGroups = []
        artifact = .standaloneModel
        ggufCache = KVCacheLayout.derive(gguf: header)
        ggufExperts = nil
    }

    /// The table of a split's last part, or of the sampled file. `nil`, counting it in full, when the group's own size
    /// is not known exactly.
    private static func lookupTableBytes(of group: GGUFQuantGroup, in snapshot: RepoSnapshot) -> Int64? {
        guard let header = snapshot.ggufMetadata, group.isComplete, group.totalBytes < .max else { return nil }
        func size(of path: String?) -> Int64? { snapshot.listing?.files.first { $0.path == path }?.sizeBytes }
        if let table = snapshot.lookupTableBytes[group.id], let holder = size(of: group.paths.last) {
            return GGUFLookupTable.bytesLeftInFile(table, architecture: header.architecture, holderBytes: holder)
        }
        guard let sample = snapshot.ggufSamplePath, group.paths.contains(sample), let holder = size(of: sample),
              holder > 0 else { return nil }
        return header.lookupTableBytes(fileSize: UInt64(holder))
    }

    var listing: HFRepoInfo? { source.listing }
    var files: [RepoFile] { source.listing?.files ?? [] }
    var settings: ModelConfigFacts? { source.configuration }
    var modelType: String? { settings?.modelType }
    var ggufMetadata: GGUFHeader? { source.ggufMetadata }
    var ggufArchitecture: String? { ggufMetadata?.architecture ?? listing?.ggufArchitecture }
    /// `__metadata__` of the safetensors file mlx-swift-lm hands to `sanitize(weights:metadata:)`.
    var safetensorsMetadata: [String: String]? { source.singleFileHeader?.metadata ?? source.weightMetadata }

    /// Top-level tensor-name prefix → tensor count.
    var tensorPrefixes: [String: Int] {
        (tensorNames ?? []).reduce(into: [:]) { counts, name in
            counts[name.split(separator: ".").first.map(String.init) ?? name, default: 0] += 1
        }
    }

    /// Vision-tower prefixes present in the weights (`vision_tower`, `visual`, …).
    var visionTowers: [String] {
        present(CompatibilityRules.visionTensorPrefixes)
    }

    /// The `prefixes` some tensor name starts with (as `prefix.`), in the given order.
    func present(_ prefixes: [String]) -> [String] {
        let names = tensorNames ?? []
        return prefixes.filter { prefix in names.contains { $0.hasPrefix(prefix + ".") } }
    }

    /// Whether the weights include a vision tower; `nil` when the tensor names are unknown.
    var hasVisionTensors: Bool? {
        tensorNames == nil ? nil : !visionTowers.isEmpty
    }

    /// Text or vision, as Tonamox would load it: vision only for a registered VLM type with vision weights.
    var inferredCategory: Model.Category? {
        switch weightFormat {
        case .gguf: return .text
        case .mlx:
            guard let modelType else { return nil }
            let isLLM = PinnedRuntimes.mlxLLMModelTypes.contains(modelType)
            let isVLM = PinnedRuntimes.mlxVLMModelTypes.contains(modelType)
            let vision = hasVisionTensors ?? (settings?.hasVisionConfig ?? false)
            if isVLM && (vision || !isLLM) { return .vision }
            return isLLM ? .text : nil
        default: return nil
        }
    }

    /// Bytes Tonamox would load: the weight-map files, else every top-level safetensors file.
    var safetensorsBytes: Int64? {
        let top = files.filter { $0.isSafetensors && $0.isTopLevel }
        let chosen: [RepoFile]
        if let weightMap = source.liveWeightMap {
            let referenced = Set(weightMap.values)
            chosen = files.filter { referenced.contains($0.path) }
        } else {
            chosen = weightFormat == .imageGeneration ? files.filter(\.isSafetensors) : top
        }
        let sizes = chosen.compactMap(\.sizeBytes)
        return sizes.isEmpty ? nil : sizes.saturatingSum()
    }

    /// Layers, KV heads and head width from the GGUF header or config.json. Values past these limits come from a
    /// corrupt or hostile file and count as unknown, so sizing never multiplies them.
    var layerCount: Int? {
        Self.plausible(weightFormat == .gguf ? ggufMetadata?.blockCount : settings?.numLayers, upTo: 4096)
    }
    /// For a GGUF with a per-layer cache, the sliding layers' heads and width (``ggufCache``).
    var kvHeadCount: Int? {
        let gguf = ggufCache?.kvHeads ?? ggufMetadata?.headCountKV
        return Self.plausible(weightFormat == .gguf ? gguf : settings?.kvHeads, upTo: 1024)
    }
    var headWidth: Int? {
        let gguf = ggufCache?.headDim ?? ggufMetadata?.headDimension
        return Self.plausible(weightFormat == .gguf ? gguf : settings?.headDim, upTo: 8192)
    }

    /// Cache per layer type: llama.cpp's from the GGUF header, else mlx-swift-lm's from `config.json`. The
    /// sliding-window VLMs in the pin (Gemma 3, Gemma 4, Mistral 3) prefill the whole prompt in one pass.
    var kvLayout: KVCacheLayout? {
        if weightFormat == .gguf { return ggufCache?.layout }
        guard let layout = settings?.kvLayers else { return nil }
        return inferredCategory == .vision ? layout.prefilledInOnePass() : layout
    }

    /// Experts read per token, from the safetensors headers' exact tensor sizes or the sample GGUF's tensor table;
    /// `nil` for dense models or when the sizes were not read.
    var moeRouting: ExpertRouting? {
        if weightFormat == .gguf {
            let group = source.ggufSamplePath.flatMap { path in quantGroups.first { $0.paths.contains(path) } }
            return ggufExperts?.routing(bytesInMemory: group?.bytesInMemory)
        }
        guard weightFormat == .mlx, let experts = settings?.routedExperts, let perToken = settings?.expertsPerToken,
              let bytes = source.tensorBytes, !bytes.isEmpty else { return nil }
        return ExpertRouting.measure(tensorBytes: bytes, routedExperts: experts, expertsPerToken: perToken)
    }

    static func plausible(_ value: Int?, upTo limit: Int) -> Int? {
        value.flatMap { (1...limit).contains($0) ? $0 : nil }
    }

    var trainedContext: Int? {
        switch weightFormat {
        case .gguf: ggufMetadata?.contextLength ?? listing?.ggufContextLength
        case .imageGeneration: nil
        default: settings?.contextLength
        }
    }
}

// MARK: - GGUFExpertSample

/// The expert footprint of the one GGUF whose header was read. Other quants of the repo are assumed to keep the same
/// expert share of their bytes: a larger quant quantizes its experts relatively more, so its resident part comes out
/// overstated, the safe side.
struct GGUFExpertSample: Sendable, Equatable {
    let footprint: ExpertFootprint
    let routedExperts: Int
    let expertsPerToken: Int

    /// `nil`, so every expert counts as loaded, for part 1 of a split that leaves tensors in the other parts: its share
    /// of experts is not the model's. Only the lookup table may be elsewhere (`isTableElsewhere`).
    init?(header: GGUFHeader, fileBytes: Int64?, isTableElsewhere: Bool = false) {
        let known = header.tensorCount.addingReportingOverflow(isTableElsewhere ? 1 : 0)
        guard (header.splitCount ?? 0) <= 1
                || (!known.overflow && header.splitTensorCount.flatMap(UInt64.init(exactly:)) == known.partialValue)
        else { return nil }
        guard let experts = header.expertCount, experts > 1, let used = header.expertUsedCount,
              let fileBytes, fileBytes > 0,
              let sizes = header.tensors?.tensorBytes(fileSize: UInt64(fileBytes)),
              let measured = ExpertFootprint.measure(
                tensorBytes: sizes, lookupTableBytes: header.lookupTableBytes(fileSize: UInt64(fileBytes)) ?? 0)
        else { return nil }
        footprint = measured
        routedExperts = experts
        expertsPerToken = used
    }

    /// Routing for a quant with these ``GGUFQuantGroup/bytesInMemory``; `nil` = the sample itself.
    func routing(bytesInMemory: Int64?) -> ExpertRouting? {
        footprint.routing(routedExperts: routedExperts, expertsPerToken: expertsPerToken, scaledBytes: bytesInMemory)
    }
}

// MARK: - CompatibilityRule

/// One check. Rules are pure functions of the fetched snapshot and the target device.
public struct CompatibilityRule: Sendable {
    public let id: String
    public let summary: String
    let evaluate: @Sendable (RuleInput) -> [CompatibilityFinding]

    /// The rule's findings, each stamped with ``id``.
    func findings(for input: RuleInput) -> [CompatibilityFinding] {
        evaluate(input).map { $0.stamped(id) }
    }
}

// MARK: - CompatibilityRules

/// The rule set and the tables it reads. Evidence for each table is next to it.
public enum CompatibilityRules {

    public static let all: [CompatibilityRule] = [
        formatRule, generativeRule, mlxConfigRule, mlxModelTypeRule, weightPrefixRule, textOnlyTowerRule,
        extraSafetensorsRule, visionWeightsRule, ropeRule, tokenizerRule, ggufChipRule, ggufArchitectureRule,
        ggufShardRule, ggufHeaderRule, ggufProjectorRule, imageGenerationRule, licenseRule, contextRule,
    ]

    // MARK: Tables

    /// Pipelines that do not generate text.
    static let nonGenerativePipelines: Set<String> = [
        "fill-mask", "feature-extraction", "sentence-similarity", "zero-shot-image-classification",
        "image-classification", "text-classification", "token-classification", "zero-shot-classification",
        "question-answering", "image-feature-extraction", "object-detection", "image-segmentation",
        "depth-estimation", "audio-classification", "automatic-speech-recognition", "text-to-speech",
        "text-to-audio", "zero-shot-object-detection", "mask-generation", "video-classification",
        "table-question-answering", "tabular-classification", "tabular-regression", "text-ranking",
        "keypoint-detection", "voice-activity-detection",
    ]

    /// transformers heads that classify, embed or fill masks instead of generating.
    static let nonGenerativeArchitectureSuffixes = [
        "ForMaskedLM", "ForSequenceClassification", "ForTokenClassification", "ForQuestionAnswering",
        "ForImageClassification", "ForMultipleChoice", "ForNextSentencePrediction", "ForPreTraining",
        "ForZeroShotImageClassification", "ForAudioClassification", "ForCTC",
    ]

    /// Encoder-only / dual-encoder model types.
    static let encoderModelTypes: Set<String> = [
        "bert", "distilbert", "roberta", "xlm-roberta", "deberta", "deberta-v2", "electra", "albert", "mpnet",
        "camembert", "modernbert", "nomic_bert", "siglip", "siglip2", "clip", "vit", "dinov2",
    ]

    /// Top-level tensor prefixes that hold a vision tower or projector.
    static let visionTensorPrefixes = [
        "vision_tower", "visual", "vision_model", "vision_encoder", "multi_modal_projector", "mm_projector",
        "model.visual", "model.vision_tower", "model.vision_model", "model.vision_encoder",
        "model.multi_modal_projector",
    ]

    /// Audio towers and multimodal embedders (Gemma 3n / Gemma 4 layout).
    static let auxiliaryTowerPrefixes = [
        "audio_tower", "embed_audio", "embed_vision", "model.audio_tower", "model.embed_audio", "model.embed_vision",
    ]

    /// Tags Hugging Face puts on embedding models, whatever their `pipeline_tag` says.
    static let embeddingTags: Set<String> = ["sentence-transformers", "sentence-similarity", "feature-extraction"]

    /// Model types whose pinned `sanitize` accepts only some top-level prefixes.
    static let weightPrefixPolicies: [String: WeightPrefixPolicy] = {
        let qwen35 = WeightPrefixPolicy(
            handledPrefixes: ["language_model", "model", "lm_head", "vision_tower", "mtp"],
            evidence: "mlx-swift-lm 3.31.3: the qwen3_5 LLM sanitize (MLXLLM/Models/Qwen35.swift) drops "
                + "`vision_tower.*` / `model.visual.*`, filters `mtp.` and prefixes the rest with `language_model.`; "
                + "the VLM sanitize (MLXVLM/Models/Qwen35.swift) only renames `model.visual` → `vision_tower`. "
                + "Any other prefix stays unmatched and `update(parameters:verify: [.all])` throws.",
            mlxFormatVisionPrefixes: ["language_model", "vision_tower"],
            mlxFormatEvidence: "mlx-swift-lm 3.31.3: the VLM `sanitize(weights:metadata:)` (MLXVLM/Models/Qwen35.swift) "
                + "returns weights whose safetensors `__metadata__.format` is `mlx` unchanged, and the model's only "
                + "children are `vision_tower` and `language_model`, so any other prefix fails "
                + "`update(parameters:verify: [.all])`.")
        return ["qwen3_5": qwen35, "qwen3_5_moe": qwen35]
    }()

    /// Model types whose pinned configuration also reads `rope_parameters` (the rest read only `rope_scaling`).
    static let ropeParametersModelTypes: Set<String> = [
        "gemma4", "gemma4_text", "lfm2", "lfm2_moe", "mistral3", "qwen3_5", "qwen3_5_moe", "qwen3_5_text", "glm_ocr",
    ]

    /// SPDX-style ids with use-based or community terms worth reading before shipping.
    static let restrictedLicenses: Set<String> = [
        "openrail", "openrail++", "creativeml-openrail-m", "bigscience-openrail-m", "bigscience-bloom-rail-1.0",
        "bigcode-openrail-m", "llama2", "llama3", "llama3.1", "llama3.2", "llama3.3", "llama4", "gemma",
        "deepseek", "tongyi-qianwen", "apple-amlr", "cc-by-sa-4.0", "gpl-3.0", "agpl-3.0",
    ]

    // MARK: Format

    static let formatRule = CompatibilityRule(
        id: "format", summary: "MLX safetensors or GGUF; anything else is not loadable"
    ) { input in
        let target = input.target
        switch input.weightFormat {
        case .mlx:
            var found = [CompatibilityFinding.info(.mlxWeights(runtime: PinnedRuntimes.mlxSwiftLMVersion), on: target)]
            if input.files.contains(where: { $0.isGGUF && $0.isTopLevel }) {
                found.append(.caveat(.alsoShipsGGUF, on: target))
            }
            return found
        case .gguf:
            return [.info(.ggufWeights(build: PinnedRuntimes.llamaCppBuild), on: target)]
        case .imageGeneration:
            return [.info(.imageGenerationPipeline(pipeline: input.listing?.pipelineTag ?? "diffusers"), on: target)]
        case .unconvertedSafetensors:
            return [.blocker(.notMLXConversion(safetensorsBytes: input.safetensorsBytes,
                                               quantMethod: input.settings?.foreignQuantMethod), on: target)]
        case .noWeights:
            let kinds = Set(input.files.map { ($0.path as NSString).pathExtension.lowercased() })
                .intersection(["bin", "pt", "pth", "ckpt", "onnx", "h5", "msgpack", "mlmodel", "mlpackage", "tflite"])
                .sorted()
            return [.blocker(.noLoadableWeights(extensions: kinds), on: target)]
        case .unknown:
            return []
        }
    }

    // MARK: Generative

    static let generativeRule = CompatibilityRule(
        id: "generative", summary: "Pipeline, head and model type must generate text"
    ) { input in
        var reasons: [NonGenerativeReason] = []
        if let pipeline = input.listing?.pipelineTag, nonGenerativePipelines.contains(pipeline) {
            reasons.append(.pipeline(pipeline))
        }
        let heads = (input.settings?.architectures ?? []).filter { name in
            nonGenerativeArchitectureSuffixes.contains { name.hasSuffix($0) }
        }
        if !heads.isEmpty { reasons.append(.architectures(heads)) }
        if let type = input.modelType, encoderModelTypes.contains(type) {
            reasons.append(.encoderModelType(type))
        }
        let tags = input.listing?.tags ?? []
        let embeddingMarks = embeddingTags.intersection(tags).sorted()
        if !embeddingMarks.isEmpty { reasons.append(.embeddingTags(embeddingMarks)) }
        let names = [input.source.repoID] + tags.filter { $0.hasPrefix("base_model:") }
        if let named = names.first(where: { $0.lowercased().contains("embedding") }) {
            reasons.append(.embeddingName(named))
        }
        guard !reasons.isEmpty else { return [] }
        return [.blocker(.notGenerative(reasons), on: input.target)]
    }
}

// MARK: - CompatibilityRules: MLX

extension CompatibilityRules {

    static let mlxConfigRule = CompatibilityRule(
        id: "mlx.config", summary: "An MLX repo needs a readable config.json with model_type"
    ) { input in
        guard input.weightFormat == .mlx else { return [] }
        let target = input.target
        if let problem = input.source.problem(for: .config) {
            return [.caveat(.configUnreadable(problem), on: target)]
        }
        guard let config = input.settings else { return [.blocker(.noConfig, on: target)] }
        var found: [CompatibilityFinding] = []
        if config.modelType == nil { found.append(.blocker(.noModelType, on: target)) }
        if let method = config.foreignQuantMethod { found.append(.caveat(.foreignQuantizer(method: method), on: target)) }
        if let bits = config.quantizationBits { found.append(.info(.mlxQuantization(bits: bits), on: target)) }
        return found
    }

    static let mlxModelTypeRule = CompatibilityRule(
        id: "mlx.model-type", summary: "model_type must be in the pinned LLM or VLM registry"
    ) { input in
        guard [.mlx, .unconvertedSafetensors, .noWeights].contains(input.weightFormat),
              let type = input.modelType else { return [] }
        let isLLM = PinnedRuntimes.mlxLLMModelTypes.contains(type)
        let isVLM = PinnedRuntimes.mlxVLMModelTypes.contains(type)
        let version = PinnedRuntimes.mlxSwiftLMVersion
        if isLLM || isVLM {
            return [.info(.modelTypeRegistered(modelType: type, llm: isLLM, vlm: isVLM, runtime: version), on: input.target)]
        }
        let text = input.settings?.textModelType.flatMap {
            PinnedRuntimes.mlxLLMModelTypes.contains($0) || PinnedRuntimes.mlxVLMModelTypes.contains($0) ? $0 : nil
        }
        return [.blocker(.modelTypeUnsupported(modelType: type, runtime: version, registeredTextType: text),
                         on: input.target)]
    }

    static let weightPrefixRule = CompatibilityRule(
        id: "mlx.weight-prefixes", summary: "Tensor prefixes must be ones the pinned sanitize maps"
    ) { input in
        guard input.weightFormat == .mlx, let type = input.modelType,
              let mapping = weightPrefixPolicies[type], input.tensorNames != nil else { return [] }
        let preconverted = input.inferredCategory == .vision
            && input.safetensorsMetadata?["format"]?.lowercased() == "mlx"
        let handled = preconverted ? mapping.mlxFormatVisionPrefixes : mapping.handledPrefixes
        let unhandled = input.tensorPrefixes.filter { !handled.contains($0.key) }
            .sorted { $0.key < $1.key }
        guard !unhandled.isEmpty else { return [] }
        let prefixes = unhandled.map { TensorPrefixCount(name: $0.key, tensors: $0.value) }
        return [.blocker(.unmappedWeightPrefixes(prefixes, modelType: type,
                                                 evidence: preconverted ? mapping.mlxFormatEvidence : mapping.evidence),
                         on: input.target)]
    }

    /// True when the first shard's `__metadata__` could change the prefix verdict of a sharded repo, so the
    /// checker spends a header read on it only then. The device does not affect the category.
    static func verdictDependsOnWeightMetadata(_ snapshot: RepoSnapshot) -> Bool {
        guard snapshot.liveWeightMap != nil, let type = snapshot.configuration?.modelType,
              let mapping = weightPrefixPolicies[type] else { return false }
        let input = RuleInput(snapshot: snapshot, target: .mac32GB)
        guard input.weightFormat == .mlx, input.inferredCategory == .vision else { return false }
        let prefixes = Set(input.tensorPrefixes.keys)
        return prefixes.isSubset(of: mapping.handledPrefixes) && !prefixes.isSubset(of: mapping.mlxFormatVisionPrefixes)
    }

    static let textOnlyTowerRule = CompatibilityRule(
        id: "mlx.towers", summary: "A type registered only as an LLM cannot load vision or audio towers"
    ) { input in
        guard input.weightFormat == .mlx, let type = input.modelType,
              PinnedRuntimes.mlxLLMModelTypes.contains(type), !PinnedRuntimes.mlxVLMModelTypes.contains(type),
              input.tensorNames != nil else { return [] }
        let towers = input.present(visionTensorPrefixes + auxiliaryTowerPrefixes)
        guard !towers.isEmpty else { return [] }
        let names = input.tensorNames ?? []
        let counts = towers.map { prefix in
            TensorPrefixCount(name: prefix, tensors: names.filter { $0.hasPrefix(prefix + ".") }.count)
        }
        return [.blocker(.unloadableTowers(counts, modelType: type, runtime: PinnedRuntimes.mlxSwiftLMVersion),
                         on: input.target)]
    }

    static let extraSafetensorsRule = CompatibilityRule(
        id: "mlx.extra-safetensors", summary: "Every downloaded *.safetensors must belong to the weight map"
    ) { input in
        guard input.weightFormat == .mlx, let weightMap = input.source.weightMap else { return [] }
        let referenced = Set(weightMap.values)
        let target = input.target
        if input.source.isWeightMapStale {
            return [.caveat(.staleWeightIndex(referenced: Array(referenced.sorted().prefix(3))), on: target)]
        }
        let present = Set(input.files.map(\.path))
        var found: [CompatibilityFinding] = []
        let extras = input.files.filter { $0.isSafetensors && $0.isTopLevel && !referenced.contains($0.path) }
        if !extras.isEmpty {
            let counts = input.source.extraTensorCounts
            let files = extras.map { TensorPrefixCount(name: $0.path, tensors: counts[$0.path]) }
            found.append(.blocker(.extraSafetensors(files), on: target))
        }
        let missing = referenced.subtracting(present).sorted()
        if !missing.isEmpty {
            found.append(.blocker(.weightMapMissingFiles(shown: Array(missing.prefix(5)), total: missing.count), on: target))
        }
        if referenced.contains(where: { $0.contains("/") }) {
            found.append(.blocker(.weightsInSubfolder, on: target))
        }
        return found
    }

    static let visionWeightsRule = CompatibilityRule(
        id: "mlx.category", summary: "Vision only for a registered VLM type that ships vision weights"
    ) { input in
        guard input.weightFormat == .mlx, let type = input.modelType else { return [] }
        let isLLM = PinnedRuntimes.mlxLLMModelTypes.contains(type)
        let isVLM = PinnedRuntimes.mlxVLMModelTypes.contains(type)
        guard isLLM || isVLM else { return [] }
        switch (input.hasVisionTensors, isVLM, isLLM) {
        case (true?, true, _):
            return [.info(.visionModel(modelType: type, towers: input.visionTowers), on: input.target)]
        case (false?, true, false):
            return [.blocker(.visionTypeWithoutVisionWeights(modelType: type), on: input.target)]
        case (nil, true, _):
            return [.caveat(.visionWeightsUnverified, on: input.target)]
        case (_, false, _), (false?, true, true):
            return [.info(.textModel, on: input.target)]
        }
    }

    static let ropeRule = CompatibilityRule(
        id: "mlx.rope", summary: "rope_scaling must be a type RoPEUtils implements"
    ) { input in
        guard input.weightFormat == .mlx, let config = input.settings, let type = config.modelType,
              let rope = config.ropeType,
              config.ropeSource == "rope_scaling" || ropeParametersModelTypes.contains(type) else { return [] }
        if type == "llama" || type == "mistral" {
            guard config.ropeKeys.contains("factor"), ["linear", "llama3"].contains(rope) else {
                return [.blocker(.ropeRejected(ropeType: rope), on: input.target)]
            }
            return []
        }
        guard PinnedRuntimes.mlxRopeModelTypes.contains(type) else { return [] }
        guard PinnedRuntimes.mlxRopeTypes.contains(rope) else {
            return [.blocker(.ropeUnsupported(ropeType: rope, supported: PinnedRuntimes.mlxRopeTypes.sorted()),
                             on: input.target)]
        }
        if rope == "longrope" {
            let required = ["original_max_position_embeddings", "short_factor", "long_factor"]
            let missing = required.filter { !config.ropeKeys.contains($0) }
            guard missing.isEmpty else {
                return [.blocker(.longropeIncomplete(missing: missing, required: required), on: input.target)]
            }
            return [.info(.longropeComplete(required: required), on: input.target)]
        }
        return []
    }

    static let tokenizerRule = CompatibilityRule(
        id: "mlx.tokenizer", summary: "An MLX repo needs tokenizer files"
    ) { input in
        guard input.weightFormat == .mlx else { return [] }
        let names = Set(input.files.filter(\.isTopLevel).map(\.path))
        guard names.isDisjoint(with: ["tokenizer.json", "tokenizer.model", "tokenizer_config.json"]) else { return [] }
        return [.caveat(.noTokenizer, on: input.target)]
    }
}

// MARK: - CompatibilityRules: GGUF

extension CompatibilityRules {

    static let ggufChipRule = CompatibilityRule(
        id: "gguf.chip", summary: "the device's chip must run the pinned llama.cpp"
    ) { input in
        guard input.weightFormat == .gguf, !input.target.runsGGUF else { return [] }
        return [.blocker(.ggufNeedsNewerChip, on: input.target)]
    }

    static let ggufArchitectureRule = CompatibilityRule(
        id: "gguf.architecture", summary: "general.architecture must be known to the pinned llama.cpp"
    ) { input in
        guard input.weightFormat == .gguf, let arch = input.ggufArchitecture else { return [] }
        return ggufArchitectureFindings(arch, target: input.target)
    }

    /// `later` is a parameter so tests can cover the milestone branch while the pinned table is empty.
    static func ggufArchitectureFindings(
        _ arch: String, target: DevicePreset = .mac32GB,
        later laterArchitectures: [String: LlamaCppMilestone] = PinnedRuntimes.laterLlamaCppArchitectures
    ) -> [CompatibilityFinding] {
        let build = PinnedRuntimes.llamaCppBuild
        if let later = laterArchitectures[arch] {
            return [.blocker(.architectureNeedsLaterBuild(architecture: arch, build: later.build, date: later.date,
                                                          change: later.change, pinned: build), on: target)]
        }
        if arch == "clip" { return [.blocker(.visionProjectorOnly, on: target)] }
        guard PinnedRuntimes.llamaCppArchitectures.contains(arch) else {
            return [.blocker(.architectureUnknown(architecture: arch, build: build), on: target)]
        }
        if let reason = PinnedRuntimes.llamaCppNonChatArchitectures[arch] {
            return [.blocker(.notChatArchitecture(architecture: arch, reason: reason), on: target)]
        }
        return [.info(.architectureKnown(architecture: arch, build: build), on: target)]
    }

    static let ggufShardRule = CompatibilityRule(
        id: "gguf.shards", summary: "A split GGUF needs every part listed in the repo"
    ) { input in
        guard input.weightFormat == .gguf else { return [] }
        let incomplete = input.quantGroups.filter { !$0.isComplete }
        guard !incomplete.isEmpty else { return [] }
        let labels = incomplete.map { $0.variant ?? $0.firstPath }
        if incomplete.count == input.quantGroups.count {
            return [.blocker(.everyQuantSplit(labels: labels), on: input.target)]
        }
        return [.caveat(.splitQuantsUnusable(labels: labels), on: input.target)]
    }

    static let ggufHeaderRule = CompatibilityRule(
        id: "gguf.header", summary: "Report how much of the GGUF header was read"
    ) { input in
        guard input.weightFormat == .gguf else { return [] }
        if let problem = input.source.problem(for: .ggufHeader) {
            return [.caveat(.ggufHeaderUnreadable(problem, listedArchitecture: input.listing?.ggufArchitecture),
                            on: input.target)]
        }
        guard let header = input.ggufMetadata else { return [] }
        let sample = input.source.ggufSamplePath
        guard header.isComplete else {
            return [.info(.ggufHeaderPartial(keysRead: header.metadata.count, keysDeclared: header.declaredKeyCount,
                                             sample: sample, version: header.version, tensors: header.tensorCount),
                          on: input.target)]
        }
        return [.info(.ggufHeaderRead(keys: header.metadata.count, sample: sample, version: header.version,
                                      tensors: header.tensorCount), on: input.target)]
    }

    static let ggufProjectorRule = CompatibilityRule(
        id: "gguf.projector", summary: "mmproj projectors are not used"
    ) { input in
        guard input.weightFormat == .gguf, input.files.contains(where: { $0.isGGUF && $0.isProjector }) else { return [] }
        return [.info(.projectorIgnored, on: input.target)]
    }
}

// MARK: - CompatibilityRules: Image generation, license and context

extension CompatibilityRules {

    static let imageGenerationRule = CompatibilityRule(
        id: "imagegen",
        summary: "Diffusion repos: Core ML Stable Diffusion through TonamoxImageGen's inspector; FLUX via mflux on macOS"
    ) { input in
        guard input.weightFormat == .imageGeneration else { return [] }
        guard input.target.platform == .macOS else { return [.blocker(.imageGenerationNotOnIPhone, on: input.target)] }
        return [.caveat(.mfluxUnverified, on: input.target)]
    }

    // MARK: License & context

    static let licenseRule = CompatibilityRule(
        id: "license", summary: "Gating, missing and restrictive licenses"
    ) { input in
        guard let listing = input.listing else { return [] }
        let target = input.target
        var found: [CompatibilityFinding] = []
        if let mode = listing.gatedMode { found.append(.caveat(.gated(mode: mode), on: target)) }
        guard let license = listing.licenseID?.lowercased() else {
            found.append(.caveat(.noLicense, on: target))
            return found
        }
        let link = listing.licenseLink.map { absoluteLicenseLink($0, repoID: listing.repoID) }
        if license.contains("-nc") || license.contains("noncommercial") || license.contains("non-commercial") {
            found.append(.caveat(.nonCommercialLicense(id: license), on: target))
        } else if license == "other" {
            found.append(.caveat(.customLicense(name: listing.licenseName, link: link), on: target))
        } else if restrictedLicenses.contains(license) {
            found.append(.caveat(.restrictedLicense(id: license, link: link), on: target))
        } else {
            found.append(.info(.license(id: license), on: target))
        }
        return found
    }

    static let contextRule = CompatibilityRule(
        id: "context", summary: "Short trained contexts become maxContextLength"
    ) { input in
        guard let context = input.trainedContext, context < CatalogEntry.contextCeiling else { return [] }
        if context < 4096 { return [.caveat(.shortContext(tokens: context), on: input.target)] }
        return [.info(.trainedContext(tokens: context), on: input.target)]
    }

    // MARK: Helpers

    /// Model cards often give `license_link: LICENSE`; resolve it against the repo so it can be opened.
    static func absoluteLicenseLink(_ link: String, repoID: String) -> String {
        guard URL(string: link)?.scheme == nil else { return link }
        var path = Substring(link)
        while path.hasPrefix("./") { path = path.dropFirst(2) }
        while path.hasPrefix("/") { path = path.dropFirst() }
        return "https://huggingface.co/\(repoID)/blob/main/\(path)"
    }
}

/// Which top-level tensor prefixes a model type's pinned `sanitize` can map.
struct WeightPrefixPolicy: Sendable {
    let handledPrefixes: Set<String>
    let evidence: String
    /// What the VLM route accepts when the weights are already in MLX layout (`__metadata__.format` = `mlx`).
    let mlxFormatVisionPrefixes: Set<String>
    let mlxFormatEvidence: String
}
