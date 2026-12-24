import Darwin
import Foundation
import Synchronization

public enum StorageReadMethod: String, Sendable, Codable {
    /// Touches the mapped pages, as llama.cpp does with experts in storage.
    case fault
    /// Asks for each piece ahead and then touches its pages.
    case readAhead
    /// Straight from storage, past the page cache. A page already in memory is still copied from there.
    case uncached
}

/// Times reads of pieces of a file. The file is only opened for reading.
public enum StorageReader {
    public struct Pass: Sendable {
        public let bytes: Int
        public let seconds: Double
        /// Of the whole process during the pass.
        public let cpuSeconds: Double?
        /// ``ProcessUsage/mappedPageIns`` during the pass; `nil` when the system had counted none.
        public let pageInsCounted: Int?
        /// How much of these pieces was already in memory just before reading; `nil` when the system does not say.
        public let residentBytesBefore: Int?
        public let failedPieces: Int
        /// Sum of the first byte of every page read, the same for every method. Without it the optimizer would remove
        /// the reads.
        public let checksum: Int
    }

    /// Reads each piece once, `threads` at a time. `nil` when the file cannot be opened or mapped, a piece is not
    /// inside it or not aligned to a page, or the task was cancelled.
    public static func read(_ file: URL, offsets: [Int], pieceBytes: Int, method: StorageReadMethod,
                            threads: Int) async -> Pass? {
        let stop = StopFlag()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                // Its own thread: it blocks until the readers end.
                startThread {
                    done.resume(returning: run(file, offsets: offsets, pieceBytes: pieceBytes, method: method,
                                               threads: threads, stop: stop))
                }
            }
        } onCancel: {
            stop.set()
        }
    }

    private final class StopFlag: Sendable {
        private let raised = Atomic(false)
        var isSet: Bool { raised.load(ordering: .relaxed) }
        func set() { raised.store(true, ordering: .relaxed) }
    }

    private struct Tally: Sendable {
        var failedPieces = 0
        var checksum = 0
    }

    private static func run(_ file: URL, offsets: [Int], pieceBytes: Int, method: StorageReadMethod, threads: Int,
                            stop: StopFlag) -> Pass? {
        guard let source = MappedFile(file), threads > 0, pieceBytes > 0,
              offsets.allSatisfy({ source.holds($0, count: pieceBytes) }) else { return nil }
        if method == .uncached, fcntl(source.descriptor, F_NOCACHE, 1) == -1 { return nil }
        let resident = offsets.reduce(0 as Int?) { sum, offset in
            guard let sum, let part = FilePages.residentBytes(from: source.start + offset, count: pieceBytes) else {
                return nil
            }
            return sum + part
        }
        let total = Mutex(Tally())
        let readers = DispatchGroup()
        let before = ProcessUsage.current()
        let start = ContinuousClock.now
        for first in 0..<threads {
            readers.enter()
            startThread {
                defer { readers.leave() }
                let share = readShare(of: source, offsets: offsets, first: first, step: threads,
                                      pieceBytes: pieceBytes, method: method, stop: stop)
                total.withLock {
                    $0.failedPieces += share.failedPieces
                    $0.checksum &+= share.checksum
                }
            }
        }
        readers.wait()
        let seconds = (ContinuousClock.now - start) / .seconds(1)
        let after = ProcessUsage.current()
        guard !stop.isSet else { return nil }
        let tally = total.withLock { $0 }
        return Pass(bytes: (offsets.count - tally.failedPieces) * pieceBytes, seconds: seconds,
                    cpuSeconds: before.flatMap { earlier in after.map { $0.cpuSeconds - earlier.cpuSeconds } },
                    pageInsCounted: after?.mappedPageIns.map { $0 - (before?.mappedPageIns ?? 0) },
                    residentBytesBefore: resident, failedPieces: tally.failedPieces, checksum: tally.checksum)
    }

    /// Real threads: `concurrentPerform` starts no more than the cores allow.
    private static func startThread(_ body: @escaping @Sendable () -> Void) {
        let thread = Thread(block: body)
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    private static func readShare(of source: MappedFile, offsets: [Int], first: Int, step: Int, pieceBytes: Int,
                                  method: StorageReadMethod, stop: StopFlag) -> Tally {
        var tally = Tally()
        let page = Int(getpagesize())
        var buffer: UnsafeMutableRawPointer?
        if method == .uncached { posix_memalign(&buffer, page, pieceBytes) }
        defer { free(buffer) }
        for index in stride(from: first, to: offsets.count, by: step) {
            guard !stop.isSet else { return tally }
            let offset = offsets[index]
            var piece = source.start + offset
            switch method {
            case .fault:
                break
            case .readAhead:
                guard adviseRead(source.descriptor, offset: offset, count: pieceBytes) else {
                    tally.failedPieces += 1
                    continue
                }
            case .uncached:
                guard let buffer, pread(source.descriptor, buffer, pieceBytes, off_t(offset)) == pieceBytes else {
                    tally.failedPieces += 1
                    continue
                }
                piece = buffer
            }
            for position in stride(from: 0, to: pieceBytes, by: page) {
                tally.checksum &+= Int(piece.load(fromByteOffset: position, as: UInt8.self))
            }
        }
        return tally
    }

    private static func adviseRead(_ descriptor: Int32, offset: Int, count: Int) -> Bool {
        var advice = radvisory(ra_offset: off_t(offset), ra_count: Int32(count))
        return fcntl(descriptor, F_RDADVISE, &advice) != -1
    }
}

/// A file open for reading and mapped whole, until the last reference goes.
// The reason for @unchecked: the pointer is never written through, and nothing changes after `init`.
private final class MappedFile: @unchecked Sendable {
    let descriptor: Int32
    let start: UnsafeMutableRawPointer
    private let size: Int

    init?(_ file: URL) {
        let opened = open(file.path(percentEncoded: false), O_RDONLY)
        guard opened >= 0 else { return nil }
        guard let bytes = FilePages.size(of: opened), bytes > 0, let mapped = FilePages.map(opened, count: bytes) else {
            close(opened)
            return nil
        }
        descriptor = opened
        start = mapped
        size = bytes
    }

    deinit {
        munmap(start, size)
        close(descriptor)
    }

    func holds(_ offset: Int, count: Int) -> Bool {
        offset >= 0 && offset.isMultiple(of: Int(getpagesize())) && offset <= size - count
    }
}
