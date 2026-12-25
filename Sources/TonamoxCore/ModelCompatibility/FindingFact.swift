import Foundation

// MARK: - FindingFact

/// What a checker finding says, as typed values, so an interface can word it in its own language. Core's English
/// ``CompatibilityFinding/title`` and ``CompatibilityFinding/detail`` are rendered from it
/// (``englishTitle(on:)``, ``englishDetail(on:)``). New cases may be added in minor releases.
public enum FindingFact: Sendable, Equatable {
    // MARK: Repository and catalog entry

    /// The repository listing could not be read; `nil` when no response said why.
    case repositoryUnreadable(FetchProblem?)
    /// The suggested GGUF sits in a subfolder of the repo.
    case quantInSubfolder(path: String)

    // MARK: Fit

    /// Unconverted weights, sized before any conversion.
    case sizeAsShipped(FitEstimate)
    /// How the weights (MLX, image pipeline) or the recommended GGUF version fit; `tally` counts the GGUF versions.
    case fit(FitSubject, FitEstimate, tally: VersionTally?)
    /// The recommended GGUF version has 1 or 2 bits per weight: none of 3 bits or more loads fully.
    case lowBitVersion(bits: Int)
    /// No GGUF version loads on the target.
    case noVersionFits(SmallestVersion)

    // MARK: Artifact

    /// Every GGUF is an auxiliary file of one `role`.
    case auxiliaryOnly(AuxiliaryArtifact, files: [String])
    /// The weights are a speculative-decoding draft model (`architectures` in `config.json`); `target` is the model it
    /// drafts for, when the card says.
    case draftModel(architecture: String, target: String?)
    /// A signal points at an adapter, but no file header confirms it.
    case possibleAdapter(signal: ArtifactSignal?, evidence: String?)
    /// Files kept out of the version list (other than projectors and draft heads).
    case filesNotVersions([ExcludedArtifactFile])
    case draftHeadsIgnored([ExcludedArtifactFile])
    /// Only the name says adapter.
    case probableAdapter(base: String?, evidence: String?)
    case adapter(base: String?, signal: ArtifactSignal?, evidence: String?)

    // MARK: Layout

    case kvSlidingWindow(KVGrowth)
    /// llama.cpp sizes sliding-window layers for the whole context too.
    case kvFullSize(KVFullSize)
    /// `activeGB` is what one token reads; `decode` is the fit whose decode range applies, if any.
    case mixtureOfExperts(expertsPerToken: Int, routedExperts: Int, activeGB: Double, decode: FitEstimate?)

    // MARK: Format and generation

    case mlxWeights(runtime: String)
    case alsoShipsGGUF
    case ggufWeights(build: String)
    case imageGenerationPipeline(pipeline: String)
    case notMLXConversion(safetensorsBytes: Int64?, quantMethod: String?)
    /// `extensions` are the non-MLX weight file extensions shipped (`bin`, `onnx`…), sorted; empty for none.
    case noLoadableWeights(extensions: [String])
    case notGenerative([NonGenerativeReason])

    // MARK: MLX

    case configUnreadable(FetchProblem)
    case noConfig
    case noModelType
    case foreignQuantizer(method: String)
    case mlxQuantization(bits: Int)
    case modelTypeRegistered(modelType: String, llm: Bool, vlm: Bool, runtime: String)
    /// `registeredTextType` is a registered `text_config.model_type`, when there is one.
    case modelTypeUnsupported(modelType: String, runtime: String, registeredTextType: String?)
    /// `evidence` is the pinned source the policy cites (English; a fixed set per model type).
    case unmappedWeightPrefixes([TensorPrefixCount], modelType: String, evidence: String)
    case unloadableTowers([TensorPrefixCount], modelType: String, runtime: String)
    /// `referenced` holds up to three files the index names.
    case staleWeightIndex(referenced: [String])
    case extraSafetensors([TensorPrefixCount])
    /// `shown` holds up to five of the `total` missing files.
    case weightMapMissingFiles(shown: [String], total: Int)
    case weightsInSubfolder
    case visionModel(modelType: String, towers: [String])
    case visionTypeWithoutVisionWeights(modelType: String)
    case visionWeightsUnverified
    case textModel
    case ropeRejected(ropeType: String)
    case ropeUnsupported(ropeType: String, supported: [String])
    case longropeIncomplete(missing: [String], required: [String])
    case longropeComplete(required: [String])
    case noTokenizer

    // MARK: GGUF

