import Foundation
import Synchronization

/// Set once a `tools/call` is cancelled; the writer checks it immediately before writing that call's result.
public final class CallCancellation: Sendable {
    private let flag = Mutex(false)

    public init() {}

    public var isCancelled: Bool { flag.withLock { $0 } }

    public func cancel() { flag.withLock { $0 = true } }
}

/// One protocol message ready for stdout.
public struct OutboundLine: Sendable {
    public let bytes: Data
    public let cancellation: CallCancellation?
    /// Runs on the writer queue after the line was written or dropped.
    public let completion: (@Sendable () -> Void)?

    init(bytes: Data, cancellation: CallCancellation? = nil, completion: (@Sendable () -> Void)? = nil) {
        self.bytes = bytes
        self.cancellation = cancellation
        self.completion = completion
    }

    func followed(by next: @escaping @Sendable () -> Void) -> OutboundLine {
        let first = completion
        return OutboundLine(bytes: bytes, cancellation: cancellation, completion: {
            first?()
            next()
        })
    }
}

/// Serial writer for the protocol fd. Loops on `write()` until a line is out (waiting out EAGAIN on an inherited
/// non-blocking fd); EPIPE or EOF on the fd marks the stream closed and reports it once.
public final class LineWriter: @unchecked Sendable {
    private let fd: Int32
    private let queue = DispatchQueue(label: "io.iosdevc.tonamox.mcp.writer")
    private let onClosed: @Sendable () -> Void
    // Touched only on `queue`.
    private var closed = false

    public init(fd: Int32, onClosed: @escaping @Sendable () -> Void) {
        self.fd = fd
        self.onClosed = onClosed
        // Per-fd guard against SIGPIPE, on top of the process-wide SIG_IGN in main.
        _ = fcntl(fd, F_SETNOSIGPIPE, 1)
    }

    public func enqueue(_ line: OutboundLine) {
        queue.async { self.write(line) }
    }

    /// Blocks until every line enqueued so far was written or dropped.
    public func drain() {
        queue.sync {}
    }

    /// As `drain()`, but gives up after `timeout`: a client that stopped reading must not keep the process alive.
    public func drain(timeout: Duration) -> Bool {
        let done = DispatchSemaphore(value: 0)
        queue.async { done.signal() }
        return done.wait(timeout: .now() + timeout.dispatchInterval) == .success
    }

    func pause() { queue.suspend() }

    func resume() { queue.resume() }

    private func write(_ line: OutboundLine) {
        defer { line.completion?() }
        guard !closed, line.cancellation?.isCancelled != true else { return }
        if !writeAll(line.bytes) {
            closed = true
            onClosed()
        }
    }

    private func writeAll(_ bytes: Data) -> Bool {
        bytes.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return true }
            var offset = 0
            while offset < buffer.count {
                let written = Darwin.write(fd, base + offset, buffer.count - offset)
                if written > 0 {
                    offset += written
                } else if written < 0, errno == EINTR {
                    continue
                } else if written < 0, errno == EAGAIN {
                    FDReadiness.waitUntilWritable(fd)
                } else {
                    return false
                }
            }
            return true
        }
    }
}

/// Reads the protocol fd on its own thread (blocking `read()`), frames lines and hands events over in order.
enum LineReader {
    static let chunkSize = 64 * 1024

    static func start(fd: Int32, maxLineBytes: Int = LineFramer.defaultMaxLineBytes,
                      onEvent: @escaping @Sendable (LineFramer.Event) -> Void,
                      onEnd: @escaping @Sendable () -> Void) {
        let thread = Thread {
            var framer = LineFramer(maxLineBytes: maxLineBytes)
            let chunk = UnsafeMutableRawBufferPointer.allocate(byteCount: chunkSize, alignment: 1)
            defer { chunk.deallocate() }
            while true {
                let count = Darwin.read(fd, chunk.baseAddress, chunkSize)
                if count < 0, errno == EINTR { continue }
                if count < 0, errno == EAGAIN {
                    FDReadiness.waitUntilReadable(fd)
                    continue
                }
                guard count > 0 else { break }
                deliver(framer.feed(chunk, count: count), to: onEvent)
            }
            deliver(framer.finish(), to: onEvent)
            onEnd()
        }
        thread.name = "tonamox-mcp-reader"
        thread.start()
    }

