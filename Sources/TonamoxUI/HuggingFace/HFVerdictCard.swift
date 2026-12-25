import SwiftUI
import TonamoxCore

/// The first answer on a repo's detail screen: can it be used on this device, and with which file.
struct HFVerdictCard: View {
    let result: CompatibilityReport

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Label(answer.title, systemImage: answer.symbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(answer.tint)
                ForEach(Array(answer.lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.callout)
                }
                if let need = answer.memory {
                    MemoryBar(requiredGB: need.requiredGB, budgetGB: need.budgetGB, rating: need.rating)
                    Text(HFFitText.needs(need))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if let note = answer.note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }
    }

    private var answer: HFVerdictAnswer { HFVerdictAnswer(result) }
}

/// The card's content, decided once from the report.
struct HFVerdictAnswer {
    let title: String
    let symbol: String
    let tint: Color
    var lines: [String] = []
    var memory: FitEstimate?
    var note: String?

    init(_ result: CompatibilityReport) {
        let device = HFFitText.deviceName(result.target)
        let blocker = result.blockers.first
        let detail = { (finding: CompatibilityFinding) in finding.localizedDetail(on: result.target) }
        if result.artifact.kind.isAdapter {
            title = result.artifact.isCertain ? String(localized: "Not a standalone model", bundle: .module)
                : String(localized: "Probably an adapter, not a model", bundle: .module)
            symbol = "puzzlepiece.extension"
            tint = .orange
            if case .adapter(let base?) = result.artifact.kind { lines = [String(localized: "Adapter (LoRA) for \(base)", bundle: .module)] }
            note = blocker.map(detail)
        } else if result.status.isRunnable, result.suggestedEntry != nil {
            let quant = result.recommendedQuant
            (title, symbol, tint) = Self.runnableHeading(quant: quant, fit: quant?.memory ?? result.weightsFit,
                                                         device: device)
            if let quant {
                let name = quant.option.variant ?? quant.option.filename
                let size = quant.option.sizeText
                // The low-bit caveat says what the short hint would, so the hint gives way to it.
                let lowBit = result.caveats.first { $0.rule == CompatibilityEvaluator.lowBitRuleID }
                let hint = lowBit == nil ? quant.option.label.flatMap(CoreText.quantHint(for:)) : nil
                let recommended = hint.map {
                    String(localized: "Recommended version: \(name) (\($0))", bundle: .module)
                } ?? String(localized: "Recommended version: \(name)", bundle: .module)
                lines = [recommended, String(localized: "Download \(size)", bundle: .module)]
                if let lowBit { lines.append(detail(lowBit)) }
                memory = quant.memory
            } else if let fit = result.weightsFit {
                lines = result.weightsBytes.map {
                    [String(localized: "Download \(CheckerNumbers.gigabytes($0))", bundle: .module)]
                } ?? []
                memory = fit
            }
            // The caveat that qualifies "works" comes first; licence or layout notes only when there is none.
            let qualifying = result.caveats.first { ["entry", "fit", "artifact"].contains($0.rule) }
            let other = result.caveats.first { $0.rule != CompatibilityEvaluator.lowBitRuleID }
            note = qualifying.map(detail) ?? other.map {
                String(localized: "Caveat: \($0.localizedTitle(on: result.target)).", bundle: .module)
            }
        } else if result.status == .unknown {
            title = String(localized: "Could not check this repo", bundle: .module)
            symbol = "questionmark.circle"
            tint = .secondary
            lines = [result.localizedHeadline]
            note = result.caveats.first.map(detail)
        } else if blocker?.rule == "fit", let smallest = result.smallestQuant {
            let streamingOff = smallest.memory.needsLayerStreaming
            title = streamingOff ? (blocker?.localizedTitle(on: result.target) ?? "")
                : String(localized: "Too large for \(device)", bundle: .module)
            symbol = "xmark.octagon.fill"
            tint = .red
            let name = smallest.option.variant ?? smallest.option.filename
            let needed = CheckerNumbers.decimal(smallest.memory.requiredGB, digits: 1)
            let over = CheckerNumbers.decimal(max(smallest.memory.requiredGB - smallest.memory.budgetGB, 0), digits: 1)
            let limit = CheckerNumbers.decimal(smallest.memory.budgetGB, digits: 1)
            lines = [String(localized: "Even the smallest version, \(name), needs \(needed) GB: \(over) GB over the \(limit) GB limit.", bundle: .module)]
            if streamingOff { lines.append(HFFitText.layerStreamingOff) }
            memory = smallest.memory
        } else if blocker?.rule == "fit", let fit = result.weightsFit {
            title = fit.needsLayerStreaming ? (blocker?.localizedTitle(on: result.target) ?? "")
                : String(localized: "Too large for \(device)", bundle: .module)
            symbol = "xmark.octagon.fill"
            tint = .red
            memory = fit
            note = blocker.map(detail)
        } else {
            title = String(localized: "Won't run on \(device)", bundle: .module)
            symbol = "xmark.octagon.fill"
            tint = .red
            lines = blocker.map { [$0.localizedTitle(on: result.target)] } ?? []
            note = blocker.map(detail)
        }
    }
}

