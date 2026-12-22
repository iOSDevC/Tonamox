import Foundation
import Testing
@testable import TonamoxCore

@Suite final class BackgroundDownloadTicketTests {
    private let base: URL
    private let roots: BackgroundDownloadRoots

    init() throws {
        base = FileManager.default.temporaryDirectory
            .appending(path: "BackgroundTicket \(UUID().uuidString)", directoryHint: .isDirectory)
        roots = BackgroundDownloadRoots(storageRoot: base.appending(path: "Shared Models", directoryHint: .isDirectory),
                                        appFolder: base.appending(path: "Mis Modelos", directoryHint: .isDirectory))
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: base)
    }

    private func ticket(kind: BackgroundDownloadTicket.RootFolder, path: String) throws -> BackgroundDownloadTicket {
        BackgroundDownloadTicket(fileKey: "gguf:org/repo/a b.gguf", modelID: "id", displayName: "A B", format: "GGUF",
                                 repoID: "org/repo", rootKind: kind, relativePath: path,
                                 source: try #require(URL(string: "https://huggingface.co/org/repo/resolve/main/a.gguf")),
                                 expectedSize: 10, sha256: nil, allowsCellular: false)
    }

    @Test func aFileUnderARootWithASpaceIsStoredRelativeAndResolvesBack() throws {
        let file = roots.storageRoot.appending(path: "models/org/repo/a b.gguf")
        let located = try #require(BackgroundDownloadTicket.locate(file, in: roots))
        #expect(located.0 == .storageRoot)
        #expect(located.1 == "models/org/repo/a b.gguf")

        let stored = try ticket(kind: located.0, path: located.1)
        let decoded = try JSONDecoder().decode(BackgroundDownloadTicket.self, from: JSONEncoder().encode(stored))
        #expect(decoded == stored)
        #expect(try decoded.destination(in: roots).storagePath == file.storagePath)
        #expect(!String(decoding: try JSONEncoder().encode(stored), as: UTF8.self).contains(base.lastPathComponent))
    }

    @Test func theAppFolderWinsForAFileInIt() throws {
        let file = roots.appFolder!.appending(path: "org/a.gguf")
        let located = try #require(BackgroundDownloadTicket.locate(file, in: roots))
        #expect(located.0 == .appFolder)
        #expect(located.1 == "org/a.gguf")
    }

    @Test(arguments: ["../escape.gguf", "/etc/a.gguf", "models/../../a.gguf", "", "models//a.gguf"])
    func aPathThatLeavesItsRootIsRefused(_ path: String) throws {
        #expect(throws: BackgroundTicketPathError.self) {
            try self.ticket(kind: .storageRoot, path: path).destination(in: self.roots)
        }
    }

    @Test func anAppFolderTicketWithoutAnAppFolderIsRefused() throws {
        let noFolder = BackgroundDownloadRoots(storageRoot: roots.storageRoot, appFolder: nil)
        #expect(throws: BackgroundTicketPathError.self) {
            try self.ticket(kind: .appFolder, path: "org/a.gguf").destination(in: noFolder)
        }
    }

    @Test func theStoreKeepsTicketsAndResumeDataUntilRemoved() throws {
        let store = BackgroundDownloadStore(directory: base.appending(path: "Background downloads"))
        let saved = try ticket(kind: .storageRoot, path: "models/org/repo/a.gguf")
        store.save(saved)
        store.saveResumeData(Data([1, 2, 3]), for: saved.fileKey)

        #expect(store.loadAll() == [saved])
        #expect(store.resumeData(for: saved.fileKey) == Data([1, 2, 3]))

        store.remove(saved.fileKey)
        #expect(store.loadAll().isEmpty)
        #expect(store.resumeData(for: saved.fileKey) == nil)
    }
}
