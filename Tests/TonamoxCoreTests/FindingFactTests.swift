import XCTest
@testable import TonamoxCore

/// Every checker finding carries a ``FindingFact`` whose English rendering is the finding's text, so an interface can
/// word the same fact in another language without parsing Core's English.
final class FindingFactTests: XCTestCase {

    private static let targets: [DevicePreset] = [.mac32GB, .iPhone4GB, .iPhone17Pro, .mac64GB,
                                                  .thisDevice(profile: HardwareProfile(totalMemoryGB: 8,
                                                                                       availableMemoryGB: 3,
                                                                                       deviceName: "iPhone"))]

    func testEveryCheckerFindingCarriesAFactThatRendersItsText() {
        var seen = Set<String>()
        for snapshot in Self.corpus {
            for target in Self.targets {
                for finding in CompatibilityEvaluator.evaluate(snapshot, on: target).findings {
                    guard let fact = finding.fact else {
                        XCTFail("\(snapshot.repoID) on \(target.id): no fact for \(finding.rule) “\(finding.title)”")
                        continue
                    }
                    XCTAssertEqual(fact.englishTitle(on: target), finding.title, "\(snapshot.repoID) \(finding.rule)")
                    XCTAssertEqual(fact.englishDetail(on: target), finding.detail, "\(snapshot.repoID) \(finding.rule)")
                    XCTAssertEqual(finding.fit, fact.fitVerdict, "\(snapshot.repoID) \(finding.rule)")
                    seen.insert(Self.caseName(fact))
                }
            }
        }
        // The corpus must keep reaching most cases, or the loop above proves little.
        XCTAssertTrue(seen.contains("draftModel"))
        XCTAssertGreaterThanOrEqual(seen.count, 45, seen.sorted().joined(separator: ", "))
    }

    func testFileSizesAreInDecimalGigabytes() {
        XCTAssertEqual(CompatibilityReport.gigabytesText(12_970_000_000), "12.97 GB")
    }

    func testOnlyFitFindingsCarryAVerdict() {
        for snapshot in Self.corpus {
            for finding in CompatibilityEvaluator.evaluate(snapshot, on: .iPhone4GB).findings {
                XCTAssertEqual(finding.fit != nil, finding.rule == "fit", "\(finding.rule) “\(finding.title)”")
            }
        }
    }

    func testLoadDiagnosisBlockersKeepTheirFact() {
        let header = GGUFHeader(version: 3, tensorCount: 1, declaredKeyCount: 1,
                                metadata: ["general.architecture": .string("not-an-arch")], isComplete: true)
        let blockers = GGUFLoadDiagnosis.blockers(for: header, path: "/tmp/x.gguf")

        XCTAssertEqual(blockers.first?.fact,
                       .architectureUnknown(architecture: "not-an-arch", build: PinnedRuntimes.llamaCppBuild))
        XCTAssertEqual(blockers.first?.rule, CompatibilityRules.ggufArchitectureRule.id)
    }

    func testUnreadableRepositoryKeepsTheFetchProblem() {
        let problem = FetchProblem(subject: .repository, statusCode: 401, message: "repository listing: HTTP 401")
        let report = CompatibilityEvaluator.evaluate(RepoSnapshot(repoID: "o/private", problems: [problem]), on: .mac32GB)

        XCTAssertEqual(report.findings.first?.fact, .repositoryUnreadable(problem))
        XCTAssertEqual(report.findings.first?.title, "Repository is private or needs a token")
        XCTAssertEqual(report.findings.first?.detail, "repository listing: HTTP 401")
    }

    func testEnglishOfFactsWithoutAFixture() {
        let target = DevicePreset.mac32GB
        let milestone = FindingFact.architectureNeedsLaterBuild(architecture: "x", build: "b99999", date: "2027-01-01",
                                                                change: "added x", pinned: "b12655")
        XCTAssertEqual(milestone.englishTitle(on: target), "Architecture `x` needs llama.cpp b99999")
        XCTAssertEqual(milestone.englishDetail(on: target), "llama.cpp b99999 (2027-01-01) added x; Tonamox pins b12655 "
                       + "via LocalLLMClient, whose loader rejects an unknown architecture.")
        XCTAssertEqual(FindingFact.splitQuantsUnusable(labels: ["Q4_K_M"]).englishTitle(on: target),
                       "1 split quant unusable")
        XCTAssertEqual(FindingFact.splitQuantsUnusable(labels: ["Q4_K_M", "Q8_0"]).englishTitle(on: target),
                       "2 split quants unusable")
        XCTAssertEqual(FindingFact.repositoryUnreadable(nil).englishDetail(on: target), "No response.")
        XCTAssertEqual(FindingFact.customLicense(name: nil, link: nil).englishTitle(on: target),
                       "Custom license (no name given)")
    }