    /// The target's chip cannot run the bundled llama.cpp (``DevicePreset/runsGGUF``).
    case ggufNeedsNewerChip
    case architectureNeedsLaterBuild(architecture: String, build: String, date: String, change: String, pinned: String)
    case visionProjectorOnly
    case architectureUnknown(architecture: String, build: String)
    /// `reason` is the pinned table's English phrase (``PinnedRuntimes``), a fixed set.
    case notChatArchitecture(architecture: String, reason: String)
    case architectureKnown(architecture: String, build: String)
    /// Every quant is a split the repo does not list whole.
    case everyQuantSplit(labels: [String])
    /// Some quants are; complete splits are not among them.
    case splitQuantsUnusable(labels: [String])
    /// `listedArchitecture` is Hugging Face's own summary, used instead of the header.
    case ggufHeaderUnreadable(FetchProblem, listedArchitecture: String?)
    /// `sample` is the file read; `nil` when unknown.
    case ggufHeaderPartial(keysRead: Int, keysDeclared: UInt64, sample: String?, version: UInt32, tensors: UInt64)
    case ggufHeaderRead(keys: Int, sample: String?, version: UInt32, tensors: UInt64)
    case projectorIgnored

    // MARK: Image generation, license, context

    case imageGenerationNotOnIPhone
    case mfluxUnverified
    case gated(mode: String)
    case noLicense
    case nonCommercialLicense(id: String)
    /// `link` is absolute.
    case customLicense(name: String?, link: String?)
    case restrictedLicense(id: String, link: String?)
    case license(id: String)
    case shortContext(tokens: Int)
    case trainedContext(tokens: Int)

    /// What a `fit` finding's title says; `nil` for every other fact.
    public var fitVerdict: FitVerdict? {
        switch self {
        case .sizeAsShipped: .sizeAsShipped
        case .noVersionFits(let smallest): smallest.needsLayerStreaming ? .layerStreamingOff : .tooLarge
        case .fit(_, let estimate, let tally): Self.verdict(estimate, tally: tally)
        default: nil
        }
    }

    static func verdict(_ estimate: FitEstimate, tally: VersionTally?) -> FitVerdict {
        if estimate.expertOffload != nil { return .fitsWithExpertOffload }
        switch estimate.rating {
        case .tooLarge where estimate.needsLayerStreaming: return .layerStreamingOff
        case .tooLarge: return .tooLarge
        case .streamingRequired: return .layerStreamingOnly
        case .marginal: return .tight
        case .good, .excellent:
            return tally.map { .versionsFit(fitting: $0.loading, total: $0.total) } ?? .fits
        }
    }

    static func severity(of verdict: FitVerdict) -> FindingSeverity {
        switch verdict {
        case .tooLarge, .layerStreamingOff: .blocker
        case .layerStreamingOnly, .tight, .fitsWithExpertOffload: .caveat
        case .sizeAsShipped, .fits, .versionsFit: .info
        }
    }
}

// MARK: - Values

/// Whose fit a `fit` finding reports.
public enum FitSubject: Sendable, Equatable {
    /// The MLX weights or image pipeline.
    case weights
    /// The recommended GGUF version, by quant label or path.
    case recommendedVersion(String)
}

/// How many GGUF versions load, and how.
public struct VersionTally: Sendable, Equatable {
    /// Versions that load fully (without expert offload).
    public let loading: Int
    public let total: Int
    /// No split version is among the ones counted.
    public let singleFileOnly: Bool
    public let expertOffload: Int
    public let streaming: Int
    /// Versions only layer streaming would run, which the target does not offer.
    public let layerStreamingOff: Int
}

/// The smallest GGUF version when none fits.
public struct SmallestVersion: Sendable, Equatable {
    /// Quant label or path; `nil` when no version is known.
    public let name: String?
    public let requiredGB: Double?
    public let singleFileOnly: Bool
    public let needsLayerStreaming: Bool
}

/// A top-level tensor prefix (or a file) and how many tensors it holds; `nil` when not counted.
public struct TensorPrefixCount: Sendable, Equatable {
    public let name: String
    public let tensors: Int?
}

/// Why a repo does not generate text.
public enum NonGenerativeReason: Sendable, Equatable {
    case pipeline(String)
    case architectures([String])
    case encoderModelType(String)
    case embeddingTags([String])
    /// The repo id or a `base_model:` tag names an embedding model.
    case embeddingName(String)
}

