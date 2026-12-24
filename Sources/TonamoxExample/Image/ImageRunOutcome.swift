import Foundation
import TonamoxCore
import TonamoxImageGen

/// Who asked a run to stop. Recorded before cancelling; the first one counts.
nonisolated enum ImageRunStop: Equatable, Sendable {
    case person
    case leftApp
}

/// How a run that threw ended. The engine and the screen both stop a run when the app leaves the foreground, and
/// either error can arrive, so the answer depends on `stop` and not on which came first.
nonisolated enum ImageRunOutcome: Equatable, Sendable {
    /// The person stopped it: nothing to offer.
    case cancelled
    /// Leaving the app stopped it: offer the same run again.
    case interrupted
    /// Show the error.
    case failed

    init(_ error: any Error, stop: ImageRunStop?) {
        let isCancellation = error is CancellationError
        let isBackgroundStop = (error as? GenerationInterrupted)?.reason == .appBackgrounded
        switch stop {
        case .person:
            self = isCancellation || isBackgroundStop ? .cancelled : .failed
        case .leftApp:
            self = isCancellation || isBackgroundStop || Self.isPipelineFailure(error) ? .interrupted : .failed
        case nil:
            if isBackgroundStop {
                self = .interrupted
            } else {
                self = isCancellation ? .cancelled : .failed
            }
        }
    }

    /// iOS refuses GPU work in the background, which can reach us as a failed pipeline before the stop does.
    private static func isPipelineFailure(_ error: any Error) -> Bool {
        switch error as? OnDeviceImageGenError {
        case .generationFailed, .modelLoadFailed: true
        default: false
        }
    }
}
