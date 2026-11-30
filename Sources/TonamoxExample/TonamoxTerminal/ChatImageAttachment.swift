import SwiftUI
import TerminalBridgeKit
import TonamoxAppleIntelligence
import TonamoxCore
import UIKit

/// A prepared image and its decoded preview. Lives only in memory, with the composer or the entry that sent it.
struct ChatAttachment: Identifiable, Equatable {
    let id = UUID()
    let prepared: PreparedChatImage
    let preview: UIImage

    init?(_ prepared: PreparedChatImage) {
        guard let preview = UIImage(data: prepared.jpegData) else { return nil }
        self.prepared = prepared
        self.preview = preview
    }

    static func == (lhs: ChatAttachment, rhs: ChatAttachment) -> Bool { lhs.id == rhs.id }

    /// Off the main actor: decoding and scaling a camera photo takes a noticeable moment.
    static func prepare(imageData: Data) async -> ChatAttachment? {
        let prepared = await Task.detached(priority: .userInitiated) {
            ChatImagePreparation.prepare(imageData: imageData)
        }.value
        return prepared.flatMap(ChatAttachment.init)
    }

    /// A camera photo, drawn straight at the chat size (orientation applied) so the full-resolution capture is never
    /// re-encoded while a model may be resident.
    static func prepare(photo: UIImage) async -> ChatAttachment? {
        let prepared = await Task.detached(priority: .userInitiated) { () -> PreparedChatImage? in
            let pixels = photo.size.applying(CGAffineTransform(scaleX: photo.scale, y: photo.scale))
            let fitted = ChatImagePreparation.fittedSize(width: Int(pixels.width.rounded()),
                                                         height: Int(pixels.height.rounded()))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            format.preferredRange = .standard
            let size = CGSize(width: fitted.width, height: fitted.height)
            let drawn = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                photo.draw(in: CGRect(origin: .zero, size: size))
            }
            return drawn.cgImage.flatMap(ChatImagePreparation.prepare(cgImage:))
        }.value
        return prepared.flatMap(ChatAttachment.init)
    }
}

enum AppleImageInput {
    /// The system model reports vision on this OS; false before iOS 27.
    static var isAvailable: Bool {
        guard #available(iOS 27, *) else { return false }
        return AISession.acceptsImages
    }
}

extension ModelChoice {
    /// What the Kit's ``ChatImageSupport`` decides on.
    var imageEngine: ChatImageEngine {
        switch kind {
        case .onDisk(let weights):
            .localModel(acceptsImages: weights.capabilities.contains(.vision), isGGUF: weights.format == .gguf)
        case .appleIntelligence:
            .appleIntelligence(acceptsImages: AppleImageInput.isAvailable)
        case .remote(.preset(let id)):
            .remotePreset(id)
        case .remote(.compatibleServer):
            .compatibleServer
        #if DEBUG
        case .echo:
            .echo
        #endif
        }
    }
}

/// The engine was asked for an image it does not take; nothing was sent.
struct ImageNotAccepted: LocalizedError {
    let message: String

    var errorDescription: String? { message }
}

/// A rounded thumbnail; VoiceOver reads its pixel size.
struct ChatImageThumbnail: View {
    let attachment: ChatAttachment
    var side: CGFloat = 72

    var body: some View {
        Image(uiImage: attachment.preview)
            .resizable()
            .scaledToFill()
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color(.separator),
                                                                                       lineWidth: 0.5))
            .accessibilityElement()
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(Text(verbatim: ChatImageText.thumbnailLabel(width: attachment.prepared.pixelWidth,
                                                                            height: attachment.prepared.pixelHeight)))
    }
}

/// The system camera for one photo. Nothing is saved to the photo library.
struct CameraPicker: UIViewControllerRepresentable {
    let onPhoto: (UIImage) -> Void
    let onCancel: () -> Void

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPhoto: onPhoto, onCancel: onCancel) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onPhoto: (UIImage) -> Void
        let onCancel: () -> Void

        init(onPhoto: @escaping (UIImage) -> Void, onCancel: @escaping () -> Void) {
            self.onPhoto = onPhoto
            self.onCancel = onCancel
        }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            guard let photo = info[.originalImage] as? UIImage else { return onCancel() }
            onPhoto(photo)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onCancel()
        }
    }
}