    func testExpertOffloadDetailNamesTheLookupTable() {
        let plan = ExpertOffloadPlan(residentGB: 2.3, residentWeightsGB: 1.5, mappedExpertsGB: 9.7, cacheGB: 0.1,
                                     contextLength: 2048)
        func detail(table: Double?) -> String {
            let fit = FitEstimate(rating: .marginal, requiredGB: 2.3, budgetGB: 6.4, tokensPerSecond: nil,
                                  expertOffload: plan, lookupTableGB: table)
            return FindingFact.fit(.weights, fit, tally: nil).englishDetail(on: .iPhone17Pro)
        }
        XCTAssertTrue(detail(table: nil).hasSuffix("Not measured on a device."), detail(table: nil))
        XCTAssertEqual(detail(table: 10.7),
                       detail(table: nil) + " Another 10.7 GB are read from storage as needed.")
    }

    func testEveryPresetCarriesItsBasis() {
        XCTAssertEqual(DevicePreset.classes.map(\.basis),
                       DevicePreset.classes.map { DeviceClass(rawValue: $0.id).map(BudgetBasis.fixedClass) })
        XCTAssertEqual(DevicePreset.classes.count, DeviceClass.allCases.count)
        let measured = DevicePreset.thisDevice(profile: HardwareProfile(totalMemoryGB: 8, availableMemoryGB: 3,
                                                                        deviceName: "iPhone"))
        XCTAssertEqual(measured.basis, .availableMemory)
        XCTAssertEqual(measured.source, "Measured now by HardwareProfile: memory this process can still allocate.")
        let custom = DevicePreset(id: "x", displayName: "X", platform: .macOS, totalMemoryGB: 8, budgetGB: 4,
                                  isMeasured: false, source: "Mine.")
        XCTAssertEqual(custom.basis, .unspecified)
    }

    // MARK: - Corpus

    private static func caseName(_ fact: FindingFact) -> String {
        String(String(describing: fact).prefix { $0 != "(" })
    }

    private static let llamaHeader = GGUFHeader(version: 3, tensorCount: 1, declaredKeyCount: 5, metadata: [
        "general.architecture": .string("llama"), "llama.block_count": .uint32(32),
        "llama.attention.head_count_kv": .uint32(8), "llama.attention.key_length": .uint32(128),
        "llama.context_length": .uint32(2048),
    ], isComplete: true)

    private static let partialHeader = GGUFHeader(version: 3, tensorCount: 291, declaredKeyCount: 40, metadata: [
        "general.architecture": .string("llama"), "llama.block_count": .uint32(32),
        "llama.context_length": .uint32(131072),
    ], isComplete: false)

    private static func listing(_ repoID: String, _ files: [(String, Int64)], tags: [String] = [],
                                pipeline: String? = "text-generation", license: String? = "apache-2.0",
                                licenseName: String? = nil, link: String? = nil, gated: String? = nil,
                                architecture: String? = nil) -> HFRepoInfo {
        HFRepoInfo(repoID: repoID, files: files.map { RepoFile(path: $0.0, sizeBytes: $0.1) }, tags: tags,
                   pipelineTag: pipeline, gatedMode: gated, licenseID: license, licenseName: licenseName,
                   licenseLink: link, ggufArchitecture: architecture)
    }

