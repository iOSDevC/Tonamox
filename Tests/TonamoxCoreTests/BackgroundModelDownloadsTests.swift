import CryptoKit
import Foundation
import Synchronization
import Testing
@testable import TonamoxCore

/// The background engine against a fake session and a stubbed Hugging Face (no network, no real background session).
@Suite(.serialized)
final class BackgroundModelDownloadsTests {
    private let base: URL
    private let roots: BackgroundDownloadRoots
    private let store: BackgroundDownloadStore
    private let hub = BackgroundHubStub.routes
    private let session = FakeBackgroundSession()
    private let updates = UpdateLog()
    private static let repoID = "org/repo"
    private static let filename = "m q.gguf"
    private static let hubURL = "https://huggingface.co/org/repo/resolve/main/m%20q.gguf"
    private static let cdnURL = "https://cdn-lfs.example.test/blob/m.gguf?sig=1"
    private static let body = Data((0..<64).map { UInt8($0 % 251) })

    init() throws {
        base = FileManager.default.temporaryDirectory
            .appending(path: "Background engine \(UUID().uuidString)", directoryHint: .isDirectory)
        roots = BackgroundDownloadRoots(storageRoot: base.appending(path: "Shared Models", directoryHint: .isDirectory),
                                        appFolder: nil)
        store = BackgroundDownloadStore(directory: base.appending(path: "Background downloads",
                                                                  directoryHint: .isDirectory))
        try FileManager.default.createDirectory(at: roots.storageRoot, withIntermediateDirectories: true)
        hub.reset()
        hub.route("HEAD \(Self.hubURL)", status: 302, headers: ["Location": Self.cdnURL])
        hub.route("HEAD \(Self.cdnURL)", status: 200,
                  headers: ["Content-Length": "\(Self.body.count)", "x-linked-size": "\(Self.body.count)"])
        let entries: [[String: Any]] = [["type": "file", "path": Self.filename, "size": Self.body.count,
                                         "lfs": ["oid": Self.sha256(Self.body), "size": Self.body.count]]]
        hub.route("POST https://huggingface.co/api/models/org/repo/paths-info/main", status: 200,
                  body: try JSONSerialization.data(withJSONObject: entries))
    }

    deinit {
        try? FileManager.default.removeItem(at: base)
    }

    // MARK: Fixtures

