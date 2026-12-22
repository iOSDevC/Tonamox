import Foundation

// MARK: - DetectedFormat

/// What kind of weights a repository ships, from Tonamox's point of view.
public enum DetectedFormat: String, Sendable, CaseIterable {
    /// MLX safetensors: MLX quantization in `config.json`, or the `mlx` tag / library.
    case mlx
    /// llama.cpp GGUF files.
    case gguf
    /// A diffusion / text-to-image pipeline (TonamoxImageGen territory, not the LLM runtimes).
    case imageGeneration
    /// Plain transformers safetensors (full precision or a non-MLX quantizer).
    case unconvertedSafetensors
    /// Neither safetensors nor GGUF (e.g. `pytorch_model.bin` only).
    case noWeights
    /// The repository listing could not be read.
    case unknown

    public var label: String {
        switch self {
        case .mlx: "MLX"
        case .gguf: "GGUF"
        case .imageGeneration: "Image generation"
        case .unconvertedSafetensors: "Transformers safetensors"
        case .noWeights: "No MLX/GGUF weights"
        case .unknown: "Unknown"
        }
    }

    static let imageGenerationPipelines: Set<String> = ["text-to-image", "image-to-image"]

    public static func detect(_ snapshot: RepoSnapshot) -> DetectedFormat {
        guard let listing = snapshot.listing else { return .unknown }
        let hasSafetensors = listing.files.contains { $0.isSafetensors }
        let hasGGUF = listing.files.contains { $0.isGGUF && !$0.isProjector }
        let isImagePipeline = listing.pipelineTag.map(imageGenerationPipelines.contains) ?? false
        if isImagePipeline || listing.libraryName == "diffusers" || listing.tags.contains("diffusers") {
            return .imageGeneration
        }
        let mlxMarked = listing.tags.contains("mlx") || listing.libraryName == "mlx"
            || snapshot.configuration?.isMLXQuantized == true
        if hasSafetensors && mlxMarked { return .mlx }
        if hasGGUF { return .gguf }
        if hasSafetensors { return .unconvertedSafetensors }
        return .noWeights
    }
}

// MARK: - GGUFQuantGroup

/// One downloadable quant of a GGUF repo: a single file, or every part of a split (`-0000N-of-0000M`) file.
public struct GGUFQuantGroup: Sendable, Equatable, Identifiable {
    /// Repo-relative paths, first part first.
    public let paths: [String]
    /// Quant token (`Q4_K_M`, `IQ2_XXS`…), when the file name has one.
    public let label: String?
    /// Sum of the listed sizes.
    public let totalBytes: Int64
    /// `false` when the listing gave no size for some part, so ``totalBytes`` falls short.
    public let areSizesKnown: Bool
    /// Bytes of ``totalBytes`` that llama.cpp reads from storage instead of loading (a per-layer embedding table);
    /// `nil` when there are none or the table was not read.
    public let lookupTableBytes: Int64?

    public init(paths: [String], label: String?, totalBytes: Int64, areSizesKnown: Bool = true,
                lookupTableBytes: Int64? = nil) {
        self.paths = paths
        self.label = label
        self.totalBytes = totalBytes
        self.areSizesKnown = areSizesKnown
        self.lookupTableBytes = lookupTableBytes
    }

    /// ``totalBytes`` without ``lookupTableBytes``: what memory estimates count. A table that is not smaller than the
    /// whole group is ignored, as in ``Model/weightsInMemoryMB``.
    var bytesInMemory: Int64 {
        guard let table = lookupTableBytes, table > 0, table < totalBytes else { return totalBytes }
        return totalBytes - table
    }

    /// The quant as an entry names it. For a split, everything from the label on (`IQ2_XS-PLE`): several splits of one
    /// repo share the short label. A single file keeps ``label``.
    public var variant: String? {
        guard label != nil, let split = GGUFSplitName(firstPath) else { return label }
        return HuggingFaceRepo.quantVariant(for: (split.prefix as NSString).lastPathComponent + ".gguf") ?? label
    }

    func withLookupTable(_ bytes: Int64?) -> GGUFQuantGroup {
        GGUFQuantGroup(paths: paths, label: label, totalBytes: totalBytes, areSizesKnown: areSizesKnown,
                       lookupTableBytes: bytes)
    }