    private static func deliver(_ events: [LineFramer.Event], to onEvent: @Sendable (LineFramer.Event) -> Void) {
        events.forEach(onEvent)
    }
}

/// O_NONBLOCK belongs to the open file description, so a parent can hand over non-blocking stdio; EAGAIN then
/// means "not yet", never end of stream.
enum FDReadiness {
    private static let readable = Int16(POLLIN)
    private static let writable = Int16(POLLOUT)

    static func waitUntilReadable(_ fd: Int32) { wait(fd, for: readable) }

    static func waitUntilWritable(_ fd: Int32) { wait(fd, for: writable) }

    private static func wait(_ fd: Int32, for events: Int16) {
        var request = pollfd(fd: fd, events: events, revents: 0)
        while poll(&request, 1, -1) < 0, errno == EINTR {}
    }
}

/// Bounds what the reader thread hands over: lines the session has not handled yet and replies not yet written.
/// The reader blocks, so a client that floods requests without reading replies stalls on its own writes instead
/// of growing this process. While blocked, stdin EOF goes unseen; SIGTERM still stops the session.
final class Backpressure: @unchecked Sendable {
    static let maxUnhandledLines = 16
    static let maxUnwrittenReplies = 64

    private let condition = NSCondition()
    private let maxUnhandled: Int
    private let maxUnwritten: Int
    // Guarded by `condition`.
    private var unhandled = 0
    private var unwritten = 0
    private var released = false

    init(maxUnhandled: Int = maxUnhandledLines, maxUnwritten: Int = maxUnwrittenReplies) {
        self.maxUnhandled = maxUnhandled
        self.maxUnwritten = maxUnwritten
    }

    /// Reader thread, before handing over one line.
    func admitLine() {
        condition.lock()
        while !released, unhandled >= maxUnhandled || unwritten >= maxUnwritten {
            condition.wait()
        }
        unhandled += 1
        condition.unlock()
    }

    func lineHandled() { change { $0.unhandled -= 1 } }

    func replyQueued() { change { $0.unwritten += 1 } }

    func replyWritten() { change { $0.unwritten -= 1 } }

    /// Session over: never block the reader again.
    func release() { change { $0.released = true } }

    private func change(_ body: (Backpressure) -> Void) {
        condition.lock()
        body(self)
        condition.broadcast()
        condition.unlock()
    }
}

extension Duration {
    var dispatchInterval: DispatchTimeInterval {
        let (seconds, attoseconds) = components
        return .nanoseconds(Int(seconds) * 1_000_000_000 + Int(attoseconds / 1_000_000_000))
    }
}

public enum StdioPlumbing {
    /// Keeps a private duplicate of `stdout` for protocol messages and points `stdout` at `stderr`, so a stray
    /// `print` or library log cannot corrupt the stream. Returns the protocol fd.
    public static func isolateProtocolOutput(stdout: Int32 = STDOUT_FILENO, stderr: Int32 = STDERR_FILENO) throws -> Int32 {
        // No fflush first: output a static initialiser left in the stdio buffer drains to stderr, not the stream.
        let protocolFD = fcntl(stdout, F_DUPFD_CLOEXEC, 3)
        guard protocolFD >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EBADF) }
        guard dup2(stderr, stdout) >= 0 else {
            let code = errno
            close(protocolFD)
            throw POSIXError(.init(rawValue: code) ?? .EBADF)
        }
        return protocolFD
    }

    public static func ignoreSIGPIPE() {
        signal(SIGPIPE, SIG_IGN)
    }
}

enum MCPLog {
    /// One line per event on stderr; never file contents.
    static func write(_ message: String) {
        let line = "tonamox-mcp: " + message.replacingOccurrences(of: "\n", with: " ") + "\n"
        FileHandle.standardError.write(Data(line.utf8))
    }
}
