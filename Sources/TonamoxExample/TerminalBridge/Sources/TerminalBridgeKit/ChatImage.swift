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

/// Copy of the chat's image attachment.
public enum ChatImageText {
    public static var photosTitle: String { AppLanguage.current.pick(es: "Fotos", en: "Photos", ko: "사진", zh: "照片") }
    public static var photosDetail: String {
        AppLanguage.current.pick(
            es: "Elige una imagen de tu fototeca. Se reduce a 1024 px y se le quitan los metadatos (ubicación "
                + "incluida) antes de usarla.",
            en: "Choose an image from your photo library. It is scaled down to 1024 px and its metadata (location "
                + "included) is removed before it is used.",
            ko: "사진 보관함에서 이미지를 선택하십시오. 사용하기 전에 1024 px로 축소하고 메타데이터(위치 포함)를 제거합니다.",
            zh: "从照片图库中选择一张图片。使用前会缩小到1024 px，并移除元数据（包括位置信息）。")
    }
    public static let photosSymbol = "photo.on.rectangle"
    public static var cameraTitle: String { AppLanguage.current.pick(es: "Cámara", en: "Camera", ko: "카메라", zh: "相机") }
    public static var cameraDetail: String {
        AppLanguage.current.pick(es: "Haz una foto para este mensaje. No se guarda en tu fototeca.",
                                 en: "Take a photo for this message. It is not saved to your photo library.",
                                 ko: "이 메시지에 사용할 사진을 찍으십시오. 사진 보관함에는 저장되지 않습니다.",
                                 zh: "为此消息拍一张照片。照片不会保存到照片图库。")
    }
    public static let cameraSymbol = "camera"
    public static var cameraUnavailable: String {
        AppLanguage.current.pick(es: "Este dispositivo no tiene cámara disponible.",
                                 en: "This device has no camera available.",
                                 ko: "이 기기에는 사용할 수 있는 카메라가 없습니다.",
                                 zh: "此设备没有可用的相机。")
    }
    public static var onePerTurn: String {
        AppLanguage.current.pick(es: "Una imagen por mensaje: la nueva sustituye a la anterior.",
                                 en: "One image per message: a new one replaces the previous one.",
                                 ko: "메시지당 이미지 하나: 새 이미지를 추가하면 이전 이미지를 대치합니다.",
                                 zh: "每条消息一张图片：新图片会替换之前的图片。")
    }
    public static var removeImage: String { AppLanguage.current.pick(es: "Quitar imagen", en: "Remove Image",
                                                                     ko: "이미지 제거", zh: "移除图片") }
    public static var attachedImage: String { AppLanguage.current.pick(es: "Imagen adjunta", en: "Attached image",
                                                                       ko: "첨부된 이미지", zh: "附加的图片") }
    public static var unreadable: String {
        AppLanguage.current.pick(es: "No se pudo leer la imagen; no se adjuntó nada.",
                                 en: "The image could not be read; nothing was attached.",
                                 ko: "이미지를 읽을 수 없어 아무것도 첨부하지 않았습니다.",
                                 zh: "无法读取图片；未附加任何内容。")
    }
    public static let removeSymbol = "xmark.circle.fill"
    /// The image the user sent still goes with the turn when it carries no text. Part of the prompt:
    /// English keeps the Spanish question.
    public static var defaultQuestion: String {
        AppLanguage.current.pick(es: "Describe la imagen.", en: "Describe la imagen.",
                                 ko: "이미지를 설명해 주세요.", zh: "描述这张图片。")
    }

