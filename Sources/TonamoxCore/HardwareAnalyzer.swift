import Foundation
#if os(iOS) || os(tvOS) || os(watchOS)
import UIKit
#endif

// MARK: - HardwareProfile

/// Snapshot of the device's memory capabilities.
///
/// On Apple Silicon the GPU and CPU share a unified memory pool,
/// so ``totalMemoryGB`` represents the single budget for both inference
/// and the rest of the system.
public struct HardwareProfile: Sendable {

    /// Total physical RAM in gigabytes.
    public let totalMemoryGB: Double

    /// Memory a model may fill, in gigabytes. On iOS ``HardwareProfile/current()`` puts the app's memory limit
    /// here (``HardwareProfile/memoryLimitBytes()``), so verdicts and load guards do not shrink while a model is
    /// loaded; on macOS it reads real reclaimable memory from the kernel.
    public let availableMemoryGB: Double

    /// A human-readable device or chip identifier (e.g. "iPhone", "Apple M2 Pro").
    public let deviceName: String

    /// Unified-memory bandwidth in GB/s for this chip, or `nil` when unknown.
    ///
    /// Decode speed is bandwidth-bound, so this is what turns a RAM-fit answer
    /// into a wall-clock one. Published spec figures; conservative for binned
    /// variants (M3 Max 300 not 400, M4 Max 410 not 546). `nil` on iOS and for
    /// unrecognised chips — better no estimate than a guessed one.
    public let memoryBandwidthGBs: Double?

    /// Whether the chip runs GGUF models. `false` only on an iPhone or iPad chip before the A13, which lacks the ARM
    /// dot-product instruction the iOS build of llama.cpp uses; MLX models do not need it.
    public let runsGGUF: Bool

    public init(
        totalMemoryGB: Double,
        availableMemoryGB: Double,
        deviceName: String,
        memoryBandwidthGBs: Double? = nil,
        runsGGUF: Bool = true
    ) {
        self.totalMemoryGB = totalMemoryGB
        self.availableMemoryGB = availableMemoryGB
        self.deviceName = deviceName
        self.memoryBandwidthGBs = memoryBandwidthGBs
        self.runsGGUF = runsGGUF
    }

    /// The same device with another memory reading.
    func withAvailableMemory(_ gigabytes: Double) -> HardwareProfile {
        HardwareProfile(totalMemoryGB: totalMemoryGB, availableMemoryGB: gigabytes, deviceName: deviceName,
                        memoryBandwidthGBs: memoryBandwidthGBs, runsGGUF: runsGGUF)
    }

    /// Detects the current device's hardware profile.
    public static func current() -> HardwareProfile {
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        let totalGB = total / 1_073_741_824 // 1 GB

        // Measure, don't guess — `availableMemoryBytes()` reads the OS on every platform. The
        // fraction-of-RAM fallback survives ONLY here, because this value drives estimates a user
        // reads (fit badges, sizing) where a rough number beats no number. Anything that decides
        // whether it is safe to allocate must use `availableMemoryBytes()` directly and treat
        // `nil` as danger, not fall back to this. On iOS this is a fixed limit, so the load gate
        // (`ModelManager.evictionsBeforeLoading`) takes the resident models off it.
        #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        let measuredBytes = memoryLimitBytes()
        #else
        let measuredBytes = availableMemoryBytes()
        #endif
        let availableGB = measuredBytes.map { Double($0) / 1_073_741_824 }
            ?? (totalGB * 0.6)

        let name: String
        #if os(iOS) || os(tvOS)
        name = UIDevice.current.name
        #elseif os(macOS)
        name = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
        #else
        name = "Apple Device"
        #endif

        return HardwareProfile(
            totalMemoryGB: totalGB,
            availableMemoryGB: availableGB,
            deviceName: name,
            memoryBandwidthGBs: detectMemoryBandwidthGBs(),
            runsGGUF: GGUFChipSupport.isAvailable
        )
    }

    /// Published unified-memory bandwidth per Apple Silicon chip (GB/s).
    /// Longest names first — "Apple M1 Pro" must not match the bare "M1" row.
    private static let bandwidthTable: [(chip: String, gbs: Double)] = [
        ("M1 Ultra", 800), ("M1 Max", 400), ("M1 Pro", 200), ("M1", 68),
        ("M2 Ultra", 800), ("M2 Max", 400), ("M2 Pro", 200), ("M2", 100),
        ("M3 Ultra", 800), ("M3 Max", 300), ("M3 Pro", 150), ("M3", 100),
        ("M4 Max", 410), ("M4 Pro", 273), ("M4", 120),
    ]

    /// `nil` on iOS (no reliable public source) and for chips we don't know.
    static func detectMemoryBandwidthGBs() -> Double? {
        #if os(macOS)
        guard let brand = DeviceIdentity.sysctlString("machdep.cpu.brand_string") else { return nil }
        return bandwidthTable.first { brand.contains($0.chip) }?.gbs
        #else
        return nil
        #endif
    }


    /// Replaces the OS query for the current task (tests pin a reading; two live readings never match).
    @TaskLocal package static var availableMemoryReaderOverride: (@Sendable () -> Int?)?

