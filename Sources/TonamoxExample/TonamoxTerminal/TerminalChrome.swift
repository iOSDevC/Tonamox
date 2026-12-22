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
