import SwiftUI
import TerminalBridgeKit
import TonamoxCore

/// What one card and its details sheet show; built from what is on disk, the catalogue and this device's records.
struct ModelCardContent: Identifiable {
    let id: String
    let name: String
    let weights: LocalWeightsSummary
    let originLine: String
    let tags: [ModelCardTag]
    let safetyFiltersRemoved: Bool
    let summary: CapabilitySummary?
    let limits: DeviceLimits
    let fit: DeviceFit?
    let repoID: String?
    /// The GGUF file name, or the MLX repo the snapshot came from.
    let fileID: String
    let license: String?
    /// Other names the catalogue lists the same download under, for the search.
    var otherNames: [String] = []

    var spokenLabel: String {
        AppLanguage.current.phrases([
            ModelCardText.spokenLabel(name: name, weights: weights, limits: limits, tags: tags,
                                      safetyFiltersRemoved: safetyFiltersRemoved, summary: summary),
            originLine
        ])
    }

    var searchFields: [String] {
        [name, weights.format.rawValue, weights.versionText, originLine] + otherNames + tags.map(\.title)
    }

    // MARK: Building

    /// The Terminal's system prompt takes this much of every window before the reply.
    @MainActor static var systemPromptTokens: Int {
        ReplyBudget.estimatedPromptTokens(systemPrompt: TerminalSystemPrompt.current, prompt: "")
    }

    @MainActor
    static func installed(
        _ choice: ModelChoice, name: String, catalogueEntry: Model?, measured: MeasuredDecode?, length: ReplyLength,
        summary: CapabilitySummary?, profile: HardwareProfile
    ) -> ModelCardContent? {
        guard case .onDisk(let local) = choice.kind, let weights = choice.weights else { return nil }
        let sizing = LocalModelCatalog.sizingModel(for: local, catalogueID: catalogueEntry?.id)
        let estimated = HardwareAnalyzer.automaticContextWindow(for: sizing)
        // A chosen GGUF window is exact; otherwise the last load's, else today's estimate from free memory.
        let chosen = local.format == .gguf ? local.contextWindowOverride : nil
        let limits = DeviceLimits(context: chosen ?? measured?.contextWindow ?? estimated,
                                  isApproximate: chosen == nil && measured?.contextWindow == nil,
                                  length: length, systemPromptTokens: systemPromptTokens)
        let fit: ModelFitLevel? = switch local.format {
        case .gguf: bytesInMemory(sizing, weights: weights).map {
            HardwareAnalyzer.fitLevel(forWeightsBytes: Int($0), kind: .llm, profile: profile)
        }
        case .mlx: HardwareAnalyzer.assess(local, profile: profile).fitLevel
        }
        let origin: ModelOrigin = if let catalogueEntry {
            .catalogue(repoID: catalogueEntry.repoID, license: catalogueEntry.license)
        } else if let repoID = choice.repoID {
            .sharedStorage(repoID: repoID)
        } else {
            .documents
        }
        let repoID = [choice.repoID, catalogueEntry?.repoID].compactMap { $0 }.first { !$0.isEmpty }
        return ModelCardContent(
            id: choice.id, name: name, weights: weights,
            originLine: ImportedModels.record(for: choice)?.originLine ?? ModelCardText.originLine(origin),
            tags: ModelCardTag.tags(traits(of: local, entry: catalogueEntry, weights: weights,
                                           bytesInMemory: bytesInMemory(sizing, weights: weights),
                                           thinks: measured?.thinks, profile: profile)),
            safetyFiltersRemoved: choice.safetyFiltersRemoved, summary: summary, limits: limits,
            // Layer streaming is off on iPhone and iPad.
            fit: local.format == .gguf && !profile.runsGGUF ? .needsNewerChip : fit.map { DeviceFit($0.on(.current)) },
            repoID: repoID,
            fileID: local.format == .gguf ? (local.ggufFilename ?? choice.title) : local.repoID,
            license: catalogueEntry?.license)
    }

