import CryptoKit
import Foundation
import Testing
@testable import TonamoxCore

/// `ModelDownloads.downloadExtraComponents` against a stubbed Hugging Face: an optional component joins a finished
/// folder without the folder ever reading as unfinished. The root has a space, like Application Support.
@Suite(.serialized)
final class ModelDownloadsExtraComponentsTests: Sendable {
    private let base: URL
    private let root: URL
    private let fallback: URL
    private let hub = ExtraStubProtocol.hub

    private static let folder = "split/compiled"
    private static let revision = "0123abc"
    private static let extra = "VAEEncoder.mlmodelc/"
    private static let files: [(path: String, size: Int)] = [
        ("VAEEncoder.mlmodelc/coremldata.bin", 50),
        ("VAEEncoder.mlmodelc/model.mil", 300),
        ("VAEEncoder.mlmodelc/weights/weight.bin", 700),
    ]

    init() throws {
        base = FileManager.default.temporaryDirectory
            .appending(path: "Extra Components-\(UUID().uuidString)", directoryHint: .isDirectory)
        root = base.appending(path: "root", directoryHint: .isDirectory)
        fallback = base.appending(path: "caches", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: fallback, withIntermediateDirectories: true)
        hub.reset()
    }

    deinit {
        try? FileManager.default.removeItem(at: base)
    }

    // MARK: Fixtures

