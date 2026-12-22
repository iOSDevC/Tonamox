import CoreGraphics
import Foundation
import Testing
@testable import TonamoxMCP

/// Answers every call with `size` characters, enough for a few replies to fill a pipe.
struct BulkyTool: MCPTool {
    var size = 200_000

    var descriptor: ToolDescriptor {
        ToolDescriptor(name: "bulky", title: "Bulky", summary: "Test tool with a large answer.",
                       inputSchema: .object(["type": .string("object"), "additionalProperties": .bool(false)]))
    }

    func call(arguments: [String: JSONValue]) async -> ToolCallResult {
        ToolCallResult(text: String(repeating: "b", count: size))
    }
}

/// Runs `session` and reports its exit reason through a mailbox, so a hang shows up as a timeout.
private func start(_ session: MCPStdioSession) -> Mailbox<MCPStdioSession.ExitReason> {
    let exits = Mailbox<MCPStdioSession.ExitReason>()
    Task { exits.put(await session.run()) }
    return exits
}

@Suite("Stdio session bounds")
struct SessionBoundsTests {
    @Test func stdinEOFEndsTheSessionWhileTheWriterIsBlocked() async throws {
        let input = try TestFD.makePipe()
        let output = try TestFD.makePipe()
        let session = MCPStdioSession(inputFD: input.read, outputFD: output.write, tools: [BulkyTool()],
                                      limits: .standard, drainTimeout: .milliseconds(300))
        let exits = start(session)
        TestFD.writeAll(Wire.line(Wire.call(1, "bulky")) + Wire.line(Wire.call(2, "bulky")), to: input.write)
        try await Task.sleep(for: .milliseconds(300))
        close(input.write)
        #expect(await exits.take(timeout: .seconds(5)) == .inputEnded)
        // Unblocks the writer either way: EPIPE ends its write.
        close(output.read)
        _ = await exits.take(timeout: .seconds(5))
        close(output.write)
    }

