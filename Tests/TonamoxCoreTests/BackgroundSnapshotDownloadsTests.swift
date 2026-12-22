import CryptoKit
import Foundation
import Testing
@testable import TonamoxCore

/// MLX snapshots as one background download group, against a fake session and a stubbed Hugging Face.
@Suite(.serialized)
final class BackgroundSnapshotDownloadsTests {
    private let base: URL
    private let roots: BackgroundDownloadRoots
    private let store: BackgroundDownloadStore
    private let hub = SnapshotHubStub.routes
    private let session = FakeBackgroundSession()
    private let updates = UpdateLog()
    private static let repoID = "org/mlx"
    private static let groupKey = "mlx:org/mlx"
    private static let config = Data(#"{"model_type":"test"}"#.utf8)
    private static let weights = Data((0..<64).map { UInt8($0 % 251) })
    private static var total: Int64 { Int64(config.count + weights.count) }

    init() throws {
        base = FileManager.default.temporaryDirectory
            .appending(path: "Background snapshot \(UUID().uuidString)", directoryHint: .isDirectory)
        roots = BackgroundDownloadRoots(storageRoot: base.appending(path: "Shared Models", directoryHint: .isDirectory),
                                        appFolder: base.appending(path: "App Folder", directoryHint: .isDirectory))
        store = BackgroundDownloadStore(directory: base.appending(path: "Background downloads",
                                                                  directoryHint: .isDirectory))
        try FileManager.default.createDirectory(at: roots.storageRoot, withIntermediateDirectories: true)
        hub.reset()
        for name in ["config.json", "model.safetensors"] {
            hub.route("HEAD https://huggingface.co/org/mlx/resolve/main/\(name)", status: 302,
                      headers: ["Location": Self.cdnURL(name)])
        }
        let entries: [[String: Any]] = [
            ["type": "file", "path": ".gitattributes", "size": 5],
            ["type": "file", "path": "README.md", "size": 3],
            ["type": "file", "path": "config.json", "size": Self.config.count],
            ["type": "file", "path": "model.safetensors", "size": Self.weights.count,
             "lfs": ["oid": Self.sha256(Self.weights), "size": Self.weights.count]],
        ]
        hub.route("GET https://huggingface.co/api/models/org/mlx/tree/main", status: 200,
                  body: try JSONSerialization.data(withJSONObject: entries))
    }

    deinit {
        try? FileManager.default.removeItem(at: base)
    }

    // MARK: Fixtures

    private static let stubSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SnapshotHubStub.self]
        return URLSession(configuration: configuration)
    }()

    private static func cdnURL(_ name: String) -> String {
        "https://cdn-lfs.example.test/blob/\(name)?sig=1"
    }

    private func engine(owner: String = BackgroundDownloadMarker.currentOwner) -> BackgroundModelDownloads {
        let roots = roots
        let engine = BackgroundModelDownloads(
            store: store, roots: { roots }, fallbackRoots: { [] },
            makeTransfer: {
                HubFileTransfer(session: Self.stubSession, auth: HubTokenAuth(), freeSpace: { _ in nil },
                                retryDelay: { _ in .zero })
            },
            completionQueue: .global(),
            markerOwner: owner,
            makeSession: { [session] _ in session })
        engine.setObserver { [updates] in updates.append($0) }
        return engine
    }

    private static func sha256(_ data: Data) -> String {
        FileIntegrity.hex(SHA256.hash(data: data))
    }

    private static func model() throws -> Model {
        let entry = CatalogEntry(id: "snapshot_test", repoID: repoID, displayName: "Snapshot test",
                                 modelCategory: .text, weightFormat: .mlx, approximateSizeMB: 1,
                                 isUncensored: false, ggufFilename: nil, numLayers: 24, kvHeads: 2, headDim: 64,
                                 maxContextLength: nil)
        return try #require(entry.decodedModel())
    }

    private var directory: URL {
        ModelDownloads.snapshotDirectory(repoID: Self.repoID, root: roots.storageRoot)
    }

    private var completeMarker: URL {
        directory.appending(path: ModelDownloads.completeMarker, directoryHint: .notDirectory)
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    }

    private func member(_ name: String) -> String {
        BackgroundDownloadGroup.memberKey(group: Self.groupKey, path: name)
    }

    private func delivered(_ data: Data) throws -> URL {
        let temp = base.appending(path: "CFNetworkDownload_\(UUID().uuidString).tmp")
        try data.write(to: temp)
        return temp
    }

    private func response(_ status: Int, for name: String) throws -> HTTPURLResponse {
        let url = try #require(URL(string: Self.cdnURL(name)))
        return try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                            headerFields: ["ETag": "\"\(name)\""]))
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<400 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(condition())
    }

    private var lastGroupUpdate: BackgroundDownloadUpdate.Status? {
        updates.all.last { $0.fileKey == Self.groupKey }?.phase
    }

    // MARK: Start

    @Test func aSnapshotStartsOneTokenlessTaskPerFileUnderOneGroup() async throws {
        let engine = engine()
        let outcome = try await engine.start(try Self.model(), allowsCellular: false)

        #expect(outcome == .started)
        #expect(Set(session.started.map(\.key)) == [member("config.json"), member("model.safetensors")])
        for begun in session.started {
            #expect(begun.request?.value(forHTTPHeaderField: "Authorization") == nil)
            #expect(begun.request?.url?.host() == "cdn-lfs.example.test")
            #expect(begun.request?.allowsExpensiveNetworkAccess == false)
        }
        let tickets = store.loadAll()
        #expect(tickets.count == 2)
        #expect(tickets.allSatisfy { $0.groupKey == Self.groupKey && $0.rootKind == .storageRoot })
        #expect(tickets.first { $0.relativePath.hasSuffix("model.safetensors") }?.sha256 == Self.sha256(Self.weights))
        #expect(store.loadGroups().map(\.groupKey) == [Self.groupKey])
        #expect(BackgroundDownloadMarker.owner(of: directory) == BackgroundDownloadMarker.currentOwner)
        #expect(!exists(completeMarker))
        #expect(engine.downloadKeys == [Self.groupKey])
    }

    @Test func mobileDataIsAllowedOnEveryFileWhenTheSettingIsOn() async throws {
        _ = try await engine().start(try Self.model(), allowsCellular: true)

        #expect(session.started.count == 2)
        #expect(session.started.allSatisfy { $0.request?.allowsExpensiveNetworkAccess == true })
        #expect(session.started.allSatisfy { $0.request?.allowsConstrainedNetworkAccess == false })
    }

    @Test func aFileAlreadyInPlaceIsNotFetchedAgainButCountsAsDone() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.config.write(to: directory.appending(path: "config.json"))

        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)

        #expect(session.started.map(\.key) == [member("model.safetensors")])
        engine.transferWrote(key: member("model.safetensors"), bytes: 10, expected: 64)
        let expected = ProgressReading(kind: "transferring", done: Int64(Self.config.count) + 10, total: Self.total)
        #expect(lastGroupUpdate?.reading == expected)
    }

    // MARK: Progress

    @Test func progressIsTheSumOfEveryFileUnderTheGroupKey() async throws {
        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)

        engine.transferWrote(key: member("config.json"), bytes: 5, expected: Int64(Self.config.count))
        engine.transferWrote(key: member("model.safetensors"), bytes: 30, expected: 64)

        let last = try #require(updates.all.last)
        #expect(last.fileKey == Self.groupKey)
        #expect(last.format == "MLX")
        #expect(last.displayName == "Snapshot test")
        #expect(last.phase.reading == ProgressReading(kind: "transferring", done: 35, total: Self.total))
        #expect(engine.summary(Self.groupKey) ==
                BackgroundDownloadSummary(stage: .transferring, doneBytes: 35, totalBytes: Self.total))
        #expect(updates.all.allSatisfy { $0.fileKey == Self.groupKey })

        engine.transferWaiting(key: member("config.json"))
        #expect(lastGroupUpdate?.reading == ProgressReading(kind: "waitingForNetwork", done: 35, total: Self.total))
    }

    // MARK: Finish

    @Test func theSnapshotIsMarkedCompleteOnlyAfterTheLastFileFinalizes() async throws {
        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)
        let configFile = directory.appending(path: "config.json")

        engine.transferFinished(key: member("config.json"), location: try delivered(Self.config),
                                response: try response(200, for: "config.json"))
        try await waitUntil { exists(configFile) && engine.ticket(member("config.json")) == nil }
        #expect(!exists(completeMarker))
        #expect(updates.finished.isEmpty)
        #expect(BackgroundDownloadMarker.owner(of: directory) != nil)
        #expect(engine.summary(Self.groupKey) != nil)

        engine.transferFinished(key: member("model.safetensors"), location: try delivered(Self.weights),
                                response: try response(200, for: "model.safetensors"))
        try await waitUntil { updates.finished == [directory.storagePath] }
        #expect(exists(completeMarker))
        #expect(BackgroundDownloadMarker.owner(of: directory) == nil)
        #expect(ModelDownloads.verifiedSHA256(of: directory.appending(path: "model.safetensors"))
                == Self.sha256(Self.weights))
        #expect(store.loadAll().isEmpty)
        #expect(store.loadGroups().isEmpty)
        #expect(engine.summary(Self.groupKey) == nil)
        try ModelDownloads.whileNotDownloading(directory, backgroundEngine: engine) {}
    }

    @Test func aFileFailingItsChecksumFailsTheGroupAndStopsTheOtherFiles() async throws {
        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)
        var corrupt = Self.weights
        corrupt[0] ^= 0xFF

        engine.transferFinished(key: member("model.safetensors"), location: try delivered(corrupt),
                                response: try response(200, for: "model.safetensors"))

        try await waitUntil { updates.failures == 1 }
        #expect(updates.all.last?.fileKey == Self.groupKey)
        #expect(session.cancelled.contains(member("config.json")))
        #expect(store.loadAll().isEmpty)
        #expect(store.loadGroups().isEmpty)
        #expect(!exists(completeMarker))
        #expect(BackgroundDownloadMarker.owner(of: directory) == nil)
    }

    // MARK: Pause, resume, cancel

    @Test func pauseAndResumeActOnEveryFileOfTheGroup() async throws {
        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)
        engine.transferWrote(key: member("model.safetensors"), bytes: 20, expected: 64)
        session.pauseData = Data("resume".utf8)

        await engine.pause(Self.groupKey)

        #expect(store.loadAll().allSatisfy { $0.stage == .paused })
        #expect(store.resumeData(for: member("config.json")) == Data("resume".utf8))
        #expect(store.resumeData(for: member("model.safetensors")) == Data("resume".utf8))
        #expect(lastGroupUpdate?.reading == ProgressReading(kind: "paused", done: 20, total: Self.total))
        #expect(engine.summary(Self.groupKey)?.stage == .paused)
        // The marker belongs to this process, so only the engine's own tickets make the folder busy.
        #expect(throws: ModelFilesInUseError.self) {
            try ModelDownloads.whileNotDownloading(self.directory, backgroundEngine: engine) {}
        }

        try await engine.resume(Self.groupKey)

        #expect(session.started.suffix(2).allSatisfy { $0.resumeData == Data("resume".utf8) })
        #expect(engine.summary(Self.groupKey)?.stage == .transferring)
    }

    @Test func cancelStopsEveryFileAndRemovesWhatTheGroupWrote() async throws {
        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)
        let configFile = directory.appending(path: "config.json")
        engine.transferFinished(key: member("config.json"), location: try delivered(Self.config),
                                response: try response(200, for: "config.json"))
        try await waitUntil { exists(configFile) && engine.ticket(member("config.json")) == nil }
        let weightsPartial = HubFileTransfer.partialURL(for: directory.appending(path: "model.safetensors"))
        try Self.weights.prefix(8).write(to: weightsPartial)

        engine.cancel(Self.groupKey)

        #expect(session.cancelled.contains(member("model.safetensors")))
        #expect(store.loadAll().isEmpty)
        #expect(store.loadGroups().isEmpty)
        #expect(!exists(configFile))
        #expect(!exists(weightsPartial))
        #expect(BackgroundDownloadMarker.owner(of: directory) == nil)
        #expect(updates.cancelled == 1)
        #expect(updates.all.last?.fileKey == Self.groupKey)
        #expect(engine.downloadKeys.isEmpty)
    }

    @Test func aCancelWhileTheFilesAreStillLaunchingStartsNoFurtherTask() async throws {
        let engine = engine()
        session.onBegin = { [session] _ in
            session.onBegin = nil
            engine.cancel(Self.groupKey)
        }

        _ = try await engine.start(try Self.model(), allowsCellular: false)

        #expect(session.started.count == 1)
        #expect(store.loadAll().isEmpty)
        #expect(store.loadGroups().isEmpty)
        #expect(engine.downloadKeys.isEmpty)
        #expect(engine.tickets.isEmpty)
        #expect(updates.cancelled == 1)
    }

    @Test func aPauseWhileTheFilesAreStillLaunchingHoldsEveryFile() async throws {
        let engine = engine()
        session.onBegin = { [session] _ in
            session.onBegin = nil
            let paused = DispatchSemaphore(value: 0)
            Task {
                await engine.pause(Self.groupKey)
                paused.signal()
            }
            paused.wait()
        }

        _ = try await engine.start(try Self.model(), allowsCellular: false)

        #expect(session.started.count == 1)
        #expect(engine.tickets.count == 2)
        #expect(engine.tickets.allSatisfy { $0.stage == .paused })
        #expect(engine.summary(Self.groupKey)?.stage == .paused)

        try await engine.resume(Self.groupKey)

        #expect(session.started.count == 3)
        #expect(engine.summary(Self.groupKey)?.stage == .transferring)
    }

    // MARK: Relaunch

    @Test func aRelaunchReattachesTheGroupAndReplaysItOnce() async throws {
        _ = try await engine().start(try Self.model(), allowsCellular: false)
        session.active = []

        let relaunched = engine()
        await relaunched.reattach()

        #expect(relaunched.summary(Self.groupKey)?.stage == .paused)
        let replay = UpdateLog()
        relaunched.setObserver { replay.append($0) }
        #expect(replay.all.map(\.fileKey) == [Self.groupKey])
        #expect(relaunched.downloadKeys == [Self.groupKey])
    }

    @Test func aRelaunchCompletesAGroupWhoseLastFileWasAlreadyMovedIntoPlace() async throws {
        let first = engine()
        _ = try await first.start(try Self.model(), allowsCellular: false)
        try Self.config.write(to: directory.appending(path: "config.json"))
        try Self.weights.write(to: directory.appending(path: "model.safetensors"))
        for ticket in store.loadAll() {
            store.remove(ticket.fileKey)
        }

        let relaunched = engine()
        await relaunched.reattach()

        #expect(exists(completeMarker))
        #expect(store.loadGroups().isEmpty)
        #expect(BackgroundDownloadMarker.owner(of: directory) == nil)
    }

    @Test func aRelaunchAfterAFileWasMovedIntoPlaceButBeforeItsTicketWentKeepsTheGroupRunning() async throws {
        _ = try await engine().start(try Self.model(), allowsCellular: false)
        try Self.config.write(to: directory.appending(path: "config.json"))
        var merged = try #require(store.loadAll().first { $0.fileKey == member("config.json") })
        merged.stage = .merged
        store.save(merged)

        let relaunched = engine()
        await relaunched.reattach()

        #expect(updates.failures == 0)
        #expect(relaunched.ticket(member("config.json")) == nil)
        #expect(relaunched.summary(Self.groupKey)?.stage == .transferring)
        #expect(!session.cancelled.contains(member("model.safetensors")))
        #expect(!exists(completeMarker))
    }

    // MARK: Shared root

    @Test func aSnapshotAnotherAppDownloadsIsNeitherStartedNorDeleted() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        BackgroundDownloadMarker.mark(directory, owner: "io.example.other-app")

        await #expect(throws: ModelFilesInUseError.self) {
            _ = try await self.engine().start(try Self.model(), allowsCellular: false)
        }
        #expect(session.started.isEmpty)
        #expect(throws: ModelFilesInUseError.self) {
            try ModelDownloads.whileNotDownloading(self.directory, backgroundEngine: nil) {}
        }
        let transfer = HubFileTransfer(session: Self.stubSession, auth: HubTokenAuth(), freeSpace: { _ in nil },
                                       retryDelay: { _ in .zero })
        await #expect(throws: ModelFilesInUseError(name: Self.repoID)) {
            _ = try await ModelDownloads.downloadSnapshot(repoID: Self.repoID, patterns: ModelDownloads.mlxFilePatterns,
                                                          revision: "main", transfer: transfer,
                                                          root: self.roots.storageRoot, progress: { _, _ in })
        }
    }
}
