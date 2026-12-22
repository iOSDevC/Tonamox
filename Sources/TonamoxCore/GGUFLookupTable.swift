import Foundation

/// The per-layer embedding table, when llama.cpp reads its rows from the mapped file instead of loading it. Its pages
/// are clean and the system can drop them, so sizing leaves it out of the weights in memory.
enum GGUFLookupTable {

    /// `tableBytes` when the pinned loader leaves the table in the file; `nil` when it counts in full. Sizes come from
    /// listings and headers, so one larger than the file that holds it is not believed.
    static func bytesLeftInFile(_ tableBytes: Int64?, architecture: String?, holderBytes: Int64) -> Int64? {
        guard let tableBytes, let architecture,
              PinnedRuntimes.llamaCppLazyTableArchitectures.contains(architecture),
              tableBytes > PinnedRuntimes.llamaCppLazyTableThreshold, tableBytes <= holderBytes else { return nil }
        return tableBytes
    }
}

extension GGUFHeader {
    /// Bytes of the per-layer embedding table that llama.cpp reads from this `fileSize`-byte file instead of loading;
    /// `nil` when it loads the table, there is none, or the header was parsed without ``tensors``.
    public func lookupTableBytes(fileSize: UInt64) -> Int64? {
        GGUFLookupTable.bytesLeftInFile(
            tensors?.tensorBytes(fileSize: fileSize)?[Self.lookupTableTensor], architecture: architecture,
            holderBytes: Int64(clamping: fileSize))
    }
}

extension Model {
    /// ``approximateSizeMB`` without the table llama.cpp reads from storage (``lookupTableSizeMB``): what memory
    /// estimates count. A table that is not smaller than the whole download is ignored.
    public var weightsInMemoryMB: Int {
        guard let table = lookupTableSizeMB, table > 0, table < approximateSizeMB else { return approximateSizeMB }
        return approximateSizeMB - table
    }
}

// MARK: - Local files

/// A GGUF on disk: one file, or part 1 of a split with the parts that sit beside it.
struct LocalGGUF {
    /// Part 1's header, the only one that describes the model.
    let header: GGUFHeader
    /// Every part found, together.
    let fileSize: UInt64
    /// Tensor sizes of every part; `nil` when some part's tensor table was not read.
    let tensorBytes: [String: Int64]?
    let lookupTableBytes: Int64?

    /// First read of a file: enough for the architecture keys and `expert_count`.
    static let probeBytes = 8 << 20
    /// Second read, only for a mixture of experts: the tokenizer and the whole tensor table.
    static let tableBytes = 64 << 20
    /// Read of parts 2 and up, whose metadata is a few `split.*` keys.
    static let siblingProbeBytes = 1 << 20

    /// Reads part 1 with its tensor table when it is a mixture of experts, and the other parts' headers when a tensor
    /// in them can matter. `readsExpertTable` `false` stops part 1 at the first probe.
    init?(fileAt url: URL, readsExpertTable: Bool = true) {
        guard let first = Self.read(url, readsExpertTable: readsExpertTable) else { return nil }
        let siblings = Self.isWhole(first.header) ? [] : Self.siblings(of: url)
        let architecture = first.header.architecture
        let hasExperts = readsExpertTable && (first.header.expertCount ?? 0) > 1
        let readsLazily = architecture.map(PinnedRuntimes.llamaCppLazyTableArchitectures.contains) ?? false

        header = first.header
        fileSize = siblings.compactMap(Self.size(of:)).reduce(first.size) { total, next in
            let (sum, overflow) = total.addingReportingOverflow(next)
            return overflow ? .max : sum
        }
        // The last tensor runs to the end of its own file, so each part is sized before merging.
        let parts = [first] + (hasExperts || readsLazily
            ? siblings.compactMap { Self.read($0, probeBytes: Self.siblingProbeBytes, readsExpertTable: false) } : [])
        let sizes = parts.map { $0.header.tensors?.tensorBytes(fileSize: $0.size) }
        let known = sizes.compactMap { $0 }
        tensorBytes = parts.count == siblings.count + 1 && known.count == parts.count
            ? known.reduce(into: [:]) { merged, part in
                merged.merge(part) { [$0, $1].saturatingSum() }
            } : nil
        lookupTableBytes = zip(parts, sizes).lazy.compactMap { part, bytes in
            GGUFLookupTable.bytesLeftInFile(bytes?[GGUFHeader.lookupTableTensor], architecture: architecture,
                                            holderBytes: Int64(clamping: part.size))
        }.first
    }

