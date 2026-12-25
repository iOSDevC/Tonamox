import Foundation
import Testing
@testable import TonamoxCore

/// Which GGUF version a repo recommends when quality and memory pull apart, and what the report says about it.
@Suite("Recommended version")
struct RecommendedVersionTests {

    // MARK: Order

    @Test func theLargestOfThreeBitsOrMoreWithMarginWins() {
        #expect(Self.pick([("m-Q2_K_XL.gguf", 5, .good), ("m-Q3_K_S.gguf", 3, .excellent), ("m-Q3_K_M.gguf", 4, .good),
                           ("m-Q4_K_M.gguf", 6, .marginal)]) == "m-Q3_K_M.gguf")
    }

    @Test func aTightThreeBitVersionBeatsAComfortableTwoBitOne() {
        #expect(Self.pick([("m-IQ2_XXS.gguf", 3, .excellent), ("m-Q3_K_S.gguf", 5, .marginal),
                           ("m-Q4_K_M.gguf", 6, .marginal)]) == "m-Q3_K_S.gguf")
    }

    @Test(arguments: ["m-BF16.gguf", "m-F16.gguf", "m-Q8_0.gguf", "m-MXFP4.gguf"])
    func aTightLargerVersionCountsAsThreeBitsOrMore(path: String) {
        #expect(Self.pick([("m-Q2_K.gguf", 1, .excellent), (path, 5, .marginal)]) == path)
    }

    @Test(arguments: ["m-IQ2_XXS.gguf", "m-Q2_K_XL.gguf", "m-UD-IQ1_S.gguf", "m-AD-IQ2_V2.gguf", "m-TQ1_0.gguf"])
    func aLowBitVersionIsTheLastResort(path: String) {
        #expect(Self.pick([(path, 3, .excellent), ("m-Q3_K_S.gguf", 5, .marginal)]) == "m-Q3_K_S.gguf")
        #expect(Self.pick([(path, 3, .excellent), ("m-Q3_K_S.gguf", 9, .tooLarge)]) == path)
        #expect(Self.pick([(path, 3, .excellent), ("m-Q3_K_S.gguf", 9, .streamingRequired)]) == path)
    }

    @Test func amongLowBitVersionsTheLargestWithMarginStays() {
        #expect(Self.pick([("m-IQ1_S.gguf", 2, .excellent), ("m-Q2_K.gguf", 3, .good),
                           ("m-Q4_K_M.gguf", 9, .tooLarge)]) == "m-Q2_K.gguf")
    }

    @Test func anUnlabelledFileBehavesAsBefore() {
        #expect(Self.pick([("m-Q2_K.gguf", 3, .excellent), ("m.gguf", 4, .good)]) == "m.gguf")
        #expect(Self.pick([("m-Q2_K.gguf", 3, .excellent), ("m.gguf", 5, .marginal)]) == "m-Q2_K.gguf")
    }

    @Test func aSubfolderOrIncompleteVersionDoesNotReplaceALowBitOne() {
        #expect(Self.pick([("m-Q2_K.gguf", 3, .excellent), ("big/m-Q4_K_M.gguf", 4, .good),
                           ("m-Q4_0-00001-of-00002.gguf", 4, .good)]) == "m-Q2_K.gguf")
    }

    // MARK: Mixture of experts

    @Test func expertOffloadDoesNotCountAsLoadingFully() {
        let low = Self.fit("m-UD-IQ1_S.gguf", 5, .marginal)
        let offloaded = Self.fit("m-Q4_K_M.gguf", 9, .marginal, offload: true)
        #expect(QuantFit.recommended(in: [low, offloaded])?.id == low.id)
    }

    @Test func aRepoThatOnlyRunsWithExpertOffloadKeepsItsSmallestVersion() {
        let fits = [Self.fit("m-UD-IQ1_S.gguf", 9, .marginal, offload: true),
                    Self.fit("m-UD-IQ2_M.gguf", 11, .marginal, offload: true),
                    Self.fit("m-Q4_K_M.gguf", 20, .marginal, offload: true)]
        #expect(QuantFit.recommended(in: fits)?.id == "m-UD-IQ1_S.gguf")
    }

    @Test func aUsableRepoNeverLosesItsRecommendation() {
        let ratings: [ModelFitLevel] = [.excellent, .good, .marginal, .streamingRequired, .tooLarge]
        for low in ratings {
            for high in ratings {
                for offload in [false, true] {
                    let fits = [Self.fit("m-IQ2_M.gguf", 2, low, offload: offload),
                                Self.fit("m-Q4_K_M.gguf", 4, high, offload: offload)]
                    #expect(QuantFit.recommended(in: fits) != nil, "\(low) \(high) \(offload)")
                }
            }
        }
        #expect(QuantFit.recommended(in: []) == nil)
    }

    @Test func inklingKeepsItsOneBitVersionOnAnIPhoneAndSaysWhatItCosts() throws {
        let report = CompatibilityEvaluator.evaluate(try InklingFixture.snapshot(), on: .iPhone17Pro)
        #expect(report.recommendedQuant?.option.label == "IQ1_S")
        #expect(report.status == .runnableWithCaveats)
        #expect(report.headline == "Fits with expert offload on iPhone 17 Pro (12 GB)")
        #expect(Self.lowBitFacts(report) == [.lowBitVersion(bits: 1)])
    }

    // MARK: Report

    @Test func aTightThreeBitVersionIsReportedAsTightWithoutTheQualityCaveat() throws {
        let report = Self.report([("m-Q2_K.gguf", 3_000_000_000), ("m-Q3_K_M.gguf", 5_500_000_000)])
        #expect(report.quantFits.map(\.memory.rating) == [.excellent, .marginal])
        #expect(report.recommendedQuant?.id == "m-Q3_K_M.gguf")
        #expect(report.suggestedEntry?.ggufFilename == "m-Q3_K_M.gguf")
        #expect(report.findings.first { $0.rule == "fit" }?.fit == .tight)
        #expect(report.status == .runnableWithCaveats)
        #expect(Self.lowBitFacts(report).isEmpty)
    }

    @Test func aLowBitRecommendationIsACaveatSaidOnce() throws {
        let report = Self.report([("m-Q2_K.gguf", 3_000_000_000), ("m-Q4_K_M.gguf", 9_000_000_000)])
        #expect(report.recommendedQuant?.id == "m-Q2_K.gguf")
        #expect(report.status == .runnableWithCaveats)
        let caveat = try #require(report.caveats.first)
        #expect(report.caveats.count == 1)
        #expect(caveat.rule == CompatibilityEvaluator.lowBitRuleID)
        #expect(caveat.fact == .lowBitVersion(bits: 2))
        #expect(report.headline == "2-bit version: much lower quality")
        #expect(caveat.detail.contains("marked as 3 bits or more loads fully on iPhone 17 Pro (12 GB)."), "\(caveat.detail)")
    }

    @Test func aQuantLikeModelNameIsNotTheBitWidth() {
        let roomy = Self.report([("Q2.5-Veltha-14B.Q4_K_M.gguf", 3_000_000_000),
                                 ("Q2.5-Veltha-14B.Q8_0.gguf", 9_000_000_000)])
        #expect(roomy.recommendedQuant?.option.label == "Q4_K_M")
        #expect(roomy.status == .runnable)
        #expect(Self.lowBitFacts(roomy).isEmpty)

        let tight = Self.report([("Q3-8B-Kintsugi.Q2_K.gguf", 3_000_000_000),
                                 ("Q3-8B-Kintsugi.Q4_K_M.gguf", 5_500_000_000)])
        #expect(tight.recommendedQuant?.option.label == "Q4_K_M")
    }

    @Test func noCaveatWhenAMilderVersionIsRecommendedOrNothingLoads() {
        let comfortable = Self.report([("m-Q2_K.gguf", 2_000_000_000), ("m-Q4_K_M.gguf", 3_000_000_000)])
        #expect(comfortable.recommendedQuant?.id == "m-Q4_K_M.gguf")
        #expect(comfortable.status == .runnable)
        #expect(Self.lowBitFacts(comfortable).isEmpty)

        let tooLarge = Self.report([("m-Q2_K.gguf", 30_000_000_000)])
        #expect(tooLarge.status == .notRunnable)
        #expect(Self.lowBitFacts(tooLarge).isEmpty)
    }

    // MARK: Helpers

    private static func fit(_ path: String, _ gigabytes: Double, _ rating: ModelFitLevel,
                            offload: Bool = false) -> QuantFit {
        let plan = ExpertOffloadPlan(residentGB: 2, residentWeightsGB: 1, mappedExpertsGB: gigabytes, cacheGB: 0.1,
                                     contextLength: 4096)
        let option = GGUFQuantGroup(paths: [path], label: HuggingFaceRepo.quantLabel(for: path),
                                    totalBytes: Int64(gigabytes * 1_073_741_824))
        return QuantFit(option: option, memory: FitEstimate(rating: rating, requiredGB: gigabytes, budgetGB: 6.4,
                                                            tokensPerSecond: nil, expertOffload: offload ? plan : nil))
    }

    private static func pick(_ files: [(String, Double, ModelFitLevel)]) -> String? {
        QuantFit.recommended(in: files.map { fit($0.0, $0.1, $0.2) })?.id
    }

    private static func report(_ files: [(String, Int64)]) -> CompatibilityReport {
        CompatibilityEvaluator.evaluate(Fixture.gguf(architecture: "qwen2", files: files), on: .iPhone17Pro)
    }

    private static func lowBitFacts(_ report: CompatibilityReport) -> [FindingFact] {
        report.findings.filter { $0.rule == CompatibilityEvaluator.lowBitRuleID }.compactMap(\.fact)
    }
}
