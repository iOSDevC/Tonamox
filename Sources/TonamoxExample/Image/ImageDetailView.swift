import SwiftUI
import TonamoxImageGen
#if os(macOS)
import AppKit
#endif

/// One image with everything that made it. Saving to Photos goes through the share sheet's "Save Image", which needs
/// the NSPhotoLibraryAddUsageDescription key set in the project.
struct ImageDetailView: View {
    /// What "Use these settings" and "Generate again" can do for this image.
    struct Reuse {
        let canUse: Bool
        let canRepeat: Bool
        /// Why one of them is off.
        let note: String?
        let use: (ImageItem) -> Void
        let generateAgain: (ImageItem) -> Void
    }

    let item: ImageItem
    let history: ImageHistoryModel
    let actions: Reuse
    /// A pause in the typing before the text is stored and drawn.
    private static let typingPause = Duration.milliseconds(600)
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDelete = false
    @State private var failure: FailureNotice?
    @State private var captionText: String
    /// The last text sent to the history, which can still be writing it.
    @State private var storedCaption: PictureCaption?
    @State private var presented: PresentedPicture?

    /// A file of the image and the text that is drawn in it.
    private struct PresentedPicture {
        let caption: PictureCaption?
        let fileURL: URL
    }

    init(item: ImageItem, history: ImageHistoryModel, actions: Reuse) {
        self.item = item
        self.history = history
        self.actions = actions
        let caption = PictureCaption(item.record.caption)
        _captionText = State(initialValue: caption?.text ?? "")
        _storedCaption = State(initialValue: caption)
    }

    private var typedCaption: PictureCaption? { PictureCaption(captionText) }

    /// The file with the text as typed now; `nil` until it is drawn, so an older text is never shared.
    private var currentFile: URL? {
        presented.flatMap { $0.caption == typedCaption ? $0.fileURL : nil }
    }

    private var record: ImageHistoryRecord { item.record }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LargePictureView(fileURL: presented?.fileURL ?? item.fileURL,
                                     label: record.spokenPicture(caption: presented?.caption))
                    Label(record.provenance, systemImage: record.leftDevice ? "cloud" : "lock.shield")
                        .font(.callout)
                    if !item.isSaved {
                        Label("Not saved: it leaves the list when you close the app, and its file is deleted at the "
                              + "latest when the app opens again.", systemImage: "clock")
                            .font(.callout)
                    }
                }
                captionSection
                actionSection
                promptSection
                settingsSection
            }
            .formStyle(.grouped)
            .navigationTitle(record.positionInRun ?? "Image")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .task(id: captionText) { await present() }
        .onDisappear(perform: keepTypedCaption)
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 640)
        #endif
    }

    // MARK: Sections

    private var captionSection: some View {
        Section {
            CaptionField(text: $captionText, width: record.width, height: record.height)
        } header: {
            Text("Text on the picture")
        } footer: {
            Text("Drawn by the app, very small, in the bottom right corner. It is in what you share; the image kept "
                 + "in the history stays without it.")
        }
    }

    private var actionSection: some View {
        Section {
            Button { actions.use(item.captioned(typedCaption)) } label: {
                Label("Use these settings", systemImage: "slider.horizontal.3")
            }
                .disabled(!actions.canUse)
            Button { actions.generateAgain(item.captioned(typedCaption)) } label: {
                Label("Generate again", systemImage: "arrow.clockwise")
            }
                .disabled(!actions.canRepeat)
            if let note = actions.note {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
            ShareLink(item: currentFile ?? item.fileURL) { Label("Share", systemImage: "square.and.arrow.up") }
                .disabled(currentFile == nil)
            #if os(macOS)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([item.fileURL])
            } label: {
                Label(typedCaption == nil ? "Reveal in Finder" : "Reveal in Finder (without the text)",
                      systemImage: "folder")
            }
            #endif
            deleteButton
            if let failure {
                Label(failure.message, systemImage: "xmark.octagon").foregroundStyle(.red)
            }
        }
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            confirmingDelete = true
        } label: {
            Label("Delete", systemImage: "trash")
        }
        .confirmationDialog("Delete this image?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { Task { await delete() } }
        } message: {
            Text("Deletes the image with its prompt and settings. This can't be undone.")
        }
    }

    private var promptSection: some View {
        Section {
            Text(verbatim: record.prompt).textSelection(.enabled)
            if record.finalPrompt != record.prompt {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Text sent to the model").font(.caption).foregroundStyle(.secondary)
                    Text(verbatim: record.finalPrompt).textSelection(.enabled)
                }
            }
        } header: {
            Text(record.hasOnlyStartingInputs ? "Starting prompt" : "Prompt")
        } footer: {
            if record.hasOnlyStartingInputs {
                Text("The prompt and style sent to Apple's sheet. Changes made there are not known.")
            }
        }
    }

    private var settingsSection: some View {
        Section {
            ForEach(record.facts) { fact in
                LabeledContent {
                    Text(verbatim: fact.value).textSelection(.enabled)
                } label: {
                    Text(verbatim: fact.label)
                }
            }
            if let startImageURL = item.startImageURL {
                LabeledContent("Start picture") {
                    ThumbnailView(fileURL: startImageURL).frame(width: 88)
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Settings")
        } footer: {
            if record.imageCount > 1 {
                Text("The images of a run share one seed, so repeating this one makes all \(record.imageCount) again.")
            }
        }
    }

    // MARK: Text on the picture

    /// Stores the typed text and draws it. Cancelled and started again by every change.
    private func present() async {
        if presented != nil {
            do { try await Task.sleep(for: Self.typingPause) } catch { return }
        }
        let caption = typedCaption
        failure = nil
        do {
            // Before the check of the drawn text: a text typed in between can be stored and never drawn.
            if caption != storedCaption { try await store(caption) }
            guard presented == nil || presented?.caption != caption else { return }
            let file = try await item.captioned(caption).presentedFile()
            guard !Task.isCancelled else { return }
            presented = PresentedPicture(caption: caption, fileURL: file)
        } catch {
            if !Task.isCancelled { failure = FailureNotice(error) }
        }
    }

    private func store(_ caption: PictureCaption?) async throws {
        let previous = storedCaption
        // Set before the write, so a text typed meanwhile is compared with this one.
        storedCaption = caption
        do {
            try await history.setCaption(caption, of: item)
        } catch {
            if storedCaption == caption { storedCaption = previous }
            throw error
        }
    }

    /// The view can go before the pause ends. A deleted image has nothing to write to.
    private func keepTypedCaption() {
        let caption = typedCaption
        guard caption != storedCaption else { return }
        Task { try? await history.setCaption(caption, of: item) }
    }

    private func delete() async {
        failure = nil
        do {
            try await history.delete(item)
            dismiss()
        } catch {
            failure = FailureNotice(error)
        }
    }
}
