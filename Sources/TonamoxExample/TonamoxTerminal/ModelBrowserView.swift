import SwiftUI
import TerminalBridgeKit
import TonamoxCore
import TonamoxUI

/// «Explorar modelos», pushed inside the model sheet: installed models as one card per family, catalogue models that
/// fit this iPhone, and the Hugging Face search. Opening it reads no network; a download starts only on the model's
/// Hugging Face page.
struct ModelBrowserView: View {
    @ObservedObject var chat: TerminalChatViewModel
    @ObservedObject var archive: CapabilityResultStore
    /// The sheet's dismiss: this view's own would only pop it.
    let onUse: () -> Void
    @State private var query = ""
    @State private var filter: ModelBrowserFilter = .all
    /// Family id → the version picked on its card.
    @State private var chosenVersion: [String: String] = [:]
    /// Never searched here: it only backs the repo pages this view pushes.
    @State private var catalogueSearch = HFModelSearch(query: "", devices: [DevicePreset.thisDevice()],
                                                       compatibleOnly: true, pipelineFilter: .chat)
    @State private var offers: [Model] = []
    @State private var openedRepoID: String?
    @State private var detailsCard: ModelCardContent?
    @State private var showsImport = false
    /// Why a delete or a cancel did not happen.
    @State private var controlProblem: ControlProblem?

    private struct ControlProblem {
        let title: String
        let message: String
    }
    @AppStorage(ReplyLength.defaultsKey) private var length: ReplyLength = .short
    @AppStorage(MeasuredDecodeArchive.defaultsKey) private var measuredDecodes: Data?

    private struct InstalledCard: Identifiable {
        let family: ModelFamily<ModelChoice>
        let shown: ModelChoice
        let content: ModelCardContent
        var id: String { family.id }
    }

