import Foundation

// MARK: - Events

public enum MemoryPressureLevel: String, Sendable, Codable {
    case warning, critical
}

/// What ``ModelManager`` does about memory pressure when only one model is loaded.
public enum MemoryPressurePolicy: Sendable {
    /// Keeps the most recently used model, whatever the level: an app that holds the ``Tonamox`` that
    /// ``ModelManager/load(_:tools:temperature:topP:experts:onProgress:)`` returned can go on using it.
    case keepMostRecent
    /// On a critical event stops the running generations, which throw ``GenerationInterrupted``, and unloads every
    /// model. On a warning unloads a model that has an expert cache once its replies end. An instance held from
    /// before throws ``TonamoxError/modelNotLoaded`` afterwards: load the model again. An instance loaded with tools
    /// belongs to the caller: a critical event stops its generation, but only the app can release it, for example from
    /// its ``MemoryPressureHost``.
    case releaseLastModel
}

/// One period of memory pressure: every signal within 30 seconds of the first one belongs to it.
public struct MemoryPressureEvent: Sendable, Identifiable, Equatable {
    public enum Signal: String, Sendable, Codable {
        /// The system's memory pressure source.
        case pressureSource
        /// UIKit's memory warning notification.
        case appWarning
        /// ``ModelManager/respondToMemoryPressure(_:)``.
        case manual
    }

    public enum Reaction: String, Sendable, Codable {
        /// The last model stays loaded. Older ones are unloaded all the same.
        case none
        case releaseAfterReplies
        case stopAndRelease
    }

    public let id: UUID
    public let startedAt: Date
    /// What sent the first signal.
    public let origin: Signal
    /// The highest level so far.
    public internal(set) var level: MemoryPressureLevel
    /// The event's reaction so far. It stays after a later signal that finds nothing to do.
    public internal(set) var planned: Reaction
    /// What the newest signal sets off; ``Reaction/none`` for a repeated one.
    public internal(set) var current: Reaction
    public internal(set) var signalCount: Int
    /// The ``Model/id`` of every model loaded, or loading, with an expert cache.
    public internal(set) var expertCacheModelIDs: [String]
}

public enum MemoryPressurePhase: Sendable, Equatable {
    case began
    /// A critical signal after a warning, or a signal that found a model to unload that the event had not: one with
    /// an expert cache for a warning, one loaded again after the release for a critical signal.
    case escalated
    /// Another signal of the same event, with nothing new to do.
    case repeated
    case releasing
    case released(ModelRelease)
    /// The replies ended, but the model was already gone or the policy had changed, so nothing was unloaded.
    case releaseSkipped
}

// MARK: - Host

/// An app that takes part in ``ModelManager``'s reaction to memory pressure; set as
/// ``ModelManager/memoryPressureHost``.
@MainActor
public protocol MemoryPressureHost: AnyObject {
    /// Called on every signal and around a release, before the work the phase names.
    func memoryPressure(_ event: MemoryPressureEvent, _ phase: MemoryPressurePhase)
    /// Runs `release` once no reply uses the models and none can start until it returns. The default waits until no
    /// generation and no load of ``ModelManager/shared`` is running.
    func afterReplies(_ release: @escaping @MainActor () async -> Void) async
}

extension MemoryPressureHost {
    public func memoryPressure(_ event: MemoryPressureEvent, _ phase: MemoryPressurePhase) {}

    public func afterReplies(_ release: @escaping @MainActor () async -> Void) async {
        await ModelManager.shared.runWhenIdle(release)
    }
}

// MARK: - Tracker

/// Joins signals into events. Pure: the caller passes the time.
struct MemoryPressureTracker {
    /// From an event's first signal, not from its last one.
    static let window: Duration = .seconds(30)

    enum Verdict: Equatable {
        case begin, escalate, actAgain, repeated
    }

    private var firstSignal: ContinuousClock.Instant?
    private var highest = MemoryPressureLevel.warning

    mutating func receive(_ level: MemoryPressureLevel, manual: Bool, at now: ContinuousClock.Instant,
                          releaseRunning: Bool, holdsModels: Bool) -> Verdict {
        if releaseRunning { return .repeated }
        guard !manual, let firstSignal, now - firstSignal <= Self.window else {
            (firstSignal, highest) = (now, level)
            return .begin
        }
        guard level == .critical else { return .repeated }
        guard highest == .critical else {
            highest = .critical
            return .escalate
        }
        return holdsModels ? .actAgain : .repeated
    }
}

// MARK: - Reaction

/// ``ModelManager``'s memory pressure state.
struct MemoryPressureState {
    var tracker = MemoryPressureTracker()
    var latest: MemoryPressureEvent?
    var stopping: Task<Void, Never>?
    /// A release waiting for the replies to end; at most one.
    var waiting: Task<Void, Never>?
    /// The event `waiting` unloads for; a stop-and-release clears it, and the wait then ends without unloading.
    var releaseDue: MemoryPressureEvent?
}

extension ModelManager {

    static let pressureReleaseTimeout: Duration = .seconds(20)

    /// Runs the handler of the system's memory signals by hand, and returns once the release it started has ended.
    ///
    /// A call is always a new event, except while a stop-and-release is running, which it joins. It obeys
    /// ``memoryPressurePolicy`` and tells ``memoryPressureHost`` like any other event.
    @discardableResult
    public func respondToMemoryPressure(_ level: MemoryPressureLevel) async -> MemoryPressureEvent {
        let (event, release) = handleMemoryPressure(level, from: .manual)
        await release?.value
        return newest(event)
    }

