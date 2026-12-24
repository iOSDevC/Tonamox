import CryptoKit
import Foundation

/// Linking a Mac to the phone's web server over USB: the owner opens
/// a window on the phone, the Mac asks for a key, both screens show a 6-digit comparison code and the owner approves
/// on the phone. The key travels once, over the same usbmux connection, into the Mac keychain.
public enum WorkerEnrollmentConstants {
    /// Loopback only on the phone and open only while the window is; not the server's 47830 nor the bridge's 47821.
    public static let port: UInt16 = 47831
    public static let protocolVersion = 1
    public static let windowDuration: Duration = .seconds(120)
    public static let nonceByteCount = 32
    public static let saltByteCount = 32
    /// Requests one window accepts in all; each one is shown to the owner, so a local process cannot fish for codes.
    public static let maxRequestsPerWindow = 3
    public static let maxNameLength = 32
    public static let labelPrefix = "mac:"
    /// How long either side waits for the other's next frame, except the Mac waiting for the owner's answer.
    public static let frameTimeout: Duration = .seconds(10)
    static let codeLabel = "tonamox-enroll/1/code"
}

/// Why the phone refused a request, or why an approval did not go through.
public enum WorkerEnrollmentRefusal: String, Codable, Error, Sendable, CaseIterable {
    case windowClosed = "window_closed"
    case windowExpired = "window_expired"
    case busy
    case denied
    case replayed
    case tooManyRequests = "too_many_requests"
    case unsupportedVersion = "unsupported_version"
    case malformed
    case unknownRequest = "unknown_request"
    case issueFailed = "issue_failed"

    /// Text for either screen. The Mac never bootstraps the language, so there it stays Spanish.
    public var message: String {
        switch AppLanguage.current {
        case .es: spanishMessage
        case .en: englishMessage
        case .ko: koreanMessage
        case .zhHans: chineseMessage
        }
    }

    private var koreanMessage: String {
        switch self {
        case .windowClosed: "iPhone에서 Mac 연결 창이 열려 있지 않습니다."
        case .windowExpired: "연결 창이 만료되었습니다(2분). iPhone에서 다시 여십시오."
        case .busy:
            "iPhone에 이미 다른 요청이 표시되어 있습니다. 이 Mac에서 보낸 요청이 아니면 iPhone에서 거부한 후 다시 시도하십시오."
        case .denied: "iPhone에서 거부되었습니다."
        case .replayed: "반복된 요청이므로 거부되었습니다."
        case .tooManyRequests: "이 창에서 요청이 너무 많아 창이 닫혔습니다. iPhone에서 다시 여십시오."
        case .unsupportedVersion: "iPhone과 Mac의 연결 버전이 다릅니다. 두 앱을 모두 업데이트하십시오."
        case .malformed: "읽을 수 없는 요청입니다."
        case .unknownRequest: "요청이 더 이상 대기 중이 아닙니다."
        case .issueFailed: "iPhone에서 키를 만들 수 없습니다."
        }
    }

    private var chineseMessage: String {
        switch self {
        case .windowClosed: "iPhone上没有打开用于连接Mac的窗口。"
        case .windowExpired: "连接窗口已过期（2分钟）。请在iPhone上重新打开。"
        case .busy: "iPhone上已显示另一个请求。如果该请求并非来自这台Mac，请在iPhone上拒绝，然后重试。"
        case .denied: "已在iPhone上拒绝。"
        case .replayed: "重复的请求：已拒绝。"
        case .tooManyRequests: "此窗口中的请求过多，窗口已关闭。请在iPhone上重新打开。"
        case .unsupportedVersion: "iPhone和Mac使用的连接协议版本不同：请更新这两个App。"
        case .malformed: "无法读取的请求。"
        case .unknownRequest: "该请求已不再等待处理。"
        case .issueFailed: "iPhone无法创建密钥。"
        }
    }

    private var englishMessage: String {
        switch self {
        case .windowClosed: "The iPhone does not have the window for linking a Mac open."
        case .windowExpired: "The linking window expired (2 minutes). Open it again on the iPhone."
        case .busy:
            "The iPhone already shows another request. Reject it there if it is not from this Mac and try again."
        case .denied: "Rejected on the iPhone."
        case .replayed: "Repeated request: rejected."
        case .tooManyRequests: "Too many requests in this window; it was closed. Open it again on the iPhone."
        case .unsupportedVersion: "Different linking version on the iPhone and on the Mac: update both apps."
        case .malformed: "Unreadable request."
        case .unknownRequest: "The request is no longer pending."
        case .issueFailed: "The iPhone could not create the key."
        }
    }

