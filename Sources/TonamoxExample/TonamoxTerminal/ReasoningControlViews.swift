import SwiftUI
import TerminalBridgeKit

/// The selected model's reasoning state as the chip and the settings rows show it.
struct ReasoningControlState {
    let modelKey: String
    let engine: ReasoningEngineKind?
    let capability: ReasoningCapability
    let stored: ReasoningChoice
    let resolved: ResolvedReasoning
    let globalOff: Bool
    let level: ReasoningSetting

    /// `choicesData` and the other values come from the views' `@AppStorage`, so a change redraws them.
    init?(chat: TerminalChatViewModel, choicesData: Data?, globalOff: Bool, level: ReasoningSetting) {
        guard let selected = chat.selectedChoice else { return nil }
        modelKey = ReasoningControls.choiceKey(for: selected)
        engine = ReasoningControls.engineKind(of: selected)
        capability = chat.reasoningCapability
        stored = ReasoningChoiceArchive.decode(choicesData)[modelKey] ?? .modelDefault
        self.globalOff = globalOff
        self.level = level
        resolved = ReasoningResolution.resolve(capability: capability, choice: stored, globalThinkingOff: globalOff,
                                               level: level, engine: engine ?? .gguf)
    }

    var rows: ReasoningControlRows {
        ReasoningControlRows(capability: capability, resolved: resolved, engine: engine)
    }

    var isLocked: Bool { capability.thinking == .alwaysOn }

    /// The picker's selection: the level in effect when the picker lists it, else «Predeterminado del modelo».
    var effortSelection: String? {
        resolved.effort.flatMap { capability.effort?.pickerValues.contains($0) == true ? $0 : nil }
    }

    func toggled() -> ReasoningChoice {
        stored.toggled(capability: capability, globalThinkingOff: globalOff, level: level)
    }

    func settingThinking(_ on: Bool) -> ReasoningChoice {
        stored.settingThinking(on, capability: capability, globalThinkingOff: globalOff, level: level)
    }

    func choosingEffort(_ value: String?) -> ReasoningChoice {
        stored.choosingEffort(value, capability: capability, globalThinkingOff: globalOff, level: level)
    }

    /// The archive with `choice` stored for this model.
    func archive(_ choice: ReasoningChoice, in choicesData: Data?) -> Data? {
        ReasoningChoiceArchive.encode(ReasoningChoiceArchive.updating(
            ReasoningChoiceArchive.decode(choicesData), modelID: modelKey, choice: choice))
    }
}

/// The composer's «Pensamiento» chip: a tap switches thinking for the selected model; with effort levels a
/// long press lists them. A locked model shows a lock and says why on tap.
struct ReasoningChip: View {
    @ObservedObject var chat: TerminalChatViewModel
    @AppStorage(ReasoningChoiceArchive.defaultsKey) private var choicesData: Data?
    @AppStorage(ReasoningSetting.thinkingOffDefaultsKey) private var globalOff = false
    @AppStorage(ReasoningSetting.defaultsKey) private var level: ReasoningSetting = .medium
    @State private var showsLockedNote = false

    var body: some View {
        if let state = ReasoningControlState(chat: chat, choicesData: choicesData, globalOff: globalOff, level: level),
           state.capability.showsChip {
            // A task's local steps never think, whatever this chip says.
            let isUnused = chat.taskMode.isOn && chat.taskChipBlock == nil
            chip(state)
                .opacity(isUnused ? 0.5 : 1)
                .disabled(chat.isRunningCapabilityTests)
                .alert(Text(verbatim: ReasoningControlText.lockedOnNote), isPresented: $showsLockedNote) {
                    Button("OK", role: .cancel) {}
                }
                .accessibilityLabel(Text(verbatim: ReasoningControlText.accessibilityLabel(state.resolved,
                                                                                   control: state.capability.effort)))
                .accessibilityHint(Text(verbatim: isUnused ? TaskChatText.localStepsNote : state.capability.showsEffort
                    ? ReasoningControlText.chipEffortHint : ReasoningControlText.chipHint))
                .accessibilityAddTraits(state.resolved.isOn == true ? .isSelected : [])
                .accessibilityIdentifier("terminal.reasoningChip")
        }
    }

