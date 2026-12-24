import SwiftUI
import TonamoxCore

/// One model folder or file on disk, finished or partial.
struct DownloadedEntry: Identifiable {
    let id: String
    let title: String
    let formatLabel: String
    let detail: String
    let sizeBytes: Int64
    let isComplete: Bool
    /// `nil` when nothing on disk says which repo/file it is.
    let candidate: Model?
    /// A paused GGUF's `.partial` files; more than one for a split.
    var partialFiles: [URL] = []
    /// A finished GGUF, or the first part present of an incomplete split. Deletes it when ``candidate`` is `nil`.
    var file: URL?
    /// The first part an incomplete split lacks.
    var missingPart: (index: Int, total: Int)?
    /// A paused partial whose finished file is already on disk (an older build's, left in Caches): nothing to
    /// resume, and Delete removes only this partial, never the finished copy.
    var isLeftover = false
}

/// Every model file in ``ModelStorage/rootDirectory`` (and in Caches, where older builds downloaded), finished or
/// paused, read from disk on each refresh so it survives a relaunch: Try it, Pause, Resume, Cancel and Delete, plus
/// the keep-awake switch. A split GGUF is one row; with parts missing it can only be resumed or deleted. Sets the
/// title "Downloads" and brings no navigation container.
public struct DownloadedModelsList: View {
    @State private var entries: [DownloadedEntry] = []
    @State private var freeBytes: Int64?
    @State private var notice: String?
    @State private var trial: Model?
    @State private var pendingDelete: DownloadedEntry?
    @State private var pendingCancel: DownloadedEntry?

    private let extraFolders: [URL]

    /// `extraFolders` are folders outside ``DownloadedModels/modelsDirectories``, such as the app's Documents, whose
    /// incomplete splits are listed too, so they can be deleted.
    public init(extraFolders: [URL] = []) {
        self.extraFolders = extraFolders
    }

    private var center: ModelDownloadCenter { .shared }

    public var body: some View {
        @Bindable var downloads = ModelDownloadCenter.shared
        List {
            if let notice {
                Text(notice)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Section {
                ForEach(entries) { row(for: $0) }
            } footer: {
                footer
            }
            Section {
                Toggle(String(localized: "Keep the screen awake while downloading", bundle: .module),
                       isOn: $downloads.keepsScreenAwake)
            }
        }
        .overlay {
            if entries.isEmpty {
                ContentUnavailableView(String(localized: "No downloads", bundle: .module), systemImage: "arrow.down.circle",
                                       description: Text("Download a model from a search result.", bundle: .module))
            }
        }
        .navigationTitle(Text("Downloads", bundle: .module))
        .task(id: center.revision) { refresh() }
        .refreshable { refresh() }
        .sheet(item: $trial) { ModelTrialView(candidate: $0) }
        // On the list, not on the row's Cancel button: that button disappears when the transfer stops.
        .confirmationDialog(String(localized: "Cancel the download?", bundle: .module),
                            isPresented: Binding(get: { pendingCancel != nil }, set: { if !$0 { pendingCancel = nil } }),
                            titleVisibility: .visible, presenting: pendingCancel) { entry in
            Button(String(localized: "Discard download", bundle: .module), role: .destructive) {
                guard let candidate = entry.candidate else { return }
                do {
                    try center.cancel(candidate)
                } catch {
                    notice = error.localizedDescription
                }
            }
        } message: { entry in
            Text(DownloadMessages.cancelNote(for: entry.candidate))
        }
    }

    // MARK: Rows

    private func row(for entry: DownloadedEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.title)
                .font(.body.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: "\(entry.formatLabel) · \(entry.detail)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                status(of: entry)
                Text(ByteText.text(entry.sizeBytes))
                Spacer()
                actions(for: entry)
            }
            .font(.caption)
            if let candidate = entry.candidate,
               case .downloading(let done, let total) = center.status(of: candidate), total > 0 {
                ProgressView(value: Double(done), total: Double(total))
            }
            if let reason = blockerText(entry) {
                Text(reason)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.borderless)
        .swipeActions { deleteButton(for: entry) }
        .contextMenu { deleteButton(for: entry) }
        .confirmationDialog(String(localized: "Delete \(entry.title)?", bundle: .module), isPresented: deletePrompt(for: entry),
                            titleVisibility: .visible) {
            Button(String(localized: "Delete, free \(ByteText.text(entry.sizeBytes))", bundle: .module), role: .destructive) {
                delete(entry)
            }
        } message: {
            Text("The files are removed from this device. Downloading again needs the network.", bundle: .module)
        }
    }