    /// `entry` as a version of `group`: a card with several takes the group's name, and one whose file the catalogue
    /// lists twice takes the domain and the names of both entries.
    @MainActor
    static func catalogue(_ entry: Model, in group: SuggestionGroup, length: ReplyLength,
                          profile: HardwareProfile) -> ModelCardContent {
        let weights = LocalModelCatalog.catalogueWeights(entry)
        let limits = DeviceLimits(context: HardwareAnalyzer.automaticContextWindow(for: entry, profile: profile),
                                  isApproximate: true, length: length, systemPromptTokens: systemPromptTokens)
        var cardTraits = traits(of: entry, entry: entry, weights: weights,
                                bytesInMemory: bytesInMemory(entry, weights: weights), thinks: nil, profile: profile)
        cardTraits.domainRaw = group.domain(of: entry)?.rawValue
        return ModelCardContent(
            id: "catalogue:" + entry.id, name: group.versions.count > 1 ? group.id : entry.displayName,
            weights: weights,
            originLine: ModelCardText.originLine(.catalogue(repoID: entry.repoID, license: entry.license)),
            tags: ModelCardTag.tags(cardTraits),
            safetyFiltersRemoved: entry.isUncensored
                || ModifiedModelHeuristic.applies(repoID: entry.repoID, displayName: entry.displayName),
            summary: nil, limits: limits, fit: DeviceFit(HardwareAnalyzer.assess(entry, profile: profile)),
            repoID: entry.repoID, fileID: entry.ggufFilename ?? entry.repoID, license: entry.license,
            otherNames: group.entries(sharingDownloadWith: entry).map(\.displayName))
    }

    /// The size on disk, or what stays in memory when llama.cpp leaves the model's lookup table in the file.
    private static func bytesInMemory(_ sizing: Model, weights: LocalWeightsSummary) -> Int64? {
        sizing.lookupTableSizeMB == nil ? weights.byteCount : Int64(sizing.weightsInMemoryMB) * 1_048_576
    }

    private static func traits(
        of weightsModel: Model, entry: Model?, weights: LocalWeightsSummary, bytesInMemory: Int64?, thinks: Bool?,
        profile: HardwareProfile
    ) -> ModelTraits {
        let capabilities = weightsModel.capabilities
        return ModelTraits(
            thinks: thinks, acceptsImages: capabilities.contains(.vision), runsTools: capabilities.contains(.tools),
            extractsDocuments: capabilities.contains(.documentExtraction), domainRaw: entry?.domain?.rawValue,
            hasExperts: entry?.experts != nil, bitsPerWeight: weights.bitsPerWeight, byteCount: bytesInMemory,
            budgetBytes: Int64(profile.availableMemoryGB * 1_073_741_824))
    }
}

extension DeviceFit {
    init(_ assessment: ModelCompatibility) {
        self = assessment.needsNewerChip ? .needsNewerChip : DeviceFit(assessment.fitLevel.on(.current))
    }

    init(_ level: ModelFitLevel) {
        switch level {
        case .excellent: self = .excellent
        case .good: self = .good
        case .marginal: self = .marginal
        case .streamingRequired: self = .layerStreamingOnly
        case .tooLarge: self = .tooLarge
        }
    }

    var symbol: String {
        switch self {
        case .excellent: "checkmark.seal"
        case .good: "checkmark.circle"
        case .marginal: "exclamationmark.triangle"
        case .layerStreamingOnly: "tortoise"
        case .tooLarge: "xmark.octagon"
        case .needsNewerChip: "cpu"
        }
    }
}

/// The card's primary button.
struct ModelCardAction {
    let title: String
    let accessibilityLabel: String
    let identifier: String
    /// «En uso»: drawn as done, with a checkmark and the selected trait.
    var isCurrent = false
    var isDisabled = false
    let perform: () -> Void
}

/// An installed card's trash button. `canDelete` runs on tap and explains a refusal itself; the confirmation is
/// attached to the button so its popover points at it.
struct ModelCardDelete {
    var isDisabled = false
    let canDelete: () -> Bool
    let perform: () -> Void
}

/// A download in progress, paused or failed, with its controls.
struct ModelCardDownload {
    let state: CardDownloadState
    /// Another download runs, so «Reanudar» or «Reintentar» would do nothing.
    var resumeBlocked = false
    /// The download center runs this transfer, so «Pausar» and «Cancelar» stop it; another writer's has neither here.
    var controlsTransfer = true
    var isSplit = false
    let onPause: () -> Void
    let onResume: () -> Void
    let onCancel: () -> Void
}

