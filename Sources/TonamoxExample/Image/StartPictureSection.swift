import SwiftUI
import TonamoxCore
import TonamoxImageGen
import UniformTypeIdentifiers
#if os(iOS)
import PhotosUI
#endif

/// Image to image: the picture to start from, how much to change it, and the optional image encoder it needs.
struct StartPictureSection: View {
    @Bindable var state: ImageGenState
    @State private var showsImporter = false
    @State private var confirmingDownload = false
    #if os(iOS)
    @State private var photo: PhotosPickerItem?
    #endif

    private var start: StartPictureModel { state.start }

    var body: some View {
        Section("Start picture") {
            if let picture = start.chosen {
                chosen(picture).disabled(state.isGenerating)
            } else if start.isLoading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Reading the picture…").foregroundStyle(.secondary)
                }
            }
            if !state.selectedModel.supportsStartImage {
                Text(unsupportedNote).font(.callout).foregroundStyle(.secondary)
            } else {
                if !state.isImageEncoderDownloaded { encoderControls }
                if state.isImageEncoderDownloaded || start.chosen != nil {
                    pickers.disabled(state.isGenerating)
                }
                Text("Optional. The picture stays on this device, and only its center square is used.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let failure = start.failure {
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(failure.message)
                        if let recovery = failure.recovery { Text(recovery).font(.caption) }
                    }
                } icon: {
                    Image(systemName: "xmark.octagon")
                }
                .foregroundStyle(.red)
            }
        }
    }

    private var unsupportedNote: String {
        state.selectedModel.isBuiltIn
            ? "This model can't start from a picture."
            : "This model can't start from a picture. If you added it with an older version of the app, add it again "
                + "from Find on Hugging Face to check. Files already here are kept unless the model was updated there."
    }

    // MARK: Picture

    private func chosen(_ picture: StartPicture) -> some View {
        Group {
            HStack(spacing: 12) {
                thumbnail(picture)
                Spacer()
                Button("Remove", role: .destructive) { start.set(nil) }
                    .buttonStyle(.borderless)
                    .frame(minHeight: ChipMetrics.minimumHeight)
                    .accessibilityLabel("Remove the start picture")
            }
            if state.selectedModel.supportsStartImage { strengthSlider }
        }
    }

    private func thumbnail(_ picture: StartPicture) -> some View {
        Color.secondary.opacity(0.15)
            .frame(width: 88, height: 88)
            .overlay {
                if let thumbnail = picture.thumbnail {
                    Image(decorative: thumbnail, scale: 1).resizable().scaledToFill()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .accessibilityElement()
            .accessibilityLabel("Start picture")
            .accessibilityValue("\(picture.image.width) by \(picture.image.height) pixels")
            .accessibilityAddTraits(.isImage)
    }

    private var pickers: some View {
        Group {
            #if os(iOS)
            PhotosPicker(selection: $photo, matching: .images) {
                Label(start.chosen == nil ? "Choose from Photos" : "Choose another photo", systemImage: "photo")
            }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                photo = nil
                Task { await start.load { try await Self.read(item) } }
            }
            #endif
            Button {
                showsImporter = true
            } label: {
                Label("Choose a file…", systemImage: "folder")
            }
            .fileImporter(isPresented: $showsImporter, allowedContentTypes: [.image]) { result in
                Task { await start.load { try await StartPicture.load(contentsOf: try result.get()) } }
            }
        }
    }

    #if os(iOS)
    private static func read(_ item: PhotosPickerItem) async throws -> StartPicture {
        guard let data = try await item.loadTransferable(type: Data.self) else {
            throw OnDeviceImageGenError.startImageUnreadable
        }
        return try await StartPicture.load(data)
    }
    #endif

    // MARK: Strength

    private var strengthSlider: some View {
        let percent = ImageHistoryRecord.strengthText(state.inputs.strength)
        return VStack(alignment: .leading, spacing: 4) {
            LabeledContent("How much to change", value: percent)
                .accessibilityHidden(true)
            Slider(value: strengthPercent, in: 5...95, step: 5) { Text("How much to change") }
                .labelsHidden()
                .accessibilityLabel("How much to change")
                .accessibilityValue("\(percent). \(stepsNote)")
                .accessibilityHint("Lower keeps the start picture, higher follows the prompt more")
            HStack {
                Text("Keep the picture")
                Spacer()
                Text("Follow the prompt").multilineTextAlignment(.trailing)
            }
            .font(.caption).foregroundStyle(.secondary)
            .accessibilityHidden(true)
            Text(stepsNote).font(.caption).foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }

    /// Whole percents, so the value sent is the one shown.
    private var strengthPercent: Binding<Double> {
        Binding {
            (Double(state.inputs.strength) * 100).rounded()
        } set: {
            state.inputs.strength = Float($0 / 100)
        }
    }

    private var stepsNote: String {
        "Runs \(state.effectiveSteps) of \(state.inputs.steps) steps."
    }

    // MARK: Encoder

    private var encoderSize: String {
        (state.selectedModel.imageEncoderBytes ?? 0).formatted(.byteCount(style: .file))
    }

    /// The engine's own estimate, by which it refuses a run.
    private var encoderMemory: String {
        let bytes = Int(state.selectedModel.imageEncoderBytes ?? 0)
        let peak = HardwareAnalyzer.peakMemoryGB(forWeightsBytes: bytes, kind: .diffusion) * 1_073_741_824
        return Int64(peak).formatted(.byteCount(style: .memory))
    }

    @ViewBuilder private var encoderControls: some View {
        if state.isDownloadingEncoder {
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: Double(state.encoderBytes), total: Double(max(state.encoderTotal, 1)))
                    .accessibilityLabel("Image encoder download")
                Text("\(state.encoderBytes.formatted(.byteCount(style: .file))) of "
                     + "\(state.encoderTotal.formatted(.byteCount(style: .file)))")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Button("Cancel download", role: .cancel) { state.cancelEncoderDownload() }
        } else {
            Text("Starting from a picture needs one more part of this model, the image encoder.")
                .font(.callout)
            Button {
                confirmingDownload = true
            } label: {
                Label("Download image encoder (\(encoderSize))…", systemImage: "arrow.down.circle")
            }
            .alert("Download the image encoder?", isPresented: $confirmingDownload) {
                Button("Cancel", role: .cancel) {}
                Button("Download") { state.startEncoderDownload() }
            } message: {
                Text("\(encoderSize) from huggingface.co (\(state.selectedModel.repoID)). Nothing is sent. The model "
                     + "stays usable meanwhile. Afterwards, starting from a picture and \"Keep model loaded\" need "
                     + "about \(encoderMemory) more free memory. Removing the encoder later means deleting the model.")
            }
        }
    }
}