    @Test func clientThatStopsReadingStallsOnItsOwnWrites() async throws {
        let input = try TestFD.makePipe()
        let output = try TestFD.makePipe()
        _ = fcntl(input.write, F_SETFL, fcntl(input.write, F_GETFL) | O_NONBLOCK)
        let session = MCPStdioSession(inputFD: input.read, outputFD: output.write, tools: [], limits: .standard)
        let exits = start(session)
        let block = Data(repeatElement(Wire.line(Wire.request(1, "ping")), count: 100).joined())
        let ceiling = 8 << 20
        var accepted = 0
        var stalledSince: ContinuousClock.Instant?
        while accepted < ceiling {
            let written = block.withUnsafeBytes { Darwin.write(input.write, $0.baseAddress, $0.count) }
            if written > 0 {
                accepted += written
                stalledSince = nil
                continue
            }
            let since = stalledSince ?? .now
            stalledSince = since
            if ContinuousClock.now - since > .seconds(1) { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(accepted < 2 << 20, "the server kept reading \(accepted) bytes while its replies went unread")
        close(output.read)
        close(input.write)
        #expect(await exits.take(timeout: .seconds(5)) != nil)
        close(output.write)
    }

    @Test func nonBlockingStdinIsNotMistakenForEOF() async throws {
        let input = try TestFD.makePipe()
        let output = try TestFD.makePipe()
        _ = fcntl(input.read, F_SETFL, fcntl(input.read, F_GETFL) | O_NONBLOCK)
        let replies = Mailbox<Data>()
        LineReader.start(fd: output.read, onEvent: { if case .line(let bytes) = $0 { replies.put(bytes) } },
                         onEnd: { replies.end() })
        let session = MCPStdioSession(inputFD: input.read, outputFD: output.write, tools: [])
        let exits = start(session)
        try await Task.sleep(for: .milliseconds(300))
        TestFD.writeAll(Wire.line(Wire.request(4, "ping")), to: input.write)
        let reply = try #require(await replies.take(timeout: .seconds(3)))
        #expect((try JSONWire.decode(reply))["id"] == .int(4))
        close(input.write)
        #expect(await exits.take(timeout: .seconds(5)) == .inputEnded)
        close(output.write)
    }

    @Test func nonBlockingStdoutWaitsInsteadOfClosing() async throws {
        let output = try TestFD.makePipe()
        _ = fcntl(output.write, F_SETFL, fcntl(output.write, F_GETFL) | O_NONBLOCK)
        let closed = Mailbox<Void>()
        let writer = LineWriter(fd: output.write) { closed.put(()) }
        let payload = Data(repeating: UInt8(ascii: "w"), count: 1 << 20) + Data("\n".utf8)
        let reader = Task.detached {
            usleep(100_000)
            return try FileHandle(fileDescriptor: output.read, closeOnDealloc: true).readToEnd()
        }
        writer.enqueue(OutboundLine(bytes: payload))
        writer.drain()
        close(output.write)
        #expect(try await reader.value == payload)
        #expect(await closed.take(timeout: .milliseconds(100)) == nil)
    }

    @Test func signalRoutesToTerminate() async throws {
        let pipes = try PipeSession()
        let source = pipes.session.terminate(onSignal: SIGUSR2)
        defer { source.cancel() }
        pipes.send(Wire.request(1, "ping"))
        _ = await pipes.next()
        kill(getpid(), SIGUSR2)
        try await Task.sleep(for: .milliseconds(300))
        #expect(await pipes.finish() == .terminated)
    }
}

@Suite("Abandoned work")
struct AbandonedWorkTests {
    @Test func callsAnswerBusyWhileAnAbandonedItemIsStillRunning() async throws {
        let fixture = try FixtureRoot()
        try fixture.write("stuck.png", Fixtures.png(["X"]))
        var limits = BatchLimits()
        limits.hardDeadline = .milliseconds(200)
        let abandoned = AbandonedWork()
        let tool = PageTextTool(kind: .ocr, files: try fixture.sandbox(), limits: limits,
                                reader: ScriptedReader(delay: .milliseconds(1_500), blocksThread: true),
                                abandoned: abandoned)
        let first = await tool.call(arguments: ["path": .string("stuck.png")])
        #expect(first.status?["stopped"] == .string("hard_deadline"))
        let second = await tool.call(arguments: ["path": .string("stuck.png")])
        #expect(second.isError)
        #expect(second.text.hasPrefix("Busy"))
        let similarity = TextSimilarityTool(files: try fixture.sandbox(), embedding: WordOverlapDistance(),
                                            abandoned: abandoned)
        #expect(await similarity.call(arguments: ["query": .string("q"), "texts": .array([.string("q")])]).isError)

        let deadline = ContinuousClock.now + .seconds(5)
        while abandoned.isFull, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(!abandoned.isFull)
    }
}

@Suite("Walk and path caps")
struct WalkCapTests {
    @Test func directoriesCountTowardTheWalkCap() throws {
        let fixture = try FixtureRoot()
        for index in 0..<30 {
            try fixture.makeDirectory("d\(index)/inner")
        }
        let sandbox = try fixture.sandbox()
        let listing = try sandbox.list(sandbox.sandboxPath("."), recursive: true, maxEntries: 10)
        #expect(listing.truncated)
        #expect(listing.entriesSeen <= 10)
    }

    @Test func walkTruncationIsReportedInTheStatus() async throws {
        let fixture = try FixtureRoot()
        for name in ["a.png", "b.png", "c.png"] {
            try fixture.write(name, Fixtures.png(["X"]))
        }
        var limits = BatchLimits()
        limits.maxWalkEntries = 2
        let tool = PageTextTool(kind: .ocr, files: try fixture.sandbox(), limits: limits, reader: ScriptedReader(),
                                abandoned: AbandonedWork())
        let result = await tool.call(arguments: ["path": .string(".")])
        #expect(result.status?["walk_truncated"] == .bool(true))
        #expect(result.status?["files_total"] == .int(2))
    }

    @Test func tooManyComponentsAndOverlongNamesAreInvalid() throws {
        let fixture = try FixtureRoot()
        let sandbox = try fixture.sandbox()
        let components = Array(repeating: "a", count: FileSandbox.maxComponents)
        #expect(throws: Never.self) { try sandbox.sandboxPath(components.joined(separator: "/")) }
        #expect(throws: PathRefusal.invalidPath) {
            try sandbox.sandboxPath((components + ["a"]).joined(separator: "/"))
        }
        #expect(throws: Never.self) { try sandbox.sandboxPath(String(repeating: "n", count: Int(NAME_MAX))) }
        #expect(throws: PathRefusal.invalidPath) {
            try sandbox.sandboxPath(String(repeating: "n", count: Int(NAME_MAX) + 1))
        }
    }