    private static let stubSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ExtraStubProtocol.self]
        return URLSession(configuration: configuration)
    }()

    private static func payload(_ file: (path: String, size: Int)) -> Data {
        Data((0..<file.size).map { UInt8(($0 + file.path.count) % 251) })
    }

    /// Lists the encoder with its real hashes and serves it; `served` replaces the bytes of the weights.
    private func serveEncoder(_ repoID: String, weights served: Data? = nil) {
        let entries = Self.files.map { file -> [String: Any] in
            let digest = FileIntegrity.hex(SHA256.hash(data: Self.payload(file)))
            return ["type": "file", "path": "\(Self.folder)/\(file.path)", "size": file.size,
                    "lfs": ["size": file.size, "oid": digest] as [String: Any]]
        }
        let vocabulary: [String: Any] = ["type": "file", "path": "\(Self.folder)/vocab.json", "size": 10]
        let listing = (try? JSONSerialization.data(withJSONObject: entries + [vocabulary])) ?? Data()
        hub.serve("api/models/\(repoID)/tree/\(Self.revision)/\(Self.folder)?recursive=true", body: listing)
        for file in Self.files {
            let body = file.path.hasSuffix("weight.bin") ? served ?? Self.payload(file) : Self.payload(file)
            hub.serve("\(repoID)/resolve/\(Self.revision)/\(Self.folder)/\(file.path)", body: body)
        }
    }

    /// A folder `downloadFolder` finished without the encoder.
    private func makeFinishedFolder(_ repoID: String, in root: URL) throws -> URL {
        let directory = ModelDownloads.localFolder(repoID: repoID, folder: Self.folder, root: root)
        try FileManager.default.createDirectory(at: directory.appending(path: "Unet.mlmodelc"),
                                                withIntermediateDirectories: true)
        try Data(count: 10).write(to: directory.appending(path: "vocab.json"))
        let revision = Data(Self.revision.utf8)
        for marker in [ModelDownloads.revisionMarker, ModelDownloads.completeMarker] {
            try revision.write(to: directory.appending(path: marker))
        }
        return directory
    }

    @discardableResult
    private func addEncoder(_ repoID: String, in otherRoot: URL? = nil, freeBytes: Int64? = nil,
                            progress: @escaping @Sendable (Int64, Int64) -> Void = { _, _ in }) async throws -> URL {
        let transfer = HubFileTransfer(session: Self.stubSession, auth: NoDownloadAuth(),
                                       freeSpace: { _ in freeBytes }, retryDelay: { _ in .zero },
                                       progressInterval: .milliseconds(10))
        return try await ModelDownloads.downloadExtraComponents(
            repoID: repoID, revision: Self.revision, folder: Self.folder, include: [Self.extra], transfer: transfer,
            root: otherRoot ?? root, fallbackRoots: [fallback], progress: progress)
    }

    private func exists(_ path: String, in directory: URL) -> Bool {
        FileManager.default.fileExists(atPath: directory.appending(path: path).path(percentEncoded: false))
    }

    private func contents(of path: String, in directory: URL) throws -> Data {
        try Data(contentsOf: directory.appending(path: path))
    }

    /// Finished at its revision, with nothing a loader would mistake for the encoder.
    private func expectUntouched(_ directory: URL, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(ModelDownloads.isFolderComplete(at: directory, revision: Self.revision), sourceLocation: sourceLocation)
        #expect(!exists(Self.extra, in: directory), sourceLocation: sourceLocation)
        #expect(exists("vocab.json", in: directory), sourceLocation: sourceLocation)
    }

    private func expectWholeEncoder(in directory: URL, sourceLocation: SourceLocation = #_sourceLocation) throws {
        for file in Self.files {
            #expect(try contents(of: file.path, in: directory) == Self.payload(file), sourceLocation: sourceLocation)
        }
        #expect(!exists(ModelDownloads.stagingFolder, in: directory), sourceLocation: sourceLocation)
        #expect(ModelDownloads.isFolderComplete(at: directory, revision: Self.revision), sourceLocation: sourceLocation)
    }

    // MARK: Adding

    @Test func theComponentAppearsWholeAndTheFolderStaysComplete() async throws {
        let repo = "stub/extra"
        let directory = try makeFinishedFolder(repo, in: root)
        serveEncoder(repo)
        let seen = ExtraObservations()

        let returned = try await addEncoder(repo) { done, total in
            seen.record(total: total, done: done, isComplete: ModelDownloads.isFolderComplete(at: directory,
                                                                                            revision: Self.revision),
                        hasEncoder: self.exists(Self.extra, in: directory))
        }

        #expect(returned.standardizedFileURL == directory.standardizedFileURL)
        try expectWholeEncoder(in: directory)
        #expect(seen.alwaysComplete)
        #expect(seen.encoderSeenBefore(done: 1050) == false)
        #expect(seen.lastDone == 1050)
        #expect(hub.requests(containing: "vocab.json").isEmpty)
    }

    /// The spelling of an App Group container on an iPhone.
    @Test func theComponentIsAddedUnderAPrivatePrefix() async throws {
        let repo = "stub/extra-private"
        let privateRoot = URL(filePath: "/private" + root.path(percentEncoded: false), directoryHint: .isDirectory)
        let directory = try makeFinishedFolder(repo, in: privateRoot)
        serveEncoder(repo)

        try await addEncoder(repo, in: privateRoot)

        try expectWholeEncoder(in: directory)
    }

    @Test func aComponentAlreadyInPlaceIsNotFetchedAgain() async throws {
        let repo = "stub/extra-twice"
        let directory = try makeFinishedFolder(repo, in: root)
        serveEncoder(repo)
        try await addEncoder(repo)
        let before = hub.requests(containing: "/resolve/").count

        try await addEncoder(repo)

        #expect(hub.requests(containing: "/resolve/").count == before)
        try expectWholeEncoder(in: directory)
    }

    @Test func aDamagedComponentInPlaceIsReplaced() async throws {
        let repo = "stub/extra-damaged"
        let directory = try makeFinishedFolder(repo, in: root)
        serveEncoder(repo)
        try await addEncoder(repo)
        try Data(count: 700).write(to: directory.appending(path: "VAEEncoder.mlmodelc/weights/weight.bin"))
        try FileManager.default.removeItem(at: directory.appending(path: "VAEEncoder.mlmodelc/model.mil"))

        try await addEncoder(repo)

        try expectWholeEncoder(in: directory)
    }

    // MARK: Interruptions

    @Test func aCancelLeavesTheFolderUsableAndTheNextCallContinues() async throws {
        let repo = "stub/extra-cancel"
        let directory = try makeFinishedFolder(repo, in: root)
        serveEncoder(repo)
        let holder = ExtraTaskHolder()
        let task = Task {
            try await self.addEncoder(repo) { done, _ in
                if done > 50 { holder.cancel() }
            }
        }
        holder.hold(task)

        let result = await task.result
        #expect(throws: CancellationError.self) { try result.get() }
        expectUntouched(directory)
        #expect(exists("\(ModelDownloads.stagingFolder)/VAEEncoder.mlmodelc/coremldata.bin", in: directory))

        try await addEncoder(repo)

        #expect(hub.requests(containing: "coremldata.bin").count == 1, "the staged file is kept")
        try expectWholeEncoder(in: directory)
    }

    @Test func aTransferCutHalfwayResumesFromItsPartialFile() async throws {
        let repo = "stub/extra-cut"
        let directory = try makeFinishedFolder(repo, in: root)
        let weights = Self.files[2]
        serveEncoder(repo, weights: Self.payload(weights).prefix(400))

        await #expect(throws: ModelDownloadError.self) { try await self.addEncoder(repo) }
        expectUntouched(directory)
        serveEncoder(repo)
        let before = hub.requests(containing: "weight.bin").count
        try await addEncoder(repo)

        let ranges = hub.requests(containing: "weight.bin").dropFirst(before)
            .compactMap { $0.value(forHTTPHeaderField: "Range") }
        #expect(ranges == ["bytes=400-699"])
        try expectWholeEncoder(in: directory)
    }

    @Test func bytesThatDoNotMatchThePublishedHashNeverReachTheFolder() async throws {
        let repo = "stub/extra-hash"
        let directory = try makeFinishedFolder(repo, in: root)
        serveEncoder(repo, weights: Data(count: 700))

        await #expect(throws: ModelIntegrityError.self) { try await self.addEncoder(repo) }

        expectUntouched(directory)
    }

    @Test func tooLittleSpaceIsRefusedBeforeAnyTransfer() async throws {
        let repo = "stub/extra-space"
        let directory = try makeFinishedFolder(repo, in: root)
        serveEncoder(repo)

        await #expect(throws: ModelDownloadError.insufficientSpace(neededBytes: 1260, availableBytes: 100)) {
            try await self.addEncoder(repo, freeBytes: 100)
        }

        expectUntouched(directory)
        #expect(hub.requests(containing: "/resolve/").isEmpty)
    }

    @Test func anUnfinishedFolderIsRefusedWithoutARequest() async throws {
        let repo = "stub/extra-unfinished"
        let directory = try makeFinishedFolder(repo, in: root)
        try Data("fedcba9".utf8).write(to: directory.appending(path: ModelDownloads.completeMarker))

        await #expect(throws: ModelDownloadError.self) { try await self.addEncoder(repo) }

        #expect(hub.requests(containing: repo).isEmpty)
    }

    // MARK: Fallback root and delete

    @Test func aModelInAFallbackRootGetsTheComponentWhereItIs() async throws {
        let repo = "stub/extra-caches"
        let directory = try makeFinishedFolder(repo, in: fallback)
        serveEncoder(repo)

        let returned = try await addEncoder(repo)

        #expect(returned.standardizedFileURL == directory.standardizedFileURL)
        try expectWholeEncoder(in: directory)
        #expect(!FileManager.default.fileExists(atPath: ModelDownloads.repoFolder(repoID: repo, root: root).path),
                "nothing is left in the storage root, not even the lock's folders")
    }

    @Test func aFallbackRootThatRefusesWritesKeepsItsModel() async throws {
        let repo = "stub/extra-read-only"
        let directory = try makeFinishedFolder(repo, in: fallback)
        serveEncoder(repo)
        let path = directory.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path) }

        await #expect(throws: CocoaError.self) { try await self.addEncoder(repo) }

        expectUntouched(directory)
        #expect(hub.requests(containing: "/resolve/").isEmpty)
    }

    @Test func deletingTheFolderRemovesStagedFilesToo() async throws {
        let repo = "stub/extra-delete"
        let directory = try makeFinishedFolder(repo, in: root)
        serveEncoder(repo, weights: Self.payload(Self.files[2]).prefix(400))
        await #expect(throws: ModelDownloadError.self) { try await self.addEncoder(repo) }
        #expect(exists(ModelDownloads.stagingFolder, in: directory))

        try ModelDownloads.deleteFolder(repoID: repo, folder: Self.folder, root: root)

        #expect(!FileManager.default.fileExists(atPath: ModelDownloads.repoFolder(repoID: repo, root: root).path))
    }
}

