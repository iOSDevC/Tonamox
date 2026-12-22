#if os(macOS)
import Foundation
import Network
import Synchronization

public enum USBMuxError: Error, Equatable, Sendable {
    case unavailable(String)
    case closed
    case codec(USBMuxCodecError)
    /// usbmuxd answered Result != 0. Which number a real iPhone sends for "nothing listening" is not verified on
    /// hardware, so no number gets a meaning of its own.
    case result(Int)
    case deviceNotAttached(String)
    /// usbmuxd lists the device only over Network (Wi-Fi sync); tunnels are opened over USB only.
    case notOnUSB(String)
    case unexpectedReply(String)

    public var message: String {
        switch self {
        case .unavailable(let reason): "usbmuxd no responde: \(reason)"
        case .closed: "usbmuxd cerró la conexión."
        case .codec(let error): "Respuesta de usbmuxd ilegible: \(error)"
        case .result(let number): "usbmuxd no abrió la conexión (Result \(number))."
        case .deviceNotAttached(let udid): "El iPhone \(udid) no está conectado por USB."
        case .notOnUSB(let udid): "El iPhone \(udid) solo aparece por Wi-Fi: conecta el cable USB."
        case .unexpectedReply(let type): "Respuesta inesperada de usbmuxd: \(type)"
        }
    }
}

public enum USBMuxRoute: Equatable, Sendable {
    case usb(deviceID: Int)
    /// Listed only over Network (Wi-Fi sync); never tunnelled.
    case networkOnly
    case absent

    public var isUSB: Bool {
        if case .usb = self { true } else { false }
    }
}

/// A value delivered once and awaited once; finishing before the wait is fine.
final class Completion<Value: Sendable>: Sendable {
    private enum Delivery {
        case waiting(CheckedContinuation<Value, any Error>?)
        case finished(Result<Value, any Error>)
    }

    private let slot = Mutex<Delivery>(.waiting(nil))

    func finish(_ result: Result<Value, any Error>) {
        let continuation: CheckedContinuation<Value, any Error>? = slot.withLock { delivery in
            guard case .waiting(let continuation) = delivery else { return nil }
            delivery = .finished(result)
            return continuation
        }
        continuation?.resume(with: result)
    }

    func value() async throws -> Value {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Value, any Error>) in
            let ready: Result<Value, any Error>? = slot.withLock { delivery in
                switch delivery {
                case .waiting:
                    delivery = .waiting(continuation)
                    return nil
                case .finished(let result):
                    return result
                }
            }
            if let ready { continuation.resume(with: ready) }
        }
    }
}

/// One connection to usbmuxd. After a successful Connect the same connection is the raw tunnel.
final class USBMuxSocket: Sendable {
    let connection: NWConnection
    private let queue = DispatchQueue(label: "TerminalBridgeUSB.USBMuxSocket")

    init(socketPath: String) {
        connection = NWConnection(to: .unix(path: socketPath), using: .tcp)
    }

    func open() async throws {
        let ready = Completion<Void>()
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                ready.finish(.success(()))
            case .waiting(let error), .failed(let error):
                ready.finish(.failure(USBMuxError.unavailable(error.debugDescription)))
            case .cancelled:
                ready.finish(.failure(USBMuxError.closed))
            default:
                break
            }
        }
        connection.start(queue: queue)
        do {
            try await ready.value()
        } catch {
            connection.cancel()
            throw error
        }
    }

    func send(_ packet: Data) async throws {
        let sent = Completion<Void>()
        connection.send(content: packet, completion: .contentProcessed { error in
            if let error {
                sent.finish(.failure(USBMuxError.unavailable(error.debugDescription)))
            } else {
                sent.finish(.success(()))
            }
        })
        try await sent.value()
    }

    /// Reads exactly `count` bytes so nothing after a Connect reply is consumed from the tunnel.
    func receiveExactly(_ count: Int) async throws -> Data {
        var collected = Data()
        while collected.count < count {
            collected.append(try await receiveChunk(upTo: count - collected.count))
        }
        return collected
    }

    private func receiveChunk(upTo count: Int) async throws -> Data {
        let chunk = Completion<Data>()
        connection.receive(minimumIncompleteLength: 1, maximumLength: count) { content, _, isComplete, error in
            if let content, !content.isEmpty {
                chunk.finish(.success(content))
            } else if let error {
                chunk.finish(.failure(USBMuxError.unavailable(error.debugDescription)))
            } else if isComplete {
                chunk.finish(.failure(USBMuxError.closed))
            } else {
                chunk.finish(.success(Data()))
            }
        }
        return try await chunk.value()
    }

    func receiveReply() async throws -> USBMuxReply {
        do {
            let header = try USBMuxCodec.decodeHeader(try await receiveExactly(USBMuxCodec.headerByteCount))
            return try USBMuxCodec.decodeBody(try await receiveExactly(header.bodyLength))
        } catch let error as USBMuxCodecError {
            throw USBMuxError.codec(error)
        }
    }

    func cancel() {
        connection.cancel()
    }
}

