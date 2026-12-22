import Foundation

/// Where one model's download stands, as a card shows it. TonamoxUI's `ModelDownloadCenter.status(of:)` reports it.
public enum ModelDownloadStatus: Equatable, Sendable {
    case notDownloaded
    /// `total` is 0 until the server reported the size.
    case downloading(done: Int64, total: Int64)
    /// No transfer runs and a `.partial` file holds `done` bytes: paused, stopped with the app in the background, or
    /// left by an earlier launch. Resuming continues from it. `total` is `nil` when no size was saved for it.
    case paused(done: Int64, total: Int64?)
    /// The last attempt failed; resuming continues from the `partialBytes` on disk, 0 when there are none.
    case failed(message: String, partialBytes: Int64)
    case downloaded

    /// Done over total, from 0 to 1; `nil` while the size is unknown or nothing was fetched.
    public var fraction: Double? {
        switch self {
        case .downloading(let done, let total) where total > 0:
            return Self.clamped(done, total)
        case .paused(let done, let total?) where total > 0:
            return Self.clamped(done, total)
        case .downloaded:
            return 1
        default:
            return nil
        }
    }

    public var isTransferring: Bool {
        if case .downloading = self { return true }
        return false
    }

    /// A paused or failed download with bytes on disk, which a resume continues.
    public var canResume: Bool {
        switch self {
        case .paused: true
        case .failed(_, let partialBytes): partialBytes > 0
        default: false
        }
    }

    /// Something a cancel can stop or throw away: a transfer, or a partial file.
    public var canCancel: Bool { isTransferring || canResume }

    /// A failed attempt with nothing on disk: a retry starts from zero.
    public var canRetry: Bool {
        if case .failed(_, let partialBytes) = self { return partialBytes == 0 }
        return false
    }

    /// The status from what the downloader and the disk say. `active` is the running transfer's progress, `failure`
    /// the message of this launch's last failed attempt. `pausedTransferBytes` is what a paused background transfer
    /// holds, partial plus the system's temp file; a paused transfer is paused even before its partial has a byte.
    public static func resolve(active: (done: Int64, total: Int64)?, failure: String?, isDownloaded: Bool,
                               partialBytes: Int64, savedTotal: Int64?,
                               pausedTransferBytes: Int64? = nil) -> ModelDownloadStatus {
        if let active { return .downloading(done: active.done, total: active.total) }
        if isDownloaded { return .downloaded }
        if let failure { return .failed(message: failure, partialBytes: partialBytes) }
        let total = savedTotal.flatMap { $0 > 0 ? $0 : nil }
        if let pausedTransferBytes { return .paused(done: max(partialBytes, pausedTransferBytes), total: total) }
        if partialBytes > 0 { return .paused(done: partialBytes, total: total) }
        return .notDownloaded
    }

    private static func clamped(_ done: Int64, _ total: Int64) -> Double {
        min(max(Double(done) / Double(total), 0), 1)
    }
}

/// Whether a download that the background window stopped continues once the app is active again. A pause by the
/// user is never resumed on its own, and neither is one whose file another download now writes.
public enum DownloadAutoResume {
    public static func shouldResume(pausedByBackgroundExpiry: Bool, appIsActive: Bool, anotherDownloadRuns: Bool,
                                    isDownloaded: Bool) -> Bool {
        pausedByBackgroundExpiry && appIsActive && !anotherDownloadRuns && !isDownloaded
    }

    /// Whether the background window ending counts as a pause to undo later: only for a transfer still running that
    /// the user did not already pause or cancel.
    public static func remembersExpiryPause(transferRuns: Bool, userStopped: Bool) -> Bool {
        transferRuns && !userStopped
    }
}