/// A KV cache with sliding-window or recurrent layers, sampled at ``sampleContext`` tokens.
public struct KVGrowth: Sendable, Equatable {
    public let fullAttentionLayers: Int
    public let layers: Int
    public let slidingLayers: Int
    public let slidingWindow: Int
    /// Tokens per prefill chunk; `nil` when the runtime prefills the whole prompt in one pass.
    public let prefillStep: Int?
    public let recurrentLayers: Int
    public let recurrentStateBytes: Int
    /// Index keys cached per token beside K and V; `nil` when none.
    public let indexerBytesPerToken: Int?
    public let sampleContext: Int
    public let peakBytes: Double
    public let decodingBytes: Double
    /// Cache if every layer kept the whole context.
    public let uniformBytes: Double

    /// Sliding layers hold the whole prompt until decoding starts.
    public var growsOnlyOnceDecoding: Bool { slidingLayers > 0 && prefillStep == nil }
}

/// llama.cpp's full-size sliding-window cache, sampled at ``sampleContext`` tokens.
public struct KVFullSize: Sendable, Equatable {
    public let fullAttentionLayers: Int
    public let globalHeads: Int
    public let globalWidth: Int
    public let slidingLayers: Int
    public let heads: Int
    public let width: Int
    public let layers: Int
    public let cachedLayers: Int
    /// Convolution state of a model without recurrent layers; `nil` when none.
    public let convolutionStateBytes: Int?
    public let sampleContext: Int
    public let sampledBytes: Double
    /// The cache with every layer at the header's heads × width; `nil` when the header does not give them.
    public let uniform: UniformKV?

    public struct UniformKV: Sendable, Equatable {
        public let bytes: Double
        public let heads: Int
        public let width: Int
    }
}

// MARK: - English

