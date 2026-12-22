import Foundation
import Testing
@testable import TonamoxCore

/// A split GGUF as one background download group, against a fake session and a stubbed Hugging Face.
@Suite(.serialized)
final class BackgroundSplitDownloadsTests {
    private static let repo = "org/split"
    private static let key = "gguf:org/split/m-00001-of-00002.gguf"
    private static let parts = ["m-00001-of-00002.gguf", "m-00002-of-00002.gguf"]
    private static let bodies = [Data(repeating: 1, count: 40), Data(repeating: 2, count: 24)]

    private let base: URL
    private let roots: BackgroundDownloadRoots
    private let store: BackgroundDownloadStore
    private let hub = SplitHubStub.routes
    private let session = FakeBackgroundSession()
    private let updates = UpdateLog()

    init() throws {
        base = FileManager.default.temporaryDirectory
            .appending(path: "Background split \(UUID().uuidString)", directoryHint: .isDirectory)
        roots = BackgroundDownloadRoots(storageRoot: base.appending(path: "Shared Models", directoryHint: .isDirectory),
                                        appFolder: base.appending(path: "App Folder", directoryHint: .isDirectory))
        store = BackgroundDownloadStore(directory: base.appending(path: "Background downloads",
                                                                  directoryHint: .isDirectory))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        hub.reset()
        for (name, body) in zip(Self.parts, Self.bodies) {
            hub.route("HEAD https://huggingface.co/org/split/resolve/main/\(name)", status: 200,
                      headers: ["Content-Length": "\(body.count)", "x-linked-size": "\(body.count)"])
        }
        hub.route("POST https://huggingface.co/api/models/org/split/paths-info/main", status: 200, body: Data("[]".utf8))
    }

    deinit { try? FileManager.default.removeItem(at: base) }

    // MARK: Fixtures

