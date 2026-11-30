import Foundation
import Testing
@testable import TonamoxCore

@Suite("GGUF import check: one local file, a chat model, read by its header")
struct GGUFImportCheckTests {

    // MARK: Accepted

    @Test func chatModelPassesWithItsArchitecture() throws {
        let result = GGUFImportCheck.inspect(fileName: "Swift-1.5-Q4_K_M.gguf",
                                             headerBytes: GGUFBytes.qwen35(nextn: 0).encoded)
        let candidate = try result.get()
        #expect(candidate.architecture == "qwen35")
        #expect(candidate.isKnownArchitecture)
    }

    @Test func inklingLoopIsAKnownArchitecture() throws {
        let candidate = try GGUFImportCheck.inspect(fileName: "Inkling-2-Mini-AD-IQ1_S.gguf",
                                                    headerBytes: DraftHeadTests.inklingLoopHeader().encoded).get()
        #expect(candidate.architecture == "inkling2_loop")
        #expect(candidate.isKnownArchitecture)
    }

    @Test func architectureUnknownToThePinnedBuildImportsButIsFlagged() throws {
        var file = GGUFBytes(tensorCount: 10)
        file.key("general.architecture", .string) { $0.string("futurearch") }
        file.key("general.type", .string) { $0.string("model") }
        file.key("futurearch.block_count", .uint32) { $0.int(UInt32(24)) }
        let candidate = try GGUFImportCheck.inspect(fileName: "Future-27B-Q4_K_M.gguf", headerBytes: file.encoded).get()
        #expect(candidate.architecture == "futurearch")
        #expect(!candidate.isKnownArchitecture)
    }

    @Test func headerCutInsideTheVocabularyStillPasses() throws {
        let whole = GGUFBytes.qwen35(nextn: 0, vocabulary: 2_000).encoded
        let candidate = try GGUFImportCheck.inspect(fileName: "m-Q8_0.gguf", headerBytes: whole.prefix(whole.count / 2)).get()
        #expect(candidate.architecture == "qwen35")
        #expect(!candidate.header.isComplete)
    }

    @Test func draftNamedFileWhoseHeaderIsAWholeModelPasses() throws {
        let result = GGUFImportCheck.inspect(fileName: "m-draft-Q8_0.gguf", headerBytes: GGUFBytes.qwen35(nextn: 0).encoded)
        #expect(try result.get().architecture == "qwen35")
    }

    // MARK: Rejected by name

    @Test(arguments: [
        ("model.bin", GGUFImportRejection.notGGUFExtension), (".gguf", .notGGUFExtension),
        ("Big-Q4_K_M-00002-of-00005.gguf", .splitPart(index: 2, total: 5)),
        ("mmproj-F16.gguf", .visionProjector), ("Qwen-imatrix.gguf", .importanceMatrix),
    ])
    func nameAloneRejects(fileName: String, expected: GGUFImportRejection) {
        #expect(GGUFImportCheck.rejection(forFileName: fileName) == expected)
        #expect(Self.rejection(GGUFImportCheck.inspect(fileName: fileName,
                                                       headerBytes: GGUFBytes.qwen35(nextn: 0).encoded)) == expected)
    }

    @Test func fiveDigitShardsOnlyAreSplitParts() {
        #expect(GGUFImportCheck.rejection(forFileName: "m-1-of-3.gguf") == nil)
        #expect(GGUFImportCheck.rejection(forFileName: "m-00001-of-00001.gguf") == .splitPart(index: 1, total: 1))
    }

    // MARK: Rejected by header

    @Test(arguments: [("mmproj", GGUFImportRejection.visionProjector), ("adapter", .adapter),
                      ("imatrix", .importanceMatrix)])
    func generalTypeRejects(type: String, expected: GGUFImportRejection) {
        var file = GGUFBytes()
        file.key("general.architecture", .string) { $0.string("qwen3") }
        file.key("general.type", .string) { $0.string(type) }
        #expect(Self.rejection(GGUFImportCheck.inspect(fileName: "plain-F16.gguf", headerBytes: file.encoded)) == expected)
    }

    @Test func adapterKeysWithoutAGeneralTypeReject() {
        var file = GGUFBytes()
        file.key("general.architecture", .string) { $0.string("llama") }
        file.key("adapter.lora.alpha", .uint32) { $0.int(UInt32(16)) }
        #expect(Self.rejection(GGUFImportCheck.inspect(fileName: "x-F16.gguf", headerBytes: file.encoded)) == .adapter)
    }

    @Test func draftArchitectureRejectsWhateverTheName() {
        let result = GGUFImportCheck.inspect(fileName: "Inkling-2-Mini-Q8_0.gguf",
                                             headerBytes: DraftHeadTests.dflashHeader().encoded)
        #expect(Self.rejection(result) == .draftHead)
    }

    @Test func draftNamedFileWithFewTensorsRejects() {
        var file = GGUFBytes(tensorCount: 12)
        file.key("general.architecture", .string) { $0.string("qwen35") }
        file.key("qwen35.block_count", .uint32) { $0.int(UInt32(64)) }
        #expect(Self.rejection(GGUFImportCheck.inspect(fileName: "mtp-Qwen-Q8_0.gguf", headerBytes: file.encoded))
                    == .draftHead)
    }

    @Test func missingArchitectureRejects() {
        var file = GGUFBytes()
        file.key("general.name", .string) { $0.string("nameless") }
        #expect(Self.rejection(GGUFImportCheck.inspect(fileName: "n-Q4_0.gguf", headerBytes: file.encoded))
                    == .missingArchitecture)
    }

    @Test func encoderArchitectureIsNotAChatModel() {
        var file = GGUFBytes()
        file.key("general.architecture", .string) { $0.string("nomic-bert") }
        #expect(Self.rejection(GGUFImportCheck.inspect(fileName: "embed-F16.gguf", headerBytes: file.encoded))
                    == .notAChatModel(architecture: "nomic-bert"))
    }

    @Test func badBytesReject() {
        #expect(Self.rejection(GGUFImportCheck.inspect(fileName: "a.gguf", headerBytes: Data("NOPE0000".utf8))) == .notGGUF)
        #expect(Self.rejection(GGUFImportCheck.inspect(fileName: "a.gguf", headerBytes: Data("GG".utf8))) == .unreadable)
        let old = GGUFBytes(version: 1).encoded
        #expect(Self.rejection(GGUFImportCheck.inspect(fileName: "a.gguf", headerBytes: old)) == .unsupportedVersion(1))
    }

    // MARK: Reading the file

    @Test func readsTheFileUnderAFolderWithASpace() throws {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "gguf import \(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "Swift 1.5-Q4_K_M.gguf")
        try GGUFBytes.qwen35(nextn: 0, vocabulary: 50).encoded.write(to: file)

        #expect(try GGUFImportCheck.inspect(fileAt: file).get().architecture == "qwen35")
        #expect(Self.rejection(GGUFImportCheck.inspect(fileAt: folder.appending(path: "missing.gguf"))) == .unreadable)
    }

    private static func rejection(_ result: Result<GGUFImportCandidate, GGUFImportRejection>) -> GGUFImportRejection? {
        if case .failure(let rejection) = result { return rejection }
        return nil
    }
}
