import SwiftUI
import TonamoxCore

/// Download controls for a repo the checker rated runnable: quant choice, size and free space, progress,
/// Cancel/Resume, errors and Try it.
struct HFDownloadSection: View {
    let result: CompatibilityReport
    let suggestion: CatalogEntry
    @Binding var showsToken: Bool
    @Binding var trial: Model?

    @State private var quantID: String?
    @State private var pendingPlan: DownloadPlan?
    @State private var planError: String?
    @State private var planIsGated = false
    @State private var freeBytes: Int64?
    @State private var deleteError: String?
    @State private var confirmsCancel = false
    /// Bumped by «Check again» to fetch the plan once more after it failed.
    @State private var planAttempt = 0

    private var center: ModelDownloadCenter { .shared }

    var body: some View {
        Section {
            if isGGUF {
                quantPicker
            }
            if let candidate {
                status(for: candidate)
                controls(for: candidate)
            } else {
                Text("No version (quantization) fits this device.", bundle: .module)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Download", bundle: .module)
        } footer: {
            footer
        }
        .onAppear { quantID = quantID ?? defaultQuantID }
        .task(id: planKey) { await refreshPlan() }
    }

    // MARK: Model

    private var isGGUF: Bool { suggestion.weightFormat == .gguf }

    /// Incomplete splits and subfolders are not offered; the sidecar check needs the whole list, so it runs before the
    /// filter.
    private var quantChoices: [QuantFit] { QuantFit.downloadChoices(in: result.quantFits) }

    private var defaultQuantID: String? {
        let suggested = quantChoices.first { $0.option.firstPath == suggestion.ggufFilename }
        return (suggested ?? QuantFit.recommended(in: quantChoices))?.id
    }

    private var candidate: Model? {
        guard isGGUF else { return suggestion.decodedModel() }
        guard let choice = quantChoices.first(where: { $0.id == quantID }) else { return nil }
        return suggestion.replacingQuant(choice.option)?.decodedModel()
    }

    /// Also re-plans when the token sheet closes, so a saved token clears a gated error.
    private var planKey: String {
        "\(candidate?.id ?? "-")#\(center.revision)#\(showsToken)#\(planAttempt)"
    }

    // MARK: Views

    @ViewBuilder private var quantPicker: some View {
        if !quantChoices.isEmpty {
            Picker(String(localized: "Version (quantization)", bundle: .module), selection: $quantID) {
                ForEach(quantChoices) { choice in
                    Text(verbatim: "\(choice.option.variant ?? choice.option.firstPath) · "
                         + ByteText.text(choice.option.totalBytes))
                        .tag(Optional(choice.id))
                }
            }
            .disabled(center.isBusy)
        }
    }

    /// Read by file, so a download this file got under another model id (catalog entry or search result) shows here.
    @ViewBuilder private func status(for candidate: Model) -> some View {
        switch center.status(of: candidate) {
        case .downloading(let done, let total):
            VStack(alignment: .leading, spacing: 6) {
                if total > 0 {
                    ProgressView(value: Double(done), total: Double(total))
                    Text("\(ByteText.text(done)) of \(ByteText.text(total))", bundle: .module)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    ProgressView(String(localized: "Preparing…", bundle: .module))
                }
            }
            .accessibilityElement(children: .combine)
        case .failed(let message, _):
            errorText(message, gated: message == DownloadMessages.gated)
        case .downloaded:
            downloaded(candidate)
        case .paused, .notDownloaded:
            if let planError {
                errorText(planError, gated: planIsGated)
            } else if let pendingPlan {
                Text(sizeLine(pendingPlan, resumes: resumes(candidate)))
                    .font(.callout.monospacedDigit())
            } else {
                ProgressView(String(localized: "Checking size…", bundle: .module))
            }
        }
        if let deleteError {
            Label(deleteError, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
        }
    }

    @ViewBuilder private func downloaded(_ candidate: Model) -> some View {
        Label(String(localized: "Downloaded.", bundle: .module), systemImage: "checkmark.circle.fill")
            .foregroundStyle(.green)
        if let file = candidate.resolvedFileURL {
            Text(file.path)
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        let blocker = RunBlocker.check(candidate, requiresSize: true)
        Button(String(localized: "Try it", bundle: .module), systemImage: "play.circle") { trial = candidate }
            .disabled(blocker != nil)
        if let blocker {
            Text(blocker.explanation)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func controls(for candidate: Model) -> some View {
        let status = center.status(of: candidate)
        if status.isTransferring, !center.runsDownload(of: candidate) {
            Text("This file is downloading elsewhere in the app.", bundle: .module)
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if status.isTransferring {
            Button(String(localized: "Pause", bundle: .module), systemImage: "pause.circle") { center.pause() }
            Button(String(localized: "Cancel", bundle: .module), systemImage: "stop.circle", role: .destructive) {
                confirmsCancel = true
            }
            .confirmationDialog(String(localized: "Cancel the download?", bundle: .module), isPresented: $confirmsCancel,
                                titleVisibility: .visible) {
                Button(String(localized: "Discard download", bundle: .module), role: .destructive) {
                    do { try center.cancel(candidate) } catch { deleteError = error.localizedDescription }
                }
            } message: {
                Text(DownloadMessages.cancelNote(for: candidate))
            }
        } else if status != .downloaded {
            if planError != nil {
                Button(String(localized: "Check again", bundle: .module), systemImage: "arrow.clockwise") {
                    planAttempt += 1
                }
            }
            let resumes = resumes(candidate)
            let elsewhere = center.isWritingElsewhere(candidate)
            Button(resumes ? String(localized: "Resume download", bundle: .module) : String(localized: "Download", bundle: .module),
                   systemImage: "arrow.down.circle") {
                deleteError = nil
                center.start(candidate, records: true)
            }
            .disabled(center.isBusy || elsewhere || pendingPlan == nil)
            if elsewhere {
                Text("This file is downloading elsewhere in the app.", bundle: .module)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if center.isBusy {
                Text("Another download is running.", bundle: .module)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if resumes {
                Button(String(localized: "Delete partial download", bundle: .module), systemImage: "trash", role: .destructive) {
                    deletePartial(candidate)
                }
                .disabled(center.isBusy || elsewhere)
            }
        }
    }

    private func errorText(_ message: String, gated: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(message, systemImage: gated ? "lock.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(gated ? Color.orange : Color.red)
            if gated {
                Button(String(localized: "Add a token", bundle: .module), systemImage: "key") { showsToken = true }
                if let url = result.huggingFaceURL {
                    Link(String(localized: "Accept the license on huggingface.co", bundle: .module), destination: url)
                }
            }
        }
        // Two controls in one Form row: borderless keeps each tappable on its own.
        .buttonStyle(.borderless)
    }

    @ViewBuilder private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !isGGUF {
                Text("Fetches config, tokenizer and safetensors from main only.", bundle: .module)
            }
            #if targetEnvironment(simulator)
            if !isGGUF {
                Text("MLX can't run on the Simulator; it needs a device.", bundle: .module)
            }
            #endif
            Text("Downloads stop if the app stays in the background; Resume continues from the partial file.", bundle: .module)
        }
    }

    /// Finished parts of a split that a cancel kept are not a download to resume.
    private func resumes(_ candidate: Model) -> Bool {
        (pendingPlan?.bytesOnDisk ?? 0) > 0 && center.status(of: candidate).canResume
    }

    private func sizeLine(_ plan: DownloadPlan, resumes: Bool) -> String {
        let total = ByteText.text(plan.totalBytes)
        let line = resumes
            ? String(localized: "Resume (\(ByteText.text(plan.bytesOnDisk)) of \(total) on disk)", bundle: .module)
            : String(localized: "Download \(ByteText.text(plan.remainingBytes))", bundle: .module)
        return freeBytes.map { String(localized: "\(line) · \(ByteText.text($0)) free", bundle: .module) } ?? line
    }

    /// A cancel, not a delete: parts of a split that were complete before this download stay.
    private func deletePartial(_ candidate: Model) {
        do {
            try center.cancel(candidate)
            deleteError = nil
        } catch {
            deleteError = error.localizedDescription
        }
    }

    // MARK: Plan

    private func refreshPlan() async {
        pendingPlan = nil
        planError = nil
        planIsGated = false
        freeBytes = ModelDownloads.availableDiskBytes()
        guard let candidate, !candidate.isDownloaded else { return }
        do {
            pendingPlan = try await ModelDownloads.plan(for: candidate)
        } catch is CancellationError {
            return
        } catch {
            planError = DownloadMessages.text(for: error)
            planIsGated = DownloadMessages.isGated(error)
        }
    }
}
