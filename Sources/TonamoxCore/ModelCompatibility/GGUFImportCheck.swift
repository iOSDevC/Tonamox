import Foundation

// MARK: - GGUFImportRejection

/// Why a local `.gguf` cannot be imported as a chat model. Host apps map each case to their own copy.
public enum GGUFImportRejection: Error, Sendable, Equatable {
    /// The name does not end in `.gguf`.
    case notGGUFExtension
    /// Named as one part of a multi-part GGUF (`…-00001-of-00003.gguf`), which one file alone does not load. The parts
    /// together go through ``GGUFImportCheck/inspectSet(files:)``.
    case splitPart(index: Int, total: Int)
    /// The file does not start with the GGUF magic.
    case notGGUF
    case unsupportedVersion(UInt32)
    /// Too short or malformed to read a header from.
    case unreadable
    /// A vision projector (`mmproj`): the image encoder of a vision model.
    case visionProjector
    /// An importance matrix used while quantizing.
    case importanceMatrix
    /// A LoRA adapter, useless without its base model.
    case adapter
    /// A speculative-decoding draft head that runs only next to its target model.
    case draftHead
    /// No `general.architecture`, so llama.cpp cannot load it.
    case missingArchitecture
    /// An architecture that loads but cannot answer a chat prompt (an encoder, a diffusion or speech model).
    case notAChatModel(architecture: String)
}

// MARK: - GGUFSetRejection

/// Why the files picked for one import are not one model.
public enum GGUFSetRejection: Error, Sendable, Equatable {
    /// The model itself: the single file, or part 1.
    case file(GGUFImportRejection)
    /// The parts of a split without this one; `total` is how many it has.
    case missingPart(name: String, total: Int)
    /// A part that is cut short, out of place, or of another model.
    case mismatchedPart(name: String)
    /// A part of a split under a name that hides its siblings from llama.cpp.
    case renamedPart(name: String)
    /// Files that are not the parts of one split.
    case unrelatedFiles
}

// MARK: - GGUFImportCandidate

/// A `.gguf` that passed ``GGUFImportCheck``: one file or a whole split, a model, a chat architecture.
public struct GGUFImportCandidate: Sendable, Equatable {
    /// Part 1's for a split.
    public let header: GGUFHeader
    /// `general.architecture`, lowercased.
    public let architecture: String
    /// Bytes llama.cpp reads from storage instead of loading, in any part; only ``GGUFImportCheck/inspectSet(files:)``
    /// sets it.
    public internal(set) var lookupTableBytes: Int64? = nil

    /// False when the pinned llama.cpp build does not list the architecture: the file imports but will not load
    /// until a later build.
    public var isKnownArchitecture: Bool { PinnedRuntimes.llamaCppArchitectures.contains(architecture) }

    /// The pinned llama.cpp build the architecture was checked against.
    public static var llamaCppBuild: String { PinnedRuntimes.llamaCppBuild }
}

private extension GGUFImportCandidate {
    func leaving(_ tableBytes: Int64?) -> GGUFImportCandidate {
        var copy = self
        copy.lookupTableBytes = tableBytes
        return copy
    }
}

// MARK: - GGUFImportCheck

/// Checks a local `.gguf` before an app copies it into its models folder, with the compatibility checker's rules
/// for one file: its name, then its header.
public enum GGUFImportCheck {
    /// Bytes read from the start of the file. `general.*` keys come first, so a header cut inside a long tokenizer
    /// vocabulary still answers every question asked here.
    public static let headerReadLimit = 8 * 1_048_576
    /// The most read of a split's header: its `split.*` keys come after the tokenizer.
    public static let splitHeaderReadLimit = LocalGGUF.tableBytes

    /// Rejections decided by the name alone, before any byte is read.
    public static func rejection(forFileName fileName: String) -> GGUFImportRejection? {
        let lower = fileName.lowercased()
        guard lower.hasSuffix(".gguf"), lower.count > ".gguf".count else { return .notGGUFExtension }
        if let part = splitPart(fileName) { return .splitPart(index: part.index, total: part.total) }
        switch ModelArtifactClassifier.nameKind(of: fileName) {
        case .auxiliary(.visionProjector)?: return .visionProjector
        case .auxiliary(.importanceMatrix)?: return .importanceMatrix
        default: return nil
        }
    }

