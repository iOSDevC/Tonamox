import Foundation
import Observation
import os
import TerminalBridgeKit
import TonamoxUI

/// The drawer's «Mantener la pantalla encendida»: holds ``ScreenAwakeReason/chat`` while it is on and the scene is
/// active, so Auto-Lock does not send the app to the background, where every model is evicted.
@MainActor @Observable
final class ChatScreenAwakeController {
    #if DEBUG
    private static let log = Logger(subsystem: "io.iosdevc.Tonamox.Remote", category: "screenAwake")
    #endif

    var isEnabled = ChatScreenAwake.isEnabled(
        stored: UserDefaults.standard.object(forKey: ChatScreenAwake.defaultsKey) as? Bool
    ) {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: ChatScreenAwake.defaultsKey)
            refresh()
        }
    }

    /// False until the first scene phase arrives, so nothing is held before the window is on screen.
    @ObservationIgnored private var isSceneActive = false

    func sceneChanged(isActive: Bool) {
        isSceneActive = isActive
        refresh()
    }

    private func refresh() {
        let coordinator = ScreenAwakeCoordinator.shared
        coordinator.setHeld(ChatScreenAwake.holdsScreen(enabled: isEnabled, isSceneActive: isSceneActive), for: .chat)
        #if DEBUG
        let reasons = coordinator.heldReasons.map(\.name).sorted().joined(separator: ",")
        Self.log.debug("held=[\(reasons, privacy: .public)] keepsScreenAwake=\(coordinator.keepsScreenAwake)")
        #endif
    }
}

extension ScreenAwakeReason {
    /// «Mantener la pantalla encendida» in the drawer is on and the app is in front.
    static let chat = ScreenAwakeReason("chat")
}
