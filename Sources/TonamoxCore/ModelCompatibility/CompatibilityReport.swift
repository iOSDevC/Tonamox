import Foundation

// MARK: - FitEstimate

/// Memory fit on one device, from ``HardwareAnalyzer``.
public struct FitEstimate: Sendable, Equatable {
    public let rating: ModelFitLevel
    /// Weights + runtime overhead + KV cache at 2048 tokens (``Model/estimatedRuntimeMemoryGB``), or the
    /// diffusion peak for image pipelines.
    public let requiredGB: Double
    public let budgetGB: Double
    /// Bandwidth-bound decode estimate; `nil` when the device's bandwidth is unknown. For a mixture of experts,
    /// the low end of ``tokensPerSecondRange``.
    public let tokensPerSecond: Double?
    /// Uncalibrated decode range of a mixture of experts; `nil` for dense models.
    public let tokensPerSecondRange: ClosedRange<Double>?
    /// Set when it fits only with the routed experts mapped from the file; ``requiredGB`` is then the resident part.
    public let expertOffload: ExpertOffloadPlan?
    /// Only layer streaming would run it and the target does not offer it (``TargetOS/allowsLayerStreaming``), so
    /// ``rating`` is ``ModelFitLevel/tooLarge``.
    public let needsLayerStreaming: Bool
    /// The per-layer embedding table llama.cpp reads from storage, left out of ``requiredGB``; `nil` when none.
    public let lookupTableGB: Double?

    public init(rating: ModelFitLevel, requiredGB: Double, budgetGB: Double, tokensPerSecond: Double?,
                tokensPerSecondRange: ClosedRange<Double>? = nil, expertOffload: ExpertOffloadPlan? = nil,
                needsLayerStreaming: Bool = false, lookupTableGB: Double? = nil) {
        self.rating = rating
        self.requiredGB = requiredGB
        self.budgetGB = budgetGB
        self.tokensPerSecond = tokensPerSecond
        self.tokensPerSecondRange = tokensPerSecondRange
        self.expertOffload = expertOffload
        self.needsLayerStreaming = needsLayerStreaming
        self.lookupTableGB = lookupTableGB
    }

    /// `Good · 12.0 of 20.0 GB`, or `Expert offload · 2.4 of 6.4 GB (+4.6 GB mapped)`; with a lookup table,
    /// `, 10.7 GB read from storage` follows.
    public var summary: String {
        memorySummary + (lookupTableGB.map { String(format: ", %.1f GB read from storage", $0) } ?? "")
    }

    private var memorySummary: String {
        if let expertOffload {
            return String(format: "Expert offload · %.1f of %.1f GB (+%.1f GB mapped)", requiredGB, budgetGB,
                          expertOffload.mappedExpertsGB)
        }
        return String(format: "%@ · %.1f of %.1f GB", rating.label, requiredGB, budgetGB)
    }

    /// `~18 tok/s`, or `~37–75 tok/s (uncalibrated MoE range)`; `nil` without an estimate.
    public var decodeText: String? {
        if let range = tokensPerSecondRange {
            return String(format: "~%.0f–%.0f tok/s (uncalibrated MoE range)", range.lowerBound, range.upperBound)
        }
        return tokensPerSecond.map { String(format: "~%.0f tok/s", $0) }
    }
}

// MARK: - QuantFit

/// One GGUF quant with its own fit.
public struct QuantFit: Sendable, Equatable, Identifiable {
    public let option: GGUFQuantGroup
    public let memory: FitEstimate

    public var id: String { option.id }
    /// One file, or a split with every part listed. An incomplete split is listed but cannot be downloaded.
    public var isUsable: Bool { option.isComplete }

    /// Quants in a repo subfolder are not offered for download.
    public var isTopLevel: Bool { !option.firstPath.contains("/") }

    /// Top-level quants, whole or completely split, not rated too large: what the downloader can fetch and load.
    public static func downloadChoices(in fits: [QuantFit]) -> [QuantFit] {
        withoutSidecars(fits).filter { $0.isUsable && $0.memory.rating != .tooLarge && $0.isTopLevel }
    }

