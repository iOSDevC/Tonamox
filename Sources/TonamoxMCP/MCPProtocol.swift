import Foundation

/// Protocol revisions and identity, fixed in code (spec 2026-07-28, basic/versioning, read 2026-12-01).
public enum MCPProtocol {
    /// Served statelessly from per-request `_meta`.
    public static let modernVersions = ["2026-07-28"]
    /// Served after an `initialize` handshake, for the rest of the stdio process.
    public static let legacyVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    public static let fallbackLegacyVersion = "2025-11-25"
    public static var supportedVersions: [String] { modernVersions + legacyVersions }

    public static let serverName = "tonamox"
    public static let serverVersion = "1.4.0-dev"

    static let protocolVersionKey = "io.modelcontextprotocol/protocolVersion"
    static let clientCapabilitiesKey = "io.modelcontextprotocol/clientCapabilities"
    static let serverInfoKey = "io.modelcontextprotocol/serverInfo"

    /// `server/discover` and `tools/list` must carry cache hints in the modern era; the tool set never changes
    /// within one binary, and the list describes this machine's files, so it is not for shared caches.
    static let listTTLMilliseconds: Int64 = 3_600_000
    static let listCacheScope = "private"

    static var serverInfo: JSONValue {
        .object(["name": .string(serverName), "version": .string(serverVersion)])
    }

    /// Every version, for a request that names none: legacy ones are reached through `initialize`.
    static var supportedVersionsJSON: JSONValue {
        .array(supportedVersions.map(JSONValue.string))
    }

    /// What a modern request may name in `_meta`; listing legacy versions here would invite a retry that fails.
    static var modernVersionsJSON: JSONValue {
        .array(modernVersions.map(JSONValue.string))
    }
}

/// How one request is to be answered.
enum ProtocolEra: Equatable {
    /// Modern request; the version was checked against `MCPProtocol.modernVersions`.
    case modern
    case legacy
}
