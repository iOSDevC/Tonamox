import Combine
import Foundation
import Testing
@testable import TonamoxCore

/// One cache slot per loaded GGUF: its instances at different samplings are handles on one load. Nothing here reaches
/// llama.cpp.
@MainActor
struct SamplingSlotTests {

    private let folder: SparseGGUFFolder
    private let mixture: Model
    private let device = FakeDevice()

    init() throws {
        folder = try SparseGGUFFolder()
        mixture = try folder.mixture(named: "mixture.gguf")
    }

    private func newManager(budgetBytes: Int = 32 << 30) -> ModelManager {
        let device = device
        return HardwareProfile.$availableMemoryReaderOverride.withValue({ budgetBytes }) {
            ModelManager(makeInstance: { model, sampling, _, experts in
                let backend = FakeCopy(name: model.displayName, device: device)
                return Tonamox(engine: TonamoxEngine(model: model, backend: backend), sampling: sampling,
                               experts: experts)
            }, observesSystemMemory: false)
        }
    }

    private func load(_ model: Model, at temperature: Float?, topP: Float? = nil,
                      in manager: ModelManager) async throws -> Tonamox {
        try await HardwareProfile.$availableMemoryReaderOverride.withValue({ 32 << 30 }) {
            try await manager.load(model, temperature: temperature, topP: topP, experts: .cpu)
        }
    }

    private func events(_ name: String, of model: Model? = nil) -> Int {
        device.events.filter { $0 == "\(name) \((model ?? mixture).displayName)" }.count
    }

    // MARK: Loading

