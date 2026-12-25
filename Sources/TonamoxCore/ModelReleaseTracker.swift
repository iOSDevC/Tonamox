import Foundation

// MARK: - ModelReleaseTracker

/// What a backend's `unload()` dropped while a decode may still hold it. A GGUF engine is kept until it is idle, so
/// its model is freed on the main actor, or until its own deadline, after which the decode that holds it frees it
/// when it ends. ``awaitRelease(timeout:)`` waits on weak references, so it sees the real free either way.
@MainActor
final class ModelReleaseTracker {
    private struct PendingEngine {
        let engine: any GGUFTurnEngine
        let deadline: ContinuousClock.Instant
    }

    private var pending: [PendingEngine] = []
    private var sweeper: Task<Void, Never>?
    /// The resources of dropped engines and the dedicated clients constrained calls load.
    let watched = WeakResourceSet()
    private let pollInterval: Duration

    init(pollInterval: Duration = .milliseconds(1)) {
        self.pollInterval = pollInterval
    }

    /// Dropped engines not yet idle and not past their deadline.
    var pendingCount: Int { pending.count }

    /// Whether anything dropped is still in memory. Frees the engines that are idle by now.
    var hasUnreleasedModels: Bool {
        sweep(now: .now)
        return !watched.isEmpty
    }

    func hold(_ engine: any GGUFTurnEngine, for timeout: Duration = .seconds(5)) {
        engine.retire()
        if let resources = engine.modelResources { watched.watch(resources) }
        pending.append(PendingEngine(engine: engine, deadline: .now + timeout))
        sweep(now: .now)
        guard !pending.isEmpty, sweeper == nil else { return }
        sweeper = Task { [weak self] in await self?.sweepUntilEmpty() }
    }

    func awaitRelease(timeout: Duration) async -> ModelRelease {
        let deadline = ContinuousClock.now + timeout
        while true {
            let now = ContinuousClock.now
            sweep(now: now)
            if watched.isEmpty { return .released }
            if now >= deadline { return .timedOut }
            do {
                try await Task.sleep(for: pollInterval)
            } catch {
                return .cancelled
            }
        }
    }

    /// Drops the idle engines, which frees their model here, then the ones past their deadline. A tool engine
    /// released while it loads its client again stays past its deadline: the client to watch does not exist yet.
    private func sweep(now: ContinuousClock.Instant) {
        pending.removeAll { entry in
            if let resources = entry.engine.modelResources { watched.watch(resources) }
            if entry.engine.isIdle { return true }
            return entry.deadline <= now && entry.engine.modelResources !== entry.engine
        }
    }

    private func sweepUntilEmpty() async {
        while !pending.isEmpty {
            do {
                try await Task.sleep(for: pollInterval)
            } catch {
                break
            }
            sweep(now: .now)
        }
        sweeper = nil
    }
}

// MARK: - WeakResourceSet

/// Weak references to objects that keep model memory alive; empty once every one of them is freed. Unchecked
/// because the objects are not `Sendable`: the list is only touched under the lock and never hands them out.
final class WeakResourceSet: @unchecked Sendable {
    private struct Reference {
        weak var object: AnyObject?
    }

    private let lock = NSLock()
    private var references: [Reference] = []

    func watch(_ object: AnyObject) {
        lock.withLock {
            references.removeAll { $0.object == nil }
            guard !references.contains(where: { $0.object === object }) else { return }
            references.append(Reference(object: object))
        }
    }

    var isEmpty: Bool {
        lock.withLock {
            references.removeAll { $0.object == nil }
            return references.isEmpty
        }
    }
}

/// A backend whose weights another loaded backend can hold too.
@MainActor
protocol WeightSharingBackend {
    func sharesWeights(with other: any InferenceBackend) -> Bool
}

/// A backend that can hand out another handle on its loaded context, for turns at another sampling.
@MainActor
protocol SamplingSiblingBackend: WeightSharingBackend {
    /// A loaded handle at `sampling`, which shares the weights, the KV cache and the turn order and has its own
    /// statistics; `nil` before a load and for a backend with tools. Unload it like any other.
    func sibling(sampling: SamplingSettings) -> (any InferenceBackend)?
}
