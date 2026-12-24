import Foundation

/// TonamoxCore's `MemoryPressureLevel`, `MemoryPressureEvent.Signal` and `.Reaction` by raw value: the Kit does not
/// import it.
public enum MemoryEventLevel: String, Codable, Hashable, Sendable {
    case warning, critical
}

public enum MemoryEventOrigin: String, Codable, Hashable, Sendable {
    case pressureSource, appWarning
    /// The app ran the handler itself: iOS warned of nothing.
    case manual
}

public enum MemoryEventReaction: String, Codable, Hashable, Sendable {
    case none, releaseAfterReplies, stopAndRelease
}

/// What was using the model when the signal came.
public enum MemoryEventActivity: String, Codable, Hashable, Sendable {
    case idle, reply, load, battery, server
}

/// The app's and the whole iPhone's memory at one moment; nil for a figure iOS did not give.
public struct MemorySample: Codable, Hashable, Sendable {
    public enum Stage: String, Codable, Sendable {
        case signal, release
    }

    /// The moment `milliseconds` counts from.
    public let countedFrom: Stage
    /// As really taken; 0 is the reading before anything is done.
    public let milliseconds: Int
    public let footprintBytes: Int?
    public let availableBytes: Int?
    /// Of the whole iPhone.
    public let wiredBytes: Int?
    /// Of the whole iPhone.
    public let freeBytes: Int?

    public init(countedFrom: Stage, milliseconds: Int, footprintBytes: Int?, availableBytes: Int?, wiredBytes: Int?,
                freeBytes: Int?) {
        self.countedFrom = countedFrom
        self.milliseconds = milliseconds
        self.footprintBytes = footprintBytes
        self.availableBytes = availableBytes
        self.wiredBytes = wiredBytes
        self.freeBytes = freeBytes
    }
}

/// One memory event, saved before anything is stopped or unloaded.
public struct MemoryEventEntry: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    /// The launch it happened in.
    public let launchID: UUID
    public let startedAt: Date
    public let origin: MemoryEventOrigin
    /// The highest so far.
    public var level: MemoryEventLevel
    public var reaction: MemoryEventReaction
    /// «Reaccionar a los avisos de memoria» when it began.
    public let reactionEnabled: Bool
    public var signalCount: Int
    public let activity: MemoryEventActivity
    /// Nil when no model was in memory or loading.
    public var modelTitle: String?
    /// The size asked for; nil without an expert cache.
    public var expertCacheBytes: Int?
    /// Nil until the release ends, or when there was none.
    public var outcome: BackgroundReleaseOutcome?
    public var milliseconds: Int?
    public var samples: [MemorySample] = []

    public init(id: UUID, launchID: UUID, startedAt: Date, origin: MemoryEventOrigin, level: MemoryEventLevel,
                reaction: MemoryEventReaction, reactionEnabled: Bool, signalCount: Int = 1,
                activity: MemoryEventActivity, modelTitle: String?, expertCacheBytes: Int?) {
        self.id = id
        self.launchID = launchID
        self.startedAt = startedAt
        self.origin = origin
        self.level = level
        self.reaction = reaction
        self.reactionEnabled = reactionEnabled
        self.signalCount = signalCount
        self.activity = activity
        self.modelTitle = modelTitle
        self.expertCacheBytes = expertCacheBytes
    }

    /// How much less memory the whole iPhone has wired `after` the release began, one of ``MemorySampler/delays``;
    /// negative when it grew. Nil without both figures.
    public func wiredDropBytes(after delay: Duration) -> Int? {
        let next = MemorySampler.delays.first { $0 > delay }
        let taken = samples.filter { $0.countedFrom == .release }
        let later = taken.first { sample in
            let time = Duration.milliseconds(sample.milliseconds)
            return time >= delay && time < next ?? .seconds(Int.max)
        }
        guard let before = taken.first(where: { $0.milliseconds == 0 })?.wiredBytes, let after = later?.wiredBytes
        else { return nil }
        return before - after
    }
}

/// The last memory events, newest first.
public struct MemoryEventLog: Hashable, Sendable {
    public static let limit = 20
    public static let defaultsKey = "terminal.memoryEvents.v1"

