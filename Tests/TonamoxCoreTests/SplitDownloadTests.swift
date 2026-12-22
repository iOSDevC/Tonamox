import Foundation
import Synchronization
import Testing
@testable import TonamoxCore

/// Split GGUFs as one download, one row and one delete, against a stubbed Hugging Face and a temporary root.
@Suite(.serialized)
final class SplitDownloadTests {
    private static let repo = "org/split"
    private static let first = "m-Q4_0-00001-of-00002.gguf"
    private static let second = "m-Q4_0-00002-of-00002.gguf"
    private static let bodies = [first: payload(1000, seed: 3), second: payload(600, seed: 7)]

    private let base: URL
    private let root: URL
    private let appFolder: URL
    private let hub = SplitStubProtocol.hub

    init() throws {
        base = FileManager.default.temporaryDirectory
            .appending(path: "Split downloads \(UUID().uuidString)", directoryHint: .isDirectory)
        root = base.appending(path: "Shared Models", directoryHint: .isDirectory)
        appFolder = base.appending(path: "App Folder", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        hub.reset()
    }

    deinit { try? FileManager.default.removeItem(at: base) }

    // MARK: Fixtures

    private static let stubSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SplitStubProtocol.self]
        return URLSession(configuration: configuration)
    }()

    private func transfer(freeBytes: Int64? = nil) -> HubFileTransfer {
        HubFileTransfer(session: Self.stubSession, auth: NoDownloadAuth(), freeSpace: { _ in freeBytes },
                        retryDelay: { _ in .zero }, progressInterval: .zero)
    }

    private static func payload(_ count: Int, seed: Int) -> Data {
        Data((0..<count).map { UInt8(($0 * seed) % 251) })
    }

    private static func model(_ file: String = first) throws -> Model {
        let entry = CatalogEntry(id: "split_test", repoID: repo, displayName: "Split test", modelCategory: .text,
                                 weightFormat: .gguf, approximateSizeMB: 1, isUncensored: false, ggufFilename: file,
                                 numLayers: 24, kvHeads: 2, headDim: 64, maxContextLength: nil)
        return try #require(entry.decodedModel())
    }

    private func serveParts() {
        for (name, body) in Self.bodies {
            hub.serve("\(Self.repo)/resolve/main/\(name)", body: body)
        }
    }

    private var folder: URL { root.appending(path: "models/\(Self.repo)", directoryHint: .isDirectory) }

    private var legacy: URL { base.appending(path: "Legacy", directoryHint: .isDirectory) }

    @discardableResult
    private func write(_ name: String, in folder: URL? = nil, _ body: Data? = nil) throws -> URL {
        let file = (folder ?? self.folder).appending(path: name, directoryHint: .notDirectory)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (body ?? Self.bodies[name] ?? Data("other".utf8)).write(to: file)
        return file
    }

    private func names(in folder: URL? = nil) -> [String] {
        let path = (folder ?? self.folder).path(percentEncoded: false)
        return ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []).sorted()
    }

    private func bodyRequests(_ name: String) -> [URLRequest] {
        hub.requests(containing: name).filter { $0.httpMethod == "GET" && $0.url?.path.contains("paths-info") == false }
    }

    private func download(freeBytes: Int64? = nil, appFolder: URL? = nil,
                          progress: @escaping @Sendable (Int64, Int64) -> Void = { _, _ in }) async throws -> URL {
        try await ModelDownloads.download(try Self.model(), transfer: transfer(freeBytes: freeBytes), root: root,
                                          appFolder: appFolder, progress: progress)
    }

    // MARK: Names

    @Test func pastedPartTwoBecomesPartOneKeepingRevisionAndQuery() throws {
        let blob = "https://huggingface.co/org/split/blob/v2/Q4%20dir/"
        let pasted = try #require(Model.fromHuggingFaceURL(blob + Self.second))
        let original = try #require(Model.fromHuggingFaceURL(blob + Self.first))
        #expect(pasted.id == original.id)
        #expect(pasted.ggufFilename == Self.first)
        #expect(pasted.downloadURL == original.downloadURL)
        #expect(pasted.downloadURL?.absoluteString.contains("/resolve/v2/Q4%20dir/") == true)

        let link = "https://example.test/files/"
        let direct = try #require(URL(string: link + Self.second + "?sig=a%2Fb"))
        let model = try #require(Model.from(.directURL(direct)))
        #expect(model.downloadURL?.absoluteString == link + Self.first + "?sig=a%2Fb")
        #expect(model.id == Model.from(.directURL(try #require(URL(string: link + Self.first + "?sig=a%2Fb"))))?.id)
    }

    @Test func targetsKeepTheRevisionAndShareAFolder() throws {
        let model = try #require(Model.fromHuggingFaceURL("https://huggingface.co/org/split/resolve/v2/\(Self.second)"))
        let targets = try ModelDownloads.ggufTargets(for: model, root: root, appFolder: nil)
        #expect(targets.map(\.file.lastPathComponent) == [Self.first, Self.second])
        #expect(Set(targets.map { $0.file.deletingLastPathComponent().path }).count == 1)
        #expect(targets.map(\.source.absoluteString) == [Self.first, Self.second].map {
            "https://huggingface.co/org/split/resolve/v2/\($0)"
        })
    }

    // MARK: Download

    @Test func downloadsBothPartsWithSummedProgress() async throws {
        serveParts()
        let reports = Mutex<[Int64]>([])
        let totals = Mutex<Set<Int64>>([])

        let file = try await download { done, total in
            reports.withLock { $0.append(done) }
            totals.withLock { _ = $0.insert(total) }
        }

        #expect(file.lastPathComponent == Self.first)
        #expect(try Self.bodies.allSatisfy { try Data(contentsOf: folder.appending(path: $0.key)) == $0.value })
        #expect(totals.withLock { $0 } == [1600])
        let done = reports.withLock { $0 }
        #expect(done.last == 1600)
        #expect(done == done.sorted())
        #expect(names() == [Self.first, Self.second])
        let plan = try await ModelDownloads.plan(for: try Self.model(), transfer: transfer(), root: root)
        #expect(plan.files.map(\.sizeBytes) == [1000, 600])
        #expect(plan.remainingBytes == 0)
    }

    @Test func skipsAFinishedPartAndResumesThePartial() async throws {
        serveParts()
        try write(Self.first)
        try write(Self.second + ".partial", try #require(Self.bodies[Self.second]).prefix(200))

        _ = try await download()

        #expect(bodyRequests(Self.first).isEmpty)
        #expect(bodyRequests(Self.second).first?.value(forHTTPHeaderField: "Range") == "bytes=200-599")
        #expect(try Data(contentsOf: folder.appending(path: Self.second)) == Self.bodies[Self.second])
    }

    @Test func spaceIsCheckedOnTheSumBeforeAnyByte() async throws {
        serveParts()
        // Enough for either part, not for both.
        await #expect(throws: ModelDownloadError.self) { _ = try await self.download(freeBytes: 1500) }
        #expect(bodyRequests(Self.first).isEmpty)
        #expect(names().isEmpty)

        try write(Self.first)
        _ = try await download(freeBytes: 1500)
        #expect(names() == [Self.first, Self.second])
    }

    @Test func aMissingLastPartIsFoundOutBeforeAnyByte() async throws {
        hub.serve("\(Self.repo)/resolve/main/\(Self.first)", body: try #require(Self.bodies[Self.first]))
        await #expect(throws: ModelDownloadError.self) { _ = try await self.download() }
        #expect(bodyRequests(Self.first).isEmpty)
    }

    @Test func partOneAloneIsNotDownloaded() throws {
        let part = try write(Self.first)
        #expect(!DownloadedModels.isInstalled(at: part))
        #expect(try #require(Model.from(.localFile(part))).isDownloaded == false)
        try write(Self.second)
        #expect(DownloadedModels.isInstalled(at: part))
        #expect(try #require(Model.from(.localFile(part))).isDownloaded)
    }

    @Test func isLoadableOnlyForPartOneOfACompleteSet() throws {
        let part = try write(Self.first)
        #expect(!DownloadedModels.isLoadable(at: part))
        let second = try write(Self.second)
        #expect(DownloadedModels.isLoadable(at: part))
        #expect(!DownloadedModels.isLoadable(at: second))
    }

    @Test func partsInTwoRootsAreNotInstalled() async throws {
        let other = base.appending(path: "Other Root", directoryHint: .isDirectory)
        try write(Self.first)
        try write(Self.second, in: other.appending(path: "models/\(Self.repo)"))
        let finished = try ModelDownloads.finishedGGUF(try Self.model(), roots: [root, other], appFolder: nil) { _, _ in }
        #expect(finished == nil)
        let located = ModelDownloads.locateSplit(repoID: Self.repo, firstPart: Self.first, roots: [root, other],
                                                 appFolder: nil)
        #expect(!DownloadedModels.isInstalled(at: located))
    }

    @Test func aCompleteSetIsLocatedBeforeAnIncompleteOne() throws {
        let other = base.appending(path: "Other Root", directoryHint: .isDirectory)
        let complete = other.appending(path: "models/\(Self.repo)")
        try write(Self.first)
        try write(Self.first, in: complete)
        try write(Self.second, in: complete)
        let located = ModelDownloads.locateSplit(repoID: Self.repo, firstPart: Self.first, roots: [root, other],
                                                 appFolder: nil)
        #expect(located.storagePath == complete.appending(path: Self.first).storagePath)
    }

    @Test func aWholeFileWithAPartsNameIsInstalledAlone() throws {
        let whole = try Qwen4Fixture.part(tensors: [("output.weight", 32)])
        let file = try write(Self.second, whole.bytes + Data(count: 32))
        #expect(DownloadedModels.isInstalled(at: file))
        #expect(DownloadedModels.isLoadable(at: file))

        let row = try #require(DownloadedModels.scan(root: root.appending(path: "models"), fileManager: .default).first)
        #expect(row.isComplete)
        #expect(row.modelFilename == nil)
        #expect(try ModelDownloads.deleteFile(at: file, extraFolders: [folder]) > 0)
        #expect(names().isEmpty)
    }

    @Test func deletingAPartKeepsAWholeFileWithASiblingsName() throws {
        let part = try write(Self.first)
        let whole = try Qwen4Fixture.part(tensors: [("output.weight", 32)])
        try write(Self.second, whole.bytes + Data(count: 32))
        #expect(try ModelDownloads.deleteFile(at: part, extraFolders: [folder]) == 1000)
        #expect(names() == [Self.second])
    }

    @Test func aDownloadNeverReplacesAWholeModelWithAPartsName() async throws {
        serveParts()
        let whole = try Qwen4Fixture.part(tensors: [("output.weight", 32)]).bytes + Data(count: 32)
        let file = try write(Self.second, whole)
        await #expect(throws: ModelDownloadError.unsupported(
            "\(Self.second) is already the name of another model on this device. Delete that model first.")) {
            _ = try await self.download()
        }
        #expect(try Data(contentsOf: file) == whole)
        #expect(bodyRequests(Self.first).isEmpty)
    }

    @Test func aSetWithAWholeModelInTheMiddleIsNotInstalled() throws {
        let names = (1...3).map { "n-0000\($0)-of-00003.gguf" }
        let files = try names.map { try write($0) }
        #expect(DownloadedModels.isInstalled(at: files[0]))
        let whole = try Qwen4Fixture.part(tensors: [("output.weight", 32)])
        try write(names[1], whole.bytes + Data(count: 32))
        #expect(!DownloadedModels.isInstalled(at: files[0]))
        #expect(DownloadedModels.isInstalled(at: files[1]))
        try ModelDownloads.deleteFile(at: files[0], extraFolders: [folder])
        #expect(self.names() == [names[1]])
    }

    @Test func bytesOnDiskCountsPartTwosPartial() throws {
        try write(Self.first)
        try write(Self.second + ".partial", Data(count: 200))
        #expect(ModelDownloads.bytesOnDisk(for: try Self.model(), root: root) == 1200)
    }

    @Test func aRecordPausedInPartTwoSurvivesRegisterDownloaded() throws {
        let suite = "split-records-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let records = DownloadRecords(defaults: defaults, onChange: {})
        let model = try Self.model()
        records.remember(model)
        try write(Self.second + ".partial", Data(count: 200))

        _ = records.registerDownloaded(isOnDisk: { _ in false },
                                       bytesOnDisk: { ModelDownloads.bytesOnDisk(for: $0, root: self.root) })

        #expect(records.contains(model))
    }

    @Test func appFolderNestsTheWholeSetWhenOnePartIsTaken() async throws {
        serveParts()
        let foreign = try write(Self.second, in: appFolder.appending(path: "org"), Data("other repo".utf8))
        AppFolderLayout.markOrigin("org/other", on: foreign)

        let file = try await download(appFolder: appFolder)

        #expect(file.deletingLastPathComponent().storagePath == appFolder.appending(path: Self.repo).storagePath)
        #expect(names(in: appFolder.appending(path: Self.repo)) == [Self.first, Self.second])
        #expect(try Data(contentsOf: foreign) == Data("other repo".utf8))
        #expect(AppFolderLayout.origin(of: file) == Self.repo)
    }

    @Test func fallbackPartialsAreAdoptedPerPart() throws {
        let old = base.appending(path: "Caches", directoryHint: .isDirectory)
        try write(Self.second + ".partial", in: old.appending(path: "models/\(Self.repo)"), Data(count: 200))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = try ModelDownloads.ggufTargets(for: try Self.model(), root: root, appFolder: nil).map(\.file)

        ModelDownloads.adoptFallbackPartials(of: try Self.model(), to: files, from: [old])

        #expect(names() == [Self.second + ".partial"])
    }

    @Test func downloaderRefusesAnIncompleteSet() async throws {
        let model = try #require(Model.fromURL("https://huggingface.co/tonamox-test/absent-split/resolve/main/\(Self.first)"))
        let error = await #expect(throws: TonamoxError.self) {
            _ = try await GGUFModelDownloader().download(model: model) { _ in }
        }
        #expect(error?.localizedDescription.contains(
            "has 2 parts and \(Self.first) is missing. Download it from the model list.") == true)
    }

    // MARK: Locks

    @Test(.timeLimit(.minutes(1))) func twoCallersOfOneSetFinishWithoutDeadlock() async throws {
        serveParts()
        let (model, transfer, root) = (try Self.model(), transfer(), root)
        async let one = ModelDownloads.download(model, transfer: transfer, root: root) { _, _ in }
        async let two = ModelDownloads.download(model, transfer: transfer, root: root) { _, _ in }
        let files = try await [one, two]
        #expect(files.allSatisfy { $0.lastPathComponent == Self.first })
        #expect(bodyRequests(Self.first).count == 1)
        #expect(bodyRequests(Self.second).count == 1)
    }

    @Test func aDownloadHoldsTheLockOfEveryPart() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = [Self.first, Self.second].map { folder.appending(path: $0) }
        try await DownloadGate.shared.exclusive(all: files) {
            #expect(throws: ModelFilesInUseError.self) {
                try ModelDownloads.whileNotDownloading(files[0], backgroundEngine: nil) {}
            }
            #expect(throws: ModelFilesInUseError.self) {
                try ModelDownloads.whileNotDownloading(files[1], backgroundEngine: nil) {}
            }
        }
        try ModelDownloads.whileNotDownloading(all: files, backgroundEngine: nil) {}
    }

    @Test func deleteRefusesWhilePartTwoIsLocked() throws {
        let part = try write(Self.first)
        let sibling = try write(Self.second)
        guard case .held(let lock) = try DownloadFileLock.attempt(for: sibling) else {
            Issue.record("part 2 is not free")
            return
        }
        defer { lock.release() }

        #expect(throws: ModelFilesInUseError.self) {
            _ = try ModelDownloads.deleteFile(at: part, extraFolders: [self.folder])
        }
        #expect(throws: ModelFilesInUseError.self) {
            try ModelDownloads.delete(try Self.model(), root: self.root, ownedFallbackRoots: [], legacyRoot: self.legacy)
        }
        #expect(names().filter { $0.hasSuffix(".gguf") } == [Self.first, Self.second])
    }

    // MARK: Delete

    @Test func deleteRemovesTheSetAndLeavesOtherModels() throws {
        try write(Self.first)
        try write(Self.second)
        let other = "m-Q8_0-00001-of-00002.gguf"
        try write(other)
        try ModelDownloads.delete(try Self.model(), root: root, ownedFallbackRoots: [], legacyRoot: legacy)
        #expect(names() == [other])
    }

    @Test func deletesASetWhosePartOneIsMissing() throws {
        let part = try write(Self.second)
        try write(Self.first + ".partial", Data(count: 10))
        // The record of the set names part 1, which is not there.
        #expect(try ModelDownloads.deleteFile(at: folder.appending(path: Self.first), extraFolders: [folder]) == 600)
        #expect(names().isEmpty)

        try write(Self.second)
        #expect(try ModelDownloads.deleteFile(at: part, extraFolders: [folder]) == 600)
        try write(Self.second)
        try ModelDownloads.delete(try Self.model(), root: root, ownedFallbackRoots: [], legacyRoot: legacy)
        #expect(names().isEmpty)
    }

    @Test func deletingASavedPartTwoRemovesTheSet() throws {
        try write(Self.first)
        try write(Self.second)
        try ModelDownloads.delete(try Self.model(Self.second), root: root, ownedFallbackRoots: [], legacyRoot: legacy)
        #expect(names().isEmpty)
    }

    @Test func appFolderDeleteTakesEveryPartOfThisRepoOnly() async throws {
        serveParts()
        _ = try await download(appFolder: appFolder)
        let foreign = try write("x.gguf", in: appFolder.appending(path: "org"))
        #expect(ModelDownloads.appFolderBytes(for: try Self.model(), folder: appFolder) == 1600)
        try ModelDownloads.deleteFromAppFolder(try Self.model(), folder: appFolder)
        #expect(names(in: appFolder.appending(path: "org")) == [foreign.lastPathComponent])
    }

    // MARK: Cancel

    private func discard(keeping kept: [String]?) throws {
        try ModelDownloads.discardTransfer(of: try Self.model(), keeping: kept, root: root, appFolder: nil,
                                           fallbackRoots: [])
    }

    @Test func cancelKeepsAPartThatWasAlreadyThere() throws {
        try write(Self.first)
        let kept = try ModelDownloads.finishedParts(of: try Self.model(), root: root, appFolder: nil)
        #expect(kept == [Self.first])
        try write(Self.second + ".partial")
        try discard(keeping: kept)
        #expect(names() == [Self.first])
    }

    @Test func cancelRemovesAPartThisDownloadFinished() throws {
        try write(Self.first)
        try write(Self.second + ".partial")
        try discard(keeping: [])
        #expect(names().isEmpty)
    }

    @Test func cancelWithoutASavedListKeepsFinishedParts() throws {
        try write(Self.first)
        try write(Self.second + ".partial")
        try discard(keeping: nil)
        #expect(names() == [Self.first])
    }

    @Test func cancelRefusesWhileAStartWithNothingWrittenHoldsTheLocks() async throws {
        let files = [Self.first, Self.second].map { folder.appending(path: $0) }
        try await DownloadGate.shared.exclusive(all: files) {
            #expect(throws: ModelFilesInUseError.self) { try self.discard(keeping: []) }
        }
        try discard(keeping: [])
    }

    @Test func cancelInTheAppFolderLeavesTheSharedRootAlone() throws {
        let own = appFolder.appending(path: "org")
        try write(Self.first + ".partial", in: own)
        // Another app of the group may be downloading the same set into the shared root.
        try write(Self.second + ".partial")
        let model = try Self.model()
        try ModelDownloads.discardTransfer(of: model, keeping: [], root: root, appFolder: appFolder, fallbackRoots: [])
        #expect(names(in: own).isEmpty)
        #expect(names() == [Self.second + ".partial"])
        #expect(ModelDownloads.resumableBytes(for: model, isStarted: false, roots: [root], appFolder: appFolder) == 0)
    }

    @Test func aSingleFileOrSnapshotCountsAllItsBytesAsBefore() throws {
        let single = try Self.model("one.gguf")
        try write("one.gguf.partial")
        let entry = CatalogEntry(id: "mlx_test", repoID: "org/mlx", displayName: "MLX test", modelCategory: .text,
                                 weightFormat: .mlx, approximateSizeMB: 1, isUncensored: false, ggufFilename: nil,
                                 numLayers: 24, kvHeads: 2, headDim: 64, maxContextLength: nil)
        let snapshot = try #require(entry.decodedModel())
        let weights = ModelDownloads.snapshotDirectory(repoID: "org/mlx", root: root)
        try FileManager.default.createDirectory(at: weights, withIntermediateDirectories: true)
        try Data(count: 300).write(to: weights.appending(path: "model.safetensors.partial"))
        for model in [single, snapshot] {
            let expected = ModelDownloads.bytesOnDisk(for: model, root: root)
            #expect(expected > 0)
            #expect(ModelDownloads.resumableBytes(for: model, isStarted: false, roots: [root],
                                                  appFolder: appFolder) == expected)
        }
    }

    @Test func aCancelledSetWithKeptPartsIsNotPaused() throws {
        let model = try Self.model()
        func resumable(started: Bool) -> Int64 {
            ModelDownloads.resumableBytes(for: model, isStarted: started, roots: [root], appFolder: nil)
        }
        try write(Self.first)
        #expect(resumable(started: false) == 0)
        #expect(resumable(started: true) == 1000)
        try write(Self.second + ".partial", Data(count: 200))
        #expect(resumable(started: false) == 1200)
    }

    @Test func theKeptListIsWrittenOnceUntilTheDownloadEnds() throws {
        let suite = "split-kept-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(KeptPartsLedger(defaults: defaults).downloadStarts("k", isResuming: false, finished: ["a"]) == ["a"])
        // A resume in a later launch, when the download itself has finished another part.
        let later = KeptPartsLedger(defaults: defaults)
        #expect(later.downloadStarts("k", isResuming: true, finished: ["a", "b"]) == ["a"])
        #expect(later.downloadStarts("single", isResuming: false, finished: nil) == nil)
        later.forget("k")
        #expect(later.parts(for: "k") == nil)
        #expect(later.downloadStarts("k", isResuming: true, finished: ["a", "b"]) == ["a", "b"])
    }

    @Test func aPartAddedAfterAStartThatWroteNothingIsKept() throws {
        let suite = "split-kept-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let ledger = KeptPartsLedger(defaults: defaults)
        ledger.downloadStarts("k", isResuming: false, finished: [])
        #expect(ledger.downloadStarts("k", isResuming: false, finished: ["a"]) == ["a"])
        #expect(ledger.parts(for: "k") == ["a"])
    }

    // MARK: Scan

    @Test func scanListsOneRowPerSetAndKeepsIncompleteOnes() throws {
        try write(Self.first)
        try write(Self.second)
        try write("n-00002-of-00003.gguf")
        try write("single.gguf")
        let rows = DownloadedModels.scan(root: root.appending(path: "models"), fileManager: .default)

        #expect(Set(rows.map(\.filename)) == [Self.first, "n-00002-of-00003.gguf", "single.gguf"])
        let set = try #require(rows.first { $0.filename == Self.first })
        #expect(set.isComplete)
        #expect(set.sizeBytes == 1600)
        #expect(set.repoID == Self.repo)
        let incomplete = try #require(rows.first { !$0.isComplete })
        #expect(incomplete.missingParts == ["n-00001-of-00003.gguf", "n-00003-of-00003.gguf"])
        #expect(incomplete.modelFilename == "n-00001-of-00003.gguf")
        #expect(incomplete.firstMissingPart?.index == 1)
        #expect(incomplete.firstMissingPart?.total == 3)
    }

    @Test func aCompleteCopyWinsOverAnIncompleteOneInAnEarlierRoot() throws {
        let other = base.appending(path: "Other/models", directoryHint: .isDirectory)
        try write(Self.second)
        try write(Self.first, in: other.appending(path: Self.repo))
        try write(Self.second, in: other.appending(path: Self.repo))
        let rows = DownloadedModels.scan(roots: [root.appending(path: "models"), other], fileManager: .default)
        #expect(rows.count == 1)
        #expect(rows.first?.isComplete == true)
    }

    @Test func aFinishedPartAndItsSetsPartialAreOneRow() throws {
        try write(Self.first)
        let partial = try write(Self.second + ".partial", Data(count: 200))
        let lone = try write("z.gguf.partial", Data(count: 5))
        let twins = try ["y-00001-of-00002.gguf.partial", "y-00002-of-00002.gguf.partial"].map { try write($0) }
        let scanned = DownloadedModels.scan(root: root.appending(path: "models"), fileManager: .default)

        let found = DownloadedModels.attachPartials([partial, lone] + twins, to: scanned)

        #expect(found.files.map(\.sizeBytes) == [1200])
        #expect(found.files.first?.partials == [partial])
        #expect(found.others == [twins, [lone]])
        #expect(DownloadedModels.loadableFile(for: partial).lastPathComponent == Self.first)
    }

    @Test func documentsListsOnlyIncompleteSplits() throws {
        try write("whole.gguf")
        try write(Self.first)
        #expect(DownloadedModels.incompleteSplits(in: folder).map(\.filename) == [Self.first])
        try write(Self.second)
        #expect(DownloadedModels.incompleteSplits(in: folder).isEmpty)
    }

    @Test func partCountComesFromTheNameNotFromWhatIsListed() {
        func group(_ paths: [String]) -> GGUFQuantGroup { GGUFQuantGroup(paths: paths, label: nil, totalBytes: 1) }
        #expect(group(["m-00002-of-00003.gguf"]).partCount == 3)
        #expect(group(["m-00001-of-00001.gguf"]).partCount == nil)
        #expect(group(["m-00001-of-00001.gguf"]).isSplit)
        #expect(group(["m.gguf"]).partCount == nil)
    }
}

/// This suite's own routes, so ``ModelDownloadsTests`` running in parallel never resets them.
private final class SplitStubProtocol: URLProtocol, @unchecked Sendable {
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
