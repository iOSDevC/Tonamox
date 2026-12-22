import Foundation

/// An iPhone the Mac knows as a worker: its UDID and server port, and where its API key lives in the keychain.
/// Holds no secret: the key is read from the keychain for each call and never kept in this value.
public struct WorkerEndpoint: Codable, Sendable, Equatable, Identifiable {
    public static let defaultPort: UInt16 = 47830
    static let accountPrefix = "worker.iphone."

    public var id: String { udid }
    public var name: String
    public let udid: String
    public let port: UInt16
    public let keychainAccount: String
    /// The key's id and label on the phone, so the owner can find it in the phone's key list to revoke it.
    public var keyID: UUID?
    public var keyLabel: String?
    /// The model id the last authenticated check saw; a different one later means the phone switched models.
    public var servedModelID: String?
    /// Free text for comparisons (for example `blue-spark`).
    public var sideTag: String?
    /// Keys the phone issued to this Mac that it no longer uses (replaced by a new link, or never stored): they work
    /// on the phone until the owner revokes them there. Optional so endpoints saved before it still decode.
    public private(set) var strayKeyIDs: [UUID]?

    public init(name: String, udid: String, port: UInt16 = Self.defaultPort) {
        self.name = name
        self.udid = udid
        self.port = port
        keychainAccount = Self.accountPrefix + udid
    }

    /// Saves the key under this endpoint's account, replacing an older one.
    public func storeKey(_ secret: String) throws {
        try KeychainStore.save(secret, for: keychainAccount)
    }

    public func readKey() -> String? {
        KeychainStore.read(for: keychainAccount)
    }

    /// Attributes only: does not ask for the secret.
    public var hasKey: Bool {
        KeychainStore.hasKey(for: keychainAccount)
    }

    public func forgetKey() {
        KeychainStore.delete(for: keychainAccount)
    }

    /// A new key from enrollment. The one it replaces stays listed until the owner forgets this iPhone, and the
    /// served model is checked again.
    public mutating func recordLink(keyID newID: UUID, label: String) {
        let replaced = keyID
        keyID = newID
        keyLabel = label
        servedModelID = nil
        if let replaced, replaced != newID { recordStrayKey(replaced) }
    }

    /// A key the phone issued that this Mac did not keep.
    public mutating func recordStrayKey(_ id: UUID) {
        var ids = strayKeyIDs ?? []
        guard !ids.contains(id), id != keyID else { return }
        ids.append(id)
        strayKeyIDs = ids
    }

    /// Whether `model` differs from the one saved by the last check; false before any check.
    public func modelChanged(to model: WorkerModel) -> Bool {
        guard let servedModelID else { return false }
        return servedModelID != model.id
    }
}

/// How the assistant reads one smoke answer.
public enum WorkerSmokeVerdict: Sendable, Equatable {
    case passed
    /// `reasoning_content` or a `<think>` block came back: «Pensamiento» is still on in the phone app.
    case thinkingActive
    case emptyReply

    public init(_ completion: WorkerCompletion) {
        let reasoning = completion.reasoning?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let text = completion.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !reasoning.isEmpty || text.contains("<think>") {
            self = .thinkingActive
        } else if text.isEmpty {
            self = .emptyReply
        } else {
            self = .passed
        }
    }

    public var message: String {
        switch self {
        case .passed: "Respuesta correcta."
        case .thinkingActive: "Pensamiento sigue activo: desactiva «Pensamiento» en Tonamox Remote y repite la prueba."
        case .emptyReply: "El iPhone respondió sin texto."
        }
    }

    public var blocks: Bool { self != .passed }
}