extension FindingFact {
    /// Core's English title on `target`.
    public func englishTitle(on target: DevicePreset) -> String {
        let device = target.displayName
        switch self {
        case .repositoryUnreadable(let problem):
            switch problem?.statusCode {
            case 404?: return "Repository not found"
            case 401?, 403?: return "Repository is private or needs a token"
            case HuggingFaceRateLimit.statusCode?: return "Hugging Face is limiting requests"
            default: return "Could not reach Hugging Face"
            }
        case .quantInSubfolder: return "Suggested quant sits in a subfolder"
        case .lowBitVersion(let bits): return "\(bits)-bit version: much lower quality"
        case .sizeAsShipped: return "Size as shipped"
        case .fit, .noVersionFits:
            switch fitVerdict {
            case .fitsWithExpertOffload?: return "Fits with expert offload on \(device)"
            case .layerStreamingOff?: return "Won't run on \(device): only by layer streaming"
            case .layerStreamingOnly?: return "Only by layer streaming on \(device)"
            case .tight?: return "Tight fit on \(device)"
            case .fits?: return "Fits \(device)"
            case .versionsFit(let fitting, let total)?: return "\(fitting) of \(total) versions (quantizations) fit \(device)"
            case .tooLarge?, .sizeAsShipped?, nil: return "Too large for \(device)"
            }
        case .auxiliaryOnly(let role, _): return "No model file, only a \(role.label.lowercased())"
        case .draftModel: return "Draft model, not a chat model"
        case .possibleAdapter: return "Might be an adapter (LoRA)"
        case .filesNotVersions: return "Files not offered as versions"
        case .draftHeadsIgnored(let files):
            return files.count == 1 ? "Draft head ignored" : "\(files.count) draft heads ignored"
        case .probableAdapter: return "Probably an adapter (LoRA), not a standalone model"
        case .adapter: return "Not a standalone model: an adapter (LoRA)"
        case .kvSlidingWindow(let kv):
            let title = "KV cache grows on \(kv.fullAttentionLayers) of \(kv.layers) layers"
            return kv.growsOnlyOnceDecoding ? title + " once decoding starts" : title
        case .kvFullSize(let kv):
            return "KV cache: \(kv.fullAttentionLayers) global and \(kv.slidingLayers) sliding-window layers"
        case .mixtureOfExperts(let perToken, let routed, _, _):
            return "Mixture of experts: \(perToken) of \(routed) per token"
        case .mlxWeights: return "MLX weights"
        case .alsoShipsGGUF: return "Repo also ships GGUF files"
        case .ggufWeights: return "GGUF weights"
        case .imageGenerationPipeline: return "Image-generation pipeline"
        case .notMLXConversion: return "Not an MLX conversion"
        case .noLoadableWeights: return "No MLX or GGUF weights"
        case .notGenerative: return "Not a generative model"
        case .configUnreadable: return "config.json unreadable"
        case .noConfig: return "No config.json"
        case .noModelType: return "config.json has no model_type"
        case .foreignQuantizer(let method): return "Non-MLX quantizer `\(method)`"
        case .mlxQuantization(let bits): return "\(bits)-bit MLX quantization"
        case .modelTypeRegistered(let type, let llm, let vlm, _):
            let routes = [llm ? "LLM" : nil, vlm ? "VLM" : nil].compactMap { $0 }.joined(separator: " + ")
            return "model_type `\(type)` is registered (\(routes))"
        case .modelTypeUnsupported(let type, _, _): return "model_type `\(type)` is not supported"
        case .unmappedWeightPrefixes(let prefixes, _, _):
            return "Weights under \(prefixes.map { "`\($0.name).`" }.joined(separator: ", ")) will not load"
        case .unloadableTowers: return "Vision or audio towers will not load"
        case .staleWeightIndex: return "Stale weight index"
        case .extraSafetensors: return "Extra safetensors outside the weight map"
        case .weightMapMissingFiles: return "Weight map points at missing files"
        case .weightsInSubfolder: return "Weights in a subfolder"
        case .visionModel: return "Vision model"
        case .visionTypeWithoutVisionWeights: return "VLM type without vision weights"
        case .visionWeightsUnverified: return "Vision weights not verified"
        case .textModel: return "Text model"
        case .ropeRejected(let rope): return "rope_scaling `\(rope)` is rejected"
        case .ropeUnsupported(let rope, _): return "rope_scaling `\(rope)` crashes the app"
        case .longropeIncomplete(let missing, _): return "longrope is missing \(missing.joined(separator: ", "))"
        case .longropeComplete: return "longrope rope_scaling is complete"
        case .noTokenizer: return "No tokenizer files"
        case .architectureNeedsLaterBuild(let arch, let build, _, _, _): return "Architecture `\(arch)` needs llama.cpp \(build)"
        case .visionProjectorOnly: return "Only a vision projector"
        case .ggufNeedsNewerChip: return "Won't run on \(device): GGUF models need a newer chip"
        case .architectureUnknown(let arch, let build): return "Architecture `\(arch)` is unknown to llama.cpp \(build)"
        case .notChatArchitecture(let arch, _): return "`\(arch)` is not a chat model"
        case .architectureKnown(let arch, _): return "Architecture `\(arch)`"
        case .everyQuantSplit: return "Every quant is missing parts"
        case .splitQuantsUnusable(let labels):
            return "\(labels.count) split quant\(labels.count == 1 ? "" : "s") unusable"
        case .ggufHeaderUnreadable: return "GGUF header unreadable"
        case .ggufHeaderPartial: return "Header partly read"
        case .ggufHeaderRead: return "Header read"
        case .projectorIgnored: return "Vision projector ignored"
        case .imageGenerationNotOnIPhone: return "Runs in TonamoxImageGen, not the chat runtimes"
        case .mfluxUnverified: return "mflux support not verified"
        case .gated(let mode): return "Gated repository (\(mode))"
        case .noLicense: return "No license declared"
        case .nonCommercialLicense(let id): return "Non-commercial license `\(id)`"
        case .customLicense(let name, _): return "Custom license \(name.map { "`\($0)`" } ?? "(no name given)")"
        case .restrictedLicense(let id, _): return "License `\(id)` has use restrictions"
        case .license(let id): return "License `\(id)`"
        case .shortContext(let tokens): return "Short trained context: \(tokens) tokens"
        case .trainedContext(let tokens): return "Trained context \(tokens) tokens"
        }
    }

