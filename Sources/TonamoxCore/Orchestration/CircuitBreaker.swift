import Foundation

/// Identifies one remote target for the circuit breaker: the provider's ``RemoteLLMProvider/cacheIdentity``
/// (id plus endpoint, never a secret) and the model.
public struct CircuitBreakerKey: Hashable, Sendable {
    public let providerIdentity: String
    public let modelID: String

    public init(providerIdentity: String, modelID: String) {
        self.providerIdentity = providerIdentity
        self.modelID = modelID
    }

    public init(_ target: RemoteTarget) {
        self.init(providerIdentity: target.provider.cacheIdentity, modelID: target.modelID)
    }
}

/// Per-target failure state, as a pure value: every transition takes the current time, nothing is persisted.
///
/// Closed until `failureThreshold` counted failures land within `failureWindow`; then open for `openDuration`;
/// then one probe is admitted. A successful probe closes it, a failed one reopens it for twice the previous
/// time, capped at `maxOpenDuration`. A success while closed clears the failure count.
///
/// Every admission carries a ``Ticket``; an outcome counts only when its ticket belongs to the current phase, so a
/// late answer from a call admitted before the breaker opened can neither resolve nor release someone else's probe.
public struct CircuitBreaker: Sendable, Equatable {
    /// Starting values from the esp32-iphone-agent project; not measured on this project's targets.
    public struct Thresholds: Sendable, Equatable {
        public var failureThreshold: Int
        public var failureWindow: TimeInterval
        public var openDuration: TimeInterval
        public var maxOpenDuration: TimeInterval

        public init(
            failureThreshold: Int = 3, failureWindow: TimeInterval = 60,
            openDuration: TimeInterval = 120, maxOpenDuration: TimeInterval = 600
        ) {
            self.failureThreshold = failureThreshold
            self.failureWindow = failureWindow
            self.openDuration = openDuration
            self.maxOpenDuration = maxOpenDuration
        }
    }

    public enum Phase: Sendable, Equatable {
        case closed
        /// Refusing until the date; the first admission after it becomes the probe.
        case open(until: Date)
        /// One probe is in flight; everything else is refused.
        case probing
    }

    /// Proof of one admission; pass it back with the call's outcome.
    public struct Ticket: Sendable, Hashable {
        /// The phase generation the call was admitted in.
        let generation: Int
        public let isProbe: Bool
    }

    /// Answer to ``admit(now:)``.
    public enum Admission: Sendable, Equatable {
        case allowed(Ticket)
        /// The single call allowed after the open period; report its result with this ticket.
        case probe(Ticket)
        /// `until` is nil while a probe is in flight.
        case refused(until: Date?)

        /// The ticket to report the outcome with; nil when refused.
        public var ticket: Ticket? {
            switch self {
            case .allowed(let ticket), .probe(let ticket): ticket
            case .refused: nil
            }
        }
    }

    /// How an outcome affects the breaker.
    public enum Verdict: Sendable, Equatable {
        case success
        case failure
        /// Says nothing about the target's health (cancellation, auth, declined consent).
        case neutral
    }

    public let settings: Thresholds
    public private(set) var current: Phase = .closed
    /// Open time used for the next reopening after a failed probe.
    public private(set) var nextOpenDuration: TimeInterval
    private var failureTimes: [Date] = []
    /// The expired open date a probe was taken from, restored when the probe is released.
    private var probeOpenedAt: Date?
    /// Bumped on every phase change; tickets from an earlier generation are stale.
    private var generation = 0

    public init(settings: Thresholds = Thresholds()) {
        self.settings = settings
        self.nextOpenDuration = settings.openDuration
    }

    public mutating func admit(now: Date) -> Admission {
        switch current {
            case .closed:
                return .allowed(Ticket(generation: generation, isProbe: false))
            case .open(let until):
                guard now >= until else { return .refused(until: until) }
                probeOpenedAt = until
                enter(.probing)
                return .probe(Ticket(generation: generation, isProbe: true))
            case .probing:
                return .refused(until: nil)
        }
    }

    /// Reports the outcome of the call admitted with `ticket`; ignored when the ticket is stale.
    public mutating func record(_ verdict: Verdict, ticket: Ticket, now: Date) {
        guard ticket.generation == generation else { return }
        switch (current, verdict) {
            case (.closed, .success):
                failureTimes.removeAll()
            case (.closed, .failure):
                failureTimes = failureTimes.filter { now.timeIntervalSince($0) <= settings.failureWindow }
                failureTimes.append(now)
                if failureTimes.count >= settings.failureThreshold {
                    reopen(now: now, for: settings.openDuration)
                }
            case (.probing, .success):
                close()
            case (.probing, .failure):
                reopen(now: now, for: min(nextOpenDuration * 2, settings.maxOpenDuration))
            case (.probing, .neutral):
                // Gives the slot back without judging the target.
                let until = probeOpenedAt ?? .distantPast
                probeOpenedAt = nil
                enter(.open(until: until))
            case (.closed, .neutral), (.open, _):
                break
        }
    }

