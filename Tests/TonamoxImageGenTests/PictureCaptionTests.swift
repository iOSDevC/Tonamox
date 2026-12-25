import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import TonamoxImageGen

final class PictureCaptionTests: XCTestCase {
    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let long = "A sentence that goes on for much longer than half the width of any picture can hold"

    // MARK: Helpers

    /// A picture of one grey, or with `stripes` a different one in each column. `corner` is painted over it.
    private func picture(width: Int = 512, height: Int = 512, gray: CGFloat = 0.5, stripes: Bool = false,
                         corner: CGRect = .zero, cornerGray: CGFloat = 0, space: CGColorSpace = sRGB, bits: Int = 8,
                         alpha: CGImageAlphaInfo = .noneSkipLast) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: bits,
                                              bytesPerRow: 0, space: space, bitmapInfo: alpha.rawValue))
        context.setFillColor(gray: gray, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for column in 0..<(stripes ? width : 0) {
            fillStripe(column, height: height, in: context)
        }
        context.setFillColor(gray: cornerGray, alpha: 1)
        context.fill(corner)
        return try XCTUnwrap(context.makeImage())
    }

    private func fillStripe(_ column: Int, height: Int, in context: CGContext) {
        context.setFillColor(gray: CGFloat(column % 256) / 255, alpha: 1)
        context.fill(CGRect(x: column, y: 0, width: 1, height: height))
    }

    private func caption(_ text: String) throws -> PictureCaption {
        try XCTUnwrap(PictureCaption(text))
    }

    /// RGBX rows from the top, with the colours untouched.
    private func pixels(_ image: CGImage) throws -> [UInt32] {
        var pixels = [UInt32](repeating: 0, count: image.width * image.height)
        let space = try XCTUnwrap(image.colorSpace)
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: 4 * image.width, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return pixels
    }

    /// The box around every changed pixel, with its origin at the bottom left; `nil` when nothing changed.
    private func changedArea(_ before: CGImage, _ after: CGImage) throws -> CGRect? {
        let old = try pixels(before)
        let new = try pixels(after)
        let area = old.indices.lazy.filter { old[$0] != new[$0] }.map {
            CGRect(x: $0 % before.width, y: before.height - 1 - $0 / before.width, width: 1, height: 1)
        }.reduce(CGRect.null) { $0.union($1) }
        return area.isNull ? nil : area
    }

    /// The red in the middle of a solid block: inside the letter, away from its outline.
    private func letterColour(on before: CGImage) throws -> UInt32 {
        let after = try caption("███").drawn(on: before)
        let area = try XCTUnwrap(changedArea(before, after))
        let row = before.height - 1 - Int(area.midY)
        return try pixels(after)[row * before.width + Int(area.midX)] & 0xFF
    }

    /// `area` as fractions of the picture's sides.
    private func share(of area: CGRect, width: Int, height: Int) -> CGRect {
        area.applying(CGAffineTransform(scaleX: 1 / CGFloat(width), y: 1 / CGFloat(height)))
    }

    // MARK: Text

    func testBlankTextIsNoCaption() {
        XCTAssertNil(PictureCaption(nil))
        XCTAssertNil(PictureCaption(""))
        XCTAssertNil(PictureCaption(" \n\t "))
        XCTAssertNil(PictureCaption("\u{0}\u{7}"))
    }

    func testTextBecomesOneLine() throws {
        XCTAssertEqual(try caption("  Hola\r\n  qué\ttal\u{2028}\u{0}hoy ").text, "Hola qué tal hoy")
        XCTAssertEqual(try caption("👩‍👩‍👧 서울").text, "👩‍👩‍👧 서울")
    }

    // MARK: Place and size

    func testOnlyTheBottomRightCornerChanges() throws {
        let stacked = "Z" + String(repeating: "\u{030D}\u{0323}", count: 40)
        for (width, height) in [(512, 512), (512, 768), (1024, 576), (256, 2048)] {
            let before = try picture(width: width, height: height, stripes: true)
            for text in ["Madrid", Self.long, stacked, "مرحبا بالعالم"] {
                let area = try XCTUnwrap(changedArea(before, try caption(text).drawn(on: before)))
                let share = self.share(of: area, width: width, height: height)
                XCTAssertGreaterThanOrEqual(share.minX, 0.44, "\(text) \(width)x\(height)")
                XCTAssertLessThanOrEqual(share.maxY, 0.09, "\(text) \(width)x\(height)")
            }
        }
    }

    func testTheTextIsVerySmallAndNextToTheEdge() throws {
        let before = try picture()
        let area = try XCTUnwrap(changedArea(before, try caption("HHH").drawn(on: before)))
        XCTAssertGreaterThan(area.height, 9)
        XCTAssertLessThan(area.height, 18)
        XCTAssertLessThan(before.width - Int(area.maxX), 16)
        XCTAssertLessThan(area.minY, 20)
    }

    func testTheFontIsThreePercentOfTheHeightAndShrinksToAboutTwoAndAHalf() {
        let layout = CaptionLayout(width: 512, height: 512)
        XCTAssertEqual(layout.fontSize / 512, 0.03, accuracy: 0.0001)
        XCTAssertEqual(layout.smallestFontSize / 512, 0.0255, accuracy: 0.0001)
    }

    func testATinyPictureDoesNotFail() throws {
        for side in [1, 8] {
            let result = try caption("Madrid").drawn(on: picture(width: side, height: side))
            XCTAssertEqual([result.width, result.height], [side, side])
        }
    }

    // MARK: Truncation

    func testOnlyATextThatDoesNotFitIsTruncated() throws {
        XCTAssertFalse(try caption("Madrid, 2026").isTruncated(width: 512, height: 512))
        XCTAssertTrue(try caption(Self.long).isTruncated(width: 512, height: 512))
        XCTAssertTrue(try caption(String(repeating: "a", count: 200_000)).isTruncated(width: 512, height: 512))
        XCTAssertFalse(try caption(Self.long).isTruncated(width: 0, height: 0))
    }

    func testALineSlightlyTooWideShrinksInsteadOfLosingItsEnd() throws {
        let layout = CaptionLayout(width: 512, height: 512)
        let before = try picture()
        let widths = try (1...40).map { count -> (isTruncated: Bool, width: CGFloat) in
            let shown = try caption(String(repeating: "n", count: count))
            let area = try XCTUnwrap(changedArea(before, try shown.drawn(on: before)))
            return (shown.isTruncated(width: 512, height: 512), area.width)
        }
        let longestWhole = try XCTUnwrap(widths.lastIndex { !$0.isTruncated }) + 1
        // At the full size this many letters would not fit.
        let perLetter = (widths[9].width - widths[4].width) / 5
        XCTAssertGreaterThan(perLetter * CGFloat(longestWhole), layout.maximumWidth)
        XCTAssertFalse(widths.prefix(longestWhole).contains(where: \.isTruncated))
        XCTAssertTrue(widths.allSatisfy { $0.width <= layout.maximumWidth + 2 * layout.outlineWidth + 2 })
    }

    func testTheEndThatDoesNotFitIsNotDrawn() throws {
        let before = try picture()
        let one = try caption(Self.long).drawn(on: before)
        let other = try caption(Self.long + " and more words at the end").drawn(on: before)
        XCTAssertNil(try changedArea(one, other))
    }

    // MARK: Colour

    func testTheTextIsLightOnDarkAndDarkOnLight() throws {
        XCTAssertGreaterThan(try letterColour(on: picture(gray: 0.1)), 250)
        XCTAssertLessThan(try letterColour(on: picture(gray: 0.9)), 5)
    }

    func testOnlyTheCornerDecidesTheColour() throws {
        XCTAssertGreaterThan(try letterColour(on: picture(gray: 1, corner: CGRect(x: 200, y: 0, width: 312, height: 60),
                                                          cornerGray: 0)), 250)
    }

    func testLettersContrastOnBothSidesOfAnEdge() throws {
        // The text goes from about 330 to 499: the mean is dark with the first edge and bright with the second.
        for edge in [460, 400] {
            let band = CGRect(x: edge, y: 0, width: 512 - edge, height: 512)
            let before = try picture(gray: 0.05, corner: band, cornerGray: 0.95)
            let after = try caption("Málaga, verano de 2026").drawn(on: before)
            let area = try XCTUnwrap(changedArea(before, after))
            XCTAssertLessThan(area.minX, CGFloat(edge) - 24)
            let rows = CGRect(x: 0, y: 512 - area.maxY, width: 512, height: area.height)
            // About two letters each.
            for left in stride(from: Int(area.minX) + 2, to: Int(area.maxX) - 16, by: 16) {
                let letters = rows.intersection(CGRect(x: left, y: 0, width: 16, height: 512))
                let reds = try pixels(XCTUnwrap(after.cropping(to: letters))).map { $0 & 0xFF }
                XCTAssertGreaterThan(reds.max() ?? 0, 200, "\(edge) \(left)")
                XCTAssertLessThan(reds.min() ?? 255, 55, "\(edge) \(left)")
            }
        }
    }

    func testBrightnessReadsTheRectangleFromTheBottom() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: Self.sRGB, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 20, y: 0, width: 20, height: 10))
        let image = try XCTUnwrap(context.makeImage())
        XCTAssertEqual(PictureCaption.brightness(of: image, in: CGRect(x: 20, y: 0, width: 20, height: 10)), 1,
                       accuracy: 0.01)
        XCTAssertEqual(PictureCaption.brightness(of: image, in: CGRect(x: 20, y: 30, width: 20, height: 10)), 0,
                       accuracy: 0.01)
        XCTAssertEqual(PictureCaption.brightness(of: image, in: CGRect(x: 20, y: 5, width: 20, height: 10)), 0.5,
                       accuracy: 0.02)
    }

    // MARK: Picture

    func testSizeAndColourSpaceAreKept() throws {
        let displayP3 = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let gray = try XCTUnwrap(CGColorSpace(name: CGColorSpace.genericGrayGamma2_2))
        for before in [try picture(width: 640, height: 384), try picture(space: displayP3),
                       try picture(space: displayP3, bits: 16), try picture(space: gray, alpha: .none),
                       try picture(alpha: .premultipliedLast)] {
            let after = try caption("Madrid").drawn(on: before)
            XCTAssertEqual([after.width, after.height], [before.width, before.height])
            XCTAssertEqual(after.colorSpace, before.colorSpace)
            XCTAssertEqual(after.bitsPerComponent, before.bitsPerComponent)
        }
    }

    func testAnIndexedPictureBecomesRGB() throws {
        let palette = try XCTUnwrap(CGColorSpace(indexedBaseSpace: Self.sRGB, last: 1, colorTable: [0, 0, 0, 9, 9, 9]))
        let provider = try XCTUnwrap(CGDataProvider(data: Data(count: 512 * 512) as CFData))
        let before = try XCTUnwrap(CGImage(
            width: 512, height: 512, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: 512, space: palette,
            bitmapInfo: [], provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let after = try caption("Madrid").drawn(on: before)
        XCTAssertEqual(after.width, 512)
        XCTAssertEqual(after.colorSpace?.model, .rgb)
    }

    func testAFileGivesAPNGWithTheTextAndStaysAsItWas() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "caption \(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        let before = try picture(stripes: true)
        try CoreMLDiffusionEngine.pngData(of: before).write(to: file)
        let stored = try Data(contentsOf: file)

        let source = try XCTUnwrap(CGImageSourceCreateWithData(caption("Madrid").pngData(over: file) as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, UTType.png.identifier)
        let after = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertNotNil(try changedArea(before, after))
        XCTAssertEqual(try Data(contentsOf: file), stored)
        XCTAssertThrowsError(try caption("Madrid").pngData(over: file.appendingPathExtension("missing")))
    }

    // MARK: File facts

    /// Two thirds black from the left, white at the right, with the facts a camera or Apple's sheet can write.
    private func turnedFile(orientation: Int) throws -> URL {
        let file = FileManager.default.temporaryDirectory.appending(path: "turned \(UUID().uuidString).png")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(
            file as CFURL, UTType.png.identifier as CFString, 1, nil))
        let facts = [
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFOrientation: orientation],
            kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCCredit: "Apple Image Playground"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "Made on this iPhone"]
        ] as [CFString: Any]
        let white = CGRect(x: 400, y: 0, width: 200, height: 300)
        CGImageDestinationAddImage(destination, try picture(width: 600, height: 300, gray: 0, corner: white,
                                                            cornerGray: 1), facts as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return file
    }

    private func facts(of source: CGImageSource) throws -> [CFString: Any] {
        try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }

    func testAFileKeepsItsCreditAndCommentWithTheText() throws {
        for orientation in [1, 6] {
            let file = try turnedFile(orientation: orientation)
            defer { try? FileManager.default.removeItem(at: file) }
            let png = try caption("Madrid").pngData(over: file)
            let facts = try facts(of: XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil)))
            let credits = facts[kCGImagePropertyIPTCDictionary] as? [CFString: Any]
            let camera = facts[kCGImagePropertyExifDictionary] as? [CFString: Any]
            XCTAssertEqual(credits?[kCGImagePropertyIPTCCredit] as? String, "Apple Image Playground")
            XCTAssertEqual(camera?[kCGImagePropertyExifUserComment] as? String, "Made on this iPhone")
        }
    }

    func testATurnedFileGetsTheTextInTheCornerPeopleSee() throws {
        let file = try turnedFile(orientation: 6)
        defer { try? FileManager.default.removeItem(at: file) }
        let png = try caption("███").pngData(over: file)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        let facts = try facts(of: source)
        XCTAssertEqual(facts[kCGImagePropertyOrientation] as? Int ?? 1, 1)
        let tiff = facts[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        XCTAssertEqual(tiff?[kCGImagePropertyTIFFOrientation] as? Int ?? 1, 1)

        // Turned a quarter clockwise, the white right third is the bottom third.
        let after = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual([after.width, after.height], [300, 600])
        let shown = try pixels(after)
        XCTAssertLessThan(shown[100 * 300 + 150] & 0xFF, 5)
        XCTAssertGreaterThan(shown[500 * 300 + 20] & 0xFF, 250)
        let dark = shown.indices.filter { $0 / 300 > 420 && shown[$0] & 0xFF < 50 }
        XCTAssertFalse(dark.isEmpty)
        XCTAssertTrue(dark.allSatisfy { $0 % 300 >= 132 && $0 / 300 >= 546 })
    }
}