    /// Drops unlabelled files far smaller than every labelled quant (``GGUFQuantGroup/unlabelledDwarfs(in:)``).
    public static func withoutSidecars(_ fits: [QuantFit]) -> [QuantFit] {
        let dwarfs = GGUFQuantGroup.unlabelledDwarfs(in: fits.map(\.option))
        return fits.filter { !dwarfs.contains($0.id) }
    }

    /// The bit width its label states; `nil` for an unlabelled file.
    var labelledBits: Int? { option.label.flatMap(QuantHint.bits(of:)) }

    /// 1 or 2 bits per weight, where quality drops a lot.
    var isLowBit: Bool { labelledBits.map { $0 < 3 } ?? false }

    /// The largest usable quant with at least 20 % headroom, else the best-fitting usable quant. A 1-2 bit quant is
    /// picked only when none of 3 bits or more loads fully, even as a tight fit; expert offload and layer streaming
    /// do not count as loading fully. Top-level files first: a subfolder quant is picked only when no other is usable.
    /// An unlabelled file far smaller than every labelled quant (``GGUFQuantGroup/unlabelledDwarfs(in:)``) is never picked.
    public static func recommended(in fits: [QuantFit]) -> QuantFit? {
        let loadable = withoutSidecars(fits).filter(\.isUsable)
        let topLevel = loadable.filter(\.isTopLevel)
        let usable = topLevel.isEmpty ? loadable : topLevel
        guard let pick = largestComfortableOrBestFitting(in: usable) else { return nil }
        guard pick.isLowBit else { return pick }
        let milder = usable.filter { fit in
            fit.labelledBits.map { $0 >= 3 } ?? false
                && fit.memory.rating <= .marginal && fit.memory.expertOffload == nil
        }
        return largestComfortableOrBestFitting(in: milder) ?? pick
    }

    private static func largestComfortableOrBestFitting(in fits: [QuantFit]) -> QuantFit? {
        let comfortable = fits.filter { $0.memory.rating <= .good }
        return comfortable.max { $0.option.totalBytes < $1.option.totalBytes }
            ?? fits.min { ($0.memory.rating, $0.option.totalBytes) < ($1.memory.rating, $1.option.totalBytes) }
    }
}

// MARK: - ArchitectureFacts

/// A short description of the model for display.
public struct ArchitectureFacts: Sendable, Equatable {
    /// MLX `model_type` or GGUF `general.architecture`.
    public let family: String?
    public let layers: Int?
    public let trainedContext: Int?
    public let kvHeads: Int?
    public let headDim: Int?
    public let hasVision: Bool
    /// `4-bit` for MLX; the quant labels for GGUF.
    public let quantization: String?
    /// Cache per layer type, from `config.json` or a GGUF header that lists its sliding-window layers; `nil` when
    /// the layer count is unknown and for a GGUF sized uniformly.
    public let kvLayers: KVCacheLayout?
    /// Mixture-of-experts routing measured from the tensor sizes; `nil` for dense models.
    public let experts: ExpertRouting?
}

// MARK: - CompatibilityReport

/// The checker's answer for one repository on one device.
public struct CompatibilityReport: Sendable {
    public let repoID: String
    public let target: DevicePreset
    public let weightFormat: DetectedFormat
    /// How Tonamox would load it (`text` / `vision`); `nil` when it cannot.
    public let modelCategory: Model.Category?
    public let status: CompatibilityVerdict
    /// Blockers first, then caveats, then info.
    public let findings: [CompatibilityFinding]
    public let overview: ArchitectureFacts
    /// Bytes loaded for MLX / image pipelines (weight-map files).
    public let weightsBytes: Int64?
    public let weightsFit: FitEstimate?
    /// Every GGUF quant, smallest first, each with its fit.
    public let quantFits: [QuantFit]
    /// The `models.json` entry, when the model can run.
    public let suggestedEntry: CatalogEntry?
    /// `cardData.license`, `license_name` and HF's gating mode, as listed.
    public let licenseID: String?
    public let licenseName: String?
    public let gatedMode: String?
    /// What the repo is: a standalone model, an adapter (LoRA) for a base model, or only auxiliary files.
    public let artifact: ArtifactClassification
    /// The models this one derives from, as its card lists them; empty when it lists none.
    public let baseModels: [String]