// MARK: - Stubs

/// What the folder looked like at each progress report.
private final class ExtraObservations: @unchecked Sendable {
    private struct Sample {
        let done: Int64
        let isComplete: Bool
        let hasEncoder: Bool
    }

    private let lock = NSLock()
    private var samples: [Sample] = []

    func record(total: Int64, done: Int64, isComplete: Bool, hasEncoder: Bool) {
        lock.withLock { samples.append(Sample(done: done, isComplete: isComplete, hasEncoder: hasEncoder)) }
    }

    var alwaysComplete: Bool { lock.withLock { !samples.isEmpty && samples.allSatisfy(\.isComplete) } }
    var lastDone: Int64? { lock.withLock { samples.last?.done } }

    func encoderSeenBefore(done: Int64) -> Bool {
        lock.withLock { samples.contains { $0.done < done && $0.hasEncoder } }
    }
}

/// Cancels a task from the progress callback that task calls.
private final class ExtraTaskHolder: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: Task<URL, any Error>?
    private var isCancelled = false

    func hold(_ task: Task<URL, any Error>) {
        lock.withLock {
            pending = task
            if isCancelled { task.cancel() }
        }
    }

    func cancel() {
        lock.withLock {
            isCancelled = true
            pending?.cancel()
        }
    }
}

private final class ExtraStubProtocol: URLProtocol, @unchecked Sendable {
    static let hub = DownloadStubs()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        let reply = Self.hub.reply(to: request)
        if let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1",
                                          headerFields: reply.headers) {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }
}
