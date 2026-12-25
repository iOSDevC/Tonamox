import SwiftUI
import TonamoxCore
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// One verdict card (can it run here, and which file), the Download section when it runs, the versions
/// (quantizations) against the device's limit, then the checker's technical findings. Fetches the repo the first time it appears. Brings no navigation container.
///
/// When only memory rules the repo out, it suggests a catalogue model that fits and opens it in place.
public struct HFRepoDetailView: View {
    let repoID: String
    let search: HFModelSearch
    @State private var showsToken = false
    @State private var trial: Model?
    /// A suggested repo shown in place of `repoID`: a host may give this view no stack to push onto.
    @State private var alternativeID: String?
    @Environment(\.hfRepoCaution) private var repoCaution
    @Environment(\.hfSuggestsUncensored) private var suggestsUncensored

    public init(repoID: String, search: HFModelSearch) {
        self.repoID = repoID
        self.search = search
    }

    public var body: some View {
        Group {
            if let report = search.reports[shownID] {
                HFReportForm(result: report, caution: caution(for: shownID), showsToken: $showsToken, trial: $trial,
                             backLink: backLink, alternativeSection: alternativeSection(to: report))
                    // A new form for each repo, so that it opens at the top.
                    .id(shownID)
            } else {
                VStack(spacing: 24) {
                    if !search.pause.allowsRequests {
                        HFRateLimitNotice(phase: search.pause.phase) { search.tryAgain() }
                    } else {
                        ProgressView(String(localized: "Checking \(shownID)…", bundle: .module))
                    }
                    backLink
                }
                .padding()
            }
        }
        .onChange(of: repoID) { alternativeID = nil }
        .task(id: ReportRequest(repoID: shownID, round: search.pause.round)) { await search.loadReport(for: shownID) }
        .task(id: search.pause) { await search.retryAfterPause() }
        .navigationTitle(Self.shortName(shownID))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(String(localized: "Hugging Face token", bundle: .module), systemImage: "key") { showsToken = true }
            }
        }
        // Sheets live here, not in the Form's rows, which a List may recycle while scrolling.
        .sheet(isPresented: $showsToken) { HFTokenSheet() }
        .sheet(item: $trial) { ModelTrialView(candidate: $0) }
    }

    private var shownID: String { alternativeID ?? repoID }

    private static func shortName(_ repoID: String) -> String {
        repoID.split(separator: "/").last.map(String.init) ?? repoID
    }

    private func caution(for repoID: String) -> String? {
        repoCaution(repoID, search.matches.first { $0.id == repoID }?.tags ?? [])
    }

    private var backLink: HFBackLink? {
        alternativeID == nil ? nil : HFBackLink(name: Self.shortName(repoID)) { alternativeID = nil }
    }

    private func alternativeSection(to report: CompatibilityReport) -> HFAlternativeSection? {
        #if targetEnvironment(simulator)
        let allowsMLX = false
        #else
        let allowsMLX = true
        #endif
        let found = ModelRegistry.shared.catalogModels
            .alternative(to: report, includeUncensored: suggestsUncensored, allowsMLX: allowsMLX)
        return found.map { alternative in
            HFAlternativeSection(alternative: alternative, caution: caution(for: alternative.entry.repoID)) {
                alternativeID = alternative.entry.repoID
            }
        }
    }
}

/// The checker's report as a form: the answer first, the evidence below.
struct HFReportForm: View {
    let result: CompatibilityReport
    var caution: String?
    @Binding var showsToken: Bool
    @Binding var trial: Model?
    var backLink: HFBackLink?
    var alternativeSection: HFAlternativeSection?
    @State private var copied = false
    @State private var showsFindings = false

