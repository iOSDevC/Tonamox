#if os(macOS)
/// Which of the assistant's step tasks (link, check, smoke) may still write its state. Starting a step or resetting
/// makes every earlier run stale: a run that outlives its cancellation (`connectUSB` ignores it, TD-116) must not
/// overwrite the next run's state or end it.
public struct IPhoneStepRuns: Equatable, Sendable {
    public struct Run: Equatable, Sendable {
        /// The iPhone the step started for; results are saved for this one, never for the current selection.
        public let udid: String
        let number: Int
    }

    public private(set) var active: Run?
    private var counter = 0

    public init() {}

    public var isBusy: Bool { active != nil }

    public mutating func begin(udid: String) -> Run {
        counter += 1
        let run = Run(udid: udid, number: counter)
        active = run
        return run
    }

    public func isCurrent(_ run: Run) -> Bool {
        active == run
    }

    /// The run ended; true when it was still the current one.
    @discardableResult
    public mutating func finish(_ run: Run) -> Bool {
        guard active == run else { return false }
        active = nil
        return true
    }

    /// Another iPhone was chosen or the steps were reset.
    public mutating func invalidate() {
        active = nil
    }
}
#endif
