import SwiftUI
import TonamoxCore
import TonamoxImageGen

// MARK: - ImageModelFinderSheet
//
// Finds Core ML Stable Diffusion repos on Hugging Face and judges each for this device with
// TonamoxImageGen/CoreMLDiffusionInspector: a listing and one ~4 KB metadata.json per folder, no weights.
// "Use" adds the chosen folder to the Image tab's picker and starts its download (not in the Simulator).
// A pasted owner/repo or repository URL can be inspected directly, whether or not the search lists it.

struct ImageModelFinderSheet: View {
    let state: ImageGenState
    @State private var browser = ImageModelFinderVM()
    @State private var hasSearched = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Search (e.g. dreamshaper, sd-turbo)", text: $browser.query)
                            .onSubmit { browser.search() }
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            #endif
                        if browser.isSearching { ProgressView().controlSize(.small) }
                    }
                    Toggle("Compatible only", isOn: $browser.onlyCompatible)
                    if let error = browser.error {
                        Label(error, systemImage: "xmark.octagon").foregroundStyle(.red).font(.callout)
                    }
                    if browser.isPaused {
                        RateLimitNotice(phase: browser.pause.phase) { browser.tryAgain() }
                    }
                } footer: {
                    Text("Searching sends your text to huggingface.co. Verdicts are for \(browser.target.displayName), "
                         + "budget \(browser.target.budgetText).")
                }
                if let repoID = browser.pastedRepoID {
                    Section {
                        NavigationLink(value: repoID) {
                            Label("Inspect \(repoID)", systemImage: "doc.text.magnifyingglass")
                        }
                    }
                }
                if browser.showsSuggestions { ImageModelSuggestionSections(browser: browser) }
                resultSections
            }
            .navigationTitle("Hugging Face image models")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationDestination(for: String.self) { id in
                ImageModelVariantsView(report: browser.reports[id], failure: browser.failures[id],
                                       pause: browser.pause, onRetry: browser.tryAgain,
                                       onInspectAgain: { Task { await browser.inspectAgain(id) } },
                                       downloadNote: downloadNote, onUse: adopt)
                .task(id: browser.pause.round) { await browser.loadReport(for: id) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
        // On the stack: the list also disappears for a pushed repo page, and coming back must not search again.
        .task {
            guard !hasSearched else { return }
            hasSearched = true
            browser.search()
        }
        .onDisappear { browser.stop() }
        .task(id: browser.pause) { await browser.retryAfterPause() }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 600)
        #endif
    }

    /// Grouped like the model search of Tonamox Remote: what runs without caveats comes first.
    @ViewBuilder private var resultSections: some View {
        let sections = browser.sections
        ForEach(sections, id: \.status) { section in
            Section {
                ForEach(section.matches) { hit in
                    NavigationLink(value: hit.id) {
                        ImageModelSearchRow(hit: hit, report: browser.reports[hit.id],
                                            failure: browser.failures[hit.id], isPaused: browser.isPaused)
                    }
                    .disabled(hit.candidateFolders.isEmpty)
                }
            } header: {
                Text(title(for: section.status, count: section.matches.count))
            } footer: {
                if section.status == sections.last?.status { hiddenResults }
            }
        }
        if sections.isEmpty {
            Section {
                if browser.hits.isEmpty && !browser.isSearching && browser.error == nil && !browser.isPaused {
                    Text("No Core ML Stable Diffusion repos found.").foregroundStyle(.secondary)
                }
            } footer: {
                hiddenResults
            }
        }
    }

    /// Says how many results "Compatible only" hides, so none vanishes silently.
    @ViewBuilder private var hiddenResults: some View {
        if browser.hiddenCount > 0 {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(browser.hiddenCount) hidden: they would not run here")
                Button("Show all") { browser.onlyCompatible = false }
                    .font(.footnote)
            }
        }
    }

    private func title(for status: CompatibilityVerdict?, count: Int) -> String {
        switch status {
        case .runnable: "Works here (\(count))"
        case .runnableWithCaveats: "Works with caveats (\(count))"
        case .notRunnable: "Won't run here (\(count))"
        case .unknown: "Could not check (\(count))"
        case nil: browser.isPaused ? "Not checked yet (\(count))" : "Checking (\(count))"
        }
    }

    /// What "Use" downloads, given what is already on this device.
    private func downloadNote(for variant: CoreMLDiffusionVariant) -> String {
        let size = ImageModelVariantsView.size(variant.folder.downloadBytes)
        guard let model = try? CoreMLDiffusionModel(variant: variant),
              let listed = state.availableModels.first(where: { $0.id == model.id }), state.isDownloaded(listed) else {
            return "Downloads about \(size) from huggingface.co (\(variant.repoID))."
        }
        if listed.revision == model.revision { return "Already on this device: the model is not downloaded again." }
        return "This is a newer version than the one on this device. It replaces that one and downloads about \(size) "
            + "again from huggingface.co (\(variant.repoID))."
    }

    private func adopt(_ variant: CoreMLDiffusionVariant) {
        do {
            state.adopt(try CoreMLDiffusionModel(variant: variant))
            dismiss()
        } catch {
            state.show(error)
            dismiss()
        }
    }
}

