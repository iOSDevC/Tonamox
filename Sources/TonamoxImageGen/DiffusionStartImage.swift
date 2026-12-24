import CoreGraphics
import Foundation
import ImageIO

/// The picture an image-to-image run starts from (``DiffusionRequest/startImage``): upright, opaque, sRGB, at most
/// 1536 px on its longest side and without the original's metadata. Reading one decodes a photo, so do it off the main
/// actor.
public struct DiffusionStartImage: Sendable, Equatable {
    static let maximumSide = 1536

    /// Pixels, after the orientation is applied and the size bounded.
    public let width: Int
    /// Pixels, after the orientation is applied and the size bounded.
    public let height: Int
    /// RGBX, 8 bits per component, rows without padding.
    private let pixels: Data

    /// Reads any format ImageIO decodes, scaled down while decoding. Applies the EXIF orientation and flattens
    /// transparency onto white. Throws ``OnDeviceImageGenError/startImageUnreadable``.
    public init(contentsOf url: URL) throws {
        try self.init(source: CGImageSourceCreateWithURL(url as CFURL, Self.sourceOptions))
    }

    /// Like ``init(contentsOf:)`` for a picture already in memory.
    public init(data: Data) throws {
        try self.init(source: CGImageSourceCreateWithData(data as CFData, Self.sourceOptions))
    }

    private init(source: CGImageSource?) throws {
        guard let source, let picture = CGImageSourceCreateThumbnailAtIndex(
            source, CGImageSourceGetPrimaryImageIndex(source), Self.thumbnailOptions) else {
            throw OnDeviceImageGenError.startImageUnreadable
        }
        let context = try Self.canvas(width: picture.width, height: picture.height)
        let bounds = CGRect(x: 0, y: 0, width: picture.width, height: picture.height)
        // Turning a photo while scaling it leaves its last row or column partly transparent; that edge falls outside.
        let bleed: CGFloat = Self.isTurned(source) && max(picture.width, picture.height) >= Self.maximumSide ? -1 : 0
        context.draw(picture, in: bounds.insetBy(dx: bleed, dy: bleed))
        guard let buffer = context.data else { throw OnDeviceImageGenError.startImageUnreadable }
        width = picture.width
        height = picture.height
        pixels = Data(bytes: buffer, count: context.bytesPerRow * picture.height)
    }

    /// The picture as a PNG without metadata, for example to keep it with a result.
    public func pngData() throws -> Data {
        try CoreMLDiffusionEngine.pngData(of: try bitmap())
    }

    /// The centre square scaled to exactly `side` × `side`, the only size the image encoder takes.
    func prepared(side: Int) throws -> CGImage {
        let edge = min(width, height)
        let square = CGRect(x: (width - edge) / 2, y: (height - edge) / 2, width: edge, height: edge)
        guard let cropped = try bitmap().cropping(to: square) else { throw OnDeviceImageGenError.startImageUnreadable }
        let context = try Self.canvas(width: side, height: side)
        context.interpolationQuality = .high
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let scaled = context.makeImage() else { throw OnDeviceImageGenError.startImageUnreadable }
        return scaled
    }

    // MARK: Bitmaps

    /// Whether ImageIO rotates or mirrors the picture to make it upright.
    private static func isTurned(_ source: CGImageSource) -> Bool {
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        return (properties?[kCGImagePropertyOrientation] as? UInt32 ?? 1) != 1
    }

    private static var sourceOptions: CFDictionary {
        [kCGImageSourceShouldCache: false] as CFDictionary
    }

    private static var thumbnailOptions: CFDictionary {
        [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
         kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: maximumSide] as CFDictionary
    }

    private static let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue)
    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    /// A white opaque bitmap.
    private static func canvas(width: Int, height: Int) throws -> CGContext {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 4 * width, space: colorSpace,
                                      bitmapInfo: bitmapInfo.rawValue) else {
            throw OnDeviceImageGenError.startImageUnreadable
        }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context
    }

    private func bitmap() throws -> CGImage {
        guard let provider = CGDataProvider(data: pixels as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: 4 * width, space: Self.colorSpace, bitmapInfo: Self.bitmapInfo,
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw OnDeviceImageGenError.startImageUnreadable }
        return image
    }
}
