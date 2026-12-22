import SwiftUI
import TerminalBridgeKit

/// A preset's full model list, searchable. Choosing a row sets the same model id the form's rows set.
struct ProviderModelListView: View {
    let preset: ProviderPreset
    let entries: [ProviderModelEntry]
    /// The id in use, or empty for the default.
    @Binding var model: String
    let fallback: String?
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    private var current: String {
        let typed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? (fallback ?? "") : typed
    }

    var body: some View {
        let visible = ProviderModelListFilter.visible(entries, query: query, now: .now, keeping: current)
        List {
            Section {
                if visible.isEmpty {
                    Text(ProviderModelListText.noMatches)
                        .foregroundStyle(.secondary)
                }
                ForEach(visible) { entry in
                    row(entry)
                }
            } footer: {
                Text(verbatim: ProviderModelListText.privacyExplanation)
            }
        }
        .searchable(text: $query, prompt: Text(ProviderModelListText.searchPrompt))
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .navigationTitle(ProviderModelListText.listTitle(preset))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ entry: ProviderModelEntry) -> some View {
        let isSelected = entry.id == current
        return Button {
            model = entry.id == fallback ? "" : entry.id
            ProviderAccountStore.rememberPrice(of: entry, for: preset)
            if preset.id == .venice { ReasoningControls.rememberVeniceCapability(of: entry) }
            dismiss()
        } label: {
            HStack(alignment: .top) {
                ProviderModelRowContent(entry: entry)
                Spacer(minLength: 8)
                if isSelected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ProviderModelListText.accessibilityLabel(entry))
        .accessibilityHint("Usa este modelo en los próximos mensajes.")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// The lines of one model: name, id, privacy, price, context, badges and any retirement.
private struct ProviderModelRowContent: View {
    let entry: ProviderModelEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: entry.name ?? entry.id)
                .font(.body)
                .foregroundStyle(Color.primary)
            Text(verbatim: entry.id)
                .font(.caption.monospaced())
                .foregroundStyle(Color.secondary)
            Text(verbatim: ([ProviderModelListText.privacyLabel(entry.privacy)]
                + [ProviderModelListText.context(entry)].compactMap { $0 }).joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(Color.secondary)
            Text(verbatim: ProviderModelListText.price(entry))
                .font(.caption)
                .foregroundStyle(Color.secondary)
            let features = ProviderModelListText.badgeKinds(entry).filter { $0 != .uncensored }.map(\.title)
            if entry.isUncensored || !features.isEmpty {
                HStack(spacing: 6) {
                    if entry.isUncensored {
                        UncensoredBadge()
                    }
                    if !features.isEmpty {
                        Text(verbatim: features.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(Color.secondary)
                    }
                }
            }
            if let deprecation = ProviderModelListText.deprecation(entry) {
                Text(verbatim: deprecation)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if entry.offersEndToEndEncryption {
                Text(verbatim: ProviderModelListText.endToEndNote)
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
        }
    }
}

private struct UncensoredBadge: View {
    var body: some View {
        Text(verbatim: ProviderModelListText.uncensored)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(Color.white)
            .background(Color.red.opacity(0.85), in: Capsule())
    }
}
