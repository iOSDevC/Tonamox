import Foundation
import Testing
@testable import TonamoxCore

/// Shared with the other package's detector (`Tests/SharedFixtures`), so the two term lists cannot drift apart.
struct ModifiedModelNames: Decodable, Sendable {
    let terms: [String]
    let marked: [String]
    let unmarked: [String]

    static let shared: ModifiedModelNames = {
        let root = (0..<3).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        let url = root.appendingPathComponent("Tests/SharedFixtures/modified-model-names.json")
        guard let data = try? Data(contentsOf: url),
              let names = try? JSONDecoder().decode(ModifiedModelNames.self, from: data) else {
            return ModifiedModelNames(terms: [], marked: [], unmarked: [])
        }
        return names
    }()
}

@Suite struct UncensoredNamesTests {
    @Test func theSharedTableLoads() {
        #expect(ModifiedModelNames.shared.marked.count >= 33)
        #expect(ModifiedModelNames.shared.unmarked.count >= 24)
    }

    @Test func theTermsAreTheSharedOnes() {
        #expect(UncensoredNames.terms == ModifiedModelNames.shared.terms)
    }

    @Test(arguments: ModifiedModelNames.shared.terms)
    func everyTermMatchesOnItsOwn(_ term: String) {
        #expect(UncensoredNames.matches("x-" + term + "-y"))
    }

    @Test(arguments: ModifiedModelNames.shared.marked)
    func aMarkedNameIsUncensoredAsARepoAndAsATag(_ name: String) {
        #expect(CatalogEntry.looksUncensored(repoID: name, tags: []))
        #expect(CatalogEntry.looksUncensored(repoID: "o/m", tags: ["gguf", name]))
    }

    @Test(arguments: ModifiedModelNames.shared.unmarked)
    func anUnmarkedNameIsNot(_ name: String) {
        #expect(!CatalogEntry.looksUncensored(repoID: name, tags: ["gguf", name]))
    }

    @Test func aTermIsNotAssembledFromTwoTags() {
        #expect(!CatalogEntry.looksUncensored(repoID: "o/no", tags: ["refusal"]))
    }

    @Test(arguments: [("o/Qwen3-4B-heresy-GGUF", true), ("o/Qwen3-4B-GGUF", false)])
    func theSuggestedEntryCarriesTheFlag(repoID: String, expected: Bool) throws {
        let listing = HFRepoInfo(repoID: repoID, files: [RepoFile(path: "m-Q4_K_M.gguf", sizeBytes: 2_500_000_000)],
                                 tags: ["gguf"], pipelineTag: "text-generation", licenseID: "apache-2.0",
                                 ggufArchitecture: "qwen3")
        let report = CompatibilityEvaluator.evaluate(RepoSnapshot(repoID: repoID, listing: listing), on: .mac32GB)
        #expect(try #require(report.suggestedEntry).isUncensored == expected)
    }
}
