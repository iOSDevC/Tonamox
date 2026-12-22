#if os(macOS)
import Darwin
import Foundation
import Synchronization
import TerminalBridgeUSB

/// A usbmuxd on a private Unix socket. By default one UDID is attached over USB (id 5) and Network (id 6).
/// Connect to `openPort` (network byte order) answers Result 0 and echoes the tunnel; any other port gets
/// `refusalNumber` (3 by default, the libimobiledevice convention; a real iPhone's number is not verified).
/// Listen clients get the current devices, then whatever ``attach(_:)`` and ``detach(id:)`` push.
public final class FakeUSBMuxd: Sendable {
    public struct Entry: Sendable, Equatable {
        public let id: Int
        public let connectionType: String
        public let udid: String

        public init(id: Int, connectionType: String, udid: String = FakeUSBMuxd.udid) {
            self.id = id
            self.connectionType = connectionType
            self.udid = udid
        }
    }

    public struct SetupFailed: Error {}

    public static let udid = "00008150-001A2B3C4D5E6F7A"
    public static let openPort: UInt16 = 47821
    /// Connect to this port gets no reply at all; the socket stays open until ``stop()``.
    public static let silentPort: UInt16 = 47829
    public static let usbAndNetwork = [Entry(id: 5, connectionType: "USB"), Entry(id: 6, connectionType: "Network")]

    public let path: String
    private let listener: Int32
    private let devices: Mutex<[Entry]>
    private let connectPorts = Mutex<[Int]>([])
    private let clients = Mutex<[Int32]>([])
    private let listenClients = Mutex<[Int32]>([])
    private let refusalNumber: Int

    public init(devices: [Entry] = FakeUSBMuxd.usbAndNetwork, refusalNumber: Int = 3) throws {
        self.devices = Mutex(devices)
        self.refusalNumber = refusalNumber
        path = FileManager.default.temporaryDirectory.path(percentEncoded: false)
            + "tnx-mux-\(UUID().uuidString.prefix(6)).sock"
        listener = socket(AF_UNIX, SOCK_STREAM, 0)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { throw SetupFailed() }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: bytes)
        }
        let length = socklen_t(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, length) }
        }
        guard bound == 0, Darwin.listen(listener, 8) == 0 else { throw SetupFailed() }
        let server = self
        Thread.detachNewThread { server.acceptLoop() }
    }

    public var receivedConnectPorts: [Int] {
        connectPorts.withLock { $0 }
    }

    /// Adds a device and tells every Listen client.
    public func attach(_ entry: Entry) {
        devices.withLock { $0.append(entry) }
        broadcast(attached(entry))
    }

    /// Removes a device and tells every Listen client.
    public func detach(id: Int) {
        devices.withLock { $0.removeAll { $0.id == id } }
        broadcast(["MessageType": "Detached", "DeviceID": id])
    }

    /// Closes every Listen socket, as a usbmuxd restart does.
    public func dropListeners() {
        listenClients.withLock { descriptors in
            descriptors.forEach { Darwin.shutdown($0, SHUT_RDWR) }
            descriptors.removeAll()
        }
    }

    public func stop() {
        Darwin.close(listener)
        clients.withLock { descriptors in
            descriptors.forEach { Darwin.close($0) }
            descriptors.removeAll()
        }
        unlink(path)
    }

    private func acceptLoop() {
        while true {
            let client = accept(listener, nil, nil)
            guard client >= 0 else { return }
            clients.withLock { $0.append(client) }
            let server = self
            Thread.detachNewThread { server.serve(client) }
        }
    }

    private func serve(_ client: Int32) {
        guard let request = readPacket(client) else { return }
        let tag = request.tag
        let current = devices.withLock { $0 }
        switch request.body["MessageType"] as? String {
        case "Listen":
            reply(client, ["MessageType": "Result", "Number": 0], tag: tag)
            current.forEach { reply(client, attached($0), tag: 0) }
            listenClients.withLock { $0.append(client) }
        case "ListDevices":
            reply(client, ["DeviceList": current.map(attached)], tag: tag)
        case "Connect":
            let port = (request.body["PortNumber"] as? NSNumber)?.intValue ?? -1
            connectPorts.withLock { $0.append(port) }
            if port == Int(Self.silentPort.bigEndian) { return }
            guard port == Int(Self.openPort.bigEndian) else {
                reply(client, ["MessageType": "Result", "Number": refusalNumber], tag: tag)
                return
            }
            reply(client, ["MessageType": "Result", "Number": 0], tag: tag)
            echo(client)
        default:
            reply(client, ["MessageType": "Result", "Number": 1], tag: tag)
        }
    }

    private func broadcast(_ body: [String: Any]) {
        let targets = listenClients.withLock { $0 }
        targets.forEach { reply($0, body, tag: 0) }
    }

    private func attached(_ entry: Entry) -> [String: Any] {
        [
            "MessageType": "Attached",
            "DeviceID": entry.id,
            "Properties": ["ConnectionType": entry.connectionType, "DeviceID": entry.id, "SerialNumber": entry.udid],
        ]
    }

    private func readPacket(_ client: Int32) -> (tag: UInt32, body: [String: Any])? {
        guard let headerBytes = readExactly(client, USBMuxCodec.headerByteCount),
              let header = try? USBMuxCodec.decodeHeader(headerBytes),
              let body = readExactly(client, header.bodyLength),
              let plist = try? PropertyListSerialization.propertyList(from: body, format: nil) as? [String: Any]
        else { return nil }
        return (header.tag, plist)
    }

    private func readExactly(_ client: Int32, _ count: Int) -> Data? {
        var buffer = [UInt8](repeating: 0, count: count)
        var filled = 0
        while filled < count {
            let read = buffer.withUnsafeMutableBytes { Darwin.read(client, $0.baseAddress! + filled, count - filled) }
            guard read > 0 else { return nil }
            filled += read
        }
        return Data(buffer)
    }

    private func reply(_ client: Int32, _ body: [String: Any], tag: UInt32) {
        guard let encoded = try? PropertyListSerialization.data(fromPropertyList: body, format: .xml, options: 0)
        else { return }
        let header = USBMuxCodec.Header(length: UInt32(USBMuxCodec.headerByteCount + encoded.count),
                                        version: USBMuxCodec.plistVersion, message: USBMuxCodec.plistMessage, tag: tag)
        writeAll(USBMuxCodec.encodeHeader(header) + encoded, to: client)
    }

    private func writeAll(_ data: Data, to client: Int32) {
        data.withUnsafeBytes { buffer in
            guard var cursor = buffer.baseAddress else { return }
            var remaining = buffer.count
            while remaining > 0 {
                let written = Darwin.write(client, cursor, remaining)
                guard written > 0 else { return }
                cursor += written
                remaining -= written
            }
        }
    }

    private func echo(_ client: Int32) {
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let read = buffer.withUnsafeMutableBytes { Darwin.read(client, $0.baseAddress!, 4096) }
            guard read > 0 else { return }
            _ = buffer.withUnsafeBytes { Darwin.write(client, $0.baseAddress!, read) }
        }
    }
}
#endif
