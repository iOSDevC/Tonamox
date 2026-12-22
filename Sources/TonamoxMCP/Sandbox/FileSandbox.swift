import Darwin
import Foundation

/// Why `--root` was refused at startup.
public enum RootRefusal: Error, Equatable, Sendable, CustomStringConvertible {
    case cannotOpen
    case protectedLocation
    case notLocalVolume

    public var description: String {
        switch self {
        case .cannotOpen: "the root is not an existing directory"
        case .protectedLocation: "the root is a protected location (/, a system folder, the home folder or one of "
            + "its ancestors, ~/Library or a hidden folder under home); pass a project folder"
        case .notLocalVolume: "the root is not on a local volume"
        }
    }
}

/// Why one path in a tool call was refused. Messages are fixed and never repeat the path.
public enum PathRefusal: Error, Equatable, Sendable {
    case invalidPath
    case outsideRoot
    case hiddenOrSecret
    case symlink
    case notFound
    case notRegularFile
    case tooLarge
    case hardLink
    case otherDevice
    case dataless
    case unreadable

    public var message: String {
        switch self {
        case .invalidPath: "invalid path (empty, NUL, '..' or '~')"
        case .outsideRoot: "outside the root"
        case .hiddenOrSecret: "hidden or secret-looking name"
        case .symlink: "symbolic link"
        case .notFound: "not found"
        case .notRegularFile: "not a regular file"
        case .tooLarge: "over the size cap"
        case .hardLink: "hard-linked file"
        case .otherDevice: "on another volume"
        case .dataless: "cloud placeholder (not downloaded)"
        case .unreadable: "unreadable"
        }
    }
}

/// What a path names once resolved inside the root.
public enum SandboxTarget: Equatable, Sendable {
    case file(SandboxPath)
    case directory(SandboxPath)
}

/// A root-relative path, already split and checked for `..`, NUL and hidden components.
public struct SandboxPath: Hashable, Sendable {
    public let components: [String]
    public var display: String { components.isEmpty ? "." : components.joined(separator: "/") }
}

/// A file or directory entry left out of a walk or a batch, and why.
public struct SkippedEntry: Equatable, Sendable {
    public let path: SandboxPath
    public let reason: String
}

/// One directory walk: regular files in name order plus what was left out and why.
public struct SandboxListing: Equatable, Sendable {
    public var files: [SandboxPath] = []
    public var skipped: [SkippedEntry] = []
    /// Hidden and secret-looking entries are counted, never named.
    public var hiddenCount = 0
    /// Directories met, recursed into or not; they count toward the entry cap like files.
    public var directoryCount = 0
    /// The walk stopped at the entry cap.
    public var truncated = false

    var entriesSeen: Int { files.count + skipped.count + hiddenCount + directoryCount }
}

/// Every file the tools read goes through here: resolution starts at a directory fd opened once, walks one
/// component at a time with `O_NOFOLLOW`, and reads only from the verified fd. Adapters get `Data`, never a path.
public final class FileSandbox: Sendable {
    /// Canonical root from `F_GETPATH`, the form every prefix check uses.
    public let rootPath: String
    private let typedRootPath: String
    private let rootFD: Int32
    private let rootDevice: dev_t

    static let maxComponents = 32
    public static let maxWalkEntries = 10_000

