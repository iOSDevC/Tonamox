import Foundation

/// The environment variables llama.cpp reads while it creates a context with an expert cache; it has no other way to
/// set them.
enum ExpertCacheEnvironment {
    static let directReadsVariable = "LLAMA_MOE_CACHE_DIRECT_IO"
    static let warmupVariable = "LLAMA_MOE_CACHE_WARMUP"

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

    private static func changes(for options: ExpertCacheOptions) -> [(name: String, value: String)] {
        var changes: [(name: String, value: String)] = []
        switch options.reads {
        case .automatic: break
        case .mapped: changes.append((directReadsVariable, "0"))
        case .direct: changes.append((directReadsVariable, "1"))
        }
        // Warm-up queues a copy of a whole layer group at once, on top of the cache itself. llama.cpp takes an empty
        // value as unset.
        if value(of: warmupVariable)?.isEmpty ?? true { changes.append((warmupVariable, "0")) }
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