    public var blockers: [CompatibilityFinding] { findings.filter { $0.level == .blocker } }
    public var caveats: [CompatibilityFinding] { findings.filter { $0.level == .caveat } }

    /// The first thing a user should read: the first blocker or caveat, else how it fits.
    public var headline: String {
        if let first = blockers.first ?? caveats.first { return first.title }
        if status == .unknown { return "Could not read the repository" }
        if let fit = bestFit { return "\(modelCategory?.rawValue.capitalized ?? "Model") · \(fit.summary)" }
        return status.label
    }

    /// The fit that decides: the whole model for MLX, the recommended quant for GGUF.
    public var bestFit: FitEstimate? {
        weightsFit ?? QuantFit.recommended(in: quantFits)?.memory
    }

    /// The quant the suggested entry downloads; `nil` when nothing can run here.
    public var recommendedQuant: QuantFit? {
        guard let path = suggestedEntry?.ggufFilename else { return nil }
        return quantFits.first { $0.option.firstPath == path }
    }

    /// The smallest loadable quant (any quant when every one is an incomplete split), for "nothing fits" answers.
    public var smallestQuant: QuantFit? {
        let fits = QuantFit.withoutSidecars(quantFits)
        let usable = fits.filter(\.isUsable)
        return (usable.isEmpty ? fits : usable).min { $0.option.totalBytes < $1.option.totalBytes }
    }

    /// Set when Hugging Face answered HTTP 429 to any read: the report says nothing about the repo, so ask again
    /// later instead of keeping it.
    public var rateLimitProblem: FetchProblem? {
        findings.lazy.compactMap { finding in
            guard case .repositoryUnreadable(let problem?)? = finding.fact, problem.isRateLimited else { return nil }
            return problem
        }.first
    }

    public var huggingFaceURL: URL? { URL(string: "https://huggingface.co/\(repoID)") }

    /// `12.34 GB`: the size of a file in decimal gigabytes, like Hugging Face and the system's storage figures.
    /// Memory figures are binary, so a large file can read higher than the memory it needs.
    public static func gigabytesText(_ bytes: Int64) -> String {
        String(format: "%.2f GB", Double(bytes) / 1_000_000_000)
    }
}

// MARK: - Evaluator

/// Turns a fetched snapshot into a report for a device. Pure: re-run it to switch devices without refetching.
public enum CompatibilityEvaluator {

    /// The rule id of the caveat for a recommended version of 1 or 2 bits (``FindingFact/lowBitVersion(bits:)``).
    public static let lowBitRuleID = "quality"

