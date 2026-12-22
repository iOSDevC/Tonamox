import Foundation

/// Which Live Activities a launch keeps. A force-quit cancels the transfer but leaves its activity on the Lock Screen
/// until it goes stale; the next launch ends every activity whose file key has no running or paused download.
public enum DownloadActivityReconciler {
    public struct Decision: Equatable, Sendable {
        /// Activity ids to end now.
        public let end: [String]
        /// Activity id per file key to keep updating; one per key, the rest of a key's duplicates are ended.
        public let keep: [String: String]
    }

    /// `activities` pairs each activity id with its file key, in the order ActivityKit lists them.
    public static func reconcile(activities: [(id: String, fileKey: String)],
                                 liveKeys: Set<String>) -> Decision {
        var end: [String] = []
        var keep: [String: String] = [:]
        for activity in activities {
            if liveKeys.contains(activity.fileKey), keep[activity.fileKey] == nil {
                keep[activity.fileKey] = activity.id
            } else {
                end.append(activity.id)
            }
        }
        return Decision(end: end, keep: keep)
    }
}
