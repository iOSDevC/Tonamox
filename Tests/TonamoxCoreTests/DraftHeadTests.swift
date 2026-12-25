import Foundation
import Testing
@testable import TonamoxCore

@Suite("Draft heads: speculative-decoding heads are neither the model nor a version of it")
struct DraftHeadTests {

    // MARK: The Inkling 2 Mini repos

    @Test func atomicChatInklingIsJudgedByItsModelFilesNotItsDraftHead() throws {
        let snapshot = try Self.inklingSnapshot(repoID: "AtomicChat/Inkling-2-Mini-GGUF", files: Self.atomicChatFiles)
        #expect(snapshot.ggufSamplePath == "Inkling-2-Mini-AD-IQ1_S.gguf")

        let report = CompatibilityEvaluator.evaluate(snapshot, on: .iPhone17Pro)

        #expect(report.artifact.kind == .standaloneModel)
        #expect(!report.blockers.contains { $0.rule == "gguf.architecture" })
        #expect(report.findings.contains { $0.title == "Architecture `inkling2_loop`" && $0.level == .info })
        #expect(!report.blockers.contains { $0.title.contains("dflash") })
        #expect(!report.quantFits.contains { $0.option.firstPath.contains("dspark") })
        #expect(report.quantFits.first?.option.firstPath == "Inkling-2-Mini-AD-IQ1_S.gguf")
        let note = try #require(report.findings.first { $0.title == "Draft head ignored" })
        #expect(note.level == .info)
        #expect(note.detail.contains("`dspark-Inkling-2-Mini-Q8_0.gguf` (0.50 GB)"))
        #expect(!report.findings.contains { $0.title == "Files not offered as versions" })
        #expect(report.artifact.excludedFiles.first { $0.path.hasPrefix("dspark") }?.kind == .auxiliary(.draftHead))
    }

    @Test func unslothInklingKeepsEveryDraftHeadOutOfTheVersions() throws {
        let snapshot = try Self.inklingSnapshot(repoID: "unsloth/Inkling-2-Mini-GGUF", files: Self.unslothFiles)
        #expect(snapshot.ggufSamplePath == "Inkling-2-Mini-UD-IQ1_S.gguf")

        let report = CompatibilityEvaluator.evaluate(snapshot, on: .iPhone17Pro)

        #expect(!report.blockers.contains { $0.rule == "gguf.architecture" })
        #expect(report.quantFits.map(\.option.label) == ["IQ1_S", "IQ1_M", "IQ2_XXS", "Q2_K_XL", "Q4_K_M"])
        let note = try #require(report.findings.first { $0.title == "3 draft heads ignored" })
        #expect(note.detail.contains("dspark-Inkling-2-Mini-Q8_0_Old.gguf"))
        #expect(note.detail.contains("dspark/dspark-Inkling-2-Mini-BF16.gguf"))
    }

    // MARK: MLX draft models