    public static func evaluate(_ snapshot: RepoSnapshot, on target: DevicePreset) -> CompatibilityReport {
        guard snapshot.listing != nil, snapshot.rateLimitProblem == nil else { return unreadable(snapshot, target: target) }
        let input = RuleInput(snapshot: snapshot, target: target)

        let isModel = input.artifact.kind.isStandaloneModel
        let weightsBytes = input.weightFormat == .gguf ? nil : input.safetensorsBytes
        // An adapter's or projector's own size says nothing about running a model.
        let weightsFit = isModel ? weightsBytes.flatMap { weightsEstimate(input, bytes: $0) } : nil
        let quantFits = input.weightFormat == .gguf ? input.quantGroups.map { quantFit($0, input: input) } : []

        var findings = artifactFindings(input) + CompatibilityRules.all.flatMap { $0.findings(for: input) }
        if isModel {
            findings += fitFindings(input, weightsFit: weightsFit, quantFits: quantFits)
            findings += layoutFindings(input, weightsFit: weightsFit)
        }
        let hasBlocker = findings.contains { $0.level == .blocker }
        let category = hasBlocker ? nil : input.inferredCategory
        let entry = hasBlocker
            ? nil : suggestedEntry(input, category: category, weightsBytes: weightsBytes, quantFits: quantFits)
        if let entry, let path = entry.ggufFilename, path.contains("/") {
            findings.append(CompatibilityFinding(rule: "entry", level: .info, fact: .quantInSubfolder(path: path),
                                                 on: target))
        }
        if entry?.ggufFilename != nil, let pick = QuantFit.recommended(in: quantFits), pick.isLowBit,
           let bits = pick.labelledBits {
            findings.append(CompatibilityFinding(rule: lowBitRuleID, level: .caveat, fact: .lowBitVersion(bits: bits),
                                                 on: target))
        }

        return CompatibilityReport(
            repoID: snapshot.repoID, target: target, weightFormat: input.weightFormat, modelCategory: category,
            status: verdict(input, findings: findings), findings: sorted(findings),
            overview: overview(input, category: category), weightsBytes: weightsBytes, weightsFit: weightsFit,
            quantFits: quantFits, suggestedEntry: entry, licenseID: input.listing?.licenseID,
            licenseName: input.listing?.licenseName, gatedMode: input.listing?.gatedMode, artifact: input.artifact,
            baseModels: input.listing?.baseModels ?? [])
    }

    // MARK: Verdict

    static func verdict(_ input: RuleInput, findings: [CompatibilityFinding]) -> CompatibilityVerdict {
        if findings.contains(where: { $0.level == .blocker }) { return .notRunnable }
        let missingConfig = input.weightFormat == .mlx && input.settings == nil
        let missingArchitecture = input.weightFormat == .gguf && input.ggufArchitecture == nil
        if missingConfig || missingArchitecture { return .unknown }
        return findings.contains { $0.level == .caveat } ? .runnableWithCaveats : .runnable
    }

    private static func sorted(_ findings: [CompatibilityFinding]) -> [CompatibilityFinding] {
        findings.enumerated()
            .sorted { ($0.element.level, $0.offset) < ($1.element.level, $1.offset) }
            .map(\.element)
    }

    private static func unreadable(_ snapshot: RepoSnapshot, target: DevicePreset) -> CompatibilityReport {
        let problem = snapshot.rateLimitProblem ?? snapshot.problem(for: .repository)
        let finding = CompatibilityFinding(rule: "repository", level: .caveat, fact: .repositoryUnreadable(problem),
                                           on: target)
        return CompatibilityReport(
            repoID: snapshot.repoID, target: target, weightFormat: .unknown, modelCategory: nil, status: .unknown,
            findings: [finding], overview: ArchitectureFacts(family: nil, layers: nil, trainedContext: nil, kvHeads: nil,
                                                            headDim: nil, hasVision: false, quantization: nil,
                                                            kvLayers: nil, experts: nil),
            weightsBytes: nil, weightsFit: nil, quantFits: [], suggestedEntry: nil, licenseID: nil, licenseName: nil,
            gatedMode: nil, artifact: .standaloneModel, baseModels: [])
    }

    // MARK: Fit

    private static func weightsEstimate(_ input: RuleInput, bytes: Int64) -> FitEstimate? {
        guard bytes > 0 else { return nil }
        let profile = input.target.memoryProfile
        if input.weightFormat == .imageGeneration {
            let rating = HardwareAnalyzer.fitLevel(forWeightsBytes: Int(bytes), kind: .diffusion, profile: profile)
            let peak = HardwareAnalyzer.peakMemoryGB(forWeightsBytes: Int(bytes), kind: .diffusion)
            return FitEstimate(rating: rating, requiredGB: peak, budgetGB: profile.availableMemoryGB, tokensPerSecond: nil)
        }
        let model = sizingModel(format: .mlx, bytes: bytes, layers: input.layerCount,
                                kvHeads: input.kvHeadCount, headDim: input.headWidth,
                                kvLayers: input.kvLayout, experts: input.moeRouting)
        return estimate(model, target: input.target)
    }

