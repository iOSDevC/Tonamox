import SwiftUI
import TonamoxCore

@main
struct TonamoxExampleApp: App {
    @StateObject private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase
    /// One for every window: a run goes on when its window closes, and a new window shows it.
    @State private var imageState: ImageGenState

    init() {
        // First Tonamox call: any storage access before it fixes this process on its private storage.
        TonamoxSharedStorage.configure(appGroup: TonamoxAppGroup.identifier)
        // Before the first body, so Chat and Voice already list models downloaded from Hugging Face.
        DownloadRecords.standard.registerDownloaded()
        // Reads the model list, so it can't be the property's default value.
        _imageState = State(initialValue: ImageGenState())
    }

    var body: some Scene {
        WindowGroup {
            ContentView(imageState: imageState)
                .environmentObject(appState)
        }
        .defaultSize(width: 900, height: 700)
#if os(macOS)
        .windowResizability(.contentSize)
#endif
        .commands {
            AppCommands(appState: appState)
        }
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .background:
                // Release GPU resources when backgrounded
                imageState.enterBackground()
                Task { @MainActor in
                    ModelManager.shared.evictAll()
                }
            case .inactive:
                // Pause heavy inference if needed — no full eviction
                break
            case .active:
                break
            @unknown default:
                break
            }
        }

#if os(macOS)
        // Top-level Settings scene (⌘,) — hybrid policy, BYOK keys, download tokens.
        Settings {
            AppSettingsWindow()
        }
#endif
    }
}