    /// Core's English detail on `target`.
    public func englishDetail(on target: DevicePreset) -> String {
        let device = target.displayName
        switch self {
        case .repositoryUnreadable(let problem): return problem?.message ?? "No response."
        case .quantInSubfolder(let path):
            return "`\(path)`: the catalog downloader keeps the subfolder under the repo folder, and the app folder stores "
                + "it by file name."
        case .sizeAsShipped(let fit): return "\(fit.summary) on \(device) — before any conversion."
        case .fit(let subject, let fit, let tally):
            let base = Self.englishFitDetail(subject: subject, fit: fit, device: device)
            return tally.map { base + " " + $0.englishText } ?? base
        case .lowBitVersion:
            return "So few bits per weight usually make answers much worse, unless the model was trained that way. No "
                + "downloadable version marked as 3 bits or more loads fully on \(device)."
        case .noVersionFits(let smallest):
            let needed = smallest.requiredGB.map { String(format: "%.1f GB", $0) } ?? "?"
            let detail = "The smallest\(smallest.singleFileOnly ? " single-file" : "") version (\(smallest.name ?? "?")) "
                + "needs ≈\(needed); the budget is \(target.budgetText). \(target.source)"
            return smallest.needsLayerStreaming ? detail + " " + Self.layerStreamingOffNote : detail
        case .auxiliaryOnly(_, let files):
            return "Every GGUF here is auxiliary (\(files.map { "`\($0)`" }.joined(separator: ", "))): "
                + "it helps a model but is not one, so there is nothing to chat with."
        case .draftModel(let architecture, let target):
            return "`config.json` says `\(architecture)`, a draft model: it speeds up its target model"
                + "\(target.map { " (`\($0)`)" } ?? "") and cannot answer on its own. Tonamox does not run speculative "
                + "decoding."
        case .possibleAdapter(let signal, let evidence):
            return "\(signal?.label ?? "A signal")\(evidence.map { " (\($0))" } ?? "") suggests an adapter, but no file "
                + "header could confirm it. An adapter cannot be loaded on its own and Tonamox does not apply adapters; "
                + "a merged model works. The versions below are listed as model files."
        case .filesNotVersions(let files):
            let list = files.map { "`\($0.path)` (\($0.kind.label.lowercased()))" }.joined(separator: ", ")
            return "\(list): not model weights Tonamox can load on their own, so they are not counted as versions."
        case .draftHeadsIgnored(let files):
            let list = files.map { file in
                "`\(file.path)`" + (file.sizeBytes.map { " (\(CompatibilityReport.gigabytesText($0)))" } ?? "")
            }.joined(separator: ", ")
            return "\(list): speculative-decoding draft weights for a target model. Tonamox does not run "
                + "speculative decoding, so they are not offered as versions."
        case .probableAdapter(let base, let evidence):
            return "Only the name says so\(evidence.map { ": \($0)" } ?? ""). An adapter modifies a base "
                + "model\(base.map { " (`\($0)`)" } ?? "") and cannot be loaded on its own; Tonamox does not apply "
                + "adapters. \(Self.englishMergedHint(base)) A merged model's GGUF header says `general.type` = `model`."
        case .adapter(let base, let signal, let evidence):
            let decided = signal.map { " Decided by \($0.label)\(evidence.map { ": \($0)" } ?? "")." } ?? ""
            return "This repo is an adapter (LoRA) that modifies a base model\(base.map { " (`\($0)`)" } ?? ""). It "
                + "cannot be loaded on its own, and Tonamox does not apply adapters. \(Self.englishMergedHint(base))\(decided)"
        case .kvSlidingWindow(let kv): return Self.englishDetail(kv)
        case .kvFullSize(let kv): return Self.englishDetail(kv)
        case .mixtureOfExperts(let perToken, let routed, let activeGB, let decode):
            let read = String(format: "A token reads ≈%.2f GB of the weights (non-expert tensors plus %d/%d of the experts).",
                              activeGB, perToken, routed)
            let speed = decode?.decodeText.map { " Decode \($0) on \(device)." } ?? ""
            return read + speed + " The range stays uncalibrated until a MoE is measured."
        case .mlxWeights(let runtime):
            return "Safetensors with MLX quantization or the `mlx` tag — loaded by mlx-swift-lm \(runtime)."
        case .alsoShipsGGUF:
            return "Tonamox's MLX downloader fetches every top-level file, so the GGUF files download too."
        case .ggufWeights(let build): return "Loaded by llama.cpp \(build) through LocalLLMClient."
        case .imageGenerationPipeline(let pipeline):
            return "Pipeline `\(pipeline)`: not an LLM. Tonamox runs FLUX through TonamoxImageGen (mflux)."
        case .notMLXConversion(let bytes, let method):
            let weights = bytes.map { " (\(CompatibilityReport.gigabytesText($0)) of safetensors)" } ?? ""
            let quant = method.map { " It is quantized with `\($0)`, which MLX does not read." } ?? ""
            return "Safetensors without MLX quantization or the `mlx` tag\(weights).\(quant) Tonamox's catalog "
                + "loads MLX conversions and GGUF only; look for an mlx-community or GGUF build of this model."
        case .noLoadableWeights(let extensions):
            let shipped = extensions.isEmpty ? "no weight files" : extensions.map { ".\($0)" }.joined(separator: ", ")
            return "The repo ships \(shipped). Tonamox loads MLX safetensors (mlx-swift-lm) and GGUF (llama.cpp)."
        case .notGenerative(let reasons):
            return "It classifies, embeds or fills masks — \(reasons.map(\.englishText).joined(separator: "; ")). "
                + "Tonamox's runtimes chat with text generators only."
        case .configUnreadable(let problem):
            let hint = problem.needsToken ? " Save a Hugging Face token (Keychain `download.huggingface`) and retry." : ""
            return "\(problem.message).\(hint)"
        case .noConfig: return "mlx-swift-lm reads `model_type` from config.json before anything else."
        case .noModelType: return "`BaseConfiguration` requires `model_type`; decoding throws without it."
        case .foreignQuantizer(let method):
            return "config.json declares `quant_method: \(method)`; mlx-swift-lm only reads its own affine quantization."
        case .mlxQuantization: return "From `quantization` in config.json."
        case .modelTypeRegistered(_, _, _, let runtime):
            return "LLMTypeRegistry / VLMTypeRegistry in mlx-swift-lm \(runtime)."
        case .modelTypeUnsupported(let type, let runtime, let text):
            let detail = "Neither LLMTypeRegistry nor VLMTypeRegistry in mlx-swift-lm \(runtime) has `\(type)`, so "
                + "`createModel` throws `unsupportedModelType`."
            return text.map {
                detail + " `text_config.model_type` `\($0)` is registered, but the factories dispatch on the top-level key."
            } ?? detail
        case .unmappedWeightPrefixes(let prefixes, let type, let evidence):
            let list = prefixes.map { "`\($0.name).*` (\($0.tensors ?? 0) tensors)" }.joined(separator: ", ")
            return "\(list) are not mapped for `\(type)`. \(evidence)"
        case .unloadableTowers(let towers, let type, let runtime):
            let list = towers.map { "`\($0.name).*` (\($0.tensors ?? 0) tensors)" }.joined(separator: ", ")
            return "\(list): `\(type)` is registered only in LLMTypeRegistry, and its pinned text model has no such "
                + "modules. In mlx-swift-lm \(runtime) only the gemma4 and qwen3_5 LLM sanitizers drop "
                + "towers (both types load through VLMModelFactory here), so `update(parameters:verify: [.all])` throws "
                + "`unhandledKeys`. Look for a text-only (`-lm-`) conversion."
        case .staleWeightIndex(let referenced):
            return "model.safetensors.index.json references \(referenced.joined(separator: ", ")), which "
                + "the repo does not ship. mlx-swift-lm never reads the index (`loadWeights` loads every *.safetensors), "
                + "so the checker used the shipped files' headers instead."
        case .extraSafetensors(let files):
            let names = files.map { "`\($0.name)`" + ($0.tensors.map { " (\($0) tensors)" } ?? "") }
                .joined(separator: ", ")
            return "\(names) \(files.count == 1 ? "is" : "are") not in model.safetensors.index.json. Tonamox's downloader "
                + "fetches every top-level file and mlx-swift-lm's `loadWeights` merges every *.safetensors in the "
                + "snapshot, so their tensors reach `update(parameters:verify: [.all])` unhandled and it throws."
        case .weightMapMissingFiles(let shown, let total):
            return "\(shown.joined(separator: ", ")) \(total == 1 ? "is" : "are") referenced but not in the repo."
        case .weightsInSubfolder:
            return "The weight map references subfolder files; Tonamox's downloader lists only top-level files."
        case .visionModel(let type, let towers):
            return "`\(type)` is a registered VLM type and the weights hold a vision tower "
                + "(\(towers.map { "`\($0)`" }.joined(separator: ", "))); loads through VLMModelFactory."
        case .visionTypeWithoutVisionWeights(let type):
            return "`\(type)` is registered only as a VLM, and the weights hold no vision tower, so verification throws."
        case .visionWeightsUnverified: return "Could not list the tensors; the category is inferred from config.json."
        case .textModel: return "Loads through LLMModelFactory."
        case .ropeRejected:
            return "LlamaConfiguration (MLXLLM/Models/Llama.swift) requires `factor` and a type of linear / dynamic / "
                + "llama3, and `initializeRope` then `fatalError`s on `dynamic`."
        case .ropeUnsupported(_, let supported):
            return "MLXLMCommon/RoPEUtils.swift `initializeRope` handles \(supported.joined(separator: ", ")) "
                + "and calls `fatalError(\"Unsupported RoPE type\")` for anything else."
        case .longropeIncomplete(_, let required):
            return "`initializeRope` `fatalError`s when a longrope config lacks any of \(required.joined(separator: ", "))."
        case .longropeComplete(let required):
            return "It carries \(required.joined(separator: ", ")), which RoPEUtils requires."
        case .noTokenizer: return "Neither tokenizer.json, tokenizer.model nor tokenizer_config.json is in the repo root."
        case .architectureNeedsLaterBuild(_, let build, let date, let change, let pinned):
            return "llama.cpp \(build) (\(date)) \(change); Tonamox pins \(pinned) via LocalLLMClient, "
                + "whose loader rejects an unknown architecture."
        case .visionProjectorOnly: return "`clip` is an mmproj projector, not a language model."
        case .ggufNeedsNewerChip: return Self.ggufNeedsNewerChipDetail
        case .architectureUnknown(_, let build):
            return "It is not in `LLM_ARCH_NAMES` of llama.cpp \(build) (src/llama-arch.cpp), so loading fails."
        case .notChatArchitecture(_, let reason): return "It is \(reason)."
        case .architectureKnown(_, let build): return "Listed in llama.cpp \(build) (src/llama-arch.cpp)."
        case .everyQuantSplit(let labels), .splitQuantsUnusable(let labels):
            return "\(labels.joined(separator: ", ")). The repo does not list every part, or not under the "
                + "names llama.cpp expects, so they cannot be downloaded."
        case .ggufHeaderUnreadable(let problem, let listed):
            return "\(problem.message).\(listed.map { " Architecture `\($0)` comes from Hugging Face's own summary." } ?? "")"
        case .ggufHeaderPartial(let read, let declared, let sample, let version, let tensors):
            return "Read \(read) of \(declared) keys from the start of `\(sample ?? "the sample file")` "
                + "(the rest is tokenizer data); GGUF v\(version), \(tensors) tensors."
        case .ggufHeaderRead(let keys, let sample, let version, let tensors):
            return "\(keys) keys from `\(sample ?? "the sample file")`; GGUF v\(version), \(tensors) tensors."
        case .projectorIgnored:
            return "The repo ships an mmproj file; Tonamox's GGUF path loads the language model only (text in, text out)."
        case .imageGenerationNotOnIPhone:
            return "On iPhone, TonamoxImageGen runs Core ML Stable Diffusion 1.x/2.x folders that CoreMLDiffusionInspector "
                + "accepts; other diffusion repos are not supported."
        case .mfluxUnverified:
            return "The checker sizes the pipeline (peak ≈ 2.2× the weights) but does not check that mflux knows it; "
                + "mflux runs FLUX.1 schnell / dev and fine-tunes of them."
        case .gated:
            return "Accept the terms on huggingface.co and save a token in the Keychain (`download.huggingface`) before downloading."
        case .noLicense: return "The model card declares no license; you may not have the right to ship it."
        case .nonCommercialLicense: return "Not for commercial apps."
        case .customLicense(_, let link): return "Read its terms before shipping\(link.map { " (\($0))" } ?? "")."
        case .restrictedLicense(_, let link):
            return "Community / RAIL-style terms; read them before shipping\(link.map { " (\($0))" } ?? "")."
        case .license: return "From the model card."
        case .shortContext(let tokens):
            return "Prompt plus answer past \(tokens) tokens degrades or fails; a catalog entry caps it with `maxContextLength`."
        case .trainedContext(let tokens): return "A catalog entry caps it with `maxContextLength` \(tokens)."
        }
    }

