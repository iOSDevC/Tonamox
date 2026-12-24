import Foundation
import OSLog
import TerminalBridgeKit
import TonamoxCore
import TonamoxServer

/// The app's side of `ModelManager`'s reaction to memory pressure: stops what uses the model on disk, turns its expert
/// cache off, says so and logs every event with its figures.
@MainActor @Observable
final class MemoryPressureController: MemoryPressureHost {
    /// Off, events are still logged with their figures, but nothing is stopped or unloaded.
    var reactsToPressure: Bool {
        didSet {
            MemoryReactionPreference().isOn = reactsToPressure
            applyPolicy()
        }
    }

    private struct LiveEvent {
        let sampler: MemorySampler
        var releaseStart: ContinuousClock.Instant?
        var turnedCacheOff = false
        /// It is to unload a model and has not done it yet.
        var awaitsRelease = false
    }

    @ObservationIgnored private let chat: TerminalChatViewModel
    @ObservationIgnored private let webServer: WebServerController
    @ObservationIgnored private let capabilities: CapabilityRunner
    @ObservationIgnored private var liveEvents: [MemoryPressureEvent.ID: LiveEvent] = [:]
    @ObservationIgnored private var isInForeground = true

    private static let log = Logger(subsystem: "io.iosdevc.Tonamox.Remote", category: "memoryEvents")

    init(chat: TerminalChatViewModel, webServer: WebServerController, capabilities: CapabilityRunner) {
        self.chat = chat
        self.webServer = webServer
        self.capabilities = capabilities
        reactsToPressure = MemoryReactionPreference().isOn
        applyPolicy()
        ModelManager.shared.memoryPressureHost = self
    }

    private func applyPolicy() {
        ModelManager.shared.memoryPressurePolicy = reactsToPressure ? .releaseLastModel : .keepMostRecent
    }

    /// Runs the handler of the system's signals by hand, switch included; returns once its release has ended. Samples
    /// go on being added to the logged entry afterwards.
    func runHandler(_ level: MemoryPressureLevel) async -> MemoryEventEntry {
        let event = await ModelManager.shared.respondToMemoryPressure(level)
        return MemoryEventLog.stored(in: .standard).entries.first { $0.id == event.id } ?? makeEntry(event)
    }

    /// The background release has a log of its own.
    func leftApp() {
        isInForeground = false
        for live in liveEvents.values { live.sampler.stop() }
    }

    func returnedToForeground() {
        isInForeground = true
    }

    /// An app that ended with an expert cache in use starts without it. Call it before any load.
    static func turnOffCacheLeftOn() {
        guard let mark = ExpertCacheMarkStore().takeLeftover() else { return }
        ExpertCacheTurnedOffStore().turnOff(modelID: mark.modelID, title: mark.modelTitle, reason: .appClosed)
    }

    // MARK: Host

    func memoryPressure(_ event: MemoryPressureEvent, _ phase: MemoryPressurePhase) {
        switch phase {
        case .began:
            begin(event)
            react(to: event)
        case .escalated:
            // The model with the cache can have been loaded after the event began.
            updateEntry(event) { entry in
                guard entry.expertCacheBytes == nil, let modelID = event.expertCacheModelIDs.first else { return }
                entry.modelTitle = title(of: modelID) ?? entry.modelTitle
                entry.expertCacheBytes = Self.cacheBytes(of: modelID)
            }
            react(to: event)
        case .repeated:
            updateEntry(event) { _ in }
        case .releasing:
            liveEvents[event.id]?.releaseStart = .now
            // A second release of the same event replaces the figures of the first.
            updateEntry(event) { entry in
                entry.outcome = nil
                entry.milliseconds = nil
                entry.samples.removeAll { $0.countedFrom == .release }
            }
            sample(event.id, from: .release)
        case .released(let release):
            released(event, BackgroundReleaseOutcome(release))
        case .releaseSkipped:
            releaseSkipped(event)
        }
        Self.log.notice("""
            \(String(describing: phase), privacy: .public) \(event.level.rawValue, privacy: .public) from \
            \(event.origin.rawValue, privacy: .public), \(event.planned.rawValue, privacy: .public), signals \
            \(event.signalCount, privacy: .public)
            """)
    }

