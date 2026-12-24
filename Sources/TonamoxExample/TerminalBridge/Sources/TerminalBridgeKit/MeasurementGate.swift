import Foundation

/// Why a measurement cannot start now, in the order the screen names them.
public enum MeasurementBlocker: CaseIterable, Sendable {
    case chatBusy, batteryRunning, downloading, webServer, notActive, noLocalFile
    /// Only for what needs the expert cache: the comparison and the trace.
    case noExpertCache
    case lowPower, charging, tooHot
}

/// The phone and the app just before a measurement.
public struct MeasurementState: Sendable {
    public var present: Set<MeasurementBlocker>

    public init(_ present: Set<MeasurementBlocker> = []) {
        self.present = present
    }

    /// The first one in the way; nil when a measurement can start.
    public var blocker: MeasurementBlocker? {
        MeasurementBlocker.allCases.first(where: present.contains)
    }
}

/// Five taps within three seconds.
public struct RevealTaps: Sendable {
    private static let needed = 5
    private static let window: Duration = .seconds(3)
    private var recent: [ContinuousClock.Instant] = []

    public init() {}

    /// True on the tap that completes them; the count then starts again.
    public mutating func tap(at instant: ContinuousClock.Instant) -> Bool {
        recent.removeAll { instant - $0 > Self.window }
        recent.append(instant)
        guard recent.count >= Self.needed else { return false }
        recent.removeAll()
        return true
    }
}

/// When one reply of a measurement has taken too long to be worth waiting for.
public struct ReplyTimeLimits: Sendable {
    static let load: Duration = .seconds(600)
    static let firstWord: Duration = .seconds(300)
    static let reply: Duration = .seconds(600)

    private let startedAt: ContinuousClock.Instant
    private var loadedAt: ContinuousClock.Instant?
    private var firstWordAt: ContinuousClock.Instant?

    public init(startedAt: ContinuousClock.Instant) {
        self.startedAt = startedAt
    }

    /// The model is in memory, loaded now or before; only the first call counts.
    public mutating func loaded(at instant: ContinuousClock.Instant) {
        loadedAt = loadedAt ?? instant
    }

    public mutating func firstWord(at instant: ContinuousClock.Instant) {
        firstWordAt = firstWordAt ?? instant
    }

    public func isTooSlow(at instant: ContinuousClock.Instant) -> Bool {
        if let firstWordAt { return instant - firstWordAt > Self.reply }
        if let loadedAt { return instant - loadedAt > Self.firstWord }
        return instant - startedAt > Self.load
    }
}

/// Whether a file left memory far enough for the next load to read it from storage.
public enum PageDropRule {
    private static let share = 0.05

    /// True also when iOS does not say how much stayed: the export then shows it as not checked.
    public static func isDropped(residentBytes: Int?, fileBytes: Int) -> Bool {
        residentBytes.map { Double($0) <= share * Double(fileBytes) } ?? true
    }
}