    private static func quantFit(_ group: GGUFQuantGroup, input: RuleInput) -> QuantFit {
        let model = sizingModel(format: .gguf, bytes: group.totalBytes, layers: input.layerCount,
                                kvHeads: input.kvHeadCount, headDim: input.headWidth, kvLayers: input.kvLayout,
                                experts: input.ggufExperts?.routing(bytesInMemory: group.bytesInMemory),
                                lookupTableBytes: group.lookupTableBytes)
        return QuantFit(option: group, memory: estimate(model, target: input.target))
    }

    private static func estimate(_ model: Model, target: DevicePreset) -> FitEstimate {
        let assessment = HardwareAnalyzer.assess(model, profile: target.memoryProfile)
        let rating = assessment.fitLevel.on(target.platform)
        let tableMB = model.approximateSizeMB - model.weightsInMemoryMB
        return FitEstimate(rating: rating, requiredGB: assessment.requiredMemoryGB,
                           budgetGB: assessment.availableMemoryGB,
                           tokensPerSecond: assessment.estimatedDecodeTokensPerSecond,
                           tokensPerSecondRange: assessment.estimatedDecodeTokensPerSecondRange,
                           expertOffload: assessment.expertOffload,
                           needsLayerStreaming: rating != assessment.fitLevel,
                           lookupTableGB: tableMB > 0 ? Double(tableMB) / 1024 : nil)
    }

    /// A throwaway ``Model`` so ``HardwareAnalyzer/assess(_:profile:)`` can size the download.
    static func sizingModel(format: ModelFormat, bytes: Int64, layers: Int?, kvHeads: Int?, headDim: Int?,
                            kvLayers: KVCacheLayout? = nil, experts: ExpertRouting? = nil,
                            lookupTableBytes: Int64? = nil) -> Model {
        Model(id: "sizing", repoID: "sizing", displayName: "sizing", category: .text, domain: nil, docTags: false,
              format: format, approximateSizeMB: megabytes(bytes), isUncensored: false, license: nil, ggufFilename: nil,
              defaultDocumentPrompt: nil, numLayers: layers ?? 0, kvHeads: kvHeads ?? 0, headDim: headDim ?? 0,
              kvLayers: kvLayers, experts: experts, maxContextLength: nil, downloadURL: nil, localFileURL: nil,
              lookupTableSizeMB: lookupTableBytes.map(megabytes))
    }

    /// Catalog megabytes are MiB: `HardwareAnalyzer` divides them by 1024 to get GiB.
    static func megabytes(_ bytes: Int64) -> Int {
        Int((Double(bytes) / 1_048_576).rounded())
    }