    /// The whole check over the first bytes of the file named `fileName`.
    public static func inspect(fileName: String, headerBytes: Data) -> Result<GGUFImportCandidate, GGUFImportRejection> {
        if let rejection = rejection(forFileName: fileName) { return .failure(rejection) }
        do {
            return judge(try GGUFHeaderParser.parse(headerBytes, readsTensorTable: true), fileName: fileName)
        } catch {
            return .failure(rejection(forParseError: error))
        }
    }

    private static func rejection(forParseError error: any Error) -> GGUFImportRejection {
        switch error {
        case GGUFHeaderParser.ParseError.notGGUF: .notGGUF
        case GGUFHeaderParser.ParseError.unsupportedVersion(let version): .unsupportedVersion(version)
        default: .unreadable
        }
    }

    /// Reads up to ``headerReadLimit`` bytes of `fileURL` and runs ``inspect(fileName:headerBytes:)``. A
    /// security-scoped URL must already be accessed.
    public static func inspect(fileAt fileURL: URL) -> Result<GGUFImportCandidate, GGUFImportRejection> {
        let fileName = fileURL.lastPathComponent
        if let rejection = rejection(forFileName: fileName) { return .failure(rejection) }
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return .failure(.unreadable) }
        defer { try? handle.close() }
        guard let bytes = try? handle.read(upToCount: headerReadLimit) else { return .failure(.unreadable) }
        return inspect(fileName: fileName, headerBytes: bytes)
    }

    // MARK: Splits

    /// The check for what a user picked: one file, or every part of one split in any order. Unlike
    /// ``inspect(fileAt:)`` it reads as much of a header as its `split.*` keys need, past a long tokenizer.
    /// Security-scoped URLs must already be accessed.
    public static func inspectSet(files: [URL]) -> Result<GGUFImportCandidate, GGUFSetRejection> {
        guard let first = files.first else { return .failure(.unrelatedFiles) }
        let split = GGUFSplitName(first.lastPathComponent)
        if files.count == 1, split == nil || LocalGGUF.isWhole(fileAt: first) {
            return inspectSingle(first, hasPartName: split != nil)
        }
        guard let split else { return .failure(.unrelatedFiles) }
        let names = split.allParts
        let byName = Dictionary(files.map { ($0.lastPathComponent, $0) }, uniquingKeysWith: { first, _ in first })
        guard byName.count == files.count, byName.keys.allSatisfy(names.contains) else {
            return .failure(.unrelatedFiles)
        }
        if let missing = names.first(where: { byName[$0] == nil }) {
            return .failure(.missingPart(name: missing, total: split.total))
        }
        return inspectParts(split) { name in
            guard let file = byName[name] else { throw CocoaError(.fileNoSuchFile) }
            let header = try LocalGGUF.parseHeader(of: file, readsTensorTable: true)
            return (header, HubFileTransfer.fileSize(at: file) ?? 0)
        }
    }

    /// ``inspectSet(files:)`` from any one part, read by the caller: `read` returns a named part's header, parsed with
    /// its tensor table, and size. The part `split` names comes first, and alone when it is a whole model.
    public static func inspectSplit(
        _ split: GGUFSplitName, read: (String) throws -> (header: GGUFHeader, fileBytes: Int64)
    ) -> Result<GGUFImportCandidate, GGUFSetRejection> {
        let name = split.allParts[split.index - 1]
        do {
            let (header, _) = try read(name)
            if LocalGGUF.isWhole(header) { return judge(header, fileName: name).mapError(GGUFSetRejection.file) }
        } catch {
            return .failure(.file(rejection(forParseError: error)))
        }
        return inspectParts(split, read: read)
    }

    /// One file. A part under another name is refused: the loader could not find the rest.
    private static func inspectSingle(_ file: URL,
                                      hasPartName: Bool) -> Result<GGUFImportCandidate, GGUFSetRejection> {
        let name = file.lastPathComponent
        if !hasPartName, let rejection = rejection(forFileName: name) { return .failure(.file(rejection)) }
        let header: GGUFHeader
        do {
            header = try LocalGGUF.parseHeader(of: file, readsTensorTable: true)
        } catch {
            return .failure(.file(rejection(forParseError: error)))
        }
        if (header.splitCount ?? 0) > 1 { return .failure(.renamedPart(name: name)) }
        return judge(header, fileName: name).mapError(GGUFSetRejection.file).map { candidate in
            candidate.leaving(HubFileTransfer.fileSize(at: file).flatMap { header.lookupTableBytes(fileSize: UInt64($0)) })
        }
    }

    /// The loader checks `split.no` and `split.count`; the tensor counts also tell two quants of one model apart.
    private static func inspectParts(
        _ split: GGUFSplitName, read: (String) throws -> (header: GGUFHeader, fileBytes: Int64)
    ) -> Result<GGUFImportCandidate, GGUFSetRejection> {
        let names = split.allParts
        let modelName = split.prefix + ".gguf"
        if let rejection = rejection(forFileName: modelName) { return .failure(.file(rejection)) }
        var parts: [(header: GGUFHeader, fileBytes: Int64)] = []
        for (index, name) in names.enumerated() {
            do {
                let part = try read(name)
                guard part.header.isComplete else { throw GGUFHeaderParser.ParseError.tooShort }
                parts.append(part)
            } catch {
                return .failure(index == 0 ? .file(rejection(forParseError: error)) : .mismatchedPart(name: name))
            }
        }
        let first = parts[0].header
        guard let tensors = first.splitTensorCount else { return .failure(.mismatchedPart(name: names[0])) }
        for (index, part) in parts.enumerated() {
            guard isPart(part.header, at: index), part.header.splitCount == names.count,
                  part.header.splitTensorCount == tensors else {
                return .failure(.mismatchedPart(name: names[index]))
            }
        }
        // No header says which part is short, and part 1 describes the model, so the last one is named.
        let sum = parts.reduce(UInt64(0)) { $0.addingReportingOverflow($1.header.tensorCount).partialValue }
        guard sum == UInt64(exactly: tensors) else {
            return .failure(.mismatchedPart(name: names[names.count - 1]))
        }
        let table = parts.lazy.compactMap { part -> Int64? in
            guard part.fileBytes > 0 else { return nil }
            let sizes = part.header.tensors?.tensorBytes(fileSize: UInt64(part.fileBytes))
            return GGUFLookupTable.bytesLeftInFile(sizes?[GGUFHeader.lookupTableTensor], architecture: first.architecture, holderBytes: part.fileBytes)
        }.first
        return judge(first, fileName: modelName).mapError(GGUFSetRejection.file).map { $0.leaving(table) }
    }

    /// The loader reads `split.no` as uint16 only.
    private static func isPart(_ header: GGUFHeader, at index: Int) -> Bool {
        header.metadata["split.no"] == .uint16(UInt16(index))
    }

    // MARK: Rules

    private static func judge(_ header: GGUFHeader, fileName: String) -> Result<GGUFImportCandidate, GGUFImportRejection> {
        switch header.generalType?.lowercased() {
        case "mmproj"?: return .failure(.visionProjector)
        case "imatrix"?: return .failure(.importanceMatrix)
        case "adapter"?: return .failure(.adapter)
        default: break
        }
        if header.metadata.keys.contains(where: { $0.hasPrefix("adapter.") })
            || header.tensorNames.contains(where: ModelArtifactClassifier.isLoRATensor) {
            return .failure(.adapter)
        }
        if ModelArtifactClassifier.isDraftHead(header) { return .failure(.draftHead) }
        if ModelArtifactClassifier.nameKind(of: fileName) == .auxiliary(.draftHead), !isWholeModel(header) {
            return .failure(.draftHead)
        }
        guard let architecture = header.architecture?.lowercased(), !architecture.isEmpty else {
            return .failure(.missingArchitecture)
        }
        if PinnedRuntimes.llamaCppNonChatArchitectures[architecture] != nil {
            return .failure(.notAChatModel(architecture: architecture))
        }
        return .success(GGUFImportCandidate(header: header, architecture: architecture))
    }

    /// The checker's test for a draft-named file that is a model after all: a small chat model published for
    /// drafting carries its layers, an MTP head only a few tensors.
    private static func isWholeModel(_ header: GGUFHeader) -> Bool {
        guard let blocks = header.blockCount, blocks > 0 else { return false }
        return header.tensorCount >= UInt64(blocks) * 4
    }

    /// `…-00002-of-00005.gguf` → (2, 5).
    static func splitPart(_ fileName: String) -> (index: Int, total: Int)? {
        guard HuggingFaceRepo.isShard(fileName) else { return nil }
        let parts = (fileName as NSString).deletingPathExtension.split(separator: "-")
        guard let index = Int(parts[parts.count - 3]), let total = Int(parts[parts.count - 1]) else { return nil }
        return (index, total)
    }
}
