import Foundation

public struct HistoryLimits: Hashable, Sendable {
    public var maxConversations: Int
    /// UTF-8 bytes counted by `HistoryConversation.textBytes`.
    public var maxTextBytes: Int

    public static let standard = HistoryLimits(maxConversations: 200, maxTextBytes: 2 * 1024 * 1024)

    public init(maxConversations: Int, maxTextBytes: Int) {
        self.maxConversations = maxConversations
        self.maxTextBytes = maxTextBytes
    }
}

public enum HistorySkipReason: Hashable, Sendable {
    /// Temporary, or only Test Mode turns: nothing of it reaches the disk.
    case notPersistent
    /// No prompt yet; an empty chat is never saved.
    case noPrompt
}

/// A save that was refused. Nothing on disk changed; the app keeps its in-memory copy and the next save retries.
public enum HistoryBlockReason: Hashable, Sendable {
    /// At the cap only a new conversation is refused; nothing is ever evicted.
    case conversationLimit(Int)
    case textLimit(Int)
    /// The saved copy is newer or damaged and is never overwritten.
    case unreadableFile(HistoryUnreadableReason)
    /// The write failed (for example while the device is locked).
    case writeFailed
}

public enum HistorySaveOutcome: Hashable, Sendable {
    case saved(HistoryRow)
    case skipped(HistorySkipReason)
    case blocked(HistoryBlockReason)
}

public enum HistoryLoadOutcome: Hashable, Sendable {
    case loaded(HistoryConversation)
    case missing
    case unreadable(HistoryUnreadableReason)
}

public struct HistoryUnreadableFile: Hashable, Sendable {
    public let id: UUID
    public let reason: HistoryUnreadableReason
}

public struct HistoryListing: Hashable, Sendable {
    /// Newest first.
    public let rows: [HistoryRow]
    public let unreadable: [HistoryUnreadableFile]
}

