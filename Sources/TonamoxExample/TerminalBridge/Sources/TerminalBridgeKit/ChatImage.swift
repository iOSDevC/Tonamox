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
    /// The others route to models that may not (DeepSeek, MiniMax, Venice AI; Bedrock's Ergo is text only)
    /// or to any model (OpenRouter, OrcaRouter).
    public static func acceptsImages(_ preset: ProviderPresetID) -> Bool {
        switch preset {
        case .anthropic, .openAI, .gemini: true
        case .xAI, .mistral, .deepSeek, .miniMax, .openRouter, .orcaRouter, .silkCompute, .zAI, .morse, .venice,
             .bedrock: false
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
    public static var photosTitle: String { AppLanguage.current.pick(es: "Fotos", en: "Photos") }
    public static var photosDetail: String {
        AppLanguage.current.pick(
            es: "Elige una imagen de tu fototeca. Se reduce a 1024 px y se le quitan los metadatos (ubicación "
                + "incluida) antes de usarla.",
            en: "Choose an image from your photo library. It is scaled down to 1024 px and its metadata (location "
                + "included) is removed before it is used.")
    }
    public static let photosSymbol = "photo.on.rectangle"
    public static var cameraTitle: String { AppLanguage.current.pick(es: "Cámara", en: "Camera") }
    public static var cameraDetail: String {
        AppLanguage.current.pick(es: "Haz una foto para este mensaje. No se guarda en tu fototeca.",
                                 en: "Take a photo for this message. It is not saved to your photo library.")
    }
    public static let cameraSymbol = "camera"
    public static var cameraUnavailable: String {
        AppLanguage.current.pick(es: "Este dispositivo no tiene cámara disponible.",
                                 en: "This device has no camera available.")
    }
    public static var onePerTurn: String {
        AppLanguage.current.pick(es: "Una imagen por mensaje: la nueva sustituye a la anterior.",
                                 en: "One image per message: a new one replaces the previous one.")
    }
    public static var removeImage: String { AppLanguage.current.pick(es: "Quitar imagen", en: "Remove Image") }
    public static var attachedImage: String { AppLanguage.current.pick(es: "Imagen adjunta", en: "Attached image") }
    public static var unreadable: String {
        AppLanguage.current.pick(es: "No se pudo leer la imagen; no se adjuntó nada.",
                                 en: "The image could not be read; nothing was attached.")
    }
    public static let removeSymbol = "xmark.circle.fill"
    /// The image the user sent still goes with the turn when it carries no text. Model-facing: stays Spanish.
    public static let defaultQuestion = "Describe la imagen."

    public static var noModel: String {
        AppLanguage.current.pick(es: "Elige un modelo para adjuntar imágenes.", en: "Choose a model to attach images.")
    }
    public static var ggufTextOnly: String {
        AppLanguage.current.pick(es: "Los modelos GGUF solo leen texto en esta app: no reciben imágenes.",
                                 en: "GGUF models only read text in this app: they do not receive images.")
    }
    public static var localTextOnly: String {
        AppLanguage.current.pick(
            es: "Este modelo solo lee texto. Para adjuntar imágenes elige un modelo de visión en formato MLX.",
            en: "This model only reads text. To attach images, choose a vision model in MLX format.")
    }
    public static var appleTextOnly: String {
        AppLanguage.current.pick(es: "Apple Intelligence no recibe imágenes en este sistema.",
                                 en: "Apple Intelligence does not receive images on this system.")
    }
    public static var serverUnknown: String {
        AppLanguage.current.pick(
            es: "Tonamox no envía imágenes al servidor compatible: no sabe si su modelo las acepta.",
            en: "Tonamox does not send images to the compatible server: it does not know whether its model "
                + "accepts them.")
    }
    public static var echoTextOnly: String {
        AppLanguage.current.pick(es: "El motor de prueba no recibe imágenes.", en: "The test engine does not receive images.")
    }

    public static func presetUnknown(_ provider: String) -> String {
        AppLanguage.current.pick(es: "Tonamox no envía imágenes a \(provider): no sabe si sus modelos las aceptan.",
                                 en: "Tonamox does not send images to \(provider): it does not know whether its "
                                    + "models accept them.")
    }

    /// The consent sheet's line for a turn with an image.
    public static func consentLine(bytes: Int, width: Int, height: Int) -> String {
        let size = ModelPickerText.sizeText(Int64(bytes))
        return AppLanguage.current.pick(
            es: "Este mensaje incluye una imagen (JPEG de \(width)×\(height) px, " + size
                + ", sin metadatos). Puede mostrar datos personales: revisa qué se ve antes de enviarla.",
            en: "This message includes an image (\(width)×\(height) px JPEG, " + size
                + ", no metadata). It may show personal data: check what is visible before sending it.")
    }

    /// VoiceOver label of the thumbnail in a bubble or above the field.
    public static func thumbnailLabel(width: Int, height: Int) -> String {
        AppLanguage.current.pick(es: "\(attachedImage), \(width) por \(height) píxeles",
                                 en: "\(attachedImage), \(width) by \(height) pixels")
    }
}