/// Name and size, format and version, origin, tags, the limits on this iPhone and one action. A tap on the text opens
/// the details; `versionMenu` is drawn over its placeholder so it stays its own control for VoiceOver.
struct ModelCard<VersionControl: View>: View {
    let content: ModelCardContent
    var fitNote: String?
    var download: ModelCardDownload?
    let action: ModelCardAction
    var delete: ModelCardDelete?
    let onDetails: () -> Void
    @ViewBuilder let versionMenu: VersionControl
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: onDetails) {
                textRows
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: spoken))
            .accessibilityHint(Text(verbatim: ModelBrowserText.detailsHint))
            .accessibilityIdentifier("model.card." + content.id)
            // The overlay sits higher on screen, so VoiceOver would read the version before the name.
            .accessibilitySortPriority(2)
            .overlayPreferenceValue(VersionSlotKey.self) { anchor in
                GeometryReader { proxy in
                    if let anchor {
                        let slot = proxy[anchor]
                        versionMenu
                            .frame(width: slot.width, height: slot.height, alignment: .leading)
                            .offset(x: slot.minX, y: slot.minY)
                            .accessibilitySortPriority(1)
                    }
                }
            }
            if let download {
                ModelCardDownloadControls(name: content.name, download: download)
                    // A card can change version, and an open confirmation must not cancel another one's download.
                    .id(content.id)
            }
            HStack(spacing: 8) {
                primaryButton
                if let delete { ModelCardDeleteButton(content: content, delete: delete) }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
    }

    private var spoken: String {
        var parts = [content.spokenLabel]
        if let fitNote { parts.append(fitNote) }
        return AppLanguage.current.phrases(parts)
    }

    private var textRows: some View {
        VStack(alignment: .leading, spacing: 6) {
            nameRow
            HStack(spacing: 8) {
                FormatChip(format: content.weights.format)
                VersionLabel(text: content.weights.versionText)
                    .hidden()
                    .anchorPreference(key: VersionSlotKey.self, value: .bounds) { $0 }
            }
            Text(verbatim: content.originLine)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            if !content.tags.isEmpty {
                TagFlowLayout(spacing: 6) {
                    ForEach(content.tags, id: \.self) { tag in
                        ModelTagLabel(tag: tag)
                    }
                }
            }
            if content.safetyFiltersRemoved {
                SafetyFiltersMark()
            }
            if let summary = content.summary {
                Text(verbatim: summary.text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let expertise = summary.expertiseText {
                    Text(verbatim: expertise)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Label(content.limits.line, systemImage: "iphone")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let fitNote {
                Label(fitNote, systemImage: content.fit?.symbol ?? "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(content.fit?.cardNote == nil ? Color.secondary : Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var nameRow: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return layout {
            Text(verbatim: content.name)
                .font(.headline)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            if let size = content.weights.sizeText {
                Text(verbatim: size)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var primaryButton: some View {
        Button(action: action.perform) {
            Label {
                Text(verbatim: action.title)
            } icon: {
                if action.isCurrent { Image(systemName: "checkmark") }
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 6)
            .frame(minHeight: 36)
        }
        .modifier(GlassButtonStyle())
        .frame(minHeight: 44)
        .disabled(action.isCurrent || action.isDisabled)
        .accessibilityLabel(Text(verbatim: action.accessibilityLabel))
        .accessibilityAddTraits(action.isCurrent ? .isSelected : [])
        .accessibilityIdentifier(action.identifier)
    }

}

private struct ModelCardDeleteButton: View {
    let content: ModelCardContent
    let delete: ModelCardDelete
    @State private var confirms = false

    var body: some View {
        Button(role: .destructive) {
            confirms = delete.canDelete()
        } label: {
            Image(systemName: ModelCardDeleteText.symbol)
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .disabled(delete.isDisabled)
        .accessibilityLabel(Text(verbatim: ModelCardDeleteText.buttonLabel(name: content.name,
                                                                           weights: content.weights)))
        .accessibilityIdentifier("model.card.delete." + content.id)
        .confirmationDialog(ModelCardDeleteText.confirmTitle(name: content.name, weights: content.weights),
                            isPresented: $confirms, titleVisibility: .visible) {
            Button(ModelCardDeleteText.confirm, role: .destructive, action: delete.perform)
        } message: {
            Text(verbatim: ModelCardDeleteText.confirmMessage(weights: content.weights))
        }
    }
}

/// Progress bar with its percentage, then «Pausar», «Reanudar» or «Reintentar», and «Cancelar».
struct ModelCardDownloadControls: View {
    let name: String
    let download: ModelCardDownload
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var confirmsCancel = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            status
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                if download.state.isTransferring, !download.controlsTransfer {
                    Text(verbatim: ModelCardDownloadText.downloadingElsewhere)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if download.state.isTransferring {
                    control(ModelCardDownloadText.pause, symbol: ModelCardDownloadText.pauseSymbol,
                            label: ModelCardDownloadText.pauseLabel(name: name), id: "pause",
                            perform: download.onPause)
                } else if download.state.canRetry {
                    control(ModelCardDownloadText.retry, symbol: ModelCardDownloadText.retrySymbol,
                            label: ModelCardDownloadText.retryLabel(name: name), id: "retry",
                            perform: download.onResume)
                        .disabled(download.resumeBlocked)
                        .accessibilityHint(Text(verbatim: download.resumeBlocked
                            ? ModelCardDownloadText.retryBlockedHint : ""))
                } else if download.state.canResume {
                    control(ModelCardDownloadText.resume, symbol: ModelCardDownloadText.resumeSymbol,
                            label: ModelCardDownloadText.resumeLabel(name: name), id: "resume",
                            perform: download.onResume)
                        .disabled(download.resumeBlocked)
                        .accessibilityHint(Text(verbatim: download.resumeBlocked
                            ? ModelCardDownloadText.resumeBlockedHint : ""))
                }
                if download.state.canCancel, download.controlsTransfer || !download.state.isTransferring {
                    control(ModelCardDownloadText.cancel, symbol: ModelCardDownloadText.cancelSymbol,
                            label: ModelCardDownloadText.cancelLabel(name: name), id: "cancel",
                            perform: { confirmsCancel = true })
                }
            }
        }
        .confirmationDialog(ModelCardDownloadText.cancelConfirmTitle, isPresented: $confirmsCancel,
                            titleVisibility: .visible) {
            Button(ModelCardDownloadText.cancelConfirm, role: .destructive, action: download.onCancel)
        } message: {
            Text(verbatim: ModelCardDownloadText.cancelConfirmMessage(isSplit: download.isSplit))
        }
    }

    @ViewBuilder private var status: some View {
        let line = ModelCardDownloadText.statusLine(download.state)
        if case .failed = download.state {
            Label(line, systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            ProgressView(value: download.state.fraction) {
                Text(verbatim: line)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel(Text(verbatim: ModelCardDownloadText.statusWord(download.state)))
            .accessibilityValue(Text(verbatim: ModelCardDownloadText.spokenProgress(download.state)))
            .accessibilityIdentifier("model.card.download.progress")
        }
    }

    private func control(_ title: String, symbol: String, label: String, id: String,
                         perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, systemImage: symbol)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityIdentifier("model.card.download." + id)
    }
}

private struct VersionSlotKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// The quantization with an up-down chevron; the menu's label and its layout placeholder.
struct VersionLabel: View {
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            Text(verbatim: text)
                .font(.subheadline.weight(.medium))
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption2.weight(.semibold))
                .accessibilityHidden(true)
        }
        .foregroundStyle(.tint)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

/// "GGUF" or "MLX" in a neutral capsule.
struct FormatChip: View {
    let format: LocalWeightsFormat

    var body: some View {
        Text(verbatim: format.rawValue)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(.fill.tertiary, in: Capsule())
    }
}

struct ModelTagLabel: View {
    let tag: ModelCardTag

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: Self.symbol(for: tag))
                .accessibilityHidden(true)
            Text(verbatim: tag.title)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(Self.color(for: tag))
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Self.color(for: tag).opacity(0.12), in: Capsule())
    }

    static func symbol(for tag: ModelCardTag) -> String {
        if case .domain(let domain) = tag {
            return Model.Domain(rawValue: domain.rawValue)?.systemImage ?? "tag"
        }
        return tag.symbol ?? "tag"
    }

    static func color(for tag: ModelCardTag) -> Color {
        switch tag {
        case .reasoning: .purple
        case .vision: .indigo
        case .tools: .brown
        case .documents: .cyan
        // Agents get their own colour so «Agentes» and «Sistemas» (the computing domains) tell apart.
        case .domain(.agents): .pink
        case .domain: .blue
        case .mixtureOfExperts: .teal
        case .efficient: .mint
        case .light: .green
        }
    }
}

/// Lays its subviews out in rows, wrapping when the next one does not fit.
struct TagFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(for: subviews, maxWidth: proposal.width ?? .infinity)
        let width = frames.map(\.maxX).max() ?? 0
        let height = frames.map(\.maxY).max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = frames(for: subviews, maxWidth: bounds.width)
        for (index, frame) in frames.enumerated() {
            subviews[index].place(at: Self.point(left: bounds.minX + frame.minX, top: bounds.minY + frame.minY),
                                  proposal: Self.proposal(for: frame.size))
        }
    }

    private func frames(for subviews: Subviews, maxWidth: CGFloat) -> [CGRect] {
        var frames: [CGRect] = []
        var left: CGFloat = 0
        var top: CGFloat = 0
        var rowHeight: CGFloat = 0
        let limit = Self.proposal(width: maxWidth.isFinite ? maxWidth : nil)
        for subview in subviews {
            let size = subview.sizeThatFits(limit)
            if left > 0, left + size.width > maxWidth {
                left = 0
                top += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(Self.frame(left: left, top: top, size: size))
            left += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return frames
    }

    // Factories, so the loops above contain no initializer calls.
    private static func point(left: CGFloat, top: CGFloat) -> CGPoint {
        CGPoint(x: left, y: top)
    }

    private static func frame(left: CGFloat, top: CGFloat, size: CGSize) -> CGRect {
        CGRect(origin: point(left: left, top: top), size: size)
    }

    private static func proposal(for size: CGSize) -> ProposedViewSize {
        ProposedViewSize(size)
    }

    private static func proposal(width: CGFloat?) -> ProposedViewSize {
        ProposedViewSize(width: width, height: nil)
    }
}

