import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import TerminalBridgeKit

@Suite struct ChatImagePreparationTests {
    private func image(width: Int, height: Int) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try #require(context.makeImage())
    }

    /// A JPEG carrying GPS, EXIF and TIFF dictionaries, as a phone photo does.
    private func jpegWithMetadata(width: Int, height: Int, orientation: Int = 1) throws -> Data {
        let output = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil))
        let properties: [CFString: Any] = [
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 39.47, kCGImagePropertyGPSLatitudeRef: "N",
                                            kCGImagePropertyGPSLongitude: 0.38, kCGImagePropertyGPSLongitudeRef: "W"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:11:30 10:00:00"],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "Prueba"],
        ]
        CGImageDestinationAddImage(destination, try image(width: width, height: height), properties as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    private func properties(of data: Data) throws -> [CFString: Any] {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }

    @Test func fixtureReallyCarriesMetadata() throws {
        let original = try properties(of: jpegWithMetadata(width: 40, height: 30))
        #expect(original[kCGImagePropertyGPSDictionary] != nil)
        #expect(original[kCGImagePropertyExifDictionary] != nil)
    }

    @Test func preparedImagesLoseGPSExifAndTIFF() throws {
        let prepared = try #require(ChatImagePreparation.prepare(imageData: jpegWithMetadata(width: 400, height: 300)))
        let stripped = try properties(of: prepared.jpegData)
        #expect(stripped[kCGImagePropertyGPSDictionary] == nil)
        #expect(stripped[kCGImagePropertyTIFFDictionary] == nil)
        let exif = stripped[kCGImagePropertyExifDictionary] as? [CFString: Any]
        #expect(exif?[kCGImagePropertyExifDateTimeOriginal] == nil)
        #expect((stripped[kCGImagePropertyOrientation] as? Int ?? 1) == 1)
        let type = CGImageSourceGetType(try #require(CGImageSourceCreateWithData(prepared.jpegData as CFData, nil)))
        #expect(type as String? == UTType.jpeg.identifier)
    }

    @Test func largeImagesShrinkToTheLongSideLimit() throws {
        let prepared = try #require(ChatImagePreparation.prepare(imageData: jpegWithMetadata(width: 3000, height: 2000)))
        #expect(prepared.pixelWidth == 1024 && prepared.pixelHeight == 683)
        let tall = try #require(ChatImagePreparation.prepare(cgImage: image(width: 1200, height: 4000)))
        #expect(tall.pixelHeight == 1024 && tall.pixelWidth == 307)
    }

    @Test func orientationIsAppliedBeforeTheMetadataGoes() throws {
        // Orientation 6: the stored 400×300 pixels are shown rotated, as 300×400.
        let prepared = try #require(
            ChatImagePreparation.prepare(imageData: jpegWithMetadata(width: 400, height: 300, orientation: 6)))
        #expect(prepared.pixelWidth == 300 && prepared.pixelHeight == 400)
    }

    @Test func smallImagesKeepTheirSize() throws {
        let prepared = try #require(ChatImagePreparation.prepare(cgImage: image(width: 800, height: 600)))
        #expect(prepared.pixelWidth == 800 && prepared.pixelHeight == 600)
        #expect(prepared.byteCount == prepared.jpegData.count && prepared.byteCount > 0)
    }

    @Test func fittedSizeKeepsTheAspectRatio() {
        #expect(ChatImagePreparation.fittedSize(width: 2048, height: 1024) == (1024, 512))
        #expect(ChatImagePreparation.fittedSize(width: 1024, height: 1024) == (1024, 1024))
        #expect(ChatImagePreparation.fittedSize(width: 10, height: 5000) == (2, 1024))
        #expect(ChatImagePreparation.fittedSize(width: 0, height: 0) == (0, 0))
    }

    @Test func dataThatIsNotAnImageIsRefused() {
        #expect(ChatImagePreparation.prepare(imageData: Data("hola".utf8)) == nil)
        #expect(ChatImagePreparation.prepare(imageData: Data()) == nil)
    }
}

@Suite struct ChatImageSupportTests {
    @Test(arguments: [
        (ChatImageEngine.localModel(acceptsImages: true, isGGUF: false), nil),
        (.localModel(acceptsImages: false, isGGUF: true), ChatImageText.ggufTextOnly),
        (.localModel(acceptsImages: true, isGGUF: true), ChatImageText.ggufTextOnly),
        (.localModel(acceptsImages: false, isGGUF: false), ChatImageText.localTextOnly),
        (.appleIntelligence(acceptsImages: true), nil),
        (.appleIntelligence(acceptsImages: false), ChatImageText.appleTextOnly),
        (.remotePreset(.anthropic), nil),
        (.remotePreset(.openAI), nil),
        (.remotePreset(.gemini), nil),
        (.remotePreset(.deepSeek), "Tonamox no envía imágenes a DeepSeek: no sabe si sus modelos las aceptan."),
        (.remotePreset(.openRouter), "Tonamox no envía imágenes a OpenRouter: no sabe si sus modelos las aceptan."),
        (.remotePreset(.venice), "Tonamox no envía imágenes a Venice AI: no sabe si sus modelos las aceptan."),
        (.compatibleServer, ChatImageText.serverUnknown),
        (.echo, ChatImageText.echoTextOnly),
    ] as [(ChatImageEngine, String?)])
    func refusalPerEngine(engine: ChatImageEngine, reason: String?) {
        #expect(ChatImageSupport.refusal(for: engine) == reason)
        #expect(ChatImageSupport.accepts(engine) == (reason == nil))
    }

    @Test func noModelIsRefused() {
        #expect(ChatImageSupport.refusal(for: nil) == ChatImageText.noModel)
    }

    @Test func onlyThreePresetsTakeImages() {
        let accepting = ProviderPresetID.allCases.filter(ChatImageSupport.acceptsImages)
        #expect(accepting == [.anthropic, .openAI, .gemini])
    }

    @Test func consentSaysAnImageIsSent() throws {
        let prepared = PreparedChatImage(jpegData: Data(count: 84_000), pixelWidth: 1024, pixelHeight: 768)
        let lines = RemoteTurnDisclosure.lines(pastedOutputBytes: nil, isCloud: true, image: prepared)
        let line = try #require(lines.first { $0.contains("imagen") })
        #expect(line == "Este mensaje incluye una imagen (JPEG de 1024×768 px, 84 KB, sin metadatos). Puede mostrar "
            + "datos personales: revisa qué se ve antes de enviarla.")
        #expect(lines.firstIndex(of: line) == 2)
        #expect(!RemoteTurnDisclosure.lines(pastedOutputBytes: nil, isCloud: true).contains { $0.contains("imagen") })
    }
}