    /// Bytes the process may still allocate, or `nil` when the platform cannot tell us.
    ///
    /// This is the ONE place that asks the OS. On iOS `os_proc_available_memory()` returns 0 in two
    /// very different situations — the process is at or over its jetsam limit, or it is not an app
    /// at all (the XCTest runner) — and we cannot tell them apart. Reporting *unknown* instead of
    /// substituting a fraction-of-RAM guess is the whole point: that guess claimed gigabytes were
    /// free at the exact moment the app was about to be jetsammed, so every pressure check built on
    /// it read "plenty of room" precisely when it should have fired. Callers decide what unknown
    /// means for them — safety-critical ones must assume the worst.
    ///
    /// Answers from ``availableMemoryReaderOverride`` when one is bound for the current task.
    public nonisolated static func availableMemoryBytes() -> Int? {
        if let availableMemoryReaderOverride { return availableMemoryReaderOverride() }
        #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        let available = os_proc_available_memory()
        return available > 0 ? Int(available) : nil
        #elseif os(macOS)
        return macReclaimableMemoryGB().map { Int($0 * 1_073_741_824) }
        #else
        return nil
        #endif
    }

    #if os(macOS)
    /// Free + reclaimable memory reported by the kernel, in GB.
    ///
    /// `free + inactive + purgeable` is what the system can hand out without
    /// swapping. Returns `nil` if the kernel query fails, so the caller can fall
    /// back to the old heuristic.
    static func macReclaimableMemoryGB() -> Double? {
        guard let stats = hostMemoryPages() else { return nil }
        let pages = Double(stats.free_count) + Double(stats.inactive_count) + Double(stats.purgeable_count)
        let pageSize = Double(sysconf(_SC_PAGESIZE))   // vm_page_size is a mutable global — not Sendable
        return pages * pageSize / 1_073_741_824
    }
    #endif
}

// MARK: - ModelFitLevel

/// How well a model fits the device's available memory.
///
/// Mirrors llmfit's `FitLevel` adapted for Apple's unified-memory architecture.
/// The ``streamingRequired`` level indicates the model is too large for monolithic
/// loading but can run via layer-streaming (one transformer layer at a time).
public enum ModelFitLevel: Comparable, Sendable {
    /// Recommended memory met with >40 % headroom.
    case excellent
    /// Fits comfortably with 20-40 % headroom.
    case good
    /// Runnable but tight (<20 % headroom).
    case marginal
    /// Too large for full load, but viable with layer-streaming.
    /// Only applicable to GGUF models — MLX models cannot stream layers.
    case streamingRequired
    /// Exceeds available memory even with streaming — not viable on this device.
    case tooLarge

    /// Short label for display in UI.
    public var label: String {
        switch self {
        case .excellent:          "Excellent"
        case .good:               "Good"
        case .marginal:           "Marginal"
        case .streamingRequired:  "Streaming"
        case .tooLarge:           "Too Large"
        }
    }

    /// SF Symbol name for the fit badge.
    public var systemImage: String {
        switch self {
        case .excellent:          "checkmark.seal.fill"
        case .good:               "checkmark.circle.fill"
        case .marginal:           "exclamationmark.triangle.fill"
        case .streamingRequired:  "arrow.down.circle.fill"
        case .tooLarge:           "xmark.octagon.fill"
        }
    }

    /// Whether inference is possible on this device (with any backend).
    public var isRunnable: Bool {
        switch self {
        case .excellent, .good, .marginal, .streamingRequired: return true
        case .tooLarge: return false
        }
    }

    /// The level as `platform` can act on it: ``streamingRequired`` is ``tooLarge`` where the layer-streaming tier
    /// is off (``TargetOS/allowsLayerStreaming``). A fit with expert offload is ``marginal`` and stays runnable.
    public func on(_ platform: TargetOS) -> ModelFitLevel {
        self == .streamingRequired && !platform.allowsLayerStreaming ? .tooLarge : self
    }
}

// MARK: - ModelCompatibility

/// Hardware compatibility assessment for a single ``Model``.
public struct ModelCompatibility: Sendable {

    /// The model being assessed.
    public let model: Model

    /// How well the model fits the device.
    public let fitLevel: ModelFitLevel

    /// Estimated runtime memory footprint in GB (weights + KV cache + overhead).
    public let requiredMemoryGB: Double

    /// Memory available to the process in GB.
    public let availableMemoryGB: Double

    /// Estimated decode speed in tokens/sec, or `nil` when the chip's memory
    /// bandwidth is unknown (iOS, unrecognised chips). For a mixture of experts
    /// this is the low end of ``estimatedDecodeTokensPerSecondRange``.
    ///
    /// Fitting in RAM is only half the answer: a model that fits but decodes at
    /// 3 tok/s is unusable, and reporting it as ``ModelFitLevel/excellent`` is
    /// actively misleading. See ``speedLevel``.
    public let estimatedDecodeTokensPerSecond: Double?

    /// Uncalibrated decode range for a mixture of experts (no MoE has been measured
    /// yet); `nil` for dense models, whose estimate is a single figure.
    public let estimatedDecodeTokensPerSecondRange: ClosedRange<Double>?

