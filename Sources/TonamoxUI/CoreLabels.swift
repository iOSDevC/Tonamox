import Foundation
import TonamoxCore

// TonamoxCore's labels are English-only; these switch on the same cases so TonamoxUI can show them translated.
// English values must stay identical to Core's `label`.

extension CompatibilityVerdict {
    var localizedLabel: String {
        switch self {
        case .runnable: String(localized: "Runs", bundle: .module)
        case .runnableWithCaveats: String(localized: "Runs, with caveats", bundle: .module)
        case .notRunnable: String(localized: "Won't run", bundle: .module)
        case .unknown: String(localized: "Unknown", bundle: .module)
        }
    }
}

extension HuggingFaceSearch.Sort {
    var localizedLabel: String {
        switch self {
        case .downloads: String(localized: "Downloads", bundle: .module)
        case .likes: String(localized: "Likes", bundle: .module)
        case .lastModified: String(localized: "Recent", bundle: .module)
        case .trendingScore: String(localized: "Trending", bundle: .module)
        }
    }
}

extension ModelFitLevel {
    var localizedLabel: String {
        switch self {
        case .excellent: String(localized: "Excellent", bundle: .module)
        case .good: String(localized: "Good", bundle: .module)
        case .marginal: String(localized: "Marginal", bundle: .module)
        case .streamingRequired: String(localized: "Streaming", bundle: .module)
        case .tooLarge: String(localized: "Too Large", bundle: .module)
        }
    }
}

extension SpeedLevel {
    var localizedLabel: String {
        switch self {
        case .fast: String(localized: "fast", bundle: .module)
        case .usable: String(localized: "usable", bundle: .module)
        case .slow: String(localized: "slow", bundle: .module)
        case .unusable: String(localized: "too slow", bundle: .module)
        case .unknown: String(localized: "speed unknown", bundle: .module)
        }
    }
}

extension FindingSeverity {
    var localizedLabel: String {
        switch self {
        case .blocker: String(localized: "Blocker", bundle: .module)
        case .caveat: String(localized: "Caveat", bundle: .module)
        case .info: String(localized: "Info", bundle: .module)
        }
    }
}

extension DetectedFormat {
    var localizedLabel: String {
        switch self {
        case .mlx: "MLX"
        case .gguf: "GGUF"
        case .imageGeneration: String(localized: "Image generation", bundle: .module)
        case .unconvertedSafetensors: String(localized: "Transformers safetensors", bundle: .module)
        case .noWeights: String(localized: "No MLX/GGUF weights", bundle: .module)
        case .unknown: String(localized: "Unknown", bundle: .module)
        }
    }
}

extension ModelArtifactKind {
    var localizedLabel: String {
        switch self {
        case .standaloneModel: String(localized: "Model", bundle: .module)
        case .adapter: String(localized: "Adapter (LoRA)", bundle: .module)
        case .auxiliary(.visionProjector): String(localized: "Vision projector", bundle: .module)
        case .auxiliary(.importanceMatrix): String(localized: "Importance matrix", bundle: .module)
        case .auxiliary(.draftHead): String(localized: "Draft head (speculative decoding)", bundle: .module)
        }
    }
}

extension DevicePreset {
    /// Core's ``DevicePreset/budgetText``, translated: `20.0 GB (measured)` / `≈3.0 GB (estimate)`.
    var localizedBudgetText: String {
        let amount = CheckerNumbers.decimal(budgetGB, digits: 1)
        return isMeasured ? String(localized: "\(amount) GB (measured)", bundle: .module)
            : String(localized: "≈\(amount) GB (estimate)", bundle: .module)
    }

    /// Core's ``DevicePreset/displayName``, translated; a caller-made preset keeps its own name.
    var localizedName: String {
        switch basis {
        case .fixedClass(let preset): preset.localizedName
        case .availableMemory, .metalWorkingSet, .appMemoryLimit, .assumedShareOfRAM:
            String(localized: "This device", bundle: .module)
        case .unspecified: displayName
        }
    }