    public var id: String { firstPath }
    public var firstPath: String { paths.first ?? "" }
    /// More than one file, or one named as a part: a part listed alone counts as split. Only a complete split
    /// (``isComplete``) loads.
    public var isSplit: Bool { paths.count > 1 || Self.isPart(firstPath) }

    /// How many files a split has, listed or not; `nil` for a single file and for a part name llama.cpp would not
    /// recognise.
    public var partCount: Int? { GGUFSplitName(firstPath)?.total }

    /// Every part is listed with its size. Always true for a single file; false for a part name llama.cpp would not
    /// recognise (``GGUFSplitName``).
    public var isComplete: Bool {
        guard isSplit else { return true }
        return areSizesKnown && paths == GGUFSplitName(firstPath)?.allParts
    }

    /// Model quants of a repo (projectors excluded), smallest first.
    static func groups(in files: [RepoFile]) -> [GGUFQuantGroup] {
        let models = files.filter { $0.isGGUF && !$0.isProjector }
        let grouped = Dictionary(grouping: models) { GroupKey(path: $0.path) }
        return grouped.map { makeGroup(base: $0.key.base, parts: $0.value) }
            .sorted { ($0.totalBytes, $0.firstPath) < ($1.totalBytes, $1.firstPath) }
    }

    /// Sets that differ only in their total are different files, so the total is part of the key.
    private enum GroupKey: Hashable {
        case file(String)
        case split(prefix: String, total: Int)
        case unrecognisedSplit(base: String, total: String)

        init(path: String) {
            if let part = GGUFSplitName(path) {
                self = .split(prefix: part.prefix, total: part.total)
            } else if isPart(path) {
                let total = (path as NSString).deletingPathExtension.suffix(5)
                self = .unrecognisedSplit(base: shardBase(path), total: String(total))
            } else {
                self = .file(path)
            }
        }

        var base: String {
            switch self {
            case .file(let path): path
            case .split(let prefix, _): prefix
            case .unrecognisedSplit(let base, _): base
            }
        }
    }

    private static func isPart(_ path: String) -> Bool {
        HuggingFaceRepo.isShard((path as NSString).lastPathComponent)
    }

    private static func makeGroup(base: String, parts: [RepoFile]) -> GGUFQuantGroup {
        let ordered = parts.sorted { $0.path < $1.path }
        let name = (base as NSString).lastPathComponent
        let label = HuggingFaceRepo.quantLabel(for: name + ".gguf")
            ?? (name.lowercased().contains("fp16") ? "F16" : nil)
        let sizes = ordered.compactMap(\.sizeBytes)
        return GGUFQuantGroup(paths: ordered.map(\.path), label: label, totalBytes: sizes.saturatingSum(),
                              areSizesKnown: sizes.count == ordered.count)
    }

    /// An unlabelled file under this share of the smallest labelled quant is a sidecar (MTP head, draft), not a
    /// quant: real quants of one model stay within about 2x of each other.
    static let dwarfRatio = 0.25

    /// Ids of unlabelled groups far smaller than every labelled one. Empty when nothing is labelled, so single-file
    /// and unlabelled repos keep every file.
    static func unlabelledDwarfs(in groups: [GGUFQuantGroup]) -> Set<String> {
        guard let smallest = groups.filter({ $0.label != nil }).map(\.totalBytes).min() else { return [] }
        let limit = Double(smallest) * dwarfRatio
        return Set(groups.filter { $0.label == nil && Double($0.totalBytes) < limit }.map(\.id))
    }

    /// `dir/model-Q4_K_M-00001-of-00002.gguf` → `dir/model-Q4_K_M`; a single file keeps its path.
    static func shardBase(_ path: String) -> String {
        let filename = (path as NSString).lastPathComponent
        guard HuggingFaceRepo.isShard(filename) else { return path }
        let base = (path as NSString).deletingPathExtension
        return base.split(separator: "-").dropLast(3).joined(separator: "-")
    }
}

extension Sequence<Int64> {
    /// Sizes come from a remote listing, so their sum clamps at `Int64.max` instead of trapping.
    func saturatingSum() -> Int64 {
        reduce(0) { total, next in
            let (sum, overflow) = total.addingReportingOverflow(next)
            return overflow ? .max : sum
        }
    }
}