    /// Set when a GGUF mixture of experts fits only with its routed experts mapped from the file: ``fitLevel`` is
    /// then ``ModelFitLevel/marginal`` and ``requiredMemoryGB`` is ``ExpertOffloadPlan/residentGB``. `nil` otherwise.
    public let expertOffload: ExpertOffloadPlan?

    /// Set when the model is a GGUF and the device's chip cannot run any (``HardwareProfile/runsGGUF``):
    /// ``fitLevel`` is then ``ModelFitLevel/tooLarge`` whatever its size, and memory is not the reason.
    public internal(set) var needsNewerChip = false

    /// Percentage of available memory consumed (0–100+).
    public var utilizationPercent: Double {
        guard availableMemoryGB > 0 else { return 100 }
        return (requiredMemoryGB / availableMemoryGB) * 100
    }

    /// How the model *feels* to use, independent of whether it fits.
    public var speedLevel: SpeedLevel {
        guard let tps = estimatedDecodeTokensPerSecond else { return .unknown }
        switch tps {
        case ..<5:   return .unusable
        case ..<15:  return .slow
        case ..<40:  return .usable
        default:     return .fast
        }
    }

    /// Seconds to produce a `tokens`-long answer, or `nil` if speed is unknown.
    public func estimatedResponseSeconds(tokens: Int = 500) -> Double? {
        guard let tps = estimatedDecodeTokensPerSecond, tps > 0 else { return nil }
        return Double(tokens) / tps
    }

    /// The honest one-liner: RAM **and** wall-clock.
    public var verdict: String {
        guard !needsNewerChip else { return "Needs a newer chip" }
        guard let tps = estimatedDecodeTokensPerSecond else { return fitLevel.label }
        if let range = estimatedDecodeTokensPerSecondRange {
            return String(format: "%@ · ~%.0f–%.0f tok/s (%@, uncalibrated MoE)",
                          fitLevel.label, range.lowerBound, range.upperBound, speedLevel.label)
        }
        return String(format: "%@ · ~%.0f tok/s (%@)", fitLevel.label, tps, speedLevel.label)
    }
}

// MARK: - SpeedLevel

/// Decode speed banded into what a user actually experiences.
public enum SpeedLevel: String, Sendable, CaseIterable {
    /// Faster than reading speed.
    case fast
    /// Keeps up with reading; fine for chat.
    case usable
    /// Noticeably slow — minutes per long answer.
    case slow
    /// Fits in RAM, but too slow to interact with.
    case unusable
    /// Bandwidth unknown for this chip; no estimate made.
    case unknown

    public var label: String {
        switch self {
        case .fast:     "fast"
        case .usable:   "usable"
        case .slow:     "slow"
        case .unusable: "too slow"
        case .unknown:  "speed unknown"
        }
    }
}

// MARK: - Model + Runtime Memory Estimate

public extension Model {

    /// Estimated runtime memory in GB for **monolithic** (full-load) inference.
    ///
    /// Formula: model weights (``weightsInMemoryMB``) + framework overhead + GQA-aware KV cache estimate
    /// at ``admissionContextLength``.
    /// For GGUF models this uses llama.cpp overhead (~200 MB); for MLX it uses ~500 MB.
    var estimatedRuntimeMemoryGB: Double {
        let weightsGB = Double(weightsInMemoryMB) / 1024.0
        let overheadGB = format == .gguf ? 0.2 : 0.5
        let kvCacheGB = estimatedKVCacheGB(contextLength: admissionContextLength)
        return weightsGB + overheadGB + kvCacheGB
    }

    /// The window memory admission counts: a GGUF's chosen window as the llama.cpp backend applies it, else 2,048.
    var admissionContextLength: Int {
        guard format == .gguf, let chosen = contextWindowOverride else { return 2048 }
        return HardwareAnalyzer.chosenContextWindow(chosen, for: self)
    }

    /// Estimated runtime memory in GB for **layer-streaming** inference.
    ///
    /// Only the current layer + prefetched next layer + embedding + KV cache are in memory.
    /// This allows running models that far exceed device RAM.
    var estimatedStreamingMemoryGB: Double {
        let perLayerGB = estimatedPerLayerGB
        let embeddingGB = perLayerGB  // embedding table is roughly one layer's size
        let kvCacheGB = estimatedKVCacheGB(contextLength: 1024)  // reduced context in streaming
        let overheadGB = 0.1  // minimal framework overhead
        // Two layers in memory (current + prefetched) + embedding + KV cache
        return (perLayerGB * 2) + embeddingGB + kvCacheGB + overheadGB
    }

    /// Estimated size of a single transformer layer in GB.
    /// Approximation: total weights / num_layers (assumes ~95% of weights are in layers).
    var estimatedPerLayerGB: Double {
        let weightsGB = Double(weightsInMemoryMB) / 1024.0
        let layers = Double(max(numLayers, 1))
        return (weightsGB * 0.95) / layers
    }

    /// KV cache and recurrent state at `contextLength`, in MiB; `nil` without KV metadata, where
    /// ``estimatedKVCacheGB(contextLength:)`` would only guess.
    public func estimatedKVCacheMB(contextLength: Int) -> Int? {
        guard kvHeads > 0, headDim > 0 else { return nil }
        return Int((estimatedKVCacheGB(contextLength: contextLength) * 1024).rounded())
    }

