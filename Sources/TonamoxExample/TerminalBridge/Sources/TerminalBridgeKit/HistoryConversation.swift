import Foundation

/// One saved chat: the contents of `<id>.json`, the source of truth. Everything an index row shows is in it, so a
/// lost `index.json` can be rebuilt.
public struct HistoryConversation: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public var createdAt: Date
    public var updatedAt: Date
    public var modelName: String?
    public var entries: [HistoryTurn]

    public init(id: UUID, createdAt: Date, updatedAt: Date, modelName: String?, entries: [HistoryTurn]) {
        self.id = id
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.modelName = modelName
        self.entries = entries
    }

    public var title: String {
        HistoryTitle.make(entries)
    }

    public var textBytes: Int {
        entries.reduce(0) { $0 + $1.textBytes }
    }

    /// A chat with no prompt yet (only notices, or nothing) is never saved.
    public var hasPrompt: Bool {
        entries.contains { $0.author == .user }
    }

    public var row: HistoryRow {
        HistoryRow(id: id, title: title, modelName: modelName, updatedAt: updatedAt)
    }
}

/// What the drawer lists for a conversation; cached in `index.json`.
public struct HistoryRow: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public var title: String
    public var modelName: String?
    public var updatedAt: Date

    public init(id: UUID, title: String, modelName: String?, updatedAt: Date) {
        self.id = id
        self.title = title
        self.modelName = modelName
        self.updatedAt = updatedAt
    }
}

/// The title is the first prompt's first line, trimmed and shortened.
public enum HistoryTitle {
    public static let maxCharacters = 60

    public static func make(_ entries: [HistoryTurn]) -> String {
        let line = entries.lazy.filter { $0.author == .user }.compactMap(firstLine).first
        guard let line else { return TerminalHistoryText.untitled }
        return line.count > maxCharacters ? line.prefix(maxCharacters - 1) + "…" : line
    }

    private static func firstLine(_ prompt: HistoryTurn) -> String? {
        prompt.text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
    }
}

/// Why a conversation file cannot be used by this build. Such a file is listed and never overwritten.
public enum HistoryUnreadableReason: Hashable, Sendable {
    /// Written by a newer build.
    case newer(version: Int)
    /// Not valid JSON for any known version.
    case damaged
}

/// The on-disk encoding of conversation files and the index.
public enum HistoryFileFormat {
    /// Bump on any new `HistoryAuthor` case or new required field; older files decode through a migration.
    public static let currentVersion = 1
    static let indexName = "index.json"
    static let fileExtension = "json"

    /// Rebuilds a conversation from a file of an older version.
    typealias Migration = @Sendable (Data) throws -> HistoryConversation

    enum Decoded: Hashable, Sendable {
        case current(HistoryConversation)
        /// Decoded from an older version; the caller rewrites it only after this succeeded.
        case migrated(HistoryConversation, from: Int)
        case unreadable(HistoryUnreadableReason)
    }

    private struct VersionProbe: Decodable {
        let schemaVersion: Int
    }

    private struct ConversationFile: Codable {
        let schemaVersion: Int
        let id: UUID
        let createdAt: Date
        let updatedAt: Date
        let modelName: String?
        let entries: [HistoryTurn]
    }

    private struct IndexFile: Codable {
        let schemaVersion: Int
        let rows: [HistoryRow]
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }()

    static func encode(_ conversation: HistoryConversation) throws -> Data {
        try encoder.encode(ConversationFile(
            schemaVersion: currentVersion, id: conversation.id, createdAt: conversation.createdAt,
            updatedAt: conversation.updatedAt, modelName: conversation.modelName, entries: conversation.entries))
    }

    /// Reads the version first, so a newer file is refused even when its body happens to decode.
    static func decode(_ data: Data, migrations: [Int: Migration] = [:]) -> Decoded {
        guard let version = try? decoder.decode(VersionProbe.self, from: data).schemaVersion else {
            return .unreadable(.damaged)
        }
        if version > currentVersion { return .unreadable(.newer(version: version)) }
        if version < currentVersion {
            guard let migration = migrations[version], let migrated = try? migration(data) else {
                return .unreadable(.damaged)
            }
            return .migrated(migrated, from: version)
        }
        guard let file = try? decoder.decode(ConversationFile.self, from: data) else { return .unreadable(.damaged) }
        return .current(HistoryConversation(
            id: file.id, createdAt: file.createdAt, updatedAt: file.updatedAt, modelName: file.modelName,
            entries: file.entries))
    }

    static func encodeIndex(_ rows: [HistoryRow]) throws -> Data {
        try encoder.encode(IndexFile(schemaVersion: currentVersion, rows: rows))
    }

    /// Nil when the index is missing, damaged or newer: it is a cache, rebuilt from the files.
    static func decodeIndex(_ data: Data) -> [HistoryRow]? {
        guard let index = try? decoder.decode(IndexFile.self, from: data),
              index.schemaVersion == currentVersion else { return nil }
        return index.rows
    }

    /// `<uuid>.json`; nil for the index and any other name.
    static func conversationID(fileName: String) -> UUID? {
        guard fileName.hasSuffix("." + fileExtension) else { return nil }
        return UUID(uuidString: String(fileName.dropLast(fileExtension.count + 1)))
    }

    static func fileName(_ id: UUID) -> String {
        id.uuidString + "." + fileExtension
    }
}
