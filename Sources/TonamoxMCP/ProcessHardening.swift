import Darwin
import Foundation

/// Process-wide limits applied before any tool runs.
public enum ProcessHardening {
    /// Makes reads of iCloud or File Provider placeholders fail instead of downloading them. The sandbox also
    /// refuses `SF_DATALESS` files; this covers what it cannot see (package contents read by the OS frameworks).
    @discardableResult
    public static func refuseDatalessMaterialization() -> Bool {
        setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS,
                       IOPOL_MATERIALIZE_DATALESS_FILES_OFF) == 0
    }

    public static var materializesDatalessFiles: Bool {
        getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS)
            != IOPOL_MATERIALIZE_DATALESS_FILES_OFF
    }

    /// Where the process may read and write once the seatbelt is on.
    public struct SeatbeltPaths: Sendable, Equatable {
        public var root: String
        public var home: String
        public var executableDirectory: String
        /// Per-user `DARWIN_USER_CACHE_DIR` and `DARWIN_USER_TEMP_DIR`: Vision and Metal keep compiled caches there.
        public var userDirectories: [String]

        public static func current(root: String) -> SeatbeltPaths {
            let executable = Bundle.main.executableURL?.deletingLastPathComponent().path(percentEncoded: false)
            return SeatbeltPaths(root: root, home: canonical(NSHomeDirectory()),
                                 executableDirectory: executable.map(canonical) ?? "/nonexistent",
                                 userDirectories: [_CS_DARWIN_USER_CACHE_DIR, _CS_DARWIN_USER_TEMP_DIR]
                                     .compactMap(userDirectory))
        }

        private static func userDirectory(_ name: Int32) -> String? {
            var buffer = [UInt8](repeating: 0, count: Int(PATH_MAX))
            let length = buffer.withUnsafeMutableBufferPointer { raw in
                raw.withMemoryRebound(to: CChar.self) { confstr(name, $0.baseAddress, $0.count) }
            }
            guard length > 1, length <= buffer.count else { return nil }
            guard let text = String(validating: buffer.prefix(length - 1), as: UTF8.self) else { return nil }
            return canonical(text)
        }

        /// Seatbelt matches resolved paths: `/var/folders/…` must become `/private/var/folders/…`.
        static func canonical(_ path: String) -> String {
            // realpath, not resolvingSymlinksInPath: Foundation strips the `/private` prefix again.
            guard let real = realpath(path, nil) else { return path }
            defer { free(real) }
            return String(decoding: UnsafeRawBufferPointer(start: real, count: strlen(real)), as: UTF8.self)
        }
    }

    /// Seatbelt profile: no network, no writes outside the per-user caches, and file contents readable only in
    /// the root, the system, the executable's folder and those caches. Vision fails without `~/Library/Caches`
    /// reads.
    static func seatbeltProfile(_ paths: SeatbeltPaths) -> String {
        let caches = [paths.home + "/Library/Caches"] + paths.userDirectories
        let systemReads = ["/System", "/usr", "/bin", "/Library/Apple", "/Library/Preferences", "/private/var/db",
                           "/private/var/run", "/private/preboot", "/private/etc", "/private/var/MobileAsset", "/dev"]
        let readable = systemReads + caches + [paths.executableDirectory, paths.root]
        return """
        (version 1)
        (allow default)
        (deny network*)
        (deny file-write*)
        (allow file-write* (literal "/dev/null") \(caches.map(subpath).joined(separator: " ")))
        (deny file-read-data)
        (allow file-read-data (literal "/") \(readable.map(subpath).joined(separator: " ")))
        """
    }

    private static func subpath(_ path: String) -> String {
        "(subpath \(sbplString(path)))"
    }

    /// SBPL string literal: backslash and double quote escaped, control characters dropped.
    static func sbplString(_ text: String) -> String {
        var escaped = "\""
        for scalar in text.unicodeScalars where scalar.value >= 0x20 && scalar.value != 0x7F {
            escaped += sbplCharacter(scalar)
        }
        return escaped + "\""
    }

    private static func sbplCharacter(_ scalar: Unicode.Scalar) -> String {
        scalar == "\\" || scalar == "\"" ? "\\" + String(scalar) : String(scalar)
    }

    public enum SeatbeltFailure: Error, Equatable, CustomStringConvertible {
        case unavailable
        case rejected(String)

        public var description: String {
            switch self {
            case .unavailable: "sandbox_init is not available"
            case .rejected(let reason): "sandbox_init refused the profile: \(reason)"
            }
        }
    }

    private typealias SandboxInit = @convention(c) (
        UnsafePointer<CChar>, UInt64, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32
    private typealias SandboxFreeError = @convention(c) (UnsafeMutablePointer<CChar>?) -> Void

    /// Applies ``seatbeltProfile(_:)`` to this process for good. `sandbox_init` is deprecated and not imported
    /// into Swift, so it is looked up at run time.
    public static func applySeatbelt(_ paths: SeatbeltPaths) throws(SeatbeltFailure) {
        let anyImage = UnsafeMutableRawPointer(bitPattern: -2)
        guard let initSymbol = dlsym(anyImage, "sandbox_init") else { throw .unavailable }
        let sandboxInit = unsafeBitCast(initSymbol, to: SandboxInit.self)
        var errorText: UnsafeMutablePointer<CChar>?
        let status = sandboxInit(seatbeltProfile(paths), 0, &errorText)
        guard status != 0 else { return }
        let reason = errorText.map { String(cString: $0) } ?? "status \(status)"
        if let freeSymbol = dlsym(anyImage, "sandbox_free_error") {
            unsafeBitCast(freeSymbol, to: SandboxFreeError.self)(errorText)
        }
        throw .rejected(reason)
    }
}
