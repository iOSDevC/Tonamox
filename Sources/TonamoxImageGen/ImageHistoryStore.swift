import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Generated images kept on the device: one folder per record, named by its id, with the PNG, the start picture if
/// there was one, and `record.json`. The folder is excluded from backup and nothing is ever removed on its own.
///
/// An actor, so the disk work never runs on the main actor. ``imageURL(for:)`` and ``startImageURL(for:)`` only
/// build a path and need no `await`.
public actor ImageHistoryStore {
    /// `Application Support/<bundle id>/ImageHistory` of this app, never an App Group. Created by the first save.
    public static let standard = ImageHistoryStore(
        directory: URL.applicationSupportDirectory
            .appending(path: Bundle.main.bundleIdentifier ?? "Tonamox", directoryHint: .isDirectory)
            .appending(path: "ImageHistory", directoryHint: .isDirectory))

    private static let imageName = "image.png"
    private static let startImageName = "start.png"
    private static let recordName = "record.json"
    /// `ImageHistoryRecord.caption` in the JSON.
    private static let captionField = "caption"
    private static let incomingPrefix = ".incoming-"
    private static let discardedPrefix = ".discarded-"
    /// Tells a save still running in this process from one that a crash cut short.
    static let ownIncomingPrefix = incomingPrefix + UUID().uuidString + "-"
    private static let pngSignature = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

    public nonisolated let directory: URL
    private var hasRemovedLeftovers = false

    public init(directory: URL) {
        self.directory = directory
    }

    // MARK: Reading

    /// Newest first; images saved with the same date keep the order of their run. A record that is damaged, or that
    /// cannot be read now because the device is locked, is left out and stays on disk.
    public func records() -> [ImageHistoryRecord] {
        removeLeftoversOnce()
        let decoder = JSONDecoder()
        return recordIDs().compactMap { readRecord($0, decoder: decoder) }.sorted(by: Self.isListedBefore)
    }

    public nonisolated func imageURL(for record: ImageHistoryRecord) -> URL {
        file(Self.imageName, of: record.id)
    }

    /// `nil` for a record made without a start picture.
    public nonisolated func startImageURL(for record: ImageHistoryRecord) -> URL? {
        record.hasStartImage ? file(Self.startImageName, of: record.id) : nil
    }

    /// Everything the store holds, damaged records included.
    public func totalBytes() -> Int64 {
        ((try? ownedEntries()) ?? []).reduce(0) { $0 + Self.bytes(under: $1) }
    }

    // MARK: Writing

    /// Copies the image, converted to PNG if it is not one, and returns the record as stored. Throws without
    /// leaving anything in the list; an id that is already saved is never overwritten.
    @discardableResult
    public func save(_ record: ImageHistoryRecord, imageAt source: URL,
                     startImagePNG: Data?) throws -> ImageHistoryRecord {
        let png = try Self.pngData(at: source)
        var saved = record
        saved.hasStartImage = startImagePNG != nil
        let json = try JSONEncoder().encode(saved)

        try prepareDirectory()
        let incoming = entry(Self.ownIncomingPrefix + UUID().uuidString)
        do {
            try Self.createDirectory(incoming)
            try Self.write(png, to: incoming.appending(path: Self.imageName, directoryHint: .notDirectory))
            if let startImagePNG {
                try Self.write(startImagePNG,
                               to: incoming.appending(path: Self.startImageName, directoryHint: .notDirectory))
            }
            try Self.write(json, to: incoming.appending(path: Self.recordName, directoryHint: .notDirectory))
            try FileManager.default.moveItem(at: incoming, to: folder(of: record.id))
        } catch {
            try? FileManager.default.removeItem(at: incoming)
            throw error
        }
        return saved
    }

    /// Changes the text drawn over a saved image, `nil` or blank for none, and returns the record as stored. Only
    /// `record.json` is written. Throws when the record is gone.
    @discardableResult
    public func setCaption(_ caption: String?, of id: ImageHistoryRecord.ID) throws -> ImageHistoryRecord {
        let url = file(Self.recordName, of: id)
        // The fields as they are on disk, so one written by a newer version is not lost.
        guard var fields = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: url.path])
        }
        fields[Self.captionField] = PictureCaption(caption)?.text
        let json = try JSONSerialization.data(withJSONObject: fields)
        var changed = try JSONDecoder().decode(ImageHistoryRecord.self, from: json)
        changed.id = id
        try json.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
        return changed
    }

    /// Does nothing when the record is already gone.
    public func delete(id: ImageHistoryRecord.ID) throws {
        try discard(folder(of: id))
    }

    /// Removes every record, damaged ones included. Files the store did not make are left alone. One that cannot be
    /// removed does not stop the others; its error is thrown at the end.
    public func deleteAll() throws {
        var firstError: (any Error)?
        for entry in try ownedEntries() {
            do {
                try discard(entry)
            } catch {
                firstError = firstError ?? error
            }
        }
        if let firstError { throw firstError }
    }

    // MARK: Paths

    private nonisolated func entry(_ name: String) -> URL {
        directory.appending(path: name, directoryHint: .isDirectory)
    }

    private nonisolated func folder(of id: UUID) -> URL {
        entry(id.uuidString)
    }

    private nonisolated func file(_ name: String, of id: UUID) -> URL {
        folder(of: id).appending(path: name, directoryHint: .notDirectory)
    }

    /// Only the exact spelling the store writes, so the path built from the id is the folder that was listed.
    private static func recordID(folderName: String) -> UUID? {
        guard let id = UUID(uuidString: folderName), id.uuidString == folderName else { return nil }
        return id
    }

    // MARK: Files

    private func entryNames() throws -> [String] {
        do {
            return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                .map(\.lastPathComponent)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
    }

    private func recordIDs() -> [UUID] {
        ((try? entryNames()) ?? []).compactMap(Self.recordID(folderName:))
    }

    private func ownedEntries() throws -> [URL] {
        try entryNames().filter {
            Self.recordID(folderName: $0) != nil || $0.hasPrefix(Self.incomingPrefix)
                || $0.hasPrefix(Self.discardedPrefix)
        }.map(entry)
    }

    private func readRecord(_ id: UUID, decoder: JSONDecoder) -> ImageHistoryRecord? {
        guard Self.isRealDirectory(folder(of: id)), Self.fileBytes(file(Self.imageName, of: id)) > 0,
              let data = try? Data(contentsOf: file(Self.recordName, of: id)),
              var record = try? decoder.decode(ImageHistoryRecord.self, from: data) else { return nil }
        record.id = id
        return record
    }

    private static func isListedBefore(_ left: ImageHistoryRecord, _ right: ImageHistoryRecord) -> Bool {
        if left.createdAt != right.createdAt { return left.createdAt > right.createdAt }
        if left.imageIndex != right.imageIndex { return left.imageIndex < right.imageIndex }
        return left.id.uuidString < right.id.uuidString
    }

    /// Renamed first: a crash while the files go would otherwise leave a picture that no list shows.
    private func discard(_ entryURL: URL) throws {
        let discarded = entry(Self.discardedPrefix + UUID().uuidString)
        do {
            try FileManager.default.moveItem(at: entryURL, to: discarded)
            try FileManager.default.removeItem(at: discarded)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return
        }
    }

    private func removeLeftoversOnce() {
        guard !hasRemovedLeftovers else { return }
        hasRemovedLeftovers = true
        for name in (try? entryNames()) ?? [] where Self.isLeftover(name) {
            try? FileManager.default.removeItem(at: entry(name))
        }
    }

    private static func isLeftover(_ name: String) -> Bool {
        name.hasPrefix(discardedPrefix) || (name.hasPrefix(incomingPrefix) && !name.hasPrefix(ownIncomingPrefix))
    }

    /// The parents are made apart, so Application Support does not take the protection class of the history.
    private func prepareDirectory() throws {
        try FileManager.default.createDirectory(at: directory.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Self.createDirectory(directory)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var target = directory
        try target.setResourceValues(values)
    }

    private static func createDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUnlessOpen])
    }

    /// "Unless open" lets a new file be written while the screen is locked; "complete" would refuse it.
    private static func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: [.withoutOverwriting, .completeFileProtectionUnlessOpen])
    }

    private static func isRealDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    private static func fileBytes(_ url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    private static func bytes(under folder: URL) -> Int64 {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey])
        var total: Int64 = 0
        while let file = files?.nextObject() as? URL {
            total += fileBytes(file)
        }
        return total
    }

    /// Image Playground chooses its own file format, so the bytes decide and not the extension.
    private static func pngData(at source: URL) throws -> Data {
        let data = try Data(contentsOf: source)
        if data.starts(with: pngSignature) { return data }
        let converted = NSMutableData()
        guard let image = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(image) > 0,
              let png = CGImageDestinationCreateWithData(converted, UTType.png.identifier as CFString, 1, nil) else {
            throw unreadableImage(source)
        }
        CGImageDestinationAddImageFromSource(png, image, CGImageSourceGetPrimaryImageIndex(image), nil)
        guard CGImageDestinationFinalize(png) else { throw unreadableImage(source) }
        return converted as Data
    }

    private static func unreadableImage(_ source: URL) -> CocoaError {
        CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: source.path])
    }
}
