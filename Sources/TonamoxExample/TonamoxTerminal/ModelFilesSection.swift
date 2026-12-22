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

/// «Archivos y depuración», pushed from the model sheet. `debugRows` are the sheet's own rows, so picking one closes
/// the sheet rather than this page.
struct ModelFilesPage<DebugRows: View>: View {
    @ObservedObject var chat: TerminalChatViewModel
    let onOpenSharedStorage: () -> Void
    @ViewBuilder let debugRows: DebugRows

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
        }
        .navigationTitle(ModelBrowserText.filesPageTitle(hasDebug: hasDebug))
        .navigationBarTitleDisplayMode(.inline)
    }
}
