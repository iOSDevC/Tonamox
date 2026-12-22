#if os(macOS)
/// State of the Mac assistant's steps 1-2 for one chosen iPhone, without I/O: the app runs the dials and feeds the
/// results back. Every dial carries the epoch it started in; a result from an older epoch (another iPhone, a
/// cable pulled, a server that stopped answering) is dropped.
public struct IPhoneLinkState: Equatable, Sendable {
    public enum ServerStatus: Equatable, Sendable {
        case idle
        case checking
        case listening
        case unreachable(String)
    }

    public enum ProbeStatus: Equatable, Sendable {
        case notRun
        case running
        case passed
        case refused(String)
    }

    public enum ProbeOutcome: Equatable, Sendable {
        case passed
        case refused(String)
        /// The probe task was cancelled; nothing was learned about the server.
        case cancelled
    }

    public struct Attempt: Equatable, Sendable {
        public let udid: String
        let epoch: Int
    }

    public struct PickerRow: Equatable, Sendable {
        /// Exactly the selection value, so the picker always has a row matching it.
        public let tag: String
        public let isAttached: Bool

        public init(tag: String, isAttached: Bool) {
            self.tag = tag
            self.isAttached = isAttached
        }
    }

    /// Connect-only reachability cannot see a server restarted between two polls, so a finished probe is redone
    /// on this cadence while the server answers.
    public static let probeRefreshInterval: Duration = .seconds(60)

    public private(set) var selectedUDID: String?
    public private(set) var route: USBMuxRoute = .absent
    public private(set) var server: ServerStatus = .idle
    public private(set) var probe: ProbeStatus = .notRun
    private var probeFinishedAt: ContinuousClock.Instant?
    private var epoch = 0
    /// Set while a timed run uses the phone (step 5b): no reach dial or probe starts, forced or not, because an
    /// extra request would land inside the run's timings.
    public var isMeasuring = false

    public init(selectedUDID: String? = nil) {
        self.selectedUDID = selectedUDID
    }

    public mutating func select(_ udid: String?) {
        guard udid != selectedUDID else { return }
        selectedUDID = udid
        route = .absent
        reset()
    }

    /// The selected iPhone's current route; leaving USB ends whatever was in flight.
    public mutating func update(route newRoute: USBMuxRoute) {
        guard selectedUDID != nil, newRoute != route else { return }
        let wasUSB = route.isUSB
        route = newRoute
        if wasUSB || !newRoute.isUSB { reset() }
    }

    /// A connect-only dial to start now, or `nil` when no USB iPhone is selected.
    public mutating func beginReach() -> Attempt? {
        guard let selectedUDID, route.isUSB, !isMeasuring else { return nil }
        if server == .idle { server = .checking }
        return Attempt(udid: selectedUDID, epoch: epoch)
    }

    public mutating func finishReach(_ attempt: Attempt, listening: Bool, problem: String) {
        guard attempt.epoch == epoch else { return }
        if listening {
            server = .listening
        } else {
            reset()
            server = .unreachable(problem)
        }
    }

    /// Whether the keyless probe should run: the server answers and the probe never ran, was cancelled or is
    /// older than ``probeRefreshInterval``.
    public func needsProbe(now: ContinuousClock.Instant) -> Bool {
        guard server == .listening else { return false }
        switch probe {
        case .notRun: return true
        case .running: return false
        case .passed, .refused: return probeFinishedAt.map { now - $0 >= Self.probeRefreshInterval } ?? true
        }
    }

    /// Starts the probe when ``needsProbe(now:)`` holds, or on demand (`force`) while the server answers.
    public mutating func beginProbe(now: ContinuousClock.Instant, force: Bool = false) -> Attempt? {
        guard let selectedUDID, server == .listening, probe != .running, !isMeasuring,
              force || needsProbe(now: now) else {
            return nil
        }
        probe = .running
        return Attempt(udid: selectedUDID, epoch: epoch)
    }

    public mutating func finishProbe(_ attempt: Attempt, outcome: ProbeOutcome, now: ContinuousClock.Instant) {
        guard attempt.epoch == epoch, probe == .running else { return }
        switch outcome {
        case .passed:
            probe = .passed
            probeFinishedAt = now
        case .refused(let reason):
            probe = .refused(reason)
            probeFinishedAt = now
        case .cancelled:
            probe = .notRun
            probeFinishedAt = nil
        }
    }

    /// Picker rows for the attached USB iPhones plus, when the remembered choice is not attached, a row for it.
    public static func pickerRows(selected: String?, attached serials: [String]) -> [PickerRow] {
        let key = selected.map(USBMuxDevice.normalizedUDID)
        var rows = serials.map { serial in
            let isSelected = USBMuxDevice.normalizedUDID(serial) == key
            return PickerRow(tag: isSelected ? selected ?? serial : serial, isAttached: true)
        }
        if let selected, !rows.contains(where: { $0.tag == selected }) {
            rows.append(PickerRow(tag: selected, isAttached: false))
        }
        return rows
    }

    private mutating func reset() {
        epoch += 1
        server = .idle
        probe = .notRun
        probeFinishedAt = nil
    }
}
#endif
