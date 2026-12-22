import Foundation
import Testing
@testable import TonamoxCore

@Suite final class BackgroundDownloadFinalizerTests {
    private let folder: URL
    private let destination: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory
            .appending(path: "Background finalizer \(UUID().uuidString)", directoryHint: .isDirectory)
        destination = folder.appending(path: "org/m q.gguf")
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private var partial: URL { HubFileTransfer.partialURL(for: destination) }

    private func stage(_ bytes: [UInt8]) throws {
        let temp = folder.appending(path: "CFNetworkDownload_\(UUID().uuidString).tmp")
        try Data(bytes).write(to: temp)
        try BackgroundDownloadFinalizer.stageTail(from: temp, for: destination)
        #expect(!FileManager.default.fileExists(atPath: temp.path(percentEncoded: false)))
    }

    @Test func aRangeReplyIsAppendedToThePartial() throws {
        try Data([1, 2, 3]).write(to: partial)
        try stage([4, 5])

        let size = try BackgroundDownloadFinalizer.merge(destination: destination, append: true, baseOffset: 3,
                                                         expectedSize: 5, path: "m q.gguf")
        #expect(size == 5)
        #expect(try Data(contentsOf: partial) == Data([1, 2, 3, 4, 5]))
        #expect(!FileManager.default.fileExists(atPath: BackgroundDownloadFinalizer.tailURL(for: destination).path))
    }

    @Test func aFullReplyReplacesThePartial() throws {
        try Data([9, 9, 9]).write(to: partial)
        try stage([1, 2, 3, 4, 5])

        try BackgroundDownloadFinalizer.merge(destination: destination, append: false, baseOffset: 0, expectedSize: 5,
                                              path: "m q.gguf")
        #expect(try Data(contentsOf: partial) == Data([1, 2, 3, 4, 5]))
    }

    @Test func aResultLongerThanTheFileIsDeletedAndThrows() throws {
        try Data([1, 2, 3]).write(to: partial)
        try stage([4, 5, 6])

        #expect(throws: ModelDownloadError.sizeMismatch(path: "m q.gguf", expected: 5, actual: 6)) {
            try BackgroundDownloadFinalizer.merge(destination: self.destination, append: true, baseOffset: 3,
                                                  expectedSize: 5, path: "m q.gguf")
        }
        #expect(!FileManager.default.fileExists(atPath: partial.path(percentEncoded: false)))
    }

    @Test func aMissingTailIsAConflict() throws {
        try Data([1, 2, 3]).write(to: partial)
        #expect(throws: DownloadConflictError.partialChanged(path: "m q.gguf")) {
            try BackgroundDownloadFinalizer.merge(destination: self.destination, append: true, baseOffset: 3,
                                                  expectedSize: 5, path: "m q.gguf")
        }
    }

    @Test func aRangeReplyFromOffsetZeroIsRenamedNotCopied() throws {
        FileManager.default.createFile(atPath: partial.path(percentEncoded: false), contents: nil)
        try stage([1, 2, 3, 4, 5])
        let tailID = try FileManager.default.attributesOfItem(
            atPath: BackgroundDownloadFinalizer.tailURL(for: destination).path(percentEncoded: false))[.systemFileNumber]

        // No free space at all: a copy would fail, a rename does not need any.
        try BackgroundDownloadFinalizer.merge(destination: destination, append: true, baseOffset: 0, expectedSize: 5,
                                              path: "m q.gguf", freeSpace: { _ in 0 })
        #expect(try Data(contentsOf: partial) == Data([1, 2, 3, 4, 5]))
        let partialID = try FileManager.default.attributesOfItem(
            atPath: partial.path(percentEncoded: false))[.systemFileNumber]
        #expect(partialID as? Int == tailID as? Int)
    }

    @Test func anAppendWithoutRoomForTheTailThrowsBeforeWriting() throws {
        try Data([1, 2, 3]).write(to: partial)
        try stage([4, 5])

        #expect(throws: ModelDownloadError.insufficientSpace(neededBytes: 2, availableBytes: 1)) {
            try BackgroundDownloadFinalizer.merge(destination: self.destination, append: true, baseOffset: 3,
                                                  expectedSize: 5, path: "m q.gguf", freeSpace: { _ in 1 })
        }
        #expect(try Data(contentsOf: partial) == Data([1, 2, 3]))
    }

    @Test(arguments: [Int64(3), 5])
    func aRangeReplyOnAPartialOfAnotherSizeIsAConflict(baseOffset: Int64) throws {
        try Data([1, 2, 3, 4]).write(to: partial)
        try stage([5])

        #expect(throws: DownloadConflictError.partialChanged(path: "m q.gguf")) {
            try BackgroundDownloadFinalizer.merge(destination: self.destination, append: true, baseOffset: baseOffset,
                                                  expectedSize: 5, path: "m q.gguf")
        }
    }

    @Test func aRangeReplyWithoutItsPartialIsAConflict() throws {
        try stage([4, 5])

        #expect(throws: DownloadConflictError.partialChanged(path: "m q.gguf")) {
            try BackgroundDownloadFinalizer.merge(destination: self.destination, append: true, baseOffset: 3,
                                                  expectedSize: 5, path: "m q.gguf")
        }
    }
}
