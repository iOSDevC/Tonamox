#if os(macOS)
import Foundation
import Network
import Synchronization
import Testing
@testable import TerminalBridgeUSB
import USBMuxTestSupport

@Suite(.serialized, .timeLimit(.minutes(1))) struct USBMuxClientTests {
    private static let usb = USBMuxDevice(deviceID: 5, serialNumber: FakeUSBMuxd.udid, connectionType: "USB")

    @Test func listDevicesReturnsEveryConnectionType() async throws {
        let muxd = try FakeUSBMuxd()
        defer { muxd.stop() }
        let devices = try await USBMuxClient(socketPath: muxd.path).listDevices()
        #expect(devices.map(\.deviceID) == [5, 6])
        #expect(devices.filter(\.isUSB).map(\.deviceID) == [5])
    }

    @Test func listenKeepsOnlyTheUSBEntryForAUDID() async throws {
        let muxd = try FakeUSBMuxd()
        defer { muxd.stop() }
        let client = USBMuxClient(socketPath: muxd.path)
        let deviceID = try await client.usbDeviceID(for: "00008150001a2b3c4d5e6f7a", timeout: .seconds(3))
        #expect(deviceID == 5)
        #expect(await client.knownUSBDevices == [USBMuxDevice.normalizedUDID(FakeUSBMuxd.udid): 5])
        await #expect(throws: USBMuxError.deviceNotAttached("0000AAAA-0000BBBB0000CCCC")) {
            try await client.usbDeviceID(for: "0000AAAA-0000BBBB0000CCCC", timeout: .milliseconds(200))
        }
        await client.stop()
    }

    @Test func refusedConnectSurfacesTheResultNumberAndUsesNetworkByteOrder() async throws {
        let muxd = try FakeUSBMuxd()
        defer { muxd.stop() }
        let client = USBMuxClient(socketPath: muxd.path)
        await #expect(throws: USBMuxError.result(3)) {
            try await client.connect(deviceID: 5, port: 47822)
        }
        #expect(muxd.receivedConnectPorts == [Int(UInt16(47822).bigEndian)])
    }

    @Test func refusedConnectKeepsTheDeviceListed() async throws {
        let muxd = try FakeUSBMuxd(refusalNumber: 2)
        defer { muxd.stop() }
        let client = USBMuxClient(socketPath: muxd.path)
        var updates = await client.usbDeviceUpdates().makeAsyncIterator()
        #expect(try await Self.next(&updates, matching: { $0 == [Self.usb] }))
        await #expect(throws: USBMuxError.result(2)) {
            try await client.connect(deviceID: 5, port: 47822)
        }
        #expect(await client.knownUSBDevices == [USBMuxDevice.normalizedUDID(FakeUSBMuxd.udid): 5])
        #expect(await client.route(for: FakeUSBMuxd.udid) == .usb(deviceID: 5))
        await client.stop()
    }

    @Test func cancellingAnUnansweredConnectEndsIt() async throws {
        let muxd = try FakeUSBMuxd()
        let client = USBMuxClient(socketPath: muxd.path)
        let task = Task { try await client.connect(deviceID: 5, port: FakeUSBMuxd.silentPort) }
        while muxd.receivedConnectPorts.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
        }
        let ended = Mutex(false)
        let watcher = Task {
            _ = try? await task.value
            ended.withLock { $0 = true }
        }
        task.cancel()
        try await Task.sleep(for: .seconds(1))
        let endedOnCancel = ended.withLock { $0 }
        // Closing the fake's sockets unblocks a Connect that ignored the cancel, so the test itself ends.
        muxd.stop()
        await watcher.value
        #expect(endedOnCancel)
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func resultTextNamesTheNumberWithoutGuessingItsMeaning() {
        for number in [2, 3, 6] {
            #expect(USBMuxError.result(number).message == "usbmuxd no abrió la conexión (Result \(number)).")
        }
    }

    @Test func routeReportsANetworkOnlyDevice() async throws {
        let muxd = try FakeUSBMuxd(devices: [.init(id: 6, connectionType: "Network")])
        defer { muxd.stop() }
        let client = USBMuxClient(socketPath: muxd.path)
        let deadline = ContinuousClock.now + .seconds(3)
        while await client.route(for: FakeUSBMuxd.udid) == .absent, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(await client.route(for: FakeUSBMuxd.udid) == .networkOnly)
        #expect(await client.route(for: "0000AAAA-0000BBBB0000CCCC") == .absent)
        #expect(muxd.receivedConnectPorts.isEmpty)
        await client.stop()
    }

    @Test func networkOnlyDeviceIsRefusedBeforeAnyConnect() async throws {
        let muxd = try FakeUSBMuxd(devices: [.init(id: 6, connectionType: "Network")])
        defer { muxd.stop() }
        let client = USBMuxClient(socketPath: muxd.path)
        await #expect(throws: USBMuxError.notOnUSB(FakeUSBMuxd.udid)) {
            try await client.connectUSB(udid: FakeUSBMuxd.udid, port: FakeUSBMuxd.openPort,
                                        deviceWait: .milliseconds(500))
        }
        #expect(muxd.receivedConnectPorts.isEmpty)
        await client.stop()
    }

    @Test func connectUSBUsesTheUSBDeviceID() async throws {
        let muxd = try FakeUSBMuxd()
        defer { muxd.stop() }
        let client = USBMuxClient(socketPath: muxd.path)
        let tunnel = try await client.connectUSB(udid: FakeUSBMuxd.udid, port: FakeUSBMuxd.openPort)
        #expect(tunnel.state == .ready)
        tunnel.cancel()
        #expect(muxd.receivedConnectPorts == [Int(FakeUSBMuxd.openPort.bigEndian)])
        await client.stop()
    }

    @Test func updatesFollowAttachedAndDetached() async throws {
        let muxd = try FakeUSBMuxd()
        defer { muxd.stop() }
        let client = USBMuxClient(socketPath: muxd.path)
        var updates = await client.usbDeviceUpdates().makeAsyncIterator()
        #expect(try await Self.next(&updates, matching: { $0 == [Self.usb] }))
        muxd.detach(id: 5)
        #expect(try await Self.next(&updates, matching: { $0.isEmpty }))
        await #expect(throws: USBMuxError.notOnUSB(FakeUSBMuxd.udid)) {
            try await client.usbDeviceID(for: FakeUSBMuxd.udid, timeout: .milliseconds(200))
        }
        muxd.attach(.init(id: 9, connectionType: "USB"))
        let back = USBMuxDevice(deviceID: 9, serialNumber: FakeUSBMuxd.udid, connectionType: "USB")
        #expect(try await Self.next(&updates, matching: { $0 == [back] }))
        #expect(try await client.usbDeviceID(for: FakeUSBMuxd.udid, timeout: .seconds(1)) == 9)
        await client.stop()
    }

    @Test func networkAttachDoesNotEnterTheUSBList() async throws {
        let muxd = try FakeUSBMuxd(devices: [])
        defer { muxd.stop() }
        let client = USBMuxClient(socketPath: muxd.path)
        var updates = await client.usbDeviceUpdates().makeAsyncIterator()
        #expect(await updates.next() == [])
        muxd.attach(.init(id: 6, connectionType: "Network"))
        await #expect(throws: USBMuxError.notOnUSB(FakeUSBMuxd.udid)) {
            try await client.usbDeviceID(for: FakeUSBMuxd.udid, timeout: .milliseconds(500))
        }
        #expect(await client.knownUSBDevices.isEmpty)
        await client.stop()
    }

    @Test func droppedListenSocketEndsTheUpdates() async throws {
        let muxd = try FakeUSBMuxd()
        defer { muxd.stop() }
        let client = USBMuxClient(socketPath: muxd.path)
        var updates = await client.usbDeviceUpdates().makeAsyncIterator()
        #expect(try await Self.next(&updates, matching: { $0 == [Self.usb] }))
        muxd.dropListeners()
        while await updates.next() != nil {}
        #expect(await client.knownUSBDevices.isEmpty)
    }

    @Test func missingDaemonIsUnavailable() async {
        let client = USBMuxClient(socketPath: FileManager.default.temporaryDirectory.path(percentEncoded: false) + "tnx-none.sock")
        do {
            _ = try await client.listDevices()
            Issue.record("expected a failure")
        } catch let error as USBMuxError {
            guard case .unavailable = error else {
                Issue.record("expected unavailable, got \(error)")
                return
            }
        } catch {
            Issue.record("unexpected \(error)")
        }
    }

    /// The first list matching `condition`, within 3 s.
    private static func next(_ updates: inout AsyncStream<[USBMuxDevice]>.Iterator,
                             matching condition: @Sendable ([USBMuxDevice]) -> Bool) async throws -> Bool {
        let deadline = ContinuousClock.now + .seconds(3)
        while ContinuousClock.now < deadline {
            guard let list = await updates.next() else { return false }
            if condition(list) { return true }
        }
        return false
    }
}
#endif
