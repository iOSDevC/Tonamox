import SwiftUI
import TonamoxCore
import TerminalBridgeKit
import TonamoxUI

/// "Selecciona un modelo": a Local / Remoto switch over what is on disk plus Apple's model, or the cloud and
/// local-network engines. Only the Local tab shows «Archivos y depuración» and the capability tests, which act on
/// on-device models. «Explorar modelos» opens the cards.
/// Downloads start only on a model's Hugging Face page, on a tap; a remote engine is used only after a tap here.
struct ModelPickerView: View {
    @ObservedObject var chat: TerminalChatViewModel
    @ObservedObject var archive: CapabilityResultStore
    /// Pushes "Pruebas de capacidades" on the root stack; a page inside this sheet would close with it.
    var onTestCapabilities: () -> Void = {}
    /// Root sheets, so a second sheet never stacks on this one.
    var onOpenSettings: () -> Void = {}
    var onOpenSharedStorage: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var cloudRequest: RemoteChoiceRow?
    @State private var pendingDelete: ModelChoice?
    @State private var deleteProblem: String?
    @State private var cloudModelPreset: ProviderPresetID?
    @State private var providersFormChoice: ProviderFormChoice?
    /// «Añadir proveedor»: the providers list with every card collapsed.
    @State private var showsProviders = false
    @State private var showsBrowser = false
    @State private var showsFiles = false
    /// Set once on appear, from where the engine in use runs.
    @State private var tab: ModelSheetTab?
    @State private var detent: PresentationDetent = .medium
    /// Model key of the saved reports on screen.
    @State private var openedReportKey: String?
    @AppStorage(TerminalSystemPrompt.defaultsKey) private var terminalContext = false
    @AppStorage(ReasoningSetting.defaultsKey) private var reasoning: ReasoningSetting = .medium
    @AppStorage(ReplyLength.defaultsKey) private var length: ReplyLength = .short
    @AppStorage(MeasuredDecodeArchive.defaultsKey) private var measuredDecodes: Data?

