import SwiftUI
import TerminalBridgeKit

/// The composer's «Tarea» chip: a tap opens the switch and the second step's destinations.
struct TaskChip: View {
    static let symbol = "checklist"

    @ObservedObject var chat: TerminalChatViewModel
    @State private var showsBlockedNote = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let mode = chat.taskMode
        let block = chat.taskChipBlock
        let isOn = mode.isOn && block == nil
        chip(mode, isOn: isOn, block: block)
            .accessibilityLabel(Text(verbatim: TaskChatText.chipAccessibilityLabel(isOn: isOn,
                                                                                   destination: mode.targetChoice)))
            .accessibilityHint(Text(verbatim: block.map(TaskChatText.chipBlocked) ?? TaskChatText.chipHint))
            .accessibilityAddTraits(isOn ? .isSelected : [])
            .accessibilityIdentifier("terminal.taskChip")
    }

    @ViewBuilder
    private func chip(_ mode: TaskModeController, isOn: Bool, block: TaskChatText.ChipBlock?) -> some View {
        if let block {
            // Dimmed but tappable, so the reason can be read.
            Button {
                showsBlockedNote = true
            } label: {
                label(isOn: false, destination: mode.targetChoice).opacity(0.5)
            }
            .buttonStyle(.plain)
            .alert(Text(verbatim: TaskChatText.chipBlocked(block)), isPresented: $showsBlockedNote) {
                Button("OK", role: .cancel) {}
            }
        } else {
            Menu {
                menu(mode)
            } label: {
                label(isOn: isOn, destination: mode.targetChoice)
            }
        }
    }

    @ViewBuilder
    private func menu(_ mode: TaskModeController) -> some View {
        Toggle(isOn: Binding { mode.isOn } set: { mode.isOn = $0 }) {
            Text(verbatim: TaskChatText.chipTitle)
            Text(verbatim: TaskChatText.chipHint)
        }
        Section {
            ForEach(TaskTargets.rows(chat.catalog.remote, selected: mode.targetChoice)) { row in
                // The chosen destination is on; tapping it again keeps it.
                Toggle(isOn: Binding { mode.targetChoice == row.choice } set: { _ in mode.targetChoice = row.choice }) {
                    Text(verbatim: TaskChatText.name(of: row.choice))
                    if let lock = row.lock {
                        Text(verbatim: lock.shortReason)
                    } else if row.choice == .device {
                        Text(verbatim: TaskChatText.deviceNote)
                    }
                }
                .disabled(row.lock != nil)
                .accessibilityIdentifier("terminal.taskDestination.\(row.choice.rawValue)")
            }
        } header: {
            Text(verbatim: TaskChatText.destinationTitle)
        }
        Section {
            ForEach(TaskChatText.limitsNotes, id: \.self) { Text(verbatim: $0) }
        }
    }

    /// At accessibility sizes the text wraps: a cut label would hide where the second step goes.
    private func label(isOn: Bool, destination: TaskDestinationChoice) -> some View {
        let wraps = typeSize.isAccessibilitySize
        let shape = RoundedRectangle(cornerRadius: wraps ? 20 : 100, style: .continuous)
        return HStack(spacing: 4) {
            Image(systemName: Self.symbol)
            Text(verbatim: TaskChatText.chipLabel(isOn: isOn, destination: destination))
        }
        .font(.footnote.weight(.semibold))
        .lineLimit(wraps ? nil : 1)
        .multilineTextAlignment(.leading)
        .foregroundStyle(isOn ? Color.white : Color.primary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.tertiarySystemFill)), in: shape)
        .frame(minHeight: 44)
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
    }
}