    public static var noModel: String {
        AppLanguage.current.pick(es: "Elige un modelo para adjuntar imágenes.", en: "Choose a model to attach images.",
                                 ko: "이미지를 첨부하려면 모델을 선택하십시오.", zh: "请先选择模型，再附加图片。")
    }
    public static var ggufTextOnly: String {
        AppLanguage.current.pick(es: "Los modelos GGUF solo leen texto en esta app: no reciben imágenes.",
                                 en: "GGUF models only read text in this app: they do not receive images.",
                                 ko: "이 앱에서 GGUF 모델은 텍스트만 읽으며 이미지는 받지 않습니다.",
                                 zh: "GGUF模型在此App中只能读取文本，不接收图片。")
    }
    public static var localTextOnly: String {
        AppLanguage.current.pick(
            es: "Este modelo solo lee texto. Para adjuntar imágenes elige un modelo de visión en formato MLX.",
            en: "This model only reads text. To attach images, choose a vision model in MLX format.",
            ko: "이 모델은 텍스트만 읽습니다. 이미지를 첨부하려면 MLX 포맷의 비전 모델을 선택하십시오.",
            zh: "此模型只能读取文本。如需附加图片，请选择MLX格式的视觉模型。")
    }
    public static var appleTextOnly: String {
        AppLanguage.current.pick(es: "Apple Intelligence no recibe imágenes en este sistema.",
                                 en: "Apple Intelligence does not receive images on this system.",
                                 ko: "이 시스템에서는 Apple Intelligence가 이미지를 받지 않습니다.",
                                 zh: "在此系统上，Apple智能不接收图片。")
    }
    public static var serverUnknown: String {
        AppLanguage.current.pick(
            es: "Tonamox no envía imágenes al servidor compatible: no sabe si su modelo las acepta.",
            en: "Tonamox does not send images to the compatible server: it does not know whether its model "
                + "accepts them.",
            ko: "Tonamox는 호환 서버에 이미지를 보내지 않습니다. 서버의 모델이 이미지를 지원하는지 알 수 없기 때문입니다.",
            zh: "Tonamox不会向兼容服务器发送图片：无法确定其模型是否支持图片。")
    }
    public static var echoTextOnly: String {
        AppLanguage.current.pick(es: "El motor de prueba no recibe imágenes.", en: "The test engine does not receive images.",
                                 ko: "테스트 실행 엔진은 이미지를 받지 않습니다.", zh: "测试引擎不接收图片。")
    }

    public static func presetUnknown(_ provider: String) -> String {
        AppLanguage.current.pick(es: "Tonamox no envía imágenes a \(provider): no sabe si sus modelos las aceptan.",
                                 en: "Tonamox does not send images to \(provider): it does not know whether its "
                                    + "models accept them.",
                                 ko: "Tonamox는 \(provider)에 이미지를 보내지 않습니다. 이 제공업체의 모델이 이미지를 지원하는지 알 수 없기 때문입니다.",
                                 zh: "Tonamox不会向\(provider)发送图片：无法确定其模型是否支持图片。")
    }

    /// The consent sheet's line for a turn with an image.
    public static func consentLine(bytes: Int, width: Int, height: Int) -> String {
        let size = ModelPickerText.sizeText(Int64(bytes))
        return AppLanguage.current.pick(
            es: "Este mensaje incluye una imagen (JPEG de \(width)×\(height) px, " + size
                + ", sin metadatos). Puede mostrar datos personales: revisa qué se ve antes de enviarla.",
            en: "This message includes an image (\(width)×\(height) px JPEG, " + size
                + ", no metadata). It may show personal data: check what is visible before sending it.",
            ko: """
                이 메시지에는 이미지가 포함되어 있습니다(\(width)×\(height) px JPEG, \(size), 메타데이터 없음). 개인 정보가 보일 수 있으니 보내기 전에 이미지에 \
                무엇이 보이는지 확인하십시오.
                """,
            zh: "此消息包含一张图片（\(width)×\(height) px JPEG，\(size)，不含元数据）。图片可能显示个人数据：发送前请检查其中可见的内容。")
    }

    /// VoiceOver label of the thumbnail in a bubble or above the field.
    public static func thumbnailLabel(width: Int, height: Int) -> String {
        AppLanguage.current.pick(es: "\(attachedImage), \(width) por \(height) píxeles",
                                 en: "\(attachedImage), \(width) by \(height) pixels",
                                 ko: "\(attachedImage), 가로 \(width)픽셀, 세로 \(height)픽셀",
                                 zh: "\(attachedImage)，宽\(width)像素，高\(height)像素")
    }
}
