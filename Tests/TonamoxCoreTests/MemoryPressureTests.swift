import Darwin
import Foundation
import Testing
@testable import TonamoxCore

/// ``ModelManager``'s reaction to memory signals entered by hand. Nothing here reaches llama.cpp or the OS signals.
@MainActor
struct MemoryPressureTests {

    private let folder: SparseGGUFFolder
    private let mixture: Model
    private let device = FakeDevice()
    private let clock = ManualTime()
    private let lifecycle = BackgroundLifecycle(notificationCenter: NotificationCenter(), didEnterBackground: nil,
                                                willEnterForeground: nil)

    init() throws {
        folder = try SparseGGUFFolder()
        mixture = try folder.mixture(named: "mixture.gguf")
    }

    private func cached(of model: Model? = nil) throws -> Model {
        (model ?? mixture).withExpertCache(try #require(ExpertCacheOptions(bytes: 2 << 30, reads: .mapped)))
    }

    private func newManager(_ policy: MemoryPressurePolicy = .releaseLastModel) -> ModelManager {
        let (device, clock) = (device, clock)
        // The reader decides the budget: enough for two models.
        let manager = HardwareProfile.$availableMemoryReaderOverride.withValue({ 32 << 30 }) {
            ModelManager(makeInstance: { model, sampling, _, _ in
                let backend = FakeCopy(name: model.expertCache == nil ? "off" : "cache", device: device)
                return Tonamox(engine: TonamoxEngine(model: model, backend: backend), sampling: sampling)
            }, lifecycle: lifecycle, observesSystemMemory: false, now: { clock.now })
        }
        manager.memoryPressurePolicy = policy
        return manager
    }

    private func load(_ model: Model, in manager: ModelManager) async throws {
        _ = try await HardwareProfile.$availableMemoryReaderOverride.withValue({ 32 << 30 }) {
            try await manager.load(model, experts: .cpu)
        }
    }

    /// A manager with `model` loaded, and a host that writes to the same list as the device.
    private func loaded(_ model: Model, _ policy: MemoryPressurePolicy = .releaseLastModel)
        async throws -> (ModelManager, RecordingHost) {
        let (manager, host) = (newManager(policy), RecordingHost(device: device))
        manager.memoryPressureHost = host
        try await load(model, in: manager)
        device.events = []
        return (manager, host)
    }

    // MARK: Critical

    @Test func aCriticalStopsTheReplyAndThenUnloadsTheOnlyModel() async throws {
        let (manager, host) = try await loaded(mixture)
        let device = device
        let reply = lifecycle.register { device.events.append("interrupt \($0)") }
        defer { lifecycle.unregister(reply) }

        manager.receiveMemoryPressure(.critical, from: .pressureSource)
        #expect(device.events == ["began", "releasing", "interrupt memoryPressure"], "stopped before it returns")
        try await waitUntil { host.releases == [.released] }

        #expect(device.events == ["began", "releasing", "interrupt memoryPressure", "unload off", "freed off",
                                  "released"])
        #expect(host.last?.planned == .stopAndRelease && host.last?.level == .critical)
        #expect(!manager.hasInstancesInMemory && manager.state(for: mixture) == .idle)
    }

    @Test func aRunningGenerationKeepsItsText() async throws {
        let backend = SlowFakeBackend()
        let (model, lifecycle, clock) = (mixture, lifecycle, clock)
        let manager = ModelManager(makeInstance: { _, sampling, _, _ in
            Tonamox(engine: TonamoxEngine(model: model, backend: backend, lifecycle: lifecycle), sampling: sampling)
        }, lifecycle: lifecycle, observesSystemMemory: false, now: { clock.now })
        manager.memoryPressurePolicy = .releaseLastModel
        let llm = try await HardwareProfile.$availableMemoryReaderOverride.withValue({ 32 << 30 }) {
            try await manager.load(model, experts: .cpu)
        }
        let reply = Task { try await llm.engine.generate(prompt: "x", maxTokens: 5_000) { _ in } }
        try await waitUntil { backend.producedTokens >= 3 }

        await manager.respondToMemoryPressure(.critical)

        let stop = try #require(await #expect(throws: GenerationInterrupted.self) { _ = try await reply.value })
        #expect(stop.reason == .memoryPressure)
        #expect(stop.partialText.hasPrefix("t0 t1 t2 "))
        #expect(!manager.isLoaded(model))
    }

    @Test func aCriticalCancelsALoadInProgress() async throws {
        let (manager, host) = (newManager(), RecordingHost(device: device))
        manager.memoryPressureHost = host
        let (finish, gate) = AsyncStream<Void>.makeStream()
        device.pauses["off"] = finish
        let loading = Task { try await load(mixture, in: manager) }
        try await waitUntil { !device.events.isEmpty }

        manager.receiveMemoryPressure(.critical, from: .pressureSource)
        #expect(host.last?.planned == .stopAndRelease)
        try await Task.sleep(for: .milliseconds(20))
        gate.finish()
        await #expect(throws: CancellationError.self) { try await loading.value }
        try await waitUntil { host.releases == [.released] }
        #expect(manager.state(for: mixture) == .idle && !manager.hasInstancesInMemory)
    }

    @Test func aReleaseThatRunsOutSaysSo() async throws {
        let (manager, host) = try await loaded(mixture)
        device.release = .timedOut
        await manager.respondToMemoryPressure(.critical)
        #expect(host.releases == [.timedOut])
    }

    // MARK: Policy

    @Test(arguments: [MemoryPressureLevel.warning, .critical])
    func theDefaultPolicyKeepsTheLastModel(at level: MemoryPressureLevel) async throws {
        #expect(ModelManager(observesSystemMemory: false).memoryPressurePolicy == .keepMostRecent)
        let (manager, host) = try await loaded(cached(), .keepMostRecent)
        manager.receiveMemoryPressure(level, from: .pressureSource)
        manager.receiveMemoryPressure(level, from: .pressureSource)
        await Task.yield()

        #expect(manager.isLoaded(mixture))
        #expect(device.events == ["began", "repeated"])
        #expect(host.last?.planned == MemoryPressureEvent.Reaction.none)
        #expect(host.last?.expertCacheModelIDs == [mixture.id])
        #expect(await manager.respondToMemoryPressure(level).planned == .none, "by hand it obeys the policy too")
        #expect(manager.isLoaded(mixture))
    }

    @Test func aWarningWithoutAnExpertCacheOnlyTellsTheHost() async throws {
        let (manager, host) = try await loaded(mixture)
        manager.receiveMemoryPressure(.warning, from: .pressureSource)
        await Task.yield()
        #expect(manager.isLoaded(mixture) && device.events == ["began"])
        #expect(host.last?.planned == MemoryPressureEvent.Reaction.none)
        #expect(host.last?.expertCacheModelIDs.isEmpty == true)
    }

    @Test(arguments: [MemoryPressurePolicy.keepMostRecent, .releaseLastModel])
    func theOlderOfTwoModelsGoesWithEitherPolicy(_ policy: MemoryPressurePolicy) async throws {
        let other = try folder.mixture(named: "other.gguf")
        let manager = newManager(policy)
        try #require(manager.memoryBudget >= 2, "precondition: two copies at a time")
        try await load(other, in: manager)
        try await load(mixture, in: manager)
        try #require(manager.isLoaded(other), "precondition: both are loaded")

        manager.receiveMemoryPressure(.warning, from: .appWarning)
        #expect(!manager.isLoaded(other) && manager.isLoaded(mixture))
    }

    // MARK: Warning with a cache

    @Test func aWarningWithACacheWaitsForTheReplies() async throws {
        let (manager, host) = try await loaded(cached())
        host.holdsReplies = true
        manager.receiveMemoryPressure(.warning, from: .pressureSource)
        clock.advance(by: .seconds(31))
        manager.receiveMemoryPressure(.warning, from: .pressureSource)
        try await waitUntil { host.waiting != nil }
        #expect(manager.isLoaded(mixture) && host.last?.planned == .releaseAfterReplies)
        #expect(device.events == ["began", "began"], "two events, more than 30 s apart")

        host.endReplies()
        try await waitUntil { host.releases == [.released] }
        #expect(device.events == ["began", "began", "releasing", "unload cache", "freed cache", "released"])
        #expect(host.waitCount == 1, "one wait for both")
    }

    @Test func withoutAHostAWarningWaitsForTheRunningGeneration() async throws {
        let manager = newManager()
        try await load(cached(), in: manager)
        let reply = lifecycle.register { _ in }
        manager.receiveMemoryPressure(.warning, from: .pressureSource)
        try await Task.sleep(for: .milliseconds(150))
        #expect(manager.isLoaded(mixture))
        lifecycle.unregister(reply)
        try await waitUntil { !manager.isLoaded(mixture) }
    }

    @Test func turningTheReactionOffWhileItWaitsKeepsTheModel() async throws {
        let (manager, host) = try await loaded(cached())
        host.holdsReplies = true
        manager.receiveMemoryPressure(.warning, from: .pressureSource)
        try await waitUntil { host.waiting != nil }
        manager.memoryPressurePolicy = .keepMostRecent
        host.endReplies()
        try await waitUntil { manager.pressure.waiting == nil }
        #expect(manager.isLoaded(mixture) && host.releases.isEmpty)
        #expect(device.events == ["began", "skipped"])
    }

    @Test func aModelAlreadyGoneWhenTheRepliesEndClosesTheEvent() async throws {
        let (manager, host) = try await loaded(cached())
        host.holdsReplies = true
        manager.receiveMemoryPressure(.warning, from: .pressureSource)
        try await waitUntil { host.waiting != nil }
        manager.evictAll()
        host.endReplies()
        try await waitUntil { manager.pressure.waiting == nil }
        #expect(device.events.last == "skipped" && host.releases.isEmpty)
        #expect(host.last?.id == host.told.first?.id && host.last?.planned == .releaseAfterReplies)
    }

    @Test(arguments: [MemoryPressureLevel.warning, .critical])
    func aWarningUnloadsACacheLoadedAfterTheEventBegan(as first: MemoryPressureLevel) async throws {
        let (manager, host) = (newManager(), RecordingHost(device: device))
        manager.memoryPressureHost = host
        manager.receiveMemoryPressure(first, from: .pressureSource)
        try await load(cached(), in: manager)
        device.events = []
        host.holdsReplies = true
        clock.advance(by: .seconds(20))
        manager.receiveMemoryPressure(.warning, from: .pressureSource)
        #expect(host.last?.current == .releaseAfterReplies && host.last?.level == first)
        #expect(host.last?.expertCacheModelIDs == [mixture.id])
        manager.receiveMemoryPressure(.warning, from: .pressureSource)
        try await waitUntil { host.waiting != nil }
        host.endReplies()
        try await waitUntil { host.releases == [.released] && manager.pressure.waiting == nil }
        #expect(device.events == ["escalated", "repeated", "releasing", "unload cache", "freed cache", "released"])
        #expect(!manager.isLoaded(mixture) && host.waitCount == 1)
        #expect(Set(host.told.map(\.id)).count == 1)
    }

    // MARK: One event

    @Test func theNotificationAndTheSourceAreOneEvent() async throws {
        let (manager, host) = try await loaded(mixture)
        manager.receiveMemoryPressure(.warning, from: .appWarning)
        manager.receiveMemoryPressure(.warning, from: .pressureSource)
        #expect(device.events == ["began", "repeated"])
        #expect(host.last?.signalCount == 2 && host.last?.origin == .appWarning)
        #expect(Set(host.told.map(\.id)).count == 1)
    }

    @Test func aCriticalAndItsNotificationReleaseOnce() async throws {
        let (manager, host) = try await loaded(mixture)
        manager.receiveMemoryPressure(.critical, from: .pressureSource)
        manager.receiveMemoryPressure(.warning, from: .appWarning)
        manager.receiveMemoryPressure(.critical, from: .pressureSource)
        #expect(await manager.respondToMemoryPressure(.critical).id == host.told.first?.id, "a manual call joins it")
        #expect(device.events == ["began", "releasing", "repeated", "repeated", "repeated", "unload off", "freed off",
                                  "released"])
        #expect(host.last?.signalCount == 4)
    }

    @Test func aCriticalAfterAWarningKeepsTheEventAndTakesOverItsRelease() async throws {
        let (manager, host) = try await loaded(cached())
        host.holdsReplies = true
        manager.receiveMemoryPressure(.warning, from: .appWarning)
        clock.advance(by: .seconds(3))
        manager.receiveMemoryPressure(.critical, from: .pressureSource)
        try await waitUntil { host.releases == [.released] }
        #expect(device.events == ["began", "escalated", "releasing", "unload cache", "freed cache", "released"])
        #expect(Set(host.told.map(\.id)).count == 1 && host.last?.level == .critical)

        try await load(cached(), in: manager)
        host.endReplies()
        try await waitUntil { manager.pressure.waiting == nil }
        #expect(manager.isLoaded(mixture), "the warning's release leaves the new load alone")
        #expect(host.releases == [.released])
    }

    @Test func aSignalThatFindsNothingToDoDoesNotRepeatTheEventsReaction() async throws {
        let (manager, host) = try await loaded(cached())
        host.holdsReplies = true
        manager.receiveMemoryPressure(.warning, from: .pressureSource)
        #expect(host.last?.current == .releaseAfterReplies)
        manager.memoryPressurePolicy = .keepMostRecent
        manager.receiveMemoryPressure(.critical, from: .pressureSource)
        #expect(device.events == ["began", "escalated"] && host.last?.level == .critical)
        #expect(host.last?.planned == .releaseAfterReplies)
        #expect(host.last?.current == MemoryPressureEvent.Reaction.none)
        try await waitUntil { host.waiting != nil }
        host.endReplies()
        try await waitUntil { manager.pressure.waiting == nil }
        #expect(manager.isLoaded(mixture))
    }

    @Test(arguments: [(29, true), (31, false)])
    func aCriticalAlwaysActsAndIsTheSameEventForThirtySeconds(after seconds: Int, isSameEvent: Bool) async throws {
        let (manager, host) = try await loaded(mixture)
        manager.receiveMemoryPressure(.warning, from: .pressureSource)
        clock.advance(by: .seconds(seconds))
        manager.receiveMemoryPressure(.critical, from: .pressureSource)
        try await waitUntil { host.releases == [.released] }
        #expect((Set(host.told.map(\.id)).count == 1) == isSameEvent)
        #expect(device.events.contains("escalated") == isSameEvent)
    }

    @Test func aSecondCriticalActsOnlyOnAModelLoadedAgain() async throws {
        let (manager, host) = try await loaded(mixture)
        await receiveAndWait(.critical, manager)
        clock.advance(by: .seconds(5))
        manager.receiveMemoryPressure(.critical, from: .pressureSource)
        #expect(device.events.last == "repeated")

        try await load(mixture, in: manager)
        await receiveAndWait(.critical, manager)
        #expect(!manager.isLoaded(mixture))
        #expect(host.releases == [.released, .released])
        #expect(device.events.contains("escalated") && Set(host.told.map(\.id)).count == 1)
    }

    private func receiveAndWait(_ level: MemoryPressureLevel, _ manager: ModelManager) async {
        manager.receiveMemoryPressure(level, from: .pressureSource)
        await manager.pressure.stopping?.value
    }

    // MARK: By hand

    @Test func aManualCallIsANewEventAndReturnsAfterTheUnload() async throws {
        let (manager, host) = try await loaded(cached())
        manager.memoryPressurePolicy = .keepMostRecent
        manager.receiveMemoryPressure(.warning, from: .pressureSource)
        manager.memoryPressurePolicy = .releaseLastModel
        let event = await manager.respondToMemoryPressure(.warning)
        #expect(event.origin == .manual && event.planned == .releaseAfterReplies)
        #expect(event.id != host.told.first?.id)
        #expect(!manager.hasInstancesInMemory && host.releases == [.released])
    }

    @Test func nothingLoadedIsOnlyToldToTheHost() async throws {
        let (manager, host) = (newManager(), RecordingHost(device: device))
        manager.memoryPressureHost = host
        #expect(await manager.respondToMemoryPressure(.critical).planned == .none)
        #expect(device.events == ["began"])
    }

    // MARK: Figures

    @Test func theReadingHasTheFiguresTheSystemGives() throws {
        let reading = SystemMemoryReading.current()
        #expect(try #require(reading.footprintBytes) > 0)
        #expect(try #require(reading.wiredBytes) > 1 << 20)
        #expect(try #require(reading.freeBytes) > 0)

        let refused = SystemMemoryReading.current(pages: nil)
        #expect(refused.wiredBytes == nil && refused.freeBytes == nil && refused.footprintBytes != nil)

        var pages = vm_statistics64_data_t()
        (pages.wire_count, pages.free_count) = (3, 2)
        let counted = SystemMemoryReading.current(pages: pages)
        let pageSize = Int(sysconf(_SC_PAGESIZE))
        #expect(counted.wiredBytes == 3 * pageSize && counted.freeBytes == 2 * pageSize)
    }
}

