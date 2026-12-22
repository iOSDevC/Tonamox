import Foundation
import Synchronization
import Testing
@testable import TonamoxMCP

@Suite("Tool-call concurrency, cancellation and shutdown")
struct ConcurrencyTests {
    @Test func twoRunFourQueueTheSeventhIsBusy() async throws {
        let tool = GatedTool()
        let pipes = try PipeSession(tools: [tool])
        for id in Int64(1)...7 { pipes.send(Wire.call(id, "gated", ["label": .string("c\(id)")])) }
        #expect(await tool.starts.take() == "c1")
        #expect(await tool.starts.take() == "c2")
        let busy = try #require(await pipes.next())
        #expect(busy["id"] == .int(7))
        #expect(busy["result"]?["isError"] == .bool(true))
        #expect(busy.resultText?.contains("busy") == true)
        #expect(await tool.starts.take(timeout: .milliseconds(200)) == nil)

        tool.turnstile.open()
        #expect(await pipes.next()?.resultText == "done c1")
        #expect(await tool.starts.take() == "c3")
        tool.turnstile.open(5)
        var finished: Set<String> = []
        for _ in 0..<5 { finished.insert(await pipes.next()?.resultText ?? "missing") }
        #expect(finished == ["done c2", "done c3", "done c4", "done c5", "done c6"])
        _ = await pipes.finish()
    }

    @Test func duplicateInFlightIDIsRefused() async throws {
        let tool = GatedTool()
        let pipes = try PipeSession(tools: [tool])
        pipes.send(Wire.call(1, "gated"))
        _ = await tool.starts.take()
        pipes.send(Wire.call(1, "gated"))
        let refused = try #require(await pipes.next())
        #expect(refused.errorCode == -32600)
        #expect(refused["id"] == .int(1))
        tool.turnstile.open()
        #expect(await pipes.next()?.resultText == "done ")
        // Once answered, the id may be used again.
        pipes.send(Wire.call(1, "gated"))
        tool.turnstile.open()
        #expect(await pipes.next()?.resultText == "done ")
        _ = await pipes.finish()
    }

    @Test func cancelledRunningCallSendsNothingAndKeepsItsSlotUntilItStops() async throws {
        let tool = GatedTool()
        let pipes = try PipeSession(tools: [tool], limits: .init(maxConcurrentCalls: 1, maxQueuedCalls: 1))
        pipes.send(Wire.call(1, "gated", ["label": .string("a")]))
        #expect(await tool.starts.take() == "a")
        pipes.send(Wire.call(2, "gated", ["label": .string("b")]))
        pipes.send(Wire.cancel(1))
        await pipes.expectNothingPending()
        #expect(await tool.starts.take(timeout: .milliseconds(200)) == nil)

        tool.turnstile.open()
        #expect(await tool.cancelledOnReturn.take() == true)
        #expect(await tool.starts.take() == "b")
        tool.turnstile.open()
        #expect(await pipes.next()?.resultText == "done b")
        _ = await pipes.finish()
    }

    @Test func cancelledQueuedCallNeverStarts() async throws {
        let tool = GatedTool()
        let pipes = try PipeSession(tools: [tool], limits: .init(maxConcurrentCalls: 1, maxQueuedCalls: 2))
        pipes.send(Wire.call(1, "gated", ["label": .string("a")]))
        _ = await tool.starts.take()
        pipes.send(Wire.call(2, "gated", ["label": .string("b")]))
        pipes.send(Wire.call(3, "gated", ["label": .string("c")]))
        pipes.send(Wire.cancel(2))
        await pipes.expectNothingPending()
        tool.turnstile.open()
        #expect(await pipes.next()?.resultText == "done a")
        #expect(await tool.starts.take() == "c")
        tool.turnstile.open()
        #expect(await pipes.next()?.resultText == "done c")
        _ = await pipes.finish()
    }

    @Test func resultQueuedForWritingIsDroppedWhenCancelled() async throws {
        let output = try TestFD.makePipe()
        defer { close(output.read) }
        let writer = LineWriter(fd: output.write) {}
        let queued = Mailbox<Void>()
        let tool = GatedTool()
        let server = MCPServer(tools: [tool]) { line in
            writer.enqueue(line)
            if line.cancellation != nil { queued.put(()) }
        }
        await server.receive(.line(Wire.line(Wire.call(1, "gated"))))
        _ = await tool.starts.take()
        writer.pause()
        tool.turnstile.open()
        #expect(await queued.take() != nil)
        await server.receive(.line(Wire.line(Wire.cancel(1))))
        await server.receive(.line(Wire.line(Wire.request(2, "ping"))))
        writer.resume()
        writer.drain()
        close(output.write)

        let written = try #require(try FileHandle(fileDescriptor: output.read).readToEnd())
        let lines = written.split(separator: UInt8(ascii: "\n")).compactMap { try? JSONWire.decode(Data($0)) }
        #expect(lines.map { $0["id"] } == [.int(2)])
    }

    @Test func stdinEOFCancelsInFlightCallsAndStops() async throws {
        let tool = GatedTool()
        let pipes = try PipeSession(tools: [tool])
        pipes.send(Wire.call(1, "gated"))
        _ = await tool.starts.take()
        #expect(await pipes.finish() == .inputEnded)
        tool.turnstile.open()
        #expect(await tool.cancelledOnReturn.take() == true)
        #expect(await pipes.next(timeout: .milliseconds(300)) == nil)
    }

    @Test func terminateStopsTheSession() async throws {
        let pipes = try PipeSession()
        pipes.send(Wire.request(1, "ping"))
        _ = await pipes.next()
        pipes.session.terminate()
        #expect(await pipes.finish() == .terminated)
    }

    @Test func closedOutputStopsTheSession() async throws {
        let input = try TestFD.makePipe()
        let output = try TestFD.makePipe()
        close(output.read)
        let session = MCPStdioSession(inputFD: input.read, outputFD: output.write, tools: [])
        let run = Task { await session.run() }
        TestFD.writeAll(Wire.line(Wire.request(1, "ping")), to: input.write)
        #expect(await run.value == .outputClosed)
        close(input.write)
        close(output.write)
    }
}
