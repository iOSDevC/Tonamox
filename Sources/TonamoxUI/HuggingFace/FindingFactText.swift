import Foundation
import TonamoxCore

// Core words findings in English (FindingFact.englishTitle/englishDetail); these switches word the same facts in
// the app's language. No `default`: a new Core case breaks this build instead of showing English.
// Code identifiers (`model_type`, file paths, keys) stay verbatim inside the sentences.

extension CompatibilityFinding {
    /// The title in the app's language; a finding without a fact (another module's) keeps Core's text.
    func localizedTitle(on target: DevicePreset) -> String {
        fact?.localizedTitle(on: target) ?? title
    }

    /// The evidence in the app's language; a finding without a fact keeps Core's text.
    func localizedDetail(on target: DevicePreset) -> String {
        fact?.localizedDetail(on: target) ?? detail
    }
}

extension FindingFact {
    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func localizedTitle(on target: DevicePreset) -> String {
        let device = HFFitText.deviceName(target)
        switch self {
        case .repositoryUnreadable(let problem):
            switch problem?.statusCode {
            case 404?: return String(localized: "Repository not found", bundle: .module)
            case 401?, 403?: return String(localized: "Repository is private or needs a token", bundle: .module)
            case HuggingFaceRateLimit.statusCode?:
                return String(localized: "Hugging Face is limiting requests", bundle: .module)
            default: return String(localized: "Could not reach Hugging Face", bundle: .module)
            }
        case .quantInSubfolder: return String(localized: "Suggested quant sits in a subfolder", bundle: .module)
        case .lowBitVersion(let bits): return String(localized: "\(bits)-bit version: much lower quality", bundle: .module)
        case .sizeAsShipped: return String(localized: "Size as shipped", bundle: .module)
        case .fit, .noVersionFits:
            return fitVerdict.map { Self.fitTitle($0, target: target) }
                ?? String(localized: "Too large for \(device)", bundle: .module)
        case .auxiliaryOnly(let role, _):
            let name = SentenceGlue.current.midSentence(ModelArtifactKind.auxiliary(role).localizedLabel)
            return String(localized: "No model file, only a \(name)", bundle: .module)
        case .draftModel: return String(localized: "Draft model, not a chat model", bundle: .module)
        case .possibleAdapter: return String(localized: "Might be an adapter (LoRA)", bundle: .module)
        case .filesNotVersions: return String(localized: "Files not offered as versions", bundle: .module)
        case .draftHeadsIgnored(let files):
            return files.count == 1 ? String(localized: "Draft head ignored", bundle: .module)
                : String(localized: "\(CheckerNumbers.integer(files.count)) draft heads ignored", bundle: .module)
        case .probableAdapter: return String(localized: "Probably an adapter (LoRA), not a standalone model", bundle: .module)
        case .adapter: return String(localized: "Not a standalone model: an adapter (LoRA)", bundle: .module)
        case .kvSlidingWindow(let kv):
            let full = CheckerNumbers.integer(kv.fullAttentionLayers)
            let layers = CheckerNumbers.integer(kv.layers)
            return kv.growsOnlyOnceDecoding
                ? String(localized: "KV cache grows on \(full) of \(layers) layers once decoding starts", bundle: .module)
                : String(localized: "KV cache grows on \(full) of \(layers) layers", bundle: .module)
        case .kvFullSize(let kv):
            let global = CheckerNumbers.integer(kv.fullAttentionLayers)
            let sliding = CheckerNumbers.integer(kv.slidingLayers)
            return String(localized: "KV cache: \(global) global and \(sliding) sliding-window layers", bundle: .module)
        case .mixtureOfExperts(let perToken, let routed, _, _):
            let active = CheckerNumbers.integer(perToken)
            let all = CheckerNumbers.integer(routed)
            return String(localized: "Mixture of experts: \(active) of \(all) per token", bundle: .module)
        case .mlxWeights: return String(localized: "MLX weights", bundle: .module)
        case .alsoShipsGGUF: return String(localized: "Repo also ships GGUF files", bundle: .module)
        case .ggufWeights: return String(localized: "GGUF weights", bundle: .module)
        case .imageGenerationPipeline: return String(localized: "Image-generation pipeline", bundle: .module)
        case .notMLXConversion: return String(localized: "Not an MLX conversion", bundle: .module)
        case .noLoadableWeights: return String(localized: "No MLX or GGUF weights", bundle: .module)
        case .notGenerative: return String(localized: "Not a generative model", bundle: .module)
        case .configUnreadable: return String(localized: "config.json unreadable", bundle: .module)
        case .noConfig: return String(localized: "No config.json", bundle: .module)
        case .noModelType: return String(localized: "config.json has no model_type", bundle: .module)
        case .foreignQuantizer(let method): return String(localized: "Non-MLX quantizer `\(method)`", bundle: .module)
        case .mlxQuantization(let bits):
            return String(localized: "\(CheckerNumbers.integer(bits))-bit MLX quantization", bundle: .module)
        case .modelTypeRegistered(let type, let llm, let vlm, _):
            let routes = [llm ? "LLM" : nil, vlm ? "VLM" : nil].compactMap { $0 }.joined(separator: " + ")
            return String(localized: "model_type `\(type)` is registered (\(routes))", bundle: .module)
        case .modelTypeUnsupported(let type, _, _):
            return String(localized: "model_type `\(type)` is not supported", bundle: .module)
        case .unmappedWeightPrefixes(let prefixes, _, _):
            let list = SentenceGlue.current.list(prefixes.map { "`\($0.name).`" })
            return String(localized: "Weights under \(list) will not load", bundle: .module)
        case .unloadableTowers: return String(localized: "Vision or audio towers will not load", bundle: .module)
        case .staleWeightIndex: return String(localized: "Stale weight index", bundle: .module)
        case .extraSafetensors: return String(localized: "Extra safetensors outside the weight map", bundle: .module)
        case .weightMapMissingFiles: return String(localized: "Weight map points at missing files", bundle: .module)
        case .weightsInSubfolder: return String(localized: "Weights in a subfolder", bundle: .module)
        case .visionModel: return String(localized: "Vision model", bundle: .module)
        case .visionTypeWithoutVisionWeights: return String(localized: "VLM type without vision weights", bundle: .module)
        case .visionWeightsUnverified: return String(localized: "Vision weights not verified", bundle: .module)
        case .textModel: return String(localized: "Text model", bundle: .module)
        case .ropeRejected(let rope): return String(localized: "rope_scaling `\(rope)` is rejected", bundle: .module)
        case .ropeUnsupported(let rope, _): return String(localized: "rope_scaling `\(rope)` crashes the app", bundle: .module)
        case .longropeIncomplete(let missing, _):
            let keys = SentenceGlue.current.list(missing)
            return String(localized: "longrope is missing \(keys)", bundle: .module)
        case .longropeComplete: return String(localized: "longrope rope_scaling is complete", bundle: .module)
        case .noTokenizer: return String(localized: "No tokenizer files", bundle: .module)
        case .architectureNeedsLaterBuild(let arch, let build, _, _, _):
            return String(localized: "Architecture `\(arch)` needs llama.cpp \(build)", bundle: .module)
        case .visionProjectorOnly: return String(localized: "Only a vision projector", bundle: .module)
        case .ggufNeedsNewerChip:
            return String(localized: "Won't run on \(device): GGUF models need a newer chip", bundle: .module)
        case .architectureUnknown(let arch, let build):
            return String(localized: "Architecture `\(arch)` is unknown to llama.cpp \(build)", bundle: .module)
        case .notChatArchitecture(let arch, _): return String(localized: "`\(arch)` is not a chat model", bundle: .module)
        case .architectureKnown(let arch, _): return String(localized: "Architecture `\(arch)`", bundle: .module)
        case .everyQuantSplit: return String(localized: "Every quant is missing parts", bundle: .module)
        case .splitQuantsUnusable(let labels):
            return labels.count == 1 ? String(localized: "1 split quant unusable", bundle: .module)
                : String(localized: "\(CheckerNumbers.integer(labels.count)) split quants unusable", bundle: .module)
        case .ggufHeaderUnreadable: return String(localized: "GGUF header unreadable", bundle: .module)
        case .ggufHeaderPartial: return String(localized: "Header partly read", bundle: .module)
        case .ggufHeaderRead: return String(localized: "Header read", bundle: .module)
        case .projectorIgnored: return String(localized: "Vision projector ignored", bundle: .module)
        case .imageGenerationNotOnIPhone:
            return String(localized: "Runs in TonamoxImageGen, not the chat runtimes", bundle: .module)
        case .mfluxUnverified: return String(localized: "mflux support not verified", bundle: .module)
        case .gated(let mode): return String(localized: "Gated repository (\(mode))", bundle: .module)
        case .noLicense: return String(localized: "No license declared", bundle: .module)
        case .nonCommercialLicense(let id): return String(localized: "Non-commercial license `\(id)`", bundle: .module)
        case .customLicense(let name?, _): return String(localized: "Custom license `\(name)`", bundle: .module)
        case .customLicense(nil, _): return String(localized: "Custom license (no name given)", bundle: .module)
        case .restrictedLicense(let id, _): return String(localized: "License `\(id)` has use restrictions", bundle: .module)
        case .license(let id): return String(localized: "License `\(id)`", bundle: .module)
        case .shortContext(let tokens):
            return String(localized: "Short trained context: \(CheckerNumbers.integer(tokens)) tokens", bundle: .module)
        case .trainedContext(let tokens):
            return String(localized: "Trained context \(CheckerNumbers.integer(tokens)) tokens", bundle: .module)
        }
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func localizedDetail(on target: DevicePreset) -> String {
        let device = HFFitText.deviceName(target)
        switch self {
        case .repositoryUnreadable(let problem):
            return problem?.localizedMessage ?? String(localized: "No response.", bundle: .module)
        case .quantInSubfolder(let path):
            return String(localized: "`\(path)`: the catalog downloader keeps the subfolder under the repo folder, and the app folder stores it by file name.", bundle: .module)
        case .sizeAsShipped(let fit):
            return String(localized: "\(fit.localizedSummary) on \(device) — before any conversion.", bundle: .module)
        case .fit(let subject, let fit, let tally):
            let base = Self.fitDetail(subject: subject, fit: fit, device: device)
            return tally.map { SentenceGlue.current.sentences([base, $0.localizedText]) } ?? base
        case .lowBitVersion:
            return String(localized: "So few bits per weight usually make answers much worse, unless the model was trained that way. No downloadable version marked as 3 bits or more loads fully on \(device).", bundle: .module)
        case .noVersionFits(let smallest):
            let name = smallest.name ?? "?"
            let needed = smallest.requiredGB.map { "\(CheckerNumbers.decimal($0, digits: 1)) GB" } ?? "?"
            let budget = target.localizedBudgetText
            let source = target.localizedSource
            let detail = smallest.singleFileOnly
                ? String(localized: "The smallest single-file version (\(name)) needs ≈\(needed); the budget is \(budget). \(source)", bundle: .module)
                : String(localized: "The smallest version (\(name)) needs ≈\(needed); the budget is \(budget). \(source)", bundle: .module)
            return smallest.needsLayerStreaming
                ? SentenceGlue.current.sentences([detail, HFFitText.layerStreamingOff]) : detail
        case .auxiliaryOnly(_, let files):
            let list = Self.code(files)
            return String(localized: "Every GGUF here is auxiliary (\(list)): it helps a model but is not one, so there is nothing to chat with.", bundle: .module)
        case .draftModel(let architecture, let target?):
            return String(localized: "`config.json` says `\(architecture)`, a draft model: it speeds up its target model (`\(target)`) and cannot answer on its own. Tonamox does not run speculative decoding.", bundle: .module)
        case .draftModel(let architecture, nil):
            return String(localized: "`config.json` says `\(architecture)`, a draft model: it speeds up its target model and cannot answer on its own. Tonamox does not run speculative decoding.", bundle: .module)
        case .possibleAdapter(let signal, let evidence):
            let cause = Self.signalText(signal, evidence: evidence)
            return String(localized: "\(cause) suggests an adapter, but no file header could confirm it. An adapter cannot be loaded on its own and Tonamox does not apply adapters; a merged model works. The versions below are listed as model files.", bundle: .module)
        case .filesNotVersions(let files):
            let glue = SentenceGlue.current
            let list = glue.list(files.map { file in
                glue.note(glue.midSentence(file.kind.localizedLabel), after: "`\(file.path)`")
            })
            return String(localized: "\(list): not model weights Tonamox can load on their own, so they are not counted as versions.", bundle: .module)
        case .draftHeadsIgnored(let files):
            let glue = SentenceGlue.current
            let list = glue.list(files.map { file in
                let name = "`\(file.path)`"
                return file.sizeBytes.map { glue.note(CheckerNumbers.gigabytes($0), after: name) } ?? name
            })
            return String(localized: "\(list): speculative-decoding draft weights for a target model. Tonamox does not run speculative decoding, so they are not offered as versions.", bundle: .module)
        case .probableAdapter(let base, let evidence):
            let merged = Self.mergedHint(base)
            let said = evidence.map { String(localized: "Only the name says so: \($0).", bundle: .module) }
                ?? String(localized: "Only the name says so.", bundle: .module)
            let what = base.map {
                String(localized: "An adapter modifies a base model (`\($0)`) and cannot be loaded on its own; Tonamox does not apply adapters.", bundle: .module)
            } ?? String(localized: "An adapter modifies a base model and cannot be loaded on its own; Tonamox does not apply adapters.", bundle: .module)
            let header = String(localized: "A merged model's GGUF header says `general.type` = `model`.", bundle: .module)
            return SentenceGlue.current.sentences([said, what, merged, header])
        case .adapter(let base, let signal, let evidence):
            let what = base.map {
                String(localized: "This repo is an adapter (LoRA) that modifies a base model (`\($0)`). It cannot be loaded on its own, and Tonamox does not apply adapters.", bundle: .module)
            } ?? String(localized: "This repo is an adapter (LoRA) that modifies a base model. It cannot be loaded on its own, and Tonamox does not apply adapters.", bundle: .module)
            let decided = signal.map { signal -> String in
                let cause = Self.signalText(signal, evidence: evidence)
                return String(localized: "Decided by \(cause).", bundle: .module)
            }
            return SentenceGlue.current.sentences([what, Self.mergedHint(base), decided].compactMap { $0 })
        case .kvSlidingWindow(let kv): return Self.kvDetail(kv)
        case .kvFullSize(let kv): return Self.kvDetail(kv)
        case .mixtureOfExperts(let perToken, let routed, let activeGB, let decode):
            let read = CheckerNumbers.decimal(activeGB, digits: 2)
            let active = CheckerNumbers.integer(perToken)
            let all = CheckerNumbers.integer(routed)
            var parts = [String(localized: "A token reads ≈\(read) GB of the weights (non-expert tensors plus \(active)/\(all) of the experts).", bundle: .module)]
            if let speed = decode?.localizedDecodeText {
                parts.append(String(localized: "Decode \(speed) on \(device).", bundle: .module))
            }
            parts.append(String(localized: "The range stays uncalibrated until a MoE is measured.", bundle: .module))
            return SentenceGlue.current.sentences(parts)
        case .mlxWeights(let runtime):
            return String(localized: "Safetensors with MLX quantization or the `mlx` tag — loaded by mlx-swift-lm \(runtime).", bundle: .module)
        case .alsoShipsGGUF:
            return String(localized: "Tonamox's MLX downloader fetches every top-level file, so the GGUF files download too.", bundle: .module)
        case .ggufWeights(let build):
            return String(localized: "Loaded by llama.cpp \(build) through LocalLLMClient.", bundle: .module)
        case .imageGenerationPipeline(let pipeline):
            return String(localized: "Pipeline `\(pipeline)`: not an LLM. Tonamox runs FLUX through TonamoxImageGen (mflux).", bundle: .module)
        case .notMLXConversion(let bytes, let method):
            var parts = [bytes.map {
                let size = CheckerNumbers.gigabytes($0)
                return String(localized: "Safetensors without MLX quantization or the `mlx` tag (\(size) of safetensors).", bundle: .module)
            } ?? String(localized: "Safetensors without MLX quantization or the `mlx` tag.", bundle: .module)]
            if let method {
                parts.append(String(localized: "It is quantized with `\(method)`, which MLX does not read.", bundle: .module))
            }
            parts.append(String(localized: "Tonamox's catalog loads MLX conversions and GGUF only; look for an mlx-community or GGUF build of this model.", bundle: .module))
            return SentenceGlue.current.sentences(parts)
        case .noLoadableWeights(let extensions):
            guard !extensions.isEmpty else {
                return String(localized: "The repo ships no weight files. Tonamox loads MLX safetensors (mlx-swift-lm) and GGUF (llama.cpp).", bundle: .module)
            }
            let shipped = SentenceGlue.current.list(extensions.map { ".\($0)" })
            return String(localized: "The repo ships \(shipped). Tonamox loads MLX safetensors (mlx-swift-lm) and GGUF (llama.cpp).", bundle: .module)
        case .notGenerative(let reasons):
            let list = SentenceGlue.current.alternatives(reasons.map(\.localizedText))
            return String(localized: "It classifies, embeds or fills masks — \(list). Tonamox's runtimes chat with text generators only.", bundle: .module)
        case .configUnreadable(let problem):
            let message = problem.localizedMessage
            return problem.needsToken
                ? String(localized: "\(message). Save a Hugging Face token (Keychain `download.huggingface`) and retry.", bundle: .module)
                : String(localized: "\(message).", bundle: .module)
        case .noConfig:
            return String(localized: "mlx-swift-lm reads `model_type` from config.json before anything else.", bundle: .module)
        case .noModelType:
            return String(localized: "`BaseConfiguration` requires `model_type`; decoding throws without it.", bundle: .module)
        case .foreignQuantizer(let method):
            return String(localized: "config.json declares `quant_method: \(method)`; mlx-swift-lm only reads its own affine quantization.", bundle: .module)
        case .mlxQuantization: return String(localized: "From `quantization` in config.json.", bundle: .module)
        case .modelTypeRegistered(_, _, _, let runtime):
            return String(localized: "LLMTypeRegistry / VLMTypeRegistry in mlx-swift-lm \(runtime).", bundle: .module)
        case .modelTypeUnsupported(let type, let runtime, let text):
            let detail = String(localized: "Neither LLMTypeRegistry nor VLMTypeRegistry in mlx-swift-lm \(runtime) has `\(type)`, so `createModel` throws `unsupportedModelType`.", bundle: .module)
            guard let text else { return detail }
            let nested = String(localized: "`text_config.model_type` `\(text)` is registered, but the factories dispatch on the top-level key.", bundle: .module)
            return SentenceGlue.current.sentences([detail, nested])
        case .unmappedWeightPrefixes(let prefixes, let type, let evidence):
            let list = Self.tensorList(prefixes, suffix: ".*")
            let unmapped = String(localized: "\(list) are not mapped for `\(type)`.", bundle: .module)
            return SentenceGlue.current.sentences([unmapped, CoreText.evidence(evidence)])
        case .unloadableTowers(let towers, let type, let runtime):
            let list = Self.tensorList(towers, suffix: ".*")
            return String(localized: "\(list): `\(type)` is registered only in LLMTypeRegistry, and its pinned text model has no such modules. In mlx-swift-lm \(runtime) only the gemma4 and qwen3_5 LLM sanitizers drop towers (both types load through VLMModelFactory here), so `update(parameters:verify: [.all])` throws `unhandledKeys`. Look for a text-only (`-lm-`) conversion.", bundle: .module)
        case .staleWeightIndex(let referenced):
            let list = SentenceGlue.current.list(referenced)
            return String(localized: "model.safetensors.index.json references \(list), which the repo does not ship. mlx-swift-lm never reads the index (`loadWeights` loads every *.safetensors), so the checker used the shipped files' headers instead.", bundle: .module)
        case .extraSafetensors(let files):
            let list = Self.tensorList(files, suffix: "")
            return files.count == 1
                ? String(localized: "\(list) is not in model.safetensors.index.json. Tonamox's downloader fetches every top-level file and mlx-swift-lm's `loadWeights` merges every *.safetensors in the snapshot, so their tensors reach `update(parameters:verify: [.all])` unhandled and it throws.", bundle: .module)
                : String(localized: "\(list) are not in model.safetensors.index.json. Tonamox's downloader fetches every top-level file and mlx-swift-lm's `loadWeights` merges every *.safetensors in the snapshot, so their tensors reach `update(parameters:verify: [.all])` unhandled and it throws.", bundle: .module)
        case .weightMapMissingFiles(let shown, let total):
            let list = SentenceGlue.current.list(shown)
            return total == 1 ? String(localized: "\(list) is referenced but not in the repo.", bundle: .module)
                : String(localized: "\(list) are referenced but not in the repo.", bundle: .module)
        case .weightsInSubfolder:
            return String(localized: "The weight map references subfolder files; Tonamox's downloader lists only top-level files.", bundle: .module)
        case .visionModel(let type, let towers):
            let list = Self.code(towers)
            return String(localized: "`\(type)` is a registered VLM type and the weights hold a vision tower (\(list)); loads through VLMModelFactory.", bundle: .module)
        case .visionTypeWithoutVisionWeights(let type):
            return String(localized: "`\(type)` is registered only as a VLM, and the weights hold no vision tower, so verification throws.", bundle: .module)
        case .visionWeightsUnverified:
            return String(localized: "Could not list the tensors; the category is inferred from config.json.", bundle: .module)
        case .textModel: return String(localized: "Loads through LLMModelFactory.", bundle: .module)
        case .ropeRejected:
            return String(localized: "LlamaConfiguration (MLXLLM/Models/Llama.swift) requires `factor` and a type of linear / dynamic / llama3, and `initializeRope` then `fatalError`s on `dynamic`.", bundle: .module)
        case .ropeUnsupported(_, let supported):
            let list = SentenceGlue.current.list(supported)
            return String(localized: "MLXLMCommon/RoPEUtils.swift `initializeRope` handles \(list) and calls `fatalError(\"Unsupported RoPE type\")` for anything else.", bundle: .module)
        case .longropeIncomplete(_, let required):
            let list = SentenceGlue.current.list(required)
            return String(localized: "`initializeRope` `fatalError`s when a longrope config lacks any of \(list).", bundle: .module)
        case .longropeComplete(let required):
            let list = SentenceGlue.current.list(required)
            return String(localized: "It carries \(list), which RoPEUtils requires.", bundle: .module)
        case .noTokenizer:
            return String(localized: "Neither tokenizer.json, tokenizer.model nor tokenizer_config.json is in the repo root.", bundle: .module)
        case .architectureNeedsLaterBuild(_, let build, let date, let change, let pinned):
            return String(localized: "llama.cpp \(build) (\(date)) \(change); Tonamox pins \(pinned) via LocalLLMClient, whose loader rejects an unknown architecture.", bundle: .module)
        case .visionProjectorOnly:
            return String(localized: "`clip` is an mmproj projector, not a language model.", bundle: .module)
        case .ggufNeedsNewerChip: return Self.ggufNeedsNewerChip
        case .architectureUnknown(_, let build):
            return String(localized: "It is not in `LLM_ARCH_NAMES` of llama.cpp \(build) (src/llama-arch.cpp), so loading fails.", bundle: .module)
        case .notChatArchitecture(_, let reason):
            let why = CoreText.evidence(reason)
            return String(localized: "It is \(why).", bundle: .module)
        case .architectureKnown(_, let build):
            return String(localized: "Listed in llama.cpp \(build) (src/llama-arch.cpp).", bundle: .module)
        case .everyQuantSplit(let labels), .splitQuantsUnusable(let labels):
            let list = SentenceGlue.current.list(labels)
            return String(localized: "\(list). The repo does not list every part, or not under the names llama.cpp expects, so they cannot be downloaded.", bundle: .module)
        case .ggufHeaderUnreadable(let problem, let listed):
            let message = problem.localizedMessage
            return listed.map {
                String(localized: "\(message). Architecture `\($0)` comes from Hugging Face's own summary.", bundle: .module)
            } ?? String(localized: "\(message).", bundle: .module)
        case .ggufHeaderPartial(let read, let declared, let sample, let version, let tensors):
            let file = sample.map { "`\($0)`" } ?? String(localized: "the sample file", bundle: .module)
            let keys = CheckerNumbers.integer(read)
            let total = CheckerNumbers.integer(Int(clamping: declared))
            let count = CheckerNumbers.integer(Int(clamping: tensors))
            return String(localized: "Read \(keys) of \(total) keys from the start of \(file) (the rest is tokenizer data); GGUF v\(String(version)), \(count) tensors.", bundle: .module)
        case .ggufHeaderRead(let keys, let sample, let version, let tensors):
            let file = sample.map { "`\($0)`" } ?? String(localized: "the sample file", bundle: .module)
            let read = CheckerNumbers.integer(keys)
            let count = CheckerNumbers.integer(Int(clamping: tensors))
            return String(localized: "\(read) keys from \(file); GGUF v\(String(version)), \(count) tensors.", bundle: .module)
        case .projectorIgnored:
            return String(localized: "The repo ships an mmproj file; Tonamox's GGUF path loads the language model only (text in, text out).", bundle: .module)
        case .imageGenerationNotOnIPhone:
            return String(localized: "On iPhone, TonamoxImageGen runs Core ML Stable Diffusion 1.x/2.x folders that CoreMLDiffusionInspector accepts; other diffusion repos are not supported.", bundle: .module)
        case .mfluxUnverified:
            return String(localized: "The checker sizes the pipeline (peak ≈ 2.2× the weights) but does not check that mflux knows it; mflux runs FLUX.1 schnell / dev and fine-tunes of them.", bundle: .module)
        case .gated:
            return String(localized: "Accept the terms on huggingface.co and save a token in the Keychain (`download.huggingface`) before downloading.", bundle: .module)
        case .noLicense:
            return String(localized: "The model card declares no license; you may not have the right to ship it.", bundle: .module)
        case .nonCommercialLicense: return String(localized: "Not for commercial apps.", bundle: .module)
        case .customLicense(_, let link):
            return link.map { String(localized: "Read its terms before shipping (\($0)).", bundle: .module) }
                ?? String(localized: "Read its terms before shipping.", bundle: .module)
        case .restrictedLicense(_, let link):
            return link.map { String(localized: "Community / RAIL-style terms; read them before shipping (\($0)).", bundle: .module) }
                ?? String(localized: "Community / RAIL-style terms; read them before shipping.", bundle: .module)
        case .license: return String(localized: "From the model card.", bundle: .module)
        case .shortContext(let tokens):
            let count = CheckerNumbers.integer(tokens)
            return String(localized: "Prompt plus answer past \(count) tokens degrades or fails; a catalog entry caps it with `maxContextLength`.", bundle: .module)
        case .trainedContext(let tokens):
            return String(localized: "A catalog entry caps it with `maxContextLength` \(String(tokens)).", bundle: .module)
        }
    }

    /// The refusal of every GGUF on a chip without the instruction, in the checker, the pickers and the downloads.
    static var ggufNeedsNewerChip: String {
        String(localized: "GGUF models need the ARM dot-product instruction, which this device's chip lacks: they run on an A13 chip or later and, on iPad, also on an M1 or later. MLX models, remote models and, where the system offers it, Apple Intelligence do not need the instruction.", bundle: .module)
    }

    private static func fitTitle(_ verdict: FitVerdict, target: DevicePreset) -> String {
        let device = HFFitText.deviceName(target)
        switch verdict {
        case .sizeAsShipped:
            return String(localized: "Size as shipped", bundle: .module)
        case .tooLarge:
            return String(localized: "Too large for \(device)", bundle: .module)
        case .layerStreamingOff:
            return target.id == DevicePreset.thisDeviceID
                ? String(localized: "Won't run here: only by layer streaming, which is off on iPhone and iPad", bundle: .module)
                : String(localized: "Won't run on \(device): only by layer streaming", bundle: .module)
        case .layerStreamingOnly:
            return String(localized: "Only by layer streaming on \(device)", bundle: .module)
        case .tight:
            return String(localized: "Tight fit on \(device)", bundle: .module)
        case .fits:
            return String(localized: "Fits \(device)", bundle: .module)
        case .fitsWithExpertOffload:
            return String(localized: "Fits with expert offload on \(device)", bundle: .module)
        case .versionsFit(let fitting, let total):
            return String(localized: "\(fitting) of \(total) versions (quantizations) fit \(device)", bundle: .module)
        }
    }

    private static func fitDetail(subject: FitSubject, fit: FitEstimate, device: String) -> String {
        let name = switch subject {
        case .weights: String(localized: "The weights", bundle: .module)
        case .recommendedVersion(let label): String(localized: "Recommended version \(label)", bundle: .module)
        }
        if let plan = fit.expertOffload {
            let resident = CheckerNumbers.decimal(plan.residentGB, digits: 1)
            let budget = CheckerNumbers.decimal(fit.budgetGB, digits: 1)
            let weights = CheckerNumbers.decimal(plan.residentWeightsGB, digits: 1)
            let cache = CheckerNumbers.decimal(plan.cacheGB, digits: 2)
            let context = CheckerNumbers.integer(plan.contextLength)
            let buffers = CheckerNumbers.decimal(HardwareAnalyzer.offloadComputeBufferGB + HardwareAnalyzer.offloadOverheadGB,
                                                 digits: 1)
            let mapped = CheckerNumbers.decimal(plan.mappedExpertsGB, digits: 1)
            let detail = String(localized: "\(name): resident ≈ \(resident) of \(budget) GB (\(weights) GB of non-expert weights, \(cache) GB of KV cache and state at \(context) tokens, \(buffers) GB of buffers); the routed experts (≈ \(mapped) GB) stay mapped from flash and are read per token. Context capped at \(context) tokens. Decode is slower and depends on the storage; prompt processing runs the experts on the CPU. Not measured on a device.", bundle: .module)
            guard let lookupTableGB = fit.lookupTableGB else { return detail }
            let table = CheckerNumbers.decimal(lookupTableGB, digits: 1)
            let extra = String(localized: "Another \(table) GB are read from storage as needed.", bundle: .module)
            return SentenceGlue.current.sentences([detail, extra])
        }
        let detail = String(localized: "\(name): \(fit.localizedSummary) on \(device).", bundle: .module)
        switch FindingFact.fit(subject, fit, tally: nil).fitVerdict {
        case .layerStreamingOff?: return SentenceGlue.current.sentences([detail, HFFitText.layerStreamingOff])
        case .layerStreamingOnly?:
            return SentenceGlue.current.sentences([detail, String(localized: "Decode is much slower than a full load.", bundle: .module)])
        case .tight?:
            return SentenceGlue.current.sentences([detail, String(localized: "Under 20 % headroom.", bundle: .module)])
        case .sizeAsShipped?, .tooLarge?, .fits?, .fitsWithExpertOffload?, .versionsFit?, nil: return detail
        }
    }

    private static func kvDetail(_ kv: KVGrowth) -> String {
        let full = CheckerNumbers.integer(kv.fullAttentionLayers)
        let layers = CheckerNumbers.integer(kv.layers)
        var parts = [String(localized: "\(full) of \(layers) layers keep the whole context", bundle: .module)]
        if kv.slidingLayers > 0 {
            let sliding = CheckerNumbers.integer(kv.slidingLayers)
            let window = CheckerNumbers.integer(kv.slidingWindow)
            parts.append(kv.prefillStep.map { step in
                let peak = CheckerNumbers.integer(kv.slidingWindow + step - 1)
                let chunk = CheckerNumbers.integer(step)
                return String(localized: "\(sliding) keep the last \(window) tokens (up to \(peak) while the prompt is prefilled \(chunk) tokens at a time)", bundle: .module)
            } ?? String(localized: "\(sliding) keep the last \(window) tokens once decoding starts; the runtime prefills the whole prompt in one pass, so until then they hold all of it", bundle: .module))
        }
        if kv.recurrentLayers > 0 {
            let recurrent = CheckerNumbers.integer(kv.recurrentLayers)
            let state = CheckerNumbers.decimal(Double(kv.recurrentStateBytes) / 1_048_576, digits: 1)
            parts.append(String(localized: "\(recurrent) keep a fixed \(state) MB state", bundle: .module))
        }
        if let index = kv.indexerBytesPerToken {
            let size = CheckerNumbers.decimal(Double(index) / 1024, digits: 1)
            parts.append(String(localized: "plus \(size) KB of attention index keys per token", bundle: .module))
        }
        let context = CheckerNumbers.integer(kv.sampleContext)
        let peak = CheckerNumbers.megabytes(kv.peakBytes)
        let uniform = CheckerNumbers.megabytes(kv.uniformBytes)
        let sizes = kv.peakBytes == kv.decodingBytes
            ? String(localized: "At \(context) tokens: \(peak) MB (\(uniform) MB if every layer kept it).", bundle: .module)
            : String(localized: "At \(context) tokens: \(peak) MB at the prefill peak, \(CheckerNumbers.megabytes(kv.decodingBytes)) MB once decoding starts (\(uniform) MB if every layer kept it).", bundle: .module)
        let glue = SentenceGlue.current
        return glue.sentences([glue.closed(glue.clauses(parts)), sizes])
    }

    private static func kvDetail(_ kv: KVFullSize) -> String {
        let global = CheckerNumbers.integer(kv.fullAttentionLayers)
        let sliding = CheckerNumbers.integer(kv.slidingLayers)
        let globalShape = "\(kv.globalHeads) × \(kv.globalWidth)"
        let shape = "\(kv.heads) × \(kv.width)"
        var parts = [String(localized: "llama.cpp sizes every cached layer for the whole context: \(global) global at \(globalShape), \(sliding) sliding-window at \(shape)", bundle: .module)]
        if kv.cachedLayers < kv.layers {
            let shared = CheckerNumbers.integer(kv.layers - kv.cachedLayers)
            parts.append(String(localized: "\(shared) reuse an earlier layer's cache", bundle: .module))
        } else if kv.cachedLayers > kv.layers {
            let slots = CheckerNumbers.integer(kv.cachedLayers)
            let blocks = CheckerNumbers.integer(kv.layers)
            parts.append(String(localized: "a looped core gives \(slots) cache slots over \(blocks) blocks", bundle: .module))
        }
        if let state = kv.convolutionStateBytes {
            let size = CheckerNumbers.decimal(Double(state) / 1_048_576, digits: 1)
            parts.append(String(localized: "plus \(size) MB of convolution state", bundle: .module))
        }
        let context = CheckerNumbers.integer(kv.sampleContext)
        let sampled = CheckerNumbers.megabytes(kv.sampledBytes)
        let sizes = kv.uniform.map { uniform in
            let all = CheckerNumbers.megabytes(uniform.bytes)
            let headerShape = "\(uniform.heads) × \(uniform.width)"
            return String(localized: "At \(context) tokens: \(sampled) MB (\(all) MB with every layer at \(headerShape)).", bundle: .module)
        } ?? String(localized: "At \(context) tokens: \(sampled) MB.", bundle: .module)
        let glue = SentenceGlue.current
        return glue.sentences([glue.closed(glue.clauses(parts)), sizes])
    }

    private static func mergedHint(_ base: String?) -> String {
        base.map { String(localized: "Look for a merged GGUF of `\($0)` instead.", bundle: .module) }
            ?? String(localized: "Look for a merged GGUF of the base model instead.", bundle: .module)
    }

    /// `Hugging Face tags (lora)`.
    private static func signalText(_ signal: ArtifactSignal?, evidence: String?) -> String {
        let name = signal?.localizedLabel ?? String(localized: "A signal", bundle: .module)
        return evidence.map { SentenceGlue.current.note($0, after: name) } ?? name
    }

    private static func code(_ names: [String]) -> String {
        SentenceGlue.current.list(names.map { "`\($0)`" })
    }

    private static func tensorList(_ items: [TensorPrefixCount], suffix: String) -> String {
        SentenceGlue.current.list(items.map { item in
            let name = "`\(item.name)\(suffix)`"
            guard let tensors = item.tensors else { return name }
            let count = CheckerNumbers.integer(tensors)
            let note = String(localized: "(\(count) tensors)", bundle: .module)
            return SentenceGlue.current == .latin ? name + " " + note : name + note
        })
    }
}

extension VersionTally {
    /// Core's tally sentence, translated: `3 of 5 single-file versions load fully, 1 only by streaming.`
    var localizedText: String {
        let fitting = CheckerNumbers.integer(loading)
        let all = CheckerNumbers.integer(total)
        var parts = [singleFileOnly
            ? String(localized: "\(fitting) of \(all) single-file versions load fully", bundle: .module)
            : String(localized: "\(fitting) of \(all) versions load fully", bundle: .module)]
        if expertOffload > 0 {
            parts.append(String(localized: "\(CheckerNumbers.integer(expertOffload)) only with expert offload", bundle: .module))
        }
        if streaming > 0 {
            parts.append(String(localized: "\(CheckerNumbers.integer(streaming)) only by streaming", bundle: .module))
        }
        if layerStreamingOff > 0 {
            parts.append(String(localized: "\(CheckerNumbers.integer(layerStreamingOff)) only by layer streaming, which is off on iPhone and iPad", bundle: .module))
        }
        return SentenceGlue.current.closed(SentenceGlue.current.clauses(parts))
    }
}

extension NonGenerativeReason {
    var localizedText: String {
        switch self {
        case .pipeline(let tag): String(localized: "pipeline `\(tag)`", bundle: .module)
        case .architectures(let names):
            String(localized: "architecture \(SentenceGlue.current.list(names.map { "`\($0)`" }))", bundle: .module)
        case .encoderModelType(let type): String(localized: "encoder model type `\(type)`", bundle: .module)
        case .embeddingTags(let tags):
            String(localized: "tags \(SentenceGlue.current.list(tags.map { "`\($0)`" }))", bundle: .module)
        case .embeddingName(let name): String(localized: "an embedding model by name (`\(name)`)", bundle: .module)
        }
    }
}

extension ArtifactSignal {
    var localizedLabel: String {
        switch self {
        case .ggufType: String(localized: "GGUF general.type", bundle: .module)
        case .ggufArchitecture: String(localized: "GGUF general.architecture", bundle: .module)
        case .ggufAdapterKeys: String(localized: "GGUF adapter keys", bundle: .module)
        case .loraTensorNames: String(localized: "LoRA tensor names", bundle: .module)
        case .huggingFaceTags: String(localized: "Hugging Face tags", bundle: .module)
        case .adapterFiles: String(localized: "Adapter files", bundle: .module)
        case .nameToken: String(localized: "File or repo name", bundle: .module)
        case .configArchitecture: String(localized: "config.json architectures", bundle: .module)
        }
    }
}

extension FetchedResource {
    var localizedLabel: String {
        switch self {
        case .repository: String(localized: "repository listing", bundle: .module)
        case .config: "config.json"
        case .weightIndex: "model.safetensors.index.json"
        case .safetensorsHeader: String(localized: "safetensors header", bundle: .module)
        case .ggufHeader: String(localized: "GGUF header", bundle: .module)
        }
    }
}

extension FetchProblem {
    /// Core's message translated; only a system error text (`reason == .other`, no status) stays as Core wrote it.
    var localizedMessage: String {
        let resource = subject.localizedLabel
        switch statusCode {
        case 401?, 403?:
            let code = String(statusCode ?? 0)
            return String(localized: "\(resource): HTTP \(code) — gated or private, a Hugging Face token is required", bundle: .module)
        case 404?:
            return String(localized: "\(resource): not found (HTTP 404)", bundle: .module)
        case HuggingFaceRateLimit.statusCode?:
            return String(localized: "\(resource): Hugging Face limits how many requests it answers. Try again in a few minutes.", bundle: .module)
        case let code?:
            return SentenceGlue.current.labeled(resource, "HTTP \(code)")
        case nil:
            break
        }
        switch reason {
        case .noResponse:
            return String(localized: "\(resource): no HTTP response", bundle: .module)
        case .invalidRepositoryID(let repo):
            return String(localized: "Not a Hugging Face repository id: \(repo)", bundle: .module)
        case .unexpectedListing:
            return String(localized: "Unexpected repository listing format", bundle: .module)
        case .notSafetensorsHeader(let path):
            return String(localized: "\(path): not a safetensors header", bundle: .module)
        case .unreadableSafetensorsHeader(let path):
            return String(localized: "\(path): unreadable safetensors header", bundle: .module)
        case .other, .rateLimited:
            return message
        }
    }
}