    @Test func aGGUFLoadsOnceForEverySampling() async throws {
        let manager = newManager()
        let cold = try await load(mixture, at: 0.2, in: manager)
        let warm = try await load(mixture, at: 0.7, in: manager)
        let narrow = try await load(mixture, at: 0.7, topP: 0.5, in: manager)
        #expect(cold !== warm && warm !== narrow)
        #expect([cold, warm, narrow].map(\.sampling) == [SamplingSettings(temperature: 0.2, topP: 0.95),
                                                         SamplingSettings(temperature: 0.7, topP: 0.95),
                                                         SamplingSettings(temperature: 0.7, topP: 0.5)])
        #expect(warm.expertPlacement == .cpu)
        #expect(try await load(mixture, at: 0.2, in: manager) === cold)
        #expect(try await load(mixture, at: nil, in: manager) === warm, "0.7 is the default")
        #expect(events("load") == 1)
        #expect(manager.state(for: mixture) == .ready)
    }

    @Test func anMLXModelLoadsOncePerSampling() async throws {
        let mlx = try #require(ModelRegistry.shared.models.first { $0.format == .mlx && $0.category == .text })
        let manager = newManager()
        let cold = try await load(mlx, at: 0.2, in: manager)
        let warm = try await load(mlx, at: 0.7, in: manager)
        #expect(cold !== warm)
        #expect(events("load", of: mlx) == 2)
        #expect(!manager.isLoaded(mlx, temperature: 0.3))
        #expect(manager.isLoaded(mlx, temperature: 0.2))
    }

    @Test func aLoadedGGUFAnswersForEveryValidSampling() async throws {
        let manager = newManager()
        #expect(!manager.isLoaded(mixture, temperature: 0.2))
        _ = try await load(mixture, at: 0.2, in: manager)
        #expect(manager.isLoaded(mixture, temperature: 0.7))
        #expect(manager.isLoaded(mixture, temperature: nil, topP: 0.5))
        #expect(!manager.isLoaded(mixture, temperature: 0.2, topP: 1.5))
        #expect(!manager.isLoaded(mixture, temperature: -1))
        #expect(!manager.isLoaded(mixture.withContextWindow(4096), temperature: 0.2))
    }

    @Test func callersThatShareALoadGetTheirOwnSampling() async throws {
        let manager = newManager()
        let (finish, gate) = AsyncStream<Void>.makeStream()
        device.pauses[mixture.displayName] = finish
        let temperatures: [Float] = [0.2, 0.7, 0, 0.7]
        let loads = temperatures.map { temperature in
            Task { try await load(mixture, at: temperature, in: manager) }
        }
        while device.events.isEmpty { await Task.yield() }
        try await Task.sleep(for: .milliseconds(20))
        gate.finish()
        var handles: [Tonamox] = []
        for load in loads { handles.append(try await load.value) }
        #expect(handles.map(\.sampling.temperature) == temperatures)
        #expect(handles[1] === handles[3])
        #expect(handles.allSatisfy(manager.holds))
        #expect(events("load") == 1)
    }

    @Test func aCallerWhoseSharedLoadIsGoneLoadsAgain() async throws {
        let manager = newManager()
        let (finish, gate) = AsyncStream<Void>.makeStream()
        device.pauses[mixture.displayName] = finish
        // Evicts the copy between the end of the shared load and the caller that waits for it.
        var evictions = 0
        let watch = manager.$states.sink { states in
            guard states[mixture] == .ready, evictions == 0 else { return }
            evictions += 1
            manager.evict(mixture)
        }
        defer { watch.cancel() }
        let first = Task { try await load(mixture, at: 0.2, in: manager) }
        while device.events.isEmpty { await Task.yield() }
        let second = Task { try await load(mixture, at: 0.7, in: manager) }
        try await Task.sleep(for: .milliseconds(20))
        gate.finish()
        let cold = try await first.value
        let warm = try await second.value
        #expect(evictions == 1 && !manager.holds(cold))
        #expect(warm.sampling.temperature == 0.7)
        #expect(manager.holds(warm) && warm.engine.backend.isLoaded)
        #expect(events("load") == 2)
    }

    @Test func aBackendWithoutSiblingsIsReplaced() async throws {
        let manager = newManager()
        device.givesSiblings = false
        let cold = try await load(mixture, at: 0.2, in: manager)
        let warm = try await load(mixture, at: 0.7, in: manager)
        #expect(!manager.holds(cold) && manager.holds(warm))
        #expect(warm.sampling.temperature == 0.7)
        #expect(events("load") == 2 && events("unload") == 1)
    }

    // MARK: Budget and eviction

    @Test func twoInstancesOfOneLoadCountOnceAgainstTheBudget() async throws {
        let manager = newManager()
        let other = try folder.mixture(named: "other.gguf")
        try #require(manager.memoryBudget >= 3)
        for step in 1...8 { _ = try await load(mixture, at: Float(step) / 10, in: manager) }
        let last = try await load(other, at: 0.2, in: manager)
        #expect(manager.isLoaded(mixture) && manager.holds(last))
        #expect(events("unload") == 0)
    }

    @Test func aNewSamplingMakesTheSlotTheMostRecent() async throws {
        let manager = newManager()
        let other = try folder.mixture(named: "other.gguf")
        let cold = try await load(mixture, at: 0.2, in: manager)
        _ = try await load(other, at: 0.2, in: manager)
        let warm = try await load(mixture, at: 0.7, in: manager)
        #expect(await manager.evictAllButMostRecentAndWait() == .released)
        #expect(manager.holds(cold) && manager.holds(warm))
        #expect(cold.engine.backend.isLoaded && warm.engine.backend.isLoaded)
        #expect(!manager.isLoaded(other))
        #expect(events("leave") == 0 && events("freed", of: other) == 1)
    }

    @Test(arguments: ["evict", "evictAll"])
    func evictingASlotUnloadsEveryInstanceAndIsWaitedForOnce(by call: String) async throws {
        let manager = newManager()
        let handles = [try await load(mixture, at: 0.2, in: manager), try await load(mixture, at: 0.7, in: manager)]
        device.release = .timedOut
        if call == "evict" { manager.evict(mixture) } else { manager.evictAll() }
        #expect(handles.allSatisfy { !$0.engine.backend.isLoaded && !manager.holds($0) })
        #expect(manager.state(for: mixture) == .idle && manager.hasInstancesInMemory)
        #expect(await manager.evictAllAndWait(timeout: .zero) == .timedOut)
        device.release = .released
        #expect(await manager.evictAllAndWait(timeout: .zero) == .released)
        #expect(!manager.hasInstancesInMemory)
        #expect(events("leave") == 1 && events("unload") == 1 && events("freed") == 1)
    }

    @Test func anotherWindowReplacesEveryInstanceOfTheSlot() async throws {
        let manager = newManager()
        let handles = [try await load(mixture, at: 0.2, in: manager), try await load(mixture, at: 0.7, in: manager)]
        let wide = try await load(mixture.withContextWindow(4096), at: 0.2, in: manager)
        #expect(handles.allSatisfy { !manager.holds($0) && !$0.engine.backend.isLoaded })
        #expect(manager.holds(wide))
        #expect(events("load") == 2 && events("unload") == 1)
    }

    // MARK: Release

    @Test func releasingOneInstanceKeepsTheOthers() async throws {
        let manager = newManager()
        let cold = try await load(mixture, at: 0.2, in: manager)
        let warm = try await load(mixture, at: 0.7, in: manager)
        manager.release(cold)
        #expect(!manager.holds(cold) && manager.holds(warm))
        #expect(warm.engine.backend.isLoaded)
        #expect(manager.state(for: mixture) == .ready)
        #expect(try await load(mixture, at: 0.2, in: manager) !== cold)
        #expect(events("load") == 1)

        manager.evict(mixture)
        _ = await manager.evictAllAndWait(timeout: .zero)
        let alone = try await load(mixture, at: 0.2, in: manager)
        manager.release(alone)
        #expect(manager.state(for: mixture) == .idle && !manager.isLoaded(mixture))
        #expect(manager.hasInstancesInMemory, "freed only once waited for")
        #expect(await manager.evictAllAndWait(timeout: .zero) == .released)
    }

    @Test func anInstanceOfAnEvictedLoadIsNotHeldAfterTheModelLoadsAgain() async throws {
        let manager = newManager()
        let served = try await load(mixture, at: 0.2, in: manager)
        #expect(manager.holds(served))
        manager.evict(mixture)
        #expect(!manager.holds(served))
        _ = try await load(mixture, at: 0.7, in: manager)
        _ = try await load(mixture, at: 0.2, in: manager)
        #expect(manager.isLoaded(mixture, temperature: 0.2))
        #expect(!manager.holds(served))
        manager.release(served)
        #expect(manager.isLoaded(mixture), "a dead instance frees nothing")
    }
}
