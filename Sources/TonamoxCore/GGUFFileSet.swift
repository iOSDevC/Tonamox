import Foundation
import Synchronization

/// The files one GGUF needs in one folder: the file itself, or every part of a split. A whole model that only has a
/// part's name is a set of its own, as llama.cpp goes by `split.count`.
package struct GGUFFileSet: Sendable, Equatable {
    /// Every file the model needs, part 1 first; on disk or not.
    package let files: [URL]
    /// Those on disk, in the same order. A whole model with a sibling's name is not one of them.
    package let present: [URL]

    /// The set `url` belongs to; `url` may be any part and need not exist.
    package init(fileAt url: URL) {
        guard let split = GGUFSplitName(url.lastPathComponent) else {
            files = [url]
            present = Self.isFile(url) ? [url] : []
            return
        }
        let folder = url.deletingLastPathComponent()
        let parts = split.allParts.map { folder.appending(path: $0, directoryHint: .notDirectory) }
        let found = parts.filter(Self.isFile)
        // Parts 2 and up have a few keys in their header, so a complete set costs one small read for each.
        if found.count == split.total, !parts.dropFirst().contains(where: LocalGGUF.isWhole(fileAt:)) {
            files = parts
            present = parts
        } else if found.contains(parts[split.index - 1]), LocalGGUF.isWhole(fileAt: url) {
            files = [url]
            present = [url]
        } else {
            files = parts
            present = found.filter { !LocalGGUF.isWhole(fileAt: $0) }
        }
    }

    package var isSplit: Bool { files.count > 1 }
    package var missing: [URL] { files.filter { !present.contains($0) } }
    package var isInstalled: Bool { present.count == files.count }

    /// Bytes of the finished files.
    var finishedBytes: Int64 { present.compactMap(HubFileTransfer.fileSize(at:)).saturatingSum() }

    /// Bytes of the finished files, and of the partial of each file that is not finished.
    var bytesOnDisk: Int64 {
        let partials = missing.compactMap { HubFileTransfer.fileSize(at: HubFileTransfer.partialURL(for: $0)) }
        return (partials + [finishedBytes]).saturatingSum()
    }

    private static func isFile(_ url: URL) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path(percentEncoded: false), isDirectory: &isFolder)
            && !isFolder.boolValue
    }
}

/// Answers of ``LocalGGUF/isWhole(fileAt:)`` by path, size and date: a set waiting for a part asks on every redraw.
enum WholeFileCache {
    private struct Answer {
        let size: Int64
        let modified: Date
        let isWhole: Bool
    }

    private static let answers = Mutex<[String: Answer]>([:])

    static func isWhole(_ url: URL, read: (URL) -> Bool) -> Bool {
        let file = url.resolvingSymlinksInPath()
        let path = file.path(percentEncoded: false)
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              let size = (attributes[.size] as? NSNumber)?.int64Value,
              let modified = attributes[.modificationDate] as? Date else { return false }
        if let known = answers.withLock({ $0[path] }), known.size == size, known.modified == modified {
            return known.isWhole
        }
        let isWhole = read(file)
        answers.withLock { $0[path] = Answer(size: size, modified: modified, isWhole: isWhole) }
        return isWhole
    }
}
