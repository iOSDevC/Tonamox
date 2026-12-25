import Foundation

extension Model {

    /// Header values past this are treated as unreadable, so the window falls back instead of trusting them.
    private static let plausibleHeaderValues = 1...4096

    /// This GGUF with what its header on disk adds, so the context window is sized from the file instead of the
    /// fallback tier: the size of the file, or of every part of a split, when the entry has none; layer count and KV
    /// shape when it has no KV metadata; the trained context (`context_length`) when it declares no ceiling; the expert
    /// footprint of a mixture of experts that lacks one; the lookup table llama.cpp leaves in the file; and whether it
    /// keeps a recurrent state (``historySupport(profile:)``). Reads the
    /// 8 MB header probe, plus the tensor table of a mixture of experts whose footprint is missing; never loads
    /// weights. `nil` when it is not a GGUF on disk, the header does not parse, or nothing changes.
    public func withLocalHeaderMetadata() -> Model? {
        let needsFootprint = experts?.expertSizeMB == nil
        // A catalogue entry with no experts is dense, so only a missing figure is worth the read.
        let lacksFigures = kvHeads == 0 || maxContextLength == nil || approximateSizeMB == 0
        guard format == .gguf, lacksFigures || (experts != nil && needsFootprint),
              let file = resolvedFileURL,
              FileManager.default.fileExists(atPath: file.path(percentEncoded: false)),
              let local = LocalGGUF(fileAt: file, readsExpertTable: needsFootprint)
        else { return nil }
        let header = local.header

        var heads = kvHeads
        var width = headDim
        var layout = kvLayers
        if kvHeads == 0 {
            let shape = KVCacheLayout.derive(gguf: header)
            let readHeads = shape?.kvHeads ?? header.headCountKV ?? 0
            let readWidth = shape?.headDim ?? header.headDimension ?? 0
            if Self.plausibleHeaderValues.contains(readHeads), Self.plausibleHeaderValues.contains(readWidth) {
                heads = readHeads
                width = readWidth
                layout = kvLayers ?? shape?.layout
            }
        }
        let blocks = header.blockCount.flatMap { Self.plausibleHeaderValues.contains($0) ? $0 : nil } ?? 0
        let layers = numLayers > 0 ? numLayers : blocks
        let size = approximateSizeMB > 0 ? approximateSizeMB : Int(local.fileSize / 1_048_576)
        let trained = maxContextLength ?? header.contextLength.flatMap { $0 > 0 ? $0 : nil }
        let routing = needsFootprint ? local.expertRouting ?? experts : experts
        let table = lookupTableSizeMB ?? local.lookupTableBytes.map { Int($0 / 1_048_576) }

        guard heads != kvHeads || layers != numLayers || size != approximateSizeMB || trained != maxContextLength
                || routing?.expertSizeMB != experts?.expertSizeMB || table != lookupTableSizeMB else { return nil }
        var sized = Model(
            id: id, repoID: repoID, displayName: displayName, category: category, domain: domain, docTags: docTags,
            format: format, approximateSizeMB: size, isUncensored: isUncensored, license: license,
            ggufFilename: ggufFilename, defaultDocumentPrompt: defaultDocumentPrompt, numLayers: layers,
            kvHeads: heads, headDim: width, kvLayers: layout, experts: routing, maxContextLength: trained,
            downloadURL: downloadURL, localFileURL: localFileURL, recommendedTemperature: recommendedTemperature,
            recommendedTopP: recommendedTopP, thinkingByDefault: thinkingByDefault, baseName: baseName,
            contextWindowOverride: contextWindowOverride)
        sized.lookupTableSizeMB = table
        sized.headerRecurrentState = headerRecurrentState ?? header.hasRecurrentState
        sized.expertCache = expertCache
        return sized
    }
}
