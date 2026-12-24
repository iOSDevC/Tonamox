import Foundation
import Synchronization

/// llama.cpp's record of the experts each reply looks up in an expert cache, for sizing the cache. A diagnostic: the
/// lookup leaves the GPU graph and costs time on every token, so never measure speed with it on.
public enum ExpertCacheTrace {
    private static let target = Mutex<URL?>(nil)

    /// Where the next load with an expert cache writes it; `nil`, as at every launch, writes none. Each load empties
    /// the file and fails when it cannot be opened. It has no size limit and is complete once the model is freed. A
    /// model already loaded is not affected.
    public static var file: URL? {
        get { target.withLock { $0 } }
        set { target.withLock { $0 = newValue } }
    }
}

/// The environment variables llama.cpp reads while it creates a context with an expert cache; it has no other way to
/// set them.
enum ExpertCacheEnvironment {
    static let directReadsVariable = "LLAMA_MOE_CACHE_DIRECT_IO"
    static let warmupVariable = "LLAMA_MOE_CACHE_WARMUP"
    static let traceVariable = "LLAMA_MOE_CACHE_TRACE"

    /// Serialises our own loads only: `setenv` is still unsafe against a `getenv` on another thread.
    private static let lock = NSLock()

    /// Runs `create`, one synchronous context creation, with the variables `options` needs, then puts back the values
    /// they had, also when it throws. Not reentrant.
    static func withVariables<Created>(for options: ExpertCacheOptions, _ create: () throws -> Created) rethrows
        -> Created {
        lock.lock()
        defer { lock.unlock() }
        let changes = changes(for: options)
        let previous = changes.map { (name: $0.name, value: value(of: $0.name)) }
        defer { previous.forEach { set($0.name, to: $0.value) } }
        changes.forEach { set($0.name, to: $0.value) }
        return try create()
    }

    static func changes(for options: ExpertCacheOptions, trace: URL? = ExpertCacheTrace.file)
        -> [(name: String, value: String)] {
        var changes: [(name: String, value: String)] = []
        switch options.reads {
        case .automatic: break
        case .mapped: changes.append((directReadsVariable, "0"))
        case .direct: changes.append((directReadsVariable, "1"))
        }
        // Warm-up queues a copy of a whole layer group at once, on top of the cache itself. llama.cpp takes an empty
        // value as unset.
        if value(of: warmupVariable)?.isEmpty ?? true { changes.append((warmupVariable, "0")) }
        if let trace { changes.append((traceVariable, trace.path(percentEncoded: false))) }
        return changes
    }

    static func value(of name: String) -> String? {
        getenv(name).map { String(cString: $0) }
    }

    private static func set(_ name: String, to value: String?) {
        if let value {
            setenv(name, value, 1)
        } else {
            unsetenv(name)
        }
    }
}
