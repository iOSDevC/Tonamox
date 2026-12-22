import Foundation

// MARK: - GGUFImportRejection

/// Why a local `.gguf` cannot be imported as a chat model. Host apps map each case to their own copy.
public enum GGUFImportRejection: Error, Sendable, Equatable {
    /// The name does not end in `.gguf`.
    case notGGUFExtension
    /// One part of a multi-part GGUF (`…-00001-of-00003.gguf`); the single-file loader cannot assemble it.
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

// MARK: - GGUFImportCandidate

/// A `.gguf` that passed ``GGUFImportCheck``: one file, a model, a chat architecture.
public struct GGUFImportCandidate: Sendable, Equatable {
    public let header: GGUFHeader
    /// `general.architecture`, lowercased.
    public let architecture: String

    /// False when the pinned llama.cpp build does not list the architecture: the file imports but will not load
    /// until a later build.
    public var isKnownArchitecture: Bool { PinnedRuntimes.llamaCppArchitectures.contains(architecture) }

    /// The pinned llama.cpp build the architecture was checked against.
    public static var llamaCppBuild: String { PinnedRuntimes.llamaCppBuild }
}

// MARK: - GGUFImportCheck

/// Checks a local `.gguf` before an app copies it into its models folder, with the compatibility checker's rules
/// for one file: its name, then its header.
public enum GGUFImportCheck {
    /// Bytes read from the start of the file. `general.*` keys come first, so a header cut inside a long tokenizer
    /// vocabulary still answers every question asked here.
    public static let headerReadLimit = 8 * 1_048_576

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
        let header: GGUFHeader
        do {
            header = try GGUFHeaderParser.parse(headerBytes, readsTensorTable: true)
        } catch GGUFHeaderParser.ParseError.notGGUF {
            return .failure(.notGGUF)
        } catch GGUFHeaderParser.ParseError.unsupportedVersion(let version) {
            return .failure(.unsupportedVersion(version))
        } catch {
            return .failure(.unreadable)
        }
        return judge(header, fileName: fileName)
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
