import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// An image ready for a chat turn: at most ``ChatImagePreparation/maxPixelSide`` on its long side, re-encoded as
/// JPEG with no metadata (no EXIF, GPS or TIFF dictionaries). Held in memory only, like the transcript.
public struct PreparedChatImage: Hashable, Sendable {
    public let jpegData: Data
    public let pixelWidth: Int
    public let pixelHeight: Int

    public var byteCount: Int { jpegData.count }
}

public enum ChatImagePreparation {
    public static let maxPixelSide = 1024
    static let jpegQuality = 0.85

    /// Decodes `data` (any format ImageIO reads), applies its orientation, scales it down and re-encodes it. Nil when
    /// `data` is not an image.
    public static func prepare(imageData data: Data) -> PreparedChatImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0 else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSide,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return prepare(cgImage: image)
    }

    /// Scales `image` down when needed and encodes it as JPEG without metadata.
    public static func prepare(cgImage image: CGImage) -> PreparedChatImage? {
        guard let scaled = scaledDown(image), let data = jpegWithoutMetadata(scaled) else { return nil }
        return PreparedChatImage(jpegData: data, pixelWidth: scaled.width, pixelHeight: scaled.height)
    }

    /// The size that fits `maxSide` on the long side, keeping the aspect ratio; never larger than the original.
    public static func fittedSize(width: Int, height: Int, maxSide: Int = maxPixelSide) -> (width: Int, height: Int) {
        let longSide = max(width, height)
        guard longSide > maxSide, longSide > 0 else { return (width, height) }
        let scale = Double(maxSide) / Double(longSide)
        return (max(1, Int((Double(width) * scale).rounded())), max(1, Int((Double(height) * scale).rounded())))
    }

    static func scaledDown(_ image: CGImage) -> CGImage? {
        let size = fittedSize(width: image.width, height: image.height)
        // Redrawn even at the same size: the new bitmap carries nothing of the source but its pixels.
        guard let context = CGContext(
            data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        return context.makeImage()
    }

    /// Only the compression quality goes in as a property, so the file holds no EXIF, GPS or TIFF dictionary.
    static func jpegWithoutMetadata(_ image: CGImage) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        let properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: jpegQuality]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}

/// The selected engine as far as image input goes.
public enum ChatImageEngine: Hashable, Sendable {
    /// Weights on disk. `acceptsImages` is the SDK's `ModelCapabilities.vision` (MLX vision and document models).
    case localModel(acceptsImages: Bool, isGGUF: Bool)
    /// `acceptsImages`: the system model reports vision on this OS.
    case appleIntelligence(acceptsImages: Bool)
    case remotePreset(ProviderPresetID)
    case compatibleServer
    /// DEBUG echo engine.
    case echo
}

/// Whether the selected engine can take an image, with the Spanish reason when it cannot.
public enum ChatImageSupport {
    /// Presets whose default and suggested models all take images through the request encoding the SDK has.
    /// The others route to models that may not (DeepSeek, MiniMax) or to any model (OpenRouter, OrcaRouter).
    public static func acceptsImages(_ preset: ProviderPresetID) -> Bool {
        switch preset {
        case .anthropic, .openAI, .gemini: true
        case .xAI, .mistral, .deepSeek, .miniMax, .openRouter, .orcaRouter: false
        }
    }

    /// Nil when `engine` accepts an image; nil engine is «no model chosen».
    public static func refusal(for engine: ChatImageEngine?) -> String? {
        guard let engine else { return ChatImageText.noModel }
        switch engine {
        case .localModel(_, true):
            return ChatImageText.ggufTextOnly
        case .localModel(true, false):
            return nil
        case .localModel(false, false):
            return ChatImageText.localTextOnly
        case .appleIntelligence(let accepts):
            return accepts ? nil : ChatImageText.appleTextOnly
        case .remotePreset(let preset):
            return acceptsImages(preset) ? nil : ChatImageText.presetUnknown(ProviderPreset.preset(preset).displayName)
        case .compatibleServer:
            return ChatImageText.serverUnknown
        case .echo:
            return ChatImageText.echoTextOnly
        }
    }

    public static func accepts(_ engine: ChatImageEngine?) -> Bool { refusal(for: engine) == nil }
}

/// Spanish copy of the chat's image attachment.
public enum ChatImageText {
    public static let photosTitle = "Fotos"
    public static let photosDetail = "Elige una imagen de tu fototeca. Se reduce a 1024 px y se le quitan los "
        + "metadatos (ubicación incluida) antes de usarla."
    public static let photosSymbol = "photo.on.rectangle"
    public static let cameraTitle = "Cámara"
    public static let cameraDetail = "Haz una foto para este mensaje. No se guarda en tu fototeca."
    public static let cameraSymbol = "camera"
    public static let cameraUnavailable = "Este dispositivo no tiene cámara disponible."
    public static let onePerTurn = "Una imagen por mensaje: la nueva sustituye a la anterior."
    public static let removeImage = "Quitar imagen"
    public static let attachedImage = "Imagen adjunta"
    public static let unreadable = "No se pudo leer la imagen; no se adjuntó nada."
    public static let removeSymbol = "xmark.circle.fill"
    /// The image the user sent still goes with the turn when it carries no text.
    public static let defaultQuestion = "Describe la imagen."

    public static let noModel = "Elige un modelo para adjuntar imágenes."
    public static let ggufTextOnly = "Los modelos GGUF solo leen texto en esta app: no reciben imágenes."
    public static let localTextOnly = "Este modelo solo lee texto. Para adjuntar imágenes elige un modelo de visión "
        + "en formato MLX."
    public static let appleTextOnly = "Apple Intelligence no recibe imágenes en este sistema."
    public static let serverUnknown = "Tonamox no envía imágenes al servidor compatible: no sabe si su modelo las "
        + "acepta."
    public static let echoTextOnly = "El motor de prueba no recibe imágenes."

    public static func presetUnknown(_ provider: String) -> String {
        "Tonamox no envía imágenes a \(provider): no sabe si sus modelos las aceptan."
    }

    /// The consent sheet's line for a turn with an image.
    public static func consentLine(bytes: Int, width: Int, height: Int) -> String {
        "Este mensaje incluye una imagen (JPEG de \(width)×\(height) px, "
            + ModelPickerText.sizeText(Int64(bytes))
            + ", sin metadatos). Puede mostrar datos personales: revisa qué se ve antes de enviarla."
    }

    /// VoiceOver label of the thumbnail in a bubble or above the field.
    public static func thumbnailLabel(width: Int, height: Int) -> String {
        "\(attachedImage), \(width) por \(height) píxeles"
    }
}
