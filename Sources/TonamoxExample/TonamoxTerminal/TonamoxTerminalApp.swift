import SwiftUI
import TerminalBridgeKit
import TonamoxCore
import TonamoxServer
import TonamoxUI

@main
struct TonamoxTerminalApp: App {
    @UIApplicationDelegateAdaptor(TerminalAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var bridge: BridgeServer
    @StateObject private var chat: TerminalChatViewModel
    @StateObject private var keyboard: BluetoothKeyboard
    @StateObject private var capabilities: CapabilityRunner
    @State private var webServer: WebServerController
    @State private var screenSwitch = ChatScreenAwakeController()
    @State private var thermal: ThermalStateMonitor
    @State private var memoryPressure: MemoryPressureController
    @State private var measurements: MeasurementRunner
    @State private var wasReplyingWhenInactive = false

    init() {
        // Before anything reads Kit copy: Kit text and the String Catalog must resolve the same language.
        AppLanguage.bootstrap(preferredLocalizations: Bundle.main.preferredLocalizations)
        #if DEBUG
        print("TNX-LANGUAGE app preferred=\(Bundle.main.preferredLocalizations) kit=\(AppLanguage.current.rawValue) "
              + "user=\(Locale.preferredLanguages) bundled=\(Bundle.main.localizations)")
        #endif
        // First Tonamox call: any storage access before it fixes this process on its private storage.
        TonamoxSharedStorage.configure(appGroup: TonamoxAppGroup.identifier)
        DownloadedModels.useAppDownloadsFolder(TerminalModelsFolder.url)
        // Before any view: recreating the session is what picks up transfers an earlier launch left running.
        ModelDownloads.enableBackgroundTransfers(sessionIdentifier: TerminalDownloads.sessionIdentifier)
        ModelDownloadCenter.shared.allowsCellularDownloads =
            UserDefaults.standard.bool(forKey: TerminalDownloads.cellularKey)
        DownloadActivityController.shared.start()
        DownloadRecords.standard.registerDownloaded()
        RemoteTargets.restoreCloudPermission()
        ProviderAccountStore.registerPrices()
        ReasoningSetting.migrateToPerModelThinking(.standard)
        CapabilityChartStyle.migrate(.standard)
        BackgroundReleaseLog.importSingleRecord(in: .standard)
        MemoryPressureController.turnOffCacheLeftOn()
        _bridge = StateObject(wrappedValue: BridgeServer())
        // Never started here: the web server starts only from its screen, in this launch.
        let webServer = WebServerController()
        _webServer = State(initialValue: webServer)
        let chat = TerminalChatViewModel(turnstile: webServer.turnstile)
        chat.onDiskModelUsed = { webServer.reloadIfCopyWasReplaced() }
        chat.ticketsAbandoned = { webServer.abandonTickets($0) }
        _chat = StateObject(wrappedValue: chat)
        let thermal = ThermalStateMonitor()
        _thermal = State(initialValue: thermal)
        let capabilities = CapabilityRunner(turnstile: webServer.turnstile, chat: chat)
        capabilities.thermal = thermal
        capabilities.onDiskModelUsed = { webServer.reloadIfCopyWasReplaced() }
        _capabilities = StateObject(wrappedValue: capabilities)
        let memoryPressure = MemoryPressureController(chat: chat, webServer: webServer, capabilities: capabilities)
        _memoryPressure = State(initialValue: memoryPressure)
        let measurements = MeasurementRunner(chat: chat, webServer: webServer, capabilities: capabilities,
                                             thermal: thermal, memoryPressure: memoryPressure)
        webServer.refusesToStart = { [weak measurements] in
            measurements?.isRunning == true ? MeasurementText.running : nil
        }
        _measurements = State(initialValue: measurements)
        #if DEBUG
        ExportSmoke.runIfRequested(store: capabilities.archive)
        DownloadActivityController.shared.startPreviewIfRequested()
        BackgroundAudioSpike.startIfRequested()
        #endif
        // No CBPeripheralManager yet: the Bluetooth prompt appears on the first "Activar teclado".
        _keyboard = StateObject(wrappedValue: BluetoothKeyboard())
    }

    var body: some Scene {
        WindowGroup {
            TerminalChatView(bridge: bridge, chat: chat, keyboard: keyboard, webServer: webServer,
                             capabilities: capabilities, screenSwitch: screenSwitch)
                .environment(thermal)
                .environment(memoryPressure)
                .environment(measurements)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // First of all: the calls below cancel loads and replies.
            let release = BackgroundModelRelease.context(isReplying: isReplying)
            // A job never continues while the user cannot see or stop it.
            if phase != .active { keyboard.interruptForInactiveApp() }
            screenSwitch.sceneChanged(isActive: phase == .active)
            // Before the eviction below: a battery attempt in flight is cut off and retried on return.
            capabilities.sceneChanged(to: phase)
            measurements.sceneChanged(isActive: phase == .active)
            switch phase {
            case .active:
                bridge.start()
                keyboard.resumeIfStarted()
                // The SDK reopens the port by itself; the served model was evicted with the rest.
                webServer.returnedToForeground()
                memoryPressure.returnedToForeground()
                chat.returnedToForeground()
            case .background:
                // The helper sees the connection reset at once instead of waiting for a heartbeat timeout.
                bridge.stop()
                chat.interruptForBackground()
                // Nothing leaves the device for a request the user cannot see.
                HybridSettings.shared.consent.declinePending()
                webServer.enteredBackground()
                memoryPressure.leftApp()
                BackgroundModelRelease.begin(release)
            case .inactive:
                wasReplyingWhenInactive = isReplying
                // Also on the way to the background; a reply stopped there saves again once it is appended.
                chat.saveConversation()
            default:
                break
            }
        }
    }

    /// A chat, battery or web server reply in progress. The SDK stops generations on UIKit's own notification, which
    /// may come before the scene phase: then what was running when the app became inactive counts.
    private var isReplying: Bool {
        chat.isBusy || webServer.turnstile.isBusy || (BackgroundLifecycle.shared.isPaused && wasReplyingWhenInactive)
    }
}