    private func status(of entry: DownloadedEntry) -> some View {
        if entry.isComplete { return Label(String(localized: "Complete", bundle: .module), systemImage: "checkmark.circle") }
        if entry.isLeftover { return Label(String(localized: "Leftover", bundle: .module), systemImage: "doc.badge.ellipsis") }
        if isRunning(entry) || isTransferringElsewhere(entry) {
            return Label(String(localized: "Downloading", bundle: .module), systemImage: "arrow.down.circle")
        }
        if entry.missingPart != nil, entry.partialFiles.isEmpty {
            return Label(String(localized: "Incomplete", bundle: .module), systemImage: "exclamationmark.circle")
        }
        return Label(String(localized: "Paused", bundle: .module), systemImage: "pause.circle")
    }

    @ViewBuilder private func actions(for entry: DownloadedEntry) -> some View {
        if let candidate = entry.candidate, !entry.isLeftover {
            if entry.isComplete {
                Button(String(localized: "Try it", bundle: .module)) { trial = candidate }
                    .disabled(tryItBlocker(entry) != nil)
            } else if isRunning(entry) {
                Button(String(localized: "Pause", bundle: .module)) { center.pause() }
                Button(String(localized: "Cancel", bundle: .module), role: .destructive) { pendingCancel = entry }
            } else if !isTransferringElsewhere(entry) {
                // Only a recorded file is recorded again: a catalog model is already registered.
                Button(String(localized: "Resume", bundle: .module)) { center.start(candidate, records: DownloadRecords.standard.contains(candidate)) }
                    .disabled(center.isBusy || center.isWritingElsewhere(candidate) || isUnsized(candidate))
            }
        }
        deleteButton(for: entry)
            .labelStyle(.titleOnly)
    }

    private func deleteButton(for entry: DownloadedEntry) -> some View {
        Button(String(localized: "Delete", bundle: .module), systemImage: "trash", role: .destructive) { pendingDelete = entry }
            .disabled(entry.candidate.map { center.isDownloading($0) } ?? (entry.file == nil))
    }

    /// This center's transfer writes the entry's file, whichever model id started it.
    private func isRunning(_ entry: DownloadedEntry) -> Bool {
        guard let candidate = entry.candidate, !entry.isComplete, !entry.isLeftover else { return false }
        return center.runsDownload(of: candidate)
    }

    /// A catalog row or a download placeholder writes the entry's file: shown as downloading, but not this list's to
    /// pause, cancel or resume.
    private func isTransferringElsewhere(_ entry: DownloadedEntry) -> Bool {
        guard let candidate = entry.candidate, !entry.isComplete, !entry.isLeftover, !isRunning(entry) else {
            return false
        }
        return center.status(of: candidate).isTransferring
    }

