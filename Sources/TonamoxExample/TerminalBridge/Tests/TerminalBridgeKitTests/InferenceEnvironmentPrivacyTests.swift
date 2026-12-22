import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct InferenceEnvironmentPrivacyTests {
    private static let containerPath =
        "/var/mobile/Containers/Data/Application/0F3A9C2E-7B1D-4E5F-9A8B-1C2D3E4F5A6B/Documents/Models/model.gguf"
    private static let macPath = "/Users/someone/Library/Containers/io.example/Data/model.gguf"

    @Test func fileNameIsReducedToItsLastComponent() {
        var environment = InferenceEnvironment(engine: "llamaCpp")
        environment.fileName = Self.containerPath
        #expect(environment.fileName == "model.gguf")
        environment.fileName = Self.macPath
        #expect(environment.fileName == "model.gguf")
        environment.fileName = "/"
        #expect(environment.fileName == nil)
        environment.fileName = "dir/.."
        #expect(environment.fileName == nil)
    }

    @Test func repoIDAcceptsOnlyOrgSlashRepo() {
        var environment = InferenceEnvironment(engine: "mlx")
        environment.repoID = "mlx-community/Qwen3-4B-4bit"
        #expect(environment.repoID == "mlx-community/Qwen3-4B-4bit")
        let refused = [Self.containerPath, "https://huggingface.co/org/repo", "org/repo?token=x", "../org", "a/b/c",
                       "~/models", "url/huggingface_co", "local"]
        #expect(refused.allSatisfy { value in
            var probe = environment
            probe.repoID = value
            return probe.repoID == nil
        })
    }

    @Test func storedPathsAreReducedWhenDecoded() throws {
        var object = try EnvironmentFixtures.json(EnvironmentFixtures.gguf())
        object["fileName"] = Self.containerPath
        object["repoID"] = Self.macPath
        let decoded = try EnvironmentFixtures.decode(InferenceEnvironment.self, from: object)
        #expect(decoded.fileName == "model.gguf")
        #expect(decoded.repoID == nil)
    }

    @Test func savedArchiveCarriesNoPath() throws {
        var environment = EnvironmentFixtures.gguf()
        environment.fileName = Self.containerPath
        environment.repoID = Self.macPath
        let report = EnvironmentFixtures.report(runs: [EnvironmentFixtures.run("a", environment)])
        let archive = try #require(CapabilityReportArchive.encode([report.modelKey: [report.level.rawValue: report]]))
        let text = String(decoding: archive, as: UTF8.self)
        #expect(text.contains("\"runs\""))
        #expect(!text.contains("/var/"))
        #expect(!text.contains("/Users/"))
        #expect(!text.contains("0F3A9C2E-7B1D-4E5F-9A8B-1C2D3E4F5A6B"))
    }
}