    /// In the turnstile, where every load and every reply of a model on disk waits; at most two are ahead of it.
    func afterReplies(_ release: @escaping @MainActor () async -> Void) async {
        while !Task.isCancelled {
            do {
                return try await webServer.turnstile.run { await release() }
            } catch ServedModelError.busy {
                try? await Task.sleep(for: .milliseconds(250))
            } catch {
                return
            }
        }
    }

    // MARK: Reaction

    /// Runs before the SDK interrupts or unloads anything, so each stopped reply knows why it stopped.
    private func react(to event: MemoryPressureEvent) {
        guard event.current != .none else { return }
        liveEvents[event.id]?.awaitsRelease = true
        let isManual = event.origin == .manual
        if event.current == .stopAndRelease {
            chat.interruptForMemory(isManual: isManual)
            webServer.unloadedForMemory(isManual: isManual)
        }
        capabilities.interruptForMemory(level: event.current == .stopAndRelease ? .critical : .warning,
                                        cacheWasOn: !event.expertCacheModelIDs.isEmpty, isManual: isManual)
        turnCachesOff(event)
    }

    private func turnCachesOff(_ event: MemoryPressureEvent) {
        let store = ExpertCacheTurnedOffStore()
        let reason: ExpertCacheTurnedOff.Cause = event.current == .stopAndRelease ? .memoryCritical
            : .memoryWarning
        let turnedOff = event.expertCacheModelIDs.filter { modelID in
            store.turnOff(modelID: modelID, title: title(of: modelID) ?? modelID, reason: reason)
        }
        guard !turnedOff.isEmpty else { return }
        liveEvents[event.id]?.turnedCacheOff = true
        // The selected choice carries the setting.
        chat.refreshCatalog()
    }

    private func released(_ event: MemoryPressureEvent, _ outcome: BackgroundReleaseOutcome) {
        let live = liveEvents[event.id]
        let stoppedReplies = event.planned == .stopAndRelease
        closeWaiting(event, othersAs: stoppedReplies ? .cancelled : outcome)
        updateEntry(event) { entry in
            entry.outcome = outcome
            entry.milliseconds = live?.releaseStart.map { Int((ContinuousClock.now - $0) / .milliseconds(1)) }
        }
        ExpertCacheMarkStore().clearIfNothingLoaded()
        if stoppedReplies {
            webServer.memoryReleaseEnded()
        } else {
            webServer.reloadIfCopyWasReplaced()
        }
        guard outcome != .cancelled else { return }
        chat.noteUnloaded(MemoryPressureText.releaseNotice(
            level: stoppedReplies ? .critical : .warning, outcome: outcome,
            cacheTurnedOff: live?.turnedCacheOff ?? false, isManual: event.origin == .manual))
    }

    /// The model was already gone, or the user turned the reaction off during the wait; its cache is off all the same.
    private func releaseSkipped(_ event: MemoryPressureEvent) {
        let live = liveEvents[event.id]
        closeWaiting(event, othersAs: .cancelled)
        updateEntry(event) { $0.outcome = .cancelled }
        ExpertCacheMarkStore().clearIfNothingLoaded()
        webServer.reloadIfCopyWasReplaced()
        if live?.turnedCacheOff == true { chat.noteUnloaded(MemoryPressureText.cacheOff) }
    }

    /// Ends the wait of `event` and of the others that waited for the same replies: the SDK only reports the one it
    /// unloaded for, and a log entry left open would read as pending.
    private func closeWaiting(_ event: MemoryPressureEvent, othersAs outcome: BackgroundReleaseOutcome) {
        liveEvents[event.id]?.awaitsRelease = false
        for id in liveEvents.filter({ $0.value.awaitsRelease }).keys {
            liveEvents[id]?.awaitsRelease = false
            updateLog { $0.update(id) { $0.outcome = outcome } }
        }
    }

    // MARK: Log

    private func begin(_ event: MemoryPressureEvent) {
        updateLog { $0.add(makeEntry(event)) }
        liveEvents = liveEvents.filter { $0.value.awaitsRelease || $0.value.sampler.isSampling }
        liveEvents[event.id] = LiveEvent(sampler: MemorySampler(read: Self.reading))
        sample(event.id, from: .signal)
    }