    /// The shape of the DFlash 2 conversions: a Qwen 3 `model_type`, few layers, no tokenizer.
    private static func mlxDraft(architecture: String = "DFlash2DraftModel", tags: [String] = [],
                                 baseModels: [String] = [], ggufs: [(String, Int64)] = []) -> RepoSnapshot {
        let files = [("config.json", 900), ("model.safetensors", 900_000_000)] + ggufs
        let listing = HFRepoInfo(repoID: "o/muse-draft-mlx", files: files.map { RepoFile(path: $0.0, sizeBytes: $0.1) },
                                 tags: ["mlx", "safetensors"] + tags, pipelineTag: "text-generation", libraryName: "mlx",
                                 licenseID: "apache-2.0", baseModels: baseModels)
        let config = Fixture.facts(#"""
            {"model_type": "qwen3", "architectures": ["\#(architecture)"], "quantization": {"bits": 4},
             "num_hidden_layers": 5, "num_key_value_heads": 8, "head_dim": 128, "max_position_embeddings": 40960}
            """#)
        return RepoSnapshot(repoID: "o/muse-draft-mlx", listing: listing, configuration: config,
                            singleFileHeader: Fixture.singleTensor)
    }

    @Test func anMLXDraftModelCannotRun() throws {
        let report = CompatibilityEvaluator.evaluate(Self.mlxDraft(baseModels: ["o/Muse-Glimmer"]), on: .mac32GB)

        #expect(report.status == .notRunnable)
        #expect(report.artifact.kind == .auxiliary(.draftHead))
        #expect(report.suggestedEntry == nil)
        let blocker = try #require(report.blockers.first)
        #expect(blocker.fact == .draftModel(architecture: "DFlash2DraftModel", target: "o/Muse-Glimmer"))
        #expect(blocker.detail.contains("speeds up its target model (`o/Muse-Glimmer`) and cannot answer on its own"))
    }

    @Test func aConvertedDraftDoesNotNameTheOriginalDraftAsItsTarget() throws {
        let report = CompatibilityEvaluator.evaluate(Self.mlxDraft(baseModels: ["z/Muse-Glimmer-DFlash2"]), on: .mac32GB)
        #expect(report.blockers.first?.fact == .draftModel(architecture: "DFlash2DraftModel", target: nil))
    }

    @Test func draftTagsDoNotMakeAModelADraft() {
        let snapshot = Self.mlxDraft(architecture: "Qwen3ForCausalLM",
                                     tags: ["dflash", "speculative-decoding", "draft-model"])
        let report = CompatibilityEvaluator.evaluate(snapshot, on: .mac32GB)
        #expect(report.status.isRunnable)
        #expect(report.artifact.kind == .standaloneModel)
    }

    @Test func aWholeGGUFModelNextToTheDraftIsTheOneJudged() throws {
        let header = try GGUFHeaderParser.parse(GGUFBytes.qwen35(nextn: 0).encoded)
        var snapshot = Self.mlxDraft(ggufs: [("m-Q4_K_M.gguf", 5_000_000_000)])
        snapshot.ggufMetadata = header
        snapshot.ggufSamplePath = "m-Q4_K_M.gguf"

        let report = CompatibilityEvaluator.evaluate(snapshot, on: .mac32GB)

        #expect(report.status.isRunnable)
        #expect(report.weightFormat == .gguf)
        #expect(report.weightsFit == nil)
        #expect(report.suggestedEntry?.weightFormat == .gguf)
        #expect(report.suggestedEntry?.ggufFilename == "m-Q4_K_M.gguf")
    }

    @Test func aGGUFThatIsNoWholeModelDoesNotRescueTheDraft() throws {
        let halfASplit = Self.mlxDraft(ggufs: [("m-Q4_K_M-00001-of-00002.gguf", 3_000_000_000)])
        let blocker = try #require(CompatibilityEvaluator.evaluate(halfASplit, on: .mac32GB).blockers.first)
        #expect(blocker.fact == .draftModel(architecture: "DFlash2DraftModel", target: nil))

        let onlyADraft = Self.mlxDraft(ggufs: [("m-DFlash-Q8_0.gguf", 500_000_000)])
        #expect(CompatibilityEvaluator.evaluate(onlyADraft, on: .mac32GB).status == .notRunnable)
    }

    @Test func anUnconvertedDraftIsNamedAsADraftFirst() throws {
        let files = [RepoFile(path: "config.json", sizeBytes: 900),
                     RepoFile(path: "model.safetensors", sizeBytes: 900_000_000)]
        let listing = HFRepoInfo(repoID: "z/Muse-Glimmer-DFlash2", files: files, tags: ["safetensors"],
                                 pipelineTag: "text-generation", licenseID: "apache-2.0")
        let config = Fixture.facts(#"{"model_type": "qwen3", "architectures": ["DFlash2DraftModel"]}"#)
        let report = CompatibilityEvaluator.evaluate(
            RepoSnapshot(repoID: listing.repoID, listing: listing, configuration: config,
                         singleFileHeader: Fixture.singleTensor), on: .mac32GB)

        try #require(report.weightFormat == .unconvertedSafetensors)
        #expect(report.blockers.first?.fact == .draftModel(architecture: "DFlash2DraftModel", target: nil))
        #expect(HiddenResultReasons([report]).notChatModels == 1)
    }

    // MARK: Names

    @Test(arguments: [
        "dspark-Inkling-2-Mini-Q8_0.gguf", "dspark-Inkling-2-Mini-Q8_0_Old.gguf", "dspark/dspark-Inkling-2-Mini-BF16.gguf",
        "Qwen3-8B-DFlash-Q8_0.gguf", "Qwen3.8-27B-DFlash2-BF16.gguf", "m.speculator.eagle3-F16.gguf", "m-draft-Q8_0.gguf", "mtp-m-Q8_0.gguf", "eagle3-m-F16.gguf",
        "Qwen3.8-27B-Uncensored-HauhauCS-Aggressive-FastMTP-32K.gguf", "m-FastMTP2-Q8_0.gguf", "m-fast-mtp-Q8_0.gguf",
        "m-Fast_MTP.gguf",
    ])
    func nameMarksADraftHead(path: String) {
        #expect(ModelArtifactClassifier.nameKind(of: path) == .auxiliary(.draftHead))
    }

    @Test(arguments: ["Inkling-2-Mini-AD-IQ1_S.gguf", "Qwen3.8-27B-MTP-Q4_K_M.gguf", "m-drafted-Q4_K_M.gguf",
                      "Qwen3.8-27B-Uncensored-HauhauCS-Aggressive-MTP-Q4_K_P.gguf", "Breakfast-MTP-Q4_K_M.gguf",
                      "m-fast-Q4_K_M.gguf", "m-Fast-7B-MTP-Q4_K_M.gguf"])
    func nameDoesNotMarkAModel(path: String) {
        #expect(ModelArtifactClassifier.nameKind(of: path) == nil)
    }

    // MARK: The HauhauCS FastMTP repo

    @Test func fastMTPSidecarIsNeitherSampledNorOfferedAsAVersion() throws {
        let snapshot = try Self.hauhauSnapshot()
        #expect(snapshot.ggufSamplePath == "\(Self.hauhauStem)-IQ2_M.gguf")

        let report = CompatibilityEvaluator.evaluate(snapshot, on: .iPhone17Pro)

        #expect(report.artifact.kind == .standaloneModel)
        #expect(report.quantFits.map(\.option.label) == [
            "IQ2_M", "Q2_K_P", "IQ3_XS", "IQ3_M", "Q3_K_P", "IQ4_XS", "Q4_K_P", "Q5_K_P", "Q6_K_P", "Q8_K_P",
        ])
        #expect(report.recommendedQuant == nil)
        #expect(report.status == .notRunnable)
        #expect(report.artifact.excludedFiles.first { $0.path.contains("FastMTP") }?.kind == .auxiliary(.draftHead))
    }

    // MARK: Unlabelled sidecars

    @Test func unlabelledFileFarSmallerThanEveryQuantIsListedButNotRecommended() throws {
        let header = try GGUFHeaderParser.parse(GGUFBytes.qwen35(nextn: 0).encoded)
        var snapshot = Fixture.gguf(header: header, files: [("m-NextN-32K.gguf", 900_000_000),
                                                            ("m-Q4_K_M.gguf", 22_000_000_000)])
        snapshot.ggufSamplePath = "m-Q4_K_M.gguf"

        let report = CompatibilityEvaluator.evaluate(snapshot, on: .mac32GB)

        #expect(report.quantFits.map(\.id) == ["m-NextN-32K.gguf", "m-Q4_K_M.gguf"])
        #expect(report.recommendedQuant?.id == "m-Q4_K_M.gguf")
        #expect(report.suggestedEntry?.jsonText().contains("m-Q4_K_M.gguf") == true)
    }

    @Test func unrecognisedSidecarNeitherMakesTheRepoRunnableNorIsOfferedForDownload() throws {
        let renamed = Self.hauhauFiles.map { ($0.0.replacingOccurrences(of: "FastMTP-32K.gguf", with: "NextN-32K.gguf"), $0.1) }
        let listing = HFRepoInfo(repoID: "m/m-GGUF", files: renamed.map { RepoFile(path: $0.0, sizeBytes: $0.1) },
                                 tags: ["gguf"], pipelineTag: "text-generation", licenseID: "apache-2.0")
        let snapshot = RepoSnapshot(repoID: "m/m-GGUF", listing: listing,
                                    ggufMetadata: try GGUFHeaderParser.parse(GGUFBytes.qwen35(nextn: 1).encoded),
                                    ggufSamplePath: ModelCompatibilityChecker.headerSamplePath(in: listing.files))

        let report = CompatibilityEvaluator.evaluate(snapshot, on: .iPhone17Pro)

        #expect(report.quantFits.contains { $0.id.hasSuffix("NextN-32K.gguf") })
        #expect(report.status == .notRunnable)
        let fit = try #require(report.findings.first { $0.rule == "fit" })
        #expect(fit.level == .blocker)
        #expect(fit.detail.contains("The smallest single-file version (IQ2_M)"))
        #expect(report.smallestQuant?.option.label == "IQ2_M")
        #expect(QuantFit.downloadChoices(in: report.quantFits).isEmpty)
    }

    @Test func unlabelledDwarfIsNotTheFallbackWhenEveryQuantIsSplit() throws {
        let header = try GGUFHeaderParser.parse(GGUFBytes.qwen35(nextn: 0).encoded)
        var snapshot = Fixture.gguf(header: header, files: [
            ("m-NextN-32K.gguf", 900_000_000),
            ("m-Q4_K_M-00001-of-00002.gguf", 9_000_000_000), ("m-Q4_K_M-00002-of-00002.gguf", 9_000_000_000),
        ])
        snapshot.ggufSamplePath = "m-Q4_K_M-00001-of-00002.gguf"

        let report = CompatibilityEvaluator.evaluate(snapshot, on: .iPhone17Pro)

        #expect(report.status == .notRunnable)
        #expect(report.findings.first { $0.rule == "fit" }?.level == .blocker)
    }

    @Test(arguments: [
        [("m.gguf", Int64(900_000_000))],
        [("m.gguf", Int64(900_000_000)), ("m-F16.gguf", Int64(1_800_000_000))],
        [("m-ternary.gguf", Int64(12_100_000_000)), ("m-Q8_0.gguf", Int64(12_400_000_000))],
        [("ggml-model-i2_s.gguf", Int64(1_190_000_000)), ("ggml-model-TQ2_0.gguf", Int64(1_200_000_000))],
        [("m-Q4_K_M.gguf", Int64(400_000_000)), ("m.gguf", Int64(1_600_000_000))],
    ])
    func unlabelledFileIsNotADwarfUnlessFarSmallerThanEveryQuant(files: [(String, Int64)]) {
        let groups = GGUFQuantGroup.groups(in: files.map { RepoFile(path: $0.0, sizeBytes: $0.1) })
        #expect(GGUFQuantGroup.unlabelledDwarfs(in: groups).isEmpty)
    }

    @Test func headerSampleSkipsAnUnlabelledDwarf() {
        let files = [RepoFile(path: "m-NextN-32K.gguf", sizeBytes: 900_000_000),
                     RepoFile(path: "m-IQ2_M.gguf", sizeBytes: 10_000_000_000)]
        #expect(ModelCompatibilityChecker.headerSamplePath(in: files) == "m-IQ2_M.gguf")
    }

    // MARK: Headers

    @Test func draftHeadReadForAnotherFileStaysOutOfTheVersions() throws {
        let header = try GGUFHeaderParser.parse(GGUFBytes.qwen35(nextn: 0).encoded)
        var snapshot = Fixture.gguf(header: header, files: [("helper-Q8_0.gguf", 400_000_000),
                                                            ("m-Q4_K_M.gguf", 5_000_000_000)])
        snapshot.ggufSamplePath = "m-Q4_K_M.gguf"
        snapshot.draftHeadPaths = ["helper-Q8_0.gguf"]

        let report = CompatibilityEvaluator.evaluate(snapshot, on: .mac32GB)

        #expect(report.quantFits.map(\.id) == ["m-Q4_K_M.gguf"])
        #expect(report.findings.contains { $0.title == "Draft head ignored" })
        #expect(report.status.isRunnable)
    }

    @Test func repoOfOnlyADraftHeadHasNoModelFile() throws {
        let header = try GGUFHeaderParser.parse(Self.dflashHeader().encoded)
        let report = CompatibilityEvaluator.evaluate(
            Fixture.gguf(header: header, files: [("dspark-m-Q8_0.gguf", 500_000_000)]), on: .mac32GB)

        #expect(report.artifact.kind == .auxiliary(.draftHead))
        #expect(report.artifact.signal == .ggufArchitecture)
        #expect(report.artifact.evidence == "`general.architecture` = `dflash`")
        #expect(report.status == .notRunnable)
        #expect(report.quantFits.isEmpty)
        #expect(report.blockers.contains { $0.title == "No model file, only a draft head (speculative decoding)" })
    }

    @Test func unnamedDraftHeadHeaderMarksTheFile() throws {
        let header = try GGUFHeaderParser.parse(Self.dflashHeader().encoded)
        let report = CompatibilityEvaluator.evaluate(
            Fixture.gguf(header: header, files: [("helper-Q8_0.gguf", 500_000_000)]), on: .mac32GB)

        #expect(report.artifact.kind == .auxiliary(.draftHead))
        #expect(report.quantFits.isEmpty)
    }

    @Test func draftNamedFileWhoseHeaderIsAModelIsAVersion() throws {
        let header = try GGUFHeaderParser.parse(GGUFBytes.qwen35(nextn: 0).encoded)
        let report = CompatibilityEvaluator.evaluate(
            Fixture.gguf(header: header, files: [("m-0.6B-draft-Q8_0.gguf", 700_000_000),
                                                 ("m-0.6B-draft-Q4_K_M.gguf", 400_000_000)]), on: .mac32GB)

        #expect(report.artifact == .standaloneModel)
        #expect(report.quantFits.map(\.id) == ["m-0.6B-draft-Q4_K_M.gguf", "m-0.6B-draft-Q8_0.gguf"])
        #expect(!report.findings.contains { $0.title.contains("draft head") })
    }

    @Test func importanceMatrixIsNeverTheSampleWhenAChatQuantExists() {
        let files = [RepoFile(path: "m-Draft-Q4_K_M.gguf", sizeBytes: 1_000),
                     RepoFile(path: "m-Draft-Q8_0.gguf", sizeBytes: 2_000),
                     RepoFile(path: "m-Draft-imatrix.gguf", sizeBytes: 100)]
        #expect(ModelCompatibilityChecker.headerSamplePath(in: files)?.contains("imatrix") == false)
    }

    @Test func mtpHeadCarryingItsTargetLayerCountStaysADraftHead() throws {
        var bytes = GGUFBytes(tensorCount: 34)
        bytes.key("general.architecture", .string) { $0.string("qwen35") }
        bytes.key("qwen35.block_count", .uint32) { $0.int(UInt32(49)) }
        let header = try GGUFHeaderParser.parse(bytes.encoded)
        var snapshot = Fixture.gguf(header: header, files: [("mtp-m-Q2S-B.gguf", 700_000_000)])
        snapshot.ggufSamplePath = "mtp-m-Q2S-B.gguf"

        let report = CompatibilityEvaluator.evaluate(snapshot, on: .mac32GB)

        #expect(report.artifact.kind == .auxiliary(.draftHead))
    }

    // MARK: Fixtures

    /// Sizes from the Hugging Face listing of 2026-11-25; subfolder `.gguf_file` copies are not GGUFs.
    static let atomicChatFiles: [(String, Int64)] = [
        ("BF16/Inkling-2-Mini-BF16-00001-of-00002.gguf", 45_009_715_968),
        ("BF16/Inkling-2-Mini-BF16-00002-of-00002.gguf", 7_216_793_792),
        ("Inkling-2-Mini-AD-IQ1_M.gguf", 7_263_669_856), ("Inkling-2-Mini-AD-IQ1_S.gguf", 6_881_463_904),
        ("Inkling-2-Mini-AD-IQ2_M.gguf", 8_665_091_680), ("Inkling-2-Mini-Q4_K_M.gguf", 17_382_541_440),
        ("Inkling-2-Mini-Q8_0.gguf", 27_736_934_144), ("dspark-Inkling-2-Mini-Q8_0.gguf", 503_857_696),
        ("mmproj-Inkling-2-Mini-BF16.gguf", 641_806_048), ("mmproj-Inkling-2-Mini-Q8_0.gguf", 345_911_008),
    ]

    static let unslothFiles: [(String, Int64)] = [
        ("Inkling-2-Mini-UD-IQ1_M.gguf", 8_024_442_304), ("Inkling-2-Mini-UD-IQ1_S.gguf", 7_764_293_056),
        ("Inkling-2-Mini-UD-IQ2_XXS.gguf", 8_486_237_632), ("Inkling-2-Mini-UD-Q2_K_XL.gguf", 9_138_716_608),
        ("Inkling-2-Mini-UD-Q4_K_M.gguf", 16_610_544_608),
        ("Mainline_Support/dspark-Inkling-2-Mini-Q8_0.gguf_file", 503_889_952),
        ("dspark-Inkling-2-Mini-Q8_0.gguf", 503_889_952), ("dspark-Inkling-2-Mini-Q8_0_Old.gguf", 402_278_560),
        ("dspark/dspark-Inkling-2-Mini-BF16.gguf", 647_792_800), ("imatrix_unsloth.gguf_file", 45_380_640),
        ("mmproj-BF16.gguf", 641_805_760), ("mmproj-F16.gguf", 639_348_160),
    ]

    static let hauhauStem = "Qwen3.8-27B-Uncensored-HauhauCS-Aggressive"

    /// HauhauCS/Qwen3.8-27B-Uncensored-HauhauCS-Aggressive-MTP-GGUF as the model card listed it on
    /// 2026-11-30; quant file names rebuilt from the card's labels, sizes in decimal GB.
    static let hauhauFiles: [(String, Int64)] = [
        ("\(hauhauStem)-FastMTP-32K.gguf", 903_000_000),
        ("\(hauhauStem)-IQ2_M.gguf", 10_320_000_000), ("\(hauhauStem)-Q2_K_P.gguf", 10_680_000_000),
        ("\(hauhauStem)-IQ3_XS.gguf", 12_180_000_000), ("\(hauhauStem)-IQ3_M.gguf", 12_790_000_000),
        ("\(hauhauStem)-Q3_K_P.gguf", 13_440_000_000), ("\(hauhauStem)-IQ4_XS.gguf", 15_710_000_000),
        ("\(hauhauStem)-Q4_K_P.gguf", 17_920_000_000), ("\(hauhauStem)-Q5_K_P.gguf", 20_220_000_000),
        ("\(hauhauStem)-Q6_K_P.gguf", 25_920_000_000), ("\(hauhauStem)-Q8_K_P.gguf", 31_460_000_000),
        ("mmproj-\(hauhauStem)-BF16.gguf", 930_000_000),
        ("FastMTP-PROVENANCE.json", 2_000), ("FastMTP-PROVENANCE.json.sig", 100),
        ("FastMTP-PROVENANCE.pem", 1_000), ("llama.cpp-fastmtp.patch", 40_000), ("SHA256SUMS", 1_500),
    ]

    static func hauhauSnapshot() throws -> RepoSnapshot {
        let repoID = "HauhauCS/Qwen3.8-27B-Uncensored-HauhauCS-Aggressive-MTP-GGUF"
        let listing = HFRepoInfo(repoID: repoID, files: hauhauFiles.map { RepoFile(path: $0.0, sizeBytes: $0.1) },
                                 tags: ["gguf", "mtp", "speculative-decoding", "fastmtp", "uncensored"],
                                 pipelineTag: "image-text-to-text", licenseID: "apache-2.0")
        let sample = ModelCompatibilityChecker.headerSamplePath(in: listing.files)
        return RepoSnapshot(repoID: repoID, listing: listing,
                            ggufMetadata: try GGUFHeaderParser.parse(GGUFBytes.qwen35(nextn: 1).encoded),
                            ggufSamplePath: sample)
    }

    /// The listing plus the header the checker reads from the file it samples.
    static func inklingSnapshot(repoID: String, files: [(String, Int64)]) throws -> RepoSnapshot {
        let listing = HFRepoInfo(repoID: repoID, files: files.map { RepoFile(path: $0.0, sizeBytes: $0.1) },
                                 tags: ["gguf", "imatrix", "conversational"], pipelineTag: "image-text-to-text",
                                 licenseID: "apache-2.0")
        let sample = ModelCompatibilityChecker.headerSamplePath(in: listing.files)
        return RepoSnapshot(repoID: repoID, listing: listing,
                            ggufMetadata: try GGUFHeaderParser.parse(inklingLoopHeader().encoded), ggufSamplePath: sample)
    }

    /// The model files' architecture.
    static func inklingLoopHeader() -> GGUFBytes {
        var file = GGUFBytes(tensorCount: 600)
        file.key("general.architecture", .string) { $0.string("inkling2_loop") }
        file.key("general.type", .string) { $0.string("model") }
        file.key("inkling2_loop.block_count", .uint32) { $0.int(UInt32(24)) }
        file.key("inkling2_loop.context_length", .uint32) { $0.int(UInt32(1_048_576)) }
        return file
    }

    /// Shaped like `dspark-Inkling-2-Mini-Q8_0.gguf`: a DFlash head says `general.type` = `model`.
    static func dflashHeader() -> GGUFBytes {
        var file = GGUFBytes(tensorCount: 58)
        file.key("general.architecture", .string) { $0.string("dflash") }
        file.key("general.type", .string) { $0.string("model") }
        file.key("dflash.block_count", .uint32) { $0.int(UInt32(3)) }
        file.key("dflash.context_length", .uint32) { $0.int(UInt32(1_048_576)) }
        file.key("dflash.attention.head_count_kv", .uint32) { $0.int(UInt32(8)) }
        file.key("dflash.attention.key_length", .uint32) { $0.int(UInt32(128)) }
        return file
    }
}
