import XCTest
import TonamoxCore
@testable import TonamoxImageGen

/// Against listings and Unet metadata recorded from huggingface.co on 2026-12-25.
final class ImageModelSuggestionTests: XCTestCase {
    private typealias Fixtures = CoreMLDiffusionFixtures
    private static let phone = DevicePreset(id: "test-phone", displayName: "iPhone 17 Pro Max", platform: .iOS,
                                            totalMemoryGB: 12, budgetGB: 6.0, isMeasured: true, source: "test")

    private var everySuggestion: [ImageModelSuggestion] {
        ImageModelSuggestion.runnable + ImageModelSuggestion.awaitingEngine
    }

    private func listing(_ suggestion: ImageModelSuggestion) throws -> HFRepoInfo {
        let name = suggestion.id.replacingOccurrences(of: "/", with: "_") + "__listing"
        return try XCTUnwrap(HFRepoInfo.parse(try Fixtures.data(name)), name)
    }

    /// The report the inspector builds, without the network.
    private func report(_ suggestion: ImageModelSuggestion) throws -> CoreMLDiffusionRepoReport {
        let info = try listing(suggestion)
        let variants = try CoreMLDiffusionLayout.folders(in: info.files).map { folder in
            let path = folder.path.replacingOccurrences(of: "/", with: "~")
            let unet = try Fixtures.unet(suggestion.id.replacingOccurrences(of: "/", with: "_") + "__\(path)__Unet")
            return CoreMLDiffusionRules.evaluate(folder, unet: unet, listing: info, on: Self.phone, osMajor: 18)
        }
        return CoreMLDiffusionRepoReport(repoID: info.repoID, revision: info.revision ?? "", variants: variants,
                                         unsupportedReason: nil)
    }

    func testIDsAreValidRepositoriesAndUnique() {
        let ids = everySuggestion.map(\.id)

        XCTAssertEqual(Set(ids.map { $0.lowercased() }).count, ids.count)
        for id in ids {
            XCTAssertEqual(ModelCompatibilityChecker.repoID(from: id), id)
        }
        XCTAssertFalse(ids.contains(CoreMLDiffusionModel.stableDiffusion21Base.repoID), "already in the picker")
    }

    func testCardLinksPointAtTheRepository() {
        for suggestion in everySuggestion {
            XCTAssertEqual(suggestion.cardURL.absoluteString, "https://huggingface.co/\(suggestion.id)")
        }
    }

    func testRunnableSuggestionsPassTheRulesAndMatchTheirListing() throws {
        XCTAssertFalse(ImageModelSuggestion.runnable.isEmpty)
        for suggestion in ImageModelSuggestion.runnable {
            guard case .coreML(let bytes, let acceptsPicture) = suggestion.availability else {
                XCTFail("\(suggestion.id) has no engine")
                continue
            }
            let best = try XCTUnwrap(try report(suggestion).recommended, suggestion.id)

            XCTAssertTrue(best.verdict.isRunnable, "\(suggestion.id): \(best.findings)")
            XCTAssertNil(try listing(suggestion).gatedMode, suggestion.id)
            XCTAssertEqual(suggestion.inspectableRepoID, suggestion.id)
            XCTAssertEqual(best.folder.downloadBytes, bytes, suggestion.id)
            XCTAssertEqual(best.folder.imageEncoderBytes != nil, acceptsPicture, suggestion.id)
            XCTAssertEqual(best.licenseName, suggestion.licenseName)
        }
    }

    func testOnlyTheKnownCaveatsAreLeft() throws {
        let caveats = try ImageModelSuggestion.runnable.reduce(into: [String: [String]]()) { result, suggestion in
            let best = try XCTUnwrap(try report(suggestion).recommended)
            let rules = best.findings.filter { $0.level == .caveat }.map(\.rule)
            if !rules.isEmpty { result[suggestion.id] = rules }
        }

        XCTAssertEqual(caveats, ["CommuniDev/sd-turbo-coreml": ["R18"], "kessenma/coreml-bk-sdm-tiny": ["R10"]])
    }