/// Saved chat history: one `<id>.json` per conversation as the source of truth, and `index.json` as a cache that
/// is reconciled with the files on first use. Lives in the app's own container, never an App Group; files are
/// written atomically with Complete protection and the directory is excluded from backup.
public actor TerminalHistoryStore {
    typealias WriteOperation = @Sendable (Data, URL) throws -> Void

    public let directory: URL
    private let limits: HistoryLimits
    private let persist: WriteOperation
    private let migrations: [Int: HistoryFileFormat.Migration]
    private var rows: [UUID: HistoryRow] = [:]
    private var unreadable: [UUID: HistoryUnreadableReason] = [:]
    private var isPrepared = false

    public init(directory: URL, limits: HistoryLimits = .standard) {
        self.init(directory: directory, limits: limits, persist: Self.atomicWrite, migrations: [:])
    }

    init(directory: URL, limits: HistoryLimits, persist: @escaping WriteOperation, migrations: [Int: HistoryFileFormat.Migration]) {
        self.directory = directory
        self.limits = limits
        self.persist = persist
        self.migrations = migrations
    }

    /// `Application Support/TerminalHistory` of this app's container.
    public static func defaultDirectory() throws -> URL {
        try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        ).appending(path: "TerminalHistory", directoryHint: .isDirectory)
    }

    static let atomicWrite: WriteOperation = { data, url in
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }

    // MARK: Reading

    public func listing() throws -> HistoryListing {
        try prepare()
        return HistoryListing(
            rows: rows.values.sorted { ($0.updatedAt, $0.id.uuidString) > ($1.updatedAt, $1.id.uuidString) },
            unreadable: unreadable.map { HistoryUnreadableFile(id: $0.key, reason: $0.value) }
                .sorted { $0.id.uuidString < $1.id.uuidString })
    }

    /// A file of an older version is rewritten in the current one only after it decoded; the atomic write leaves
    /// the original in place if the rewrite fails.
    public func load(_ id: UUID) -> HistoryLoadOutcome {
        try? prepare()
        guard let data = readFile(id) else { return .missing }
        switch HistoryFileFormat.decode(data, migrations: migrations) {
        case .current(let conversation):
            return .loaded(conversation)
        case .migrated(let conversation, _):
            if let rewritten = try? HistoryFileFormat.encode(conversation) {
                try? persist(rewritten, fileURL(id))
            }
            rows[id] = conversation.row
            writeIndex()
            return .loaded(conversation)
        case .unreadable(let reason):
            markUnreadable(id, reason)
            return .unreadable(reason)
        }
    }

    // MARK: Writing

    public func save(_ conversation: HistoryConversation, persistence: ChatPersistence) -> HistorySaveOutcome {
        // Before anything touches the disk, the directory included.
        guard persistence.allowsSaving else { return .skipped(.notPersistent) }
        guard conversation.hasPrompt else { return .skipped(.noPrompt) }
        guard conversation.textBytes <= limits.maxTextBytes else {
            return .blocked(.textLimit(limits.maxTextBytes))
        }
        do { try prepare() } catch { return .blocked(.writeFailed) }
        let id = conversation.id
        if let existing = readFile(id) {
            if case .unreadable(let reason) = HistoryFileFormat.decode(existing, migrations: migrations) {
                markUnreadable(id, reason)
                return .blocked(.unreadableFile(reason))
            }
        } else {
            let count = (try? conversationFileIDs().count) ?? rows.count + unreadable.count
            guard count < limits.maxConversations else {
                return .blocked(.conversationLimit(limits.maxConversations))
            }
        }
        // File first, then the index, with no suspension point between them.
        do {
            try persist(HistoryFileFormat.encode(conversation), fileURL(id))
        } catch {
            return .blocked(.writeFailed)
        }
        let row = conversation.row
        rows[id] = row
        unreadable[id] = nil
        writeIndex()
        return .saved(row)
    }

    public func delete(_ id: UUID) throws {
        try prepare()
        try Self.removeIfPresent(fileURL(id))
        rows[id] = nil
        unreadable[id] = nil
        writeIndex()
    }

    /// Removes the whole directory, unreadable and newer files included, and recreates it empty.
    public func deleteAll() throws {
        try Self.removeIfPresent(directory)
        rows = [:]
        unreadable = [:]
        isPrepared = false
        try Self.prepareDirectory(directory)
        isPrepared = true
    }

    // MARK: Files

    private var indexURL: URL {
        directory.appending(path: HistoryFileFormat.indexName, directoryHint: .notDirectory)
    }

    private func fileURL(_ id: UUID) -> URL {
        directory.appending(path: HistoryFileFormat.fileName(id), directoryHint: .notDirectory)
    }

    private func readFile(_ id: UUID) -> Data? {
        try? Data(contentsOf: fileURL(id))
    }

    private func conversationFileIDs() throws -> Set<UUID> {
        let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        return Set(urls.compactMap { HistoryFileFormat.conversationID(fileName: $0.lastPathComponent) })
    }

    /// Creates the directory once and reconciles the index with the files: rows without a file go, and every file
    /// is decoded, so a row left stale by a failed index write is rebuilt and a file damaged or replaced by a newer
    /// build is listed as unreadable. A file that cannot be read now keeps its cached row. Nothing is deleted here.
    private func prepare() throws {
        guard !isPrepared else { return }
        try Self.prepareDirectory(directory)
        let fileIDs = try conversationFileIDs()
        let cached = (try? Data(contentsOf: indexURL)).flatMap(HistoryFileFormat.decodeIndex) ?? []
        let kept = cached.filter { fileIDs.contains($0.id) }
        rows = Dictionary(kept.map { ($0.id, $0) }) { first, _ in first }
        unreadable = [:]
        for id in fileIDs {
            reconcileFile(id)
        }
        isPrepared = true
        if Set(cached) != Set(rows.values) {
            writeIndex()
        }
    }

    private func reconcileFile(_ id: UUID) {
        guard let data = readFile(id) else { return }
        switch HistoryFileFormat.decode(data, migrations: migrations) {
        case .current(let conversation), .migrated(let conversation, _):
            rows[id] = conversation.row
        case .unreadable(let reason):
            rows[id] = nil
            unreadable[id] = reason
        }
    }

    private func markUnreadable(_ id: UUID, _ reason: HistoryUnreadableReason) {
        unreadable[id] = reason
        if rows.removeValue(forKey: id) != nil {
            writeIndex()
        }
    }

    /// The index is a cache: a failed write is repaired by the next reconcile.
    private func writeIndex() {
        let sorted = rows.values.sorted { $0.id.uuidString < $1.id.uuidString }
        guard let data = try? HistoryFileFormat.encodeIndex(sorted) else { return }
        try? persist(data, indexURL)
    }

    static func prepareDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var target = url
        try target.setResourceValues(values)
    }

    private static func removeIfPresent(_ url: URL) throws {
        do {
            try FileManager.default.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return
        }
    }
}
