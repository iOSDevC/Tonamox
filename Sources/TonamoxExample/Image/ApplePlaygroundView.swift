#if os(iOS)
import SwiftUI
import TonamoxCore
import TonamoxImageGen
import ImagePlayground

// MARK: - ApplePlaygroundView
//
// Apple's Image Playground sheet as a second engine. From iOS 27 Apple runs it on Private Cloud Compute, so the
// prompt leaves the device: every presentation asks first, and the answer is not remembered. Styles come from
// ImagePlaygroundPolicy, which leaves out the ChatGPT (external provider) style.

struct ApplePlaygroundView: View {
    let state: ImageGenState
    @Bindable var playground: PlaygroundInputs
    @Environment(\.supportsImagePlayground) private var supportsImagePlayground
    @State private var askingConsent = false
    @State private var presenting = false
    private let processing = ImagePlaygroundPolicy.processing

    var body: some View {
        ScrollViewReader { proxy in
            form.revealsNotice(playground.notice, with: proxy)
        }
        .alert("Send to Apple's servers?", isPresented: $askingConsent) {
            Button("Cancel", role: .cancel) { state.show(OnDeviceImageGenError.consentDeclined) }
            Button("Continue to Apple") { presenting = true }
        } message: {
            Text("Image Playground runs on Apple Private Cloud Compute. Your prompt, and anything you add or pick in "
                 + "Apple's sheet, leaves this device. Apple applies daily limits. Tonamox can't see or control "
                 + "what happens inside Apple's sheet.")
        }
        .imagePlaygroundSheet(isPresented: $presenting, concepts: concepts, onCompletion: importResult)
        // Explicit list: the default `in:` is `.all`, which includes the ChatGPT style.
        .imagePlaygroundGenerationStyle(playground.style, in: ImagePlaygroundPolicy.allowedStyles)
        .modifier(PlaygroundOptions())
    }

    private var form: some View {
        Form {
            if let notice = playground.notice {
                NoticeSection(message: notice) { playground.notice = nil }
            }
            if supportsImagePlayground {
                Section("Prompt") {
                    TextField("Describe the image", text: $playground.prompt, axis: .vertical)
                        .lineLimit(2...6)
                    Picker("Style", selection: $playground.style) {
                        ForEach(ImagePlaygroundPolicy.allowedStyles, id: \.id) { Text($0.id.capitalized).tag($0) }
                    }
                }
                createSection
            } else {
                unavailableSection
            }
            FailureSection(problem: state.failure)
            ImageHistorySection(model: state.history)
        }
        .formStyle(.grouped)
    }

    private var concepts: [ImagePlaygroundConcept] {
        let text = playground.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? [] : [.text(text)]
    }

    private var createSection: some View {
        Section {
            Button {
                state.clearFailure()
                if processing.leavesDevice {
                    askingConsent = true
                } else {
                    presenting = true
                }
            } label: {
                Label("Create with Apple", systemImage: "sparkles")
            }
            if processing.leavesDevice {
                Text("Runs on Apple's servers (Private Cloud Compute). You'll be asked before anything is sent.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Runs on device (Apple Image Playground; ChatGPT style excluded).")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var unavailableSection: some View {
        Section {
            Label(OnDeviceImageGenError.imagePlaygroundUnavailable.errorDescription ?? "",
                  systemImage: "exclamationmark.triangle")
            Text(OnDeviceImageGenError.imagePlaygroundUnavailable.recoverySuggestion ?? "")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    /// Apple hands over a temporary file the app must move or delete, so it moves before anything is awaited.
    private func importResult(_ url: URL) {
        do {
            let folder = ImageRunFiles.newFolder()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let destination = folder.appendingPathComponent(url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: destination)
            let prompt = playground.prompt
            let style = playground.style.id
            Task { await keep(destination, prompt: prompt, styleID: style) }
        } catch {
            state.show(error)
        }
    }

    private func keep(_ file: URL, prompt: String, styleID: String) async {
        guard let size = await ImageThumbnails.pixelSize(of: file) else {
            try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
            state.show(CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: file.path]))
            return
        }
        let place = processing.leavesDevice ? ImageHistoryRecord.appleServers : ImageHistoryRecord.appleOnDevice
        let record = ImageHistoryRecord(engine: .imagePlayground, modelID: "apple.image-playground",
                                        modelName: "Apple Image Playground", prompt: prompt, finalPrompt: prompt,
                                        styleID: styleID, computeUnits: place, width: size.width, height: size.height)
        if let unsaved = await state.history.add([NewImage(record: record, fileURL: file)]) { state.show(unsaved) }
    }
}

// MARK: - PlaygroundInputs

/// What goes into Apple's sheet. Kept above the segments, so a history image can fill it.
@Observable
final class PlaygroundInputs {
    var prompt = "a cozy cabin in the snow at night"
    var style = ImagePlaygroundPolicy.defaultStyle
    var notice: StudioNotice?

    func use(_ record: ImageHistoryRecord) {
        prompt = record.prompt
        style = ImagePlaygroundPolicy.allowedStyles.first { $0.id == record.styleID } ?? style
        notice = .restored(["Anything added inside Apple's sheet is not kept, so the image will differ."]
                           + StudioNotice.captionNotKept(record.caption))
    }
}

/// Personalization off on iOS 26.4+, where the options API exists.
private struct PlaygroundOptions: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.4, *) {
            content.imagePlaygroundOptions(ImagePlaygroundPolicy.options)
        } else {
            content
        }
    }
}
#endif
