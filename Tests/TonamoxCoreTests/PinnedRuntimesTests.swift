import XCTest
@testable import TonamoxCore

/// The hand-kept engine versions the battery records as `pinned` must follow the pins they describe.
final class PinnedRuntimesTests: XCTestCase {
    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    private var fork: URL { root.deletingLastPathComponent().appendingPathComponent("LocalLLMClient-tonamox") }

    func testLlamaCppBuildMatchesTheForkManifest() throws {
        let manifest = try String(contentsOf: fork.appendingPathComponent("Package.swift"), encoding: .utf8)
        XCTAssertTrue(manifest.contains("let llamaVersion = \"\(PinnedRuntimes.llamaCppBuild)\""),
                      "The fork's Package.swift no longer builds llama.cpp \(PinnedRuntimes.llamaCppBuild)")
    }

    func testLlamaCppCommitAndWrapperAppearInTheForkNotes() throws {
        let notes = try String(contentsOf: fork.appendingPathComponent("TONAMOX-FORK.md"), encoding: .utf8)
        XCTAssertTrue(notes.contains("Tag `\(PinnedRuntimes.llamaCppBuild)`, commit `\(PinnedRuntimes.llamaCppCommit)`"))
        XCTAssertTrue(PinnedRuntimes.localLLMClientVersion.hasPrefix("LocalLLMClient 0.5.0 edc39ef"))
        XCTAssertTrue(notes.contains("revision `edc39ef` (tag 0.5.0)"))
    }

    func testForkStillLeavesTheReportedDefaultsAlone() throws {
        let sources = fork.appendingPathComponent("Sources/LocalLLMClientLlama")
        let context = try String(contentsOf: sources.appendingPathComponent("Context.swift"), encoding: .utf8)
        XCTAssertTrue(context.contains("llama_sampler_init_min_p(1 - parameter.topP"))
        XCTAssertFalse(context.contains("flash_attn"))
        XCTAssertFalse(context.contains("type_k"))
        XCTAssertFalse(context.contains("type_v"))
        let model = try String(contentsOf: sources.appendingPathComponent("Model.swift"), encoding: .utf8)
        XCTAssertTrue(model.contains("#if targetEnvironment(simulator)\n        model_params.n_gpu_layers = 0\n#endif"))
        XCTAssertEqual(model.components(separatedBy: "n_gpu_layers").count, 2)
    }

    func testMLXVersionsMatchTheAppProjectPins() throws {
        let resolved = root.appendingPathComponent(
            "Sources/TonamoxExample/TonamoxExample.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved")
        let pins = try Self.versions(in: Data(contentsOf: resolved))
        XCTAssertEqual(pins["mlx-swift"], PinnedRuntimes.mlxSwiftVersion)
        XCTAssertEqual(pins["mlx-swift-lm"], PinnedRuntimes.mlxSwiftLMVersion)
    }

    private struct Resolved: Decodable {
        struct Pin: Decodable {
            struct Revision: Decodable { let version: String? }
            let identity: String
            let state: Revision
        }
        let pins: [Pin]
    }

    private static func versions(in data: Data) throws -> [String: String] {
        let pins = try JSONDecoder().decode(Resolved.self, from: data).pins
        return Dictionary(pins.compactMap { pin in pin.state.version.map { (pin.identity, $0) } }) { first, _ in first }
    }
}
