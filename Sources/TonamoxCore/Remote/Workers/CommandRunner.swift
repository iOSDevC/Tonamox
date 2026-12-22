#if os(macOS)
import Foundation
import Synchronization

/// What a finished command printed and how it exited.
struct CommandOutput: Sendable, Equatable {
    let status: Int32
    let output: Data
}

/// Runs one executable without a shell. Cancelling the caller or passing the deadline terminates it and returns
/// `nil` at once; a grandchild still holding the pipe only keeps the reading thread, never the caller.
enum CommandRunner {
    /// `onLaunch` gets the child's pid (tests check it is gone after a cancel).
    static func run(_ executable: URL, arguments: [String], deadline: Duration,
                    onLaunch: @escaping @Sendable (Int32) -> Void = { _ in }) async -> CommandOutput? {
        let command = RunningCommand(executable: executable, arguments: arguments, onLaunch: onLaunch)
        let timer = Task {
            try await Task.sleep(for: deadline)
            command.stop()
        }
        defer { timer.cancel() }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                command.start(continuation)
            }
        } onCancel: {
            command.stop()
        }
    }
}

/// One process and the single resume of its caller. `stop()` before `run()` only marks it stopped:
/// `Process.terminate()` on a process that never launched raises.
private final class RunningCommand: @unchecked Sendable {
    private enum Lifecycle {
        case idle
        case running
        case stopped
    }

    private struct Shared {
        var phase = Lifecycle.idle
        var continuation: CheckedContinuation<CommandOutput?, Never>?
    }

    private let child = Process()
    private let stdout = Pipe()
    private let lock = Mutex(Shared())
    private let onLaunch: @Sendable (Int32) -> Void

    init(executable: URL, arguments: [String], onLaunch: @escaping @Sendable (Int32) -> Void) {
        self.onLaunch = onLaunch
        child.executableURL = executable
        child.arguments = arguments
        child.standardOutput = stdout
        child.standardError = FileHandle.nullDevice
    }

    func start(_ continuation: CheckedContinuation<CommandOutput?, Never>) {
        let launched: Bool = lock.withLock { current in
            current.continuation = continuation
            guard current.phase == .idle else { return false }
            do {
                try child.run()
                current.phase = .running
                return true
            } catch {
                current.phase = .stopped
                return false
            }
        }
        guard launched else {
            finish(nil)
            return
        }
        onLaunch(child.processIdentifier)
        Thread.detachNewThread { [self] in
            let data = stdout.fileHandleForReading.readDataToEndOfFile()
            child.waitUntilExit()
            finish(CommandOutput(status: child.terminationStatus, output: data))
        }
    }

    func stop() {
        let wasRunning: Bool = lock.withLock { current in
            defer { current.phase = .stopped }
            return current.phase == .running
        }
        if wasRunning { child.terminate() }
        finish(nil)
    }

    private func finish(_ result: CommandOutput?) {
        let continuation = lock.withLock { current -> CheckedContinuation<CommandOutput?, Never>? in
            defer { current.continuation = nil }
            return current.continuation
        }
        continuation?.resume(returning: result)
    }
}
#endif