    /// GQA-aware KV cache estimate in GB, per layer type when ``kvLayers`` is known.
    ///
    /// Modern models (Llama 3, Mistral, Qwen2) use grouped-query attention
    /// with fewer KV heads than query heads, reducing KV cache by 4-8x.
    /// Formula: `2 * n_layers * n_kv_heads * head_dim * seq_len * bytes / 1 GB`.
    /// With ``kvLayers``, sliding layers stop at their prefill peak (``KVCacheLayout/slidingPrefillStep``)
    /// and recurrent layers add a fixed state; see ``KVCacheLayout/cacheBytes(contextLength:kvHeads:headDim:)``.
    ///
    /// Without KV metadata (kvHeads == 0, e.g. older MLX entries), returns a flat 0.15 GB.
    func estimatedKVCacheGB(contextLength: Int) -> Double {
        guard kvHeads > 0, headDim > 0 else {
            return 0.15
        }
        let layout = kvLayers ?? KVCacheLayout(fullAttentionLayers: max(numLayers, 0))
        return layout.cacheBytes(contextLength: contextLength, kvHeads: kvHeads, headDim: headDim) / 1_073_741_824
    }
}

// MARK: - HardwareAnalyzer

/// Analyzes hardware capabilities against the model catalog to determine
/// which models can run on the current device.
///
/// Inspired by [llmfit](https://github.com/AlexsJones/llmfit), simplified
/// for Apple's unified-memory architecture where GPU and CPU share one pool.
///
/// ```swift
/// let results = HardwareAnalyzer.compatibleModels()
/// for result in results where result.fitLevel != .tooLarge {
///     print("\(result.model.displayName): \(result.fitLevel.label)")
/// }
/// ```
// MARK: - ModelKind (runtime memory profile)

/// The runtime memory profile of a downloadable model — its peak RAM relative to the on-disk
/// weight size differs sharply by kind, so the compatibility filter must not treat them alike.
public enum ModelKind: Sendable {
    /// Text LLM (GGUF/MLX): peak ≈ weights + framework overhead + a modest KV cache.
    case llm
    /// Diffusion / image generation (FLUX, SD): peak ≈ **~2×** the weights — the text encoder,
    /// VAE, and activation/latent buffers are co-resident. MEASURED: FLUX schnell 4-bit, 9.2 GB
    /// on disk → ~20 GB peak footprint on an M1 Pro.
    case diffusion

    /// Multiplier from on-disk weight size to estimated peak resident memory.
    public var peakMultiplier: Double {
        switch self {
        case .llm:       1.15
        case .diffusion: 2.2
        }
    }
}

public enum HardwareAnalyzer {

    /// Compatibility of a **raw download** (a HuggingFace search hit) with this device, from its size
    /// alone. Unlike ``assess(_:profile:)`` this has no catalog metadata, so it estimates peak memory
    /// as `weights × kind.peakMultiplier` — the `kind` is what keeps a 6.8 GB FLUX from being called
    /// "excellent" when its real peak is ~15 GB. Streaming applies to LLMs only (diffusion can't stream).
    public static func fitLevel(
        forWeightsBytes bytes: Int,
        kind: ModelKind,
        profile: HardwareProfile = .current()
    ) -> ModelFitLevel {
        let weightsGB = Double(bytes) / 1_073_741_824
        let available = profile.availableMemoryGB
        guard weightsGB > 0, available > 0 else { return .tooLarge }
        let ratio = peakMemoryGB(forWeightsBytes: bytes, kind: kind) / available
        switch ratio {
        case ..<0.6: return .excellent
        case ..<0.8: return .good
        case ..<1.0: return .marginal
        default:
            // LLM weights can be layer-streamed while the page cache holds ≥1/3 of them; diffusion cannot.
            if kind == .llm, weightsGB <= 3.0 * available { return .streamingRequired }
            return .tooLarge
        }
    }

    /// Estimated peak resident memory in GB for a download of `bytes`: `weights × kind.peakMultiplier`.
    public static func peakMemoryGB(forWeightsBytes bytes: Int, kind: ModelKind) -> Double {
        Double(bytes) / 1_073_741_824 * kind.peakMultiplier
    }

    /// Analyze `models` (by default ``Model/listedModels``, which leaves uncensored ones out) against the current
    /// device hardware.
    ///
    /// Results are sorted with `.tooLarge` models last; otherwise downloaded models first, then better fit, then
    /// lower memory utilization.
    public static func compatibleModels(
        from models: [Model] = Model.listedModels,
        profile: HardwareProfile = .current()
    ) -> [ModelCompatibility] {
        models
            .map { assess($0, profile: profile) }
            .sorted { lhs, rhs in
                // tooLarge always last
                if lhs.fitLevel != .tooLarge && rhs.fitLevel == .tooLarge { return true }
                if lhs.fitLevel == .tooLarge && rhs.fitLevel != .tooLarge { return false }

                // Downloaded first
                if lhs.model.isDownloaded != rhs.model.isDownloaded {
                    return lhs.model.isDownloaded
                }

                // Better fit first
                if lhs.fitLevel != rhs.fitLevel {
                    return lhs.fitLevel < rhs.fitLevel
                }

                // Lower utilization (more headroom) is better
                return lhs.utilizationPercent < rhs.utilizationPercent
            }
    }

