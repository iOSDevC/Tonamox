import XCTest
@testable import TonamoxImageGen

final class ImageGenCommandLineTests: XCTestCase {

    func testDocumentedCommandLineStillWorks() throws {
        let (request, output) = try generate([
            "a red fox in snow", "--model", "dhairyashil/FLUX.1-schnell-mflux-4bit", "--base-model", "schnell",
            "--lora", "/loras/a.safetensors", "--lora-scale", "0.9", "--lora", "/loras/b.safetensors",
            "--steps", "4", "--seed", "42", "--quantize", "8", "--low-ram", "--out", "/tmp/pictures",
        ])
        XCTAssertEqual(request.prompt, "a red fox in snow")
        XCTAssertEqual(request.model, "dhairyashil/FLUX.1-schnell-mflux-4bit")
        XCTAssertEqual(request.baseModel, "schnell")
        XCTAssertEqual(request.loras, [LoRA(url: URL(fileURLWithPath: "/loras/a.safetensors"), scale: 0.9),
                                       LoRA(url: URL(fileURLWithPath: "/loras/b.safetensors"), scale: 1)])
        XCTAssertEqual(request.steps, 4)
        XCTAssertEqual(request.seed, 42)
        XCTAssertEqual(request.quantize, 8)
        XCTAssertTrue(request.lowRAM)
        XCTAssertEqual(output?.path, "/tmp/pictures")
    }

    func testPromptAloneKeepsTheDefaults() throws {
        let (request, output) = try generate(["a fox"])
        XCTAssertEqual(request.model, "schnell")
        XCTAssertNil(request.baseModel)
        XCTAssertNil(request.steps)
        XCTAssertNil(request.seed)
        XCTAssertEqual(request.quantize, 4)
        XCTAssertEqual([request.width, request.height], [1024, 1024])
        XCTAssertFalse(request.lowRAM)
        XCTAssertNil(output)
    }

    func testWidthAndHeightAcceptMultiplesOf16InRange() throws {
        let (request, _) = try generate(["x", "--width", "2048", "--height", "256"])
        XCTAssertEqual([request.width, request.height], [2048, 256])
        for side in ["240", "2064", "1000", "0", "-512", "512.0", "wide"] {
            XCTAssertEqual(rejection(["x", "--width", side]),
                           "--width needs a multiple of 16 from 256 to 2048, not \"\(side)\"")
        }
    }

    func testBadNumbersAreRejected() {
        let largest = UInt64.max
        XCTAssertEqual(rejection(["x", "--seed", "abc"]),
                       "--seed needs a whole number from 0 to \(largest), not \"abc\"")
        XCTAssertNotNil(rejection(["x", "--seed", "-1"]))
        XCTAssertNotNil(rejection(["x", "--seed", "18446744073709551616"]))
        XCTAssertNil(rejection(["x", "--seed", String(largest)]))
        XCTAssertEqual(rejection(["x", "--steps", "0"]), "--steps needs a positive whole number, not \"0\"")
        XCTAssertNotNil(rejection(["x", "--steps", "four"]))
        XCTAssertEqual(rejection(["x", "--quantize", "7"]), "--quantize needs one of 3, 4, 5, 6, 8, not \"7\"")
        XCTAssertNotNil(rejection(["x", "--lora", "a", "--lora-scale", "nan"]))
        XCTAssertNil(rejection(["x", "--lora", "a", "--lora-scale", "-0.5"]))
    }

    func testMissingValuesAreRejected() {
        for option in ["--model", "--base-model", "--width", "--height", "--steps", "--seed", "--quantize", "--lora",
                       "--out"] {
            XCTAssertEqual(rejection(["x", option]), "\(option) needs a value")
            XCTAssertEqual(rejection(["x", option, "--low-ram"]), "\(option) needs a value")
            XCTAssertEqual(rejection(["x", option, ""]), "\(option) needs a value")
        }
    }

    func testUnknownFlagsAndStrayWordsAreRejected() {
        XCTAssertEqual(rejection(["x", "--sede", "4"]), "unknown flag --sede")
        XCTAssertEqual(rejection(["a", "fox"]), "unexpected argument \"fox\" (quote the prompt)")
        XCTAssertEqual(rejection(["x", "--lora-scale", "1"]), "--lora-scale goes after the --lora it applies to")
    }

    func testPromptIsRequiredFirst() {
        XCTAssertEqual(rejection([]), "missing prompt")
        XCTAssertEqual(rejection([" "]), "missing prompt")
        XCTAssertEqual(rejection(["--seed", "4", "a fox"]), "the prompt goes first, before --seed")
    }

    func testHelpIsNotAnError() throws {
        for arguments in [["--help"], ["-h"], ["x", "--help"]] {
            guard case .help = try ImageGenCommandLine.parse(arguments) else { return XCTFail("\(arguments)") }
        }
    }

    // MARK: - helpers

    private func generate(_ arguments: [String]) throws -> (ImageGenRequest, URL?) {
        guard case .generate(let request, let output) = try ImageGenCommandLine.parse(arguments) else {
            throw ImageGenUsageError(message: "help")
        }
        return (request, output)
    }

    private func rejection(_ arguments: [String]) -> String? {
        do {
            _ = try ImageGenCommandLine.parse(arguments)
            return nil
        } catch {
            return (error as? ImageGenUsageError)?.message ?? "\(error)"
        }
    }
}
