#if os(macOS)
import Foundation
import Synchronization

/// One `mflux-generate` run. The caller resumes only after the child is gone, also on cancel, so its memory is free
/// again and a caller that exits right away leaves nothing behind.
final class MFluxProcess: @unchecked Sendable {
    private struct RunState {
        var isRunning = false
        var isCancelled = false
        var continuation: CheckedContinuation<Void, any Error>?
    }

    private static let errorTailBytes = 2000

    private let child = Process()
    private let errorLog: FileHandle
    private let gracePeriod: DispatchTimeInterval
    private let progress = Mutex(RunState())

    /// Throws `CancellationError` when the task is cancelled: SIGTERM first, SIGKILL after `gracePeriod`.
    static func run(executable: URL, arguments: [String],
                    gracePeriod: DispatchTimeInterval = .seconds(5)) async throws {
        let current = try MFluxProcess(executable: executable, arguments: arguments, gracePeriod: gracePeriod)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { current.start($0) }
        } onCancel: {
            current.cancel()
        }
    }

    private init(executable: URL, arguments: [String], gracePeriod: DispatchTimeInterval) throws {
        errorLog = try Self.makeErrorLog()
        self.gracePeriod = gracePeriod
        child.executableURL = executable
        child.arguments = arguments
        child.standardInput = FileHandle.nullDevice
        child.standardOutput = FileHandle.nullDevice
        child.standardError = errorLog
    }

    /// An unlinked file, not a pipe: it never fills up, and a grandchild that keeps it open delays nobody.
    private static func makeErrorLog() throws -> FileHandle {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("mflux-\(UUID().uuidString).log").path
        let descriptor = open(path, O_RDWR | O_CREAT | O_EXCL | O_APPEND | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        unlink(path)
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }

    private func start(_ continuation: CheckedContinuation<Void, any Error>) {
        let failure: (any Error)? = progress.withLock { current in
            guard !current.isCancelled else { return CancellationError() }
            child.terminationHandler = { [self] _ in finish() }
            do {
                try child.run()
            } catch {
                child.terminationHandler = nil
                return error
            }
            current.isRunning = true
            current.continuation = continuation
            return nil
        }
        if let failure { continuation.resume(throwing: failure) }
    }

    private func cancel() {
        let isStopping = progress.withLock { current in
            current.isCancelled = true
            // terminate() raises on a process that never launched.
            if current.isRunning { child.terminate() }
            return current.isRunning
        }
        guard isStopping else { return }
        DispatchQueue.global().asyncAfter(deadline: .now() + gracePeriod) { [self] in forceQuit() }
    }

    private func forceQuit() {
        progress.withLock { current in
            guard current.isRunning else { return }
            // Foundation gives the child its own process group; the group also covers a wrapper script's children.
            let pid = child.processIdentifier
            kill(getpgid(pid) == pid ? -pid : pid, SIGKILL)
        }
    }

    private func finish() {
        child.terminationHandler = nil
        let (continuation, isCancelled) = progress.withLock { current in
            defer { current.continuation = nil }
            current.isRunning = false
            return (current.continuation, current.isCancelled)
        }
        if isCancelled {
            continuation?.resume(throwing: CancellationError())
        } else if child.terminationReason == .exit, child.terminationStatus == 0 {
            continuation?.resume()
        } else {
            continuation?.resume(throwing: ImageGenError.generationFailed(failureDetail()))
        }
    }

    private func failureDetail() -> String {
        let tail = errorTail()
        if !tail.isEmpty { return tail }
        return (child.terminationReason == .uncaughtSignal ? "signal " : "exit ") + String(child.terminationStatus)
    }

    private func errorTail() -> String {
        guard let end = try? errorLog.seekToEnd() else { return "" }
        let limit = UInt64(Self.errorTailBytes)
        try? errorLog.seek(toOffset: end > limit ? end - limit : 0)
        let bytes = (try? errorLog.read(upToCount: Self.errorTailBytes)) ?? nil
        return String(decoding: bytes ?? Data(), as: UTF8.self)
    }
}
#endif
