import CoreGraphics
import CoreText
import Foundation
import ImageIO

/// One short line of text drawn over a finished picture, very small, in its bottom right corner. Image models can't
/// write legible letters, so an app draws them itself and keeps the picture without the text
/// (``ImageHistoryRecord/caption``).
///
/// The corner is the same for right-to-left text: a picture has no reading direction.
public struct PictureCaption: Sendable, Equatable {
    /// Never blank and without line breaks.
    public let text: String

    /// `nil` when there is nothing to draw. Line breaks and runs of spaces become one space.
    public init?(_ typed: String?) {
        guard let typed else { return nil }
        let words = typed.split(whereSeparator: \.isWhitespace).map { word in
            String(String.UnicodeScalarView(word.unicodeScalars.filter { $0.properties.generalCategory != .control }))
        }
        let line = words.filter { !$0.isEmpty }.joined(separator: " ")
        guard !line.isEmpty else { return nil }
        text = line
    }

    /// Whether the end of the text is replaced by an ellipsis on a picture of this size, in pixels.
    public func isTruncated(width: Int, height: Int) -> Bool {
        guard width > 0, height > 0 else { return false }
        return fitted(to: CaptionLayout(width: width, height: height)).isTruncated
    }

    /// A copy of `picture` with the text, light or dark by what is behind it, with a thin outline of the opposite
    /// colour. Size and colour space are kept; pixels outside the corner don't change in an opaque picture.
    public func drawn(on picture: CGImage) throws -> CGImage {
        let layout = CaptionLayout(width: picture.width, height: picture.height)
        let context = try Self.canvas(for: picture)
        let bounds = CGRect(x: 0, y: 0, width: picture.width, height: picture.height)
        context.setBlendMode(.copy)
        context.draw(picture, in: bounds)
        context.setBlendMode(.normal)

        let fitted = fitted(to: layout)
        let extent = fitted.extent
        let origin = CGPoint(x: bounds.maxX - layout.margin - extent.width, y: layout.margin + extent.descent)
        let behind = CGRect(x: origin.x, y: layout.margin, width: extent.width, height: extent.ascent + extent.descent)
        let isDark = Self.brightness(of: picture, in: behind) > Self.brightBackground

        // A stack of combining marks can be taller than its line.
        context.clip(to: layout.corner)
        // Subpixel smoothing would leave coloured fringes in the file.
        context.setShouldSmoothFonts(false)
        context.textMatrix = .identity
        // The outline keeps every letter legible where the line crosses from a dark part to a bright one.
        context.setStrokeColor(gray: isDark ? 1 : 0, alpha: 1)
        context.setLineWidth(2 * layout.outlineWidth)
        context.setLineJoin(.round)
        context.setTextDrawingMode(.stroke)
        context.textPosition = origin
        CTLineDraw(fitted.line, context)
        context.setFillColor(gray: isDark ? 0 : 1, alpha: 1)
        context.setTextDrawingMode(.fill)
        context.textPosition = origin
        CTLineDraw(fitted.line, context)
        guard let result = context.makeImage() else { throw Self.failure }
        return result
    }

