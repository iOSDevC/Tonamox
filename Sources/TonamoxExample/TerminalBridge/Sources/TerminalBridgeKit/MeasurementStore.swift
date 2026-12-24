import Foundation

/// The size of a finished expert trace and whether it can be used. Never a speed: recording slows every token.
public struct ExpertTraceFacts: Codable, Hashable, Sendable {
    public enum State: String, Codable, Sendable {
        case complete, overLimit, restarted, notATrace
    }

    public let date: Date
    public let modelTitle: String
    /// ``ExpertCacheSetting/rawValue``.
    public let cache: String
    public let bytes: Int
    public let state: State

    /// `sizes` are the file's, one after each reply and the last one after the unload.
    public init(date: Date, modelTitle: String, setting: ExpertCacheSetting, sizes: [Int], head: Data,
                wasStopped: Bool) {
        self.date = date
        self.modelTitle = modelTitle
        cache = setting.rawValue
        bytes = sizes.last ?? 0
        state = if !ExpertTraceRules.isTrace(head) {
            .notATrace
        } else if !ExpertTraceRules.isIntact(sizes: sizes) {
            .restarted
        } else {
            wasStopped ? .overLimit : .complete
        }
    }
}

/// The last result of each kind.
public struct MeasurementResults: Codable, Sendable {
    public var storage: StorageTestResult?
    public var comparison: ComparisonSession?
    /// The last critical warning run from the screen.
    public var memory: MemoryEventEntry?
    public var trace: ExpertTraceFacts?

    public init(storage: StorageTestResult? = nil, comparison: ComparisonSession? = nil,
                memory: MemoryEventEntry? = nil, trace: ExpertTraceFacts? = nil) {
        self.storage = storage
        self.comparison = comparison
        self.memory = memory
        self.trace = trace
    }

    public var isEmpty: Bool { storage == nil && comparison == nil && memory == nil && trace == nil }
}

/// Keeps ``MeasurementResults`` in one folder, a file for each kind, outside the backup.
public struct MeasurementStore: Sendable {
    private enum Kind: String, CaseIterable {
        case storage, comparison, memory, trace
    }

    public let directory: URL

    public init(directory: URL = .applicationSupportDirectory.appending(path: "Measurements",
                                                                        directoryHint: .isDirectory)) {
        self.directory = directory
    }

    /// A file that is missing or damaged reads as no result; see also ``isReadable``.
    public func load() -> MeasurementResults {
        MeasurementResults(storage: read(.storage), comparison: read(.comparison), memory: read(.memory),
                           trace: read(.trace))
    }

    /// False while a file is there but cannot be opened, as on a phone not unlocked since it was written: load again
    /// later, before anything is saved over it.
    public var isReadable: Bool {
        Kind.allCases.allSatisfy { kind in
            let file = url(kind)
            guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return true }
            return (try? Data(contentsOf: file)) != nil
        }
    }

    public func loadStorage() -> StorageTestResult? { read(.storage) }

    @discardableResult
    public func save(_ result: StorageTestResult) -> Bool { write(result, .storage) }

    /// False when it was not saved: a comparison must not load a model without its journal.
    @discardableResult
    public func save(_ session: ComparisonSession) -> Bool { write(session, .comparison) }

    @discardableResult
    public func save(_ entry: MemoryEventEntry) -> Bool { write(entry, .memory) }

    @discardableResult
    public func save(_ facts: ExpertTraceFacts) -> Bool { write(facts, .trace) }

    public func deleteTrace() { remove(.trace) }

    public func deleteAll() { Kind.allCases.forEach(remove) }

    private func url(_ kind: Kind) -> URL {
        directory.appending(path: kind.rawValue + ".json", directoryHint: .notDirectory)
    }

    private func read<Value: Decodable>(_ kind: Kind) -> Value? {
        (try? Data(contentsOf: url(kind))).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    private func write(_ value: some Encodable, _ kind: Kind) -> Bool {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var folder = directory
            try folder.setResourceValues(values)
            // The phone can lock during a rest, and the journal is still needed.
            try JSONEncoder().encode(value).write(to: url(kind), options: [.atomic, .completeFileProtectionUnlessOpen])
            return true
        } catch {
            return false
        }
    }

    private func remove(_ kind: Kind) {
        try? FileManager.default.removeItem(at: url(kind))
    }
}