    /// Opens and vets `root`. `homeDirectory` is injectable so tests can stand in a home folder.
    public init(root: String, homeDirectory: String = NSHomeDirectory()) throws(RootRefusal) {
        guard !root.isEmpty, !root.contains("\0") else { throw .cannotOpen }
        let fd = open(root, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else { throw .cannotOpen }
        guard let canonical = Self.canonicalPath(of: fd) else {
            close(fd)
            throw .cannotOpen
        }
        let home = Self.realPath(homeDirectory) ?? homeDirectory
        if Self.isProtected(canonical, home: home) {
            close(fd)
            throw .protectedLocation
        }
        var volume = statfs()
        var info = stat()
        guard fstatfs(fd, &volume) == 0, fstat(fd, &info) == 0 else {
            close(fd)
            throw .cannotOpen
        }
        if volume.f_flags & UInt32(MNT_LOCAL) == 0 {
            close(fd)
            throw .notLocalVolume
        }
        rootFD = fd
        rootPath = canonical
        rootDevice = info.st_dev
        typedRootPath = root.count > 1 && root.hasSuffix("/") ? String(root.dropLast()) : root
    }

    deinit {
        close(rootFD)
    }

    // MARK: - Path checks (no file system access)

    /// Splits `path` (root-relative, or absolute under the root as typed or canonical) into checked components.
    public func sandboxPath(_ path: String) throws(PathRefusal) -> SandboxPath {
        guard !path.isEmpty, !path.contains("\0"), !path.hasPrefix("~") else { throw .invalidPath }
        let relative: Substring
        if path.hasPrefix("/") {
            guard let stripped = Self.strip(prefix: rootPath, from: path)
                    ?? Self.strip(prefix: typedRootPath, from: path) else { throw .outsideRoot }
            relative = stripped
        } else {
            relative = Substring(path)
        }
        let parts = relative.split(separator: "/").filter { $0 != "." }
        guard parts.count <= Self.maxComponents else { throw .invalidPath }
        if parts.contains("..") { throw .invalidPath }
        if parts.contains(where: { $0.utf8.count > Int(NAME_MAX) }) { throw .invalidPath }
        if parts.contains(where: { Self.isHiddenOrSecret($0) }) { throw .hiddenOrSecret }
        return SandboxPath(components: parts.map(String.init))
    }

    /// Key and keystore extensions: Apple `.p8` signing and APNs keys, PKCS#12, Java and PuTTY key stores,
    /// provisioning profiles.
    static let secretExtensions = [".pem", ".key", ".p12", ".p8", ".pfx", ".jks", ".keystore", ".ppk",
                                   ".mobileprovision"]

    /// Dot entries, `id_*` and names ending in ``secretExtensions``.
    static func isHiddenOrSecret<Name: StringProtocol>(_ name: Name) -> Bool {
        let lower = name.lowercased()
        return lower.hasPrefix(".") || lower.hasPrefix("id_") || secretExtensions.contains { lower.hasSuffix($0) }
    }

    // MARK: - Resolution

    /// Whether `path` is a file or a directory, after every check that applies to it.
    public func resolve(_ path: String) throws(PathRefusal) -> SandboxTarget {
        let checked = try sandboxPath(path)
        let fd = try openVerified(checked, allowDirectory: true)
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw .unreadable }
        return (info.st_mode & S_IFMT) == S_IFDIR ? .directory(checked) : .file(checked)
    }