    /// The picture of an image file with the text, as an upright PNG that keeps the file's metadata, such as a credit.
    /// Decodes the whole picture, so call it off the main actor.
    public func pngData(over file: URL) throws -> Data {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let picture = Self.uprightPicture(in: source) else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: file.path])
        }
        return try CoreMLDiffusionEngine.pngData(of: try drawn(on: picture), metadata: Self.uprightMetadata(in: source))
    }

    // MARK: File

    /// Turned as its orientation says, so the corner is the one people see.
    private static func uprightPicture(in source: CGImageSource) -> CGImage? {
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let facts = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        guard (facts?[kCGImagePropertyOrientation] as? UInt32 ?? 1) != 1 else {
            return CGImageSourceCreateImageAtIndex(source, index, nil)
        }
        // Without a maximum size the thumbnail is the whole picture.
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, index, options)
    }

    private static func uprightMetadata(in source: CGImageSource) -> CGImageMetadata? {
        guard let stored = CGImageSourceCopyMetadataAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), nil),
              let metadata = CGImageMetadataCreateMutableCopy(stored) else { return nil }
        CGImageMetadataSetValueMatchingImageProperty(metadata, kCGImagePropertyTIFFDictionary,
                                                     kCGImagePropertyTIFFOrientation, 1 as CFNumber)
        // The encoder writes the real size; these are from before the turn.
        CGImageMetadataRemoveTagWithPath(metadata, nil, "exif:PixelXDimension" as CFString)
        CGImageMetadataRemoveTagWithPath(metadata, nil, "exif:PixelYDimension" as CFString)
        return metadata
    }

    // MARK: Line

    private struct FittedLine {
        let line: CTLine
        let isTruncated: Bool

        var extent: (width: CGFloat, ascent: CGFloat, descent: CGFloat) {
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            let width = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
            return (width, ascent, descent)
        }
    }

    private static let ellipsis = "…"
    /// Far more than fits on any picture; laying out a pasted book would take seconds.
    private static let longestDrawn = 400

    private func fitted(to layout: CaptionLayout) -> FittedLine {
        let shown = String(text.prefix(Self.longestDrawn))
        let mark = Self.line(Self.ellipsis, size: layout.smallestFontSize)
        guard shown == text else { return Self.cut(shown, mark: mark, layout: layout) }

        let full = Self.line(shown, size: layout.fontSize)
        let width = Self.width(of: full)
        if width <= layout.maximumWidth { return FittedLine(line: full, isTruncated: false) }
        // The system font spaces small letters wider, so the proportional size can still be a little too wide.
        let proportional = layout.fontSize * layout.maximumWidth / width
        let smaller = [proportional, layout.smallestFontSize].lazy.filter { $0 >= layout.smallestFontSize }
            .map { Self.line(shown, size: $0) }.first { Self.width(of: $0) <= layout.maximumWidth }
        return smaller.map { FittedLine(line: $0, isTruncated: false) }
            ?? Self.cut(shown, mark: mark, layout: layout)
    }

    private static func cut(_ text: String, mark: CTLine, layout: CaptionLayout) -> FittedLine {
        let whole = line(text, size: layout.smallestFontSize)
        return FittedLine(line: CTLineCreateTruncatedLine(whole, layout.maximumWidth, .end, mark) ?? mark,
                          isTruncated: true)
    }

    private static func width(of line: CTLine) -> CGFloat {
        CTLineGetTypographicBounds(line, nil, nil, nil)
    }

    /// CoreText falls back to other system fonts for the letters and emoji this one lacks.
    private static func line(_ text: String, size: CGFloat) -> CTLine {
        let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil)
            ?? CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
        let attributes = [kCTFontAttributeName: font, kCTForegroundColorFromContextAttributeName: true] as CFDictionary
        let styled = CFAttributedStringCreate(nil, text as CFString, attributes)
        return CTLineCreateWithAttributedString(styled ?? NSAttributedString(string: text))
    }

    // MARK: Colour

    /// Half of the 0 to 1 scale people see, not of the light measured.
    private static let brightBackground: CGFloat = 0.5

    /// Mean of a rectangle with its origin at the bottom left. Transparent parts count as white.
    static func brightness(of picture: CGImage, in area: CGRect) -> CGFloat {
        let bounds = CGRect(x: 0, y: 0, width: picture.width, height: picture.height)
        let pixels = area.integral.intersection(bounds)
        let flipped = CGRect(x: pixels.minX, y: bounds.maxY - pixels.maxY, width: pixels.width, height: pixels.height)
        guard !pixels.isEmpty, let part = picture.cropping(to: flipped),
              let space = CGColorSpace(name: CGColorSpace.genericGrayGamma2_2),
              let context = CGContext(data: nil, width: part.width, height: part.height, bitsPerComponent: 8,
                                      bytesPerRow: part.width, space: space,
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return 0 }
        let canvas = CGRect(x: 0, y: 0, width: part.width, height: part.height)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(canvas)
        context.draw(part, in: canvas)
        guard let data = context.data else { return 0 }
        let samples = UnsafeRawBufferPointer(start: data, count: part.width * part.height)
        return CGFloat(samples.reduce(0) { $0 + Int($1) }) / CGFloat(samples.count * 255)
    }

    // MARK: Bitmap

    private static var failure: OnDeviceImageGenError {
        .generationFailed("Could not draw the text on the picture.")
    }

    /// Same size, colour space and depth. A picture CoreGraphics can't draw into, such as an indexed one, becomes
    /// 8-bit sRGB.
    private static func canvas(for picture: CGImage) throws -> CGContext {
        let isOpaque = [.none, .noneSkipFirst, .noneSkipLast].contains(picture.alphaInfo)
        let bits = picture.bitsPerComponent > 8 ? 16 : 8
        let space = picture.colorSpace.flatMap { $0.supportsOutput ? $0 : nil }
        let isGray = space?.model == .monochrome
        let alpha: CGImageAlphaInfo = isOpaque ? (isGray ? .none : .noneSkipLast) : .premultipliedLast
        if let space, let context = CGContext(data: nil, width: picture.width, height: picture.height,
                                              bitsPerComponent: bits, bytesPerRow: 0, space: space,
                                              bitmapInfo: alpha.rawValue) { return context }
        let fallback: CGImageAlphaInfo = isOpaque ? .noneSkipLast : .premultipliedLast
        guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: sRGB, bitmapInfo: fallback.rawValue) else {
            throw failure
        }
        return context
    }
}

// MARK: - CaptionLayout

/// Sizes of the text on a picture, in pixels with the origin at the bottom left.
struct CaptionLayout {
    let fontSize: CGFloat
    /// Text too wide shrinks to this before its end is cut.
    let smallestFontSize: CGFloat
    let maximumWidth: CGFloat
    let margin: CGFloat
    let outlineWidth: CGFloat
    /// Nothing is drawn outside it.
    let corner: CGRect

    init(width: Int, height: Int) {
        let width = CGFloat(width)
        let height = CGFloat(height)
        // The width only counts in a picture more than twice as tall as wide.
        fontSize = min(height * 0.03, width * 0.06)
        smallestFontSize = fontSize * 0.85
        maximumWidth = width * 0.5
        margin = min(width, height) * 0.025
        outlineWidth = fontSize * 0.09
        corner = CGRect(x: width - maximumWidth - 2 * margin, y: 0, width: maximumWidth + 2 * margin,
                        height: margin + 2 * fontSize)
    }
}
