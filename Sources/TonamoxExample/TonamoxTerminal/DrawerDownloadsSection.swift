import SwiftUI
import TerminalBridgeKit
import TonamoxUI

/// The drawer's «Descargas en curso»: the download center's download while it is in progress, monitoring only.
/// Its own view so progress updates redraw only this section, not the history.
struct DrawerDownloadsSection: View {
    let isBlocked: Bool
    /// Set when the section is pinned above the history: past this height it scrolls, so the history keeps room.
    let maxPinnedHeight: CGFloat?
    let openDownloads: () -> Void
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        let rows = Self.currentRows()
        if !rows.isEmpty {
            if let maxPinnedHeight {
                ScrollView {
                    content(rows)
                        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { contentHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(contentHeight, maxPinnedHeight))
            } else {
                content(rows)
            }
        }
    }

    private func content(_ rows: [DrawerDownloadRow]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: DrawerDownloads.title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            ForEach(rows) { row in
                entry(row)
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 12)
        // Without it the section's identifier replaces the rows' own.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("terminal.drawer.downloads")
    }

    private static func currentRows() -> [DrawerDownloadRow] {
        #if DEBUG
        if DrawerDownloadsPreview.isOn { return DrawerDownloadsPreview.rows }
        #endif
        // Read here, never through `activityChanged`: that callback belongs to the Live Activity.
        guard let activity = ModelDownloadCenter.shared.activity,
              let row = DrawerDownloads.row(fileKey: activity.fileKey,
                                            content: DownloadActivityController.content(of: activity)) else {
            return []
        }
        return [row]
    }

    private func entry(_ row: DrawerDownloadRow) -> some View {
        Button(action: openDownloads) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: row.name)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                bar(row)
                Text(verbatim: detail(row))
                    .font(.caption)
                    .foregroundStyle(row.isFailed ? Color.orange : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .multilineTextAlignment(.leading)
            .contentShape(Rectangle())
        }
        // Same gate as the Descargas entry: a delete or "Try it" mid-run would swap the battery's weights.
        .disabled(isBlocked)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(Text(verbatim: row.accessibilityLabel))
        .accessibilityValue(Text(verbatim: row.accessibilityValue))
        .accessibilityHint(Text(verbatim: DrawerDownloads.rowHint))
        .accessibilityIdentifier("terminal.drawer.download")
    }

    @ViewBuilder
    private func bar(_ row: DrawerDownloadRow) -> some View {
        Group {
            if let fraction = row.fraction {
                ProgressView(value: fraction)
            } else {
                ProgressView()
            }
        }
        // Linear even without a fraction, so an unknown size is not a spinner.
        .progressViewStyle(.linear)
        .tint(row.isFailed ? .orange : .primary)
    }

    /// «GGUF · Descargando · 1,2 GB de 4,5 GB».
    private func detail(_ row: DrawerDownloadRow) -> String {
        [row.format, row.stateText, row.progressText].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

#if DEBUG
/// `-tnxDrawerDownloadPreview` feeds fixed rows into this section only, so the simulator can show it without a
/// download; the download center is never touched.
enum DrawerDownloadsPreview {
    static let isOn = ProcessInfo.processInfo.arguments.contains("-tnxDrawerDownloadPreview")

    static let rows: [DrawerDownloadRow] = [
        DownloadActivityContent(name: "Qwen3 1.7B", format: "GGUF", done: 1_200_000_000, total: 4_500_000_000,
                                state: .downloading),
        DownloadActivityContent(name: "Gemma 3n E2B", format: "MLX", done: 350_000_000, total: 0,
                                state: .downloading),
        DownloadActivityContent(name: "Llama 3.2 3B", format: "GGUF", done: 900_000_000, total: 2_000_000_000,
                                state: .paused),
        DownloadActivityContent(name: "Phi 4 mini", format: "GGUF", done: 400_000_000, total: 2_400_000_000,
                                state: .failed, message: "Sin conexión")
    ].enumerated().compactMap { index, content in
        DrawerDownloads.row(fileKey: "preview-\(index)", content: content)
    }
}
#endif
