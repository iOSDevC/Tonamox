import SwiftUI
import TonamoxImageGen

// MARK: - ImageHistorySection

/// The newest images of every engine, the switch that keeps them, and what they take up. A grid inside a form row is
/// laid out whole, so the rest is one tap away in ``ImageGalleryView``, which loads as it scrolls.
struct ImageHistorySection: View {
    @Bindable var model: ImageHistoryModel
    @Environment(ImageBrowsing.self) private var browsing
    private static let recentCount = 12
    @State private var confirmingDeleteAll = false
    @State private var failure: FailureNotice?

    var body: some View {
        let items = model.items
        Section("History") {
            Toggle("Save to history", isOn: $model.savesNewImages)
            Text(storageNote).font(.caption).foregroundStyle(.secondary)
            if items.isEmpty {
                Text("Images you generate appear here.").foregroundStyle(.secondary)
            } else {
                ImageGrid(items: Array(items.prefix(Self.recentCount))) { browsing.selected = $0 }
                    .padding(.vertical, 4)
            }
            if items.count > Self.recentCount {
                Button {
                    browsing.showsAll = true
                } label: {
                    Label("Show all \(items.count) images", systemImage: "square.grid.3x3")
                }
            }
            if !model.sessionItems.isEmpty {
                Button("Clear images not saved", role: .destructive) { Task { await model.clearUnsaved() } }
            }
            if model.totalBytes > 0 { savedControls }
            if let failure {
                Label(failure.message, systemImage: "xmark.octagon").foregroundStyle(.red)
            }
        }
    }

    private var storageNote: String {
        model.savesNewImages
            ? "New images are kept in this app on this device, with their prompt, settings and start picture. They are "
                + "not in your backups."
            : "New images stay in this list until you close the app or clear them. Their files are deleted at the "
                + "latest when the app opens again. Images already saved are kept."
    }

    private var sizeText: String {
        model.totalBytes.formatted(.byteCount(style: .file))
    }

    private var savedControls: some View {
        Group {
            LabeledContent("Saved", value: "\(model.savedItems.count) · \(sizeText)")
            Button("Delete all saved images…", role: .destructive) { confirmingDeleteAll = true }
                .confirmationDialog("Delete all saved images?", isPresented: $confirmingDeleteAll,
                                    titleVisibility: .visible) {
                    Button("Delete all", role: .destructive) { Task { await deleteAll() } }
                } message: {
                    Text("Deletes every saved image with its prompt, settings and start picture, and frees "
                         + "\(sizeText). This can't be undone.")
                }
        }
    }

    private func deleteAll() async {
        failure = nil
        do {
            try await model.deleteAllSaved()
        } catch {
            failure = FailureNotice(error)
        }
    }
}

// MARK: - Gallery

/// Every image, pushed onto the tab's stack.
struct ImageGalleryView: View {
    let history: ImageHistoryModel
    let browsing: ImageBrowsing

    var body: some View {
        ScrollView {
            ImageGrid(items: history.items) { browsing.selected = $0 }
                .padding()
        }
        .overlay {
            if history.items.isEmpty { ContentUnavailableView("No images", systemImage: "photo.on.rectangle") }
        }
        .navigationTitle("All images")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

// MARK: - Grid

struct ImageGrid: View {
    let items: [ImageItem]
    let onSelect: (ImageItem) -> Void
    private static let columns = [GridItem(.adaptive(minimum: 100, maximum: 220), spacing: 8)]

    var body: some View {
        LazyVGrid(columns: Self.columns, spacing: 8) {
            ForEach(items) { item in
                Button {
                    onSelect(item)
                } label: {
                    ThumbnailView(fileURL: item.fileURL)
                        .overlay(alignment: .bottomLeading) { if !item.isSaved { unsavedBadge } }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: label(for: item)))
                .accessibilityValue(item.isSaved ? "Saved" : "Not saved")
                .accessibilityHint("Shows the image and its settings")
            }
        }
    }

    private var unsavedBadge: some View {
        Text("Not saved")
            .font(.caption2)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.thickMaterial, in: Capsule())
            .padding(4)
    }

    private func label(for item: ImageItem) -> String {
        [item.record.spokenPicture(caption: PictureCaption(item.record.caption)), item.record.positionInRun,
         item.record.modelName].compactMap(\.self).joined(separator: ", ")
    }
}
