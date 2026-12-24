import CoreGraphics
import CoreML
import ImageIO
import UniformTypeIdentifiers
import XCTest
#if canImport(StableDiffusion)
import StableDiffusion
#endif
@testable import TonamoxImageGen

/// Pictures drawn in the test, encoded the way a photo library would hand them over.
enum StartImageFixtures {
    static func png(width: Int, height: Int, draw: (CGContext) -> Void) throws -> Data {
        try encoded(try picture(width: width, height: height, draw: draw), as: .png)
    }

    static func picture(width: Int, height: Int, draw: (CGContext) -> Void) throws -> CGImage {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: space,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        draw(context)
        return try XCTUnwrap(context.makeImage())
    }

    static func encoded(_ picture: CGImage, as type: UTType, properties: [CFString: Any] = [:]) throws -> Data {
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, picture, properties as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }
}

final class DiffusionStartImageTests: XCTestCase {
    private typealias Fixtures = StartImageFixtures

    /// Red, green, blue at (`x`, `y`) from the top left.
    private func color(of picture: CGImage, x: Int, y: Int) throws -> [Int] {
        let data = try XCTUnwrap(picture.dataProvider?.data as Data?)
        let start = y * picture.bytesPerRow + x * picture.bitsPerPixel / 8
        return data[start..<(start + 3)].map(Int.init)
    }

    private func assertColor(_ found: [Int], _ expected: [Int], tolerance: Int = 12, line: UInt = #line) {
        let isClose = zip(found, expected).allSatisfy { abs($0 - $1) <= tolerance }
        XCTAssertTrue(isClose, "\(found) is not \(expected)", line: line)
    }

    /// Left third red, middle green, right blue.
    private func stripes(width: Int, height: Int) throws -> CGImage {
        try Fixtures.picture(width: width, height: height) { context in
            let left = CGRect(x: 0, y: 0, width: width / 3, height: height)
            for color in [(1.0, 0.0, 0.0), (0, 1, 0), (0, 0, 1)] {
                context.setFillColor(red: color.0, green: color.1, blue: color.2, alpha: 1)
                context.fill(left)
                context.translateBy(x: left.width, y: 0)
            }
        }
    }

    // MARK: Reading

    func testExifOrientationIsApplied() throws {
        // Orientation 6: the camera was turned, so the stored left edge is the top of the picture.
        let photo = try Fixtures.encoded(try stripes(width: 90, height: 30), as: .jpeg,
                                         properties: [kCGImagePropertyOrientation: 6,
                                                      kCGImageDestinationLossyCompressionQuality: 1])

        let image = try DiffusionStartImage(data: photo)

        XCTAssertEqual([image.width, image.height], [30, 90])
        let upright = try decoded(try image.pngData())
        try assertColor(color(of: upright, x: 15, y: 10), [255, 0, 0], tolerance: 40)
        try assertColor(color(of: upright, x: 15, y: 80), [0, 0, 255], tolerance: 40)
    }

    func testAnOrientedPhotoScaledToAFractionKeepsItsColourAtEveryEdge() throws {
        for (width, height) in [(1919, 1079), (3000, 2001), (1170, 2532)] {
            let picture = try solidRed(width: width, height: height)
            for orientation in 1...8 {
                let image = try oriented(picture, orientation, as: .jpeg)
                let label = "\(width)×\(height), orientation \(orientation)"
                try assertEdgesMatchTheCentre(of: try decoded(try image.pngData()), label)
                try assertEdgesMatchTheCentre(of: try image.prepared(side: 512), label)
            }
        }
    }

    func testATurnedHEICPhotoKeepsItsColourAtEveryEdge() throws {
        let image = try oriented(try solidRed(width: 1919, height: 1079), 6, as: .heic)

        XCTAssertEqual([image.width, image.height], [864, 1536])
        try assertEdgesMatchTheCentre(of: try decoded(try image.pngData()), "HEIC")
        try assertEdgesMatchTheCentre(of: try image.prepared(side: 512), "HEIC")
    }

