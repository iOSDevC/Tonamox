import ActivityKit
import TerminalBridgeKit

/// The download Live Activity, shared by Tonamox Remote (which starts and updates it) and its widget extension
/// (which draws it). The file key names the download the stop button cancels.
nonisolated struct DownloadActivityAttributes: ActivityAttributes {
    typealias ContentState = DownloadActivityContent

    let fileKey: String
}
