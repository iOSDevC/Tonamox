import Foundation
import LocalLLMClient
import LocalLLMClientLlama
import OSLog
import Synchronization

// MARK: - ExpertCacheLog

/// Reads llama.cpp's log while a model with an expert cache is loaded: it is the only place that says what became of
/// the cache. Installed for the first such load and removed once the last one is freed; never used otherwise.
///
/// llama.cpp's log is process-wide and its lines name no context, so each line goes to the load whose context the
/// calling thread is creating, using or freeing. LocalLLMClient keeps the callback in an unsynchronized global, and
/// any other user of `setLlamaLog` replaces it.
final class ExpertCacheLog: Sendable {
    typealias Callback = @Sendable (LlamaLogLevel, String) -> Void

    static let shared = ExpertCacheLog(
        lastUse: ExpertCacheUseStore(), install: { setLlamaLog(callback: $0) },
        restore: {
            // What LocalLLMClient's `initializeLlama()` installs.
            #if DEBUG
            setLlamaVerbose(true)
            #else
            setLlamaVerbose(false)
            #endif
        })

    let lastUse: ExpertCacheUseStore
    private let openLoads = Mutex(0)
    private let threads: ExpertCacheThreads
    /// Kept for good, so replacing it in LocalLLMClient's global never frees it under a thread that is logging.
    private let lineSink: Callback
    private let installCallback: @Sendable (@escaping Callback) -> Void
    private let restoreDefault: @Sendable () -> Void

    init(lastUse: ExpertCacheUseStore, install: @escaping @Sendable (@escaping Callback) -> Void,
         restore: @escaping @Sendable () -> Void) {
        let threads = ExpertCacheThreads()
        self.lastUse = lastUse
        self.threads = threads
        lineSink = { threads.receive(level: $0, text: $1) }
        installCallback = install
        restoreDefault = restore
    }

    func open() {
        openLoads.withLock { $0 += 1 }
    }

    /// Needed before each context is created or freed: LocalLLMClient replaces the callback whenever it creates a
    /// client, as constrained replies do.
    func install() {
        openLoads.withLock { _ in installCallback(lineSink) }
    }

    func close() {
        openLoads.withLock { count in
            count -= 1
            if count == 0 { restoreDefault() }
        }
    }

    /// Runs `body` with the lines this thread logs going to `load`.
    func attributing<Result>(to load: ExpertCacheLoad, _ body: () throws -> Result) rethrows -> Result {
        let outer = threads.bind(load)
        defer { threads.bind(outer) }
        return try body()
    }
}

// MARK: - ExpertCacheThreads

/// Which load each thread is working on, and the callback that hands it the thread's lines.
private final class ExpertCacheThreads: Sendable {
    private static let logger = Logger(subsystem: "dev.auralocal", category: "llama.cpp")
    private static let markers = ["MoE cache", "llama_moe_cache", "splits = ", "failed to initialize the context"]

    /// Never the lock of ``ExpertCacheEnvironment``: the callback runs on the loading thread, which holds that one.
    private let loads = Mutex<[UInt: ExpertCacheLoad]>([:])

    private var thread: UInt { UInt(bitPattern: pthread_self()) }

    /// Returns the load it replaces for this thread.
    @discardableResult
    func bind(_ load: ExpertCacheLoad?) -> ExpertCacheLoad? {
        let thread = thread
        return loads.withLock { loads in
            let outer = loads[thread]
            loads[thread] = load
            return outer
        }
    }

    func receive(level: LlamaLogLevel, text: String) {
        switch level {
        case .warn: Self.logger.warning("\(text)")
        case .error: Self.logger.error("\(text)")
        case .none, .debug, .info, .continue: break
        }
        guard Self.markers.contains(where: text.contains), let line = ExpertCacheLogLine(text) else { return }
        let thread = thread
        loads.withLock { $0[thread] }?.record(line)
    }
}

// MARK: - ExpertCacheLoad

/// One load of a model with an expert cache, from its first context to the free of its last one.
final class ExpertCacheLoad: Sendable {
    let modelID: String
    let options: ExpertCacheOptions
    private let log: ExpertCacheLog
    /// Throws when the cache does not fit in the memory free right now.
    private let checkMemory: @Sendable () throws -> Void
    private let state = Mutex(ExpertCacheReading())

    init(modelID: String, options: ExpertCacheOptions, log: ExpertCacheLog = .shared,
         checkMemory: @escaping @Sendable () throws -> Void = {}) {
        self.modelID = modelID
        self.options = options
        self.log = log
        self.checkMemory = checkMemory
    }

    var reading: ExpertCacheReading { state.withLock { $0 } }

    func record(_ line: ExpertCacheLogLine) {
        state.withLock { $0.record(line) }
    }

    /// Runs the load's first context creation. An earlier load's counts must not pass for this one's, so they are
    /// replaced now, and put back if the load fails.
    func opening<Core>(_ load: () throws -> Core) throws -> Core {
        log.open()
        let previous = log.lastUse.set(use(freed: false), for: modelID)
        do {
            return try load()
        } catch {
            log.lastUse.set(previous, for: modelID)
            log.close()
            throw error
        }
    }

    /// Creates a context with the variables its cache needs, and refuses one llama.cpp left without a cache.
    func creatingContext<Context>(_ create: () throws -> Context) throws -> Context {
        try ExpertCacheEnvironment.withVariables(for: options) {
            // Under the lock, so it counts the cache of a load that was creating its context until now.
            try checkMemory()
            state.withLock { $0.beginContext() }
            log.install()
            return try log.attributing(to: self) {
                let context: Context
                do {
                    context = try create()
                } catch LLMError.invalidParameter {
                    throw ExpertCacheError.engineRefused(detail: reading.failure)
                }
                guard !reading.isDisabled else {
                    throw ExpertCacheError.engineRefused(
                        detail: "no layer has all of its experts in CPU memory, MoE cache is disabled")
                }
                return context
            }
        }
    }

    /// Runs `body`, which may free or use a context of this load on this thread.
    func attributing<Result>(_ body: () throws -> Result) rethrows -> Result {
        try log.attributing(to: self, body)
    }

    /// Before a context of this load is freed: its closing lines are logged then.
    func willFreeContext() {
        log.install()
    }

    /// Ends the load with `free`, which drops its last context and returns whether that freed it.
    func close(_ free: () -> Bool) {
        willFreeContext()
        let freed = attributing(free)
        log.lastUse.set(use(freed: freed), for: modelID)
        log.close()
    }

    private func use(freed: Bool) -> ExpertCacheUse {
        let reading = reading
        return ExpertCacheUse(modelID: modelID, options: options, recordedAt: .now,
                              result: reading.outcome(freed: freed), decodeLookups: reading.decodeLookups,
                              promptLookups: reading.promptLookups,
                              directReadBytes: reading.directReadBytes, directReadsFailed: reading.directReadsFailed,
                              uncachedLayers: reading.uncachedLayers)
    }
}