// MARK: - Rows and detail

/// Says that Hugging Face limits requests and when the search asks again, or offers "Try again".
private struct RateLimitNotice: View {
    let phase: HuggingFaceRequestPause.State
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                Text("Hugging Face limits how many requests it answers, and this network reached the limit.")
            } icon: {
                Image(systemName: "hourglass").foregroundStyle(.orange)
            }
            switch phase {
            case .open:
                EmptyView()
            case .waiting(let date, true):
                HStack(spacing: 4) {
                    Text("Trying again in")
                    Text(timerInterval: min(.now, date)...date, countsDown: true).monospacedDigit()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Trying again at \(date.formatted(date: .omitted, time: .shortened))")
            case .waiting:
                Text("Trying again in a few minutes.")
            case .stopped:
                Text("Wait a few minutes before trying again.")
                Button("Try again", action: retry).buttonStyle(.borderless)
            }
        }
        .font(.callout)
    }
}

/// The verdict for this device, or `pending` while there is none.
struct ImageModelVerdictLabel<Placeholder: View>: View {
    let report: CoreMLDiffusionRepoReport?
    let failure: String?
    @ViewBuilder let pending: Placeholder

    var body: some View {
        if let failure {
            Label(failure, systemImage: "questionmark.circle").foregroundStyle(.secondary)
        } else if let best = report?.recommended {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(best.verdict.label) · \(best.folder.path.isEmpty ? "(root)" : best.folder.path)")
                    if let reason = best.findings.first(where: { $0.level != .info }) {
                        Text(reason.title).foregroundStyle(Color.secondary)
                    }
                }
            } icon: {
                Image(systemName: best.verdict.systemImage)
            }
            .foregroundStyle(ImageModelSearchRow.color(best.verdict))
        } else if let reason = report?.unsupportedReason {
            Label("Won't run: \(reason)", systemImage: "xmark.octagon").foregroundStyle(.secondary)
        } else {
            pending.foregroundStyle(.secondary)
        }
    }
}

private struct ImageModelSearchRow: View {
    let hit: CoreMLDiffusionSearchHit
    let report: CoreMLDiffusionRepoReport?
    let failure: String?
    let isPaused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(hit.id).font(.callout.weight(.medium)).lineLimit(2)
            HStack(spacing: 8) {
                Label("\(hit.downloads)", systemImage: "arrow.down.circle")
                if hit.isGated { Label("Gated", systemImage: "lock") }
            }
            .font(.caption).foregroundStyle(.secondary)
            verdict.font(.caption)
        }
    }

    @ViewBuilder private var verdict: some View {
        if let reason = hit.unsupportedReason {
            Label(reason, systemImage: "xmark.octagon").foregroundStyle(.secondary)
        } else {
            ImageModelVerdictLabel(report: report, failure: failure) {
                if isPaused {
                    Label("Not checked yet", systemImage: "clock")
                } else {
                    Label("Checking…", systemImage: "hourglass")
                }
            }
        }
    }

    static func color(_ verdict: CompatibilityVerdict) -> Color {
        switch verdict {
        case .runnable: .green
        case .runnableWithCaveats: .orange
        case .notRunnable: .red
        case .unknown: .secondary
        }
    }
}

private struct ImageModelVariantsView: View {
    let report: CoreMLDiffusionRepoReport?
    let failure: String?
    let pause: HuggingFaceRequestPause
    let onRetry: () -> Void
    let onInspectAgain: () -> Void
    let downloadNote: (CoreMLDiffusionVariant) -> String
    let onUse: (CoreMLDiffusionVariant) -> Void
    @State private var pending: CoreMLDiffusionVariant?

