import SwiftUI
import CoreGraphics
import ImageIO

// MARK: - ImageThumbnails

/// Pictures scaled down while decoding, off the main actor, so a long history never holds full bitmaps.
nonisolated enum ImageThumbnails {
    @concurrent static func load(_ url: URL, maxPixel: Int) async -> CGImage? {
        guard !Task.isCancelled else { return nil }
        return CGImageSourceCreateWithURL(url as CFURL, sourceOptions).flatMap { decode($0, maxPixel: maxPixel) }
    }

    static func decode(_ data: Data, maxPixel: Int) -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, sourceOptions).flatMap { decode($0, maxPixel: maxPixel) }
    }

    /// Pixel size read from the header, without decoding.
    @concurrent static func pixelSize(of url: URL) async -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (width, height)
    }

    private static func decode(_ source: CGImageSource, maxPixel: Int) -> CGImage? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceShouldCacheImmediately: true,
                       kCGImageSourceThumbnailMaxPixelSize: maxPixel] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), options)
    }

    private static var sourceOptions: CFDictionary {
        [kCGImageSourceShouldCache: false] as CFDictionary
    }
}

/// Decoded grid thumbnails; the system empties it under memory pressure. The files never change, so the path is enough.
private final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let images = NSCache<NSURL, CGImage>()

    private init() {
        images.countLimit = 120
    }

    subscript(url: URL) -> CGImage? {
        get { images.object(forKey: url as NSURL) }
        set {
            if let newValue { images.setObject(newValue, forKey: url as NSURL) }
        }
    }
}

// MARK: - Views

/// A square grid thumbnail, loaded when it appears.
struct ThumbnailView: View {
    let fileURL: URL
    private static let maxPixel = 480
    @State private var picture: CGImage?
    @State private var isMissing = false

    var body: some View {
        Color.secondary.opacity(0.15)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let picture {
                    Image(decorative: picture, scale: 1).resizable().scaledToFill()
                } else if isMissing {
                    Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .task(id: fileURL) { await load() }
    }

    private func load() async {
        if let cached = ThumbnailCache.shared[fileURL] {
            picture = cached
            return
        }
        let loaded = await ImageThumbnails.load(fileURL, maxPixel: Self.maxPixel)
        guard !Task.isCancelled else { return }
        ThumbnailCache.shared[fileURL] = loaded
        picture = loaded
        isMissing = loaded == nil
    }
}

/// One picture at reading size, in its own proportions.
struct LargePictureView: View {
    let fileURL: URL
    let label: String
    private static let maxPixel = 2048
    @State private var bitmap: CGImage?
    @State private var isMissing = false

    var body: some View {
        // Not a Group: that would run the task again for each branch.
        ZStack {
            if let bitmap {
                Image(bitmap, scale: 1, label: Text(verbatim: label)).resizable().scaledToFit()
            } else if isMissing {
                ContentUnavailableView("The image could not be read", systemImage: "photo.badge.exclamationmark")
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 240)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .task(id: fileURL) {
            let loaded = await ImageThumbnails.load(fileURL, maxPixel: Self.maxPixel)
            guard !Task.isCancelled else { return }
            bitmap = loaded
            isMissing = loaded == nil
        }
    }
}