    var body: some View {
        let profile = HardwareProfile.current()
        let queryMatches = catalogueCards(profile: profile)
            .filter { ModelSearchFilter.matches(query: query, fields: $0.content.searchFields + [$0.content.fileID]) }
        let catalogue = queryMatches.filter { filter.matches($0.content.tags) }
        List {
            filterChips
            // The search found nothing; when only the chip empties the list, the section says so instead.
            if !query.isEmpty && queryMatches.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label { Text(verbatim: ModelBrowserText.noResultsTitle) } icon: { Image(systemName: "magnifyingglass") }
                    } description: {
                        Text(verbatim: ModelBrowserText.noResultsDetail(query: query))
                    }
                }
            }
            // Installed models live in the model sheet's «Descargados»; this page is for finding new ones (owner).
            if !queryMatches.isEmpty || query.isEmpty {
                catalogueSection(catalogue)
            }
            huggingFaceSection
        }
        .searchable(text: $query, prompt: Text(verbatim: ModelBrowserText.searchPrompt))
        .navigationTitle(ModelBrowserText.explore)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $openedRepoID) { repoID in
            HFRepoDetailView(repoID: repoID, search: catalogueSearch)
                .environment(\.hfRepoCaution, SafetyFiltersMark.repoCaution)
        }
        .sheet(item: $detailsCard) { card in
            ModelDetailSheet(content: card)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showsImport = true
                } label: {
                    Label(ModelImportText.addButton, systemImage: "plus")
                }
                // A copy mid-run would compete with the battery's weights for memory and disk.
                .disabled(chat.isRunningCapabilityTests)
                .accessibilityHint(Text(verbatim: ModelImportText.addHint))
                .accessibilityIdentifier("model.import")
            }
        }
        .sheet(isPresented: $showsImport) {
            ModelImportSheet(installedTitles: ImportedModels.installedTitles(in: chat.catalog),
                             installedFileNames: ImportedModels.installedFileNames(in: chat.catalog)) { _ in reload() }
        }
        .alert(controlProblem?.title ?? "",
               isPresented: Binding(get: { controlProblem != nil }, set: { if !$0 { controlProblem = nil } }),
               presenting: controlProblem) { _ in
            Button(ModelCardDeleteText.ok, role: .cancel) {}
        } message: { problem in
            Text(verbatim: problem.message)
        }
        .onAppear(perform: reload)
        .onChange(of: ModelDownloadCenter.shared.revision) { reload() }
    }

    private func reload() {
        chat.refreshCatalog()
        offers = LocalModelCatalog.catalogueOffers()
    }

    // MARK: Installed

    private func installedCards(profile: HardwareProfile) -> [InstalledCard] {
        let measured = MeasuredDecodeArchive.decode(measuredDecodes)
        let entries = Dictionary(Model.allModels.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let families = ModelFamilyGrouping.families(chat.catalog.onDevice + chat.catalog.ggufFiles, title: \.title) {
            $0.weights?.format ?? .gguf
        }
        return families.compactMap { family in
            let shown = family.member(chosen: chosenVersion[family.id], selectedID: chat.selectedChoiceID)
            let content = ModelCardContent.installed(
                shown, name: family.name, catalogueEntry: shown.catalogueID.flatMap { entries[$0] },
                measured: measured[shown.id], length: length, summary: summary(of: shown), profile: profile)
            return content.map { InstalledCard(family: family, shown: shown, content: $0) }
        }
    }

    private func searchFields(of card: InstalledCard) -> [String] {
        card.content.searchFields + card.family.members.flatMap { [$0.title, $0.weights?.versionText ?? ""] }
    }

    private func summary(of choice: ModelChoice) -> CapabilitySummary? {
        guard let modelKey = CapabilityResultStore.modelKey(for: choice),
              let primary = CapabilityReportArchive.primaryReport(of: modelKey, in: archive.reports) else { return nil }
        return CapabilitySummary(primary: primary, levels: archive.levels(of: modelKey))
    }

    private func installedSection(_ cards: [InstalledCard]) -> some View {
        Section {
            if cards.isEmpty {
                Text(verbatim: ModelPickerText.emptyOnDevice)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("model.browser.empty")
            }
            ForEach(cards) { card in
                installedCard(card)
            }
        } header: {
            Text(verbatim: ModelBrowserText.installedSection)
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if chat.isRunningCapabilityTests {
                    Text(verbatim: ModelPickerText.runningTestsFooter)
                }
                Text(verbatim: ModelBrowserText.installedFooter)
            }
        }
    }

    private func installedCard(_ card: InstalledCard) -> some View {
        let isCurrent = card.shown.id == chat.selectedChoiceID
        let action = ModelCardAction(
            title: isCurrent ? ModelBrowserText.inUse : ModelBrowserText.use,
            accessibilityLabel: isCurrent ? ModelBrowserText.inUse + ": " + card.content.name
                : ModelCardText.useLabel(name: card.content.name, weights: card.content.weights),
            identifier: "model.card.use." + card.shown.id,
            isCurrent: isCurrent,
            // The battery keeps its engine; switching mid-run would load a second set of weights.
            isDisabled: chat.isRunningCapabilityTests
        ) {
            chat.selectedChoiceID = card.shown.id
            onUse()
        }
        let delete = ModelCardDelete(isDisabled: chat.isRunningCapabilityTests, canDelete: { canDelete(card) },
                                     perform: { self.delete(card) })
        return ModelCard(content: card.content, action: action, delete: delete,
                         onDetails: { detailsCard = card.content }, versionMenu: { versionMenu(card) })
    }

    /// False after showing why the card's model cannot be deleted now.
    private func canDelete(_ card: InstalledCard) -> Bool {
        let refusal: String? = if chat.isRunningCapabilityTests {
            ModelCardDeleteText.runningTestsRefusal
        } else if card.shown.id == chat.selectedChoiceID {
            ModelCardDeleteText.selectedRefusal(name: card.content.name)
        } else {
            nil
        }
        if let refusal { controlProblem = ControlProblem(title: ModelCardDeleteText.refusalTitle, message: refusal) }
        return refusal == nil
    }

    private func delete(_ card: InstalledCard) {
        guard case .onDisk(let model) = card.shown.kind else { return }
        // The chat's choice may be loaded outside ModelManager's cache; canDelete already refuses it.
        let inUse = chat.selectedChoice.flatMap { choice -> URL? in
            guard case .onDisk(let selected) = choice.kind else { return nil }
            return selected.resolvedFileURL
        }
        do {
            let freed = try ModelDownloadCenter.shared.deleteInstalled(
                model, filesInUse: Set([inUse].compactMap { $0 }), extraFolders: [URL.documentsDirectory])
            chosenVersion[card.family.id] = nil
            reload()
            AccessibilityNotification.Announcement(ModelCardDeleteText.deleted(freedBytes: freed)).post()
        } catch {
            controlProblem = ControlProblem(title: ModelCardDeleteText.refusalTitle, message: error.localizedDescription)
        }
    }

    private func versionMenu(_ card: InstalledCard) -> some View {
        Menu {
            ForEach(card.family.members) { member in
                versionButton(member, family: card.family.id, isShown: member.id == card.shown.id)
            }
            if let repoID = card.content.repoID {
                Divider()
                Button(ModelBrowserText.otherVersion) { openedRepoID = repoID }
                    // A download mid-run would evict or swap weights under the battery.
                    .disabled(chat.isRunningCapabilityTests)
            }
        } label: {
            VersionLabel(text: card.content.weights.versionText)
        }
        .accessibilityLabel(Text(verbatim: ModelCardText.versionLabel(card.content.weights)))
        .accessibilityHint(Text(verbatim: ModelBrowserText.versionHint))
        .accessibilityIdentifier("model.card.version." + card.family.id)
    }

    private func versionButton(_ member: ModelChoice, family: String, isShown: Bool) -> some View {
        Button {
            chosenVersion[family] = member.id
        } label: {
            let text = member.weights.map(ModelCardText.versionMenuItem) ?? member.detail
            if isShown {
                Label(text, systemImage: "checkmark")
            } else {
                Text(verbatim: text)
            }
        }
    }

    // MARK: Catalogue

    private struct CatalogueCard: Identifiable {
        let content: ModelCardContent
        /// The model whose download the card shows: the entry, or a search record of the same repo started on its
        /// Hugging Face page.
        let downloadTarget: Model
        let status: ModelDownloadStatus
        var id: String { content.id }
    }

    private func catalogueCards(profile: HardwareProfile) -> [CatalogueCard] {
        let center = ModelDownloadCenter.shared
        let offeredRepos = Set(offers.map(\.repoID))
        // Read once per render: the records live in a shared file.
        let searchDownloads = DownloadRecords.standard.models
            .filter { offeredRepos.contains($0.repoID) }
            .map { (model: $0, status: center.status(of: $0)) }
            .filter { Self.showsControls($0.status) }
        return offers.map { entry in
            let own = center.status(of: entry)
            let record = Self.showsControls(own) ? nil : searchDownloads.first { $0.model.repoID == entry.repoID }
            return CatalogueCard(content: ModelCardContent.catalogue(entry, length: length, profile: profile),
                                 downloadTarget: record?.model ?? entry, status: record?.status ?? own)
        }
    }

    private static func showsControls(_ status: ModelDownloadStatus) -> Bool {
        cardState(status) != nil
    }

    private static func cardState(_ status: ModelDownloadStatus) -> CardDownloadState? {
        switch status {
        case .downloading: .downloading(fraction: status.fraction)
        case .paused: .paused(fraction: status.fraction)
        case .failed(let message, _): .failed(message: message, canResume: status.canResume)
        case .notDownloaded, .downloaded: nil
        }
    }

    private func downloadControls(_ card: CatalogueCard) -> ModelCardDownload? {
        guard let state = Self.cardState(card.status) else { return nil }
        let center = ModelDownloadCenter.shared
        let target = card.downloadTarget
        return ModelCardDownload(
            state: state, resumeBlocked: center.isBusy, controlsTransfer: center.runsDownload(of: target),
            onPause: { center.pause() },
            onResume: { center.resume(target) },
            onCancel: {
                do {
                    try center.cancel(target)
                } catch {
                    controlProblem = ControlProblem(title: ModelCardDownloadText.cancelRefusalTitle,
                                                    message: error.localizedDescription)
                }
            })
    }

    /// Narrows «Recomendados» by card tag; the Hugging Face search below is not filtered.
    private var filterChips: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ModelBrowserFilter.allCases, id: \.self) { chip in
                        Button {
                            filter = chip
                        } label: {
                            Label {
                                Text(verbatim: chip.title)
                            } icon: {
                                Image(systemName: Self.chipSymbol(chip))
                                    .accessibilityHidden(true)
                            }
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 2)
                            .foregroundStyle(filter == chip ? Color.white : Self.chipColor(chip))
                        }
                        .modifier(SelectableGlassButtonStyle(isSelected: filter == chip))
                        .controlSize(.small)
                        .tint(Self.chipColor(chip))
                        .accessibilityAddTraits(filter == chip ? .isSelected : [])
                        .accessibilityIdentifier("model.filter." + chip.rawValue)
                    }
                }
                .padding(.vertical, 6)
            }
            .contentMargins(.horizontal, 4, for: .scrollContent)
            .scrollClipDisabled()
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
    }

    /// The chips reuse the card tags' icons and colours, so a chip looks like the tag it filters by.
    private static func chipSymbol(_ chip: ModelBrowserFilter) -> String {
        chip.symbol ?? chip.tag.map(ModelTagLabel.symbol(for:)) ?? ModelBrowserText.exploreSymbol
    }

    private static func chipColor(_ chip: ModelBrowserFilter) -> Color {
        switch chip {
        case .all: .orange
        // The computing domains' colour, so «Sistemas» matches the tags on the cards it keeps.
        case .systems: ModelTagLabel.color(for: .domain(.code))
        case .light, .agents: chip.tag.map(ModelTagLabel.color(for:)) ?? .orange
        }
    }

    private func catalogueSection(_ cards: [CatalogueCard]) -> some View {
        Section {
            if cards.isEmpty {
                Text(verbatim: filter == .all ? ModelBrowserText.noRecommendations : filter.emptyText)
                    .foregroundStyle(.secondary)
            }
            ForEach(cards) { card in
                catalogueCard(card)
            }
        } header: {
            Text(verbatim: ModelBrowserText.recommendedSection)
        } footer: {
            Text(verbatim: ModelBrowserText.recommendedFooter)
        }
    }

    private func catalogueCard(_ entry: CatalogueCard) -> some View {
        let card = entry.content
        let open = { openedRepoID = card.repoID }
        let title = downloadControls(entry) == nil ? ModelBrowserText.seeAndDownload : ModelBrowserText.seeDownload
        let action = ModelCardAction(
            title: title,
            accessibilityLabel: title + ": " + card.name,
            identifier: "model.catalogue." + card.id.replacingOccurrences(of: "catalogue:", with: ""),
            isDisabled: chat.isRunningCapabilityTests,
            perform: open
        )
        return ModelCard(content: card, fitNote: card.fit?.cardNote, download: downloadControls(entry), action: action,
                         onDetails: { detailsCard = card }, versionMenu: { catalogueVersion(card, open: open) })
    }

    private func catalogueVersion(_ card: ModelCardContent, open: @escaping () -> Void) -> some View {
        Button(action: open) {
            VersionLabel(text: card.weights.versionText)
        }
        .buttonStyle(.plain)
        .disabled(chat.isRunningCapabilityTests)
        .accessibilityLabel(Text(verbatim: ModelCardText.versionLabel(card.weights)))
        .accessibilityHint(Text(verbatim: ModelBrowserText.catalogueVersionHint))
    }

    // MARK: Hugging Face

    private var huggingFaceSection: some View {
        Section {
            NavigationLink {
                ChatModelFinder(initialQuery: query)
                    .environment(\.hfRepoCaution, SafetyFiltersMark.repoCaution)
            } label: {
                Label(ModelBrowserText.searchHuggingFace(query: query), systemImage: "magnifyingglass")
            }
            // A download, delete or "Try it" mid-run would evict, load or swap weights under the battery.
            .disabled(chat.isRunningCapabilityTests)
            .accessibilityIdentifier("model.huggingFace")
        } header: {
            Text(verbatim: ModelBrowserText.huggingFaceSection)
        } footer: {
            Text(verbatim: ModelBrowserText.huggingFaceFooter)
        }
    }
}