    /// Analyze the listed models of a specific purpose (``Model/textModels``, ``Model/visionModels`` or
    /// ``Model/specializedModels``), so uncensored ones are left out.
    public static func compatibleModels(
        purpose: Model.Purpose,
        profile: HardwareProfile = .current()
    ) -> [ModelCompatibility] {
        let filtered: [Model]
        switch purpose {
        case .text:
            filtered = Model.textModels
        case .vision:
            filtered = Model.visionModels
        case .visionSpecialized:
            filtered = Model.specializedModels
        }
        return compatibleModels(from: filtered, profile: profile)
    }

    /// KV-aware context window for `model` on this device, right now.
    ///
    /// Backends used to hardcode a platform tier (2048 on iOS, 8192 on macOS),
    /// which collapsed every model's window regardless of what it supported —
    /// a low-KV hybrid model was capped like a KV-heavy dense one. This derives
    /// the window from the model's own GQA-aware KV cost and the memory left
    /// after weights, so each model gets the window it can actually afford.
    ///
    /// Sliding-window and recurrent layers (``Model/kvLayers``) cost less per token than
    /// full-attention ones, so a hybrid model earns a longer window than its layer count suggests.
    ///
    /// Falls back to the platform tier when the catalog lacks KV metadata
    /// (`kvHeads == 0`, e.g. MLX entries written before the checker filled it).
    ///
    /// Never exceeds ``Model/maxContextLength`` when the catalog declares one.
    ///
    /// - Parameter availableGB: override the live memory reading (for tests).
    public static func recommendedContextWindow(
        for model: Model,
        availableGB: Double? = nil
    ) -> Int {
        let affordable = memoryBasedContextWindow(for: model, availableGB: availableGB)
        guard let supported = model.maxContextLength, supported > 0 else { return affordable }
        return min(affordable, supported)
    }

    /// The largest window this platform sizes or accepts: 32,768 tokens on a Mac, 8,192 elsewhere.
    #if os(macOS)
    public static let platformContextCeiling = 32_768
    #else
    public static let platformContextCeiling = 8192
    #endif

    /// The largest window a caller may choose for `model`: ``platformContextCeiling``, never past
    /// ``Model/maxContextLength``.
    public static func contextWindowCeiling(for model: Model) -> Int {
        guard let supported = model.maxContextLength, supported > 0 else { return platformContextCeiling }
        return min(platformContextCeiling, supported)
    }

    /// `tokens` as the llama.cpp backend applies a chosen window: at least 512 and at most
    /// ``contextWindowCeiling(for:)``. Memory is not checked; a window past what is free can end the app.
    public static func chosenContextWindow(_ tokens: Int, for model: Model) -> Int {
        min(max(tokens, 512), contextWindowCeiling(for: model))
    }

    /// Whether `model`'s chosen window (``Model/contextWindowOverride``) fits in `profile`: `false` only when the
    /// model fits without it but its cache would make it ``ModelFitLevel/tooLarge`` or push it to layer streaming,
    /// which ignores the window. Size a user-supplied file from its header first.
    public static func chosenContextWindowFits(_ model: Model, profile: HardwareProfile) -> Bool {
        guard model.format == .gguf, model.contextWindowOverride != nil else { return true }
        let resident: Set<ModelFitLevel> = [.excellent, .good, .marginal]
        guard resident.contains(assess(model.withContextWindow(nil), profile: profile).fitLevel) else { return true }
        return resident.contains(assess(model, profile: profile).fitLevel)
    }

    /// The window the llama.cpp backend gives `model` with no chosen window: ``offloadContextWindow(for:availableGB:)``
    /// when it would run with its experts on the CPU here, else ``recommendedContextWindow(for:availableGB:)``.
    /// Reads no file, so a model without KV metadata gets the fallback tier here even when its header has some.
    public static func automaticContextWindow(
        for model: Model,
        profile: HardwareProfile = .current(),
        availableGB: Double? = nil
    ) -> Int {
        guard model.format == .gguf, assess(model, profile: profile).expertOffload != nil else {
            return recommendedContextWindow(for: model, availableGB: availableGB)
        }
        return offloadContextWindow(for: model, availableGB: availableGB)
    }