    private static let stubSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SplitHubStub.self]
        return URLSession(configuration: configuration)
    }()

    private var folder: URL {
        (roots.appFolder ?? roots.storageRoot).appending(path: "org", directoryHint: .isDirectory)
    }

    private func part(_ index: Int) -> URL {
        folder.appending(path: Self.parts[index], directoryHint: .notDirectory)
    }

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

    private static func model() throws -> Model {
        let entry = CatalogEntry(id: "split_background", repoID: repo, displayName: "Split", modelCategory: .text,
                                 weightFormat: .gguf, approximateSizeMB: 1, isUncensored: false,
                                 ggufFilename: parts[0], numLayers: 24, kvHeads: 2, headDim: 64,
                                 maxContextLength: nil)
        return try #require(entry.decodedModel())
    }

    private func member(_ index: Int) -> String {
        BackgroundDownloadGroup.memberKey(group: Self.key, path: Self.parts[index])
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    }

    private var names: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []).sorted()
    }

    private func finish(_ index: Int, in engine: BackgroundModelDownloads) async throws {
        let temp = base.appending(path: "CFNetworkDownload_\(UUID().uuidString).tmp")
        try Self.bodies[index].write(to: temp)
        let url = try #require(URL(string: "https://cdn-lfs.example.test/\(Self.parts[index])"))
        let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                                    headerFields: nil))
        engine.transferFinished(key: member(index), location: temp, response: response)
        try await waitUntil { exists(part(index)) && engine.ticket(member(index)) == nil }
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<400 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(condition())
    }

    /// The files a snapshot's group would leave: the owner marker and `.complete`.
    private var strayMarkers: [String] { names.filter { !$0.hasPrefix("m-") } }

    // MARK: Tests

    @Test func aSplitIsOneGroupWithATaskPerPart() async throws {
        let engine = engine()
        #expect(try await engine.start(try Self.model(), allowsCellular: false) == .started)
        #expect(session.started.map(\.key) == [member(0), member(1)])
        #expect(engine.downloadKeys == [Self.key])
        #expect(engine.summary(Self.key)?.totalBytes == 64)
        #expect(store.loadAll().allSatisfy { $0.rootKind == .appFolder && $0.format == "GGUF" })
        #expect(names == Self.parts.map { $0 + ".partial" })
        #expect(AppFolderLayout.origin(of: HubFileTransfer.partialURL(for: part(1))) == Self.repo)
        #expect(try await engine.start(try Self.model(), allowsCellular: false) == .alreadyRunning)
    }

    @Test func notFinishedAfterTheFirstPart() async throws {
        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)
        try await finish(0, in: engine)
        #expect(updates.finished.isEmpty)
        #expect(engine.summary(Self.key)?.doneBytes == 40)
        #expect(!DownloadedModels.isInstalled(at: part(0)))
    }

    @Test func finishesWithPartOneURLAndNoCompleteMarker() async throws {
        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)
        try await finish(1, in: engine)
        try await finish(0, in: engine)
        try await waitUntil { updates.finished == [part(0).storagePath] }
        #expect(names == Self.parts)
        #expect(strayMarkers.isEmpty)
        #expect(store.loadGroups().isEmpty)
        #expect(AppFolderLayout.origin(of: part(1)) == Self.repo)
    }

    @Test func aPartInPlaceIsNotFetchedAgain() async throws {
        try Self.bodies[0].write(to: part(0))
        AppFolderLayout.markOrigin(Self.repo, on: part(0))
        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)
        #expect(session.started.map(\.key) == [member(1)])
        #expect(engine.summary(Self.key)?.doneBytes == 40)
    }

    @Test func cancelKeepsPartsThatWereAlreadyThere() async throws {
        try Self.bodies[0].write(to: part(0))
        AppFolderLayout.markOrigin(Self.repo, on: part(0))
        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)
        engine.cancel(Self.key)
        #expect(names == [Self.parts[0]])
        #expect(updates.cancelled == 1)
    }

    @Test func cancelRemovesPartsTheDownloadFinishedEvenAfterAResume() async throws {
        try Self.bodies[0].write(to: part(0))
        AppFolderLayout.markOrigin(Self.repo, on: part(0))
        let other = folder.appending(path: "other.gguf")
        try Data("x".utf8).write(to: other)
        let engine = engine()
        // The list the app saved when the download first started, before it fetched part 1.
        _ = try await engine.start(try Self.model(), allowsCellular: false, keptFiles: [])
        engine.cancel(Self.key)
        #expect(names == ["other.gguf"])
    }

    @Test func cancelKeepsAnOlderPartItHadNotReplaced() async throws {
        let older = Data(repeating: 9, count: 55)
        try older.write(to: part(0))
        AppFolderLayout.markOrigin(Self.repo, on: part(0))
        let first = engine()
        _ = try await first.start(try Self.model(), allowsCellular: false, keptFiles: [Self.parts[0]])
        #expect(session.started.map(\.key) == [member(0), member(1)])
        first.cancel(Self.key)
        #expect(names == [Self.parts[0]])
        #expect(try Data(contentsOf: part(0)) == older)

        let second = engine()
        _ = try await second.start(try Self.model(), allowsCellular: false, keptFiles: [Self.parts[0]])
        try await finish(0, in: second)
        second.cancel(Self.key)
        #expect(names.isEmpty)
    }

    @Test func aStartNeverReplacesAWholeModelWithAPartsName() async throws {
        let whole = try Qwen4Fixture.part(tensors: [("output.weight", 32)]).bytes + Data(count: 32)
        try whole.write(to: part(1))
        let engine = engine()
        await #expect(throws: ModelDownloadError.self) {
            _ = try await engine.start(try Self.model(), allowsCellular: false)
        }
        #expect(session.started.isEmpty)
        #expect(try Data(contentsOf: part(1)) == whole)
        #expect(engine.summary(Self.key) == nil)
    }

    @Test func aFailureKeepsThePartsAndWritesNoMarker() async throws {
        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)
        try await finish(0, in: engine)
        engine.failGroup(Self.key, ModelDownloadError.notFound(repoID: Self.repo, path: ""))
        #expect(names == [Self.parts[0], Self.parts[1] + ".partial"])
        #expect(updates.failures == 1)
    }

    @Test func anotherModelInTheFolderIsNotBusy() async throws {
        let engine = engine()
        _ = try await engine.start(try Self.model(), allowsCellular: false)
        try await finish(0, in: engine)
        #expect(!engine.isBusy(folder.appending(path: "other.gguf")))
        #expect(engine.isBusy(part(0)), "a finished part still belongs to the running download")
        #expect(engine.isBusy(part(1)))
    }

    @Test func reattachFinishesAGroupWithNoTickets() async throws {
        _ = try await engine().start(try Self.model(), allowsCellular: false)
        for index in Self.parts.indices {
            try Self.bodies[index].write(to: part(index))
            try FileManager.default.removeItem(at: HubFileTransfer.partialURL(for: part(index)))
        }
        for ticket in store.loadAll() {
            store.remove(ticket.fileKey)
        }

        await engine().reattach()

        #expect(updates.finished == [part(0).storagePath])
        #expect(strayMarkers.isEmpty)
        #expect(store.loadGroups().isEmpty)
    }

    @Test func aRelaunchAfterTheFirstPartResumesOnlyTheSecond() async throws {
        let earlier = engine()
        _ = try await earlier.start(try Self.model(), allowsCellular: false)
        try await finish(0, in: earlier)

        session.active = []
        let relaunched = engine()
        await relaunched.reattach()
        #expect(updates.finished.isEmpty)
        #expect(relaunched.summary(Self.key)?.stage == .paused)
        #expect(throws: ModelFilesInUseError.self) {
            try ModelDownloads.whileNotDownloading(part(0), backgroundEngine: relaunched) {}
        }

        #expect(try await relaunched.start(try Self.model(), allowsCellular: false) == .started)
        #expect(session.started.map(\.key) == [member(0), member(1), member(1)])
        try await finish(1, in: relaunched)
        try await waitUntil { updates.finished == [part(0).storagePath] }
        #expect(names == Self.parts)
    }

    @Test func aCancelAfterARelaunchStillKnowsWhichPartsWereThere() async throws {
        try Self.bodies[0].write(to: part(0))
        AppFolderLayout.markOrigin(Self.repo, on: part(0))
        _ = try await engine().start(try Self.model(), allowsCellular: false)
        session.active = []
        let relaunched = engine()
        await relaunched.reattach()
        relaunched.cancel(Self.key)
        #expect(names == [Self.parts[0]])
        #expect(store.loadGroups().isEmpty && store.loadAll().isEmpty)
    }

    @Test func oldMLXGroupJSONStillDecodes() throws {
        let json = #"""
            {"groupKey":"mlx:org/m","modelID":"m","displayName":"M","format":"MLX","repoID":"org/m",
             "relativeDirectory":"huggingface/hub/models--org--m/snapshots/main",
             "files":[{"path":"config.json","size":5}]}
            """#
        let group = try JSONDecoder().decode(BackgroundDownloadGroup.self, from: Data(json.utf8))
        #expect(!group.isSplitGGUF)
        #expect(group.keptFiles == nil)
        #expect(try group.directory(in: roots).storagePath.hasPrefix(roots.storageRoot.storagePath))
        #expect(group.writtenPaths(in: roots) == [try group.directory(in: roots).storagePath])
    }
}
