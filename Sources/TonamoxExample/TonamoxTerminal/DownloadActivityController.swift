import ActivityKit
import Foundation
import os
import TerminalBridgeKit
import TonamoxUI

/// Shows the download center's download as a Live Activity: one at a time, throttled, ended when the download
/// finishes, fails or is cancelled. A paused download keeps its activity but never starts one.
@MainActor
final class DownloadActivityController {
    static let shared = DownloadActivityController()

    private var throttle = DownloadActivityThrottle()
    private var current: Activity<DownloadActivityAttributes>?
    private static let log = Logger(subsystem: "dev.tonamox.remote", category: "DownloadActivity")

    /// Registers the stop button's cancel, ends activities a force-quit left behind, and follows the center.
    func start() {
        let center = ModelDownloadCenter.shared
        StopDownloadRoute.cancel = { key in ModelDownloadCenter.shared.cancelDownload(fileKey: key) }
        reconcile(liveKeys: center.backgroundFileKeys)
        center.activityChanged = { [weak self] download in self?.show(download) }
        if let download = center.activity { show(download) }
    }

    private func reconcile(liveKeys: Set<String>) {
        let activities = Activity<DownloadActivityAttributes>.activities
        let decision = DownloadActivityReconciler.reconcile(
            activities: activities.map { (id: $0.id, fileKey: $0.attributes.fileKey) }, liveKeys: liveKeys)
        for activity in activities where decision.end.contains(activity.id) {
            endNow(activity)
        }
        current = activities.first { decision.keep.values.contains($0.id) }
    }

    private func endNow(_ activity: Activity<DownloadActivityAttributes>) {
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }

    private func show(_ download: ModelDownloadActivity) {
        let content = Self.content(of: download)
        let starts = Self.startsActivity(content.state)
        if let shown = current, shown.attributes.fileKey != download.fileKey {
            // A paused download of another file replayed at launch must not take over the one on screen.
            guard starts else { return }
            endNow(shown)
            current = nil
            throttle.reset()
        }
        guard current != nil || starts else { return }
        guard throttle.admits(content, now: .now) else { return }
        let stale = DownloadActivityPolicy.staleDate(for: content.state, now: .now)
        let update = ActivityContent(state: content, staleDate: stale)
        if content.state.isFinal {
            guard let shown = current else { return }
            let policy: ActivityUIDismissalPolicy = DownloadActivityPolicy.dismissalDelay(for: content.state)
                .map { .after(.now.addingTimeInterval($0)) } ?? .immediate
            Task { await shown.end(update, dismissalPolicy: policy) }
            current = nil
            throttle.reset()
        } else if let shown = current {
            Task { await shown.update(update) }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            do {
                current = try Activity.request(attributes: DownloadActivityAttributes(fileKey: download.fileKey),
                                               content: update, pushType: nil)
            } catch {
                Self.log.error("Live Activity refused: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    #if DEBUG
    /// `-tnxLiveActivityPreview` shows a fixed download, with no transfer, so the simulator runs the widget extension.
    func startPreviewIfRequested() {
        guard ProcessInfo.processInfo.arguments.contains("-tnxLiveActivityPreview"), current == nil else { return }
        let preview = DownloadActivityContent(name: "Preview", format: "GGUF", done: 400_000_000,
                                              total: 1_000_000_000, state: .downloading)
        do {
            current = try Activity.request(attributes: DownloadActivityAttributes(fileKey: "tnx-preview"),
                                           content: ActivityContent(state: preview, staleDate: nil), pushType: nil)
        } catch {
            Self.log.error("Preview Live Activity refused: \(error.localizedDescription, privacy: .public)")
        }
    }
    #endif

    private static func startsActivity(_ state: DownloadActivityContent.Stage) -> Bool {
        switch state {
        case .downloading, .waitingForNetwork, .verifying: true
        case .paused, .finished, .failed, .cancelled: false
        }
    }

    static func content(of download: ModelDownloadActivity) -> DownloadActivityContent {
        let state: DownloadActivityContent.Stage
        var message: String?
        switch download.state {
        case .downloading: state = .downloading
        case .waitingForNetwork: state = .waitingForNetwork
        case .paused: state = .paused
        case .verifying: state = .verifying
        case .finished: state = .finished
        case .failed(let reason):
            state = .failed
            message = reason
        case .cancelled: state = .cancelled
        }
        return DownloadActivityContent(name: download.modelName, format: download.format, done: download.done,
                                       total: download.total, state: state, message: message)
    }
}
