import Foundation

/// What the phone screen follows while the window is open.
public enum WorkerEnrollmentEvent: Sendable, Equatable {
    case opened(until: Date)
    /// A request waits for the owner; the sheet shows exactly this one.
    case pending(WorkerEnrollmentPending)
    /// The pending request ended without a key: the owner denied it or the Mac left.
    case dropped(UUID)
    /// A request refused before it reached the owner.
    case refused(WorkerEnrollmentRefusal)
    case closed(WorkerEnrollmentClosure)
}

public enum WorkerEnrollmentClosure: Sendable, Equatable {
    case linked(keyID: UUID, label: String)
    case expired
    case byOwner
    case tooManyRequests
    case failed
}

public enum WorkerEnrollmentApproval: Sendable, Equatable {
    case linked(keyID: UUID, label: String)
    case refused(WorkerEnrollmentRefusal)
    /// The key exists on the phone but never reached the Mac: revoke it.
    case undelivered(keyID: UUID)
}

/// The phone side: a 127.0.0.1 listener that exists only while the window is open, the gate's rules, and the
/// connection of the pending request. The app supplies the sheet and the `issue` closure.
public actor WorkerEnrollmentHost {
    public nonisolated let events: AsyncStream<WorkerEnrollmentEvent>
    private let eventSink: AsyncStream<WorkerEnrollmentEvent>.Continuation
    private let port: UInt16
    private let duration: Duration
    private let frameTimeout: Duration
    private let now: @Sendable () -> Date
    private var gate: WorkerEnrollmentGate
    private var listener: LoopbackListener?
    private var pendingChannels: [UUID: BridgeChannel] = [:]
    private var acceptTask: Task<Void, Never>?
    private var expiryTask: Task<Void, Never>?
    /// Bumped on every open, close and shutdown, so a late connection, timer or listener start of an earlier
    /// window does nothing.
    private var generation = 0
    private let checkpoints: WorkerEnrollmentCheckpoints

    public init(port: UInt16 = WorkerEnrollmentConstants.port,
                duration: Duration = WorkerEnrollmentConstants.windowDuration,
                frameTimeout: Duration = WorkerEnrollmentConstants.frameTimeout,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.init(port: port, duration: duration, frameTimeout: frameTimeout, now: now,
                  checkpoints: WorkerEnrollmentCheckpoints())
    }

    init(port: UInt16, duration: Duration, frameTimeout: Duration, now: @escaping @Sendable () -> Date,
         checkpoints: WorkerEnrollmentCheckpoints) {
        self.port = port
        self.duration = duration
        self.frameTimeout = frameTimeout
        self.now = now
        self.checkpoints = checkpoints
        gate = WorkerEnrollmentGate(duration: duration)
        (events, eventSink) = AsyncStream.makeStream(of: WorkerEnrollmentEvent.self)
    }

    deinit {
        eventSink.finish()
    }

    public var isOpen: Bool { gate.isOpen(now: now()) && listener != nil }

    /// Opens a fresh window; returns the bound port (useful with port 0 in tests). A `close()` or another `open()`
    /// while the listener starts wins: this one stops its listener and throws `LoopbackListenerError.stopped`.
    @discardableResult
    public func open() async throws -> UInt16 {
        shutDown(nil)
        let opening = generation
        let created = LoopbackListener(port: port, maxUnauthenticated: 2)
        let bound = try await created.start()
        await checkpoints.listenerStarted(bound)
        guard opening == generation, !Task.isCancelled else {
            created.stop()
            throw LoopbackListenerError.stopped
        }
        generation += 1
        listener = created
        gate.open(now: now())
        acceptTask = makeAcceptTask(created, generation: generation)
        expiryTask = makeExpiryTask(generation: generation)
        if let until = gate.closesAt { eventSink.yield(.opened(until: until)) }
        return bound
    }

    /// Also ends an `open()` still waiting for its listener.
    public func close() {
        shutDown(.byOwner)
    }

    public func deny(_ id: UUID) async {
        guard gate.drop(id), let channel = pendingChannels.removeValue(forKey: id) else { return }
        eventSink.yield(.dropped(id))
        await Self.send(.refused(.denied), on: channel)
        channel.close()
    }

    /// Approves the request with `id`, the one the sheet shows. `issue` gets the key label and must return a key that
    /// is already saved; the secret goes to the Mac and nowhere else.
    public func approve(_ id: UUID,
                        issue: @Sendable (String) async throws -> WorkerEnrollmentGrant) async
        -> WorkerEnrollmentApproval {
        switch gate.approve(id, now: now()) {
        case .failure(let refusal):
            if refusal == .windowExpired { shutDown(.expired) }
            return .refused(refusal)
        case .success(let approved):
            guard let channel = pendingChannels.removeValue(forKey: id) else {
                shutDown(.failed)
                return .refused(.unknownRequest)
            }
            let issuing = generation
            let grant: WorkerEnrollmentGrant
            do {
                grant = try await issue(approved.keyLabel)
            } catch {
                await Self.send(.refused(.issueFailed), on: channel)
                channel.close()
                shutDown(.failed)
                return .refused(.issueFailed)
            }
            // Closed while the key was being made (the app went to the background, say): it must not leave.
            guard issuing == generation else {
                await Self.send(.refused(.windowClosed), on: channel)
                channel.close()
                return .undelivered(keyID: grant.keyID)
            }
            let delivered = await Self.send(.granted(grant), on: channel)
            channel.close()
            guard delivered else {
                shutDown(.failed)
                return .undelivered(keyID: grant.keyID)
            }
            shutDown(.linked(keyID: grant.keyID, label: grant.label))
            return .linked(keyID: grant.keyID, label: grant.label)
        }
    }

    // MARK: Connections

    private func makeAcceptTask(_ created: LoopbackListener, generation: Int) -> Task<Void, Never> {
        Task { [weak self] in
            for await channel in created.connections {
                await self?.serve(channel, generation: generation)
            }
        }
    }

    private func makeExpiryTask(generation: Int) -> Task<Void, Never> {
        let duration = duration
        return Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            await self?.expire(generation: generation)
        }
    }

    private func serve(_ channel: BridgeChannel, generation: Int) {
        Task { await self.handle(channel, generation: generation) }
    }

    private func handle(_ channel: BridgeChannel, generation: Int) async {
        let frame: Data
        do {
            try await channel.start()
            frame = try await Self.receive(on: channel, timeout: frameTimeout)
        } catch {
            channel.close()
            return
        }
        guard generation == self.generation, listener != nil else {
            await Self.send(.refused(.windowClosed), on: channel)
            channel.close()
            return
        }
        switch gate.receive(requestFrame: frame, now: now()) {
        case .failure(let refusal):
            eventSink.yield(.refused(refusal))
            await Self.send(.refused(refusal), on: channel)
            channel.close()
            switch refusal {
            case .windowExpired: shutDown(.expired)
            case .tooManyRequests: shutDown(.tooManyRequests)
            default: break
            }
        case .success(let admitted):
            pendingChannels[admitted.id] = channel
            guard await Self.send(.challenge(salt: admitted.salt), on: channel) else {
                abandon(admitted.id)
                return
            }
            await checkpoints.challengeSent()
            // Closed or expired during the send: no sheet. Whoever shut the window owns the channel now.
            guard generation == self.generation else { return }
            eventSink.yield(.pending(admitted))
            // The Mac sends nothing more; any frame or a close ends the request.
            _ = try? await channel.receiveFrame()
            abandon(admitted.id)
        }
    }

    private func abandon(_ id: UUID) {
        guard gate.drop(id) else { return }
        pendingChannels.removeValue(forKey: id)?.close()
        eventSink.yield(.dropped(id))
    }

    private func expire(generation: Int) async {
        guard generation == self.generation, listener != nil else { return }
        let waiting = Array(pendingChannels.values)
        pendingChannels = [:]
        shutDown(.expired)
        for channel in waiting {
            await Self.send(.refused(.windowExpired), on: channel)
            channel.close()
        }
    }

    /// Stops listening and ends every connection; `reason` nil when a new window replaces the old one silently.
    private func shutDown(_ reason: WorkerEnrollmentClosure?) {
        let wasListening = listener != nil
        generation += 1
        listener?.stop()
        listener = nil
        acceptTask?.cancel()
        acceptTask = nil
        expiryTask?.cancel()
        expiryTask = nil
        pendingChannels.values.forEach { $0.close() }
        pendingChannels = [:]
        gate.close()
        if wasListening, let reason { eventSink.yield(.closed(reason)) }
    }

    // MARK: Frames

    @discardableResult
    private static func send(_ reply: WorkerEnrollmentReply, on channel: BridgeChannel) async -> Bool {
        guard let body = try? WorkerEnrollmentWire.encode(reply) else { return false }
        do {
            try await channel.sendFrame(body)
            return true
        } catch {
            return false
        }
    }

    static func receive(on channel: BridgeChannel, timeout: Duration) async throws -> Data {
        let timer = Task {
            try? await Task.sleep(for: timeout)
            if !Task.isCancelled { channel.close() }
        }
        defer { timer.cancel() }
        return try await channel.receiveFrame()
    }
}