    /// The note appended when only layer streaming would run a model and the target does not offer it.
    static let layerStreamingOffNote = "A Mac could run it by layer streaming, much slower; Tonamox keeps that tier "
        + "off on iPhone and iPad until a device run shows iOS tolerates a model larger than the app's memory limit."

    /// Also the text of ``UnsupportedGGUFChipError``. No device with such a chip offers Apple
    /// Intelligence, hence the qualifier.
    static let ggufNeedsNewerChipDetail = "GGUF models need the ARM dot-product instruction, which this device's chip "
        + "lacks: they run on an A13 chip or later and, on iPad, also on an M1 or later. MLX models, remote models "
        + "and, where the system offers it, Apple Intelligence do not need the instruction."

    private static func englishMergedHint(_ base: String?) -> String {
        "Look for a merged GGUF of \(base.map { "`\($0)`" } ?? "the base model") instead."
    }

    private static func englishFitDetail(subject: FitSubject, fit: FitEstimate, device: String) -> String {
        let name = switch subject {
        case .weights: "The weights"
        case .recommendedVersion(let label): "Recommended version \(label)"
        }
        if let plan = fit.expertOffload {
            let table = fit.lookupTableGB.map { String(format: " Another %.1f GB are read from storage as needed.", $0) }
            return String(
                format: "%@: resident ≈ %.1f of %.1f GB (%.1f GB of non-expert weights, %.2f GB of KV cache and state at "
                    + "%d tokens, %.1f GB of buffers); the routed experts (≈ %.1f GB) stay mapped from flash and are read "
                    + "per token. Context capped at %d tokens. Decode is slower and depends on the storage; prompt "
                    + "processing runs the experts on the CPU. Not measured on a device.",
                name, plan.residentGB, fit.budgetGB, plan.residentWeightsGB, plan.cacheGB, plan.contextLength,
                HardwareAnalyzer.offloadComputeBufferGB + HardwareAnalyzer.offloadOverheadGB, plan.mappedExpertsGB,
                plan.contextLength) + (table ?? "")
        }
        let detail = "\(name): \(fit.summary) on \(device)."
        switch verdict(fit, tally: nil) {
        case .layerStreamingOff: return detail + " " + layerStreamingOffNote
        case .layerStreamingOnly: return detail + " Decode is much slower than a full load."
        case .tight: return detail + " Under 20 % headroom."
        default: return detail
        }
    }

