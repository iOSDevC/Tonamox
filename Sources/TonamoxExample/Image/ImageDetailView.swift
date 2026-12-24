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
        let use: () -> Void
        let generateAgain: () -> Void
    }

    let item: ImageItem
    let history: ImageHistoryModel
    let actions: Reuse
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDelete = false
    @State private var failure: FailureNotice?

    private var record: ImageHistoryRecord { item.record }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LargePictureView(fileURL: item.fileURL, label: record.spokenPrompt)
                    Label(record.provenance, systemImage: record.leftDevice ? "cloud" : "lock.shield")
                        .font(.callout)
                    if !item.isSaved {
                        Label("Not saved: it leaves the list when you close the app, and its file is deleted at the "
                              + "latest when the app opens again.", systemImage: "clock")
                            .font(.callout)
                    }
                }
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
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 640)
        #endif
    }

    // MARK: Sections

    private var actionSection: some View {
        Section {
            Button(action: actions.use) { Label("Use these settings", systemImage: "slider.horizontal.3") }
                .disabled(!actions.canUse)
            Button(action: actions.generateAgain) { Label("Generate again", systemImage: "arrow.clockwise") }
                .disabled(!actions.canRepeat)
            if let note = actions.note {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
            ShareLink(item: item.fileURL) { Label("Share", systemImage: "square.and.arrow.up") }
            #if os(macOS)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([item.fileURL])
            } label: {
                Label("Reveal in Finder", systemImage: "folder")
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