    private func sample(_ id: MemoryPressureEvent.ID, from stage: MemorySample.Stage) {
        liveEvents[id]?.sampler.start(stage, followsUp: isInForeground) { [weak self] sample in
            self?.updateLog { $0.update(id) { $0.samples.append(sample) } }
        }
    }

    private static func reading(from stage: MemorySample.Stage, milliseconds: Int) -> MemorySample {
        let memory = SystemMemoryReading.current()
        return MemorySample(countedFrom: stage, milliseconds: milliseconds, footprintBytes: memory.footprintBytes,
                            availableBytes: memory.availableBytes, wiredBytes: memory.wiredBytes,
                            freeBytes: memory.freeBytes)
    }

    private func makeEntry(_ event: MemoryPressureEvent) -> MemoryEventEntry {
        let modelID = event.expertCacheModelIDs.first ?? modelInMemory?.id
        return MemoryEventEntry(
            id: event.id, launchID: BackgroundModelRelease.launchID, startedAt: event.startedAt,
            origin: MemoryEventOrigin(event.origin), level: MemoryEventLevel(event.level),
            reaction: MemoryEventReaction(event.planned), reactionEnabled: reactsToPressure,
            signalCount: event.signalCount, activity: activity, modelTitle: modelID.flatMap(title(of:)),
            expertCacheBytes: event.expertCacheModelIDs.first.flatMap(Self.cacheBytes(of:)))
    }

    private static func cacheBytes(of modelID: String) -> Int? {
        ExpertCachePreferences().setting(for: modelID)?.bytes
    }

    private func updateEntry(_ event: MemoryPressureEvent, _ change: (inout MemoryEventEntry) -> Void) {
        updateLog { log in
            log.update(event.id) { entry in
                entry.level = MemoryEventLevel(event.level)
                entry.reaction = MemoryEventReaction(event.planned)
                entry.signalCount = event.signalCount
                change(&entry)
            }
        }
    }

    private func updateLog(_ change: (inout MemoryEventLog) -> Void) {
        var events = MemoryEventLog.stored(in: .standard)
        change(&events)
        events.store(in: .standard)
    }

    // MARK: What was running

    private var activity: MemoryEventActivity {
        if ModelManager.shared.hasRunningLoads { return .load }
        if capabilities.isUsingModelOnDisk { return .battery }
        if chat.isUsingModelOnDisk { return .reply }
        return webServer.isServingModelOnDisk && webServer.turnstile.isBusy ? .server : .idle
    }

    private var modelInMemory: Model? {
        ModelManager.shared.states.first { $0.value == .ready || $0.value.isActive }?.key
    }

    private func title(of modelID: String) -> String? {
        let choice = chat.catalog.selectable.first { choice in
            guard case .onDisk(let weights) = choice.kind else { return false }
            return weights.id == modelID
        }
        return choice?.title ?? ModelManager.shared.states.keys.first { $0.id == modelID }?.displayName
    }
}

extension ModelChoice {
    /// Whether a memory event stops a reply of this engine: a remote or Apple Intelligence reply holds none of the
    /// app's model memory, so it goes on.
    var holdsModelMemory: Bool {
        if case .onDisk = kind { return true }
        return false
    }
}

extension ExpertCacheMarkStore {
    /// For the unloads that skip ``SharedModelCache``.
    @MainActor
    func clearIfNothingLoaded() {
        guard !ModelManager.shared.hasInstancesInMemory, !ModelManager.shared.hasRunningLoads else { return }
        clear()
    }
}

private extension MemoryEventLevel {
    init(_ level: MemoryPressureLevel) {
        self = switch level {
        case .warning: .warning
        case .critical: .critical
        }
    }
}

private extension MemoryEventOrigin {
    init(_ signal: MemoryPressureEvent.Signal) {
        self = switch signal {
        case .pressureSource: .pressureSource
        case .appWarning: .appWarning
        case .manual: .manual
        }
    }
}

private extension MemoryEventReaction {
    init(_ reaction: MemoryPressureEvent.Reaction) {
        self = switch reaction {
        case .none: .none
        case .releaseAfterReplies: .releaseAfterReplies
        case .stopAndRelease: .stopAndRelease
        }
    }
}