    private static func fitFindings(_ input: RuleInput, weightsFit: FitEstimate?,
                                    quantFits: [QuantFit]) -> [CompatibilityFinding] {
        let target = input.target
        if let weightsFit {
            guard [.mlx, .imageGeneration].contains(input.weightFormat) else {
                return [CompatibilityFinding(rule: "fit", level: .info, fact: .sizeAsShipped(weightsFit), on: target)]
            }
            return [fitFinding(.fit(.weights, weightsFit, tally: nil), target: target)]
        }
        let fits = QuantFit.withoutSidecars(quantFits)
        // `gguf.chip` already blocks every version, and memory would be a false reason.
        guard !fits.isEmpty, target.runsGGUF else { return [] }
        let usable = fits.filter(\.isUsable)
        let pool = usable.isEmpty ? fits : usable
        let countsSingleFiles = !usable.isEmpty && !usable.contains { $0.option.isSplit }
        let offloaded = pool.filter { $0.memory.expertOffload != nil }.count
        let loading = pool.filter { $0.memory.rating <= .marginal }.count - offloaded
        let streaming = pool.filter { $0.memory.rating == .streamingRequired }.count
        let tally = VersionTally(loading: loading, total: pool.count, singleFileOnly: countsSingleFiles,
                                 expertOffload: offloaded, streaming: streaming,
                                 layerStreamingOff: pool.filter(\.memory.needsLayerStreaming).count)
        guard loading + offloaded + streaming > 0,
              let best = QuantFit.recommended(in: pool) ?? pool.min(by: { rank($0) < rank($1) }) else {
            let smallest = pool.min { $0.option.totalBytes < $1.option.totalBytes }
            let fact = FindingFact.noVersionFits(SmallestVersion(
                name: smallest.map { $0.option.variant ?? $0.option.firstPath },
                requiredGB: smallest?.memory.requiredGB,
                singleFileOnly: countsSingleFiles, needsLayerStreaming: smallest?.memory.needsLayerStreaming == true))
            return [CompatibilityFinding(rule: "fit", level: .blocker, fact: fact, on: target)]
        }
        let subject = FitSubject.recommendedVersion(best.option.variant ?? best.option.firstPath)
        return [fitFinding(.fit(subject, best.memory, tally: tally), target: target)]
    }

    static var layerStreamingOffNote: String { FindingFact.layerStreamingOffNote }

    // MARK: Artifact

    /// Adapters and auxiliary-only repos block before any fit is judged; files kept out of the version list are
    /// named for a model repo.
    static func artifactFindings(_ input: RuleInput) -> [CompatibilityFinding] {
        let artifact = input.artifact
        switch artifact.kind {
        case .adapter(let base):
            let fact: FindingFact = artifact.isCertain
                ? .adapter(base: base, signal: artifact.signal, evidence: artifact.evidence)
                : .probableAdapter(base: base, evidence: artifact.evidence)
            return [CompatibilityFinding(rule: "artifact", level: .blocker, fact: fact, on: input.target)]
        case .auxiliary(let role):
            if artifact.signal == .configArchitecture, let architecture = input.settings?.draftArchitecture {
                let fact = FindingFact.draftModel(architecture: architecture,
                                                  target: ModelArtifactClassifier.draftTarget(input.source))
                return [CompatibilityFinding(rule: "artifact", level: .blocker, fact: fact, on: input.target)]
            }
            guard input.weightFormat == .gguf, input.quantGroups.isEmpty else { return [] }
            let fact = FindingFact.auxiliaryOnly(role, files: artifact.excludedFiles.map(\.path))
            return [CompatibilityFinding(rule: "artifact", level: .blocker, fact: fact, on: input.target)]
        case .standaloneModel:
            var findings: [CompatibilityFinding] = []
            if artifact.isSuspectedAdapter {
                findings.append(CompatibilityFinding(
                    rule: "artifact", level: .caveat,
                    fact: .possibleAdapter(signal: artifact.signal, evidence: artifact.evidence), on: input.target))
            }
            let drafts = artifact.excludedFiles.filter { $0.kind == .auxiliary(.draftHead) }
            if !drafts.isEmpty {
                findings.append(CompatibilityFinding(rule: "artifact", level: .info, fact: .draftHeadsIgnored(drafts),
                                                     on: input.target))
            }
            let named = artifact.excludedFiles.filter {
                $0.kind != .auxiliary(.visionProjector) && $0.kind != .auxiliary(.draftHead)
            }
            guard !named.isEmpty else { return findings }
            return findings + [CompatibilityFinding(rule: "artifact", level: .info, fact: .filesNotVersions(named),
                                                    on: input.target)]
        }
    }

    /// Context sampled for the KV figure in the `kv` finding.
    static let kvSampleContext = 8192

    /// How the KV cache grows when not every layer keeps the whole context, and a mixture of experts' decode range.
    private static func layoutFindings(_ input: RuleInput, weightsFit: FitEstimate?) -> [CompatibilityFinding] {
        [kvFinding(input), moeFinding(input, weightsFit: weightsFit)].compactMap { $0 }
    }

