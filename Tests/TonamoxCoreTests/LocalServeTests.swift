import Darwin
import Foundation
import Synchronization
import Testing
@testable import TonamoxCore

@Suite("Local tonamox serve: listener gate and key file")
struct LocalServeTests {
    /// Captured with `lsof -nP -a -iTCP -sTCP:LISTEN -Fpcn` on 2026-12-02: iproxy holding 47830 and a
    /// `tonamox serve --scripted --port 47851`.
    static let captured = """
        p766
        crapportd
        f11
        n*:51218
        f12
        n*:51218
        p18117
        ciproxy
        f3
        n127.0.0.1:47830
        p55802
        cTonamoxTerminal
        f5
        n127.0.0.1:47821
        p77316
        ctonamox
        f4
        n127.0.0.1:47851

        """

    @Test func parsesProcessesAndTheirSockets() {
        let listeners = LocalServe.parseListeners(Self.captured)
        #expect(listeners.count == 5)
        #expect(listeners.contains(LocalServeListener(pid: 18117, command: "iproxy", address: "127.0.0.1:47830")))
        #expect(listeners.last == LocalServeListener(pid: 77316, command: "tonamox", address: "127.0.0.1:47851"))
    }

    @Test func aProcessWithoutACommandLineNeverInheritsThePreviousName() {
        let listeners = LocalServe.parseListeners("p1\nctonamox\nf3\nn127.0.0.1:47851\np2\nf4\nn127.0.0.1:47852\n")
        #expect(listeners.last == LocalServeListener(pid: 2, command: "", address: "127.0.0.1:47852"))
    }

    @Test func picksTheTonamoxPortNeverIproxys() {
        #expect(LocalServe.port(in: LocalServe.parseListeners(Self.captured)) == .success(47851))
    }

    @Test func iproxyAloneIsNotAServer() {
        let only = LocalServe.parseListeners("p18117\nciproxy\nf3\nn127.0.0.1:47830\n")
        #expect(LocalServe.port(in: only) == .failure(.notRunning))
        #expect(LocalServe.port(in: []) == .failure(.notRunning))
    }

    @Test func aLookalikeCommandIsNotTonamox() {
        let lookalikes = [LocalServeListener(pid: 1, command: "tonamox-b", address: "127.0.0.1:47852"),
                          LocalServeListener(pid: 2, command: "Tonamox", address: "127.0.0.1:47853")]
        #expect(LocalServe.port(in: lookalikes) == .failure(.notRunning))
    }

    @Test func severalServersAreRefused() {
        let two = [LocalServeListener(pid: 10, command: "tonamox", address: "127.0.0.1:47851"),
                   LocalServeListener(pid: 11, command: "tonamox", address: "127.0.0.1:47852")]
        #expect(LocalServe.port(in: two) == .failure(.several(pids: [10, 11])))
    }

    @Test func oneServerOnTwoPortsIsRefused() {
        let two = [LocalServeListener(pid: 10, command: "tonamox", address: "127.0.0.1:47851"),
                   LocalServeListener(pid: 10, command: "tonamox", address: "127.0.0.1:47852")]
        #expect(LocalServe.port(in: two) == .failure(.severalPorts(["127.0.0.1:47851", "127.0.0.1:47852"])))
    }

    @Test func aServerOffLoopbackIsRefused() {
        let open = [LocalServeListener(pid: 10, command: "tonamox", address: "*:47851")]
        #expect(LocalServe.port(in: open) == .failure(.notLoopback("*:47851")))
        let both = [LocalServeListener(pid: 10, command: "tonamox", address: "127.0.0.1:47851"),
                    LocalServeListener(pid: 10, command: "tonamox", address: "192.168.1.5:47851")]
        #expect(LocalServe.port(in: both) == .failure(.notLoopback("192.168.1.5:47851")))
    }

    @Test func aPortAnotherProcessAlsoHoldsIsRefused() {
        let shared = [LocalServeListener(pid: 10, command: "tonamox", address: "127.0.0.1:47851"),
                      LocalServeListener(pid: 20, command: "nc", address: "*:47851")]
        #expect(LocalServe.port(in: shared) == .failure(.portShared(command: "nc")))
    }