    var body: some View {
        Form {
            // The inline navigation title truncates long repository ids.
            Section {
                backLink
                Text(result.repoID)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .accessibilityAddTraits(.isHeader)
                if let caution {
                    HFRepoCautionLabel(text: caution)
                }
            }
            HFVerdictCard(result: result)
            alternativeSection
            if let suggestion = result.suggestedEntry, result.status.isRunnable, !result.artifact.kind.isAdapter {
                HFDownloadSection(result: result, suggestion: suggestion, showsToken: $showsToken, trial: $trial)
                    .id(result.repoID)
            }
            versionsSection
            otherFilesSection
            findingsSection
            deviceSection
            modelSection
            memorySection
            licenseSection
            actions
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var versionsSection: some View {
        if !result.quantFits.isEmpty {
            let recommended = result.recommendedQuant?.id
            // A blocker other than memory (architecture, adapter) rules out every row, whatever its size.
            let blocker = result.blockers.first { $0.rule != "fit" }?.localizedTitle(on: result.target)
            Section {
                ForEach(result.quantFits.sorted { $0.option.totalBytes < $1.option.totalBytes }) { line in
                    QuantRow(line: line, isRecommended: line.id == recommended, blockedReason: blocker)
                }
            } header: {
                Text("Versions (quantizations) on \(HFFitText.deviceName(result.target))", bundle: .module)
            } footer: {
                Text("Smaller versions need less memory and lose some quality. Dimmed versions cannot load here.", bundle: .module)
            }
        }
    }

    @ViewBuilder private var otherFilesSection: some View {
        if !result.artifact.excludedFiles.isEmpty {
            Section(String(localized: "Other files, not versions of the model", bundle: .module)) {
                ForEach(result.artifact.excludedFiles) { file in
                    LabeledContent {
                        Text(file.sizeBytes.map(CheckerNumbers.gigabytes) ?? "")
                            .monospacedDigit()
                    } label: {
                        Text(file.path).font(.caption.monospaced())
                        Text(file.kind.localizedLabel)
                    }
                }
            }
        }
    }

    private var findingsSection: some View {
        Section {
            DisclosureGroup(isExpanded: $showsFindings) {
                ForEach(result.findings) { FindingRow(item: $0, target: result.target) }
            } label: {
                Text("Technical details (\(result.findings.count) findings)", bundle: .module)
            }
        } footer: {
            Text("Architecture, header read, licence and the evidence behind the answer above.", bundle: .module)
        }
    }

    private var deviceSection: some View {
        Section(String(localized: "Device", bundle: .module)) {
            LabeledContent(String(localized: "Device", bundle: .module), value: HFFitText.deviceLabel(result.target))
            LabeledContent(String(localized: "Memory limit", bundle: .module), value: result.target.localizedBudgetText)
            Text(result.target.localizedSource)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var modelSection: some View {
        Section(String(localized: "Model", bundle: .module)) {
            LabeledContent(String(localized: "Format", bundle: .module), value: result.weightFormat.localizedLabel)
            if let category = result.modelCategory {
                LabeledContent(String(localized: "Loads as", bundle: .module),
                               value: category == .vision ? String(localized: "Vision (image + text)", bundle: .module) : String(localized: "Text", bundle: .module))
            }
            if let family = result.overview.family { LabeledContent(String(localized: "Architecture", bundle: .module), value: family) }
            if let layers = result.overview.layers { LabeledContent(String(localized: "Layers", bundle: .module), value: "\(layers)") }
            if let context = result.overview.trainedContext { LabeledContent(String(localized: "Trained context", bundle: .module),
                               value: String(localized: "\(context) tokens", bundle: .module)) }
            if let heads = result.overview.kvHeads { LabeledContent(String(localized: "KV heads", bundle: .module), value: "\(heads)") }
            if let dim = result.overview.headDim { LabeledContent(String(localized: "Head dim", bundle: .module), value: "\(dim)") }
            LabeledContent(String(localized: "Vision weights", bundle: .module), value: result.overview.hasVision ? String(localized: "Yes", bundle: .module) : String(localized: "No", bundle: .module))
            if let quantization = localizedQuantization { LabeledContent(String(localized: "Quantization", bundle: .module), value: quantization) }
        }
    }

    /// Core's ``ArchitectureFacts/quantization`` (`4-bit`, `12 quants`), translated; a foreign method name as is.
    private var localizedQuantization: String? {
        guard let text = result.overview.quantization else { return nil }
        if result.weightFormat == .gguf {
            let count = CheckerNumbers.integer(result.quantFits.compactMap(\.option.label).count)
            return String(localized: "\(count) quants", bundle: .module)
        }
        guard text.hasSuffix("-bit"), let bits = Int(text.dropLast(4)) else { return text }
        return String(localized: "\(CheckerNumbers.integer(bits))-bit", bundle: .module)
    }

    @ViewBuilder private var memorySection: some View {
        if let fit = result.weightsFit {
            Section(String(localized: "Memory on \(HFFitText.deviceName(result.target))", bundle: .module)) {
                if let bytes = result.weightsBytes { LabeledContent(String(localized: "Weights", bundle: .module), value: CheckerNumbers.gigabytes(bytes)) }
                LabeledContent(String(localized: "Fit", bundle: .module), value: fit.localizedSummary)
                if let speed = fit.localizedDecodeText {
                    LabeledContent(String(localized: "Decode estimate", bundle: .module), value: speed)
                }
            }
        }
    }

    private var licenseSection: some View {
        Section(String(localized: "License", bundle: .module)) {
            LabeledContent(String(localized: "License", bundle: .module), value: result.licenseID ?? String(localized: "Not declared", bundle: .module))
            if let name = result.licenseName { LabeledContent(String(localized: "Name", bundle: .module), value: name) }
            LabeledContent(String(localized: "Gated", bundle: .module),
                           value: result.gatedMode.map { String(localized: "Yes (\($0))", bundle: .module) } ?? String(localized: "No", bundle: .module))
        }
    }

    private var actions: some View {
        Section {
            if let entry = result.suggestedEntry {
                Button(copied ? String(localized: "Copied", bundle: .module) : String(localized: "Copy catalog entry", bundle: .module), systemImage: "doc.on.doc") {
                    Self.copy(entry.jsonText())
                    copied = true
                }
                DisclosureGroup(String(localized: "models.json entry", bundle: .module)) {
                    Text(entry.jsonText())
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
            } else {
                Label(String(localized: "No catalog entry: the model can't run here.", bundle: .module), systemImage: "doc.badge.ellipsis")
                    .foregroundStyle(.secondary)
            }
            if let url = result.huggingFaceURL {
                Link(destination: url) {
                    Label(String(localized: "Open on Hugging Face", bundle: .module), systemImage: "safari")
                }
            }
        }
    }

    private static func copy(_ text: String) {
        #if canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #elseif canImport(UIKit)
        UIPasteboard.general.string = text
        #endif
    }
}

struct FindingRow: View {
    let item: CompatibilityFinding
    let target: DevicePreset

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: item.level.systemImage)
                .foregroundStyle(tint)
                .font(.body.weight(item.level == .blocker ? .semibold : .regular))
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: spokenText))
    }

    private var spokenText: String {
        let glue = SentenceGlue.current
        return glue.sentences([glue.closed(glue.labeled(item.level.localizedLabel, title)), detail])
    }

    private var title: String { item.localizedTitle(on: target) }
    private var detail: String { item.localizedDetail(on: target) }

    private var tint: Color {
        switch item.level {
        case .blocker: .red
        case .caveat: .orange
        case .info: .primary
        }
    }
}
