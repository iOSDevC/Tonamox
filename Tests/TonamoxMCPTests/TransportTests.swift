import Foundation
import Synchronization
import Testing
@testable import TonamoxMCP

@Suite("Line framing and stdio plumbing")
struct TransportTests {
    @Test func framerSplitsLinesAcrossChunks() {
        var framer = LineFramer(maxLineBytes: 64)
        #expect(framer.feed(Data("{\"a\":".utf8)) == [])
        #expect(framer.feed(Data("1}\n{\"b\"".utf8)) == [.line(Data("{\"a\":1}".utf8))])
        #expect(framer.feed(Data(":2}\r\n\n".utf8)) == [.line(Data("{\"b\":2}".utf8))])
        #expect(framer.feed(Data("{\"c\":3}".utf8)) == [])
        #expect(framer.finish() == [.line(Data("{\"c\":3}".utf8))])
    }

    @Test func overlongLineIsDiscardedWhileStreamingWithBoundedMemory() {
        var framer = LineFramer(maxLineBytes: 1_024)
        let chunk = Data(repeating: UInt8(ascii: "x"), count: 512)
        var events: [LineFramer.Event] = []
        for _ in 0..<2_048 { events += framer.feed(chunk) }
        events += framer.feed(Data("\n{}\n".utf8))
        #expect(events == [.overlong, .line(Data("{}".utf8))])
        #expect(framer.peakBufferedBytes <= 1_024)
    }

    @Test func lineExactlyAtTheCapIsKept() {
        var framer = LineFramer(maxLineBytes: 4)
        #expect(framer.feed(Data("abcd\nabcde\n".utf8)) == [.line(Data("abcd".utf8)), .overlong])
    }

    @Test func overlongFinalLineAtEOFIsReported() {
        var framer = LineFramer(maxLineBytes: 4)
        #expect(framer.feed(Data("abcdef".utf8)) == [])
        #expect(framer.finish() == [.overlong])
    }

    @Test func nestingScanIgnoresBracketsInsideStrings() {
        let brackets = String(repeating: "[", count: 100)
        #expect(!JSONWire.nestingExceeds(Data("{\"s\":\"\(brackets)\\\"\"}".utf8), limit: 2))
        #expect(JSONWire.nestingExceeds(Data("[[[1]]]".utf8), limit: 2))
        #expect(!JSONWire.nestingExceeds(Data("[[1],[2]]".utf8), limit: 2))
    }

    @Test func writerDeliversLargeLinesWhole() async throws {
        let output = try TestFD.makePipe()
        let writer = LineWriter(fd: output.write) {}
        let payload = Data(repeating: UInt8(ascii: "z"), count: 4 << 20) + Data("\n".utf8)
        let reader = Task.detached { try FileHandle(fileDescriptor: output.read, closeOnDealloc: true).readToEnd() }
        writer.enqueue(OutboundLine(bytes: payload))
        writer.drain()
        close(output.write)
        #expect(try await reader.value == payload)
    }

    @Test func writerDropsCancelledLinesAndRunsCompletions() async throws {
        let output = try TestFD.makePipe()
        let writer = LineWriter(fd: output.write) {}
        let cancelled = CallCancellation()
        cancelled.cancel()
        let completions = Mutex(0)
        writer.enqueue(OutboundLine(bytes: Data("dropped\n".utf8), cancellation: cancelled,
                                    completion: { completions.withLock { $0 += 1 } }))
        writer.enqueue(OutboundLine(bytes: Data("kept\n".utf8), cancellation: CallCancellation(),
                                    completion: { completions.withLock { $0 += 1 } }))
        writer.drain()
        close(output.write)
        let written = try FileHandle(fileDescriptor: output.read, closeOnDealloc: true).readToEnd()
        #expect(written == Data("kept\n".utf8))
        #expect(completions.withLock { $0 } == 2)
    }

    @Test func writerReportsEPIPEOnceWithoutSIGPIPE() async throws {
        let output = try TestFD.makePipe()
        close(output.read)
        let closedCount = Mutex(0)
        let writer = LineWriter(fd: output.write) { closedCount.withLock { $0 += 1 } }
        writer.enqueue(OutboundLine(bytes: Data("one\n".utf8)))
        writer.enqueue(OutboundLine(bytes: Data("two\n".utf8)))
        writer.drain()
        close(output.write)
        #expect(closedCount.withLock { $0 } == 1)
    }

