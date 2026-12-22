import Foundation

/// One part of a split GGUF, by llama.cpp's own naming rule: `<prefix>-00001-of-00002.gguf`.
public struct GGUFSplitName: Sendable, Equatable {
    /// Everything before the part suffix, repo subfolder included.
    public let prefix: String
    /// 1-based position in the set.
    public let index: Int
    public let total: Int

    /// `total` comes from a pasted name or a remote listing and drives one request and one lock per part.
    static let maxParts = 256
    /// `-00001-of-00002.gguf`
    private static let suffixLength = 20

    /// `nil` unless the name ends exactly as llama.cpp writes it, with `total` in 2...256 and `index` in 1...`total`.
    public init?(_ filename: String) {
        let bytes = Array(filename.utf8)
        let stem = bytes.dropLast(Self.suffixLength)
        let suffix = Array(bytes.suffix(Self.suffixLength))
        guard let last = stem.last, last != UInt8(ascii: "/"), suffix[0] == UInt8(ascii: "-"),
              suffix[6..<10].elementsEqual("-of-".utf8), suffix[15...].elementsEqual(".gguf".utf8),
              let index = Self.number(suffix[1..<6]), let total = Self.number(suffix[10..<15]),
              (2...Self.maxParts).contains(total), (1...total).contains(index) else { return nil }
        prefix = String(decoding: stem, as: UTF8.self)
        self.index = index
        self.total = total
    }

    public var firstPart: String { name(ofPart: 1) }

    /// Every part's name, in index order.
    public var allParts: [String] { (1...total).map(name(ofPart:)) }

    /// `url` with its last path component replaced by `name`; folders, revision and query stay.
    static func replacingFile(in url: URL, with name: String) -> URL? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let encoded = name.addingPercentEncoding(withAllowedCharacters: pathComponentCharacters),
              let slash = parts.percentEncodedPath.lastIndex(of: "/") else { return nil }
        parts.percentEncodedPath = String(parts.percentEncodedPath[...slash]) + encoded
        return parts.url
    }

    private static let pathComponentCharacters = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/;"))

    private func name(ofPart part: Int) -> String {
        prefix + String(format: "-%05d-of-%05d.gguf", part, total)
    }

    /// `Int(_:)` would also take a sign.
    private static func number(_ digits: ArraySlice<UInt8>) -> Int? {
        digits.reduce(0 as Int?) { value, digit in
            guard let value, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(digit) else { return nil }
            return value * 10 + Int(digit - UInt8(ascii: "0"))
        }
    }
}

extension Model {
    /// Every file this GGUF needs, part 1 first; one element for a single file, empty for MLX.
    /// A part-like name that ``GGUFSplitName`` rejects comes back alone: the loaders refuse it.
    public var ggufPartFilenames: [String] {
        guard format == .gguf, let ggufFilename else { return [] }
        return GGUFSplitName(ggufFilename)?.allParts ?? [ggufFilename]
    }
}

extension Model {
    /// Why a split GGUF cannot load, checked before llama.cpp, which only says that loading failed; `nil` for a single
    /// file (whatever its name), a complete set, and a set with nothing on disk.
    func ggufLoadProblem() -> String? {
        guard format == .gguf, let file = resolvedFileURL, let split = GGUFSplitName(file.lastPathComponent) else {
            return nil
        }
        let set = GGUFFileSet(fileAt: file)
        guard set.isSplit else { return nil }
        guard split.index == 1 else {
            return "\(file.lastPathComponent) is part \(split.index) of \(split.total). "
                + "Open part 1, \(split.firstPart)."
        }
        guard !set.present.isEmpty, let name = set.missing.first?.lastPathComponent,
              let part = GGUFSplitName(name) else { return nil }
        return "\(displayName) cannot load: \(name) is missing (part \(part.index) of \(split.total)). "
            + "Download the model again to fetch only that part."
    }
}