    @ViewBuilder
    private func chip(_ state: ReasoningControlState) -> some View {
        if let control = state.capability.effort, state.capability.showsEffort {
            Menu {
                Picker(selection: effortBinding(state)) {
                    ForEach(ReasoningControlText.effortOptions(control)) { option in
                        Text(verbatim: option.title).tag(option.value)
                    }
                } label: {
                    Text(verbatim: ReasoningControlText.effortTitle)
                }
            } label: {
                label(state)
            } primaryAction: {
                tap(state)
            }
        } else {
            Button {
                tap(state)
            } label: {
                label(state)
            }
            .buttonStyle(.plain)
        }
    }

    private func tap(_ state: ReasoningControlState) {
        if state.isLocked {
            showsLockedNote = true
        } else {
            choicesData = state.archive(state.toggled(), in: choicesData)
        }
    }

    private func effortBinding(_ state: ReasoningControlState) -> Binding<String?> {
        Binding {
            state.effortSelection
        } set: { value in
            choicesData = state.archive(state.choosingEffort(value), in: choicesData)
        }
    }

    private func label(_ state: ReasoningControlState) -> some View {
        let isOn = state.resolved.isOn == true
        return HStack(spacing: 4) {
            Image(systemName: ReasoningControlText.chipSymbol)
            Text(verbatim: ReasoningControlText.chipLabel(state.resolved, control: state.capability.effort))
            if state.isLocked {
                Image(systemName: ReasoningControlText.lockSymbol)
                    .imageScale(.small)
            }
        }
        .font(.footnote.weight(.semibold))
        .lineLimit(1)
        .foregroundStyle(isOn ? Color.white : Color.primary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.tertiarySystemFill)), in: Capsule())
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

/// «Pensamiento», «Esfuerzo» and «Límite de razonamiento» in the reply settings, plus the notes under them.
struct ReasoningSettingsRows: View {
    let state: ReasoningControlState
    @Binding var choicesData: Data?
    @Binding var globalOff: Bool
    @Binding var level: ReasoningSetting
    let isDisabled: Bool

    var body: some View {
        let rows = state.rows
        if rows.showsThinking {
            Toggle(isOn: Binding {
                state.resolved.isOn == true
            } set: { on in
                choicesData = state.archive(state.settingThinking(on), in: choicesData)
            }) {
                Text(verbatim: ReasoningControlText.chipTitle)
            }
            .disabled(isDisabled || rows.thinkingLocked)
            .accessibilityIdentifier("model.thinking")
        }
        if rows.showsEffort, let control = state.capability.effort {
            Picker(selection: Binding {
                state.effortSelection
            } set: { value in
                choicesData = state.archive(state.choosingEffort(value), in: choicesData)
            }) {
                ForEach(ReasoningControlText.effortOptions(control)) { option in
                    Text(verbatim: option.title).tag(option.value)
                }
            } label: {
                Text(verbatim: ReasoningControlText.effortTitle)
            }
            .disabled(isDisabled)
            .accessibilityIdentifier("model.reasoningEffort")
        }
        if rows.showsLimit {
            Picker(selection: $level) {
                ForEach(ReasoningSetting.limitCases, id: \.self) { setting in
                    Text(verbatim: setting.title).tag(setting)
                }
            } label: {
                Text(verbatim: ReasoningControlText.limitTitle)
            }
            .disabled(isDisabled)
            .accessibilityIdentifier("model.reasoning")
        }
        ForEach(rows.notes, id: \.self) { note in
            Text(verbatim: note)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        if globalOff, state.engine != nil {
            Toggle(isOn: $globalOff) {
                Text(verbatim: ReasoningControlText.globalThinkingOffTitle)
            }
            .disabled(isDisabled)
            .accessibilityHint(Text(verbatim: ReasoningControlText.globalThinkingOffFooter))
            .accessibilityIdentifier("model.thinkingOffByDefault")
        }
    }
}