    @Test func headerLineGivesTheKeyOnly() {
        #expect(LocalServe.key(fromHeaderLine: "Authorization: Bearer tnx_abc123\n") == "tnx_abc123")
        #expect(LocalServe.key(fromHeaderLine: "Authorization: Bearer tnx_abc123") == "tnx_abc123")
        #expect(LocalServe.key(fromHeaderLine: "Authorization: Bearer \n") == nil)
        #expect(LocalServe.key(fromHeaderLine: "Authorization: Basic dXNlcg==\n") == nil)
        #expect(LocalServe.key(fromHeaderLine: "Authorization: Bearer tnx abc\n") == nil)
        #expect(LocalServe.key(fromHeaderLine: "Authorization: Bearer tnx_a\nX-Other: 1\n") == nil)
    }

    @Test func theDefaultKeyFileIsWhereTheCLIWritesIt() {
        #expect(LocalServe.defaultKeyFile.path(percentEncoded: false)
            .hasSuffix("/Library/Application Support/tonamox/server-key.header"))
    }

    // MARK: key file

    private static func keyFile(_ contents: String, mode: mode_t = 0o600) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "local serve \(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: "server-key.header")
        try Data(contents.utf8).write(to: file)
        #expect(chmod(file.path(percentEncoded: false), mode) == 0)
        return file
    }

    @Test func readsAPrivateHeaderFile() throws {
        let file = try Self.keyFile("Authorization: Bearer tnx_secret_canary\n")
        #expect(try LocalServe.readKey(at: file) == "tnx_secret_canary")
    }

    @Test func aFileOthersCanReadIsRefused() throws {
        let file = try Self.keyFile("Authorization: Bearer tnx_secret_canary\n", mode: 0o644)
        #expect(throws: LocalServeError.keyFileMode(0o644)) { try LocalServe.readKey(at: file) }
        let group = try Self.keyFile("Authorization: Bearer tnx_secret_canary\n", mode: 0o640)
        #expect(throws: LocalServeError.keyFileMode(0o640)) { try LocalServe.readKey(at: group) }
    }

    @Test func aSymlinkIsNotFollowed() throws {
        let target = try Self.keyFile("Authorization: Bearer tnx_secret_canary\n")
        let link = target.deletingLastPathComponent().appending(path: "link.header")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        #expect(throws: LocalServeError.keyFileNotRegular) { try LocalServe.readKey(at: link) }
    }

    @Test func missingMalformedAndOversizedFilesAreRefused() throws {
        let missing = FileManager.default.temporaryDirectory.appending(path: "no-such-\(UUID().uuidString).header")
        #expect(throws: LocalServeError.keyFileMissing) { try LocalServe.readKey(at: missing) }
        let malformed = try Self.keyFile("tnx_secret_canary\n")
        #expect(throws: LocalServeError.keyFileMalformed) { try LocalServe.readKey(at: malformed) }
        let large = try Self.keyFile("Authorization: Bearer " + String(repeating: "a", count: 2000) + "\n")
        #expect(throws: LocalServeError.keyFileMalformed) { try LocalServe.readKey(at: large) }
        let directory = malformed.deletingLastPathComponent()
        #expect(throws: LocalServeError.keyFileNotRegular) { try LocalServe.readKey(at: directory) }
    }

    @Test func messagesNeverCarryTheKey() throws {
        let file = try Self.keyFile("Authorization: Bearer tnx_secret_canary\n", mode: 0o644)
        do {
            _ = try LocalServe.readKey(at: file)
            Issue.record("expected a refusal")
        } catch {
            #expect(!error.message.contains("tnx_secret_canary"))
            #expect(!String(describing: error).contains("tnx_secret_canary"))
        }
    }

    @Test func macMessagesNeverNameTheIPhone() {
        let failures: [WorkerFailure] = [
            .keyNotRequired, .unauthorized(code: "invalid_api_key"), .rateLimited(retryAfter: 12),
            .serverBusy(retryAfter: nil), .appBackgrounded, .modelChanged, .modelUnavailable, .modelNotFound,
            .misdirected, .egressNotOnDevice("cloud"), .noModels, .unexpectedStatus(500, code: "x"), .malformedBody,
        ]
        let transport: [WorkerHTTPError] = [
            .closedBeforeResponse, .timedOut, .malformedHead, .headTooLarge, .missingContentLength,
            .bodyTooLarge(9), .truncatedBody(expected: 9, received: 3), .transport("reset"), .invalidRequestField,
        ]
        let texts = failures.map { LocalServe.message(for: $0 as any Error) }
            + transport.map { LocalServe.message(for: $0 as any Error) }
            + [WorkerSmokeVerdict.passed, .thinkingActive, .emptyReply].map { LocalServe.message(for: $0) }
        for text in texts {
            #expect(!text.contains("iPhone"), "\(text)")
            #expect(!text.contains("Tonamox Remote"), "\(text)")
        }
        #expect(LocalServe.message(for: WorkerFailure.modelChanged as any Error).contains("tonamox serve"))
        #expect(LocalServe.message(for: LocalServeError.staleKey as any Error) == LocalServeError.staleKey.message)
    }

    /// The listener closure is still running when the run is cancelled: no key file read, no lookup failure.
    @Test func aCancelledLookupNeverReadsTheKeyFile() async throws {
        let missing = FileManager.default.temporaryDirectory.appending(path: "no-such-\(UUID().uuidString).header")
        let run = Task {
            try await LocalServe.checkedServer(keyFile: missing) {
                try? await Task.sleep(for: .seconds(5))
                return [LocalServeListener(pid: 1, command: "tonamox", address: "127.0.0.1:47851")]
            }
        }
        try await Task.sleep(for: .milliseconds(100))
        run.cancel()
        await #expect(throws: CancellationError.self) { _ = try await run.value }
    }

    @Test func aLookupEndedByTheCancelIsACancellationNotAFailure() async throws {
        let missing = FileManager.default.temporaryDirectory.appending(path: "no-such-\(UUID().uuidString).header")
        let run = Task {
            try await LocalServe.checkedServer(keyFile: missing) {
                try? await Task.sleep(for: .seconds(5))
                return nil
            }
        }
        try await Task.sleep(for: .milliseconds(100))
        run.cancel()
        await #expect(throws: CancellationError.self) { _ = try await run.value }
    }

    #if os(macOS)
    @Test func aCommandRunsWithoutAShell() async throws {
        let result = try #require(await CommandRunner.run(URL(filePath: "/bin/echo"), arguments: ["a;b"],
                                                          deadline: .seconds(10)))
        #expect(result.status == 0)
        #expect(String(decoding: result.output, as: UTF8.self) == "a;b\n")
    }

    @Test func cancellingACommandReturnsAtOnceAndEndsIt() async throws {
        let launched = PIDBox()
        let clock = ContinuousClock()
        let start = clock.now
        let run = Task {
            await CommandRunner.run(URL(filePath: "/bin/sleep"), arguments: ["30"], deadline: .seconds(60)) {
                launched.set($0)
            }
        }
        let pid = try #require(await Self.launchedPID(launched))
        run.cancel()
        #expect(await run.value == nil)
        #expect(clock.now - start < .seconds(10))
        #expect(await Self.exits(pid))
    }

    @Test func aCommandPastItsDeadlineIsEnded() async throws {
        let launched = PIDBox()
        let clock = ContinuousClock()
        let start = clock.now
        let result = await CommandRunner.run(URL(filePath: "/bin/sleep"), arguments: ["30"],
                                             deadline: .seconds(1)) { launched.set($0) }
        #expect(result == nil)
        #expect(clock.now - start < .seconds(10))
        let pid = try #require(launched.get())
        #expect(await Self.exits(pid))
    }

    @Test func aMissingExecutableIsNil() async {
        #expect(await CommandRunner.run(URL(filePath: "/no/such/tool"), arguments: [], deadline: .seconds(5)) == nil)
    }

    private static func launchedPID(_ box: PIDBox) async -> Int32? {
        for _ in 0..<100 {
            if let pid = box.get() { return pid }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }

    /// The pid is this test's own child: polled with signal 0, never signalled.
    private static func exits(_ pid: Int32) async -> Bool {
        for _ in 0..<50 {
            if kill(pid, 0) != 0 { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }
    #endif
}

private final class PIDBox: Sendable {
    private let value = Mutex<Int32?>(nil)
    func set(_ pid: Int32) { value.withLock { $0 = pid } }
    func get() -> Int32? { value.withLock { $0 } }
}
