import SwiftUI
import TerminalBridgeKit
import TonamoxCore

/// «Contexto» for the selected on-device GGUF: Automático or a fixed window, kept per model. The new window applies
/// the next time the model loads; the chat's next turn reloads it.
struct ContextWindowControls: View {
    let choice: ModelChoice
    let local: Model
    /// Rebuilds the catalogue, so the selected choice carries the new window.
    let onChange: () -> Void
    /// Re-reads the stored setting after a change; the preferences are not observable.
    @State private var revision = 0

    var body: some View {
        let _ = revision
        let sizing = LocalModelCatalog.sizingModel(for: local, catalogueID: choice.catalogueID)
        let automatic = HardwareAnalyzer.automaticContextWindow(for: sizing.withContextWindow(nil))
        let summary = ContextWindowSummary(sizing: sizing, modelID: local.id, automatic: automatic)
        Picker(selection: Binding(get: { summary.selected }, set: { select($0) })) {
            ForEach(summary.options, id: \.self) { option in
                Text(verbatim: ContextWindowText.optionTitle(option, automatic: automatic)).tag(option)
            }
        } label: {
            Text(verbatim: ContextWindowText.title)
        }
        .accessibilityHint(Text(verbatim: ContextWindowText.footer))
        .accessibilityIdentifier("model.contextWindow")
        if let note = summary.memoryNote {
            Text(verbatim: note)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("model.contextWindow.memory")
        }
        if let warning = summary.warning {
            Label(warning, systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("model.contextWindow.warning")
        }
    }

    private func select(_ setting: ContextWindowSetting) {
        ContextWindowPreferences().set(setting, for: local.id)
        revision += 1
        onChange()
    }
}

private extension ContextWindowSummary {
    init(sizing: Model, modelID: Model.ID, automatic: Int) {
        self.init(stored: ContextWindowPreferences().setting(for: modelID), automatic: automatic,
                  ceiling: HardwareAnalyzer.contextWindowCeiling(for: sizing),
                  kvMegabytes: { sizing.estimatedKVCacheMB(contextLength: $0) })
    }
}

extension ModelChoice {
    /// What «Contexto» shows for this model; nil without that control. May read a GGUF header the first time.
    var contextOptions: ContextWindowSummary? {
        guard case .onDisk(let local) = kind, local.format == .gguf else { return nil }
        let sizing = LocalModelCatalog.sizingModel(for: local, catalogueID: catalogueID)
        let automatic = HardwareAnalyzer.automaticContextWindow(for: sizing.withContextWindow(nil))
        return ContextWindowSummary(sizing: sizing, modelID: local.id, automatic: automatic)
    }
}
