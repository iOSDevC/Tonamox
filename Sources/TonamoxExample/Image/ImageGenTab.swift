import SwiftUI
import TonamoxImageGen

// MARK: - ImageGenTab
//
// Image engines, one segment each:
//   • On device (iOS + macOS): Core ML Stable Diffusion, OnDeviceImageGenView.
//   • Apple (iOS): Apple's Image Playground sheet behind a consent prompt, ApplePlaygroundView.
//   • FLUX (macOS, the default there): mflux as a subprocess, FluxPane.
// Their state lives in ImageGenState, above the segments, so switching keeps a run going. All results share one
// history (ImageHistoryModel); its gallery and detail sheet are shown from here.

struct ImageGenTab: View {
    /// Owned by the App, so every window and the Models tab use the same one.
    let state: ImageGenState
    @State private var browsing = ImageBrowsing()
    @State private var pane = ImageGenPane.available[0]
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var browsing = browsing
        let history = state.history
        // Its own stack, like MLToolsTab: under iPhone's More tab the title shows only inside one.
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Engine", selection: $pane) {
                    ForEach(ImageGenPane.available) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal)
                .padding(.vertical, 8)

                switch pane {
                case .onDevice:
                    OnDeviceImageGenView(state: state)
                #if os(iOS)
                case .apple:
                    ApplePlaygroundView(state: state, playground: state.playground)
                #endif
                #if os(macOS)
                case .flux:
                    FluxPane(state: state.flux, history: history)
                #endif
                }
            }
            .navigationTitle("Image")
            .navigationDestination(isPresented: $browsing.showsAll) {
                ImageGalleryView(history: history, browsing: browsing)
            }
        }
        .environment(browsing)
        .sheet(item: $browsing.selected) { item in
            ImageDetailView(item: item, history: history, actions: reuse(of: item))
        }
        #if DEBUG && targetEnvironment(simulator)
        .task { await ImageStudioPreview.fillOnce(state) }
        #endif
        .task { await history.reload() }
        .onChange(of: scenePhase) { _, phase in
            // A locked device can't read the files, so the list may have come back empty.
            if phase == .active { Task { await history.reload() } }
        }
        // The run may have been started here and left for another segment, the gallery or an image.
        .onChange(of: state.notice?.id) {
            guard state.notice?.interruptedRun != nil else { return }
            browsing.close()
            pane = .onDevice
        }
    }

    // MARK: Reusing a history image

    private func reuse(of item: ImageItem) -> ImageDetailView.Reuse {
        let target = ImageGenPane.pane(for: item.record.engine)
        let isFree = target.map(isFree) ?? false
        let isUsable = target != nil && isFree
        return ImageDetailView.Reuse(
            canUse: isUsable, canRepeat: isUsable && canRepeat(item.record),
            note: note(for: item.record, isAvailable: target != nil, isFree: isFree),
            use: { reopen(item, in: target, generates: false) },
            generateAgain: { reopen(item, in: target, generates: true) })
    }

    /// No run or download is using the engine's settings.
    private func isFree(_ pane: ImageGenPane) -> Bool {
        switch pane {
        case .onDevice: state.canChangeModel
        #if os(iOS)
        case .apple: true
        #endif
        #if os(macOS)
        case .flux: !state.flux.isGenerating
        #endif
        }
    }

    private func canRepeat(_ record: ImageHistoryRecord) -> Bool {
        switch record.engine {
        case .coreML: state.unavailability == nil
        case .flux: true
        case .imagePlayground, .unknown: false
        }
    }

    private func note(for record: ImageHistoryRecord, isAvailable: Bool, isFree: Bool) -> String? {
        guard isAvailable else { return "The engine that made this image isn't available in this app." }
        guard isFree else { return "Wait for the run or download in progress to finish." }
        if record.engine == .imagePlayground {
            return "Apple's sheet makes the image, so it can only be started from there."
        }
        return canRepeat(record) ? nil : state.unavailability?.errorDescription
    }

    private func reopen(_ item: ImageItem, in target: ImageGenPane?, generates: Bool) {
        guard let target else { return }
        browsing.close()
        pane = target
        switch target {
        case .onDevice:
            Task {
                if generates {
                    await state.generateAgain(item)
                } else {
                    await state.use(item)
                }
            }
        #if os(iOS)
        case .apple:
            state.playground.use(item.record)
        #endif
        #if os(macOS)
        case .flux:
            if generates {
                state.flux.generateAgain(item.record)
            } else {
                state.flux.use(item.record)
            }
        #endif
        }
    }
}

enum ImageGenPane: Hashable, Identifiable {
    case onDevice
    #if os(iOS)
    case apple
    #endif
    #if os(macOS)
    case flux
    #endif

    #if os(macOS)
    static let available: [ImageGenPane] = [.flux, .onDevice]
    #else
    static let available: [ImageGenPane] = [.onDevice, .apple]
    #endif

    /// Where `engine`'s settings go; `nil` when this platform has no such engine.
    static func pane(for engine: ImageHistoryRecord.Engine) -> ImageGenPane? {
        switch engine {
        case .coreML: return .onDevice
        #if os(iOS)
        case .imagePlayground: return .apple
        #endif
        #if os(macOS)
        case .flux: return .flux
        #endif
        default: return nil
        }
    }

    var id: Self { self }

    var title: String {
        switch self {
        case .onDevice:
            #if os(macOS)
            return "Stable Diffusion (Core ML)"
            #else
            return "On device"
            #endif
        #if os(iOS)
        case .apple:
            return "Apple"
        #endif
        #if os(macOS)
        case .flux:
            return "FLUX (mflux)"
        #endif
        }
    }
}
