import SwiftUI
import TonamoxCore
import TonamoxImageGen

// MARK: - OnDeviceImageGenView
//
// Text or a start picture to an image on this device, with Core ML Stable Diffusion
// (TonamoxImageGen/CoreMLDiffusionEngine).
// The built-in SD 2.1 base, or a Core ML folder adopted from Hugging Face (ImageModelFinderSheet).
// Only search, inspection and the downloads touch the network; prompts and images stay on the device.

struct OnDeviceImageGenView: View {
    @Bindable var state: ImageGenState
    @State private var confirmingDownload = false
    @State private var confirmingDelete = false
    @State private var showsAdvanced = ImageGenState.isPreview
    @State private var showsFinder = false

    var body: some View {
        ScrollViewReader { proxy in
            form.revealsNotice(state.notice, with: proxy)
        }
        .onAppear { state.refreshDisk() }
        .alert("Download the image model?", isPresented: $confirmingDownload) {
            Button("Cancel", role: .cancel) {}
            Button("Download") { state.startDownload() }
        } message: {
            Text("About \(downloadSize) from huggingface.co (\(state.selectedModel.repoID)). No account needed. "
                 + "License: \(state.selectedModel.licenseName), which may restrict some uses; read it on the "
                 + "model card.")
        }
        .sheet(isPresented: $showsFinder) { ImageModelFinderSheet(state: state) }
    }

    private var form: some View {
        Form {
            modelSection
            if let notice = state.notice {
                NoticeSection(message: notice, generateAgain: repeatAction(for: notice)) { state.notice = nil }
            }
            if state.isDownloaded && state.unavailability == nil {
                PromptSection(state: state)
                StartPictureSection(state: state)
                captionSection
                advancedSection
                generateSection
            }
            FailureSection(problem: state.failure)
            ImageHistorySection(model: state.history)
        }
        .formStyle(.grouped)
    }

    private func repeatAction(for notice: StudioNotice) -> (() -> Void)? {
        notice.interruptedRun == nil ? nil : { state.repeatInterruptedRun() }
    }

    // MARK: Model card

    private var modelSection: some View {
        Section("Model") {
            Picker("Model", selection: modelSelection) {
                ForEach(state.availableModels) { model in
                    Text("\(state.title(for: model)) · \(state.isDownloaded(model) ? "Ready" : "Not downloaded")")
                        .tag(model.id)
                }
            }
            .disabled(!state.canChangeModel)
            VStack(alignment: .leading, spacing: 4) {
                Text(modelCaption).font(.caption).foregroundStyle(.secondary)
                Link("License: \(state.selectedModel.licenseName)", destination: state.selectedModel.licenseURL)
                    .font(.caption)
            }
            Button {
                showsFinder = true
            } label: {
                Label("Find on Hugging Face…", systemImage: "magnifyingglass")
            }
            .disabled(!state.canChangeModel)
            Label("Runs on this device. Your prompts and images never leave it.", systemImage: "lock.shield")
                .font(.callout)
            downloadControls
        }
    }

    private var modelSelection: Binding<String> {
        Binding {
            state.selectedModel.id
        } set: { id in
            if let model = state.availableModels.first(where: { $0.id == id }) { state.select(model) }
        }
    }

    /// Side, size, compute unit and where it comes from.
    private var modelCaption: String {
        let model = state.selectedModel
        let compute = model.preferredComputeUnits == .neuralEngine ? "Neural Engine" : "GPU"
        let origin = model.isBuiltIn ? "built in" : "\(model.repoID) · \(model.folder)"
        return "\(model.imageSide)×\(model.imageSide) · \(downloadSize) · \(compute) · \(origin)"
    }

    private var downloadSize: String {
        ByteCountFormatter.string(fromByteCount: state.selectedModel.approximateDownloadBytes, countStyle: .file)
    }