    private var spanishMessage: String {
        switch self {
        case .windowClosed: "El iPhone no tiene abierta la ventana para vincular un Mac."
        case .windowExpired: "La ventana para vincular caducó (2 minutos). Ábrela otra vez en el iPhone."
        case .busy: "El iPhone ya muestra otra solicitud. Recházala allí si no es de este Mac y vuelve a intentarlo."
        case .denied: "Se rechazó en el iPhone."
        case .replayed: "Solicitud repetida: se rechaza."
        case .tooManyRequests: "Demasiadas solicitudes en esta ventana; se cerró. Ábrela otra vez en el iPhone."
        case .unsupportedVersion: "Versión de vinculación distinta en el iPhone y en el Mac: actualiza las dos apps."
        case .malformed: "Solicitud ilegible."
        case .unknownRequest: "La solicitud ya no está pendiente."
        case .issueFailed: "El iPhone no pudo crear la clave."
        }
    }
}

/// The Mac's request. `name` comes from the peer and is untrusted until sanitized.
public struct WorkerEnrollmentRequest: Codable, Sendable, Equatable {
    public let version: Int
    public let name: String
    public let nonce: Data

    public init(name: String, nonce: Data, version: Int = WorkerEnrollmentConstants.protocolVersion) {
        self.version = version
        self.name = name
        self.nonce = nonce
    }
}

/// The key the phone hands to the Mac once. The secret never appears in any description, debug output or mirror.
public struct WorkerEnrollmentGrant: Codable, Sendable, Equatable, CustomStringConvertible,
    CustomDebugStringConvertible, CustomReflectable {
    public let keyID: UUID
    public let label: String
    public let secret: String

    public init(keyID: UUID, label: String, secret: String) {
        self.keyID = keyID
        self.label = label
        self.secret = secret
    }

    public var description: String { "WorkerEnrollmentGrant(\(keyID.uuidString), \(label), secret redacted)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror {
        Mirror(self, children: ["keyID": keyID, "label": label, "secret": "redacted"])
    }
}

/// Phone to Mac.
public enum WorkerEnrollmentReply: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible,
    CustomReflectable {
    case challenge(salt: Data)
    case granted(WorkerEnrollmentGrant)
    case refused(WorkerEnrollmentRefusal)

    public var description: String {
        switch self {
        case .challenge: "WorkerEnrollmentReply.challenge"
        case .granted(let grant): "WorkerEnrollmentReply.granted(\(grant))"
        case .refused(let refusal): "WorkerEnrollmentReply.refused(\(refusal.rawValue))"
        }
    }

    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["reply": description]) }
}

/// JSON bodies for the unauthenticated frames of `BridgeChannel`.
public enum WorkerEnrollmentWire {
    private struct ReplyBody: Codable {
        let type: String
        var salt: Data?
        var grant: WorkerEnrollmentGrant?
        var refusal: WorkerEnrollmentRefusal?
    }

    public static func encode(_ request: WorkerEnrollmentRequest) throws -> Data {
        try JSONEncoder().encode(request)
    }

    public static func decodeRequest(_ frame: Data) throws(WorkerEnrollmentRefusal) -> WorkerEnrollmentRequest {
        guard let request = try? JSONDecoder().decode(WorkerEnrollmentRequest.self, from: frame) else {
            throw .malformed
        }
        return request
    }

    public static func encode(_ reply: WorkerEnrollmentReply) throws -> Data {
        let body = switch reply {
        case .challenge(let salt): ReplyBody(type: "challenge", salt: salt)
        case .granted(let grant): ReplyBody(type: "granted", grant: grant)
        case .refused(let refusal): ReplyBody(type: "refused", refusal: refusal)
        }
        return try JSONEncoder().encode(body)
    }

    public static func decodeReply(_ frame: Data) throws(WorkerEnrollmentRefusal) -> WorkerEnrollmentReply {
        guard let body = try? JSONDecoder().decode(ReplyBody.self, from: frame) else { throw .malformed }
        switch (body.type, body.salt, body.grant, body.refusal) {
        case ("challenge", let salt?, nil, nil) where salt.count == WorkerEnrollmentConstants.saltByteCount:
            return .challenge(salt: salt)
        case ("granted", nil, let grant?, nil): return .granted(grant)
        case ("refused", nil, nil, let refusal?): return .refused(refusal)
        default: throw .malformed
        }
    }
}

public enum WorkerEnrollmentCode {
    /// Six digits from the phone's per-request salt and the exact request frame. The salt reaches the requester only
    /// after its request is fixed, so no requester can steer its digits toward the ones another one shows.
    public static func derive(requestFrame: Data, salt: Data) -> String {
        var hasher = SHA256()
        hasher.update(data: Data(WorkerEnrollmentConstants.codeLabel.utf8))
        hasher.update(data: salt)
        hasher.update(data: requestFrame)
        let leading = Data(hasher.finalize()).prefix(8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        let digits = String(leading % 1_000_000)
        return String(repeating: "0", count: 6 - digits.count) + digits
    }

    /// "123 456" for reading aloud and comparing.
    public static func grouped(_ digits: String) -> String {
        guard digits.count == 6 else { return digits }
        return String(digits.prefix(3)) + " " + String(digits.suffix(3))
    }
}

public enum WorkerEnrollmentLabel {
    /// The sanitized Mac name, or nil when nothing printable is left.
    public static func macName(_ raw: String) -> String? {
        guard case .success(let clean) = APIKeyLabel.sanitize(raw) else { return nil }
        let short = String(clean.prefix(WorkerEnrollmentConstants.maxNameLength)).trimmingCharacters(in: .whitespaces)
        return short.isEmpty ? nil : short
    }

