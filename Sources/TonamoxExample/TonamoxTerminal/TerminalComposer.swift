import PhotosUI
import SwiftUI
import TerminalBridgeKit

/// One rounded composer: «+» opens «Añadir al chat», the command field (grows with long text), and a round send
/// button that turns into stop while a reply runs. Both buttons stay at the bottom as the field grows.
struct TerminalComposer: View {
    @Binding var draft: String
    let isFieldEnabled: Bool
    let isBusy: Bool
    let canSend: Bool
    /// The next turn's image, shown above the field with a remove button.
    var attachment: ChatAttachment?
    /// Why the selected engine cannot take `attachment`.
    var imageRefusal: String?
    var onRemoveImage: () -> Void = {}
    /// One line above the field: a history save refusal, or that a restored chat is not sent as context.
    var note: String?
    /// The «Pensamiento» chip under the field; nil for models without a reasoning switch.
    var reasoningChip: ReasoningChip?
    var modeChip: TaskChip?
    let onAdd: () -> Void
    let onSend: () -> Void
    let onStop: () -> Void
    @ScaledMetric(relativeTo: .body) private var scaledDiameter: CGFloat = 32
    /// Capped so the field keeps its width at the largest accessibility sizes.
    private var buttonDiameter: CGFloat { min(scaledDiameter, 44) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let attachment {
                attachmentRow(attachment)
            }
            if let note {
                Text(verbatim: note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
                    .padding(.horizontal, 8)
                    .accessibilityIdentifier("terminal.composerNote")
            }
            fieldRow
            if reasoningChip != nil || modeChip != nil {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { chips }
                    VStack(alignment: .leading, spacing: 0) { chips }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 8)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(Color(.secondarySystemBackground), in: shape)
        .overlay(shape.strokeBorder(Color(.separator), lineWidth: 0.5))
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var chips: some View {
        reasoningChip
        modeChip
    }

    private func attachmentRow(_ attachment: ChatAttachment) -> some View {
        HStack(alignment: .top, spacing: 8) {
            ChatImageThumbnail(attachment: attachment, side: 56)
                .overlay(alignment: .topTrailing) {
                    Button(action: onRemoveImage) {
                        Image(systemName: ChatImageText.removeSymbol)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(Color.white, Color.black.opacity(0.7))
                            .font(.title3)
                            .frame(minWidth: 44, minHeight: 44, alignment: .topTrailing)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .offset(x: 10, y: -10)
                    .accessibilityLabel(Text(verbatim: ChatImageText.removeImage))
                    .accessibilityIdentifier("terminal.removeImage")
                }
            if let imageRefusal {
                Text(verbatim: imageRefusal)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("terminal.imageRefusal")
            }
        }
        .padding(.top, 12)
        .padding(.leading, 8)
    }

    private var fieldRow: some View {
        HStack(alignment: .bottom, spacing: 4) {
            addButton
            CommandInputField(
                text: $draft,
                placeholder: ChatComposerText.placeholder,
                isEnabled: isFieldEnabled
            )
            .frame(minHeight: 36)
            // The text view draws outside its bounds after a long paste.
            .clipped()
            .overlay(alignment: .leading) {
                if draft.isEmpty {
                    Text(verbatim: ChatComposerText.placeholder)
                        .foregroundStyle(Color(.placeholderText))
                        .lineLimit(1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            sendOrStop
        }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
    }

    private var addButton: some View {
        Button(action: onAdd) {
            Image(systemName: ChatComposerText.addSymbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.primary)
                .frame(width: buttonDiameter, height: buttonDiameter)
                .background(Color(.tertiarySystemFill), in: Circle())
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: ChatComposerText.addTitle))
        .accessibilityHint(Text(verbatim: ChatComposerText.addHint))
        .accessibilityIdentifier("terminal.addToChat")
    }

    /// One button for both states, so VoiceOver focus survives the switch when a reply starts.
    private var sendOrStop: some View {
        let symbol = isBusy ? ChatComposerText.stopSymbol : ChatComposerText.sendSymbol
        return Button(action: isBusy ? onStop : onSend) {
            Image(systemName: symbol)
                .font(.body.weight(.bold))
                .foregroundStyle(isBusy || canSend ? Color.white : Color(.tertiaryLabel))
                .frame(width: buttonDiameter, height: buttonDiameter)
                .background(isBusy || canSend ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.tertiarySystemFill)),
                            in: Circle())
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isBusy && !canSend)
        .accessibilityLabel(Text(verbatim: isBusy ? ChatComposerText.stop : ChatComposerText.send))
        .accessibilityIdentifier(isBusy ? "terminal.stop" : "terminal.send")
    }
}

/// «Añadir al chat»: what the old paste bar held, one tap away from the composer.
struct AddToChatSheet: View {
    @ObservedObject var chat: TerminalChatViewModel
    @Binding var isPresented: Bool
    let onCleanup: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var photoItem: PhotosPickerItem?
    @State private var showsCamera = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    pasteRow
                    cleanupRow
                } header: {
                    Text(verbatim: ChatComposerText.intro)
                        .font(.callout)
                        .textCase(nil)
                        .foregroundStyle(Color.secondary)
                        .padding(.bottom, 4)
                        .accessibilityRemoveTraits(.isHeader)
                        .accessibilityIdentifier("addToChat.intro")
                }
                imageSection
                ReplySettingsSection(chat: chat, showsWebSearch: true, showsCommandWarnings: true)
            }
            .navigationTitle(ChatComposerText.addTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ChatComposerText.done) { isPresented = false }
                        .accessibilityIdentifier("addToChat.done")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            // The picker runs out of process and hands over only this item: no photo library permission is asked.
            chat.attachImage { try? await item.loadTransferable(type: Data.self) }
            isPresented = false
        }
        .fullScreenCover(isPresented: $showsCamera) {
            CameraPicker { photo in
                chat.attachPhoto(photo)
                showsCamera = false
                isPresented = false
            } onCancel: {
                showsCamera = false
            }
            .ignoresSafeArea()
        }
    }

    /// Why images cannot be added now; nil when both rows are enabled.
    private var imageBlocker: String? {
        if chat.isRunningCapabilityTests { return ChatComposerText.modelTestsBlockImages }
        return chat.imageRefusal
    }

    private var imageSection: some View {
        Section {
            PhotosPicker(selection: $photoItem, matching: .images, preferredItemEncoding: .compatible) {
                rowText(title: ChatImageText.photosTitle, detail: ChatImageText.photosDetail,
                        symbol: ChatImageText.photosSymbol)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .disabled(imageBlocker != nil || chat.isPreparingImage)
            .accessibilityIdentifier("addToChat.photos")
            Button {
                showsCamera = true
            } label: {
                rowText(title: ChatImageText.cameraTitle,
                        detail: CameraPicker.isAvailable ? ChatImageText.cameraDetail : ChatImageText.cameraUnavailable,
                        symbol: ChatImageText.cameraSymbol)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .disabled(imageBlocker != nil || chat.isPreparingImage || !CameraPicker.isAvailable)
            .accessibilityIdentifier("addToChat.camera")
        } footer: {
            Text(verbatim: imageBlocker ?? ChatImageText.onePerTurn)
                .accessibilityIdentifier("addToChat.imageFooter")
        }
    }

    /// The system paste control reads the clipboard only on the user's tap and shows no permission alert. Its
    /// label cannot be renamed, so the row title names the action.
    private var pasteRow: some View {
        let model = chat
        let presented = $isPresented
        let control = PasteButton(payloadType: String.self) { @Sendable strings in
            let raw = strings.joined(separator: "\n")
            Task { @MainActor in
                model.preparePaste(raw)
                presented.wrappedValue = false
            }
        }
        .buttonBorderShape(.capsule)
        .disabled(chat.isBusy || chat.isRunningCapabilityTests || chat.pendingPaste != nil)
        .accessibilityHint(Text(verbatim: ChatComposerText.pasteHint))
        .accessibilityIdentifier("terminal.pasteOutput")
        return adaptiveRow {
            rowText(title: ChatComposerText.pasteTitle, detail: ChatComposerText.pasteDetail,
                    symbol: ChatComposerText.pasteSymbol)
        } trailing: {
            control
        }
    }

    /// Always offered: the capture history is in memory only, so files from an earlier launch need it too.
    private var cleanupRow: some View {
        Button(action: onCleanup) {
            rowText(title: ChatComposerText.cleanupTitle, detail: ChatComposerText.cleanupDetail,
                    symbol: ChatComposerText.cleanupSymbol)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: ChatComposerText.cleanupTitle))
        .accessibilityHint(Text(verbatim: ChatComposerText.cleanupHint))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("terminal.cleanupCaptures")
    }

    @ViewBuilder
    private func adaptiveRow<Leading: View, Trailing: View>(
        @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                leading()
                trailing()
            }
        } else {
            HStack(spacing: 12) {
                leading()
                Spacer(minLength: 8)
                trailing()
            }
        }
    }

    private func rowText(title: String, detail: String, symbol: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                // Explicit colours: inside a List button, `.primary` resolves to the tint.
                Text(verbatim: title)
                    .foregroundStyle(Color.primary)
                Text(verbatim: detail)
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(.tint)
        }
    }
}
