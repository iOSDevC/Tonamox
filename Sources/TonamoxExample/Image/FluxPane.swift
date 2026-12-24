#if os(macOS)
import SwiftUI
import TonamoxImageGen
import UniformTypeIdentifiers

// MARK: - FluxPane
//
// FLUX through mflux. Two assisted steps, because it has two real prerequisites the way LM Studio / Bionic surface
// them:
//   1. Install mflux (button runs `uv tool install mflux`, output visible).
//   2. Pick a model — default to an UNGATED pre-quantized repo so nothing needs an HF login.

struct FluxPane: View {
    @Bindable var state: FluxState
    let history: ImageHistoryModel
    @State private var showingLoRAImporter = false
    @State private var showingSearch = false

    var body: some View {
        ScrollViewReader { proxy in
            form.revealsNotice(state.notice, with: proxy)
        }
        .fileImporter(isPresented: $showingLoRAImporter,
                      allowedContentTypes: safetensorsTypes, allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                state.inputs.loras += urls.map { LoRA(url: $0) }
            }
        }
        .sheet(isPresented: $showingSearch) {
            ModelSearchSheet { repoID, base in
                state.inputs.model = repoID
                if let base { state.inputs.baseModel = base }
            }
        }
    }

    private var form: some View {
        Form {
            engineSection
            if let notice = state.notice {
                NoticeSection(message: notice) { state.notice = nil }
            }
            if state.isEngineReady {
                Group {
                    modelSection
                    promptSection
                    loraSection
                    optionsSection
                }
                .disabled(state.isGenerating)
                generateSection
            }
            FailureSection(problem: state.failure)
            ImageHistorySection(model: history)
        }
        .formStyle(.grouped)
    }

    // MARK: engine status + assisted install

    private var engineSection: some View {
        Section("Engine") {
            if state.isEngineReady {
                Label("mflux is ready", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
            } else {
                Label("mflux is not installed", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("Runs `\(MFluxEngine.installHint)`. Needs [uv](https://docs.astral.sh/uv/) on your PATH.")
                    .font(.caption).foregroundStyle(.secondary)
                Button {
                    Task { await state.installMflux() }
                } label: {
                    if state.isInstalling {
                        ProgressView().controlSize(.small).accessibilityLabel("Installing mflux")
                    } else {
                        Label("Install mflux", systemImage: "arrow.down.circle")
                    }
                }
                .disabled(state.isInstalling)
                if !state.installLog.isEmpty {
                    Text(state.installLog).font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary).textSelection(.enabled).lineLimit(6)
                }
            }
        }
    }

    private var modelSection: some View {
        Section("Model") {
            TextField("HF repo or alias", text: $state.inputs.model)
            Picker("Architecture", selection: $state.inputs.baseModel) {
                Text("schnell (fast)").tag("schnell")
                Text("dev (quality)").tag("dev")
            }
            Button {
                showingSearch = true
            } label: { Label("Search HuggingFace…", systemImage: "magnifyingglass") }
            Text("Default is an ungated pre-quantized repo — no HuggingFace login needed. "
                 + "The `schnell`/`dev` aliases pull black-forest-labs' gated repos and require auth.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var promptSection: some View {
        Section("Prompt") {
            TextField("Describe the image", text: $state.inputs.prompt, axis: .vertical).lineLimit(2...6)
        }
    }

    private var loraSection: some View {
        Section("LoRA (.safetensors)") {
            Button {
                showingLoRAImporter = true
            } label: { Label("Add LoRA…", systemImage: "plus.circle") }
            ForEach(state.inputs.loras.indices, id: \.self) { index in
                loraRow(index)
            }
            if state.inputs.loras.isEmpty {
                Text("No LoRA — the base model runs unmodified.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func loraRow(_ index: Int) -> some View {
        let lora = state.inputs.loras[index]
        let name = lora.url.lastPathComponent
        let scale = Double(lora.scale).formatted(.number.precision(.fractionLength(2)))
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(verbatim: name).font(.callout).lineLimit(1)
                Spacer()
                Button(role: .destructive) { state.inputs.loras.remove(at: index) } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove \(name)")
            }
            HStack {
                Text("scale").font(.caption).foregroundStyle(.secondary)
                Slider(value: loraScale(index), in: 0...2)
                    .accessibilityLabel("Scale of \(name)")
                    .accessibilityValue(scale)
                Text(verbatim: scale).font(.caption.monospacedDigit()).frame(width: 40)
            }
        }
    }

    /// Checked, because a removed row can still read its binding once.
    private func loraScale(_ index: Int) -> Binding<Double> {
        Binding {
            state.inputs.loras.indices.contains(index) ? Double(state.inputs.loras[index].scale) : 1
        } set: {
            if state.inputs.loras.indices.contains(index) { state.inputs.loras[index].scale = Float($0) }
        }
    }

    private var optionsSection: some View {
        Section("Options") {
            Stepper("Steps: \(state.inputs.steps)", value: $state.inputs.steps, in: 1...50)
            sideStepper("Width", value: $state.inputs.width)
            sideStepper("Height", value: $state.inputs.height)
            TextField("Seed (blank = random)", text: $state.inputs.seedText)
            Toggle("Low-RAM mode (slower, smaller peak)", isOn: $state.inputs.lowRAM)
        }
    }

    private func sideStepper(_ name: String, value: Binding<Int>) -> some View {
        Stepper(value: value, in: FluxInputs.sideRange, step: FluxInputs.sideStep) {
            Text(verbatim: "\(name): \(value.wrappedValue) px")
        }
    }

    private var generateSection: some View {
        Section {
            if state.isGenerating {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(verbatim: state.phaseText)
                }
                Button("Cancel", role: .cancel) { state.cancel() }
                    .disabled(state.isStopping)
                Text("First run downloads the model (several GB) — this can take minutes.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Button {
                    state.generate()
                } label: {
                    Label("Generate", systemImage: "wand.and.stars")
                }
                .disabled(!state.canGenerate)
                if !state.phaseText.isEmpty {
                    Text(verbatim: state.phaseText).font(.caption).foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private var safetensorsTypes: [UTType] {
        [UTType(filenameExtension: "safetensors") ?? .data]
    }
}
#endif