/// Test seams: suspension points the host awaits where a concurrent close or expiry must win.
struct WorkerEnrollmentCheckpoints: Sendable {
    var listenerStarted: @Sendable (UInt16) async -> Void = { _ in }
    var challengeSent: @Sendable () async -> Void = {}
}

public enum WorkerEnrollmentText {
    /// The first 8 hex digits of a key id, as both apps show it.
    public static func shortID(_ id: UUID) -> String {
        String(id.uuidString.prefix(8))
    }
}

public enum WorkerEnrollmentClientError: Error, Equatable, Sendable {
    case refused(WorkerEnrollmentRefusal)
    case invalidName
    /// The phone closed the connection without an answer (window closed or app gone).
    case closed
    case timedOut
    case unexpectedReply
    /// The phone made a key the Mac refused to store; `keyID` is what the owner looks for to revoke it.
    case invalidGrant(keyID: UUID)
    case transport(String)
    case cancelled

    public var message: String {
        switch self {
        case .refused(let refusal): refusal.message
        case .invalidName: "Escribe un nombre para este Mac (letras, números, espacio, punto, guion)."
        case .closed: "El iPhone cerró la conexión sin responder: abre «Vincular un Mac» en Tonamox Remote."
        case .timedOut: "El iPhone no respondió a tiempo."
        case .unexpectedReply: "Respuesta inesperada del iPhone."
        case .invalidGrant(let keyID):
            "El iPhone devolvió una clave que no corresponde a esta solicitud; no se guardó. Revoca en el iPhone la "
                + "clave con id \(WorkerEnrollmentText.shortID(keyID)) (Servidor web › Claves API)."
        case .transport(let detail): "Conexión con el iPhone interrumpida (\(detail))."
        case .cancelled: "Vinculación cancelada."
        }
    }
}