/// Draws a battery ``OCRImageSpec``: black on white, fixed size and fixed system fonts (never Dynamic Type), at
/// scale 1 so the pixels are the spec's points. Standard range: wide-gamut devices would otherwise draw a float
/// bitmap whose anti-aliased edges differ from the simulator's.
enum OCRImageRenderer {
    static func prepared(_ spec: OCRImageSpec) -> PreparedChatImage? {
        render(spec).cgImage.flatMap(ChatImagePreparation.prepare(cgImage:))
    }

    static func render(_ spec: OCRImageSpec) -> UIImage {
        let size = CGSize(width: OCRImageSpec.width, height: OCRImageSpec.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let margin = CGFloat(OCRImageSpec.margin)
        let width = size.width - 2 * margin
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            var y = margin
            for block in spec.blocks {
                switch block {
                case .gap(let points):
                    y += CGFloat(points)
                case .rule:
                    UIColor.black.setFill()
                    context.fill(CGRect(x: margin, y: y, width: width, height: 2))
                    y += 2
                case .line(let line):
                    y += draw(line, x: margin, y: y, width: width)
                case .table(let rows):
                    y += drawTable(rows, x: margin, y: y, width: width, context: context.cgContext)
                }
            }
        }
    }

    private static func font(_ style: OCRImageSpec.Style, bold: Bool) -> UIFont {
        let size = CGFloat(style.pointSize)
        let weight: UIFont.Weight = bold ? .bold : .regular
        return style == .mono ? .monospacedSystemFont(ofSize: size, weight: weight)
            : .systemFont(ofSize: size, weight: weight)
    }

    private static func attributes(_ font: UIFont, alignment: NSTextAlignment) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byWordWrapping
        return [.font: font, .foregroundColor: UIColor.black, .paragraphStyle: paragraph]
    }

    /// Returns the height used, line spacing included.
    private static func draw(_ line: OCRImageSpec.Line, x: CGFloat, y: CGFloat, width: CGFloat) -> CGFloat {
        let font = font(line.style, bold: line.bold)
        var textWidth = width
        if let trailing = line.trailing {
            let trailingAttributes = attributes(font, alignment: .right)
            let trailingWidth = ceil((trailing as NSString).size(withAttributes: trailingAttributes).width)
            (trailing as NSString).draw(in: CGRect(x: x, y: y, width: width, height: font.lineHeight + 4),
                                        withAttributes: trailingAttributes)
            textWidth = max(0, width - trailingWidth - 16)
        }
        let textAttributes = attributes(font, alignment: line.alignment == .center ? .center : .left)
        let bounds = (line.text as NSString).boundingRect(
            with: CGSize(width: textWidth, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin],
            attributes: textAttributes, context: nil)
        (line.text as NSString).draw(
            with: CGRect(x: x, y: y, width: textWidth, height: ceil(bounds.height)), options: [.usesLineFragmentOrigin],
            attributes: textAttributes, context: nil)
        return ceil(max(bounds.height, font.lineHeight)) + 8
    }

    private static func drawTable(_ rows: [[String]], x: CGFloat, y: CGFloat, width: CGFloat,
                                  context: CGContext) -> CGFloat {
        let columns = rows.map(\.count).max() ?? 0
        guard columns > 0 else { return 0 }
        let rowHeight: CGFloat = 56
        let columnWidth = width / CGFloat(columns)
        context.setStrokeColor(UIColor.black.cgColor)
        context.setLineWidth(2)
        for (rowIndex, row) in rows.enumerated() {
            let font = font(.body, bold: rowIndex == 0)
            let cellAttributes = attributes(font, alignment: .left)
            for (columnIndex, cell) in row.enumerated() {
                let rect = CGRect(x: x + CGFloat(columnIndex) * columnWidth, y: y + CGFloat(rowIndex) * rowHeight,
                                  width: columnWidth, height: rowHeight)
                context.stroke(rect)
                (cell as NSString).draw(
                    in: rect.insetBy(dx: 12, dy: (rowHeight - font.lineHeight) / 2), withAttributes: cellAttributes)
            }
        }
        return rowHeight * CGFloat(rows.count) + 8
    }
}