    @Test(arguments: ["AuthKey_ABC123.p8", "dist.p12", "signing.PFX", "release.jks", "app.keystore", "server.ppk",
                      "Team.mobileprovision", "cert.pem", "tls.key", "id_ed25519", ".env.local"])
    func keyAndKeystoreNamesAreSecret(name: String) {
        #expect(FileSandbox.isHiddenOrSecret(name))
    }
}

@Suite("PDF pages")
struct PDFPageTests {
    @Test func pagesPastTheReadCapAreSkippedAndListed() async throws {
        let fixture = try FixtureRoot()
        try fixture.write("doc.pdf", Fixtures.pdf(["ALPHA ONE", "BRAVO TWO"]))
        var limits = BatchLimits()
        limits.maxPDFPagesRead = 1
        let tool = PageTextTool(kind: .ocr, files: try fixture.sandbox(), limits: limits, reader: ScriptedReader(),
                                abandoned: AbandonedWork())
        let result = await tool.call(arguments: ["path": .string("doc.pdf")])
        #expect(result.text.contains("page=\"1\""))
        #expect(!result.text.contains("page=\"2\""))
        #expect(result.text.contains("doc.pdf: pages after 1 not read"))
    }

    /// Darkness of the pixel at fractions (`x`, `y`) of the image, `y` measured from the top.
    private func isDark(_ image: CGImage, x: Double, y: Double) throws -> Bool {
        let bytes = try #require(image.dataProvider?.data as Data?)
        let column = Int(Double(image.width) * x)
        let row = Int(Double(image.height) * y)
        return bytes[row * image.bytesPerRow + column] < 128
    }

    @Test func rotatedPagesTurnClockwise() throws {
        let quarter = try #require(PDFPages.open(Fixtures.rotatedPDF(rotation: 90)))
        let turned = try #require(PDFPages.render(quarter, page: 1, maxPixels: 40_000_000))
        #expect(turned.width < turned.height)
        #expect(try isDark(turned, x: 0.95, y: 0.05))
        #expect(try !isDark(turned, x: 0.05, y: 0.95))

        let threeQuarters = try #require(PDFPages.open(Fixtures.rotatedPDF(rotation: 270)))
        let back = try #require(PDFPages.render(threeQuarters, page: 1, maxPixels: 40_000_000))
        #expect(try isDark(back, x: 0.05, y: 0.95))
        #expect(try !isDark(back, x: 0.95, y: 0.05))

        let letter = try #require(PDFPages.renderSize(box: CGRect(x: 0, y: 0, width: 612, height: 792),
                                                      quarterTurns: true, maxPixels: 40_000_000))
        #expect(letter.width == 1_584 && letter.height == 1_224)
    }

    @Test func passwordProtectedPDFsAreRefused() {
        #expect(PDFPages.open(Fixtures.encryptedPDF(userPassword: "user pw")) == nil)
        #expect(PDFPages.open(Fixtures.encryptedPDF(userPassword: "")) != nil)
    }
}