    @ViewBuilder private var downloadControls: some View {
        if let unavailability = state.unavailability {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(unavailability.errorDescription ?? "")
                    if let recovery = unavailability.recoverySuggestion {
                        Text(recovery).font(.caption)
                    }
                }
            } icon: {
                Image(systemName: "slash.circle")
            }
            .foregroundStyle(.orange)
            if state.isDownloaded || !state.selectedModel.isBuiltIn { deleteButton }
        } else if state.isDownloading {
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: Double(state.downloadedBytes), total: Double(max(state.downloadTotal, 1)))
                Text("\(ByteCountFormatter.string(fromByteCount: state.downloadedBytes, countStyle: .file)) of "
                     + "\(ByteCountFormatter.string(fromByteCount: state.downloadTotal, countStyle: .file))")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Button("Cancel download", role: .cancel) { state.cancelDownload() }
            Text("The partial download is kept; Download resumes it.")
                .font(.caption).foregroundStyle(.secondary)
        } else if state.isDownloaded {
            HStack {
                Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                Spacer()
                deleteButton
            }
        } else {
            Button {
                confirmingDownload = true
            } label: {
                Label("Download…", systemImage: "arrow.down.circle")
            }
            if let free = state.freeDiskBytes {
                Text("\(ByteCountFormatter.string(fromByteCount: free, countStyle: .file)) free on this device.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !state.selectedModel.isBuiltIn { deleteButton }
        }
    }

    /// "Remove" for a Hugging Face model that is not (fully) downloaded, so its record and partial files can go too.
    private var deleteButton: some View {
        let action = state.isDownloaded ? "Delete" : "Remove"
        return Button(action, role: .destructive) { confirmingDelete = true }
            .disabled(state.isGenerating || state.isDownloadingEncoder)
            .confirmationDialog("\(action) \(state.title(for: state.selectedModel))?", isPresented: $confirmingDelete,
                                titleVisibility: .visible) {
                Button(action, role: .destructive) { Task { await state.deleteModel() } }
            } message: {
                Text(deleteMessage)
            }
    }

    private var deleteMessage: String {
        let cache = " Core ML may keep a compiled copy in the app's caches until the system clears them."
        if !state.isDownloaded {
            return "Removes it from the list and deletes any partial download; the built-in model is selected."
        }
        return state.selectedModel.isBuiltIn
            ? "Frees the \(downloadSize) download. Generating images again needs the full download." + cache
            : "Frees the \(downloadSize) download and removes it from the list; the built-in model is selected." + cache
    }

    // MARK: Text on the picture

    private var captionSection: some View {
        Section("Text on the picture") {
            CaptionField(text: $state.inputs.caption, width: state.selectedModel.imageSide,
                         height: state.selectedModel.imageSide)
            Text("The app writes it very small in the bottom right corner once the image is finished. The model never "
                 + "gets it. You can change it later from the image.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: Advanced

    private var advancedSection: some View {
        Section {
            DisclosureGroup("Advanced", isExpanded: $showsAdvanced) {
                negativePromptField
                Stepper("Steps: \(state.inputs.steps)", value: $state.inputs.steps, in: 1...50)
                Stepper("Guidance: \(ImageHistoryRecord.guidanceText(state.inputs.guidance))",
                        value: $state.inputs.guidance, in: 1...20, step: 0.5)
                seedField
                Stepper("Images per run: \(state.inputs.imageCount)", value: $state.inputs.imageCount, in: 1...4)
                Picker("Compute", selection: $state.computeUnits) {
                    Text("Neural Engine").tag(DiffusionComputeUnits.neuralEngine)
                    Text("GPU").tag(DiffusionComputeUnits.gpu)
                }
                .disabled(state.isGenerating)
                Picker("Memory", selection: $state.memoryMode) {
                    Text("Automatic").tag(DiffusionMemoryMode.automatic)
                    Text("Keep model loaded").tag(DiffusionMemoryMode.resident)
                    Text("Low memory").tag(DiffusionMemoryMode.lowMemory)
                }
                .disabled(state.isGenerating)
                Text("Keep model loaded makes repeat runs faster but holds about 2 GB; low memory loads each "
                     + "stage on demand.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var negativePromptField: some View {
        TextField("Negative prompt (what to avoid)", text: $state.inputs.negativePrompt, axis: .vertical)
            .lineLimit(1...3)
        if state.inputs.ignoresNegativePrompt {
            Label("At guidance 1.0 the negative prompt has no effect.", systemImage: "info.circle")
                .font(.caption).foregroundStyle(.secondary)
        } else if !state.inputs.negativePrompt.isEmpty {
            PromptLengthNote(text: state.inputs.negativePrompt, subject: "The negative prompt",
                             model: state.selectedModel)
        }
    }

    @ViewBuilder private var seedField: some View {
        #if os(iOS)
        TextField("Seed (blank = random)", text: $state.inputs.seedText)
            .keyboardType(.numberPad)
        #else
        TextField("Seed (blank = random)", text: $state.inputs.seedText)
        #endif
    }

    // MARK: Generate

    /// The seed field is inside Advanced, which is closed by default.
    private func fixedSeedNote(_ seed: UInt32) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "Seed \(seed): the same settings make the same image again.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Use a random seed") { state.inputs.seedText = "" }
                .buttonStyle(.borderless)
                .frame(minHeight: ChipMetrics.minimumHeight)
        }
    }

    /// A bar would stay empty the whole time, so the clock shows that it is still working.
    private func preparingRow(since: Date) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Preparing the model")
            Spacer()
            Text(since, style: .timer).monospacedDigit().foregroundStyle(.secondary)
        }
    }

    private var generateSection: some View {
        Section {
            if state.isGenerating {
                VStack(alignment: .leading, spacing: 6) {
                    if let since = state.preparingSince {
                        preparingRow(since: since)
                    } else {
                        ProgressView(value: state.stepFraction).accessibilityLabel("Image progress")
                    }
                    Text(state.phaseText).font(.caption).foregroundStyle(.secondary)
                }
                Button("Cancel", role: .cancel) { state.cancelGeneration() }
            } else {
                Button {
                    state.generate()
                } label: {
                    Label("Generate", systemImage: "wand.and.stars")
                }
                .disabled(!state.canGenerate)
                if let seed = state.inputs.fixedSeed { fixedSeedNote(seed) }
                if let problem = state.startPictureProblem {
                    Label(problem, systemImage: "info.circle").font(.callout)
                }
                if !state.phaseText.isEmpty {
                    Text(state.phaseText).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            Text("Generating unloads the chat model first to free memory.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
