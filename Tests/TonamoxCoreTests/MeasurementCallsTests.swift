import Darwin
import Foundation
import Testing
@testable import TonamoxCore

@Suite(.serialized) struct MeasurementCallsTests {
    private static let pieceBytes = 320 << 10
    private static let pieceCount = 204
    private static let offsets = (0..<pieceCount).map { $0 * pieceBytes }

    /// About 64 MiB of random bytes in a folder with a space, as the shared storage has, written through to storage:
    /// a page not written yet cannot be dropped.
    private static func withRandomFile(_ body: (URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "measurement calls " + UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "random.bin", directoryHint: .notDirectory)
        var bytes = Data(count: pieceCount * pieceBytes)
        bytes.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, $0.count) }
        try bytes.write(to: file)
        let handle = try FileHandle(forUpdating: file)
        #expect(fcntl(handle.fileDescriptor, F_FULLFSYNC) != -1)
        try handle.close()
        try await body(file)
    }

    private static func read(_ file: URL, _ method: StorageReadMethod, threads: Int = 4,
                             offsets: [Int] = Self.offsets) async -> StorageReader.Pass? {
        await StorageReader.read(file, offsets: offsets, pieceBytes: pieceBytes, method: method, threads: threads)
    }

    @Test func droppingAFileEmptiesItsPagesAndKeepsItsContents() async throws {
        try await Self.withRandomFile { file in
            let before = try #require(await Self.read(file, .fault))
            #expect(FilePages.residentBytes(of: file) == Self.pieceCount * Self.pieceBytes)
            #expect(FilePages.drop(file))
            #expect(FilePages.residentBytes(of: file) == 0)
            let after = try #require(await Self.read(file, .fault))
            #expect(after.residentBytesBefore == 0)
            #expect(after.checksum == before.checksum)
        }
    }

    @Test func everyMethodReadsTheSameBytes() async throws {
        try await Self.withRandomFile { file in
            let content = try Data(contentsOf: file)
            let pages = stride(from: 0, to: content.count, by: Int(getpagesize()))
            let expected = pages.reduce(0) { $0 + Int(content[$1]) }
            for (method, threads) in [(StorageReadMethod.fault, 1), (.fault, 4), (.readAhead, 4), (.uncached, 8)] {
                FilePages.drop(file)
                let pass = try #require(await Self.read(file, method, threads: threads))
                #expect(pass.checksum == expected, "\(method) with \(threads)")
                #expect(pass.bytes == content.count && pass.failedPieces == 0)
            }
        }
    }

    /// Only the pieces of the pass count: the rest of the file can be in memory.
    @Test func aPassSaysHowMuchOfItWasInMemory() async throws {
        try await Self.withRandomFile { file in
            FilePages.drop(file)
            let (warm, cold) = (Array(Self.offsets.prefix(10)), Array(Self.offsets.suffix(10)))
            _ = await Self.read(file, .fault, offsets: warm)
            #expect(await Self.read(file, .uncached, offsets: warm)?.residentBytesBefore == 10 * Self.pieceBytes)
            #expect(await Self.read(file, .uncached, offsets: cold)?.residentBytesBefore == 0)
        }
    }

    #if os(macOS)
    @Test func coldFaultsAreCounted() async throws {
        try await Self.withRandomFile { file in
            FilePages.drop(file)
            let pass = try #require(await Self.read(file, .fault))
            #expect(try #require(pass.pageInsCounted) >= pass.bytes / Int(getpagesize()))
        }
    }
    #endif

    @Test func aCancelledPassGivesNothing() async throws {
        try await Self.withRandomFile { file in
            let pass = await Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return await Self.read(file, .fault)
            }.value
            #expect(pass == nil)
        }
    }

    @Test func piecesOutsideTheFileAreRefused() async throws {
        try await Self.withRandomFile { file in
            #expect(await Self.read(file, .fault, offsets: [Self.pieceCount * Self.pieceBytes]) == nil)
            #expect(await Self.read(file, .fault, offsets: [1]) == nil)
            #expect(await Self.read(file, .fault, offsets: [-Self.pieceBytes]) == nil)
            #expect(await Self.read(file, .fault, threads: 0) == nil)
        }
        let missing = URL(fileURLWithPath: "/nonexistent/model.gguf")
        #expect(await Self.read(missing, .fault) == nil)
        #expect(FilePages.residentBytes(of: missing) == nil && !FilePages.drop(missing))
    }

    @Test func processUsageGrows() throws {
        let before = try #require(ProcessUsage.current())
        let deadline = ContinuousClock.now + .milliseconds(20)
        while ContinuousClock.now < deadline {}
        #expect(try #require(ProcessUsage.current()).cpuSeconds > before.cpuSeconds)
    }

    // MARK: Expert trace

    /// Not read back from the process: other suites create contexts at the same time.
    @Test func theTraceVariableIsSetOnlyWithAFile() throws {
        let options = try #require(ExpertCacheOptions(bytes: 1, reads: .direct))
        let name = ExpertCacheEnvironment.traceVariable
        let file = URL(fileURLWithPath: "/tmp/with space/expert-trace.bin")
        #expect(!ExpertCacheEnvironment.changes(for: options, trace: nil).contains { $0.name == name })
        let changes = ExpertCacheEnvironment.changes(for: options, trace: file)
        #expect(changes.first { $0.name == name }?.value == "/tmp/with space/expert-trace.bin")
        #expect(ExpertCacheTrace.file == nil, "off at launch")
    }
}