    private mutating func enter(_ phase: Phase) {
        current = phase
        generation += 1
    }

    private mutating func reopen(now: Date, for duration: TimeInterval) {
        nextOpenDuration = duration
        enter(.open(until: now.addingTimeInterval(duration)))
        failureTimes.removeAll()
        probeOpenedAt = nil
    }

    private mutating func close() {
        enter(.closed)
        nextOpenDuration = settings.openDuration
        failureTimes.removeAll()
        probeOpenedAt = nil
    }

    // MARK: - Classification

    /// Transport errors that `URLSession` surfaces unwrapped through the providers.
    private static let countedURLErrorCodes: Set<URLError.Code> = [
        .notConnectedToInternet, .timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost,
        .dnsLookupFailed,
    ]

    /// Classifies an error thrown by a remote call. Counted: the transport `URLError`s above,
    /// ``TonamoxError/remoteUnreachable``, `remoteFailed(-1, _)` (no HTTP response or an in-stream error) and
    /// `remoteFailed` 429/5xx. Everything else, including 401/402/403, is neutral.
    public static func verdict(for error: any Error) -> Verdict {
        if error is CancellationError { return .neutral }
        if let urlError = error as? URLError {
            return countedURLErrorCodes.contains(urlError.code) ? .failure : .neutral
        }
        guard let tonamoxError = error as? TonamoxError else { return .neutral }
        switch tonamoxError {
            case .remoteUnreachable:
                return .failure
            case .remoteFailed(let status, _):
                return status == -1 || status == 429 || (500...599).contains(status) ? .failure : .neutral
            default:
                return .neutral
        }
    }
}

/// Thrown by ``CircuitBreakerRegistry/perform(_:_:)`` when the target's breaker refuses the call.
public struct CircuitOpenError: Error, Sendable, Equatable {
    /// When the next probe will be admitted; nil while a probe is in flight.
    public let until: Date?
}

/// The one place breaker state lives: create it once and hand the same instance to every caller that talks to
/// remote targets, so they all see the same state. Memory only.
public actor CircuitBreakerRegistry {
    private let settings: CircuitBreaker.Thresholds
    private let clock: @Sendable () -> Date
    private var breakers: [CircuitBreakerKey: CircuitBreaker] = [:]

    public init(settings: CircuitBreaker.Thresholds = .init(), clock: @escaping @Sendable () -> Date = { Date() }) {
        self.settings = settings
        self.clock = clock
    }

    /// Asks whether a call to `key` may go out now. Report the outcome of an admitted call with its ticket through
    /// ``record(_:ticket:for:)`` or ``record(error:ticket:for:)``; an unreported probe keeps the target refused.
    public func admit(_ key: CircuitBreakerKey) -> CircuitBreaker.Admission {
        var breaker = breakers[key] ?? CircuitBreaker(settings: settings)
        let admission = breaker.admit(now: clock())
        breakers[key] = breaker
        return admission
    }

    public func record(_ verdict: CircuitBreaker.Verdict, ticket: CircuitBreaker.Ticket, for key: CircuitBreakerKey) {
        var breaker = breakers[key] ?? CircuitBreaker(settings: settings)
        breaker.record(verdict, ticket: ticket, now: clock())
        breakers[key] = breaker
    }

    public func record(error: any Error, ticket: CircuitBreaker.Ticket, for key: CircuitBreakerKey) {
        record(CircuitBreaker.verdict(for: error), ticket: ticket, for: key)
    }

    /// Current state for `key` (a fresh closed breaker when none was recorded).
    public func state(for key: CircuitBreakerKey) -> CircuitBreaker {
        breakers[key] ?? CircuitBreaker(settings: settings)
    }

    /// Runs `operation` if the breaker admits it and records the outcome; throws ``CircuitOpenError`` without
    /// running it otherwise.
    public nonisolated func perform<T: Sendable>(
        _ key: CircuitBreakerKey, _ operation: @Sendable () async throws -> T
    ) async throws -> T {
        let ticket: CircuitBreaker.Ticket
        switch await admit(key) {
        case .refused(let until): throw CircuitOpenError(until: until)
        case .allowed(let admitted), .probe(let admitted): ticket = admitted
        }
        do {
            let value = try await operation()
            await record(.success, ticket: ticket, for: key)
            return value
        } catch {
            await record(error: error, ticket: ticket, for: key)
            throw error
        }
    }
}