// MARK: - Fixtures

@MainActor
private final class ManualTime {
    private(set) var now = ContinuousClock.now

    func advance(by duration: Duration) { now += duration }
}

/// Writes each phase to the device's list, and can hold the replies a warning waits for.
@MainActor
private final class RecordingHost: MemoryPressureHost {
    private let device: FakeDevice
    private(set) var told: [MemoryPressureEvent] = []
    private(set) var releases: [ModelRelease] = []
    var holdsReplies = false
    private(set) var waiting: CheckedContinuation<Void, Never>?
    private(set) var waitCount = 0

    init(device: FakeDevice) {
        self.device = device
    }

    var last: MemoryPressureEvent? { told.last }

    func memoryPressure(_ event: MemoryPressureEvent, _ phase: MemoryPressurePhase) {
        told.append(event)
        let name = switch phase {
        case .began: "began"
        case .escalated: "escalated"
        case .repeated: "repeated"
        case .releasing: "releasing"
        case .released: "released"
        case .releaseSkipped: "skipped"
        }
        device.events.append(name)
        if case .released(let release) = phase { releases.append(release) }
    }

    func afterReplies(_ release: @escaping @MainActor () async -> Void) async {
        waitCount += 1
        if holdsReplies { await withCheckedContinuation { waiting = $0 } }
        await release()
    }

    func endReplies() {
        holdsReplies = false
        waiting?.resume()
        waiting = nil
    }
}