    /// Core's ``DevicePreset/source``, translated; a caller-made preset keeps its own text.
    var localizedSource: String {
        switch basis {
        case .availableMemory:
            String(localized: "Measured now by HardwareProfile: memory this process can still allocate.", bundle: .module)
        case .metalWorkingSet:
            String(localized: "Measured now: Metal recommendedMaxWorkingSetSize, the memory the GPU may keep resident.", bundle: .module)
        case .appMemoryLimit:
            String(localized: "Measured now: this app's memory limit, os_proc_available_memory() + phys_footprint, capped at 74% of RAM.", bundle: .module)
        case .assumedShareOfRAM:
            String(localized: "Estimate: iOS reported the memory limit as unknown, so 60% of RAM is assumed.", bundle: .module)
        case .fixedClass(let preset): preset.localizedSource
        case .unspecified: source
        }
    }
}

extension DeviceClass {
    var localizedName: String {
        switch self {
        case .iPhone4GB: String(localized: "iPhone, 4 GB class (iPhone 12 / 13)", bundle: .module)
        case .iPhone6GB: String(localized: "iPhone, 6 GB class (iPhone 12 Pro – 15)", bundle: .module)
        case .iPhone8GB: String(localized: "iPhone, 8 GB class (iPhone 15 Pro – 17)", bundle: .module)
        case .iPhone17Pro: String(localized: "iPhone 17 Pro (12 GB)", bundle: .module)
        case .mac16GB: String(localized: "Mac, 16 GB", bundle: .module)
        case .mac32GB: String(localized: "Mac, 32 GB (M1 Pro)", bundle: .module)
        case .mac64GB: String(localized: "Mac, 64 GB", bundle: .module)
        }
    }

    var localizedSource: String {
        switch self {
        case .iPhone4GB:
            String(localized: "Estimate: third-party jetsam measurement, ActiveHard 2098 MB on an iPhone 12.", bundle: .module)
        case .iPhone6GB:
            String(localized: "Estimate: Tonamox memory guide, ~3 GB with the increased-memory-limit entitlement.", bundle: .module)
        case .iPhone8GB:
            String(localized: "Estimate: Tonamox memory guide, ~4.5 GB with the increased-memory-limit entitlement.", bundle: .module)
        case .iPhone17Pro:
            String(localized: "Estimate: third-party report, ~6.4 GB only with both memory entitlements (increased-memory-limit + extended-virtual-addressing).", bundle: .module)
        case .mac16GB:
            String(localized: "Estimate: default Metal working set ≈ 2/3 of RAM on Macs up to 36 GB (recommendedMaxWorkingSetSize as reported in llama.cpp load logs).", bundle: .module)
        case .mac32GB:
            String(localized: "Measured on one M1 Pro 32 GB whose iogpu.wired_limit_mb is set to 20480 by a local LaunchDaemon; Metal recommendedMaxWorkingSetSize follows it (20480 MiB, 2026-09-29). A stock 32 GB Mac's default was not measured (≈2/3 of RAM by the 16 GB rule).", bundle: .module)
        case .mac64GB:
            String(localized: "Estimate: default Metal working set ≈ 3/4 of RAM on Macs above 36 GB (recommendedMaxWorkingSetSize as reported in llama.cpp load logs).", bundle: .module)
        }
    }
}

extension FitEstimate {
    /// Core's ``FitEstimate/summary``, translated: `Good · 12.0 of 20.0 GB`.
    var localizedSummary: String {
        guard let lookupTableGB else { return localizedMemorySummary }
        let table = CheckerNumbers.decimal(lookupTableGB, digits: 1)
        return localizedMemorySummary + String(localized: ", \(table) GB read from storage", bundle: .module)
    }

