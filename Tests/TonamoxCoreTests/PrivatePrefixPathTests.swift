import Foundation
import Testing
@testable import TonamoxCore

/// An App Group container is spelled `/private/var/…`, and `standardizedFileURL` drops `/private` only from what
/// exists. The root exists here and the files below it do not, as when a download adds to a model.
final class PrivatePrefixPathTests {
    private let root: URL

    init() throws {
        root = Self.privateTemporaryFolder("PrivatePrefixPathTests")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    static func privateTemporaryFolder(_ name: String) -> URL {
        URL(filePath: "/private" + FileManager.default.temporaryDirectory.path(percentEncoded: false))
            .appending(path: "\(name) \(UUID().uuidString)", directoryHint: .isDirectory)
    }

    @Test func theFixtureReproducesTheMismatch() {
        let missing = root.appending(path: "missing.bin").standardizedFileURL.path
        #expect(!missing.hasPrefix(root.standardizedFileURL.path + "/"))
    }

    @Test func aPathReadsTheSameBeforeAndAfterItExists() throws {
        let folder = root.appending(path: "a/b", directoryHint: .isDirectory)
        let before = folder.diskIndependentFileURL
        let pathBefore = folder.storagePath
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(folder.diskIndependentFileURL == before)
        #expect(folder.storagePath == pathBefore)
        #expect(FileManager.default.fileExists(atPath: pathBefore))
    }

    @Test(arguments: [
        ("/private/var/a/../b/./c d", "/var/b/c d"), ("/x//y/z%20", "/x/y/z%20"),
        ("/private/tmp/x", "/tmp/x"), ("/private/etc/x", "/etc/x"), ("/private/tmp", "/tmp"),
        ("/private/variable/x", "/private/variable/x"), ("/private/other", "/private/other"),
        ("/var/x", "/var/x"), ("/Users/x/private/var/y", "/Users/x/private/var/y"), ("/", "/"),
    ])
    func onlyTheSystemLinksLoseThePrefix(_ path: String, _ expected: String) {
        #expect(URL(filePath: path).diskIndependentFileURL.path(percentEncoded: false) == expected)
    }

    @Test func aRelativePathIsReadFromTheCurrentFolder() {
        let expected = FileManager.default.currentDirectoryPath + "/b.gguf"
        #expect(URL(filePath: "a/../b.gguf").storagePath == URL(filePath: expected).storagePath)
    }

    @Test func aFileOfTheListingLandsInsideAnExistingFolder() throws {
        let destination = try ModelDownloads.destination(for: "Encoder.mlmodelc/analytics/coremldata.bin", in: root)
        #expect(destination.storagePath == root.storagePath + "/Encoder.mlmodelc/analytics/coremldata.bin")
        #expect(throws: ModelDownloadError.self) { try ModelDownloads.destination(for: "a/../../b", in: self.root) }
    }

    @Test func relativePathsAreFoundForAFileThatIsNotThereYet() {
        let file = root.appending(path: "models/org/repo/x.gguf")
        #expect(ModelStorage.relativePath(of: file, under: root) == "models/org/repo/x.gguf")
        #expect(BackgroundDownloadTicket.relativePath(of: file, under: root) == "models/org/repo/x.gguf")
        #expect(DownloadedModels.repoID(of: file, root: root.appending(path: "models")) == "org/repo")
    }

    @Test func theGateSeesOneDestinationBeforeAndAfterItsFolderIsCreated() throws {
        let snapshot = root.appending(path: "snapshots/main", directoryHint: .isDirectory)
        let components = DownloadGate.components(of: snapshot)
        let lockFile = DownloadFileLock.lockFile(for: snapshot)
        try FileManager.default.createDirectory(at: snapshot, withIntermediateDirectories: true)
        #expect(DownloadGate.components(of: snapshot) == components)
        #expect(DownloadFileLock.lockFile(for: snapshot) == lockFile)
        #expect(DownloadGate.overlaps(DownloadGate.components(of: snapshot),
                                      DownloadGate.components(of: snapshot.appending(path: "new.bin"))))
    }

    @Test func aSplitModelWithoutItsFirstPartIsDeleted() throws {
        let folder = root.appending(path: "models/org/repo", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("GGUF".utf8 + Data(count: 596)).write(to: folder.appending(path: "m-00002-of-00002.gguf"))
        let missing = folder.appending(path: "m-00001-of-00002.gguf")
        #expect(try ModelDownloads.deleteFile(at: missing, roots: [root.appending(path: "models")],
                                              extraFolders: []) == 600)
    }
}
