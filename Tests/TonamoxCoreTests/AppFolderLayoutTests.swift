import Foundation
import Testing
@testable import TonamoxCore

/// The app downloads folder's layout and the installed-file delete, against a temp folder per test.
@Suite final class AppFolderLayoutTests {
    private let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory
            .appending(path: "AppFolderLayoutTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func write(_ relativePath: String, bytes: Int = 8) throws -> URL {
        let file = folder.appending(path: relativePath, directoryHint: .notDirectory)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(count: bytes).write(to: file)
        return file
    }

    @Test func unmarkedFileDroppedInThroughFilesCountsAsTheModels() throws {
        let file = try write("org/m.gguf")

        #expect(AppFolderLayout.existingFile(repoID: "org/repo", filename: "m.gguf", in: folder) == file)
        #expect(AppFolderLayout.destination(repoID: "org/repo", filename: "m.gguf", in: folder) == file)
    }

    @Test func fileInARepoSubfolderIsFoundWhereTheDownloaderStoresIt() throws {
        let file = try write("org/m.gguf")
        AppFolderLayout.markOrigin("org/repo", on: file)

        #expect(AppFolderLayout.existingFile(repoID: "org/repo", filename: "gguf/m.gguf", in: folder) == file)
        #expect(AppFolderLayout.destination(repoID: "org/repo", filename: "gguf/m.gguf", in: folder) == file)
    }

    @Test func anotherReposFileOfTheSameNameIsNotTheModels() throws {
        let file = try write("org/m.gguf")
        AppFolderLayout.markOrigin("org/other", on: file)

        #expect(AppFolderLayout.existingFile(repoID: "org/repo", filename: "m.gguf", in: folder) == nil)
        #expect(AppFolderLayout.destination(repoID: "org/repo", filename: "m.gguf", in: folder)
            == folder.appending(path: "org/repo/m.gguf"))
    }

    @Test func anotherReposPartialAlsoTakesTheName() throws {
        let partial = try write("org/m.gguf.partial")
        AppFolderLayout.markOrigin("org/other", on: partial)

        #expect(AppFolderLayout.destination(repoID: "org/repo", filename: "m.gguf", in: folder)
            == folder.appending(path: "org/repo/m.gguf"))
    }

    @Test func scanReportsTheRecordedRepoAndTheFolderForUnmarkedFiles() throws {
        let marked = try write("org/a.gguf")
        AppFolderLayout.markOrigin("org/a-GGUF", on: marked)
        _ = try write("org/b.gguf")
        _ = try write("imported.gguf")

        let scanned = DownloadedModels.scan(root: folder, fileManager: .default)
        let repos = Dictionary(uniqueKeysWithValues: scanned.map { ($0.filename, $0.repoID) })

        #expect(repos == ["a.gguf": "org/a-GGUF", "b.gguf": "org", "imported.gguf": ""])
    }

    // MARK: Installed-file delete

    @Test func deleteFileRemovesTheFileItsPartialAndEmptyFoldersAndReturnsItsSize() throws {
        let file = try write("org/repo/m.gguf", bytes: 1234)
        _ = try write("org/repo/m.gguf.partial", bytes: 10)

        let freed = try ModelDownloads.deleteFile(at: file, roots: [folder], extraFolders: [])

        #expect(freed == 1234)
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "org").path(percentEncoded: false)))
        #expect(FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))
    }

    @Test func deleteFileAcceptsOnlyDirectChildrenOfAnExtraFolder() throws {
        let documents = folder.appending(path: "Documents", directoryHint: .isDirectory)
        let direct = try write("Documents/top.gguf")
        let nested = try write("Documents/Other/deep.gguf")

        #expect(try ModelDownloads.deleteFile(at: direct, roots: [], extraFolders: [documents]) == 8)
        #expect(throws: ModelFileOutsideStorageError(name: "deep.gguf")) {
            try ModelDownloads.deleteFile(at: nested, roots: [], extraFolders: [documents])
        }
        #expect(FileManager.default.fileExists(atPath: nested.path(percentEncoded: false)))
    }

    @Test func deleteFileRefusesWhatIsNotAGGUFInAModelsRoot() throws {
        let notes = try write("models/org/repo/notes.txt")
        let outside = try write("elsewhere/m.gguf")
        let root = folder.appending(path: "models", directoryHint: .isDirectory)

        #expect(throws: ModelFileOutsideStorageError(name: "notes.txt")) {
            try ModelDownloads.deleteFile(at: notes, roots: [root], extraFolders: [])
        }
        #expect(throws: ModelFileOutsideStorageError(name: "m.gguf")) {
            try ModelDownloads.deleteFile(at: outside, roots: [root], extraFolders: [])
        }
    }

    @Test func deleteFileOfASymlinkFreesNothing() throws {
        let target = try write("target.gguf", bytes: 500)
        let link = folder.appending(path: "models/org/repo/link.gguf", directoryHint: .notDirectory)
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        let freed = try ModelDownloads.deleteFile(at: link, roots: [folder.appending(path: "models")], extraFolders: [])

        #expect(freed == 0)
        #expect(FileManager.default.fileExists(atPath: target.path(percentEncoded: false)))
    }
}