    func testSuggestionsWithoutAnEngineOfferNothingToInspectOrDownload() throws {
        XCTAssertFalse(ImageModelSuggestion.awaitingEngine.isEmpty)
        for suggestion in ImageModelSuggestion.awaitingEngine {
            guard case .missing(let reason, let bytes, _) = suggestion.availability else {
                XCTFail("\(suggestion.id) claims an engine")
                continue
            }
            let info = try listing(suggestion)

            XCTAssertNil(suggestion.inspectableRepoID)
            XCTAssertFalse(reason.isEmpty)
            XCTAssertTrue(CoreMLDiffusionLayout.folders(in: info.files).isEmpty, "Core ML could run it: list it above")
            XCTAssertEqual(info.files.compactMap(\.sizeBytes).reduce(0, +), bytes, suggestion.id)
            XCTAssertEqual(info.licenseID, suggestion.licenseName)
            XCTAssertNil(info.gatedMode, suggestion.id)
        }
    }

    func testLicenseSummariesIncludeWhatTheCardsAdd() {
        let notes = everySuggestion.reduce(into: [String: String]()) { $0[$1.id] = $1.licenseNote }

        XCTAssertEqual(notes, [
            "darkmaniac7/TokForge-DreamShaper-8-CoreML-6bit":
                "Its author adds: no selling the model or merges of it.",
            "darkmaniac7/TokForge-RealisticVision-5.1-CoreML-6bit":
                "Its author adds: credit required, no selling the model or merges of it.",
            "CommuniDev/sd-turbo-coreml": "Commercial use needs registration.",
            "jc-builds/Z-Image-Turbo-iOS":
                "Its VAE is FLUX.1-dev, non-commercial use only; its text encoder is under Tongyi-Qianwen.",
        ])
        for suggestion in everySuggestion {
            let expected = ["License: \(suggestion.licenseName)", suggestion.licenseNote].compactMap { $0 }
            XCTAssertEqual(suggestion.licenseSummary, expected.joined(separator: ". "))
        }
    }

    func testResultsBelowTheSuggestionsLeaveThemOut() throws {
        let suggested = try XCTUnwrap(ImageModelSuggestion.runnable.first).id
        let hits = ["o/first", suggested, suggested.uppercased(), "o/last"].map(hit)

        XCTAssertEqual(ImageModelSuggestion.removingSuggested(from: hits).map(\.id), ["o/first", "o/last"])
        let onlySuggested = ImageModelSuggestion.runnable.map { hit($0.id) }
        XCTAssertTrue(ImageModelSuggestion.removingSuggested(from: onlySuggested).isEmpty)
    }

    private func hit(_ id: String) -> CoreMLDiffusionSearchHit {
        CoreMLDiffusionSearchHit(id: id, revision: nil, downloads: 0, likes: 0, isGated: false,
                                 candidateFolders: ["compiled"], unsupportedReason: nil)
    }

    func testTheMemoryProblemDependsOnTheDevice() throws {
        let ernie = try XCTUnwrap(ImageModelSuggestion.awaitingEngine.first { $0.id.contains("ERNIE") })
        let bonsai = try XCTUnwrap(ImageModelSuggestion.awaitingEngine.first { $0.id.contains("bonsai") })
        let builtForCoreML = try XCTUnwrap(ImageModelSuggestion.runnable.first)

        XCTAssertEqual(ernie.memoryProblem(budgetGB: 6),
                       "Its card says about 7 GB in memory; the budget here is 6.0 GB.")
        XCTAssertNil(ernie.memoryProblem(budgetGB: 20))
        XCTAssertNil(bonsai.memoryProblem(budgetGB: 1), "its card gives no figure")
        XCTAssertNil(builtForCoreML.memoryProblem(budgetGB: 1))
    }
}
