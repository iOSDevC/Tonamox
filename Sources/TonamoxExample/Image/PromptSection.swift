import SwiftUI
import TonamoxImageGen

// MARK: - PromptSection

/// The prompt, its style and helpers, the text the model gets, and a warning when the model can't read all of it.
struct PromptSection: View {
    @Bindable var state: ImageGenState
    @State private var showsHelpers = ImageGenState.isPreview

    private var text: PromptText { state.inputs.text }

    var body: some View {
        Section("Prompt") {
            TextField("Describe the image", text: $state.inputs.text.typed, axis: .vertical)
                .lineLimit(2...6)
            Picker("Style preset", selection: $state.inputs.text.style) {
                ForEach(StylePreset.allCases) { Text($0.title).tag($0) }
            }
            DisclosureGroup(isExpanded: $showsHelpers) {
                ForEach(PromptChip.Topic.allCases) { topic in
                    PromptChipRow(shownTopic: topic, selection: $state.inputs.text.chips)
                }
                if !text.chips.isEmpty {
                    Button("Clear helpers") { state.inputs.text.chips = [] }
                }
            } label: {
                LabeledContent("Light, framing, lens, mood",
                               value: text.chips.isEmpty ? "None" : "\(text.chips.count) chosen")
            }
            if text.addsWords && !text.final.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Text sent to the model").font(.caption).foregroundStyle(.secondary)
                    Text(verbatim: text.final).font(.callout).textSelection(.enabled)
                }
            }
            PromptLengthNote(text: text.final, subject: "This text", model: state.selectedModel)
        }
    }
}

// MARK: - Chips

enum ChipMetrics {
    #if os(macOS)
    static let minimumHeight: CGFloat = 28
    #else
    static let minimumHeight: CGFloat = 44
    #endif
}

private struct PromptChipRow: View {
    let shownTopic: PromptChip.Topic
    @Binding var selection: Set<PromptChip>

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(shownTopic.rawValue).font(.caption).foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            ChipFlow(spacing: 8) {
                ForEach(shownTopic.chips) { chip in
                    PromptChipButton(chip: chip, isOn: selection.contains(chip)) {
                        selection.formSymmetricDifference([chip])
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }
}

private struct PromptChipButton: View {
    let chip: PromptChip
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 4) {
                // Always there, so a chip keeps its width; colour alone would not tell the state.
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle").imageScale(.small)
                Text(chip.title)
            }
            .font(.callout)
            .padding(.horizontal, 12)
            .frame(minHeight: ChipMetrics.minimumHeight)
            .background(isOn ? AnyShapeStyle(.tint.opacity(0.2)) : AnyShapeStyle(.quaternary), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(chip.title)
        .accessibilityValue(isOn ? "Added" : "Not added")
        .accessibilityHint("Adds “\(chip.words)” to the prompt")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Left-to-right rows that wrap. A chip wider than the row, at large text sizes, wraps its own text.
private struct ChipFlow: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, arrange(subviews, width: bounds.width).frames) {
            place(subview, at: frame.offsetBy(dx: bounds.minX, dy: bounds.minY))
        }
    }

    private func place(_ subview: LayoutSubview, at frame: CGRect) {
        subview.place(at: frame.origin, proposal: ProposedViewSize(frame.size))
    }

    private func size(of subview: LayoutSubview, within width: CGFloat) -> CGSize {
        let ideal = subview.sizeThatFits(.unspecified)
        guard ideal.width > width else { return ideal }
        return subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var next = CGRect.zero
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            next.size = size(of: subview, within: width)
            if next.minX > 0, next.maxX > width {
                next.origin.x = 0
                next.origin.y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(next)
            rowHeight = max(rowHeight, next.height)
            widest = max(widest, next.maxX)
            next.origin.x = next.maxX + spacing
        }
        return (frames, CGSize(width: widest, height: next.minY + rowHeight))
    }
}

// MARK: - Length

/// Warns when the model can't read all of `text`. Counting parses the vocabulary the first time, so it waits for a
/// pause in the typing and runs off the main actor.
struct PromptLengthNote: View {
    let text: String
    /// How the sentence calls the text: "This text".
    let subject: String
    let model: CoreMLDiffusionModel
    private static let pause = Duration.milliseconds(400)
    @State private var counted: DiffusionPromptLength?

    private struct Key: Equatable {
        let text: String
        let modelID: String
    }

    var body: some View {
        // Always a row, and not a Group, so one task lives through both branches.
        VStack(alignment: .leading) {
            if let counted, counted.isTruncated {
                Label {
                    Text("\(subject) takes \(counted.tokens) tokens and the model reads \(counted.limit). The end of "
                         + "the text is ignored: shorten it or remove some words.")
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
                .font(.callout)
                .foregroundStyle(.orange)
            } else {
                Text(counted.map { "Uses \($0.tokens) of the \($0.limit) tokens the model reads." }
                     ?? "The model reads only the start of a long text.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .task(id: Key(text: text, modelID: model.id)) { await measure() }
    }

    private func measure() async {
        do { try await Task.sleep(for: Self.pause) } catch { return }
        let measured = await Self.count(text, model: model)
        guard !Task.isCancelled else { return }
        counted = measured
    }

    @concurrent private nonisolated static func count(_ text: String,
                                                      model: CoreMLDiffusionModel) async -> DiffusionPromptLength? {
        #if DEBUG && targetEnvironment(simulator)
        if ImageStudioPreview.isOn { return ImageStudioPreview.promptLength(of: text) }
        #endif
        return model.promptLength(of: text)
    }
}