    private static func kvFinding(_ input: RuleInput) -> CompatibilityFinding? {
        guard let layout = input.kvLayout, let heads = input.kvHeadCount, let width = input.headWidth else { return nil }
        let layers = input.layerCount ?? layout.cachedLayers
        guard layout.slidingLayers + layout.recurrentLayers > 0 || layout.cachedLayers != layers else { return nil }
        if layout.slidingLayers > 0, layout.slidingWindow == 0 {
            return fullSizeKVFinding(input, layout: layout, layers: layers, heads: heads, width: width)
        }
        let growth = KVGrowth(
            fullAttentionLayers: layout.fullAttentionLayers, layers: layers, slidingLayers: layout.slidingLayers,
            slidingWindow: layout.slidingWindow, prefillStep: layout.slidingPrefillStep,
            recurrentLayers: layout.recurrentLayers, recurrentStateBytes: layout.recurrentStateBytes,
            indexerBytesPerToken: layout.indexerBytesPerToken, sampleContext: kvSampleContext,
            peakBytes: layout.cacheBytes(contextLength: kvSampleContext, kvHeads: heads, headDim: width),
            decodingBytes: layout.decodingCacheBytes(contextLength: kvSampleContext, kvHeads: heads, headDim: width),
            uniformBytes: KVCacheLayout(fullAttentionLayers: layers)
                .cacheBytes(contextLength: kvSampleContext, kvHeads: heads, headDim: width))
        return CompatibilityFinding(rule: "kv", level: .info, fact: .kvSlidingWindow(growth), on: input.target)
    }

    /// llama.cpp sizes sliding-window layers for the whole context too (`swa_full`); they differ only in width.
    private static func fullSizeKVFinding(_ input: RuleInput, layout: KVCacheLayout, layers: Int, heads: Int,
                                          width: Int) -> CompatibilityFinding {
        let uniform = input.ggufMetadata.flatMap { header -> KVFullSize.UniformKV? in
            guard let headerHeads = header.headCountKV, let headerWidth = header.headDimension else { return nil }
            let bytes = KVCacheLayout(fullAttentionLayers: layers)
                .cacheBytes(contextLength: kvSampleContext, kvHeads: headerHeads, headDim: headerWidth)
            return KVFullSize.UniformKV(bytes: bytes, heads: headerHeads, width: headerWidth)
        }
        let convolution = layout.recurrentLayers == 0 && layout.recurrentStateBytes > 0 ? layout.recurrentStateBytes : nil
        let size = KVFullSize(
            fullAttentionLayers: layout.fullAttentionLayers, globalHeads: layout.fullAttentionKVHeads ?? heads,
            globalWidth: layout.fullAttentionHeadDim ?? width, slidingLayers: layout.slidingLayers, heads: heads,
            width: width, layers: layers, cachedLayers: layout.cachedLayers, convolutionStateBytes: convolution,
            sampleContext: kvSampleContext,
            sampledBytes: layout.cacheBytes(contextLength: kvSampleContext, kvHeads: heads, headDim: width),
            uniform: uniform)
        return CompatibilityFinding(rule: "kv", level: .info, fact: .kvFullSize(size), on: input.target)
    }

    private static func moeFinding(_ input: RuleInput, weightsFit: FitEstimate?) -> CompatibilityFinding? {
        guard let routing = input.moeRouting else { return nil }
        let fact = FindingFact.mixtureOfExperts(
            expertsPerToken: routing.expertsPerToken, routedExperts: routing.routedExperts,
            activeGB: Double(routing.activeSizeMB) / 1024, decode: weightsFit)
        return CompatibilityFinding(rule: "moe", level: .info, fact: fact, on: input.target)
    }

    /// Best rating first; among equals, the largest (highest quality) quant.
    private static func rank(_ fit: QuantFit) -> (ModelFitLevel, Double) {
        (fit.memory.rating, -fit.memory.requiredGB)
    }