    /// Routing with the offload sizes; `nil` for a dense model or without ``tensorBytes``.
    var expertRouting: ExpertRouting? {
        guard let experts = header.expertCount, experts > 1, let used = header.expertUsedCount, let tensorBytes,
              let footprint = ExpertFootprint.measure(tensorBytes: tensorBytes,
                                                      lookupTableBytes: lookupTableBytes ?? 0) else { return nil }
        return footprint.routing(routedExperts: experts, expertsPerToken: used)
    }

    /// Whether the file is a whole model that only has a part's name: llama.cpp goes by `split.count`, not by the name.
    static func isWhole(fileAt url: URL) -> Bool {
        WholeFileCache.isWhole(url) { file in readHeader(of: file).map(isWhole) ?? false }
    }

    /// The header of `url`, read further only while it is cut short; `nil` when it does not parse.
    static func readHeader(of url: URL, readsTensorTable: Bool = false) -> GGUFHeader? {
        try? parseHeader(of: url, readsTensorTable: readsTensorTable)
    }

    /// ``readHeader(of:readsTensorTable:)`` that says why it failed. The header may still be incomplete at
    /// ``tableBytes``.
    static func parseHeader(of url: URL, readsTensorTable: Bool) throws -> GGUFHeader {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var bytes = try handle.read(upToCount: siblingProbeBytes) ?? Data()
        for limit in [probeBytes, tableBytes] {
            // Bytes that already fail to parse as a GGUF are not worth reading further.
            let header = try GGUFHeaderParser.parse(bytes, readsTensorTable: readsTensorTable)
            if header.isComplete, !readsTensorTable || header.tensors != nil { return header }
            guard let more = try handle.read(upToCount: limit - bytes.count), !more.isEmpty else { return header }
            bytes += more
        }
        return try GGUFHeaderParser.parse(bytes, readsTensorTable: readsTensorTable)
    }

    /// `false` for a header cut short: its split keys may come later.
    static func isWhole(_ header: GGUFHeader) -> Bool {
        header.isComplete && (header.splitCount ?? 0) <= 1
    }

    /// Parts 2 and up on disk beside part 1; empty for a single file and for a part that is not the first.
    private static func siblings(of url: URL) -> [URL] {
        guard let split = GGUFSplitName(url.lastPathComponent), split.index == 1 else { return [] }
        let folder = url.deletingLastPathComponent()
        return split.allParts.dropFirst().map { folder.appendingPathComponent($0) }.filter { size(of: $0) != nil }
    }

    private static func size(of url: URL) -> UInt64? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false)),
              let size = (attributes[.size] as? NSNumber)?.uint64Value, size > 0 else { return nil }
        return size
    }

    private static func read(_ url: URL, probeBytes: Int = probeBytes,
                             readsExpertTable: Bool) -> (header: GGUFHeader, size: UInt64)? {
        guard let size = size(of: url), let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let probe = try? handle.read(upToCount: probeBytes),
              let header = try? GGUFHeaderParser.parse(probe, readsTensorTable: true) else { return nil }
        guard readsExpertTable, (header.expertCount ?? 0) > 1, header.tensors == nil, probe.count < size else {
            return (header, size)
        }
        guard (try? handle.seek(toOffset: UInt64(probe.count))) != nil,
              let rest = try? handle.read(upToCount: tableBytes - probe.count),
              let full = try? GGUFHeaderParser.parse(probe + rest, readsTensorTable: true) else {
            return (header, size)
        }
        return (full, size)
    }
}