    private static let stubSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [BackgroundHubStub.self]
        return URLSession(configuration: configuration)
    }()

    private func engine() -> BackgroundModelDownloads {
        let roots = roots
        let engine = BackgroundModelDownloads(
            store: store, roots: { roots }, fallbackRoots: { [] },
            makeTransfer: {
                HubFileTransfer(session: Self.stubSession, auth: HubTokenAuth(), freeSpace: { _ in nil },
                                retryDelay: { _ in .zero })
            },
            completionQueue: .global(),
            makeSession: { [session] _ in session })
        engine.setObserver { [updates] in updates.append($0) }
        return engine
    }

    private static func sha256(_ data: Data) -> String {
        FileIntegrity.hex(SHA256.hash(data: data))
    }

    private static func model() throws -> Model {
        let entry = CatalogEntry(id: "background_test", repoID: repoID, displayName: "Background test",
                                 modelCategory: .text, weightFormat: .gguf, approximateSizeMB: 1,
                                 isUncensored: false, ggufFilename: filename, numLayers: 24, kvHeads: 2, headDim: 64,
                                 maxContextLength: nil)
        return try #require(entry.decodedModel())
    }

    private var destination: URL {
        roots.storageRoot.appending(path: "models/org/repo/\(Self.filename)")
    }

    private var partial: URL { HubFileTransfer.partialURL(for: destination) }

    private var key: String { "gguf:\(Self.repoID)/\(Self.filename)" }

    /// A temp file as the session hands it to `didFinishDownloadingTo`.
    private func delivered(_ data: Data) throws -> URL {
        let temp = base.appending(path: "CFNetworkDownload_\(UUID().uuidString).tmp")
        try data.write(to: temp)
        return temp
    }

    private func response(_ status: Int, etag: String? = "\"e1\"") throws -> HTTPURLResponse {
        let url = try #require(URL(string: Self.cdnURL))
        return try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                            headerFields: etag.map { ["ETag": $0] } ?? [:]))
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<400 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(condition())
    }

    // MARK: Start

    @Test func aChipThatRunsNoGGUFStartsNoTransfer() async throws {
        let engine = engine()
        let model = try Self.model()
        await GGUFChipSupport.$isAvailableOverride.withValue(false) {
            await #expect(throws: UnsupportedGGUFChipError()) {
                try await engine.start(model, allowsCellular: false)
            }
        }
        #expect(engine.summary(key) == nil)
    }

    @Test func startResolvesTheCDNInTheForegroundAndSendsNoToken() async throws {
        let engine = engine()
        let outcome = try await engine.start(try Self.model(), allowsCellular: false)

        #expect(outcome == .started)
        let started = try #require(session.started.first)
        #expect(started.key == key)
        #expect(started.request?.url?.absoluteString == Self.cdnURL)
        #expect(started.request?.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(started.request?.value(forHTTPHeaderField: "Range") == nil)
        #expect(started.request?.allowsExpensiveNetworkAccess == false)
        #expect(started.request?.allowsConstrainedNetworkAccess == false)
        let hubHead = try #require(hub.received("HEAD \(Self.hubURL)").first)
        #expect(hubHead.value(forHTTPHeaderField: "Authorization") == "Bearer hub-token")
        #expect(hub.received("HEAD \(Self.cdnURL)").allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == nil })

        let ticket = try #require(store.loadAll().first)
        #expect(ticket.relativePath == "models/org/repo/\(Self.filename)")
        #expect(ticket.sha256 == Self.sha256(Self.body))
        #expect(ticket.expectedSize == Int64(Self.body.count))
    }

    @Test func aPartialOnDiskIsContinuedWithARangeAndItsETag() async throws {
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Self.body.prefix(10).write(to: partial)
        HubFileTransfer.setValidator("\"e1\"", of: partial)

        _ = try await engine().start(try Self.model(), allowsCellular: true)

        let request = try #require(session.started.first?.request)
        #expect(request.value(forHTTPHeaderField: "Range") == "bytes=10-")
        #expect(request.value(forHTTPHeaderField: "If-Range") == "\"e1\"")
        #expect(request.allowsExpensiveNetworkAccess)
    }

    // MARK: Finish

    @Test func aRangeReplyIsJoinedVerifiedAndMovedIntoPlace() async throws {
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Self.body.prefix(10).write(to: partial)
        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)

        engine.transferFinished(key: key, location: try delivered(Self.body.dropFirst(10)), response: try response(206))

        try await waitUntil { updates.finished == [destination.storagePath] }
        #expect(try Data(contentsOf: destination) == Self.body)
        #expect(ModelDownloads.verifiedSHA256(of: destination) == Self.sha256(Self.body))
        #expect(engine.ticket(key) == nil)
        #expect(store.loadAll().isEmpty)
    }

    @Test func aBodyThatFailsItsChecksumIsDeletedAndReported() async throws {
        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)
        var corrupt = Self.body
        corrupt[0] ^= 0xFF

        engine.transferFinished(key: key, location: try delivered(corrupt), response: try response(200))

        try await waitUntil { updates.failures == 1 }
        #expect(!FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)))
        #expect(!FileManager.default.fileExists(atPath: partial.path(percentEncoded: false)))
        #expect(engine.ticket(key) == nil)
    }

    @Test func anExpiredSignedURLIsResolvedAgainOnce() async throws {
        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)

        engine.transferFinished(key: key, location: try delivered(Data()), response: try response(403, etag: nil))
        try await waitUntil { session.started.count == 2 }
        engine.transferFinished(key: key, location: try delivered(Data()), response: try response(403, etag: nil))

        try await waitUntil { updates.failures == 1 }
        #expect(session.started.count == 2)
    }

    // MARK: Pause, resume, cancel

    @Test func pauseKeepsResumeDataAndResumeUsesIt() async throws {
        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)
        engine.transferWrote(key: key, bytes: 20, expected: 64)
        session.pauseData = Data("resume".utf8)

        await engine.pause(key)

        #expect(engine.ticket(key)?.stage == .paused)
        #expect(store.resumeData(for: key) == Data("resume".utf8))
        #expect(updates.lastPaused == 20)
        // A paused transfer holds the file: the foreground path and deletes must not touch it.
        #expect(throws: ModelFilesInUseError.self) {
            try ModelDownloads.whileNotDownloading(self.destination, backgroundEngine: engine) {}
        }

        try await engine.resume(key)
        #expect(session.started.last?.resumeData == Data("resume".utf8))
        #expect(engine.ticket(key)?.stage == .transferring)
        #expect(store.resumeData(for: key) == nil)
    }

    @Test func aResumedTransferFromOffsetZeroFinishesItsRangeReply() async throws {
        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)
        session.pauseData = Data("resume".utf8)
        await engine.pause(key)
        try await engine.resume(key)

        // A task resumed from resume data ends with the 206 of its last request but holds the body from offset 0.
        engine.transferFinished(key: key, location: try delivered(Self.body), response: try response(206))

        try await waitUntil { updates.finished == [destination.storagePath] }
        #expect(try Data(contentsOf: destination) == Self.body)
    }

    @Test func turningOnMobileDataRestartsFromThePartialInsteadOfTheResumeData() async throws {
        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)
        session.pauseData = Data("resume".utf8)
        await engine.pause(key)

        try await engine.resume(key, allowsCellular: true)

        let last = try #require(session.started.last)
        #expect(last.resumeData == nil)
        #expect(last.request?.allowsExpensiveNetworkAccess == true)
        #expect(store.resumeData(for: key) == nil)
        #expect(engine.ticket(key)?.allowsCellular == true)
    }

    @Test func anUnchangedMobileDataSettingKeepsTheResumeData() async throws {
        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)
        session.pauseData = Data("resume".utf8)
        await engine.pause(key)

        try await engine.resume(key, allowsCellular: false)

        #expect(session.started.last?.resumeData == Data("resume".utf8))
    }

    @Test func refusedResumeDataFallsBackToARangeFromThePartial() async throws {
        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)
        session.pauseData = Data("resume".utf8)
        await engine.pause(key)
        try await engine.resume(key)
        try Self.body.prefix(16).write(to: partial)

        engine.transferFailed(key: key, error: URLError(.cannotDecodeContentData), resumeData: nil)

        try await waitUntil { session.started.count == 3 }
        #expect(session.started.last?.request?.value(forHTTPHeaderField: "Range") == "bytes=16-")
        #expect(engine.ticket(key)?.baseOffset == 16)
    }

    @Test func cancelDeletesTheTicketResumeDataAndPartial() async throws {
        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)
        try Self.body.prefix(8).write(to: partial)
        store.saveResumeData(Data([1]), for: key)

        engine.cancel(key)

        #expect(session.cancelled == [key])
        #expect(engine.ticket(key) == nil)
        #expect(store.loadAll().isEmpty)
        #expect(store.resumeData(for: key) == nil)
        #expect(!FileManager.default.fileExists(atPath: partial.path(percentEncoded: false)))
        #expect(updates.cancelled == 1)
        try ModelDownloads.whileNotDownloading(destination, backgroundEngine: engine) {}
    }

    // MARK: Relaunch

    @Test func aForceQuitWithResumeDataShowsThePausedDownload() async throws {
        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)

        engine.transferFailed(key: key, error: URLError(.cancelled), resumeData: Data("left".utf8))

        #expect(engine.ticket(key)?.stage == .paused)
        #expect(store.resumeData(for: key) == Data("left".utf8))
        #expect(updates.lastPaused == 0)
    }

    @Test func aRelaunchPausesOrphansAndFinishesMergedFiles() async throws {
        let first = engine()
        _ = try await first.start(try Self.model(), allowsCellular: false)
        session.active = []

        let relaunched = engine()
        await relaunched.reattach()
        #expect(relaunched.ticket(key)?.stage == .paused)

        try Self.body.write(to: partial)
        var merged = try #require(relaunched.ticket(key))
        merged.stage = .merged
        store.save(merged)
        let again = engine()
        await again.reattach()

        #expect(try Data(contentsOf: destination) == Self.body)
        #expect(again.ticket(key) == nil)
    }

    @Test func eventsCompletionRunsOnceTheSessionDeliveredItsEvents() async throws {
        let engine = engine()
        let calls = Mutex(0)
        engine.transferEventsDelivered()
        await withCheckedContinuation { continuation in
            engine.handleEvents {
                calls.withLock { $0 += 1 }
                continuation.resume()
            }
        }
        #expect(calls.withLock { $0 } == 1)
    }

    // MARK: Redirect

    @Test func theRedirectIsResolvedWithTheTokenOnlyOnTheHubHost() async throws {
        let transfer = HubFileTransfer(session: Self.stubSession, auth: HubTokenAuth(), freeSpace: { _ in nil },
                                       retryDelay: { _ in .zero })
        let location = try await transfer.resolvedLocation(of: try #require(URL(string: Self.hubURL)),
                                                           repoID: Self.repoID, path: Self.filename)
        #expect(location.absoluteString == Self.cdnURL)
        #expect(hub.received("HEAD \(Self.cdnURL)").isEmpty)
    }
}