    /// The whole file, refused when it is over `cap` bytes (checked by `fstat` and again by reading cap + 1).
    public func read(_ path: SandboxPath, cap: Int) throws(PathRefusal) -> Data {
        let fd = try openVerified(path, allowDirectory: false)
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw .unreadable }
        guard info.st_size <= off_t(cap) else { throw .tooLarge }
        let bytes = try Self.readBounded(fd, limit: cap + 1, expected: Int(info.st_size))
        guard bytes.count <= cap else { throw .tooLarge }
        return bytes
    }

    /// The first `limit` bytes and the file's size, for formats whose header is all a tool needs.
    public func readPrefix(_ path: SandboxPath, limit: Int) throws(PathRefusal) -> (bytes: Data, size: Int64) {
        let fd = try openVerified(path, allowDirectory: false)
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw .unreadable }
        let bytes = try Self.readBounded(fd, limit: limit, expected: min(Int(info.st_size), limit))
        return (bytes, Int64(info.st_size))
    }

    /// Regular files under `directory` in name order, `maxDepth` levels deep when `recursive`.
    public func list(_ directory: SandboxPath, recursive: Bool, maxDepth: Int = 4,
                     maxEntries: Int = maxWalkEntries) throws(PathRefusal) -> SandboxListing {
        let fd = try openVerified(directory, allowDirectory: true)
        var listing = SandboxListing()
        let bounds = WalkBounds(maxDepth: recursive ? maxDepth : 1, maxEntries: maxEntries)
        walk(fd, at: directory, depth: 1, bounds: bounds, into: &listing)
        return listing
    }

    // MARK: - Internals

    /// Opens `path` from the root fd one component at a time. The returned fd is a verified regular file, or a
    /// directory when `allowDirectory`; the caller closes it.
    private func openVerified(_ path: SandboxPath, allowDirectory: Bool) throws(PathRefusal) -> Int32 {
        var current = rootFD
        for (index, name) in path.components.enumerated() {
            let isLast = index == path.components.count - 1
            let next = Self.openComponent(name, in: current, directoryOnly: !isLast)
            let failure = next >= 0 ? 0 : Self.openError(errno, name: name, in: current)
            if current != rootFD { close(current) }
            guard next >= 0 else { throw Self.refusal(forOpenError: failure) }
            current = next
        }
        if current == rootFD {
            guard allowDirectory else { throw .notRegularFile }
            // A new open file description, not dup: a dup shares the directory read offset with the root fd.
            let fresh = openat(rootFD, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
            guard fresh >= 0 else { throw .unreadable }
            return fresh
        }
        do throws(PathRefusal) {
            try verify(current, allowDirectory: allowDirectory)
        } catch {
            close(current)
            throw error
        }
        return current
    }

    private func verify(_ fd: Int32, allowDirectory: Bool) throws(PathRefusal) {
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw .unreadable }
        guard info.st_dev == rootDevice else { throw .otherDevice }
        guard info.st_flags & UInt32(SF_DATALESS) == 0 else { throw .dataless }
        switch info.st_mode & S_IFMT {
        case S_IFREG:
            guard info.st_nlink == 1 else { throw .hardLink }
        case S_IFDIR where allowDirectory:
            break
        default:
            throw .notRegularFile
        }
        // Second layer: the kernel's own idea of where the fd lives must still be under the root.
        guard let location = Self.canonicalPath(of: fd), location.hasPrefix(rootPath == "/" ? "/" : rootPath + "/")
        else { throw .outsideRoot }
    }

    private static func openComponent(_ name: String, in directory: Int32, directoryOnly: Bool) -> Int32 {
        // O_NONBLOCK: opening a FIFO must not wait for a writer; fstat refuses it right after.
        var flags = O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC
        if directoryOnly { flags |= O_DIRECTORY }
        return openat(directory, name, flags)
    }

    /// `O_DIRECTORY | O_NOFOLLOW` on a symlink fails with `ENOTDIR`; report it as the symlink it is.
    private static func openError(_ code: Int32, name: String, in directory: Int32) -> Int32 {
        guard code == ENOTDIR else { return code }
        var info = stat()
        guard fstatat(directory, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { return code }
        return (info.st_mode & S_IFMT) == S_IFLNK ? ELOOP : code
    }

    private static func refusal(forOpenError code: Int32) -> PathRefusal {
        switch code {
        case ELOOP: .symlink
        case ENOENT: .notFound
        case ENOTDIR: .notRegularFile
        default: .unreadable
        }
    }

    private struct WalkBounds {
        let maxDepth: Int
        let maxEntries: Int
    }

    private func walk(_ directoryFD: Int32, at path: SandboxPath, depth: Int, bounds: WalkBounds,
                      into listing: inout SandboxListing) {
        // Reads no more names than the cap can still take, so a wide tree costs at most the cap in total.
        let budget = max(0, bounds.maxEntries - listing.entriesSeen) + 1
        guard let names = Self.entryNames(ofDirectory: directoryFD, limit: budget) else {
            close(directoryFD)
            return
        }
        for name in names {
            guard !listing.truncated else { break }
            visit(name, in: directoryFD, at: path, depth: depth, bounds: bounds, into: &listing)
        }
        close(directoryFD)
    }

    private func visit(_ name: String, in directoryFD: Int32, at parent: SandboxPath, depth: Int, bounds: WalkBounds,
                       into listing: inout SandboxListing) {
        if listing.entriesSeen >= bounds.maxEntries {
            listing.truncated = true
            return
        }
        if Self.isHiddenOrSecret(name) {
            listing.hiddenCount += 1
            return
        }
        let child = SandboxPath(components: parent.components + [name])
        var info = stat()
        guard fstatat(directoryFD, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
            listing.skipped.append(SkippedEntry(path: child, reason: PathRefusal.unreadable.message))
            return
        }
        switch info.st_mode & S_IFMT {
        case S_IFREG:
            listing.files.append(child)
        case S_IFLNK:
            listing.skipped.append(SkippedEntry(path: child, reason: PathRefusal.symlink.message))
        case S_IFDIR:
            listing.directoryCount += 1
            guard depth < bounds.maxDepth else { return }
            guard info.st_dev == rootDevice else {
                listing.skipped.append(SkippedEntry(path: child, reason: PathRefusal.otherDevice.message))
                return
            }
            let fd = Self.openComponent(name, in: directoryFD, directoryOnly: true)
            guard fd >= 0 else {
                listing.skipped.append(SkippedEntry(path: child, reason: Self.refusal(forOpenError: errno).message))
                return
            }
            walk(fd, at: child, depth: depth + 1, bounds: bounds, into: &listing)
        default:
            listing.skipped.append(SkippedEntry(path: child, reason: PathRefusal.notRegularFile.message))
        }
    }

    /// Entry names, sorted, without `.` and `..`. Reads through a fresh descriptor so `closedir` leaves `fd` open
    /// and no read offset is shared.
    private static func entryNames(ofDirectory fd: Int32, limit: Int) -> [String]? {
        let copy = openat(fd, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard copy >= 0 else { return nil }
        guard let stream = fdopendir(copy) else {
            close(copy)
            return nil
        }
        defer { closedir(stream) }
        var names: [String] = []
        while let entry = readdir(stream) {
            guard let name = entryName(entry), name != ".", name != ".." else { continue }
            names.append(name)
            if names.count >= limit { break }
        }
        return names.sorted()
    }

    private static func entryName(_ entry: UnsafeMutablePointer<dirent>) -> String? {
        withUnsafeBytes(of: entry.pointee.d_name) { raw in
            let length = min(Int(entry.pointee.d_namlen), raw.count)
            return String(validating: raw.prefix(length), as: UTF8.self)
        }
    }

    private static func readBounded(_ fd: Int32, limit: Int, expected: Int) throws(PathRefusal) -> Data {
        var bytes = Data(capacity: max(0, min(limit, expected + 1)))
        var chunk = [UInt8](repeating: 0, count: 1 << 16)
        while bytes.count < limit {
            let wanted = min(chunk.count, limit - bytes.count)
            let count = chunk.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, wanted) }
            if count < 0, errno == EINTR { continue }
            guard count >= 0 else { throw .unreadable }
            if count == 0 { break }
            bytes.append(contentsOf: chunk.prefix(count))
        }
        return bytes
    }

    static func canonicalPath(of fd: Int32) -> String? {
        var buffer = [UInt8](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(fd, F_GETPATH, &buffer) == 0 else { return nil }
        return String(validating: buffer.prefix { $0 != 0 }, as: UTF8.self)
    }

    private static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(validating: UnsafeBufferPointer(start: resolved, count: strlen(resolved))
            .map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private static func strip(prefix: String, from path: String) -> Substring? {
        if path == prefix { return "" }
        let withSlash = prefix == "/" ? "/" : prefix + "/"
        guard path.hasPrefix(withSlash) else { return nil }
        return path.dropFirst(withSlash.count)
    }

    /// `/`, system folders, the home folder and its ancestors, `~/Library`, and anything under a hidden folder in
    /// home. `/private` and `/private/var` are refused as a whole but not their temporary subfolders.
    static func isProtected(_ canonical: String, home: String) -> Bool {
        let exact: Set<String> = ["/", "/private", "/private/var", "/var", "/Users", "/Volumes", "/Library",
                                  "/Applications", "/System", "/usr", "/bin", "/sbin", "/opt", "/cores"]
        if exact.contains(canonical) { return true }
        let below = ["/etc", "/private/etc", "/dev", "/System", "/usr", "/bin", "/sbin"]
        if below.contains(where: { canonical.hasPrefix($0 + "/") || canonical == $0 }) { return true }
        if canonical == home || home.hasPrefix(canonical + "/") { return true }
        guard canonical.hasPrefix(home + "/") else { return false }
        let inside = canonical.dropFirst(home.count + 1).split(separator: "/")
        return inside.first == "Library" || inside.contains { $0.hasPrefix(".") }
    }
}