extension HFVerdictAnswer {
    /// "Works" only for a comfortable fit of a file the downloader can fetch.
    static func runnableHeading(quant: QuantFit?, fit: FitEstimate?,
                                device: String) -> (title: String, symbol: String, tint: Color) {
        if let quant, !quant.isTopLevel {
            return (String(localized: "Needs a manual download", bundle: .module), "folder.badge.questionmark", .orange)
        }
        switch fit?.rating {
        case .streamingRequired?:
            return (String(localized: "Runs slowly on \(device)", bundle: .module), "tortoise.fill", .orange)
        case .marginal?:
            return (String(localized: "Tight fit on \(device)", bundle: .module), "exclamationmark.triangle.fill", .orange)
        default: return (String(localized: "Works on \(device)", bundle: .module), "checkmark.circle.fill", .green)
        }
    }
}

/// Shared phrasing for memory and devices.
enum HFFitText {
    /// `this iPhone` for the measured device, the preset's name otherwise.
    static func deviceName(_ target: DevicePreset) -> String {
        switch target.measuredFamily {
        case .iPhone?: String(localized: "this iPhone", bundle: .module)
        case .iPad?: String(localized: "this iPad", bundle: .module)
        case .mac?: String(localized: "this Mac", bundle: .module)
        case nil where target.id == DevicePreset.thisDeviceID: String(localized: "this device", bundle: .module)
        case nil: target.localizedName
        }
    }

    /// `This iPhone` as a label on its own, the preset's name otherwise.
    static func deviceLabel(_ target: DevicePreset) -> String {
        switch target.measuredFamily {
        case .iPhone?: String(localized: "This iPhone", bundle: .module)
        case .iPad?: String(localized: "This iPad", bundle: .module)
        case .mac?: String(localized: "This Mac", bundle: .module)
        case nil where target.id == DevicePreset.thisDeviceID: String(localized: "This device", bundle: .module)
        case nil: target.localizedName
        }
    }

    /// `Needs 6.1 GB of memory · limit 8.0 GB`.
    static func needs(_ fit: FitEstimate) -> String {
        let required = CheckerNumbers.decimal(fit.requiredGB, digits: 1)
        let limit = CheckerNumbers.decimal(fit.budgetGB, digits: 1)
        return String(localized: "Needs \(required) GB of memory · limit \(limit) GB", bundle: .module)
    }

    /// Why a version a Mac would stream cannot run on this iPhone or iPad.
    static var layerStreamingOff: String {
        String(localized: "A Mac could run it by layer streaming, much slower; Tonamox keeps that off on iPhone and iPad.",
               bundle: .module)
    }

    static func tint(_ rating: ModelFitLevel) -> Color {
        switch rating {
        case .excellent, .good: .green
        case .marginal, .streamingRequired: .orange
        case .tooLarge: .red
        }
    }
}