    private func solidRed(width: Int, height: Int) throws -> CGImage {
        try Fixtures.picture(width: width, height: height) { context in
            context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    private func oriented(_ picture: CGImage, _ orientation: Int, as type: UTType) throws -> DiffusionStartImage {
        try DiffusionStartImage(data: try Fixtures.encoded(picture, as: type, properties: [
            kCGImagePropertyOrientation: orientation, kCGImageDestinationLossyCompressionQuality: 1
        ]))
    }

    private func assertEdgesMatchTheCentre(of picture: CGImage, _ label: String) throws {
        let (right, bottom) = (picture.width - 1, picture.height - 1)
        let centre = try color(of: picture, x: right / 2, y: bottom / 2)
        let edges = [(0, bottom / 2), (right, bottom / 2), (right / 2, 0), (right / 2, bottom),
                     (0, 0), (right, 0), (0, bottom), (right, bottom)]
        for (x, y) in edges {
            let found = try color(of: picture, x: x, y: y)
            XCTAssertTrue(zip(found, centre).allSatisfy { abs($0 - $1) <= 3 },
                          "\(found) at \(x), \(y) is not \(centre): \(label)")
        }
    }

    func testTransparencyBecomesWhite() throws {
        let data = try Fixtures.png(width: 20, height: 20) { context in
            context.setFillColor(red: 1, green: 0, blue: 0, alpha: 0.5)
            context.fill(CGRect(x: 0, y: 0, width: 10, height: 20))
        }

        let square = try DiffusionStartImage(data: data).prepared(side: 20)

        try assertColor(color(of: square, x: 15, y: 10), [255, 255, 255], tolerance: 1)
        try assertColor(color(of: square, x: 4, y: 10), [255, 128, 128], tolerance: 4)
    }

    func testTheLongestSideIsBoundedAndASmallPictureIsNotEnlarged() throws {
        let large = try DiffusionStartImage(data: Fixtures.encoded(try stripes(width: 3000, height: 1500), as: .jpeg))
        let small = try DiffusionStartImage(data: Fixtures.encoded(try stripes(width: 60, height: 30), as: .png))

        XCTAssertEqual([large.width, large.height], [1536, 768])
        XCTAssertEqual([small.width, small.height], [60, 30])
    }

    func testThePNGHasNoMetadataAndReadsBackEqual() throws {
        let gps = [kCGImagePropertyGPSLatitude: 40.4, kCGImagePropertyGPSLatitudeRef: "N"] as [CFString: Any]
        let photo = try Fixtures.encoded(try stripes(width: 60, height: 30), as: .jpeg,
                                         properties: [kCGImagePropertyGPSDictionary: gps])
        XCTAssertNotNil(try properties(of: photo)[kCGImagePropertyGPSDictionary], "the fixture carries a position")

        let image = try DiffusionStartImage(data: photo)
        let png = try image.pngData()

        XCTAssertNil(try properties(of: png)[kCGImagePropertyGPSDictionary])
        XCTAssertEqual(try DiffusionStartImage(data: png), image)
    }

    func testAFileReadsLikeItsBytesAndABadOneIsUnreadable() throws {
        let directory = try DiffusionFixtures.temporaryDirectory("Start Image")
        defer { try? FileManager.default.removeItem(at: directory) }
        let data = try Fixtures.encoded(try stripes(width: 60, height: 30), as: .png)
        let file = directory.appending(path: "a photo.png")
        try data.write(to: file)
        XCTAssertEqual(try DiffusionStartImage(contentsOf: file), try DiffusionStartImage(data: data))

        for bad in [Data(), Data("not a picture".utf8), data.prefix(20)] {
            XCTAssertThrowsError(try read(bad)) {
                XCTAssertEqual($0 as? OnDeviceImageGenError, .startImageUnreadable)
            }
        }
        XCTAssertThrowsError(try DiffusionStartImage(contentsOf: directory.appending(path: "absent.png"))) {
            XCTAssertEqual($0 as? OnDeviceImageGenError, .startImageUnreadable)
        }
    }

    private func read(_ data: Data) throws -> DiffusionStartImage {
        try DiffusionStartImage(data: data)
    }

    // MARK: Preparing

    func testPreparingCropsTheCentreToTheExactSide() throws {
        let wide = try DiffusionStartImage(data: Fixtures.encoded(try stripes(width: 90, height: 30), as: .png))

        let square = try wide.prepared(side: 512)

        XCTAssertEqual([square.width, square.height], [512, 512])
        for (x, y) in [(0, 0), (511, 511), (256, 256)] {
            try assertColor(color(of: square, x: x, y: y), [0, 255, 0], tolerance: 1)
        }
    }

    func testOddAndExtremeShapesStillGiveTheExactSide() throws {
        for (width, height) in [(1, 1), (7, 3), (3, 1000), (1535, 1021)] {
            let image = try DiffusionFixtures.startImage(width: width, height: height)
            let square = try image.prepared(side: 512)
            XCTAssertEqual([square.width, square.height], [512, 512], "\(width)×\(height)")
            try assertColor(color(of: square, x: 511, y: 0), [51, 102, 153], tolerance: 2)
        }
    }

    #if canImport(StableDiffusion)
    func testThePipelinesOwnConversionReadsTheRightShapeAndColours() throws {
        let square = try DiffusionFixtures.startImage().prepared(side: 64)

        let input = try square.planarRGBShapedArray(minValue: -1, maxValue: 1)

        XCTAssertEqual(input.shape, [1, 3, 64, 64])
        let expected: [Float] = [51, 102, 153].map { $0 / 127.5 - 1 }
        for (channel, value) in expected.enumerated() {
            XCTAssertEqual(input[scalarAt: 0, channel, 30, 30], value, accuracy: 0.02, "channel \(channel)")
        }
    }
    #endif

    private func decoded(_ data: Data) throws -> CGImage {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    private func properties(of data: Data) throws -> [CFString: Any] {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        return try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }
}
