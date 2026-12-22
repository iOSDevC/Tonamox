import Foundation
import OSLog
import TonamoxCore

/// Frees the loaded models, and those still loading, when the app leaves the screen, holding a background task until their memory is gone.
enum BackgroundModelRelease {
    /// The last release, kept in the defaults: `began` alone means iOS stopped the app before it ended.
    static let recordKey = "terminal.backgroundRelease.v1"

    private static let log = Logger(subsystem: "io.iosdevc.Tonamox.Remote", category: "backgroundRelease")

    static func begin(defaults: UserDefaults = .standard) {
        let activity = BackgroundActivity.begin(named: "TonamoxModelRelease")
        let start = ContinuousClock.now
        var record: [String: Any] = ["began": Date.now, "availableBefore": availableBytes]
        defaults.set(record, forKey: recordKey)
        Task {
            let outcome = await ModelManager.shared.cancelLoadsAndEvictAllAndWait(timeout: .seconds(20))
            let elapsed = ContinuousClock.now - start
            record["outcome"] = "\(outcome)"
            record["milliseconds"] = Int(elapsed / .milliseconds(1))
            record["availableAfter"] = availableBytes
            defaults.set(record, forKey: recordKey)
            log.notice("Models \(String(describing: outcome), privacy: .public) after \(elapsed / .milliseconds(1), privacy: .public) ms")
            activity.end()
        }
    }

    private static var availableBytes: Int { HardwareProfile.availableMemoryBytes() ?? 0 }
}