    private func deletePrompt(for entry: DownloadedEntry) -> Binding<Bool> {
        Binding(get: { pendingDelete?.id == entry.id }, set: { if !$0 { pendingDelete = nil } })
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            let total = entries.map(\.sizeBytes).reduce(0, +)
            let onDisk = ByteText.text(total)
            Text(freeBytes.map { String(localized: "On disk: \(onDisk) · \(ByteText.text($0)) free", bundle: .module) }
                 ?? String(localized: "On disk: \(onDisk)", bundle: .module))
            Text("Stored in Application Support and excluded from backups.", bundle: .module)
        }
    }

    /// Why Try it is off for this entry, or `nil` when it may run.
    private func tryItBlocker(_ entry: DownloadedEntry) -> RunBlocker? {
        guard entry.isComplete, let candidate = entry.candidate else { return nil }
        return RunBlocker.check(candidate, requiresSize: true)
    }

    /// Why Try it or Resume is off for this entry.
    private func blockerText(_ entry: DownloadedEntry) -> String? {
        if let blocker = tryItBlocker(entry) { return blocker.explanation }
        if entry.isLeftover {
            return String(localized: "A finished copy is already on disk; Delete removes only this unfinished file.",
                          bundle: .module)
        }
        if isTransferringElsewhere(entry) {
            return String(localized: "This file is downloading elsewhere in the app.", bundle: .module)
        }
        if !entry.isComplete, let candidate = entry.candidate,
           case .failed(let message, _) = center.status(of: candidate) {
            return message
        }
        if let missing = entry.missingPart, entry.partialFiles.isEmpty {
            return String(localized: "Incomplete: part \(missing.index) of \(missing.total) is missing.", bundle: .module)
        }
        guard !entry.isComplete, let candidate = entry.candidate, isUnsized(candidate) else { return nil }
        return String(localized: "Resume needs the size from a search result; resume it from Search or delete it.",
                      bundle: .module)
    }

    /// Resuming an unsized model would finish a file nothing can judge before loading.
    private func isUnsized(_ candidate: Model) -> Bool {
        candidate.approximateSizeMB <= 0
    }

    // MARK: Disk

    private func delete(_ entry: DownloadedEntry) {
        do {
            if let candidate = entry.candidate {
                if entry.isLeftover {
                    for partial in entry.partialFiles { try center.deleteLeftover(partial, of: candidate) }
                } else {
                    try center.delete(candidate)
                }
            } else if let model = entry.file.flatMap({ Model.from(.localFile($0)) }) {
                try center.deleteInstalled(model, extraFolders: extraFolders)
            } else {
                return
            }
            notice = String(localized: "Deleted \(entry.title), freed \(ByteText.text(entry.sizeBytes)).", bundle: .module)
        } catch {
            notice = String(localized: "Could not delete \(entry.title): \(error.localizedDescription)", bundle: .module)
        }
    }

    private func refresh() {
        freeBytes = ModelDownloads.availableDiskBytes()
        let modelsRoots = DownloadedModels.modelsDirectories.map { $0.diskIndependentFileURL.path + "/" }
        let found = DownloadedModels.attachPartials(DownloadedModels.partialFiles(), to: DownloadedModels.scan())
        let finished = (found.files + extraFolders.flatMap { DownloadedModels.incompleteSplits(in: $0) })
            .map(Self.finishedEntry)
        let paused = found.others.compactMap { partials in
            modelsRoots.first { partials[0].diskIndependentFileURL.path.hasPrefix($0) }
                .flatMap { Self.partialEntry(partials, modelsRoot: $0) }
        }
        let snapshots = DownloadedModels.scanSnapshots().map(Self.snapshotEntry)
        entries = (finished + paused + snapshots)
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    private static func finishedEntry(_ file: DownloadedGGUF) -> DownloadedEntry {
        DownloadedEntry(id: file.id, title: file.displayName, formatLabel: "GGUF", detail: file.filename,
                        sizeBytes: file.sizeBytes, isComplete: file.isComplete,
                        candidate: file.modelFilename.flatMap { ggufModel(repoID: file.repoID, filename: $0) },
                        partialFiles: file.partials, file: file.fileURL, missingPart: file.firstMissingPart)
    }

    /// `<models>/<org>/<repo>/<file>.gguf.partial`, or one in an app downloads folder that recorded its repo;
    /// anything else is not one of ours. `partials` are one model's: more than one for a split.
    private static func partialEntry(_ partials: [URL], modelsRoot: String) -> DownloadedEntry? {
        let partial = partials[0]
        let relative = partial.diskIndependentFileURL.path.dropFirst(modelsRoot.count).split(separator: "/")
        let folders = relative.dropLast().map(String.init)
        guard let repoID = DownloadedModels.recordedRepoID(of: partial)
                ?? (folders.count == 2 ? folders.joined(separator: "/") : nil),
              let repoName = repoID.split(separator: "/").last, repoID.split(separator: "/").count == 2 else { return nil }
        let filename = DownloadedModels.loadableFile(for: partial).lastPathComponent
        let size = partials.compactMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize }.reduce(0, +)
        let candidate = ggufModel(repoID: repoID, filename: filename)
        return DownloadedEntry(id: partial.path, title: "\(repoName) · \(filename)", formatLabel: "GGUF",
                               detail: filename, sizeBytes: Int64(size), isComplete: false, candidate: candidate,
                               partialFiles: partials, isLeftover: candidate?.isDownloaded == true)
    }

    private static func snapshotEntry(_ snapshot: DownloadedSnapshot) -> DownloadedEntry {
        DownloadedEntry(id: snapshot.id, title: snapshot.repoID, formatLabel: "MLX", detail: "snapshots/main",
                        sizeBytes: snapshot.sizeBytes, isComplete: snapshot.isComplete,
                        candidate: mlxModel(repoID: snapshot.repoID))
    }

    /// The search record, else a registry entry for the same file (catalog downloads are sized), else an unsized
    /// model that can only be deleted.
    private static func ggufModel(repoID: String, filename: String) -> Model? {
        DownloadRecords.standard.model(repoID: repoID, ggufFilename: filename)
            ?? ModelRegistry.shared.models.first {
                $0.format == .gguf && $0.repoID == repoID && $0.ggufFilename == filename && $0.localFileURL == nil
            }
            ?? Model.fromURL("https://huggingface.co/\(repoID)/resolve/main/\(filename)")
    }

    private static func mlxModel(repoID: String) -> Model? {
        DownloadRecords.standard.model(repoID: repoID, ggufFilename: nil)
            ?? ModelRegistry.shared.models.first { $0.format == .mlx && $0.repoID == repoID }
            ?? unsizedMLX(repoID)
    }

    /// Enough to delete an MLX snapshot downloaded before it was recorded; size 0 disables Try it and Resume.
    private static func unsizedMLX(_ repoID: String) -> Model? {
        CatalogEntry(id: repoID, repoID: repoID, displayName: repoID, modelCategory: .text, weightFormat: .mlx,
                     approximateSizeMB: 0, isUncensored: false, ggufFilename: nil, numLayers: 0, kvHeads: 0,
                     headDim: 0, maxContextLength: nil).decodedModel()
    }
}
