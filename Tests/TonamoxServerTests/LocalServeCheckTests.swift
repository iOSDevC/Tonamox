import Darwin
import Foundation
import Testing
@testable import TonamoxCore
@testable import TonamoxServer
import TonamoxTestSupport

@Suite("Local tonamox serve check", .serialized)
@MainActor
struct LocalServeCheckTests {
    private static func keyFile(_ key: String, mode: mode_t = 0o600) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "local serve check \(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: "server-key.header")
        try Data("Authorization: Bearer \(key)\n".utf8).write(to: file)
        #expect(chmod(file.path(percentEncoded: false), mode) == 0)
        return file
    }

    private static func listening(_ command: String, port: UInt16) -> @Sendable () async -> [LocalServeListener]? {
        { [LocalServeListener(pid: 4242, command: command, address: "127.0.0.1:\(port)")] }
    }

    @Test func checksAndRunsTheSmokeAgainstTheListeningServer() async throws {
        let harness = try await ServerHarness.started(model: ScriptedChatModel(contextLength: 4096))
        let file = try Self.keyFile(harness.secret)
        let target = try await LocalServe.checkedServer(keyFile: file, timeout: .seconds(10),
                                                        listeners: Self.listening("tonamox", port: harness.port))
        #expect(target.port == harness.port)
        #expect(target.model == WorkerModel(id: "scripted", contextLength: 4096, egressKind: "on_device"))
        let completion = try await target.complete(prompt: "hola", maxTokens: 16)
        #expect(completion.finishReason == "stop")
        #expect(WorkerSmokeVerdict(completion) == .passed)
        #expect(!String(describing: target).contains(harness.secret))
        #expect(!String(reflecting: target).contains(harness.secret))
        await harness.server.stop()
    }

    @Test func anotherProcessOnThePortGetsNoRequestAndTheKeyFileIsNotRead() async throws {
        let responder = try CannedResponder("HTTP/1.1 401 Unauthorized\r\nContent-Length: 0\r\n\r\n")
        defer { responder.stop() }
        let missing = FileManager.default.temporaryDirectory.appending(path: "absent-\(UUID().uuidString).header")
        await #expect(throws: LocalServeError.notRunning) {
            _ = try await LocalServe.checkedServer(keyFile: missing, listeners: Self.listening("iproxy",
                                                                                               port: responder.port))
        }
        #expect(responder.requests.isEmpty)
    }

    @Test func aFailedLookupConnectsNowhere() async throws {
        await #expect(throws: LocalServeError.lookupFailed) {
            _ = try await LocalServe.checkedServer(listeners: { nil })
        }
    }

    @Test func anOpenKeyFileStopsBeforeAnyRequest() async throws {
        let responder = try CannedResponder("HTTP/1.1 401 Unauthorized\r\nContent-Length: 0\r\n\r\n")
        defer { responder.stop() }
        let file = try Self.keyFile("tnx_secret_canary", mode: 0o644)
        await #expect(throws: LocalServeError.keyFileMode(0o644)) {
            _ = try await LocalServe.checkedServer(keyFile: file, listeners: Self.listening("tonamox",
                                                                                            port: responder.port))
        }
        #expect(responder.requests.isEmpty)
    }

    @Test func aKeyFromAnEarlierRunIsReportedAsStale() async throws {
        let harness = try await ServerHarness.started()
        let file = try Self.keyFile("tnx_from_an_earlier_run")
        await #expect(throws: LocalServeError.staleKey) {
            _ = try await LocalServe.checkedServer(keyFile: file, timeout: .seconds(10),
                                                   listeners: Self.listening("tonamox", port: harness.port))
        }
        await harness.server.stop()
    }

    @Test func nothingListeningIsAConnectFailure() async throws {
        let responder = try CannedResponder("")
        let port = responder.port
        responder.stop()
        await #expect(throws: LocalServeError.connectFailed) {
            _ = try await LocalServe.connect(port: port, timeout: .seconds(3))
        }
    }

    /// lsof as the app runs it, against this test process's own listener: found, and not taken for tonamox.
    @Test func lsofSeesThisProcessListenerAndDoesNotTakeItForTonamox() async throws {
        let responder = try CannedResponder("")
        defer { responder.stop() }
        let listeners = try #require(await LocalServe.listeners())
        let own = listeners.filter { $0.pid == getpid() && $0.address == "127.0.0.1:\(responder.port)" }
        #expect(own.count == 1)
        #expect(own.first?.command != LocalServe.command)
    }

    /// Opt-in: a `tonamox serve --scripted` the tester started by hand on a port other than 47830, with its key file
    /// path in TONAMOX_LOCAL_SERVE_KEY_FILE. Runs the app's real lsof lookup.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["TONAMOX_LOCAL_SERVE_KEY_FILE"] != nil))
    func realTonamoxServeFoundByLsof() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["TONAMOX_LOCAL_SERVE_KEY_FILE"])
        let target = try await LocalServe.checkedServer(keyFile: URL(filePath: path), timeout: .seconds(10),
                                                        listeners: { await LocalServe.listeners() })
        #expect(target.port != 47830)
        #expect(target.model.id == "scripted")
        let completion = try await target.complete(prompt: "hola", maxTokens: 16)
        #expect(WorkerSmokeVerdict(completion) == .passed)
    }
}