    private static func memoryBasedContextWindow(
        for model: Model,
        availableGB: Double?
    ) -> Int {
        let ceiling = platformContextCeiling
        #if os(macOS)
        let fallback = HardwareProfile.current().totalMemoryGB >= 32 ? 8192 : 4096
        #else
        let fallback = HardwareProfile.current().totalMemoryGB >= 8 ? 2048 : 1024
        #endif

        // No KV metadata — can't do the math honestly; keep the old tier.
        guard model.kvHeads > 0, model.numLayers > 0, model.headDim > 0 else { return fallback }

        // Memory left now, not the iOS limit: the KV cache is allocated on top of what the app already holds.
        let available = availableGB
            ?? HardwareProfile.availableMemoryBytes().map { Double($0) / 1_073_741_824 }
            ?? HardwareProfile.current().availableMemoryGB
        let weightsGB = Double(model.weightsInMemoryMB) / 1024.0
        let reserveGB = 0.4                       // framework overhead + safety margin
        let freeForKV = available - weightsGB - reserveGB
        guard freeForKV > 0.05 else { return 1024 }

        // Sliding and recurrent layers make the KV cost non-linear in the context, but it never shrinks as the
        // context grows, so search the largest multiple of 512 that fits.
        guard model.estimatedKVCacheGB(contextLength: 1024) <= freeForKV else { return 1024 }
        var fitting = 2                       // 1024 tokens, in 512-token steps
        var tooLarge = ceiling / 512 + 1
        while tooLarge - fitting > 1 {
            let middle = (fitting + tooLarge) / 2
            if model.estimatedKVCacheGB(contextLength: middle * 512) <= freeForKV {
                fitting = middle
            } else {
                tooLarge = middle
            }
        }
        return fitting * 512
    }

    // MARK: Expert offload

    /// Metal compute buffers with expert offload, in GB. A guess, not measured on a device: Inkling 2 alone needs about
    /// 2 copies of the logits × 256-token micro-batch × vocabulary × 4 bytes, over 0.3 GB past 157,000 tokens.
    public static let offloadComputeBufferGB = 0.3
    /// llama.cpp context and framework overhead with expert offload, in GB.
    public static let offloadOverheadGB = 0.2
    /// Share of the budget the resident part may take.
    static let offloadBudgetShare = 0.8
    /// Contexts expert offload picks from: the reference app runs Inkling 2 Mini at 1,024 tokens, and a pasted log of
    /// 45 lines leaves no room for an answer at 2,048.
    static let offloadContextRange = 1024...4096

    /// The plan when `model` is a GGUF mixture of experts with a measured footprint (``ExpertRouting/expertSizeMB``)
    /// whose resident part fits under ``offloadBudgetShare`` of `availableGB` at 1,024 tokens or more, and whose
    /// weights are at most 3 × `availableGB` (the page cache must hold a useful share of the experts).
    public static func expertOffloadPlan(for model: Model, availableGB: Double) -> ExpertOffloadPlan? {
        guard model.format == .gguf, availableGB > 0, let routing = model.experts,
              let expertsMB = routing.expertSizeMB, expertsMB > 0,
              let residentMB = routing.offloadResidentSizeMB, residentMB >= 0 else { return nil }
        let weightsGB = Double(model.weightsInMemoryMB) / 1024
        let residentWeightsGB = Double(residentMB) / 1024
        guard weightsGB <= 3 * availableGB,
              let context = offloadContext(for: model, residentWeightsGB: residentWeightsGB,
                                           availableGB: availableGB) else { return nil }
        // The route is judged at the automatic window; a chosen window is what gets allocated, so it is what counts.
        let window = model.contextWindowOverride.map { chosenContextWindow($0, for: model) } ?? context
        let cacheGB = model.estimatedKVCacheGB(contextLength: window)
        return ExpertOffloadPlan(
            residentGB: expertCacheResidentGB(model, placement: .cpu, window: window),
            residentWeightsGB: residentWeightsGB, mappedExpertsGB: Double(expertsMB) / 1024, cacheGB: cacheGB,
            contextLength: window, expertCacheGB: model.expertCache?.cacheGB ?? 0)
    }

    /// Memory `model` takes with its routed experts on the CPU, ``Model/expertCache`` included. Only `.cpu` with a
    /// measured footprint leaves the experts out; otherwise every weight counts, which overestimates.
    static func expertCacheResidentGB(_ model: Model, placement: GGUFExpertPlacement, window: Int) -> Double {
        let measuredMB = placement == .cpu ? model.experts?.offloadResidentSizeMB : nil
        let weightsGB = Double(measuredMB ?? model.weightsInMemoryMB) / 1024
        return weightsGB + model.estimatedKVCacheGB(contextLength: window) + offloadComputeBufferGB + offloadOverheadGB
            + (model.expertCache?.allocatedGB ?? 0)
    }

    /// Whether `model`'s expert cache (``Model/expertCache``) fits in `profile` with its experts placed by
    /// `placement`. `true` when there is none, or when the load would ignore it: a dense model, experts on the GPU, or
    /// a model that fits whole. `false` also when ``GGUFExpertPlacement/automatic`` finds no expert offload for a
    /// model that does not fit whole, since layer streaming has no cache. Size a user-supplied file from its header
    /// first.
    public static func expertCacheFits(_ model: Model, placement: GGUFExpertPlacement = .automatic,
                                       profile: HardwareProfile) -> Bool {
        switch expertCacheRoute(model, placement: placement, profile: profile) {
        case .ignored: return true
        case .streamsLayers: return false
        case .allocates(let forced, let window):
            return expertCacheResidentGB(model, placement: forced, window: window)
                < offloadBudgetShare * profile.availableMemoryGB
        }
    }

