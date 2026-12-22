import Foundation
#if canImport(Metal)
import Metal
#endif

/// What identifies the device and OS a run used, for evaluation records: model identifiers, never the device name
/// (``HardwareProfile/deviceName`` usually holds the owner's name). Fixed for the life of the process.
public struct DeviceIdentity: Sendable, Hashable {
    /// `iOS`, `macOS` or `visionOS`.
    public let osName: String
    /// major.minor.patch; never the localized version string.
    public let osVersion: String
    /// The OS build ("23A345"); on the simulator the simulated runtime's, not the host Mac's.
    public let osBuild: String?
    /// "iPhone18,2", "Mac14,6"; on the simulator the simulated device's.
    public let modelIdentifier: String?
    /// The CPU brand string on macOS ("Apple M1 Pro"); nil on iOS.
    public let chip: String?
    public let physicalMemoryBytes: Int
    /// Metal `recommendedMaxWorkingSetSize`; nil without a Metal device.
    public let gpuWorkingSetBytes: Int?

    public init(osName: String, osVersion: String, osBuild: String?, modelIdentifier: String?, chip: String?,
                physicalMemoryBytes: Int, gpuWorkingSetBytes: Int?) {
        self.osName = osName
        self.osVersion = osVersion
        self.osBuild = osBuild
        self.modelIdentifier = modelIdentifier
        self.chip = chip
        self.physicalMemoryBytes = physicalMemoryBytes
        self.gpuWorkingSetBytes = gpuWorkingSetBytes
    }

    /// Read once: creating the Metal device and the sysctl reads cost more than a view body should pay.
    public static let current: DeviceIdentity = {
        let environment = ProcessInfo.processInfo.environment
        return DeviceIdentity(
            osName: currentOSName,
            osVersion: versionText(ProcessInfo.processInfo.operatingSystemVersion),
            osBuild: osBuild(simulatorBuild: environment["SIMULATOR_RUNTIME_BUILD_VERSION"],
                             kernelBuild: sysctlString("kern.osversion")),
            modelIdentifier: modelIdentifier(simulatorModel: environment["SIMULATOR_MODEL_IDENTIFIER"],
                                             machine: sysctlString("hw.machine"),
                                             hardwareModel: sysctlString("hw.model"), isMac: isMac),
            chip: isMac ? sysctlString("machdep.cpu.brand_string").flatMap(identifier) : nil,
            physicalMemoryBytes: Int(clamping: ProcessInfo.processInfo.physicalMemory),
            gpuWorkingSetBytes: metalWorkingSetBytes())
    }()

    // MARK: Formatting

    /// The simulator's own device wins (`hw.machine` there is the host's architecture); a Mac reports `hw.model`
    /// (`hw.machine` is "arm64"); a device reports `hw.machine`. Anything that is not identifier-shaped is dropped.
    public static func modelIdentifier(simulatorModel: String?, machine: String?, hardwareModel: String?,
                                       isMac: Bool) -> String? {
        if let simulator = simulatorModel.flatMap(identifier) { return simulator }
        return (isMac ? hardwareModel : machine).flatMap(identifier)
    }

    /// The simulator's runtime build; `kern.osversion` there is the host Mac's.
    public static func osBuild(simulatorBuild: String?, kernelBuild: String?) -> String? {
        simulatorBuild.flatMap(identifier) ?? kernelBuild.flatMap(identifier)
    }

    public static func versionText(_ version: OperatingSystemVersion) -> String {
        "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }

    /// Letters, digits, `,` `.` `_` `-` and inner spaces only (a CPU brand has spaces); trimmed, nil when empty, so a
    /// path or an unexpected value is dropped rather than stored.
    static func identifier(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 64,
              trimmed.unicodeScalars.allSatisfy({ allowedScalars.contains($0) }) else { return nil }
        return trimmed
    }

    private static let allowedScalars: CharacterSet = {
        var set = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        set.insert(charactersIn: ",._- ")
        return set
    }()

    // MARK: Reads

    private static var currentOSName: String {
        #if os(visionOS)
        "visionOS"
        #elseif os(iOS)
        "iOS"
        #elseif os(macOS)
        "macOS"
        #else
        "unknown"
        #endif
    }

    private static var isMac: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }

    private static func metalWorkingSetBytes() -> Int? {
        #if canImport(Metal)
        guard let size = MTLCreateSystemDefaultDevice()?.recommendedMaxWorkingSetSize, size > 0 else { return nil }
        return Int(clamping: size)
        #else
        return nil
        #endif
    }

    static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        if let nul = buffer.firstIndex(of: 0) { buffer.removeSubrange(nul...) }
        return String(decoding: buffer, as: UTF8.self)
    }
}
