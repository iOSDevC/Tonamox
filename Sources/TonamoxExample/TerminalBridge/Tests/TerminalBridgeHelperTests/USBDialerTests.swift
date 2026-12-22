#if os(macOS)
import Foundation
import Testing
import TerminalBridgeHelper
import TerminalBridgeKit
import TerminalBridgeUSB
import USBMuxTestSupport

@Suite(.serialized) struct USBDialerTests {
    @Test func usbDialerTunnelsBridgeFrames() async throws {
        let muxd = try FakeUSBMuxd()
        defer { muxd.stop() }
        let client = USBMuxClient(socketPath: muxd.path)
        let dialer = USBDialer(udid: FakeUSBMuxd.udid, port: FakeUSBMuxd.openPort, client: client)
        let channel = try await dialer.dial()
        defer { channel.close() }
        let payload = Data(#"{"type":"ping","n":1}"#.utf8)
        try await channel.sendFrame(payload)
        #expect(try await channel.receiveFrame() == payload)
        #expect(muxd.receivedConnectPorts == [52666])
        #expect(dialer.deviceLabel == FakeUSBMuxd.udid)
        await dialer.stop()
    }
}
#endif