    private static let corpus: [RepoSnapshot] = {
        var snapshots: [RepoSnapshot] = [
            // MLX: unmapped prefixes, towers, registered types, longrope, rope, sliding window, extra GGUF.
            Fixture.mlx("o/qwen-visual", config: Fixture.qwen35Config,
                        weightMap: Fixture.weightMap(["visual": 2, "language_model": 2])),
            Fixture.mlx("o/vlm", config: Fixture.config(type: "qwen2_vl"),
                        weightMap: Fixture.weightMap(["vision_tower": 2, "language_model": 2])),
            Fixture.mlx("o/towers", config: Fixture.config(type: "llama"),
                        weightMap: Fixture.weightMap(["model": 2, "vision_tower": 1, "audio_tower": 1])),
            Fixture.mlx("o/draft", config: Fixture.config(type: "qwen3", extra: #", "architectures": ["DFlash2DraftModel"]"#),
                        weightMap: nil),
            Fixture.mlx("o/unknown-type", config: Fixture.config(type: "not_a_type"), weightMap: nil),
            Fixture.mlx("o/foreign", config: Fixture.config(
                type: "llama", quantized: false, extra: #", "quantization_config": {"quant_method": "awq"}"#),
                weightMap: nil),
            Fixture.mlx("o/no-type", config: Fixture.facts(#"{"num_hidden_layers": 2}"#), weightMap: nil),
            Fixture.mlx("o/no-config", config: nil, weightMap: nil),
            Fixture.mlx("o/longrope", config: Fixture.config(
                type: "phi3", extra: #", "rope_scaling": {"type": "longrope", "short_factor": [1]}"#), weightMap: nil),
            Fixture.mlx("o/longrope-ok", config: Fixture.config(
                type: "phi3", extra: #", "rope_scaling": {"type": "longrope", "short_factor": [1], "long_factor": [1], "#
                    + #""original_max_position_embeddings": 4096}"#), weightMap: nil),
            Fixture.mlx("o/rope", config: Fixture.config(
                type: "llama", extra: #", "rope_scaling": {"type": "dynamic", "factor": 2}"#), weightMap: nil),
            Fixture.mlx("o/rope-crash", config: Fixture.config(
                type: "qwen2", extra: #", "rope_scaling": {"type": "nonsense", "factor": 2}"#), weightMap: nil),
            Fixture.mlx("o/sliding", config: Fixture.config(
                type: "gemma3_text", extra: #", "sliding_window": 512, "sliding_window_pattern": 6, "#
                    + #""max_position_embeddings": 2048"#), weightMap: nil),
            Fixture.mlx("o/also-gguf", config: Fixture.config(type: "llama"), weightMap: nil,
                        extraFiles: ["m-Q4_K_M.gguf"]),
        ]
        var stale = Fixture.mlx("o/stale", config: Fixture.config(type: "llama"), weightMap: nil)
        stale.weightMap = Fixture.weightMap(["model": 4])
        snapshots.append(stale)
        var extra = Fixture.mlx("o/extra", config: Fixture.config(type: "llama"),
                                weightMap: Fixture.weightMap(["model": 2]),
                                extraFiles: ["consolidated.safetensors"])
        extra.extraTensorCounts = ["consolidated.safetensors": 3]
        snapshots.append(extra)
        var missing = Fixture.mlx("o/missing", config: Fixture.config(type: "llama"),
                                  weightMap: ["a.weight": "model-1.safetensors", "b.weight": "sub/model-2.safetensors"])
        missing.listing = HFRepoInfo(repoID: "o/missing", files: missing.listing?.files.filter {
            $0.path != "sub/model-2.safetensors"
        } ?? [], tags: ["mlx"], licenseID: "mit")
        snapshots.append(missing)
        var configProblem = Fixture.mlx("o/config-401", config: nil, weightMap: nil)
        configProblem.problems = [FetchProblem(subject: .config, statusCode: 401, message: "config.json: HTTP 401")]
        snapshots.append(configProblem)

        // Not MLX, not generative, no weights, image pipelines, licenses.
        snapshots.append(RepoSnapshot(
            repoID: "o/bert", listing: listing("o/bert", [("config.json", 466), ("pytorch_model.bin", 267_000_000)],
                                               tags: ["fill-mask", "sentence-transformers"], pipeline: "fill-mask",
                                               license: nil),
            configuration: Fixture.facts(#"{"model_type": "distilbert", "architectures": ["DistilBertForMaskedLM"]}"#)))
        snapshots.append(RepoSnapshot(
            repoID: "o/raw", listing: listing("o/raw", [("config.json", 4745), ("model.safetensors", 9_000_000_000)],
                                              tags: ["transformers"], license: "other", licenseName: "custom-1.0",
                                              link: "LICENSE"),
            configuration: Fixture.config(type: "llama", quantized: false,
                                          extra: #", "quantization_config": {"quant_method": "gptq"}"#)))
        snapshots.append(RepoSnapshot(repoID: "o/flux", listing: listing(
            "o/flux", [("transformer/0.safetensors", 6_000_000_000)], tags: ["mlx", "text-to-image"],
            pipeline: "text-to-image", license: "cc-by-nc-4.0", gated: "manual")))
        snapshots.append(RepoSnapshot(repoID: "o/empty", listing: listing("o/empty", [("README.md", 900)],
                                                                         license: "llama3", link: "https://x.test/l")))

        // GGUF: fits, too large, split, projector, partial header, unknown / clip / non-chat, header problem.
        snapshots.append(Fixture.gguf(header: llamaHeader, architecture: "llama", files: [
            ("m-Q2_K.gguf", 2_500_000_000), ("m-Q4_K_M.gguf", 4_000_000_000), ("m-Q8_0.gguf", 8_000_000_000),
            ("m-F16-00001-of-00002.gguf", 8_000_000_000), ("m-F16-00002-of-00002.gguf", 8_000_000_000),
            ("mmproj-m-f16.gguf", 600_000_000), ("m.imatrix.gguf", 5_000_000),
            ("sub/m-Q3_K_M.gguf", 3_000_000_000),
        ]))
        snapshots.append(Fixture.gguf(header: llamaHeader, architecture: "llama", files: [
            ("big-Q8_0.gguf", 70_000_000_000), ("big-Q4_K_M.gguf", 40_000_000_000),
        ]))
        snapshots.append(Fixture.gguf(header: llamaHeader, architecture: "llama", files: [
            ("s-Q4_K_M-00001-of-00002.gguf", 2_000_000_000), ("s-Q4_K_M-00002-of-00002.gguf", 2_000_000_000),
        ]))
        snapshots.append(Fixture.gguf(header: llamaHeader, architecture: "llama", files: [
            ("t-Q4_K_M-00001-of-00003.gguf", 2_000_000_000), ("t-Q4_K_M-00002-of-00003.gguf", 2_000_000_000),
        ]))
        snapshots.append(Fixture.gguf(header: llamaHeader, architecture: "llama", files: [
            ("u-Q2_K.gguf", 2_000_000_000), ("u-Q4_K_M-00001-of-00002.gguf", 2_000_000_000),
        ]))
        snapshots.append(Fixture.gguf(header: partialHeader, architecture: "llama", files: [("p-Q4_0.gguf", 900_000_000)]))
        for architecture in ["not-an-arch", "clip", "bert"] {
            snapshots.append(Fixture.gguf(architecture: architecture, files: [("a-Q4_0.gguf", 900_000_000)]))
        }
        var headerProblem = Fixture.gguf(architecture: "llama", files: [("h-Q4_0.gguf", 900_000_000)])
        headerProblem.problems = [FetchProblem(subject: .ggufHeader, statusCode: nil, message: "GGUF header: no HTTP response")]
        snapshots.append(headerProblem)

        // Adapters: certain (tag), probable (name only).
        snapshots.append(RepoSnapshot(repoID: "o/lora", listing: listing(
            "o/lora", [("m-F16.gguf", 100_000_000)], tags: ["gguf", "base_model:adapter:Org/Base"])))
        snapshots.append(RepoSnapshot(repoID: "o/m-LoRA-GGUF", listing: listing(
            "o/m-LoRA-GGUF", [("m-LoRA-F16.gguf", 100_000_000)], tags: ["gguf"])))

        // Unreadable repositories.
        snapshots.append(RepoSnapshot(repoID: "o/gone"))
        snapshots.append(RepoSnapshot(repoID: "o/404", problems: [
            FetchProblem(subject: .repository, statusCode: 404, message: "repository listing: not found (HTTP 404)"),
        ]))
        return snapshots
    }()
}