    /// A `fit` finding whose severity follows its verdict.
    private static func fitFinding(_ fact: FindingFact, target: DevicePreset) -> CompatibilityFinding {
        let level = fact.fitVerdict.map(FindingFact.severity(of:)) ?? .info
        return CompatibilityFinding(rule: "fit", level: level, fact: fact, on: target)
    }

    // MARK: Entry & overview

    private static func suggestedEntry(_ input: RuleInput, category: Model.Category?, weightsBytes: Int64?,
                                       quantFits: [QuantFit]) -> CatalogEntry? {
        guard let category, let listing = input.listing else { return nil }
        let context = input.trainedContext.flatMap { $0 < CatalogEntry.contextCeiling ? $0 : nil }
        let uncensored = CatalogEntry.looksUncensored(repoID: listing.repoID, tags: listing.tags)
        let license = CatalogEntry.catalogLicense(id: listing.licenseID, name: listing.licenseName)
        switch input.weightFormat {
        case .mlx:
            guard let weightsBytes else { return nil }
            let bits = input.settings?.quantizationBits
            let uniform = KVCacheLayout(fullAttentionLayers: input.layerCount ?? -1)
            let layout = input.kvLayout.flatMap { $0 == uniform ? nil : $0 }
            return CatalogEntry(
                id: CatalogEntry.identifier(repoID: listing.repoID, quant: nil), repoID: listing.repoID,
                displayName: CatalogEntry.displayName(repoID: listing.repoID, format: .mlx, quant: nil, bits: bits),
                modelCategory: category, weightFormat: .mlx, approximateSizeMB: megabytes(weightsBytes),
                isUncensored: uncensored, ggufFilename: nil, numLayers: input.layerCount ?? 0,
                kvHeads: input.kvHeadCount ?? 0, headDim: input.headWidth ?? 0, maxContextLength: context,
                kvLayers: layout, experts: input.moeRouting, license: license)
        case .gguf:
            guard let pick = QuantFit.recommended(in: quantFits) else { return nil }
            return CatalogEntry(
                id: CatalogEntry.identifier(repoID: listing.repoID, quant: pick.option.variant ?? "gguf"),
                repoID: listing.repoID,
                displayName: CatalogEntry.displayName(repoID: listing.repoID, format: .gguf, quant: pick.option.variant,
                                                      bits: nil),
                modelCategory: .text, weightFormat: .gguf, approximateSizeMB: megabytes(pick.option.totalBytes),
                isUncensored: uncensored, ggufFilename: pick.option.firstPath, numLayers: input.layerCount ?? 0,
                kvHeads: input.kvHeadCount ?? 0, headDim: input.headWidth ?? 0, maxContextLength: context,
                kvLayers: input.kvLayout, experts: input.ggufExperts?.routing(bytesInMemory: pick.option.bytesInMemory),
                license: license, lookupTableSizeMB: pick.option.lookupTableBytes.map(megabytes))
        default:
            return nil
        }
    }

    private static func overview(_ input: RuleInput, category: Model.Category?) -> ArchitectureFacts {
        let config = input.settings
        switch input.weightFormat {
        case .gguf:
            let labels = input.quantGroups.compactMap(\.label)
            return ArchitectureFacts(
                family: input.ggufArchitecture, layers: input.layerCount, trainedContext: input.trainedContext,
                kvHeads: input.kvHeadCount, headDim: input.headWidth, hasVision: false,
                quantization: labels.isEmpty ? nil : "\(labels.count) quants", kvLayers: input.kvLayout,
                experts: input.moeRouting)
        default:
            return ArchitectureFacts(
                family: config?.modelType, layers: input.layerCount, trainedContext: input.trainedContext,
                kvHeads: input.kvHeadCount, headDim: input.headWidth,
                hasVision: category == .vision || (category == nil && input.hasVisionTensors == true),
                quantization: config?.quantizationBits.map { "\($0)-bit" } ?? config?.foreignQuantMethod,
                kvLayers: input.kvLayout, experts: input.moeRouting)
        }
    }
}
