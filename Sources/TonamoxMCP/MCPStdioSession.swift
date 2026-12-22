import Foundation

/// Runs one MCP server over a pair of fds until input ends, the output closes or `terminate()` is called.
public final class MCPStdioSession: Sendable {
    public enum ExitReason: Sendable, Equatable {
        case inputEnded
        case outputClosed
        case terminated
    }

    private enum Event: Sendable {
        case input(LineFramer.Event)
        case stop(ExitReason)
    }

    private let inputFD: Int32
    private let outputFD: Int32
    private let tools: [any MCPTool]
    private let callLimits: MCPServer.Limits
    private let drainTimeout: Duration
    private let events: AsyncStream<Event>
    private let inbox: AsyncStream<Event>.Continuation

    public convenience init(inputFD: Int32, outputFD: Int32, tools: [any MCPTool]) {
        self.init(inputFD: inputFD, outputFD: outputFD, tools: tools, limits: .standard)
    }

    init(inputFD: Int32, outputFD: Int32, tools: [any MCPTool], limits: MCPServer.Limits,
         drainTimeout: Duration = .seconds(2)) {
        self.inputFD = inputFD
        self.outputFD = outputFD
        self.tools = tools
        self.callLimits = limits
        self.drainTimeout = drainTimeout
        (events, inbox) = AsyncStream.makeStream(of: Event.self)
    }

    public func run() async -> ExitReason {
        let inbox = inbox
        let pressure = Backpressure()
        let writer = LineWriter(fd: outputFD) { inbox.yield(.stop(.outputClosed)) }
        let server = MCPServer(tools: tools, limits: callLimits) { line in
            pressure.replyQueued()
            writer.enqueue(line.followed { pressure.replyWritten() })
        }
        LineReader.start(fd: inputFD,
                         onEvent: { event in
                             pressure.admitLine()
                             inbox.yield(.input(event))
                         },
                         onEnd: { inbox.yield(.stop(.inputEnded)) })
        var reason = ExitReason.inputEnded
        loop: for await event in events {
            switch event {
            case .input(let line):
                await server.receive(line)
                pressure.lineHandled()
            case .stop(let cause):
                reason = cause
                break loop
            }
        }
        inbox.finish()
        pressure.release()
        await server.shutdown()
        if !writer.drain(timeout: drainTimeout) {
            MCPLog.write("output not drained in time; unsent replies dropped")
        }
        MCPLog.write("stopped (\(reason))")
        return reason
    }

    public func terminate() {
        inbox.yield(.stop(.terminated))
    }

    /// Ignores `signalNumber` and turns it into `terminate()`. Kept out of `main.swift`: a closure written in
    /// top-level code is main-actor isolated, and running it on the signal queue traps.
    public func terminate(onSignal signalNumber: Int32) -> any DispatchSourceSignal {
        signal(signalNumber, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .global())
        source.setEventHandler { [self] in terminate() }
        source.resume()
        return source
    }
}

/// `tonamox-mcp --root <dir>`. Root validation itself belongs to the file sandbox.
public struct MCPCommandLine: Sendable, Equatable {
    public enum Failure: Error, Equatable {
        case helpRequested
        case missingRoot
        case missingValue(String)
        case unknownArgument
    }

    public static let usage = "usage: tonamox-mcp --root <directory>"

    public let root: String

    public static func parse(_ arguments: [String]) -> Result<MCPCommandLine, Failure> {
        var root: String?
        var remaining = arguments[...]
        while let argument = remaining.popFirst() {
            switch argument {
            case "--help", "-h":
                return .failure(.helpRequested)
            case "--root":
                guard let value = remaining.popFirst(), !value.isEmpty, !value.hasPrefix("--") else {
                    return .failure(.missingValue("--root"))
                }
                root = value
            default:
                return .failure(.unknownArgument)
            }
        }
        guard let root else { return .failure(.missingRoot) }
        return .success(MCPCommandLine(root: root))
    }
}
