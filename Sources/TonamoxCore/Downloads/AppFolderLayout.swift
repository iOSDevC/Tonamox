import Foundation
import Synchronization

// MARK: - AppFolderLayout

/// A folder one app downloads GGUF files into instead of the shared models root, set with
/// ``DownloadedModels/useAppDownloadsFolder(_:)``. Laid out for people browsing it in Files: `<author>/<file>.gguf`,
/// or `<author>/<repo>/<file>.gguf` when another repo of the same author already took that file name.
///
/// Each download records its repo id in an extended attribute, so a scan reports the full `<org>/<repo>` and two
/// repos never share a file. A file without it (dropped in through Files) is taken as any repo's file of that name.
enum AppFolderLayout {
    private static let configured = Mutex<URL?>(nil)

    static let originAttribute = "dev.tonamox.repo-id"

    static var url: URL? { configured.withLock { $0 } }

    static func set(_ folder: URL?) {
        configured.withLock { $0 = folder?.diskIndependentFileURL }
    }

    /// `<author>/<file>` first, then `<author>/<repo>/<file>`; one path for a repo id without a `/`. A file kept in a
    /// repo subfolder (`gguf/x.gguf`) is laid out by its name alone, the way the downloader stores it.
    static func candidates(repoID: String, filename rawFilename: String, in folder: URL) -> [URL] {
        let filename = rawFilename.split(separator: "/").last.map(String.init) ?? rawFilename
        let author = repoID.split(separator: "/").first.map(String.init) ?? ""
        let flat = author.isEmpty ? folder : folder.appending(path: author, directoryHint: .isDirectory)
        let first = flat.appending(path: filename, directoryHint: .notDirectory)
        guard repoID.contains("/") else { return [first] }
        let nested = folder.appending(path: repoID, directoryHint: .isDirectory)
            .appending(path: filename, directoryHint: .notDirectory)
        return [first, nested]
    }

    /// The finished file of `repoID`'s `filename` under `folder`, if any.
    static func existingFile(repoID: String, filename: String, in folder: URL) -> URL? {
        candidates(repoID: repoID, filename: filename, in: folder).first { file in
            isRegularFile(file) && belongs(file, to: repoID)
        }
    }

    /// Where a new download goes: the first candidate unless its finished file or partial is another repo's.
    static func destination(repoID: String, filename: String, in folder: URL) -> URL {
        let paths = candidates(repoID: repoID, filename: filename, in: folder)
        let taken = paths.dropLast().first { file in
            [file, HubFileTransfer.partialURL(for: file)].contains { path in
                FileManager.default.fileExists(atPath: path.path(percentEncoded: false)) && !belongs(path, to: repoID)
            }
        }
        return taken == nil ? paths[0] : paths[paths.count - 1]
    }

    /// The folders ``candidates(repoID:filename:in:)`` looks in, in the same order.
    static func folders(repoID: String, in folder: URL) -> [URL] {
        candidates(repoID: repoID, filename: "x", in: folder).map { $0.deletingLastPathComponent() }
    }

    /// `repoID`'s complete copy of `filename`: the file, or part 1 of a split whose parts all sit beside it.
    static func existingSet(repoID: String, filename: String, in folder: URL) -> URL? {
        candidates(repoID: repoID, filename: filename, in: folder).first { file in
            let set = GGUFFileSet(fileAt: file)
            return set.isInstalled && set.files.allSatisfy { isRegularFile($0) && belongs($0, to: repoID) }
        }
    }

    /// The one folder every part of a split goes to: the first, unless a part's file or partial there is another repo's.
    static func destinationFolder(repoID: String, filenames: [String], in folder: URL) -> URL {
        let folders = folders(repoID: repoID, in: folder)
        let isTaken = folders.count > 1 && filenames.contains { name in
            destination(repoID: repoID, filename: name, in: folder).deletingLastPathComponent() != folders[0]
        }
        return isTaken ? folders[folders.count - 1] : folders[0]
    }

    /// Every finished or partial file under `folder` that holds `repoID`'s `filename`.
    static func ownedFiles(repoID: String, filename: String, in folder: URL) -> [URL] {
        candidates(repoID: repoID, filename: filename, in: folder).flatMap { ownedFiles(at: $0, repoID: repoID) }
    }

    /// `file` and its `.partial`, those present that hold `repoID`'s download.
    static func ownedFiles(at file: URL, repoID: String) -> [URL] {
        [file, HubFileTransfer.partialURL(for: file)].filter { path in
            FileManager.default.fileExists(atPath: path.path(percentEncoded: false)) && belongs(path, to: repoID)
        }
    }

    static func origin(of file: URL) -> String? {
        ExtendedAttributes.string(named: originAttribute, of: file)
    }

    static func markOrigin(_ repoID: String, on file: URL) {
        guard !repoID.isEmpty else { return }
        ExtendedAttributes.set(repoID, name: originAttribute, on: file)
    }

    private static func belongs(_ file: URL, to repoID: String) -> Bool {
        origin(of: file).map { $0 == repoID } ?? true
    }

    /// A regular file, or a symlink to one, as ``ModelStorage/firstFile(_:in:)`` accepts.
    private static func isRegularFile(_ url: URL) -> Bool {
        (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
    }
}

extension URL {
    /// The lexical path without the `/private` of `/var`, `/tmp` and `/etc`. `standardizedFileURL` drops that prefix
    /// only while the item exists, so in an App Group container a folder and a file not yet created in it disagree.
    package var diskIndependentFileURL: URL {
        var components = standardized.pathComponents.drop { $0 == "/" }
        if components.first == "private", ["var", "tmp", "etc"].contains(components.dropFirst().first) {
            components.removeFirst()
        }
        return URL(filePath: "/" + components.joined(separator: "/"),
                   directoryHint: hasDirectoryPath ? .isDirectory : .notDirectory)
    }

    /// The standardized path without percent-encoding or a trailing `/`, so a folder URL made with
    /// `directoryHint: .isDirectory` compares and prefixes like any other.
    var storagePath: String {
        let path = diskIndependentFileURL.path(percentEncoded: false)
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}