    /// What a load does with ``Model/expertCache``, whatever its size.
    enum ExpertCacheRoute {
        case ignored
        /// Does not fit even with the experts offloaded, and layer streaming has no cache.
        case streamsLayers
        case allocates(placement: GGUFExpertPlacement, window: Int)
    }

    static func expertCacheRoute(_ model: Model, placement: GGUFExpertPlacement,
                                 profile: HardwareProfile) -> ExpertCacheRoute {
        guard model.format == .gguf, model.expertCache != nil, model.experts != nil else { return .ignored }
        let available = profile.availableMemoryGB
        switch placement {
        case .gpu, .cpuFirstLayers(...0):
            return .ignored
        case .automatic:
            let plain = assess(model.withExpertCache(nil), profile: profile)
            guard let plan = plain.expertOffload else {
                return [.excellent, .good, .marginal].contains(plain.fitLevel) ? .ignored : .streamsLayers
            }
            let window = model.contextWindowOverride == nil
                ? offloadContextWindow(for: model, availableGB: available) : plan.contextLength
            return .allocates(placement: .cpu, window: window)
        case .cpu, .cpuFirstLayers:
            let window = model.contextWindowOverride.map { chosenContextWindow($0, for: model) }
                ?? (placement == .cpu ? offloadContextWindow(for: model, availableGB: available)
                                      : recommendedContextWindow(for: model, availableGB: available))
            return .allocates(placement: placement, window: window)
        }
    }

    /// Context window with the routed experts mapped from the file: the largest of 1,024 to 4,096 tokens (512-token
    /// steps) whose cache fits next to the resident weights under ``offloadBudgetShare``, else 1,024; never past
    /// ``Model/maxContextLength``, and past 2,048 only when ``Model/expertCache`` fits too. Without a measured
    /// footprint, ``recommendedContextWindow(for:availableGB:)``.
    ///
    /// - Parameter availableGB: override the live memory reading (for tests).
    public static func offloadContextWindow(for model: Model, availableGB: Double? = nil) -> Int {
        guard let residentMB = model.experts?.offloadResidentSizeMB else {
            return recommendedContextWindow(for: model, availableGB: availableGB)
        }
        let available = availableGB
            ?? HardwareProfile.availableMemoryBytes().map { Double($0) / 1_073_741_824 }
            ?? HardwareProfile.current().availableMemoryGB
        return offloadContext(for: model, residentWeightsGB: Double(residentMB) / 1024, availableGB: available)
            ?? min(offloadContextRange.lowerBound, model.maxContextLength.flatMap { $0 > 0 ? $0 : nil } ?? .max)
    }

    private static func offloadContext(for model: Model, residentWeightsGB: Double, availableGB: Double) -> Int? {
        let room = offloadBudgetShare * availableGB - residentWeightsGB - offloadComputeBufferGB - offloadOverheadGB
        let ceiling = model.maxContextLength.flatMap { $0 > 0 ? $0 : nil } ?? .max
        let candidates = stride(from: offloadContextRange.upperBound, through: offloadContextRange.lowerBound, by: -512)
            .map { min($0, ceiling) }
        // Past 2,048 the window also leaves room for the expert cache, so a longer automatic one never refuses it.
        let expertCacheGB = model.expertCache?.allocatedGB ?? 0
        return candidates.first {
            model.estimatedKVCacheGB(contextLength: $0) < ($0 > 2048 ? room - expertCacheGB : room)
        }
    }

    /// Assess a single model against the hardware profile.
    ///
    /// For GGUF models that don't fit in RAM, checks whether expert offload (a mixture of experts with a measured
    /// footprint, ``ModelCompatibility/expertOffload``), then layer-streaming, is viable before marking as `tooLarge`.
    /// A lookup table read from storage (``Model/lookupTableSizeMB``) is left out, and its cost is not modelled: its
    /// pages compete with offloaded experts for the page cache, and prompt speed then depends on storage.
    public static func assess(
        _ model: Model,
        profile: HardwareProfile = .current()
    ) -> ModelCompatibility {
        assess(model, profile: profile, allowsExpertOffload: true)
    }

