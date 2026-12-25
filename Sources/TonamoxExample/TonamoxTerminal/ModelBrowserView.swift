import SwiftUI
import TerminalBridgeKit
import TonamoxCore
import TonamoxUI

/// «Explorar modelos», pushed inside the model sheet: catalogue models that fit this iPhone and the Hugging Face
/// search. Opening it reads no network; a download starts only on the model's
/// Hugging Face page.
struct ModelBrowserView: View {
    @ObservedObject var chat: TerminalChatViewModel
    @ObservedObject var archive: CapabilityResultStore
    /// The sheet's dismiss: this view's own would only pop it.
    let onUse: () -> Void
    @State private var query = ""
    @State private var filter: ModelBrowserFilter = .all
    /// Never searched here: it only backs the repo pages this view pushes.
    @State private var catalogueSearch = HFModelSearch(query: "", devices: [DevicePreset.thisDevice()],
                                                       compatibleOnly: true, pipelineFilter: .chat)
    @State private var offers: [Model] = []
    /// The version chosen on each card, by ``SuggestionGroup/id``.
    @State private var versionPicks: [String: VersionPick] = [:]
    @State private var openedRepoID: String?
    @State private var detailsCard: ModelCardContent?
    @State private var showsImport = false
    /// Why a cancel did not happen.
    @State private var controlProblem: ControlProblem?

    private struct ControlProblem {
        let title: String
        let message: String
    }
    @AppStorage(ReplyLength.defaultsKey) private var length: ReplyLength = .short
    @AppStorage(TerminalDownloads.cellularKey) private var downloadsUseCellular = false
    @AppStorage(ModelBrowserText.includeTightKey) private var includeTight = false
    @AppStorage(ModelBrowserText.includeUncensoredKey) private var includeUncensored = false