/// A thin bar: memory needed against the device's limit.
struct MemoryBar: View {
    let requiredGB: Double
    let budgetGB: Double
    let rating: ModelFitLevel

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.2))
                Capsule().fill(HFFitText.tint(rating))
                    .frame(width: space.size.width * fraction)
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }

    private var fraction: Double {
        guard budgetGB > 0 else { return 1 }
        return min(max(requiredGB / budgetGB, 0), 1)
    }
}

/// One version (quantization) of a GGUF repo: name, meaning, size and memory against the limit.
struct QuantRow: View {
    let line: QuantFit
    let isRecommended: Bool
    /// Why no version can run here regardless of memory (an unsupported architecture, say); `nil` otherwise.
    var blockedReason: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(line.option.variant ?? line.option.filename)
                    .font(.body.monospaced())
                    .fixedSize(horizontal: false, vertical: true)
                if isRecommended {
                    Text("Recommended", bundle: .module)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.accentColor.opacity(0.2)))
                }
                Spacer()
                Text(line.option.sizeText)
                    .font(.caption.monospacedDigit())
            }
            if let hint {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            MemoryBar(requiredGB: line.memory.requiredGB, budgetGB: line.memory.budgetGB, rating: line.memory.rating)
            Text(status)
                .font(.caption)
                .foregroundStyle(fits ? Color.secondary : HFFitText.tint(.tooLarge))
        }
        .opacity(fits ? 1 : 0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var hint: String? { line.option.label.flatMap(CoreText.quantHint(for:)) }

    /// Loadable here: at the top level, with every part, and not too large.
    private var fits: Bool {
        blockedReason == nil && line.isUsable && line.memory.rating != .tooLarge && line.isTopLevel
    }

    private var status: String {
        let need = HFFitText.needs(line.memory)
        if let blockedReason { return String(localized: "Cannot run here: \(blockedReason). \(need)", bundle: .module) }
        if !line.isUsable {
            guard line.option.partCount != nil else {
                return String(localized: "Named as one part of a split model, but not as llama.cpp names them: it does not load",
                              bundle: .module)
            }
            return String(localized: "Parts are missing from the repo", bundle: .module)
        }
        if !line.isTopLevel {
            return String(localized: "In a subfolder: the downloader fetches top-level files only", bundle: .module)
        }
        switch line.memory.rating {
        case .tooLarge where line.memory.needsLayerStreaming:
            return String(localized: "Won't run here: only by layer streaming, which is off on iPhone and iPad. \(need)",
                          bundle: .module)
        case .tooLarge: return String(localized: "Too large. \(need)", bundle: .module)
        case .streamingRequired: return String(localized: "Only by layer streaming, much slower. \(need)", bundle: .module)
        case .marginal where line.memory.expertOffload != nil:
            return String(localized: "Fits by reading the experts from storage: slower. \(need)", bundle: .module)
        case .marginal: return String(localized: "Tight fit, under 20 % headroom. \(need)", bundle: .module)
        case .good, .excellent: return need
        }
    }

    private var accessibilityText: String {
        let name = line.option.variant ?? line.option.filename
        let size = CheckerNumbers.gigabytes(line.option.totalBytes)
        let parts = [name, isRecommended ? String(localized: "recommended", bundle: .module) : nil, hint,
                     String(localized: "\(size) download", bundle: .module), line.option.partsText, status]
        return SentenceGlue.current.clauses(parts.compactMap { $0 })
    }
}

extension GGUFQuantGroup {
    /// The first part's file name, without folders.
    var filename: String { (firstPath as NSString).lastPathComponent }

    /// `2 parts` for a complete split; `nil` otherwise.
    var partsText: String? {
        guard isSplit, isComplete else { return nil }
        return String(localized: "\(paths.count) parts", bundle: .module)
    }

    /// `22.4 GB`, or `22.4 GB · 2 parts`.
    var sizeText: String {
        [CheckerNumbers.gigabytes(totalBytes), partsText].compactMap { $0 }.joined(separator: " · ")
    }
}