    /// `allowsExpertOffload` `false` judges the model as before expert offload existed (``GGUFExpertPlacement/gpu``).
    static func assess(
        _ model: Model,
        profile: HardwareProfile,
        allowsExpertOffload: Bool
    ) -> ModelCompatibility {
        guard model.format != .gguf || profile.runsGGUF else {
            return ModelCompatibility(
                model: model, fitLevel: .tooLarge, requiredMemoryGB: model.estimatedRuntimeMemoryGB,
                availableMemoryGB: profile.availableMemoryGB, estimatedDecodeTokensPerSecond: nil,
                estimatedDecodeTokensPerSecondRange: nil, expertOffload: nil, needsNewerChip: true)
        }
        var required = model.estimatedRuntimeMemoryGB
        let available = profile.availableMemoryGB
        let ratio = available > 0 ? required / available : .infinity
        var offload: ExpertOffloadPlan?

        let fitLevel: ModelFitLevel
        switch ratio {
        case ..<0.6:
            fitLevel = .excellent
        case ..<0.8:
            fitLevel = .good
        case ..<1.0:
            fitLevel = .marginal
        default:
            // A mixture of experts whose non-expert part fits runs with the experts mapped from the file.
            if allowsExpertOffload, let plan = expertOffloadPlan(for: model, availableGB: available) {
                offload = plan
                required = plan.residentGB
                // Only a chosen window can push the resident part past the budget the automatic one stays under.
                fitLevel = plan.residentGB < offloadBudgetShare * available ? .marginal : .tooLarge
            // Doesn't fit monolithically. Layer streaming (mmap) can still run it — but only
            // inside a usable envelope. Two gates, both must hold.
            } else if model.format == .gguf {
                let weightsGB = Double(model.weightsInMemoryMB) / 1024.0
                let workingSetFits = available > 0 && model.estimatedStreamingMemoryGB < available

                // The working-set check is NOT the real limit: with mmap the resident set is a
                // near-constant ~0.5–0.75 GB no matter the model size, so it almost always passes.
                // The real limit is disk thrashing. llama.cpp touches every weight once per token,
                // so any weight not resident in the page cache is re-read from storage each token.
                // When the weights dwarf available RAM the cache holds too little and decode
                // collapses to seconds-per-token — a 70B on a 3 GB phone would fault ~36 GB/token.
                // Require RAM to hold at least ~1/3 of the weights. Heuristic (not measured storage
                // bandwidth), bounded by the codified cases: 8B on 3 GB must stream (1.5×), 70B on
                // 3 GB must not (13×); the streaming backend's documented envelope is ~1.8×.
                let cacheableEnough = available > 0 && weightsGB <= 3.0 * available

                fitLevel = (workingSetFits && cacheableEnough) ? .streamingRequired : .tooLarge
            } else {
                fitLevel = .tooLarge  // MLX models can't stream layers
            }
        }

        // The GPU bandwidth model does not describe experts computed on the CPU from mapped pages.
        let decode = offload == nil ? decodeTokensPerSecondRange(for: model, profile: profile) : nil
        return ModelCompatibility(
            model: model,
            fitLevel: fitLevel,
            requiredMemoryGB: required,
            availableMemoryGB: available,
            estimatedDecodeTokensPerSecond: decode?.lowerBound,
            estimatedDecodeTokensPerSecondRange: decode.flatMap { $0.lowerBound < $0.upperBound ? $0 : nil },
            expertOffload: offload
        )
    }

    /// Share of spec bandwidth the weight stream gets. Weights are GiB and bandwidth decimal GB/s, so this
    /// also absorbs the 1.074 GiB/GB ratio.
    ///
    /// Fitted with ``perTokenOverhead`` (least squares on log tok/s) to the M1 and M2 rows of llama.cpp
    /// discussion #4167 (LLaMA 2 7B F16/Q8_0/Q4_0, build 8e672ef); its M3 and M4 rows are held out.
    /// `EstimatorAccuracyTests` gates both against measured points.
    static let bandwidthEfficiency = 0.865

    /// Seconds per token that do not shrink with bandwidth: kernel dispatch and synchronization. A bandwidth-only
    /// model reads them as low efficiency and overestimates Max and Ultra chips (M2 Ultra Q4_0: 169 vs 94 tok/s).
    static let perTokenOverhead: TimeInterval = 0.0066

    /// First-order decode-speed estimate: each token streams the whole weight set through the memory bus once,
    /// plus a fixed per-token cost, so `tok/s ≈ 1 / (weights / (bandwidth × efficiency) + overhead)`.
    ///
    /// Returns `nil` when bandwidth is unknown rather than inventing a number.
    /// A mixture of experts reads only ``ExpertRouting/activeSizeMB`` per token,
    /// and its estimate is the low end of ``decodeTokensPerSecondRange(for:profile:)``.
    static func estimatedDecodeTokensPerSecond(
        for model: Model,
        profile: HardwareProfile
    ) -> Double? {
        decodeTokensPerSecondRange(for: model, profile: profile)?.lowerBound
    }

    /// Low end of an uncalibrated MoE range, as a fraction of its bandwidth bound. MLX MoE decode also pays
    /// for routing, expert gathers and many small matmuls, which the bandwidth model ignores; no MoE has been
    /// measured on this hardware yet, so this is a deliberately wide guess, not a fit.
    static let uncalibratedMoEFloor = 0.5

    /// Decode range: a single point for dense models (the estimate on the whole download); for a mixture
    /// of experts, the estimate on the bytes a token reads, widened down by ``uncalibratedMoEFloor``.
    static func decodeTokensPerSecondRange(
        for model: Model,
        profile: HardwareProfile
    ) -> ClosedRange<Double>? {
        guard let bandwidth = profile.memoryBandwidthGBs, bandwidth > 0 else { return nil }
        let active = model.experts.map(\.activeSizeMB).flatMap { $0 > 0 ? $0 : nil }
        let streamedGB = Double(active ?? model.weightsInMemoryMB) / 1024.0
        guard streamedGB > 0 else { return nil }
        let bound = 1 / (streamedGB / (bandwidth * bandwidthEfficiency) + perTokenOverhead)
        guard active != nil else { return bound...bound }
        return (bound * uncalibratedMoEFloor)...bound
    }
}