    var body: some View {
        let profile = HardwareProfile.current()
        let groups = catalogueGroups(profile: profile)
        let queryMatches = groups.filter { $0.versions.contains(where: matchesQuery) }
        let catalogue = queryMatches.filter { $0.versions.contains(where: isMatch) }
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
            // Installed models live in the model sheet's «Descargados»; this page is for finding new ones.
            if !queryMatches.isEmpty || query.isEmpty {
                catalogueSection(catalogue)
            }
            huggingFaceSection
            downloadSettingsSection
        }
        .searchable(text: $query, prompt: Text(verbatim: ModelBrowserText.searchPrompt))
        .navigationTitle(ModelBrowserText.explore)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $openedRepoID) { repoID in
            HFRepoDetailView(repoID: repoID, search: catalogueSearch)
                .environment(\.hfRepoCaution, SafetyFiltersMark.repoCaution)
                .environment(\.hfSuggestsUncensored, includeUncensored)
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
        .onChange(of: groups.map(\.suggestion.runningID), initial: true) { followDownloads(in: groups) }
        .onChange(of: query) { dropUnmatchedPicks(in: groups) }
        .onChange(of: filter) { dropUnmatchedPicks(in: groups) }
        .onChange(of: includeTight) { reload() }
        .onChange(of: includeUncensored) { reload() }
        .onChange(of: downloadsUseCellular) { _, allowed in
            ModelDownloadCenter.shared.allowsCellularDownloads = allowed
        }
    }

    private var downloadSettingsSection: some View {
        Section {
            Toggle(DownloadSettingsText.cellular, isOn: $downloadsUseCellular)
                .accessibilityIdentifier("model.downloadsUseCellular")
        } header: {
            Text(verbatim: DownloadSettingsText.section)
        } footer: {
            Text(verbatim: DownloadSettingsText.cellularFooter)
        }
    }

    private func reload() {
        chat.refreshCatalog()
        let center = ModelDownloadCenter.shared
        // A download started on the repo's Hugging Face page is a search record of the same repo.
        let liveRepos = Set(DownloadRecords.standard.models
            .filter { center.status(of: $0).canCancel }
            .map(\.repoID))
        offers = LocalModelCatalog.catalogueOffers(includeTight: includeTight,
                                                   includeUncensored: includeUncensored) { entry in
            liveRepos.contains(entry.repoID) || center.status(of: entry).canCancel
        }
    }

    // MARK: Catalogue

    /// One version of a model, as its card shows it.
    private struct CatalogueCard: Identifiable {
        let entry: Model
        let content: ModelCardContent
        /// The model whose download the card shows: the entry, or a search record of the same repo started on its
        /// Hugging Face page.
        let downloadTarget: Model
        let status: ModelDownloadStatus
        var id: String { content.id }
    }

    /// One card of the list: a model and the versions of it on offer.
    private struct CatalogueGroup: Identifiable {
        let suggestion: SuggestionGroup
        /// In the order of ``SuggestionGroup/versions``.
        let versions: [CatalogueCard]
        var id: String { suggestion.id }
    }

    private struct ShownDownload {
        let target: Model
        let status: ModelDownloadStatus
    }

    private func matchesQuery(_ card: CatalogueCard) -> Bool {
        ModelSearchFilter.matches(query: query, fields: card.content.searchFields + [card.content.fileID])
    }

    private func matchesFilter(_ card: CatalogueCard) -> Bool {
        filter.matches(card.content.tags)
    }

    private func isMatch(_ card: CatalogueCard) -> Bool {
        matchesQuery(card) && matchesFilter(card)
    }

    private func matchingIDs(in group: CatalogueGroup) -> Set<String> {
        Set(group.versions.filter(isMatch).map(\.entry.id))
    }

    /// Keeps each card on the version whose download ran last, once it pauses or fails.
    private func followDownloads(in groups: [CatalogueGroup]) {
        for group in groups {
            versionPicks[group.id] = group.suggestion.pickFollowingDownload(versionPicks[group.id])
        }
    }

    /// A new search or chip shows the version it finds; one picked afterwards stays.
    private func dropUnmatchedPicks(in groups: [CatalogueGroup]) {
        for group in groups {
            let matching = matchingIDs(in: group)
            versionPicks[group.id] = group.suggestion.pick(versionPicks[group.id]) { matching.contains($0.id) }
        }
        followDownloads(in: groups)
    }

    private func catalogueGroups(profile: HardwareProfile) -> [CatalogueGroup] {
        let center = ModelDownloadCenter.shared
        let offeredRepos = Set(offers.map(\.repoID))
        // Read once per render: the records live in a shared file.
        let searchDownloads = DownloadRecords.standard.models
            .filter { offeredRepos.contains($0.repoID) }
            .map { (model: $0, status: center.status(of: $0)) }
            .filter { Self.showsControls($0.status) }
        let shownDownload = { (entry: Model) -> ShownDownload in
            let own = center.status(of: entry)
            let record = Self.showsControls(own) ? nil : searchDownloads.first { $0.model.repoID == entry.repoID }
            return ShownDownload(target: record?.model ?? entry, status: record?.status ?? own)
        }
        let groups = offers.groupedByBase(leading: { Self.showsControls(shownDownload($0).status) },
                                          running: { Self.cardState(shownDownload($0).status)?.isTransferring == true })
        return groups.map { group in
            let cards = group.versions.map { entry in
                let download = shownDownload(entry)
                let content = ModelCardContent.catalogue(entry, in: group, length: length, profile: profile)
                return CatalogueCard(entry: entry, content: content, downloadTarget: download.target,
                                     status: download.status)
            }
            return CatalogueGroup(suggestion: group, versions: cards)
        }
    }

    /// The version the card shows: the search and the chip choose it unless a download or a later pick does.
    private func shownVersion(of group: CatalogueGroup) -> CatalogueCard? {
        let matching = matchingIDs(in: group)
        let shown = group.suggestion.shownVersion(picked: versionPicks[group.id]) { matching.contains($0.id) }
        return group.versions.first { $0.entry == shown }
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
            isSplit: target.ggufPartFilenames.count > 1,
            onPause: { center.pause() },
            onResume: { center.resume(target) },
            onCancel: {
                do {
                    try center.cancel(target)
                    // A kept card the fit rules hide must go once nothing is left to cancel.
                    reload()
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
        chip.symbol ?? chip.tag.map { ModelTagLabel.symbol(for: $0) } ?? ModelBrowserText.exploreSymbol
    }

    private static func chipColor(_ chip: ModelBrowserFilter) -> Color {
        switch chip {
        case .all: .orange
        // The computing domains' colour, so «Sistemas» matches the tags on the cards it keeps.
        case .systems: ModelTagLabel.color(for: .domain(.code))
        case .light, .agents: chip.tag.map { ModelTagLabel.color(for: $0) } ?? .orange
        }
    }

    private func catalogueSection(_ groups: [CatalogueGroup]) -> some View {
        Section {
            if groups.isEmpty {
                Text(verbatim: filter == .all ? ModelBrowserText.noRecommendations(includesTight: includeTight)
                     : filter.emptyText)
                    .foregroundStyle(.secondary)
            }
            ForEach(groups) { group in
                if let shown = shownVersion(of: group) {
                    catalogueCard(shown, in: group)
                }
            }
            Toggle(ModelBrowserText.includeTightToggle, isOn: $includeTight)
                .accessibilityIdentifier("model.includeTight")
            Toggle(ModelBrowserText.includeUncensoredToggle, isOn: $includeUncensored)
                .accessibilityIdentifier("model.includeUncensored")
        } header: {
            Text(verbatim: ModelBrowserText.recommendedSection)
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: ModelBrowserText.recommendedFooter)
                Text(verbatim: ModelBrowserText.uncensoredFooter)
            }
        }
    }

    private func catalogueCard(_ shown: CatalogueCard, in group: CatalogueGroup) -> some View {
        let card = shown.content
        let open = { openedRepoID = card.repoID }
        let title = downloadControls(shown) == nil ? ModelBrowserText.seeAndDownload : ModelBrowserText.seeDownload
        let action = ModelCardAction(
            title: title,
            accessibilityLabel: AppLanguage.current.labelled(title, card.name),
            identifier: "model.catalogue." + card.id.replacingOccurrences(of: "catalogue:", with: ""),
            isDisabled: chat.isRunningCapabilityTests,
            perform: open
        )
        return ModelCard(content: card, fitNote: card.fit?.title, download: downloadControls(shown), action: action,
                         onDetails: { detailsCard = card }, versionMenu: {
                             if group.versions.count > 1 {
                                 versionMenu(of: group, shown: shown)
                             } else {
                                 catalogueVersion(card, open: open)
                             }
                         })
    }

    private func versionMenu(of group: CatalogueGroup, shown: CatalogueCard) -> some View {
        let label = ModelCardText.versionMenuLabel(name: shown.content.name)
        return Menu {
            Picker(selection: pickedVersion(of: group, shown: shown)) {
                ForEach(group.versions) { version in
                    Text(verbatim: Self.menuItem(version)).tag(version.entry.id)
                }
            } label: {
                Text(verbatim: label)
            }
            .pickerStyle(.inline)
        } label: {
            VersionLabel(text: shown.content.weights.versionText)
        }
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityValue(Text(verbatim: Self.menuItem(shown)))
        .accessibilityHint(Text(verbatim: ModelBrowserText.versionMenuHint))
        .accessibilityIdentifier("model.card.version." + group.id)
    }

    private static func menuItem(_ version: CatalogueCard) -> String {
        ModelCardText.versionMenuItem(version.content.weights, fit: version.content.fit,
                                      download: cardState(version.status))
    }

    private func pickedVersion(of group: CatalogueGroup, shown: CatalogueCard) -> Binding<String> {
        Binding(get: { shown.entry.id }, set: { id in
            guard let version = group.versions.first(where: { $0.entry.id == id }) else { return }
            versionPicks[group.id] = group.suggestion.pick(version.entry)
        })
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
                    .environment(\.hfSuggestsUncensored, includeUncensored)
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