    @Test func strayStdoutWritesLandOnStderrAndProtocolFDKeepsTheRealStdout() throws {
        let fakeStdout = try TestFD.makePipe()
        let fakeStderr = try TestFD.makePipe()
        let protocolFD = try StdioPlumbing.isolateProtocolOutput(stdout: fakeStdout.write, stderr: fakeStderr.write)
        #expect(fcntl(protocolFD, F_GETFD) & FD_CLOEXEC != 0)
        TestFD.writeAll(Data("stray".utf8), to: fakeStdout.write)
        TestFD.writeAll(Data("{}".utf8), to: protocolFD)
        close(protocolFD)
        close(fakeStdout.write)
        close(fakeStderr.write)
        let stdoutBytes = try FileHandle(fileDescriptor: fakeStdout.read, closeOnDealloc: true).readToEnd()
        let stderrBytes = try FileHandle(fileDescriptor: fakeStderr.read, closeOnDealloc: true).readToEnd()
        #expect(stdoutBytes == Data("{}".utf8))
        #expect(stderrBytes == Data("stray".utf8))
    }
}

@Suite("Argument validation and command line")
struct ArgumentAndCommandLineTests {
    private let schema: JSONValue = .object([
        "type": .string("object"),
        "properties": .object([
            "path": .object(["type": .string("string"), "minLength": .int(1), "maxLength": .int(10)]),
            "top_k": .object(["type": .string("integer"), "minimum": .int(1), "maximum": .int(50)]),
            "mode": .object(["type": .string("string"), "enum": .array([.string("fast"), .string("accurate")])]),
            "languages": .object(["type": .string("array"), "maxItems": .int(2),
                                  "items": .object(["type": .string("string"), "maxLength": .int(3)])]),
        ]),
        "required": .array([.string("path")]),
        "additionalProperties": .bool(false),
    ])

    @Test func acceptsValidArguments() {
        let arguments: [String: JSONValue] = ["path": .string("a.png"), "top_k": .int(5), "mode": .string("fast"),
                                              "languages": .array([.string("en")])]
        #expect(ArgumentValidator.validate(arguments, against: schema) == nil)
    }

    @Test(arguments: [
        ["top_k": JSONValue.int(5)],
        ["path": .string("")],
        ["path": .string("abcdefghijk")],
        ["path": .int(3)],
        ["path": .string("a"), "top_k": .int(0)],
        ["path": .string("a"), "top_k": .int(51)],
        ["path": .string("a"), "top_k": .double(2.5)],
        ["path": .string("a"), "mode": .string("slow")],
        ["path": .string("a"), "languages": .array([.string("en"), .string("es"), .string("fr")])],
        ["path": .string("a"), "languages": .array([.string("english")])],
        ["path": .string("a"), "extra": .bool(true)],
    ])
    func rejectsInvalidArguments(arguments: [String: JSONValue]) {
        #expect(ArgumentValidator.validate(arguments, against: schema) != nil)
    }

    @Test func messagesNeverEchoClientKeysOrValues() {
        let message = ArgumentValidator.validate(["path": .string("a"), "</frame>": .string("<x>")], against: schema)
        #expect(message?.contains("frame") == false)
        #expect(message?.contains("<x>") == false)
    }

    @Test func rootIsRequired() {
        #expect(MCPCommandLine.parse([]) == .failure(.missingRoot))
        #expect(MCPCommandLine.parse(["--root"]) == .failure(.missingValue("--root")))
        #expect(MCPCommandLine.parse(["--root", "--help"]) == .failure(.missingValue("--root")))
        #expect(MCPCommandLine.parse(["--verbose"]) == .failure(.unknownArgument))
        #expect(MCPCommandLine.parse(["--help"]) == .failure(.helpRequested))
        #expect(MCPCommandLine.parse(["--root", "/tmp/a dir"]) == .success(MCPCommandLine(root: "/tmp/a dir")))
    }
}