/// Talks to usbmuxd over its Unix socket: Listen keeps the USB device map current,
/// ListDevices answers `status --usb`, Connect opens a tunnel to the phone's port.
public actor USBMuxClient {
    public static let defaultSocketPath = "/var/run/usbmuxd"

    private let socketPath: String
    private var nextTag: UInt32 = 0
    /// Keyed by normalized UDID; only USB entries, the ones a tunnel may use.
    private var usbDevices: [String: USBMuxDevice] = [:]
    /// Non-USB entries (Network), kept only to explain a refusal.
    private var otherDevices: [String: USBMuxDevice] = [:]
    private var listener: Task<Void, Never>?
    private var listenerSocket: USBMuxSocket?
    private var watchers: [UUID: AsyncStream<[USBMuxDevice]>.Continuation] = [:]

    public init(socketPath: String = USBMuxClient.defaultSocketPath) {
        self.socketPath = socketPath
    }

    public func listDevices() async throws -> [USBMuxDevice] {
        let socket = USBMuxSocket(socketPath: socketPath)
        defer { socket.cancel() }
        try await socket.open()
        try await socket.send(try USBMuxCodec.listDevices(tag: takeTag()))
        let reply = try await socket.receiveReply()
        guard case .deviceList(let devices) = reply else { throw USBMuxError.unexpectedReply("\(reply)") }
        return devices
    }

    /// A tunnel to `port` on the device. The returned connection is already `.ready`.
    /// Cancelling the caller closes the socket, so a Connect usbmuxd never answers ends with `CancellationError`.
    public func connect(deviceID: Int, port: UInt16) async throws -> NWConnection {
        try Task.checkCancellation()
        let socket = USBMuxSocket(socketPath: socketPath)
        let packet = try USBMuxCodec.connect(deviceID: deviceID, port: port, tag: takeTag())
        do {
            try await withTaskCancellationHandler {
                try await socket.open()
                try await socket.send(packet)
                let reply = try await socket.receiveReply()
                guard case .result(let number) = reply else { throw USBMuxError.unexpectedReply("\(reply)") }
                guard number == 0 else { throw USBMuxError.result(number) }
            } onCancel: {
                socket.cancel()
            }
        } catch {
            // The device list follows Attached/Detached only: a Result number's meaning is not verified.
            socket.cancel()
            if Task.isCancelled { throw CancellationError() }
            throw error
        }
        return socket.connection
    }

    /// A tunnel to `port` on `udid` over USB only; a device seen only over Network is refused before any Connect.
    public func connectUSB(udid: String, port: UInt16, deviceWait: Duration = .seconds(3)) async throws -> NWConnection {
        let deviceID = try await usbDeviceID(for: udid, timeout: deviceWait)
        return try await connect(deviceID: deviceID, port: port)
    }

    /// The DeviceID of `udid` attached over USB, waiting up to `timeout` for Listen events.
    public func usbDeviceID(for udid: String, timeout: Duration) async throws -> Int {
        let deadline = ContinuousClock.now + timeout
        // A Network entry can be listed before the USB one, so only a USB entry ends the wait.
        while ContinuousClock.now < deadline, !route(for: udid).isUSB {
            try await Task.sleep(for: .milliseconds(100))
        }
        switch route(for: udid) {
        case .usb(let deviceID): return deviceID
        case .networkOnly: throw USBMuxError.notOnUSB(udid)
        case .absent: throw USBMuxError.deviceNotAttached(udid)
        }
    }

    /// How `udid` is attached right now, from the Listen events seen so far. Network changes publish no update,
    /// so a caller that shows the Wi-Fi-only case asks again on its own cadence.
    public func route(for udid: String) -> USBMuxRoute {
        startListeningIfNeeded()
        let key = USBMuxDevice.normalizedUDID(udid)
        if let device = usbDevices[key] { return .usb(deviceID: device.deviceID) }
        return otherDevices[key] == nil ? .absent : .networkOnly
    }

    /// USB devices as Attached/Detached change them, sorted by serial number; the current list comes first. The
    /// stream finishes when usbmuxd drops the Listen socket (restart): call again to resume.
    public func usbDeviceUpdates() -> AsyncStream<[USBMuxDevice]> {
        startListeningIfNeeded()
        let (stream, continuation) = AsyncStream.makeStream(of: [USBMuxDevice].self,
                                                            bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        watchers[id] = continuation
        continuation.yield(sortedUSBDevices)
        continuation.onTermination = { _ in
            Task { await self.removeWatcher(id) }
        }
        return stream
    }

    public func stop() {
        listener?.cancel()
        listenerSocket?.cancel()
        listener = nil
        listenerSocket = nil
        endWatchers()
    }

    var knownUSBDevices: [String: Int] {
        usbDevices.mapValues(\.deviceID)
    }

    private var sortedUSBDevices: [USBMuxDevice] {
        usbDevices.values.sorted { $0.serialNumber < $1.serialNumber }
    }

    private func removeWatcher(_ id: UUID) {
        watchers[id] = nil
    }

    private func takeTag() -> UInt32 {
        nextTag &+= 1
        return nextTag
    }

    private func startListeningIfNeeded() {
        guard listener == nil else { return }
        let socket = USBMuxSocket(socketPath: socketPath)
        let tag = takeTag()
        listenerSocket = socket
        listener = Task { await self.listen(on: socket, tag: tag) }
    }

    private func listen(on socket: USBMuxSocket, tag: UInt32) async {
        defer { listenerEnded(socket) }
        do {
            try await socket.open()
            try await socket.send(try USBMuxCodec.listen(tag: tag))
            guard try await socket.receiveReply() == .result(0) else { return }
            while !Task.isCancelled {
                apply(try await socket.receiveReply())
            }
        } catch {
            return
        }
    }

    private func apply(_ reply: USBMuxReply) {
        let before = sortedUSBDevices
        switch reply {
        case .attached(let device) where device.isUSB:
            usbDevices[USBMuxDevice.normalizedUDID(device.serialNumber)] = device
        case .attached(let device):
            otherDevices[USBMuxDevice.normalizedUDID(device.serialNumber)] = device
        case .detached(let deviceID):
            forget(deviceID: deviceID)
        default:
            break
        }
        publishIfChanged(from: before)
    }

    private func forget(deviceID: Int) {
        let before = sortedUSBDevices
        usbDevices = usbDevices.filter { $0.value.deviceID != deviceID }
        otherDevices = otherDevices.filter { $0.value.deviceID != deviceID }
        publishIfChanged(from: before)
    }

    private func publishIfChanged(from before: [USBMuxDevice]) {
        let now = sortedUSBDevices
        guard now != before else { return }
        for watcher in watchers.values { watcher.yield(now) }
    }

    /// A dropped Listen socket (usbmuxd restart) is reopened by the next dial.
    private func listenerEnded(_ socket: USBMuxSocket) {
        socket.cancel()
        guard listenerSocket === socket else { return }
        listener = nil
        listenerSocket = nil
        endWatchers()
    }

    private func endWatchers() {
        usbDevices = [:]
        otherDevices = [:]
        for watcher in watchers.values { watcher.finish() }
        watchers = [:]
    }
}
#endif
