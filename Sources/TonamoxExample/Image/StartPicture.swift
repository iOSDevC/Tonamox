import CoreGraphics
import Foundation
import TonamoxImageGen

// MARK: - StartPicture

/// The picture a run starts from, with what the screen and the history need from it.
nonisolated struct StartPicture: Sendable {
    let image: DiffusionStartImage
    /// Without the original's metadata.
    let png: Data
    let thumbnail: CGImage?
    private static let thumbnailPixels = 480

    init(_ image: DiffusionStartImage) throws {
        self.image = image
        png = try image.pngData()
        thumbnail = ImageThumbnails.decode(png, maxPixel: Self.thumbnailPixels)
    }

    @concurrent static func load(_ data: Data) async throws -> StartPicture {
        try StartPicture(DiffusionStartImage(data: data))
    }

    /// A file from the importer is readable only inside its security scope.
    @concurrent static func load(contentsOf url: URL) async throws -> StartPicture {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        return try StartPicture(DiffusionStartImage(contentsOf: url))
    }
}

// MARK: - StartPictureModel

/// Loads the chosen picture. The last choice wins.
@Observable
final class StartPictureModel {
    private(set) var chosen: StartPicture?
    private(set) var isLoading = false
    private(set) var failure: FailureNotice?
    @ObservationIgnored private var loads = 0

    /// Replaces the picture; `false` when it can't be read, which leaves none, or when another choice came meanwhile.
    @discardableResult
    func load(_ read: () async throws -> StartPicture) async -> Bool {
        loads += 1
        let current = loads
        isLoading = true
        failure = nil
        chosen = nil
        do {
            let loaded = try await read()
            guard current == loads else { return false }
            chosen = loaded
        } catch {
            guard current == loads else { return false }
            failure = FailureNotice(error)
        }
        isLoading = false
        return chosen != nil
    }

    /// Also ends a load in progress.
    func set(_ picture: StartPicture?) {
        loads += 1
        isLoading = false
        failure = nil
        chosen = picture
    }
}
