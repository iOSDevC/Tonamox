import Foundation

// MARK: - ExpertCacheOptions

/// llama.cpp's experimental expert cache: the most used routed experts kept in GPU memory. Only for a GGUF mixture of
/// experts whose experts stay on the CPU; ignored elsewhere. Set it with ``Model/withExpertCache(_:)``.
public struct ExpertCacheOptions: Sendable, Hashable, Codable {
    /// How experts missing from the cache are read from the file.
    public enum ReadMode: String, Sendable, Codable, CaseIterable {
        /// llama.cpp decides from the free memory at load.
        case automatic
        /// Through the mapped file and the system's page cache.
        case mapped
        /// Straight from storage, past the page cache.
        case direct
    }

    public let bytes: Int
    public let reads: ReadMode

    /// `nil` when `bytes` is not positive.
    public init?(bytes: Int, reads: ReadMode = .automatic) {
        guard bytes > 0 else { return nil }
        self.bytes = bytes
        self.reads = reads
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let size = try container.decode(Int.self, forKey: .bytes)
        guard let options = Self(bytes: size, reads: try container.decode(ReadMode.self, forKey: .reads)) else {
            throw DecodingError.dataCorruptedError(forKey: .bytes, in: container,
                                                   debugDescription: "The cache size must be positive")
        }
        self = options
    }

    /// Buffer that direct reads go through; automatic may pick them.
    static let stagingBytes = 64 << 20

    var cacheGB: Double { Double(bytes) / 1_073_741_824 }

    /// ``cacheGB`` plus the staging buffer, unless every read is mapped.
    var allocatedGB: Double {
        cacheGB + (reads == .mapped ? 0 : Double(Self.stagingBytes) / 1_073_741_824)
    }
}

// MARK: - ExpertCacheError

/// Why a load with an expert cache was refused. The cache is never dropped silently: turn it off to load without it.
public enum ExpertCacheError: LocalizedError, Equatable {
    /// It does not fit in memory, free memory is unknown, or the replaced copy was not freed in time.
    case tooLarge(requestedBytes: Int)
    /// llama.cpp's cache does not work with this architecture.
    case unsupported(architecture: String)
    /// The simulator runs no GPU layers.
    case unavailableHere
    /// The model's tool-call format needs an engine that has no expert cache.
    case toolFormat
    /// llama.cpp could not create the context with the cache.
    case engineRefused(detail: String?)

    public var errorDescription: String? {
        switch self {
        case .tooLarge(let bytes):
            let size = String(format: "%.1f", Double(bytes) / 1_073_741_824)
            return "A \(size) GiB expert cache does not fit in memory. Choose a smaller one or turn it off."
        case .unsupported(let architecture):
            return "The expert cache does not work with \(architecture) models. Turn it off."
        case .unavailableHere:
            return "The expert cache needs a GPU, which the simulator does not provide. Turn it off."
        case .toolFormat:
            return "The expert cache does not work with this model's tool-call format. Turn it off or load "
                + "without tools."
        case .engineRefused(let detail):
            return "llama.cpp could not create the expert cache" + (detail.map { ": \($0)" } ?? ".")
        }
    }
}

// MARK: - Architecture

extension Model {
    /// Whether this is a GGUF mixture of experts on disk whose architecture works with the expert cache. Reads the
    /// file's header on every call; `false` when there is no file or its header does not parse.
    public func acceptsExpertCache() -> Bool {
        guard format == .gguf, let header = localHeader, let architecture = header.architecture,
              (header.expertCount ?? 0) > 1 else { return false }
        return !PinnedRuntimes.llamaCppExpertCacheExclusions.contains(architecture)
    }

    /// Why no size of expert cache can work here, for a load that would use one; `nil` when one can, or when there is
    /// no header to read yet.
    func expertCacheSupportRefusal(onSimulator: Bool = Self.runsOnSimulator) -> ExpertCacheError? {
        if onSimulator { return .unavailableHere }
        guard let architecture = localHeader?.architecture,
              PinnedRuntimes.llamaCppExpertCacheExclusions.contains(architecture) else { return nil }
        return .unsupported(architecture: architecture)
    }

    private var localHeader: GGUFHeader? {
        resolvedFileURL.flatMap { LocalGGUF.readHeader(of: $0) }
    }

    static var runsOnSimulator: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }
}