    public private(set) var entries: [MemoryEventEntry]

    public init(entries: [MemoryEventEntry] = []) {
        self.entries = Array(entries.prefix(Self.limit))
    }

    /// Damaged data reads as empty, and an entry this build cannot read is left out.
    public init(data: Data?) {
        let decoded = data.flatMap { try? JSONDecoder().decode([LenientElement<MemoryEventEntry>].self, from: $0) }
        self.init(entries: (decoded ?? []).compactMap(\.value))
    }

    /// When full, the oldest entry that was only logged goes first: iOS can repeat warnings for hours, and they would
    /// push out the events that unloaded a model.
    public mutating func add(_ entry: MemoryEventEntry) {
        entries.insert(entry, at: 0)
        guard entries.count > Self.limit else { return }
        entries.remove(at: entries.dropFirst().lastIndex { $0.reaction == .none } ?? entries.count - 1)
    }

    /// Nothing when the entry is already gone.
    public mutating func update(_ id: UUID, _ change: (inout MemoryEventEntry) -> Void) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        change(&entries[index])
    }

    // MARK: Storage

    public static func stored(in defaults: UserDefaults) -> MemoryEventLog {
        MemoryEventLog(data: defaults.data(forKey: defaultsKey))
    }

    public func store(in defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }
}

/// Reads the memory at the signal and again when the release begins, then at fixed times after either.
@MainActor
public final class MemorySampler {
    /// llama.cpp can keep GPU memory wired for 3 minutes after its last use, which only the last one can show.
    public nonisolated static let delays: [Duration] = [1, 2, 5, 10, 20, 30, 240].map { .seconds($0) }

    private let clock: any BridgeClock
    private let read: (MemorySample.Stage, Int) -> MemorySample
    private var pending: Task<Void, Never>?

    /// `read` gets the milliseconds since the stage began.
    public init(clock: any BridgeClock = SystemBridgeClock(),
                read: @escaping (MemorySample.Stage, Int) -> MemorySample) {
        self.clock = clock
        self.read = read
    }

    /// Readings are still to come.
    public var isSampling: Bool { pending != nil }

    /// Records the first reading before it returns, and drops the ones still pending of an earlier stage. Without
    /// `followsUp` there is only that one: in the background the later ones would come late or never.
    public func start(_ stage: MemorySample.Stage, followsUp: Bool = true,
                      record: @escaping (MemorySample) -> Void) {
        stop()
        record(read(stage, 0))
        guard followsUp else { return }
        let start = clock.now()
        pending = Task { [weak self, clock, read] in
            for delay in Self.delays {
                try? await clock.sleep(for: start + delay - clock.now())
                guard !Task.isCancelled else { return }
                record(read(stage, Int((clock.now() - start) / .milliseconds(1))))
            }
            self?.pending = nil
        }
    }

    public func stop() {
        pending?.cancel()
        pending = nil
    }
}

/// «Reaccionar a los avisos de memoria»: on unless the user turned it off.
public struct MemoryReactionPreference {
    public static let defaultsKey = "terminal.memoryReaction.v1"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var isOn: Bool {
        get { defaults.object(forKey: Self.defaultsKey) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Self.defaultsKey) }
    }
}

/// What a memory event does to a capability run on an on-disk model.
public enum BatteryMemoryStop: Equatable, Sendable {
    /// The probe goes back to not run, without a grade, and the run ends.
    case stopNow
    /// The probe in progress ends and is graded, then the run ends: with the cache now off, going on would mix rows
    /// with and without it in one report.
    case stopAfterProbe
    case goOn

    /// `isWaiting`: the probe has not got its turn to use the model yet, so it would run without the cache.
    public static func decision(level: MemoryEventLevel, cacheWasOn: Bool, isPaused: Bool,
                                isWaiting: Bool = false) -> BatteryMemoryStop {
        // A pause outlives the unload: the next probe loads the model again.
        if level == .critical, !isPaused { return .stopNow }
        if cacheWasOn, isWaiting, !isPaused { return .stopNow }
        return cacheWasOn ? .stopAfterProbe : .goOn
    }
}
