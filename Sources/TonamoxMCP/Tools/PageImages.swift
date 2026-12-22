import CoreGraphics
import Foundation
import ImageIO

/// Decodes images only after their header says the pixel count is within the cap.
enum ImageDecoding {
    enum Failure: Error, Equatable {
        case tooManyPixels
        case undecodable
    }

    private static var sourceOptions: CFDictionary { [kCGImageSourceShouldCache: false] as CFDictionary }
    private static var decodeOptions: CFDictionary { [kCGImageSourceShouldCacheImmediately: true] as CFDictionary }

    /// Width and height from the header, without decoding pixels.
    static func pixelSize(of data: Data) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        return pixelSize(of: source)
    }

    static func decode(_ data: Data, maxPixels: Int) throws(Failure) -> CGImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions),
              CGImageSourceGetCount(source) > 0, let size = pixelSize(of: source) else { throw .undecodable }
        guard size.width > 0, size.height > 0, size.width.multipliedReportingOverflow(by: size.height).partialValue
                <= maxPixels, size.width <= maxPixels, size.height <= maxPixels else { throw .tooManyPixels }
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, decodeOptions) else { throw .undecodable }
        return image
    }

    private static func pixelSize(of source: CGImageSource) -> (width: Int, height: Int)? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, sourceOptions) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue else { return nil }
        return (width, height)
    }
}

/// PDF pages rendered from bytes already read through the sandbox, never from a URL.
enum PDFPages {
    static let preferredScale: CGFloat = 2
    /// CoreGraphics bitmap contexts refuse larger sides.
    static let maxSide: CGFloat = 16_384

    static func open(_ data: Data) -> CGPDFDocument? {
        guard let provider = CGDataProvider(data: data as CFData),
              let document = CGPDFDocument(provider) else { return nil }
        if document.isEncrypted, !document.isUnlocked, !document.unlockWithPassword("") { return nil }
        return document
    }

    /// Pixel size for a page box at the preferred scale, shrunk so it stays within `maxPixels` and the side limit.
    static func renderSize(box: CGRect, quarterTurns: Bool, maxPixels: Int) -> (width: Int, height: Int, scale: CGFloat)? {
        let width = quarterTurns ? box.height : box.width
        let height = quarterTurns ? box.width : box.height
        guard width.isFinite, height.isFinite, width >= 1, height >= 1 else { return nil }
        let areaScale = (CGFloat(maxPixels) / (width * height)).squareRoot()
        let scale = min(preferredScale, areaScale, maxSide / max(width, height))
        let pixelWidth = max(1, Int((width * scale).rounded(.down)))
        let pixelHeight = max(1, Int((height * scale).rounded(.down)))
        return (pixelWidth, pixelHeight, scale)
    }

    /// One page (1-based `number`) as an 8-bit grey image on white.
    static func render(_ document: CGPDFDocument, page number: Int, maxPixels: Int) -> CGImage? {
        guard let page = document.page(at: number) else { return nil }
        let box = page.getBoxRect(.cropBox)
        let rotation = ((Int(page.rotationAngle) % 360) + 360) % 360
        guard let size = renderSize(box: box, quarterTurns: rotation == 90 || rotation == 270, maxPixels: maxPixels),
              let context = CGContext(data: nil, width: size.width, height: size.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height))
        context.scaleBy(x: size.scale, y: size.scale)
        // /Rotate turns the page clockwise for display.
        switch rotation {
        case 90:
            context.translateBy(x: 0, y: box.width)
            context.rotate(by: -.pi / 2)
        case 180:
            context.translateBy(x: box.width, y: box.height)
            context.rotate(by: .pi)
        case 270:
            context.translateBy(x: box.height, y: 0)
            context.rotate(by: .pi / 2)
        default:
            break
        }
        context.translateBy(x: -box.minX, y: -box.minY)
        context.drawPDFPage(page)
        return context.makeImage()
    }
}