    private static func englishDetail(_ kv: KVGrowth) -> String {
        var parts = ["\(kv.fullAttentionLayers) of \(kv.layers) layers keep the whole context"]
        if kv.slidingLayers > 0 {
            let peak = kv.prefillStep.map {
                " (up to \(kv.slidingWindow + $0 - 1) while the prompt is prefilled \($0) tokens at a time)"
            } ?? " once decoding starts; the runtime prefills the whole prompt in one pass, so until then they hold all of it"
            parts.append("\(kv.slidingLayers) keep the last \(kv.slidingWindow) tokens" + peak)
        }
        if kv.recurrentLayers > 0 {
            parts.append(String(format: "%d keep a fixed %.1f MB state", kv.recurrentLayers,
                                Double(kv.recurrentStateBytes) / 1_048_576))
        }
        if let index = kv.indexerBytesPerToken {
            parts.append(String(format: "plus %.1f KB of attention index keys per token", Double(index) / 1024))
        }
        let sampled = kv.peakBytes == kv.decodingBytes
            ? String(format: "%.0f MB", kv.peakBytes / 1_048_576)
            : String(format: "%.0f MB at the prefill peak, %.0f MB once decoding starts", kv.peakBytes / 1_048_576,
                     kv.decodingBytes / 1_048_576)
        let sizes = String(format: ". At %d tokens: %@ (%.0f MB if every layer kept it).",
                           kv.sampleContext, sampled, kv.uniformBytes / 1_048_576)
        return parts.joined(separator: ", ") + sizes
    }

