import XCTest
@testable import TonamoxCore

/// The device is recorded by model identifier and OS build, never by its name.
final class DeviceIdentityTests: XCTestCase {
    func testSimulatorReportsTheSimulatedDeviceNotTheHostArchitecture() {
        XCTAssertEqual(DeviceIdentity.modelIdentifier(simulatorModel: "iPhone18,1", machine: "arm64",
                                                      hardwareModel: "Mac14,6", isMac: false), "iPhone18,1")
    }

    func testDeviceReportsHardwareMachine() {
        XCTAssertEqual(DeviceIdentity.modelIdentifier(simulatorModel: nil, machine: "iPhone18,2",
                                                      hardwareModel: "D94AP", isMac: false), "iPhone18,2")
    }

    func testMacReportsHardwareModelNotTheArchitecture() {
        XCTAssertEqual(DeviceIdentity.modelIdentifier(simulatorModel: nil, machine: "arm64",
                                                      hardwareModel: "MacBookPro18,3", isMac: true), "MacBookPro18,3")
    }

    func testValuesThatAreNotIdentifiersAreDropped() {
        XCTAssertNil(DeviceIdentity.modelIdentifier(simulatorModel: nil, machine: "Alex’s iPhone",
                                                    hardwareModel: nil, isMac: false))
        XCTAssertNil(DeviceIdentity.modelIdentifier(simulatorModel: "/var/mobile/x", machine: nil, hardwareModel: nil,
                                                    isMac: false))
        XCTAssertNil(DeviceIdentity.modelIdentifier(simulatorModel: "  ", machine: nil, hardwareModel: nil,
                                                    isMac: false))
    }

    func testSimulatorBuildWinsOverTheHostKernelBuild() {
        XCTAssertEqual(DeviceIdentity.osBuild(simulatorBuild: "24A5300a", kernelBuild: "25A100"), "24A5300a")
        XCTAssertEqual(DeviceIdentity.osBuild(simulatorBuild: nil, kernelBuild: "25A100"), "25A100")
    }

    func testVersionTextIsNumericAndLanguageIndependent() {
        let version = OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 0)
        XCTAssertEqual(DeviceIdentity.versionText(version), "27.2.0")
    }

    func testCurrentNeverHoldsTheDeviceName() {
        let name = HardwareProfile.current().deviceName
        let current = DeviceIdentity.current
        let values = [current.osName, current.osVersion, current.osBuild, current.modelIdentifier, current.chip]
            .compactMap { $0 }
        XCTAssertFalse(values.isEmpty)
        XCTAssertNotNil(current.modelIdentifier)
        XCTAssertTrue(current.physicalMemoryBytes > 0)
        XCTAssertFalse(values.contains { !name.isEmpty && $0.localizedCaseInsensitiveContains(name) }, "\(values)")
    }
}