    private var localizedMemorySummary: String {
        let required = CheckerNumbers.decimal(requiredGB, digits: 1)
        let budget = CheckerNumbers.decimal(budgetGB, digits: 1)
        if let expertOffload {
            let mapped = CheckerNumbers.decimal(expertOffload.mappedExpertsGB, digits: 1)
            return String(localized: "Expert offload · \(required) of \(budget) GB (+\(mapped) GB mapped)", bundle: .module)
        }
        return String(localized: "\(rating.localizedLabel) · \(required) of \(budget) GB", bundle: .module)
    }

    /// Core's ``FitEstimate/decodeText``, translated.
    var localizedDecodeText: String? {
        if let range = tokensPerSecondRange {
            let low = CheckerNumbers.integer(range.lowerBound)
            let high = CheckerNumbers.integer(range.upperBound)
            return String(localized: "~\(low)–\(high) tok/s (uncalibrated MoE range)", bundle: .module)
        }
        return tokensPerSecond.map { "~\(CheckerNumbers.integer($0)) tok/s" }
    }
}

/// Locale-aware numbers for the checker screens. Each formatter is configured once and never mutated, so sharing
/// it across threads is safe.
enum CheckerNumbers {
    private static let wholeStyle: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter
    }()

    private static let tenthsStyle: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 1
        formatter.maximumFractionDigits = 1
        return formatter
    }()

    private static let hundredthsStyle: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter
    }()

    /// `1,234` / `1.234`.
    static func integer(_ value: Int) -> String {
        wholeStyle.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// `18` from `18.4`, rounded like `%.0f`.
    static func integer(_ value: Double) -> String {
        wholeStyle.string(from: NSNumber(value: value)) ?? String(format: "%.0f", value)
    }

    /// `12.3` / `12,3` with `digits` (0, 1 or 2) fraction digits.
    static func decimal(_ value: Double, digits: Int) -> String {
        let style = switch digits {
        case ...0: wholeStyle
        case 1: tenthsStyle
        default: hundredthsStyle
        }
        return style.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// Core's ``CompatibilityReport/gigabytesText(_:)`` in the app's locale: `12.34 GB` / `12,34 GB`.
    static func gigabytes(_ bytes: Int64) -> String {
        "\(decimal(Double(bytes) / 1_073_741_824, digits: 2)) GB"
    }

    /// Whole megabytes (MiB) of a byte count.
    static func megabytes(_ bytes: Double) -> String {
        integer(bytes / 1_048_576)
    }
}

extension CompatibilityReport {
    /// Core's ``CompatibilityReport/headline``, with the fit wording translated.
    var localizedHeadline: String {
        if let first = blockers.first ?? caveats.first { return first.localizedTitle(on: target) }
        if status == .unknown { return String(localized: "Could not read the repository", bundle: .module) }
        if let fit = bestFit {
            return String(localized: "\(Self.categoryLabel(modelCategory)) · \(fit.localizedSummary)", bundle: .module)
        }
        return status.localizedLabel
    }

    private static func categoryLabel(_ category: Model.Category?) -> String {
        switch category {
        case .text?: String(localized: "Text", bundle: .module)
        case .vision?, .visionSpecialized?: String(localized: "Vision", bundle: .module)
        case nil: String(localized: "Model", bundle: .module)
        }
    }
}

enum CoreText {
    /// ``QuantHint`` returns a closed set of English phrases; the catalog carries each one, and an unknown phrase
    /// shows as is.
    static func quantHint(for label: String) -> String? {
        QuantHint.text(for: label).map { Bundle.module.localizedString(forKey: $0, value: $0, table: nil) }
    }

    /// A pinned English phrase Core cites as evidence (weight-prefix policies, non-chat architectures); the catalog
    /// carries each one, and an unknown phrase shows as is.
    static func evidence(_ text: String) -> String {
        Bundle.module.localizedString(forKey: text, value: text, table: nil)
    }
}

extension Tonamox.VisionRunMode {
    var localizedLabel: String {
        switch self {
        case .standard: String(localized: "Standard", bundle: .module)
        case .stream: String(localized: "Stream", bundle: .module)
        }
    }
}