    func receiveMemoryPressure(_ level: MemoryPressureLevel, from origin: MemoryPressureEvent.Signal) {
        handleMemoryPressure(level, from: origin)
    }

    /// Everything up to the first wait happens before this returns, so a second signal in the same turn of the main
    /// actor finds the release already running.
    @discardableResult
    private func handleMemoryPressure(
        _ level: MemoryPressureLevel, from origin: MemoryPressureEvent.Signal
    ) -> (event: MemoryPressureEvent, release: Task<Void, Never>?) {
        let reaction = reaction(to: level)
        let verdict = pressure.tracker.receive(level, manual: origin == .manual, at: now(),
                                               releaseRunning: pressure.stopping != nil, holdsModels: holdsMemory)
        guard verdict != .begin, var event = pressure.latest else {
            let event = MemoryPressureEvent(id: UUID(), startedAt: .now, origin: origin, level: level,
                                            planned: reaction, current: reaction, signalCount: 1,
                                            expertCacheModelIDs: expertCacheModelIDs)
            return react(event, .began, with: reaction)
        }
        event.signalCount += 1
        let acts = switch verdict {
        case .repeated: reaction == .releaseAfterReplies && event.planned == .none
        case .begin, .escalate: true
        case .actAgain: reaction != .none
        }
        guard acts else { return react(event, .repeated, with: .none) }
        if level == .critical { event.level = level }
        // An event that already unloaded its model keeps saying so.
        if reaction != .none { event.planned = reaction }
        event.expertCacheModelIDs += expertCacheModelIDs.filter { !event.expertCacheModelIDs.contains($0) }
        return react(event, .escalated, with: reaction)
    }

    private func reaction(to level: MemoryPressureLevel) -> MemoryPressureEvent.Reaction {
        guard memoryPressurePolicy == .releaseLastModel else { return .none }
        return switch level {
        case .critical: holdsMemory ? .stopAndRelease : .none
        case .warning: expertCacheModelIDs.isEmpty ? .none : .releaseAfterReplies
        }
    }

    /// A model loaded, loading, still being freed or generating.
    private var holdsMemory: Bool {
        hasInstancesInMemory || hasRunningLoads || lifecycle.runningGenerations > 0
    }

    private func react(_ event: MemoryPressureEvent, _ phase: MemoryPressurePhase,
                       with reaction: MemoryPressureEvent.Reaction)
        -> (event: MemoryPressureEvent, release: Task<Void, Never>?) {
        var event = event
        event.current = reaction
        pressure.latest = event
        memoryPressureHost?.memoryPressure(event, phase)
        switch reaction {
        case .stopAndRelease:
            return (event, stopAndRelease(event))
        case .releaseAfterReplies:
            evictAllButMostRecent()
            return (event, releaseAfterReplies(event))
        case .none:
            // A stop already running frees every model, and evicting one now could cut into its decode.
            if pressure.stopping == nil { evictAllButMostRecent() }
            return (event, pressure.stopping)
        }
    }

    private func stopAndRelease(_ event: MemoryPressureEvent) -> Task<Void, Never> {
        pressure.releaseDue = nil
        memoryPressureHost?.memoryPressure(event, .releasing)
        // Stopped before anything is unloaded, so no generation is mid-token on a model being freed.
        lifecycle.interruptRunning(.memoryPressure)
        let release = Task {
            let outcome = await cancelLoadsAndEvictAllAndWait(timeout: Self.pressureReleaseTimeout)
            pressure.stopping = nil
            memoryPressureHost?.memoryPressure(newest(event), .released(outcome))
        }
        pressure.stopping = release
        return release
    }

    private func releaseAfterReplies(_ event: MemoryPressureEvent) -> Task<Void, Never> {
        if pressure.releaseDue == nil { pressure.releaseDue = event }
        if let waiting = pressure.waiting { return waiting }
        let release: @MainActor () async -> Void = { [self] in
            guard let event = pressure.releaseDue else { return }
            guard memoryPressurePolicy == .releaseLastModel, hasLoadedExpertCache else {
                memoryPressureHost?.memoryPressure(newest(event), .releaseSkipped)
                return
            }
            memoryPressureHost?.memoryPressure(newest(event), .releasing)
            let outcome = await evictAllAndWait(timeout: Self.pressureReleaseTimeout)
            // A critical signal during the wait took the release over, and reports it.
            guard pressure.releaseDue == event else { return }
            memoryPressureHost?.memoryPressure(newest(event), .released(outcome))
        }
        let waiting = Task {
            if let host = memoryPressureHost {
                await host.afterReplies(release)
            } else {
                await runWhenIdle(release)
            }
            (pressure.waiting, pressure.releaseDue) = (nil, nil)
        }
        pressure.waiting = waiting
        return waiting
    }

    /// `event` with the signals counted since.
    private func newest(_ event: MemoryPressureEvent) -> MemoryPressureEvent {
        pressure.latest.flatMap { $0.id == event.id ? $0 : nil } ?? event
    }

    /// Runs `release` once no registered generation and no load is running.
    func runWhenIdle(_ release: @MainActor () async -> Void) async {
        while lifecycle.runningGenerations > 0 || hasRunningLoads {
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
        }
        await release()
    }
}
