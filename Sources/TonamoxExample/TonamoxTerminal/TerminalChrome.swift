import SwiftUI
import TerminalBridgeKit

/// The chat's title: the engine's short name and a chevron; a tap opens the model sheet. The toolbar draws the
/// background. Past the first accessibility size the bar stops growing and a long press shows the large name.
struct ModelTitleButton: View {
    let choice: ModelChoice?
    /// The other selectable titles, so two quantizations of one model stay apart.
    var otherTitles: [String] = []
    let action: () -> Void

    var body: some View {
        let chip = ModelChipText(title: choice?.title, placement: choice?.source.placement, otherTitles: otherTitles)
        // The place stays visible for anything that leaves the iPhone; the on-device default needs no word.
        let remotePlace = choice?.source.placement == .device ? nil : chip.place
        Button(action: action) {
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    Text(verbatim: chip.name)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.secondary)
                        .layoutPriority(1)
                        .accessibilityHidden(true)
                }
                if let remotePlace {
                    Text(verbatim: remotePlace)
                        .font(.caption2)
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                }
            }
            // Explicit colour: a toolbar button would tint the name like a link.
            .foregroundStyle(Color.primary)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityShowsLargeContentViewer {
            Label(chip.name, systemImage: "chevron.down")
        }
        .accessibilityLabel(Text(verbatim: chip.accessibilityLabel))
        .accessibilityHint(Text("Abre «\(ModelPickerText.sheetTitle)»."))
        .accessibilityIdentifier("terminal.modelButton")
    }
}

/// The leading toolbar menu with every setting; a dot shows when the web server is on or has a problem.
struct SettingsMenuButton: View {
    let webServer: WebServerController
    let isRunningCapabilityTests: Bool
    let isTestModeOn: Bool
    let open: (SettingsMenuEntry) -> Void

    var body: some View {
        let status = webServer.status
        Menu {
            ForEach(SettingsMenuEntry.MenuSection.allCases, id: \.self) { section in
                Section {
                    ForEach(section.entries, id: \.self) { entry in
                        if entry == .testMode {
                            Toggle(isOn: Binding(get: { isTestModeOn }, set: { _ in open(entry) })) {
                                Label(entry.title, systemImage: entry.symbol)
                            }
                            .accessibilityIdentifier(entry.identifier)
                        } else {
                            entryButton(entry, status: status)
                        }
                    }
                }
            }
        } label: {
            Label(SettingsMenuEntry.menuTitle, systemImage: SettingsMenuEntry.menuSymbol)
                .overlay(alignment: .topTrailing) {
                    if status.isActive || status.isProblem {
                        Circle()
                            .fill(status.isProblem ? Color.orange : Color.green)
                            .frame(width: 8, height: 8)
                            .offset(x: 3, y: -3)
                    }
                }
        }
        .accessibilityValue(Text(verbatim: status.isActive || status.isProblem ? "Servidor web: " + status.title : ""))
        .accessibilityIdentifier(SettingsMenuEntry.menuIdentifier)
    }

    private func entryButton(_ entry: SettingsMenuEntry, status: WebServerStatus) -> some View {
        Button {
            open(entry)
        } label: {
            Label(entry.title, systemImage: entry.symbol)
            // Only a live state gets a second line; descriptions made the menu scroll.
            if let line = subtitle(for: entry, status: status) {
                Text(verbatim: line)
            }
        }
        // A delete or "Try it" mid-run would evict or swap the battery's weights.
        .disabled(entry == .downloads && isRunningCapabilityTests)
        .accessibilityIdentifier(entry.identifier)
    }

    /// The web server row shows its live state, as the old toolbar button's value did.
    private func subtitle(for entry: SettingsMenuEntry, status: WebServerStatus) -> String? {
        guard entry == .webServer, status.isActive || status.isProblem else { return nil }
        return status.title
    }
}

/// The one trailing toolbar button: the keyboard channel needs turning on every launch, and its state shows here.
struct KeyboardToolbarButton: View {
    @ObservedObject var keyboard: BluetoothKeyboard
    let action: () -> Void

    var body: some View {
        let readiness = keyboard.readiness
        Button(action: action) {
            Label("Teclado", systemImage: "keyboard")
                .overlay(alignment: .topTrailing) {
                    if keyboard.isActive {
                        Image(systemName: readiness == .ready ? "circle.fill" : "exclamationmark.circle.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(readiness == .ready ? Color.green : Color.orange)
                            .offset(x: 4, y: -4)
                    }
                }
        }
        .accessibilityValue(Text(verbatim: readiness.message ?? "listo"))
        .accessibilityIdentifier("terminal.keyboardButton")
    }
}
