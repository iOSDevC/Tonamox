import Foundation
import TonamoxCore
import UIKit

/// The background download session of Tonamox Remote.
enum TerminalDownloads {
    /// One session per app, derived from the bundle id so a debug and a release build never share one.
    static var sessionIdentifier: String {
        (Bundle.main.bundleIdentifier ?? "io.iosdevc.Tonamox.Remote") + ".model-downloads"
    }

    /// «Descargar con datos móviles»; off waits for Wi-Fi.
    static let cellularKey = "dev.tonamox.remote.downloadsUseCellular"
}

/// Hands the background session's events to the SDK. Chosen over SwiftUI's `.backgroundTask(.urlSession)`, which hides
/// when the completion is reported, and the system suspends the app on that call.
final class TerminalAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        nonisolated(unsafe) let completion = completionHandler
        let handled = ModelDownloads.handleBackgroundEvents(forSession: identifier) {
            completion()
        }
        if !handled { completionHandler() }
    }
}
