import Foundation

/// Joins a finished background response to the file's `.partial`.
///
/// The system deletes a download task's temp file as soon as its delegate returns, so ``stageTail(from:for:)`` only
/// renames it next to the destination (same volume) and the join runs later under the file's ``DownloadGate`` turn.
/// The SHA-256 check and the move into place stay with the path that already handles a complete partial.
enum BackgroundDownloadFinalizer {
    static let tailExtension = "tail"

    static func tailURL(for destination: URL) -> URL {
        HubFileTransfer.partialURL(for: destination).appendingPathExtension(tailExtension)
    }

    /// Moves the task's temp file to `<destination>.partial.tail`, replacing an older tail.
    static func stageTail(from location: URL, for destination: URL) throws {
        let tail = tailURL(for: destination)
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fileManager.fileExists(atPath: tail.path(percentEncoded: false)) {
            try fileManager.removeItem(at: tail)
        }
        try fileManager.moveItem(at: location, to: tail)
    }

    /// Appends the tail to the partial (a 206 reply) or makes it the partial (a 200 reply, which carries the whole
    /// file), then checks the result is not longer than the file. Returns the partial's size.
    ///
    /// A range reply must continue a partial of exactly `baseOffset` bytes; anything else means the partial changed
    /// under the task and throws at once instead of after the hash. A range reply from offset 0 (a task resumed from
    /// its resume data) is renamed, not copied, so it never needs the file's size twice on disk.
    @discardableResult
    static func merge(destination: URL, append: Bool, baseOffset: Int64, expectedSize: Int64, path: String,
                      freeSpace: (URL) -> Int64? = HubFileTransfer.volumeFreeSpace) throws -> Int64 {
        let fileManager = FileManager.default
        let tail = tailURL(for: destination)
        let partial = HubFileTransfer.partialURL(for: destination)
        guard fileManager.fileExists(atPath: tail.path(percentEncoded: false)) else {
            throw DownloadConflictError.partialChanged(path: path)
        }
        if append {
            guard (HubFileTransfer.fileSize(at: partial) ?? 0) == baseOffset else {
                throw DownloadConflictError.partialChanged(path: path)
            }
        }
        if append, baseOffset > 0 {
            let needed = HubFileTransfer.fileSize(at: tail) ?? 0
            if let free = freeSpace(partial.deletingLastPathComponent()), free < needed {
                throw ModelDownloadError.insufficientSpace(neededBytes: needed, availableBytes: free)
            }
            let writer = try FileHandle(forWritingTo: partial)
            defer { try? writer.close() }
            let reader = try FileHandle(forReadingFrom: tail)
            defer { try? reader.close() }
            try writer.seekToEnd()
            while let block = try reader.read(upToCount: copyBlock), !block.isEmpty {
                try writer.write(contentsOf: block)
            }
            try writer.close()
            try fileManager.removeItem(at: tail)
        } else {
            // The origin attribute rides on the partial; a replaced partial gets it back from the caller.
            if fileManager.fileExists(atPath: partial.path(percentEncoded: false)) {
                try fileManager.removeItem(at: partial)
            }
            try fileManager.moveItem(at: tail, to: partial)
        }
        let size = HubFileTransfer.fileSize(at: partial) ?? 0
        if expectedSize > 0, size > expectedSize {
            try? fileManager.removeItem(at: partial)
            throw ModelDownloadError.sizeMismatch(path: path, expected: expectedSize, actual: size)
        }
        return size
    }

    private static let copyBlock = 8 * 1024 * 1024

    /// Removes the partial and any tail of `destination`.
    static func discard(destination: URL) {
        try? FileManager.default.removeItem(at: tailURL(for: destination))
        try? FileManager.default.removeItem(at: HubFileTransfer.partialURL(for: destination))
    }
}