    var body: some View {
        List {
            if let report {
                Section {
                    Text("Revision \(report.revision.prefix(12)) · downloads are pinned to it.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let reason = report.unsupportedReason {
                        Label(reason, systemImage: "xmark.octagon")
                    }
                }
                ForEach(report.variants) { variant in
                    variantSection(variant, isRecommended: variant.id == report.recommended?.id)
                }
            } else if let failure {
                Section {
                    Label(failure, systemImage: "xmark.octagon").foregroundStyle(.red)
                    Button("Try again", action: onInspectAgain)
                }
            } else if !pause.allowsRequests {
                RateLimitNotice(phase: pause.phase, retry: onRetry)
            } else {
                ProgressView("Inspecting…")
            }
        }
        .navigationTitle(report?.repoID ?? "Model")
        .alert("Use this model?", isPresented: isConfirming, presenting: pending) { variant in
            Button("Cancel", role: .cancel) {}
            Button("Use") { onUse(variant) }
        } message: { variant in
            Text("\(downloadNote(variant)) No account needed. License: \(variant.licenseName); read it on the model "
                 + "card. Prompts and images stay on this device.")
        }
    }

    private var isConfirming: Binding<Bool> {
        Binding { pending != nil } set: { if !$0 { pending = nil } }
    }

    private func variantSection(_ variant: CoreMLDiffusionVariant, isRecommended: Bool) -> some View {
        Section {
            Label(variant.verdict.label, systemImage: variant.verdict.systemImage)
                .foregroundStyle(ImageModelSearchRow.color(variant.verdict))
            Text(Self.facts(variant)).font(.caption).foregroundStyle(.secondary)
            ForEach(variant.findings) { finding in
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(finding.title).font(.callout)
                        Text(finding.detail).font(.caption).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: finding.level.systemImage)
                }
            }
            Link("License: \(variant.licenseName)", destination: variant.licenseURL).font(.caption)
            Button(Self.isBuiltIn(variant) ? "Use the built-in model" : "Use this model") { pending = variant }
                .disabled(!variant.verdict.isRunnable)
        } header: {
            Text((variant.folder.path.isEmpty ? "(repo root)" : variant.folder.path)
                 + (isRecommended ? " · recommended" : ""))
        }
    }

    private static func facts(_ variant: CoreMLDiffusionVariant) -> String {
        let side = variant.unet?.imageSide.map { "\($0)×\($0)" } ?? "size unknown"
        let compute = variant.preferredComputeUnits == .neuralEngine ? "Neural Engine" : "GPU"
        let fit = variant.fit?.label ?? "fit unknown"
        return "\(size(variant.folder.downloadBytes)) · \(side) · \(compute) · \(fit) · "
            + "\(variant.recommendedSteps) steps"
    }

    /// The built-in model's own folder, which adopting maps to the built-in model.
    private static func isBuiltIn(_ variant: CoreMLDiffusionVariant) -> Bool {
        (try? CoreMLDiffusionModel(variant: variant))?.isBuiltIn ?? false
    }

    static func size(_ bytes: Int64?) -> String {
        bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "unknown size"
    }
}

// MARK: - ImageModelFinderVM

@Observable
final class ImageModelFinderVM {
    var query = ""
    var onlyCompatible = true {
        didSet { showsUnsupported = !onlyCompatible }
    }
    /// The suggestions no engine here can run: folded under a count while the filter is on, one tap away.
    var showsUnsupported = false
    private(set) var isSearching = false
    private(set) var error: String?
    private(set) var hits: [CoreMLDiffusionSearchHit] = []
    /// repo id → report, once inspected.
    private(set) var reports: [String: CoreMLDiffusionRepoReport] = [:]
    private(set) var failures: [String: String] = [:]
    /// Closed while Hugging Face limits requests; the repos not inspected yet wait for its next round.
    private(set) var pause = HuggingFaceRequestPause()
    /// Measured once; in the Simulator this is the Mac's memory, so fit verdicts there mean little.
    let target = DevicePreset.thisDevice()
    private static let parallelInspections = 4
    private let inspector = CoreMLDiffusionInspector()
    private var searchTask: Task<Void, Never>?
    private var inspections: [String: Task<Void, Never>] = [:]
    private var waiting: [String] = []
    /// The last search itself was limited, so resuming repeats it.
    private var needsSearch = false

    var isPaused: Bool { !pause.allowsRequests }

    /// The query as a repo id, when it is `owner/repo` or a Hugging Face repository URL.
    var pastedRepoID: String? {
        ModelCompatibilityChecker.repoID(from: query)
    }

    var sections: [(status: CompatibilityVerdict?, matches: [CoreMLDiffusionSearchHit])] {
        CompatibilityVerdict.sections(of: visibleHits, verdict: verdict)
    }

