import Foundation

// MARK: - ExpertCacheLogLine

/// The lines of llama.cpp's log that say what became of an expert cache. The formats are those of the pinned
/// llama-moe-cache.cpp and llama-context.cpp; the function name before the text is not matched.
enum ExpertCacheLogLine: Equatable {
    case allocated(bytes: Int)
    case uncachedLayers(Int)
    case disabled
    /// Graph splits of a full prompt micro-batch and of one token.
    case splits(prompt: Int, decode: Int)
    case decodeLookups(ExpertCacheUse.Lookups)
    case promptLookups(ExpertCacheUse.Lookups)
    case directReads(bytes: Int, failed: Bool)
    case contextFailure(String)
    /// A closing line in a format this parser does not know.
    case unreadClosing

    private static let closingPrefix = "llama_moe_cache: "
    private static let allocation = pattern(#"MoE cache size = +([0-9.]+) MiB for [0-9.]+ MiB of host experts"#)
    private static let skipped = pattern(#"MoE cache budget is too small for ([0-9]+) layers, they are not cached"#)
    private static let graph = pattern(#"graph(?: \([^)]*\))?: nodes = .*, splits = ([0-9]+)(?: / ([0-9]+))?, input"#)
    private static let lookups = pattern(
        #"^llama_moe_cache: ubatch +(<=|>) 8: hits = ([0-9]+), misses = ([0-9]+) \([0-9]+ on the CPU\), hit rate = "#
            + #"[0-9.]+%, uploaded = ([0-9.]+) MiB$"#)
    private static let directReads = pattern(
        #"^llama_moe_cache: direct I/O: ([0-9.]+) MiB read(, disabled after a failed read)?$"#)
    private static let ignoredClosing = pattern(#"^llama_moe_cache: (large batches: |.* compute buffer: )"#)
    private static let contextFailure = "failed to initialize the context: "

    /// `nil` for a line that says nothing about the cache.
    init?(_ text: String) {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if line.hasPrefix(Self.closingPrefix) {
            guard let closing = Self.closing(line) else { return nil }
            self = closing
        } else if let failure = line.range(of: Self.contextFailure) {
            self = .contextFailure(String(line[failure.upperBound...]))
        } else if line.contains("MoE cache is disabled") {
            self = .disabled
        } else if let bytes = Self.groups(Self.allocation, in: line)?[1].flatMap(Self.bytes) {
            self = .allocated(bytes: bytes)
        } else if let layers = Self.groups(Self.skipped, in: line)?[1].flatMap({ Int($0) }) {
            self = .uncachedLayers(layers)
        } else if let found = Self.groups(Self.graph, in: line), let prompt = found[1].flatMap({ Int($0) }) {
            // One number when both graphs are the same.
            self = .splits(prompt: prompt, decode: found[2].flatMap { Int($0) } ?? prompt)
        } else {
            return nil
        }
    }

    private static func closing(_ line: String) -> Self? {
        if let found = groups(lookups, in: line), let hits = found[2].flatMap({ Int($0) }),
           let misses = found[3].flatMap({ Int($0) }), let uploaded = found[4].flatMap(bytes) {
            let counts = ExpertCacheUse.Lookups(hits: hits, misses: misses, uploadedBytes: uploaded)
            return found[1] == "<=" ? .decodeLookups(counts) : .promptLookups(counts)
        }
        if let found = groups(directReads, in: line), let bytes = found[1].flatMap(bytes) {
            return .directReads(bytes: bytes, failed: found[2] != nil)
        }
        return groups(ignoredClosing, in: line) == nil ? .unreadClosing : nil
    }

    private static func pattern(_ text: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: text)
    }

    /// The whole match, then each group; `nil` for a group that matched nothing.
    private static func groups(_ pattern: NSRegularExpression?, in line: String) -> [String?]? {
        let whole = NSRange(line.startIndex..., in: line)
        guard let match = pattern?.firstMatch(in: line, range: whole) else { return nil }
        return (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: line).map { String(line[$0]) }
        }
    }

    private static func bytes(mebibytes: String) -> Int? {
        Double(mebibytes).flatMap { Int(exactly: ($0 * 1_048_576).rounded()) }
    }
}

// MARK: - ExpertCacheReading

/// What the log said during one load. A context rebuilt during the load replaces the creation facts, and its closing
/// counts are added.
struct ExpertCacheReading: Sendable, Equatable {
    /// `nil` when the log did not confirm it.
    private(set) var allocatedBytes: Int?
    private(set) var uncachedLayers = 0
    private(set) var isDisabled = false
    /// Why the last context creation failed.
    private(set) var failure: String?
    /// Whether decoding one token needs fewer graph splits than a prompt chunk, as a cached layer does; `nil` when the
    /// log did not say. A hint, never proof of use.
    private(set) var isInDecodeGraph: Bool?
    private(set) var decodeLookups: ExpertCacheUse.Lookups?
    private(set) var promptLookups: ExpertCacheUse.Lookups?
    private(set) var directReadBytes: Int?
    private(set) var directReadsFailed = false
    private var hasUnreadClosing = false

    /// Forgets what the log said about the context before.
    mutating func beginContext() {
        allocatedBytes = nil
        uncachedLayers = 0
        isDisabled = false
        failure = nil
        isInDecodeGraph = nil
    }

    mutating func record(_ line: ExpertCacheLogLine) {
        switch line {
        case .allocated(let bytes): allocatedBytes = (allocatedBytes ?? 0) + bytes
        case .uncachedLayers(let count): uncachedLayers += count
        case .disabled: isDisabled = true
        case .splits(let prompt, let decode): isInDecodeGraph = decode < prompt
        case .decodeLookups(let counts): decodeLookups = decodeLookups.map { $0 + counts } ?? counts
        case .promptLookups(let counts): promptLookups = promptLookups.map { $0 + counts } ?? counts
        case .directReads(let bytes, let failed):
            directReadBytes = (directReadBytes ?? 0) + bytes
            directReadsFailed = directReadsFailed || failed
        case .contextFailure(let reason): failure = reason
        case .unreadClosing: hasUnreadClosing = true
        }
    }

    /// `freed` says the last context is gone, which llama.cpp does not log. No lookup line then means no lookups, but
    /// only if the rest of the text was understood.
    func outcome(freed: Bool) -> ExpertCacheUse.Outcome {
        if decodeLookups != nil || promptLookups != nil { return .used }
        guard freed else { return .noData }
        return allocatedBytes != nil && !hasUnreadClosing ? .notUsed : .unconfirmed
    }
}
