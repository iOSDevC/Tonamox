import SwiftUI
import TerminalBridgeKit
import TonamoxUI

/// «Archivos» on the files page: downloads and shared storage, one tap each. The search lives in «Explorar modelos».
struct ModelFilesSection: View {
    @ObservedObject var chat: TerminalChatViewModel
    /// A root sheet, so it never stacks on the model sheet.
    let onOpenSharedStorage: () -> Void

    var body: some View {
        Section {
            NavigationLink {
                DownloadedModelsList(extraFolders: [URL.documentsDirectory])
                    .onDisappear(perform: chat.refreshCatalog)
            } label: {
                Label(ModelPickerText.downloadedModels, systemImage: "internaldrive")
            }
            // A delete or "Try it" mid-run would evict, load or swap weights under the battery.
            .disabled(chat.isRunningCapabilityTests)
            .accessibilityIdentifier("model.downloads")
            Button {
                onOpenSharedStorage()
            } label: {
                Label {
                    // Explicit colour: inside a List button the title would take the tint, unlike its neighbours.
                    Text(verbatim: ModelPickerText.sharedStorage).foregroundStyle(Color.primary)
                } icon: {
                    Image(systemName: "externaldrive.connected.to.line.below")
                }
            }
            .disabled(chat.isRunningCapabilityTests)
            .accessibilityIdentifier("model.sharedStorage")
        } header: {
            Text(verbatim: ModelBrowserText.filesSection)
        } footer: {
            Text(verbatim: ModelBrowserText.filesFooter)
        }
    }
}

/// «Memoria al salir de la app»: the last releases, updated while one is still running.
struct BackgroundReleasesSection: View {
    @AppStorage(BackgroundReleaseLog.defaultsKey) private var stored: Data?
    @AppStorage(MeasurementPreferences.revealedKey) private var showsMeasurements = false
    @State private var taps = RevealTaps()

    var body: some View {
        let releases = BackgroundReleaseLog(data: stored).entries
        Section {
            if releases.isEmpty {
                Text(verbatim: BackgroundReleaseText.empty).foregroundStyle(.secondary)
            }
            ForEach(releases, content: row)
        } header: {
            Text(verbatim: BackgroundReleaseText.section)
                .onTapGesture(perform: countTap)
                .accessibilityRespondsToUserInteraction(false)
        } footer: {
            Text(verbatim: BackgroundReleaseText.footer)
        }
    }

    /// Five quick taps show «Mediciones», which few people need.
    private func countTap() {
        guard taps.tap(at: .now), !showsMeasurements else { return }
        showsMeasurements = true
        AccessibilityNotification.Announcement(MeasurementText.revealed).post()
    }

    private func row(_ entry: BackgroundRelease) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: BackgroundReleaseText.outcome(entry, launchID: BackgroundModelRelease.launchID))
            Group {
                Text(verbatim: BackgroundReleaseText.title(entry))
                if let detail = BackgroundReleaseText.detail(entry) { Text(verbatim: detail) }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("model.backgroundRelease")
    }
}

/// «Archivos y depuración», pushed from the model sheet. `debugRows` are the sheet's own rows, so picking one closes
/// the sheet rather than this page.
struct ModelFilesPage<DebugRows: View>: View {
    @ObservedObject var chat: TerminalChatViewModel
    let onOpenSharedStorage: () -> Void
    @ViewBuilder let debugRows: DebugRows
    @AppStorage(MeasurementPreferences.revealedKey) private var showsMeasurements = false

    var body: some View {
        let hasDebug = !chat.catalog.debugChoices.isEmpty
        List {
            ModelFilesSection(chat: chat, onOpenSharedStorage: onOpenSharedStorage)
            if hasDebug {
                Section {
                    debugRows
                } header: {
                    Text(verbatim: ModelGroup.debug.title)
                }
            }
            if showsMeasurements {
                Section {
                    NavigationLink {
                        MeasurementView(chat: chat)
                    } label: {
                        Label(MeasurementText.title, systemImage: "gauge.with.dots.needle.bottom.50percent")
                    }
                    .accessibilityIdentifier("model.measurements")
                }
            }
            BackgroundReleasesSection()
            MemoryEventsSection()
        }
        .navigationTitle(ModelBrowserText.filesPageTitle(hasDebug: hasDebug))
        .navigationBarTitleDisplayMode(.inline)
    }
}
