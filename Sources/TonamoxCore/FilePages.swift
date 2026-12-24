import Darwin
import Foundation

/// The pages of a file that the system keeps in memory. The file is only opened for reading.
public enum FilePages {
    /// Mapped at a time, so a file of any size takes little address space.
    private static let windowBytes = 1 << 30

    /// How much of `file` is in memory now; `nil` when the system does not say.
    public static func residentBytes(of file: URL) -> Int? {
        visit(file, residentBytes(from:count:))
    }

    /// Asks the system to let go of the file's pages; pages locked in memory stay. False when a call failed. True is
    /// not proof: read ``residentBytes(of:)`` afterwards.
    @discardableResult
    public static func drop(_ file: URL) -> Bool {
        // MADV_DONTNEED returns success and drops nothing.
        visit(file) { msync($0, $1, MS_INVALIDATE) == 0 ? 0 : nil } != nil
    }

    static func residentBytes(from start: UnsafeMutableRawPointer, count: Int) -> Int? {
        let page = Int(getpagesize())
        var states = [CChar](repeating: 0, count: (count + page - 1) / page)
        guard mincore(start, count, &states) == 0 else { return nil }
        return min(count, states.lazy.filter { Int32($0) & MINCORE_INCORE != 0 }.count * page)
    }

    /// The sum of `body` over the whole file, one mapped window at a time; `nil` as soon as something fails.
    private static func visit(_ file: URL, _ body: (UnsafeMutableRawPointer, Int) -> Int?) -> Int? {
        let descriptor = open(file.path(percentEncoded: false), O_RDONLY)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        guard let size = size(of: descriptor) else { return nil }
        var total = 0
        for offset in stride(from: 0, to: size, by: windowBytes) {
            let count = min(windowBytes, size - offset)
            guard let start = map(descriptor, offset: offset, count: count) else { return nil }
            defer { munmap(start, count) }
            guard let part = body(start, count) else { return nil }
            total += part
        }
        return total
    }

    static func size(of descriptor: Int32) -> Int? {
        var info = stat()
        return fstat(descriptor, &info) == 0 ? Int(info.st_size) : nil
    }

    static func map(_ descriptor: Int32, offset: Int = 0, count: Int) -> UnsafeMutableRawPointer? {
        let start = mmap(nil, count, PROT_READ, MAP_SHARED, descriptor, off_t(offset))
        return start == MAP_FAILED ? nil : start
    }
}