    /// The key label the phone lists: `mac:<name>`.
    public static func keyLabel(macName: String) -> String {
        WorkerEnrollmentConstants.labelPrefix + macName
    }
}

/// One request waiting for the owner on the phone.
public struct WorkerEnrollmentPending: Identifiable, Sendable, Equatable {
    public let id: UUID
    /// Sanitized; still only what the Mac claims to be.
    public let macName: String
    public let comparisonCode: String
    public let salt: Data
    public let expiresAt: Date

    public var keyLabel: String { WorkerEnrollmentLabel.keyLabel(macName: macName) }
}

/// The phone's enrollment window: closed until the owner opens it, open for 120 s, single use. One request is
/// pending at a time and approval names the request the sheet shows, so a later request never takes its place.
public struct WorkerEnrollmentGate: Sendable {
    public enum Phase: Sendable, Equatable {
        case closed
        case open(until: Date)
        /// A key was handed out; the window cannot be reused.
        case consumed
    }

    public private(set) var stage: Phase = .closed
    public private(set) var pending: WorkerEnrollmentPending?
    private var seenNonces: Set<Data> = []
    private var requestCount = 0
    private let duration: TimeInterval

    public init(duration: Duration = WorkerEnrollmentConstants.windowDuration) {
        let parts = duration.components
        self.duration = TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }

    public func isOpen(now: Date) -> Bool {
        guard case .open(let until) = stage else { return false }
        return now < until
    }

    public var closesAt: Date? {
        guard case .open(let until) = stage else { return nil }
        return until
    }

    /// Every opening starts clean: requests, nonces and the pending one from an earlier window are gone.
    public mutating func open(now: Date) {
        stage = .open(until: now.addingTimeInterval(duration))
        pending = nil
        seenNonces = []
        requestCount = 0
    }

    public mutating func close() {
        if stage != .consumed { stage = .closed }
        pending = nil
    }

    /// Admits `requestFrame` as the pending request, or says why not. `salt` is fresh for every request.
    public mutating func receive(requestFrame: Data, now: Date, salt: Data? = nil)
        -> Result<WorkerEnrollmentPending, WorkerEnrollmentRefusal> {
        let salt = salt ?? BridgeRandom.bytes(WorkerEnrollmentConstants.saltByteCount)
        guard case .open(let until) = stage else { return .failure(.windowClosed) }
        guard now < until else {
            close()
            return .failure(.windowExpired)
        }
        guard pending == nil else { return .failure(.busy) }
        guard requestCount < WorkerEnrollmentConstants.maxRequestsPerWindow else {
            close()
            return .failure(.tooManyRequests)
        }
        requestCount += 1
        let request: WorkerEnrollmentRequest
        do {
            request = try WorkerEnrollmentWire.decodeRequest(requestFrame)
        } catch {
            return .failure(error)
        }
        guard request.version == WorkerEnrollmentConstants.protocolVersion else {
            return .failure(.unsupportedVersion)
        }
        guard request.nonce.count == WorkerEnrollmentConstants.nonceByteCount,
              let name = WorkerEnrollmentLabel.macName(request.name) else { return .failure(.malformed) }
        guard seenNonces.insert(request.nonce).inserted else { return .failure(.replayed) }
        let admitted = WorkerEnrollmentPending(
            id: UUID(), macName: name,
            comparisonCode: WorkerEnrollmentCode.derive(requestFrame: requestFrame, salt: salt),
            salt: salt, expiresAt: until)
        pending = admitted
        return .success(admitted)
    }

    /// The owner approved the request with `id`; the window is used up whatever happens next.
    public mutating func approve(_ id: UUID, now: Date) -> Result<WorkerEnrollmentPending, WorkerEnrollmentRefusal> {
        guard case .open(let until) = stage else { return .failure(.windowClosed) }
        guard now < until else {
            close()
            return .failure(.windowExpired)
        }
        guard let current = pending, current.id == id else { return .failure(.unknownRequest) }
        pending = nil
        stage = .consumed
        return .success(current)
    }

    /// Denied by the owner or abandoned by the Mac; the window stays open for another try.
    @discardableResult
    public mutating func drop(_ id: UUID) -> Bool {
        guard pending?.id == id else { return false }
        pending = nil
        return true
    }
}
