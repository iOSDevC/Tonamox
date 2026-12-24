import SwiftUI
import TonamoxCore

@main
struct TonamoxImageApp: App {
    @Environment(\.scenePhase) private var scenePhase
    /// One for every window: a run goes on when its window closes, and a new window shows it.
    @State private var imageState: ImageGenState

    init() {
        // First Tonamox call: any storage access before it fixes this process on its private storage.
        TonamoxSharedStorage.configure(appGroup: TonamoxAppGroup.identifier)
        DownloadRecords.standard.registerDownloaded()
        // Reads the model list, so it can't be the property's default value.
        _imageState = State(initialValue: ImageGenState())
    }

    var body: some Scene {
        WindowGroup {
            ImageAppRoot(imageState: imageState)
        }
        .defaultSize(width: 900, height: 700)
        .onChange(of: scenePhase) { _, phase in
            // Release GPU memory when backgrounded, as the Example does.
            if phase == .background {
                imageState.enterBackground()
                Task { @MainActor in ModelManager.shared.evictAll() }
            }
        }

#if os(macOS)
        Settings {
            AppSettingsWindow()
        }
#endif
    }
}
