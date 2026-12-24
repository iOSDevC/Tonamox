import Foundation
import OSLog
import TerminalBridgeKit
import TonamoxCore

/// Frees the loaded models, and those still loading, when the app leaves the screen, holding a background task until their memory is gone.
enum BackgroundModelRelease {
    /// Tells a release still running from one an earlier launch never ended.
    static let launchID = UUID()

    private static let log = Logger(subsystem: "io.iosdevc.Tonamox.Remote", category: "backgroundRelease")

    /// Read it before anything cancels a load: a cancelled one reads as idle at once.
    static func context(isReplying: Bool) -> BackgroundReleaseContext {
        let manager = ModelManager.shared
        let states = manager.states.values
        // The states alone miss an abandoned load and a model still being freed, and the release waits for both.
        return BackgroundReleaseContext(
            hasLoadedModel: states.contains(.ready) || manager.hasInstancesInMemory,
            isLoading: states.contains(where: \.isActive) || manager.hasRunningLoads, isReplying: isReplying)
    }

    /// Always releases; ``BackgroundReleaseLog`` gets an entry only when `context` had a model.
    static func begin(_ context: BackgroundReleaseContext, defaults: UserDefaults = .standard) {
        // Leaving the screen is a normal exit, whatever closes the app from here on.
        ExpertCacheMarkStore(defaults: defaults).clear()
        let activity = BackgroundActivity.begin(named: "TonamoxModelRelease")
        let start = ContinuousClock.now
        let entry = context.loggedActivity.map {
            BackgroundRelease(launchID: launchID, startedAt: .now, activity: $0,
                              availableBeforeBytes: HardwareProfile.availableMemoryBytes())
        }
        // Saved before the release starts, so an app closed halfway leaves its trace.
        if let entry { updateLog(in: defaults) { $0.begin(entry) } }
        Task {
            let outcome = await ModelManager.shared.cancelLoadsAndEvictAllAndWait(timeout: .seconds(20))
            let milliseconds = Int((ContinuousClock.now - start) / .milliseconds(1))
            if let entry {
                updateLog(in: defaults) {
                    $0.finish(entry.id, outcome: BackgroundReleaseOutcome(outcome), milliseconds: milliseconds,
                              availableAfterBytes: HardwareProfile.availableMemoryBytes())
                }
            }
            log.notice("""
                Models \(String(describing: outcome), privacy: .public) after \(milliseconds, privacy: .public) ms; \
                loaded \(context.hasLoadedModel, privacy: .public), loading \(context.isLoading, privacy: .public), \
                replying \(context.isReplying, privacy: .public)
                """)
            activity.end()
        }
    }

    private static func updateLog(in defaults: UserDefaults, _ change: (inout BackgroundReleaseLog) -> Void) {
        var releases = BackgroundReleaseLog.stored(in: defaults)
        change(&releases)
        releases.store(in: defaults)
    }
}

extension BackgroundReleaseOutcome {
    init(_ release: ModelRelease) {
        self = switch release {
        case .released: .released
        case .timedOut: .timedOut
        case .cancelled: .cancelled
        }
    }
}
