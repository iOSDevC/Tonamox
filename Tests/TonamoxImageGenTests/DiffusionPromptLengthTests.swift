#if canImport(StableDiffusion)
import XCTest
@testable import TonamoxImageGen

/// Token counts with a toy vocabulary; no CLIP vocabulary ships with the tests.
final class DiffusionPromptLengthTests: XCTestCase {
    private let model = CoreMLDiffusionModel.stableDiffusion21Base
    private var directory: URL!

    override func setUpWithError() throws {
        directory = try DiffusionFixtures.temporaryDirectory("Prompt Length")
        try write(vocabulary: #"{"<|startoftext|>":0,"<|endoftext|>":1,"a</w>":2,"fox</w>":3}"#)
        try Data("#version: 0.2\nf o\nfo x</w>\n".utf8).write(to: directory.appending(path: "merges.txt"))
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    private func write(vocabulary: String) throws {
        try Data(vocabulary.utf8).write(to: directory.appending(path: "vocab.json"))
    }

    private func length(_ prompt: String) -> DiffusionPromptLength? {
        model.promptLength(of: prompt, at: directory)
    }

    func testCountsIncludeTheStartAndEndTokens() {
        XCTAssertEqual(length(""), DiffusionPromptLength(tokens: 2, limit: 77))
        XCTAssertEqual(length("a"), DiffusionPromptLength(tokens: 3, limit: 77))
        XCTAssertEqual(length(" A  Fox "), DiffusionPromptLength(tokens: 4, limit: 77), "fox merges into one token")
        XCTAssertEqual(length("of")?.tokens, 4, "no merge applies")
    }

    func testAPromptIsCutPastSeventyFiveTokensOfItsOwn() throws {
        let full = try XCTUnwrap(length(Array(repeating: "a", count: 75).joined(separator: " ")))
        let over = try XCTUnwrap(length(Array(repeating: "a", count: 76).joined(separator: " ")))

        XCTAssertEqual(full.tokens, 77)
        XCTAssertFalse(full.isTruncated)
        XCTAssertEqual(over.tokens, 78)
        XCTAssertTrue(over.isTruncated)
    }

    func testAMissingOrDamagedVocabularyGivesNothing() throws {
        try write(vocabulary: "{ damaged")
        XCTAssertNil(length("a"))
        try write(vocabulary: "{}")
        XCTAssertNotNil(length("a"), "a failed read is not remembered")

        try FileManager.default.removeItem(at: directory.appending(path: "merges.txt"))
        XCTAssertNil(length("a"), "a deleted vocabulary is not answered from memory")
    }

    func testCLIPsOwnVocabularyMatchesItsKnownCount() throws {
        let checkout = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: ".build/checkouts/ml-stable-diffusion/swift/StableDiffusionTests/Resources")
        guard FileManager.default.fileExists(atPath: checkout.appending(path: "vocab.json").path) else {
            throw XCTSkip("ml-stable-diffusion's test vocabulary is not checked out here")
        }
        let clip = model.promptLength(of: "a photo of an astronaut riding a horse on mars", at: checkout)
        XCTAssertEqual(clip, DiffusionPromptLength(tokens: 12, limit: 77))
        XCTAssertEqual(model.promptLength(of: "a", at: checkout)?.tokens, 3)
    }

    func testConcurrentCallsAgree() {
        let model = model
        let directory = directory!
        DispatchQueue.concurrentPerform(iterations: 50) { _ in
            XCTAssertEqual(model.promptLength(of: "a fox", at: directory)?.tokens, 4)
        }
    }
}
#endif