    private static func englishDetail(_ kv: KVFullSize) -> String {
        var parts = ["llama.cpp sizes every cached layer for the whole context: \(kv.fullAttentionLayers) global "
                     + "at \(kv.globalHeads) × \(kv.globalWidth), \(kv.slidingLayers) sliding-window at \(kv.heads) × \(kv.width)"]
        if kv.cachedLayers < kv.layers {
            parts.append("\(kv.layers - kv.cachedLayers) reuse an earlier layer's cache")
        } else if kv.cachedLayers > kv.layers {
            parts.append("a looped core gives \(kv.cachedLayers) cache slots over \(kv.layers) blocks")
        }
        if let state = kv.convolutionStateBytes {
            parts.append(String(format: "plus %.1f MB of convolution state", Double(state) / 1_048_576))
        }
        var sizes = String(format: ". At %d tokens: %.0f MB", kv.sampleContext, kv.sampledBytes / 1_048_576)
        if let uniform = kv.uniform {
            sizes += String(format: " (%.0f MB with every layer at %d × %d).", uniform.bytes / 1_048_576, uniform.heads,
                            uniform.width)
        } else {
            sizes += "."
        }
        return parts.joined(separator: ", ") + sizes
    }
}

extension VersionTally {
    /// `3 of 5 single-file versions load fully, 1 only by streaming.`
    var englishText: String {
        "\(loading) of \(total)\(singleFileOnly ? " single-file" : "") versions load fully"
            + (expertOffload > 0 ? ", \(expertOffload) only with expert offload" : "")
            + (streaming > 0 ? ", \(streaming) only by streaming" : "")
            + (layerStreamingOff > 0
               ? ", \(layerStreamingOff) only by layer streaming, which is off on iPhone and iPad." : ".")
    }
}

extension NonGenerativeReason {
    var englishText: String {
        switch self {
        case .pipeline(let tag): "pipeline `\(tag)`"
        case .architectures(let names): "architecture \(names.map { "`\($0)`" }.joined(separator: ", "))"
        case .encoderModelType(let type): "encoder model type `\(type)`"
        case .embeddingTags(let tags): "tags \(tags.map { "`\($0)`" }.joined(separator: ", "))"
        case .embeddingName(let name): "an embedding model by name (`\(name)`)"
        }
    }
}