    /// Only before anything is typed. They ask Hugging Face nothing: a row's page does, once it is opened.
    var showsSuggestions: Bool { query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var hiddenCount: Int { listedHits.count - visibleHits.count }

    /// The results without the suggested repos while those are on screen, so none is listed twice.
    private var listedHits: [CoreMLDiffusionSearchHit] {
        showsSuggestions ? ImageModelSuggestion.removingSuggested(from: hits) : hits
    }

    /// "Compatible only" hides just the repos known not to run here.
    private var visibleHits: [CoreMLDiffusionSearchHit] {
        onlyCompatible ? listedHits.filter { verdict($0) != .notRunnable } : listedHits
    }

    private func verdict(_ hit: CoreMLDiffusionSearchHit) -> CompatibilityVerdict? {
        hit.verdict(report: reports[hit.id], inspectionFailed: failures[hit.id] != nil)
    }

    func search() {
        // The repos a pause left pending belong to the old results.
        if isPaused { hits = [] }
        pause.restart()
        runSearch()
    }

    /// Asks again after the automatic retry was limited too.
    func tryAgain() {
        pause.restart()
        resumeWork()
    }

    /// Waits for the reset, then retries once by itself. The sheet's task runs it, so closing the sheet cancels it.
    func retryAfterPause() async {
        while let date = pause.retryDate {
            do {
                try await Task.sleep(for: .seconds(max(date.timeIntervalSinceNow, 0)))
            } catch {
                return
            }
            if pause.resume(now: .now) { resumeWork() }
        }
    }

    private func resumeWork() {
        guard !needsSearch else { return runSearch() }
        // A search in flight inspects its own results.
        guard !isSearching else { return }
        let found = hits
        searchTask?.cancel()
        searchTask = Task { await inspectAll(found) }
    }

    /// Cancels the search in flight, so an older query never overwrites a newer one.
    private func runSearch() {
        searchTask?.cancel()
        error = nil
        failures = [:]
        needsSearch = false
        isSearching = true
        let text = query
        searchTask = Task {
            do {
                let found = try await inspector.search(text)
                guard !Task.isCancelled else { return }
                hits = found
                isSearching = false
                await inspectAll(found)
            } catch CoreMLDiffusionModelError.rateLimited(let wait) {
                guard !Task.isCancelled else { return }
                hits = []
                isSearching = false
                needsSearch = true
                // Nothing else repeats the latest search, so its 429 counts whatever round it started in.
                stopAsking(startedIn: pause.round, retryAfter: wait)
            } catch {
                guard !Task.isCancelled else { return }
                self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                hits = []
                isSearching = false
            }
        }
    }

    private func stopAsking(startedIn round: Int, retryAfter wait: TimeInterval?) {
        pause.recordRateLimit(startedIn: round, retryAfter: wait, now: .now)
        guard isPaused else { return }
        inspections.values.forEach { $0.cancel() }
        inspections = [:]
    }

    func stop() {
        searchTask?.cancel()
        inspections.values.forEach { $0.cancel() }
    }

    /// Every result, not only the rows on screen: a repo that runs would otherwise stay out of the first section until
    /// someone scrolls to it.
    private func inspectAll(_ found: [CoreMLDiffusionSearchHit]) async {
        waiting = found.filter { verdict($0) == nil }.map(\.id)
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<Self.parallelInspections {
                group.addTask { await self.inspectWaiting() }
            }
        }
    }

    private func inspectWaiting() async {
        while !Task.isCancelled, !isPaused, !waiting.isEmpty {
            await loadReport(for: waiting.removeFirst())
        }
    }

    /// The list and a repo's page share one inspection, which outlives the page.
    func loadReport(for repoID: String) async {
        guard reports[repoID] == nil, failures[repoID] == nil, !isPaused else { return }
        let inspection = inspections[repoID] ?? Task { await inspect(repoID) }
        inspections[repoID] = inspection
        await inspection.value
    }

    /// Only a new search clears the failures, so a repo's page clears its own to retry.
    func inspectAgain(_ repoID: String) async {
        failures[repoID] = nil
        await loadReport(for: repoID)
    }

    private func inspect(_ repoID: String) async {
        let round = pause.round
        defer { if round == pause.round { inspections[repoID] = nil } }
        do {
            reports[repoID] = try await inspector.inspect(repoID, on: target)
        } catch is CancellationError {
            return
        } catch CoreMLDiffusionModelError.rateLimited(let wait) {
            stopAsking(startedIn: round, retryAfter: wait)
        } catch {
            let localized = error as? LocalizedError
            failures[repoID] = [localized?.errorDescription, localized?.recoverySuggestion]
                .compactMap { $0 }.joined(separator: " ")
        }
    }
}