@Suite("text_similarity caps and secrets")
struct TextSimilarityCapTests {
    private func tool(_ fixture: FixtureRoot, limits: BatchLimits = .standard) throws -> TextSimilarityTool {
        TextSimilarityTool(files: try fixture.sandbox(), limits: limits, embedding: WordOverlapDistance(),
                           abandoned: AbandonedWork())
    }

    @Test func textsOverTheByteCapAreRefused() async throws {
        let fixture = try FixtureRoot()
        var limits = BatchLimits()
        limits.maxTextsBytes = 10
        let tool = try tool(fixture, limits: limits)
        #expect(await tool.call(arguments: ["query": .string("q"), "texts": .array([.string("12345")])]).isError == false)
        #expect(await tool.call(arguments: ["query": .string("q"),
                                            "texts": .array([.string("123456"), .string("789012")])]).isError)
    }

    @Test func filesPastTheFileCapAreCountedNotRead() async throws {
        let fixture = try FixtureRoot()
        try fixture.write("a.txt", Data("alpha".utf8))
        try fixture.write("b.txt", Data("bravo".utf8))
        var limits = BatchLimits()
        limits.maxTextFiles = 1
        let result = try await tool(fixture, limits: limits).call(arguments: ["query": .string("q"),
                                                                              "path": .string(".")])
        #expect(result.status?["files_not_read"] == .int(1))
        #expect(result.status?["candidates"] == .int(1))
        #expect(!result.text.contains("b.txt"))
    }

    @Test func rankingStopsAtTheSoftDeadline() async throws {
        let fixture = try FixtureRoot()
        var limits = BatchLimits()
        limits.softDeadline = .zero
        let result = try await tool(fixture, limits: limits).call(arguments: [
            "query": .string("q"), "texts": .array([.string("a"), .string("b")]),
        ])
        #expect(result.status?["compared"] == .int(0))
        #expect(result.status?["stopped"] == .string("deadline"))
    }

    @Test func keyFilesAreNeverReturned() async throws {
        let fixture = try FixtureRoot()
        let pem = "-----BEGIN PRIVATE KEY-----\nMIGTAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBHkwdwIBAQQgSECRETSECRET\n"
            + "-----END PRIVATE KEY-----\n"
        try fixture.write("keys/AuthKey_ABC123.p8", Data(pem.utf8))
        try fixture.write("keys/notes.txt", Data(("apns key for the key server\n" + pem).utf8))
        try fixture.write("keys/bread.txt", Data("key lime pie".utf8))
        let result = try await tool(fixture).call(arguments: ["query": .string("key"), "path": .string("keys")])
        #expect(!result.text.contains("SECRETSECRET"))
        #expect(!result.text.contains("PRIVATE KEY"))
        #expect(result.status?["hidden_skipped"] == .int(1))
        #expect(result.text.contains("keys/notes.txt: holds a private key"))
        #expect(result.text.contains("path=\"keys/bread.txt\""))
    }
}

@Suite("Output cap")
struct OutputCapTests {
    @Test func escapedTruncatedBlockStaysUnderTheCap() {
        var output = BatchOutput(tool: "ocr", characterCap: 40_000)
        let hostile = String(repeating: "<untrusted-file-content ", count: 2_000)
        #expect(output.append(hostile, path: String(repeating: "p", count: 200)) == .truncated)
        let skipped = SkippedEntry(path: SandboxPath(components: [String(repeating: "n", count: 300)]),
                                   reason: "unsupported type")
        for _ in 0..<25 {
            output.skip(skipped)
        }
        output.status["files_total"] = .int(25)
        output.status["stopped"] = .string("output_cap")
        let rendered = output.render()
        #expect(rendered.count <= 40_000, "rendered \(rendered.count) characters")
        #expect(!rendered.contains("\n<untrusted-file-content "))
    }
}