/// The Mac side: one request over a ready channel (a usbmux tunnel to the phone's enrollment port).
public enum WorkerEnrollmentClient {
    /// Sends the request, hands the comparison code to `showCode`, then waits for the owner's answer on the phone.
    /// The returned grant holds the secret: store it and drop it.
    public static func enroll(
        over channel: BridgeChannel,
        macName: String,
        nonce: Data? = nil,
        frameTimeout: Duration = WorkerEnrollmentConstants.frameTimeout,
        answerTimeout: Duration = WorkerEnrollmentConstants.windowDuration + .seconds(10),
        showCode: @Sendable (String) async -> Void
    ) async throws(WorkerEnrollmentClientError) -> WorkerEnrollmentGrant {
        guard let name = WorkerEnrollmentLabel.macName(macName) else { throw .invalidName }
        let nonce = nonce ?? BridgeRandom.bytes(WorkerEnrollmentConstants.nonceByteCount)
        defer { channel.close() }
        do {
            return try await withTaskCancellationHandler {
                try await exchange(over: channel, name: name, nonce: nonce, frameTimeout: frameTimeout,
                                   answerTimeout: answerTimeout, showCode: showCode)
            } onCancel: {
                channel.close()
            }
        } catch let error as WorkerEnrollmentClientError {
            throw error
        } catch is CancellationError {
            throw .cancelled
        } catch {
            throw .transport(String(describing: type(of: error)))
        }
    }

    private static func exchange(
        over channel: BridgeChannel, name: String, nonce: Data, frameTimeout: Duration, answerTimeout: Duration,
        showCode: @Sendable (String) async -> Void
    ) async throws -> WorkerEnrollmentGrant {
        let frame = try WorkerEnrollmentWire.encode(WorkerEnrollmentRequest(name: name, nonce: nonce))
        try await channel.start()
        try await channel.sendFrame(frame)
        let salt: Data
        switch try await reply(on: channel, timeout: frameTimeout) {
        case .challenge(let received): salt = received
        case .refused(let refusal): throw WorkerEnrollmentClientError.refused(refusal)
        case .granted: throw WorkerEnrollmentClientError.unexpectedReply
        }
        await showCode(WorkerEnrollmentCode.derive(requestFrame: frame, salt: salt))
        switch try await reply(on: channel, timeout: answerTimeout) {
        case .granted(let grant):
            guard isValid(grant, name: name) else { throw WorkerEnrollmentClientError.invalidGrant(keyID: grant.keyID) }
            return grant
        case .refused(let refusal): throw WorkerEnrollmentClientError.refused(refusal)
        case .challenge: throw WorkerEnrollmentClientError.unexpectedReply
        }
    }

    /// The label must be the one asked for, and the secret must fit in an HTTP header.
    static func isValid(_ grant: WorkerEnrollmentGrant, name: String) -> Bool {
        guard grant.label == WorkerEnrollmentLabel.keyLabel(macName: name) else { return false }
        let bytes = Array(grant.secret.utf8)
        return (1...256).contains(bytes.count) && bytes.allSatisfy { (0x21...0x7E).contains($0) }
    }

    private static func reply(on channel: BridgeChannel, timeout: Duration) async throws -> WorkerEnrollmentReply {
        let timedOut = OneShot<Void>()
        let timer = Task {
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            timedOut.finish(.success(()))
            channel.close()
        }
        defer { timer.cancel() }
        let frame: Data
        do {
            frame = try await channel.receiveFrame()
        } catch {
            if timedOut.isFinished { throw WorkerEnrollmentClientError.timedOut }
            if Task.isCancelled { throw CancellationError() }
            throw WorkerEnrollmentClientError.closed
        }
        do {
            return try WorkerEnrollmentWire.decodeReply(frame)
        } catch {
            throw WorkerEnrollmentClientError.unexpectedReply
        }
    }
}
