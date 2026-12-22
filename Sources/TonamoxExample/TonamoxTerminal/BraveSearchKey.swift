import TerminalBridgeKit
import TonamoxCore

/// The Brave Search API key in the shared keychain. `provider` reads it at request time, so a key added or deleted
/// in «Proveedores» applies to the next search without rebuilding the source.
enum BraveSearchKey {
    static var hasKey: Bool { KeychainStore.hasKey(for: BraveSearchKeyText.keychainAccount) }

    static func save(_ key: String) throws {
        try KeychainStore.save(key, for: BraveSearchKeyText.keychainAccount)
    }

    static func delete() {
        KeychainStore.delete(for: BraveSearchKeyText.keychainAccount)
    }

    /// For the masked row only.
    static func storedKey() -> String? {
        KeychainStore.read(for: BraveSearchKeyText.keychainAccount)
    }

    static let provider: @Sendable () async -> String? = {
        KeychainStore.read(for: BraveSearchKeyText.keychainAccount)
    }
}
