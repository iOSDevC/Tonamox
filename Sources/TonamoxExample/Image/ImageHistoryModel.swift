import Foundation
import TonamoxImageGen

// MARK: - ImageItem

/// An image of the grid: a history record, or one of this session that is not saved, whose files are temporary.
nonisolated struct ImageItem: Identifiable, Equatable, Sendable {
    let record: ImageHistoryRecord
    let fileURL: URL
    let startImageURL: URL?
    let isSaved: Bool

    var id: UUID { record.id }

    /// The same image with another text over it.
    func captioned(_ caption: PictureCaption?) -> ImageItem {
        var changed = record
        changed.caption = caption?.text
        return ImageItem(record: changed, fileURL: fileURL, startImageURL: startImageURL, isSaved: isSaved)
    }

    /// The file to show and share: the image itself, or a new temporary copy with its text drawn. The image itself
    /// stays clean, so the text can change and a model never gets it.
    @concurrent func presentedFile() async throws -> URL {
        guard let caption = PictureCaption(record.caption) else { return fileURL }
        let folder = ImageRunFiles.captionedCopies(of: id)
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let copy = folder.appending(path: fileURL.deletingPathExtension().lastPathComponent + ".png")
        let png = try caption.pngData(over: fileURL)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try png.write(to: copy)
        return copy
    }
}

/// A picture an engine just wrote into its run's folder of ``ImageRunFiles``.
nonisolated struct NewImage: Sendable {
    let record: ImageHistoryRecord
    let fileURL: URL
}

struct HistorySaveFailure: LocalizedError {
    let underlying: any Error
    var errorDescription: String? { "The image could not be saved to history: \(underlying.localizedDescription)" }
    var recoverySuggestion: String? { "It stays in the list until you close the app. Share it to keep it." }
}

// MARK: - ImageHistoryModel

/// The images every engine of the Image tab made: the saved ones from ``ImageHistoryStore`` and this session's
/// unsaved ones.
@Observable
final class ImageHistoryModel {
    private static let savesKey = "auraExample.savesImageHistory"
    private nonisolated static let startPictureName = "start.png"

    private(set) var savedItems: [ImageItem] = []
    private(set) var sessionItems: [ImageItem] = []
    /// Damaged records included, so it can be above zero with an empty list.
    private(set) var totalBytes: Int64 = 0
    var savesNewImages: Bool {
        didSet { UserDefaults.standard.set(savesNewImages, forKey: Self.savesKey) }
    }

    @ObservationIgnored private let store: ImageHistoryStore
    @ObservationIgnored private var reloads = 0

    init(store: ImageHistoryStore = .standard) {
        self.store = store
        savesNewImages = UserDefaults.standard.object(forKey: Self.savesKey) as? Bool ?? true
    }

    /// Newest first; the images of one run stay in its order.
    var items: [ImageItem] {
        guard !sessionItems.isEmpty else { return savedItems }
        return (sessionItems + savedItems).sorted {
            $0.record.createdAt == $1.record.createdAt ? $0.record.imageIndex < $1.record.imageIndex
                : $0.record.createdAt > $1.record.createdAt
        }
    }

    func reload() async {
        reloads += 1
        let current = reloads
        let records = await store.records()
        let bytes = await store.totalBytes()
        // A later reload saw newer files.
        guard current == reloads else { return }
        savedItems = records.map(savedItem)
        totalBytes = bytes
    }

    private func savedItem(_ record: ImageHistoryRecord) -> ImageItem {
        ImageItem(record: record, fileURL: store.imageURL(for: record), startImageURL: store.startImageURL(for: record),
                  isSaved: true)
    }

    // MARK: Adding

    /// Adds the images of one run, saved or not as the switch says. One that can't be saved stays in the session list;
    /// the returned error says why.
    func add(_ images: [NewImage], startPicturePNG: Data? = nil) async -> HistorySaveFailure? {
        var unsaved = images
        var lastError: (any Error)?
        if savesNewImages {
            unsaved = []
            for image in images {
                do {
                    try await store.save(image.record, imageAt: image.fileURL, startImagePNG: startPicturePNG)
                } catch {
                    unsaved.append(image)
                    lastError = error
                }
            }
            await reload()
        }
        if unsaved.isEmpty {
            await Self.remove(Set(images.map { $0.fileURL.deletingLastPathComponent() }))
        } else {
            let startURL = await Self.keepStartPicture(startPicturePNG, nextTo: unsaved[0].fileURL)
            sessionItems += unsaved.map {
                ImageItem(record: $0.record, fileURL: $0.fileURL, startImageURL: startURL, isSaved: false)
            }
        }
        return lastError.map { HistorySaveFailure(underlying: $0) }
    }

    @concurrent private nonisolated static func keepStartPicture(_ png: Data?, nextTo image: URL) async -> URL? {
        guard let png else { return nil }
        let file = image.deletingLastPathComponent().appending(path: startPictureName)
        return (try? png.write(to: file)) == nil ? nil : file
    }

    // MARK: Caption

    /// Changes the text over a finished image without touching its file.
    func setCaption(_ caption: PictureCaption?, of item: ImageItem) async throws {
        if item.isSaved {
            try await store.setCaption(caption?.text, of: item.id)
            await reload()
        } else if let index = sessionItems.firstIndex(where: { $0.id == item.id }) {
            sessionItems[index] = sessionItems[index].captioned(caption)
        }
    }

    // MARK: Removing

    func delete(_ item: ImageItem) async throws {
        if item.isSaved {
            try await store.delete(id: item.id)
            await Self.remove([ImageRunFiles.captionedCopies(of: item.id)])
            await reload()
        } else {
            sessionItems.removeAll { $0.id == item.id }
            let folder = item.fileURL.deletingLastPathComponent()
            let isShared = sessionItems.contains { $0.fileURL.deletingLastPathComponent() == folder }
            await Self.remove([isShared ? item.fileURL : folder, ImageRunFiles.captionedCopies(of: item.id)])
        }
    }

    /// Every saved record, damaged ones included. This session's unsaved images stay.
    func deleteAllSaved() async throws {
        let copies = Set(savedItems.map { ImageRunFiles.captionedCopies(of: $0.id) })
        do {
            try await store.deleteAll()
            await Self.remove(copies)
        } catch {
            await reload()
            throw error
        }
        await reload()
    }

    /// Each run wrote into its own temporary folder.
    func clearUnsaved() async {
        let folders = Set(sessionItems.flatMap {
            [$0.fileURL.deletingLastPathComponent(), ImageRunFiles.captionedCopies(of: $0.id)]
        })
        sessionItems = []
        await Self.remove(folders)
    }

    @concurrent private nonisolated static func remove(_ urls: Set<URL>) async {
        urls.forEach { try? FileManager.default.removeItem(at: $0) }
    }
}