    var body: some View {
        NavigationStack {
            List {
                tabSection
                switch tab ?? .local {
                case .local:
                    downloadedSection
                    systemSection
                    filesRowSection
                    if !selectedIsRemote {
                        testSection
                    }
                case .remote:
                    if chat.catalog.remote.isEmpty {
                        remoteEmptySection
                    }
                    let remote = ModelGroup.bucket(chat.catalog.remote) { $0.choice.source }
                    ForEach(ModelGroup.allCases, id: \.self) { group in
                        remoteSection(group, rows: remote[group] ?? [])
                    }
                    if !chat.catalog.remote.isEmpty {
                        manageProvidersSection
                    }
                }
            }
            .navigationTitle(ModelPickerText.sheetTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                        .accessibilityIdentifier("model.done")
                }
            }
            .navigationDestination(item: $cloudModelPreset) { id in
                CloudModelForm(preset: ProviderPreset.preset(id), onChange: chat.refreshCatalog)
            }
            .navigationDestination(item: $providersFormChoice) { initial in
                ProvidersForm(initial: initial, onChange: chat.refreshCatalog)
            }
            .navigationDestination(isPresented: $showsProviders) {
                ProvidersForm(onChange: chat.refreshCatalog)
            }
            .navigationDestination(isPresented: $showsFiles) {
                ModelFilesPage(chat: chat, onOpenSharedStorage: onOpenSharedStorage) {
                    ForEach(chat.catalog.debugChoices) { choice in
                        choiceRow(choice)
                    }
                }
            }
            .navigationDestination(isPresented: $showsBrowser) {
                ModelBrowserView(chat: chat, archive: archive, onUse: { dismiss() })
            }
            // Read-only, so it stays inside the sheet, unlike the battery page.
            .navigationDestination(item: $openedReportKey) { modelKey in
                SavedReportView(levels: archive.levels(of: modelKey), specialtyDomain: CapabilityResultStore
                    .catalogueDomain(of: modelKey, among: chat.catalog.onDevice + chat.catalog.ggufFiles))
            }
            .confirmationDialog(
                "¿Usar \(cloudRequest?.choice.title ?? "") en lugar de un modelo local?",
                isPresented: Binding(get: { cloudRequest != nil }, set: { if !$0 { cloudRequest = nil } }),
                titleVisibility: .visible,
                presenting: cloudRequest
            ) { row in
                Button("Permitir y usar") { allowCloud(for: row) }
                Button("Cancelar", role: .cancel) {}
            } message: { _ in
                Text("Tus mensajes saldrán del iPhone hacia ese proveedor y pueden tener coste. Cada mensaje seguirá pidiendo tu aprobación antes de enviarse. El permiso se guarda; puedes quitarlo en «Claves API y envío remoto».")
            }
        }
        // Cards do not fit at medium height.
        .presentationDetents([.medium, .large], selection: $detent)
        .onChange(of: showsBrowser) { if showsBrowser { detent = .large } }
        .onAppear {
            if tab == nil { tab = ModelSheetTab.initial(for: chat.selectedChoice?.source.placement) }
            chat.refreshCatalog()
        }
        .onChange(of: ModelDownloadCenter.shared.revision) { chat.refreshCatalog() }
    }

    // MARK: Sections

    private var tabSection: some View {
        Section {
            Picker(selection: Binding(get: { tab ?? .local }, set: { tab = $0 })) {
                ForEach(ModelSheetTab.allCases, id: \.self) { option in
                    Text(verbatim: option.title).tag(option)
                }
            } label: {
                Text(verbatim: ModelBrowserText.tabLabel)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("model.tab")
        }
    }

    private var downloadedSection: some View {
        downloadedRows
            .confirmationDialog(Text("¿Borrar \(pendingDelete?.title ?? "")?"),
                                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                                titleVisibility: .visible) {
                Button(ModelCardDeleteText.confirm, role: .destructive) { deletePending() }
            } message: {
                Text("Se borra el archivo de este iPhone; puedes volver a descargarlo.")
            }
            .alert(ModelCardDeleteText.refusalTitle,
                   isPresented: Binding(get: { deleteProblem != nil }, set: { if !$0 { deleteProblem = nil } })) {
                Button(ModelCardDeleteText.ok) { deleteProblem = nil }
            } message: {
                Text(verbatim: deleteProblem ?? "")
            }
    }

    private func deletePending() {
        guard let choice = pendingDelete, case .onDisk(let model) = choice.kind else { return }
        pendingDelete = nil
        if chat.selectedChoice?.id == choice.id {
            deleteProblem = ModelCardDeleteText.selectedRefusal(name: choice.title)
            return
        }
        if chat.isRunningCapabilityTests {
            deleteProblem = ModelCardDeleteText.runningTestsRefusal
            return
        }
        do {
            let freed = try ModelDownloadCenter.shared.deleteInstalled(model, extraFolders: [URL.documentsDirectory])
            chat.refreshCatalog()
            AccessibilityNotification.Announcement(ModelCardDeleteText.deleted(freedBytes: freed)).post()
        } catch {
            deleteProblem = error.localizedDescription
        }
    }

    private var downloadedRows: some View {
        Section {
            let choices = chat.catalog.onDevice + chat.catalog.ggufFiles
            if choices.isEmpty {
                emptyState
            }
            ForEach(choices) { choice in
                choiceRow(choice)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        if case .onDisk = choice.kind {
                            Button(ModelCardDeleteText.confirm, systemImage: ModelCardDeleteText.symbol, role: .destructive) {
                                pendingDelete = choice
                            }
                        }
                    }
            }
            if !choices.isEmpty {
                exploreRow
            }
        } header: {
            Text(verbatim: ModelBrowserText.downloadedSection)
        } footer: {
            if chat.isRunningCapabilityTests {
                Text(verbatim: ModelPickerText.runningTestsFooter)
                    .accessibilityIdentifier("model.runningTestsFooter")
            }
        }
    }

    private var systemSection: some View {
        Section {
            appleRow
        } header: {
            Text(verbatim: ModelBrowserText.systemSection)
        }
    }

    /// Every remote row goes in the group of its source, so a row with an unexpected source still shows somewhere.
    @ViewBuilder
    private func remoteSection(_ group: ModelGroup, rows: [RemoteChoiceRow]) -> some View {
        if !rows.isEmpty {
            Section {
                ForEach(rows) { row in
                    remoteRow(row)
                }
            } header: {
                Text(verbatim: group.title)
            } footer: {
                if group == .cloud {
                    Text(verbatim: ModelPickerText.remoteFooter)
                }
            }
        }
    }

    /// No key saved and no server configured: say so and lead to «Proveedores».
    private var remoteEmptySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Label {
                    Text(verbatim: RemoteTabContent.emptyTitle)
                        .font(.headline)
                } icon: {
                    Image(systemName: RemoteTabContent.emptySymbol)
                        .foregroundStyle(Color.secondary)
                }
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("model.remoteEmpty")
                Text(verbatim: RemoteTabContent.emptyDetail)
                    .font(.callout)
                    .foregroundStyle(Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    showsProviders = true
                } label: {
                    Label(RemoteTabContent.addProvider, systemImage: ProvidersFormText.addCustomSymbol)
                        .glassButtonLabel()
                }
                .modifier(GlassButtonStyle())
                .accessibilityHint(Text(verbatim: RemoteTabContent.addProviderHint))
                .accessibilityIdentifier("model.addProvider")
            }
            .padding(.vertical, 4)
        }
    }

    private var manageProvidersSection: some View {
        Section {
            Button {
                showsProviders = true
            } label: {
                ModelRowLabel(title: ProvidersFormText.title, detail: RemoteTabContent.manageDetail,
                              symbol: RemoteTabContent.manageSymbol, accessory: .chevron)
            }
            .accessibilityIdentifier("model.manageProviders")
        }
    }

    private var exploreRow: some View {
        Button {
            showsBrowser = true
        } label: {
            ModelRowLabel(title: ModelBrowserText.explore, detail: ModelBrowserText.exploreDetail,
                          symbol: ModelBrowserText.exploreSymbol, accessory: .chevron)
        }
        // A download mid-run would evict or swap weights under the battery.
        .disabled(chat.isRunningCapabilityTests)
        .accessibilityLabel(Text(verbatim: ModelBrowserText.explore))
        .accessibilityHint(Text(verbatim: ModelBrowserText.exploreHint))
        .accessibilityIdentifier("model.explore")
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: ModelPickerText.emptyOnDevice)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("model.empty")
            Button {
                showsBrowser = true
            } label: {
                Label(ModelBrowserText.explore, systemImage: ModelBrowserText.exploreSymbol)
                    .glassButtonLabel()
            }
            .modifier(GlassButtonStyle())
            // A download mid-run would evict or swap weights under the battery.
            .disabled(chat.isRunningCapabilityTests)
            .accessibilityHint(Text(verbatim: ModelBrowserText.exploreHint))
            .accessibilityIdentifier("model.findModels")
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var appleRow: some View {
        switch chat.catalog.apple {
        case .available:
            choiceRow(LocalModelCatalog.appleChoice)
        case .unavailable(let short, let full):
            ModelRowLabel(title: LocalModelCatalog.appleChoice.title, detail: ModelPickerText.appleDetail,
                          note: short, accessory: .lock)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: ModelRowLabel.spokenLabel(
                    title: LocalModelCatalog.appleChoice.title, detail: ModelPickerText.appleDetail,
                    placement: .device, lockReason: short)))
                .accessibilityHint(Text(verbatim: full))
                .accessibilityIdentifier("model.choice.apple")
        }
    }

    /// Read when the next reply starts; a capability run keeps the values it started with.
    /// Downloads, shared storage and the debug engines live on their own page, so the sheet stays about choosing.
    private var filesRowSection: some View {
        let hasDebug = !chat.catalog.debugChoices.isEmpty
        return Section {
            Button {
                showsFiles = true
            } label: {
                ModelRowLabel(title: ModelBrowserText.filesPageTitle(hasDebug: hasDebug),
                              detail: ModelBrowserText.filesPageDetail(hasDebug: hasDebug),
                              symbol: ModelBrowserText.filesSymbol, accessory: .chevron)
            }
            .accessibilityIdentifier("model.files")
        }
    }

    /// The capability tests run only on-device engines, so a selected cloud or LAN engine hides the row.
    private var selectedIsRemote: Bool {
        if case .remote = chat.selectedChoice?.kind { return true }
        return false
    }

    private var testSection: some View {
        Section {
            Button {
                dismiss()
                onTestCapabilities()
            } label: {
                ModelRowLabel(title: ModelPickerText.testThisModel,
                              detail: chat.selectedChoice?.title ?? ModelChipText.noSelectionName,
                              symbol: "checklist", accessory: .chevron)
            }
            .accessibilityIdentifier("model.capabilityTests")
        }
    }

    // MARK: Rows

    private func remoteRow(_ row: RemoteChoiceRow) -> some View {
        RemoteModelRow(
            row: row,
            isSelected: row.choice.id == chat.selectedChoiceID,
            isRunningCapabilityTests: chat.isRunningCapabilityTests,
            onTap: { tap(row) },
            onDetail: { openDetail(for: row) }
        )
    }

    @ViewBuilder
    private func choiceRow(_ choice: ModelChoice) -> some View {
        let modelKey = CapabilityResultStore.modelKey(for: choice)
        let primary = modelKey.flatMap { CapabilityReportArchive.primaryReport(of: $0, in: archive.reports) }
        if let modelKey, let primary {
            HStack(spacing: 4) {
                selectButton(choice, summary: CapabilitySummary(primary: primary, levels: archive.levels(of: modelKey)))
                    .buttonStyle(.borderless)
                    .tint(.primary)
                Button {
                    openedReportKey = modelKey
                } label: {
                    Image(systemName: "list.bullet.clipboard")
                        .imageScale(.large)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text(verbatim: CapabilityText.openSavedReportLabel(model: choice.title)))
                .accessibilityIdentifier("model.capabilityReport." + choice.id)
            }
        } else {
            selectButton(choice, summary: nil)
        }
    }

    private func selectButton(_ choice: ModelChoice, summary: CapabilitySummary?) -> some View {
        let isSelected = choice.id == chat.selectedChoiceID
        let title = choice.weights == nil ? choice.title : ModelCardText.familyName(choice.title)
        return Button {
            chat.selectedChoiceID = choice.id
            dismiss()
        } label: {
            ModelRowLabel(title: title, detail: choice.detail, summary: summary,
                          safetyFiltersRemoved: choice.safetyFiltersRemoved,
                          accessory: isSelected ? .checkmark : .none)
        }
        // The battery keeps its engine; switching models mid-run would load a second set of weights.
        .disabled(chat.isRunningCapabilityTests)
        .accessibilityLabel(Text(verbatim: ModelRowLabel.spokenLabel(
            title: title, detail: choice.detail, placement: choice.source.placement, summary: summary,
            safetyFiltersRemoved: choice.safetyFiltersRemoved)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("model.choice." + choice.id)
    }

    private func tap(_ row: RemoteChoiceRow) {
        if let lock = row.lock {
            resolve(row, lock: lock)
        } else {
            chat.selectedChoiceID = row.choice.id
            dismiss()
        }
    }

    private func openDetail(for row: RemoteChoiceRow) {
        guard case .remote(let kind) = row.choice.kind else { return }
        switch kind {
        case .compatibleServer: providersFormChoice = .other
        case .preset(let id): cloudModelPreset = id
        }
    }

    /// A locked remote row leads to what unlocks it instead of sitting there greyed out.
    private func resolve(_ row: RemoteChoiceRow, lock: RemoteLock) {
        let preset: ProviderPresetID? = if case .remote(.preset(let id)) = row.choice.kind { id } else { nil }
        switch lock {
        case .cloudNotAllowed:
            cloudRequest = row
        case .serverNotConfigured, .serverNotLocal:
            providersFormChoice = .other
        case .missingKey:
            providersFormChoice = preset.map { .preset($0) } ?? .other
        case .modelNotChosen:
            cloudModelPreset = preset
        case .remoteOff:
            onOpenSettings()
        }
    }

    /// The permission is kept even mid-run; only the switch waits, since the battery keeps its engine.
    private func allowCloud(for row: RemoteChoiceRow) {
        HybridSettings.shared.policy.allowCloud = true
        chat.refreshCatalog()
        guard !chat.isRunningCapabilityTests else { return }
        chat.selectedChoiceID = row.choice.id
        dismiss()
    }
}
