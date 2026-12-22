import Foundation

/// The Mac's GPU wired-memory limit (`iogpu.wired_limit_mb`). The assistant only reads it: the user runs the
/// `sudo` command it shows, and a banner keeps the value read before until the reading returns to it.
public enum WiredLimit {
    public static let sysctlName = "iogpu.wired_limit_mb"
    /// The value the reference classification run (G1) used for its 32B model on a 32 GB Mac.
    public static let suggestedMegabytes = 27648

    /// Reads `sysctl <name>` or `sysctl -n <name>` output. `nil` for another oid, a negative value, or anything else.
    public static func parse(_ output: String) -> Int? {
        let lines = output.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard lines.count == 1 else { return nil }
        var value = Substring(lines[0])
        if let colon = value.firstIndex(of: ":") {
            guard value[..<colon] == sysctlName else { return nil }
            value = value[value.index(after: colon)...].drop { $0 == " " }
        }
        guard !value.isEmpty, value.allSatisfy(\.isASCII), value.allSatisfy(\.isNumber) else { return nil }
        return Int(value)
    }

    /// The exact line the user types in Terminal.
    public static func setCommand(megabytes: Int) -> String {
        "sudo sysctl \(sysctlName)=\(megabytes)"
    }

    /// A target typed by the user: digits only, from 1 MB up to the Mac's memory.
    public static func target(_ text: String, physicalMemoryMB: Int) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.allSatisfy({ $0.isASCII && $0.isNumber }),
              let value = Int(trimmed), (1...physicalMemoryMB).contains(value) else { return nil }
        return value
    }

    #if os(macOS)
    /// Runs `/usr/sbin/sysctl -n iogpu.wired_limit_mb`, no shell and no root. `nil` when it fails or prints
    /// something else.
    public static func read() -> Int? {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/sbin/sysctl")
        process.arguments = ["-n", sysctlName]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return parse(String(decoding: data, as: UTF8.self))
    }

    /// `kern.bootsessionuuid`: a new value on every boot. `nil` when it cannot be read.
    public static func bootSession() -> String? {
        let name = "kern.bootsessionuuid"
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        let text = String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
        return text.isEmpty ? nil : text
    }
    #endif
}

/// One change of the wired limit the assistant asked for, saved so the restore banner survives a relaunch.
public struct WiredLimitChange: Codable, Sendable, Equatable {
    public enum Stage: String, Codable, Sendable {
        /// The command is shown; the reading still equals `before`.
        case awaitingChange
        /// The reading moved away from `before`: restoring is pending.
        case changed
    }

    /// What the reading moved to on one poll.
    public enum Event: Sendable, Equatable {
        case none
        case changed(Int)
        /// Back to `before` after a change: nothing left to restore.
        case restored
        /// The Mac booted again since the change was prepared: the limit is back to its boot value, whatever
        /// `before` was, so there is nothing left to set or restore.
        case rebooted
    }

    /// The value read before the change. Never replaced while this change is saved.
    public let before: Int
    public let target: Int
    public private(set) var phase: Stage
    /// `WiredLimit.bootSession()` when the change was prepared; `nil` in records saved before it was kept, or when
    /// it could not be read, and then a reboot cannot be told apart.
    public let bootSession: String?

    /// `nil` when the target equals the current value: there is nothing to change or restore.
    public init?(before: Int, target: Int, bootSession: String?) {
        guard before != target else { return nil }
        self.before = before
        self.target = target
        self.bootSession = bootSession
        phase = .awaitingChange
    }

    public var setCommand: String { WiredLimit.setCommand(megabytes: target) }
    public var restoreCommand: String { WiredLimit.setCommand(megabytes: before) }
    public var needsRestore: Bool { phase == .changed }

    /// Any value other than `before` counts as changed, so a value the user typed differently still asks for a
    /// restore. Another boot session ends the change in either phase. An unreadable value or session changes nothing.
    public mutating func observe(_ current: Int?, bootSession now: String?) -> Event {
        if let bootSession, let now, now != bootSession { return .rebooted }
        guard let current else { return .none }
        switch phase {
        case .awaitingChange:
            guard current != before else { return .none }
            phase = .changed
            return .changed(current)
        case .changed:
            return current == before ? .restored : .none
        }
    }
}
