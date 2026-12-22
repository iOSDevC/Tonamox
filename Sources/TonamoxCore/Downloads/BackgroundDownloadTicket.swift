import CryptoKit
import Foundation
import os

// MARK: - Roots

/// The folders a ticket's relative path can be resolved against in this launch. Container paths change across
/// installs and updates, so a ticket stores which root it belongs to, never an absolute path.
package struct BackgroundDownloadRoots: Sendable, Equatable {
    package let storageRoot: URL
    package let appFolder: URL?

    package init(storageRoot: URL, appFolder: URL?) {
        self.storageRoot = storageRoot
        self.appFolder = appFolder
    }

    package static var current: BackgroundDownloadRoots {
        BackgroundDownloadRoots(storageRoot: ModelDownloads.storageRoot, appFolder: DownloadedModels.appDownloadsFolder)
    }
}

/// Thrown when a ticket cannot name a file inside its root: the root is not configured in this launch, or the stored
/// path is absolute or climbs out of it.
package struct BackgroundTicketPathError: Error, Equatable {
    package let relativePath: String
}

// MARK: - Ticket

/// Everything a background transfer needs to be finished, resumed or cancelled after the app was relaunched.
package struct BackgroundDownloadTicket: Codable, Sendable, Equatable {
    package enum RootFolder: String, Codable, Sendable {
        case appFolder
        case storageRoot
    }

    package enum Status: String, Codable, Sendable {
        /// A task runs (or ran until the process died).
        case transferring
        /// No task runs; resume data may be stored next to the ticket.
        case paused
        /// The finished response body sits in `<file>.partial.tail`, not yet joined to the partial.
        case stagedAppend
        case stagedReplace
        /// The partial holds the whole file and waits for the SHA-256 check and the move into place.
        case merged
    }

    package var fileKey: String
    package var modelID: String
    package var displayName: String
    package var format: String
    package var repoID: String
    package var rootKind: RootFolder
    package var relativePath: String
    /// The Hugging Face `resolve` URL; the signed CDN URL is resolved again for every new task.
    package var source: URL
    package var expectedSize: Int64
    package var sha256: String?
    /// Bytes the partial held when the current task started; its response is appended after them.
    package var baseOffset: Int64 = 0
    /// Bytes the current task received so far.
    package var reportedBytes: Int64 = 0
    package var etag: String?
    package var allowsCellular: Bool
    package var stage: Status = .transferring
    /// The current task was created from resume data, so a failure without new data falls back to the partial.
    package var resumedFromData = false
    /// A signed URL refused on resume is resolved again once.
    package var reresolved = false
    /// The ``BackgroundDownloadGroup`` this file belongs to (an MLX snapshot or a split GGUF); `nil` for a
    /// single-file download.
    package var groupKey: String?

    /// Bytes of the file this download holds, on disk or in the system's temp file.
    package var doneBytes: Int64 { min(expectedSize, baseOffset + reportedBytes) }

    /// The file the ticket downloads, under the root it names.
    package func destination(in roots: BackgroundDownloadRoots) throws -> URL {
        let root: URL? = switch rootKind {
        case .appFolder: roots.appFolder
        case .storageRoot: roots.storageRoot
        }
        return try Self.resolve(relativePath, under: root)
    }

    /// `relativePath` under `root`; throws when there is no root or the path is absolute or climbs out of it.
    static func resolve(_ relativePath: String, under root: URL?) throws -> URL {
        let components = relativePath.split(separator: "/", omittingEmptySubsequences: false)
        guard let root, !relativePath.hasPrefix("/"),
              components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw BackgroundTicketPathError(relativePath: relativePath)
        }
        return components.reduce(root) { $0.appending(path: String($1), directoryHint: .notDirectory) }
    }

    /// `file` relative to `root`, or `nil` when it is not inside it.
    static func relativePath(of file: URL, under root: URL) -> String? {
        let prefix = root.storagePath + "/"
        let path = file.storagePath
        return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : nil
    }

    /// `file` as a path relative to the first root that contains it.
    package static func locate(_ file: URL, in roots: BackgroundDownloadRoots) -> (RootFolder, String)? {
        let candidates: [(RootFolder, URL?)] = [(.appFolder, roots.appFolder), (.storageRoot, roots.storageRoot)]
        for (kind, root) in candidates {
            guard let root, let relative = relativePath(of: file, under: root) else { continue }
            return (kind, relative)
        }
        return nil
    }
}

// MARK: - Store

/// Tickets and resume data in `Application Support/Background downloads/`, one JSON file per file key, written
/// atomically. The source of truth for every background download, running or paused; a task only carries its key.
package struct BackgroundDownloadStore: Sendable {
    package let directory: URL

    package init(directory: URL) {
        self.directory = directory
    }

    package static var standard: BackgroundDownloadStore {
        let support = URL.applicationSupportDirectory
        return BackgroundDownloadStore(directory: support.appending(path: "Background downloads",
                                                                    directoryHint: .isDirectory))
    }

    private static let log = Logger(subsystem: "dev.auralocal", category: "BackgroundDownloads")

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    private static let decoder = JSONDecoder()

    /// A file name safe for any key: keys hold `/` and `:`.
    static func stem(for key: String) -> String {
        SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func ticketURL(_ key: String) -> URL {
        directory.appending(path: Self.stem(for: key) + ".json", directoryHint: .notDirectory)
    }

    func resumeDataURL(_ key: String) -> URL {
        directory.appending(path: Self.stem(for: key) + ".resume", directoryHint: .notDirectory)
    }

    package func save(_ ticket: BackgroundDownloadTicket) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Self.encoder.encode(ticket).write(to: ticketURL(ticket.fileKey), options: .atomic)
        } catch {
            Self.log.error("could not save the ticket of \(ticket.fileKey, privacy: .public): \(error, privacy: .public)")
        }
    }

    package func loadAll() -> [BackgroundDownloadTicket] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? []
        return names.filter { $0.hasSuffix(".json") }.compactMap { name in
            let file = directory.appending(path: name, directoryHint: .notDirectory)
            guard let data = try? Data(contentsOf: file) else { return nil }
            return try? Self.decoder.decode(BackgroundDownloadTicket.self, from: data)
        }
    }

    package func remove(_ key: String) {
        try? FileManager.default.removeItem(at: ticketURL(key))
        removeResumeData(key)
    }

    package func saveResumeData(_ data: Data, for key: String) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: resumeDataURL(key), options: .atomic)
        } catch {
            Self.log.error("could not save resume data of \(key, privacy: .public): \(error, privacy: .public)")
        }
    }

    package func resumeData(for key: String) -> Data? {
        try? Data(contentsOf: resumeDataURL(key))
    }

    package func removeResumeData(_ key: String) {
        try? FileManager.default.removeItem(at: resumeDataURL(key))
    }
}
