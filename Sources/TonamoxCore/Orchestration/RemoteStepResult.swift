import Foundation

/// What ``TaskOrchestrator/offerStep(_:question:settings:consent:)`` did with a step planned to be remote.
public struct RemoteStepResult: Sendable {
    public enum Placement: Sendable, Equatable {
        case sent(output: TaskEntry, fromCache: Bool)
        /// Not sent, or sent without a usable answer; nothing ran on the device in its place.
        case kept(StepOutcome.KeptLocalReason)
        /// Cancelled. The request may have gone out: see ``wasCalled``, ``egress`` and ``costRecord``.
        case stopped
    }

    public let disposition: Placement
    /// The context built for the target; nil when the step was kept before one was built.
    public let egress: EgressPlan?
    /// `.notAsked` for every exit before an answer counted, a cancel while the question was up included.
    public let consent: EgressConsentResult
    /// Why the call failed, with ``StepOutcome/KeptLocalReason/remoteFailed``; nil otherwise, a cancel included.
    public let failure: (any Error)?
    /// The ledger record of the call, failed and stopped ones included; nil when nothing was billed.
    public let costRecord: CostLedger.Record?

    init(
        disposition: Placement, egress: EgressPlan? = nil, consent: EgressConsentResult = .notAsked,
        failure: (any Error)? = nil, costRecord: CostLedger.Record? = nil
    ) {
        self.disposition = disposition
        self.egress = egress
        self.consent = consent
        self.failure = failure
        self.costRecord = costRecord
    }

    /// Status and allow-listed headers of the response, when its usage carried them.
    public var responseInfo: RemoteResponseInfo? { costRecord?.usage?.responseInfo }

    /// The call was made, or answered by ``ResponseCache``.
    public var wasCalled: Bool { consent == .approved || consent == .notRequired }

    /// ``ResponseCache`` answered, so nothing was sent or billed.
    public var isFromCache: Bool {
        switch disposition {
        case .sent(_, let fromCache): fromCache
        // An answered call always has a record unless the cache answered it.
        case .kept(.emptyAnswer): costRecord == nil
        case .kept, .stopped: false
        }
    }
}