/// What a model card shows for a download, from the downloader's and the disk's state.
@Suite struct ModelDownloadStatusTests {
    @Test func runningTransferWinsOverTheDisk() {
        let status = ModelDownloadStatus.resolve(active: (done: 50, total: 200), failure: nil, isDownloaded: false,
                                                 partialBytes: 50, savedTotal: 200)
        #expect(status == .downloading(done: 50, total: 200))
        #expect(status.fraction == 0.25)
        #expect(status.isTransferring && status.canCancel && !status.canResume)
    }

    @Test func partialWithoutATransferIsPausedWithItsSavedTotal() {
        let status = ModelDownloadStatus.resolve(active: nil, failure: nil, isDownloaded: false, partialBytes: 300,
                                                 savedTotal: 1200)
        #expect(status == .paused(done: 300, total: 1200))
        #expect(status.fraction == 0.25)
        #expect(status.canResume && status.canCancel)
    }

    @Test func pausedInAnEarlierLaunchWithoutASavedSizeHasNoFraction() {
        let status = ModelDownloadStatus.resolve(active: nil, failure: nil, isDownloaded: false, partialBytes: 300,
                                                 savedTotal: nil)
        #expect(status == .paused(done: 300, total: nil))
        #expect(status.fraction == nil)
    }

    @Test func failureResumesOnlyWithBytesOnDisk() {
        let withPartial = ModelDownloadStatus.resolve(active: nil, failure: "red", isDownloaded: false,
                                                      partialBytes: 10, savedTotal: nil)
        let empty = ModelDownloadStatus.resolve(active: nil, failure: "red", isDownloaded: false, partialBytes: 0,
                                                savedTotal: nil)
        #expect(withPartial.canResume)
        #expect(!empty.canResume && !empty.canCancel)
    }

    @Test func finishedFileIsDownloadedAndNothingIsNotDownloaded() {
        #expect(ModelDownloadStatus.resolve(active: nil, failure: nil, isDownloaded: true, partialBytes: 0,
                                            savedTotal: 9) == .downloaded)
        #expect(ModelDownloadStatus.resolve(active: nil, failure: nil, isDownloaded: false, partialBytes: 0,
                                            savedTotal: 9) == .notDownloaded)
    }

    @Test func onlyAFailureWithNothingOnDiskRetriesFromZero() {
        let empty = ModelDownloadStatus.resolve(active: nil, failure: "offline", isDownloaded: false, partialBytes: 0,
                                                savedTotal: nil)
        let withPartial = ModelDownloadStatus.resolve(active: nil, failure: "offline", isDownloaded: false,
                                                      partialBytes: 10, savedTotal: nil)
        #expect(empty.canRetry && !empty.canResume)
        #expect(!withPartial.canRetry && withPartial.canResume)
        #expect(!ModelDownloadStatus.paused(done: 10, total: nil).canRetry)
        #expect(!ModelDownloadStatus.notDownloaded.canRetry)
    }

    @Test func aFailureWithAPartialStillResumesAndCancels() {
        let status = ModelDownloadStatus.resolve(active: nil, failure: "could not delete", isDownloaded: false,
                                                 partialBytes: 40, savedTotal: 100)
        #expect(status == .failed(message: "could not delete", partialBytes: 40))
        #expect(status.canCancel && status.canResume)
    }

    @Test func overshootingProgressIsClampedToOne() {
        #expect(ModelDownloadStatus.downloading(done: 300, total: 200).fraction == 1)
        #expect(ModelDownloadStatus.downloading(done: 30, total: 0).fraction == nil)
    }
}

/// When a download the background window stopped continues on its own.
@Suite struct DownloadAutoResumeTests {
    @Test func resumesOnlyWhatTheBackgroundExpiryPausedOnceActiveAndIdle() {
        #expect(DownloadAutoResume.shouldResume(pausedByBackgroundExpiry: true, appIsActive: true,
                                                anotherDownloadRuns: false, isDownloaded: false))
    }

    @Test func aUserPauseIsNeverResumed() {
        #expect(!DownloadAutoResume.shouldResume(pausedByBackgroundExpiry: false, appIsActive: true,
                                                 anotherDownloadRuns: false, isDownloaded: false))
    }

    @Test func waitsForTheAppAndForOtherDownloads() {
        #expect(!DownloadAutoResume.shouldResume(pausedByBackgroundExpiry: true, appIsActive: false,
                                                 anotherDownloadRuns: false, isDownloaded: false))
        #expect(!DownloadAutoResume.shouldResume(pausedByBackgroundExpiry: true, appIsActive: true,
                                                 anotherDownloadRuns: true, isDownloaded: false))
    }

    @Test func aFileFinishedMeanwhileIsNotFetchedAgain() {
        #expect(!DownloadAutoResume.shouldResume(pausedByBackgroundExpiry: true, appIsActive: true,
                                                 anotherDownloadRuns: false, isDownloaded: true))
    }

    @Test func anExpiryAfterTheUserPausedOrCancelledIsNotRemembered() {
        #expect(DownloadAutoResume.remembersExpiryPause(transferRuns: true, userStopped: false))
        #expect(!DownloadAutoResume.remembersExpiryPause(transferRuns: true, userStopped: true))
        #expect(!DownloadAutoResume.remembersExpiryPause(transferRuns: false, userStopped: false))
    }
}
