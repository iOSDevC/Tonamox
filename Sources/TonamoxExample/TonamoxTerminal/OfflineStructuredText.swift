import SwiftUI
import TerminalBridgeKit
import Textual
import UIKit

/// The only way the app shows Markdown. Textual's default loaders fetch image and custom emoji URLs over the
/// network, so a model (or a web page it quotes) could send data out just by being displayed; these loaders never
/// touch the network or the disk, and links are discarded. `StructuredTextWrapperLintTests` pins both.
struct OfflineStructuredText: View {
    let markdown: String

    var body: some View {
        StructuredText(markdown, parser: CJKBoldMarkdownParser())
            .textual.imageAttachmentLoader(OfflineAttachmentLoader(placeholderStyle: .image))
            .textual.emojiAttachmentLoader(OfflineAttachmentLoader(placeholderStyle: .emoji))
            .environment(\.openURL, OpenURLAction { _ in .discarded })
    }
}

/// Textual's own Markdown, plus the bold it leaves open next to Korean and Chinese.
private struct CJKBoldMarkdownParser: MarkupParser {
    func attributedString(for input: String) throws -> AttributedString {
        CJKBold.repaired(try AttributedStringMarkdownParser.markdown().attributedString(for: input))
    }
}

/// Answers every attachment with a text placeholder; the URL is never read.
struct OfflineAttachmentLoader: AttachmentLoader {
    let placeholderStyle: OfflineAttachmentText.Kind

    func attachment(for url: URL, text: String, environment: ColorEnvironmentValues) async throws -> OfflineAttachment {
        OfflineAttachment(kind: placeholderStyle, text: text)
    }
}

/// A one-line caption in place of the image or emoji.
struct OfflineAttachment: Attachment {
    let label: String
    let spoken: String

    init(kind: OfflineAttachmentText.Kind, text: String) {
        label = OfflineAttachmentText.placeholder(kind: kind, text: text)
        spoken = OfflineAttachmentText.accessibilityLabel(kind: kind, text: text)
    }

    var description: String { label }

    var selectionStyle: AttachmentSelectionStyle { .text }

    @MainActor var body: some View {
        Text(verbatim: label)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .accessibilityLabel(Text(verbatim: spoken))
    }

    func sizeThatFits(_ proposal: ProposedViewSize, in environment: TextEnvironmentValues) -> CGSize {
        let category = UIContentSizeCategory(environment.dynamicTypeSize)
        let font = UIFont.preferredFont(forTextStyle: .footnote,
                                        compatibleWith: UITraitCollection(preferredContentSizeCategory: category))
        let measured = (label as NSString).size(withAttributes: [.font: font])
        let width = ceil(measured.width)
        return CGSize(width: proposal.width.map { min($0, width) } ?? width, height: ceil(font.lineHeight))
    }
}
