import SwiftUI
import TerminalBridgeKit
import TonamoxCore

/// «Proveedores»: one collapsible card per provider, in a fixed order, each with its key field, a link to the
/// provider's console and its state; «+» adds the one «Otro compatible con OpenAI» entry. Each card with a key
/// becomes a row of the model sheet's «Remoto» tab.
struct ProvidersForm: View {
    let onChange: () -> Void

    @State private var expandedID: String?
    /// Typed per card and cleared once saved, so a key never follows the user to another card.
    @State private var typedKeys: [String: String] = [:]
    @State private var messages: [String: String] = [:]
    @State private var address: String
    @State private var modelID: String
    @State private var customRequested: Bool
    @State private var cards: [ProviderCardSummary] = []
    @State private var customStored = false
    @State private var customKeyStored = false
    @State private var pendingRemoval: ProviderFormChoice?
    @AppStorage(ClaudeJudgeModel.defaultsKey) private var judgeModel: ClaudeJudgeModel = .standard
    @Environment(\.dynamicTypeSize) private var typeSize

    private static var judgeModelFooter: String {
        String(localized: "Lo usa «Evaluar con Claude» en las pruebas de capacidades y en Modo Test, con esta misma clave. Opus 5.5 es el más fiable y el más caro; Haiku 5.5, el más barato.")
    }

    /// `initial` opens that card; nil opens the list with every card collapsed.
    init(initial: ProviderFormChoice? = nil, onChange: @escaping () -> Void) {
        self.onChange = onChange
        _expandedID = State(initialValue: initial?.id)
        _customRequested = State(initialValue: initial == .other)
        let entry = CustomProvider.stored(in: .standard)
        _address = State(initialValue: entry?.address ?? "")
        _modelID = State(initialValue: entry?.modelID ?? "")
    }

    var body: some View {
        Form {
            ForEach(cards) { card in
                Section {
                    DisclosureGroup(isExpanded: expansion(of: card)) {
                        cardContent(card)
                    } label: {
                        // On the header only: on the group it would replace every field's identifier.
                        cardHeader(card)
                            .accessibilityIdentifier("providers.card." + card.identifierSuffix)
                    }
                }
            }
            BraveSearchKeySection(onChange: onChange)
            Section {
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: ProvidersFormText.keyFooter)
                    Text(verbatim: ProvidersFormText.copilotNote)
                }
            }
        }
        .navigationTitle(ProvidersFormText.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: addCustom) {
                    Label(ProvidersFormText.addCustom, systemImage: ProvidersFormText.addCustomSymbol)
                }
                .disabled(hasCustomCard)
                .accessibilityHint(Text(verbatim: hasCustomCard ? ProvidersFormText.addCustomUnavailableHint : ""))
                .accessibilityIdentifier("providers.add")
            }
        }
        .confirmationDialog(
            removalQuestion,
            isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }),
            titleVisibility: .visible,
            presenting: pendingRemoval
        ) { choice in
            Button(removalAction(choice), role: .destructive) { remove(choice) }
        }
        .onAppear(perform: reload)
    }

    // MARK: Card parts

    private func expansion(of card: ProviderCardSummary) -> Binding<Bool> {
        Binding(
            get: { expandedID == card.id },
            set: { expandedID = $0 ? card.id : (expandedID == card.id ? nil : expandedID) }
        )
    }

    /// Logo or symbol, name and the state as text plus symbol, never colour alone; one VoiceOver element.
    private func cardHeader(_ card: ProviderCardSummary) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        return layout {
            HStack(spacing: 12) {
                ProviderIconView(iconName: card.iconName, fallbackSymbol: card.symbol)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: card.title)
                        .foregroundStyle(Color.primary)
                    Text(verbatim: card.detail)
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            // An HStack, not a Label: a list row would push a Label's icon into its own column.
            HStack(spacing: 4) {
                Image(systemName: card.state.symbol)
                    .foregroundStyle([.connected, .configured].contains(card.state) ? Color.green : Color.secondary)
                Text(verbatim: card.state.title)
                    .foregroundStyle(Color.secondary)
            }
            .font(.caption.weight(.medium))
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: card.state.spokenLabel(name: card.title)))
        .accessibilityValue(Text(verbatim: card.detail))
    }

    @ViewBuilder
    private func cardContent(_ card: ProviderCardSummary) -> some View {
        switch card.choice {
        case .preset(let id): presetContent(ProviderPreset.preset(id), card: card)
        case .other: customContent(card)
        }
    }

    @ViewBuilder
    private func presetContent(_ preset: ProviderPreset, card: ProviderCardSummary) -> some View {
        let hasKey = card.state == .connected
        let suffix = card.identifierSuffix
        SecureField(ProvidersFormText.keyField(preset), text: typedKey(for: card),
                    prompt: Text(verbatim: hasKey ? Self.replaceKeyPrompt : ProvidersFormText.keyField(preset)))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .accessibilityIdentifier("providers.key." + suffix)
        Button(ProvidersFormText.save) { savePreset(preset, card: card) }
            .disabled(APIKeyInput.normalized(typedKeys[card.id] ?? "") == nil)
            .accessibilityIdentifier("providers.save." + suffix)
        Link(destination: preset.keyConsoleURL) {
            Label(ProvidersFormText.getKey, systemImage: ProvidersFormText.getKeySymbol)
        }
        .accessibilityHint(Text(verbatim: ProvidersFormText.getKeyHint(preset)))
        .accessibilityIdentifier("providers.getKey." + suffix)
        NavigationLink {
            CloudModelForm(preset: preset, onChange: changed)
        } label: {
            LabeledContent(ProvidersFormText.modelRow,
                           value: RemoteTargets.modelID(for: preset) ?? ModelPickerText.noModelChosenDetail)
        }
        .accessibilityIdentifier("providers.model." + suffix)
        if hasKey, ProviderAccountStore.accountPresets.contains(preset.id) {
            ProviderAccountRows(preset: preset)
        }
        if preset.id == .anthropic {
            ClaudeJudgeModelPicker(model: $judgeModel)
            caption(Self.judgeModelFooter)
        }
        if hasKey {
            Button(ProvidersFormText.deleteKey, role: .destructive) { pendingRemoval = card.choice }
                .accessibilityIdentifier("providers.deleteKey." + suffix)
        }
        messageRow(card)
        caption(ProvidersFormText.presetFooter(preset))
            .accessibilityIdentifier("providers.note." + suffix)
    }

    @ViewBuilder
    private func customContent(_ card: ProviderCardSummary) -> some View {
        TextField("Dirección", text: $address, prompt: Text(verbatim: "http://192.168.1.20:8080/v1"))
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .accessibilityIdentifier("server.url")
        TextField("Modelo", text: $modelID, prompt: Text("Modelo (por ejemplo qwen3-8b)"))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .accessibilityIdentifier("server.model")
        SecureField(Self.optionalKeyLabel, text: typedKey(for: card),
                    prompt: Text(verbatim: hasCustomKey ? Self.replaceKeyPrompt : Self.optionalKeyLabel))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .accessibilityIdentifier("providers.key." + card.identifierSuffix)
        Button(ProvidersFormText.save) { saveCustom(card) }
            .accessibilityIdentifier("providers.save." + card.identifierSuffix)
        if customStored {
            Button(ProvidersFormText.removeProvider, role: .destructive) { pendingRemoval = .other }
                .accessibilityIdentifier("providers.remove." + card.identifierSuffix)
        }
        messageRow(card)
        caption(AppLanguage.current.sentences([
            ProvidersFormText.otherFooter, ProvidersFormText.otherNote, ProvidersFormText.otherCostNote
        ]))
            .accessibilityIdentifier("providers.note." + card.identifierSuffix)
    }

    @ViewBuilder
    private func messageRow(_ card: ProviderCardSummary) -> some View {
        if let message = messages[card.id] {
            Text(verbatim: message)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("providers.message." + card.identifierSuffix)
        }
    }

    private func caption(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.caption)
            .foregroundStyle(Color.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func typedKey(for card: ProviderCardSummary) -> Binding<String> {
        Binding(get: { typedKeys[card.id] ?? "" }, set: { typedKeys[card.id] = $0 })
    }

    private static var replaceKeyPrompt: String { BraveSearchKeyText.replaceKeyPrompt }
    private static var optionalKeyLabel: String { String(localized: "Clave API (opcional)") }

    private var hasCustomCard: Bool { cards.contains { $0.choice == .other } }
    private var hasCustomKey: Bool { customKeyStored }

    private var removalQuestion: String {
        switch pendingRemoval {
        case .preset(let id): ProvidersFormText.deleteKeyConfirmation(ProviderPreset.preset(id).displayName)
        case .other: ProvidersFormText.removeConfirmation(ProvidersFormText.otherTitle)
        case nil: ""
        }
    }

    private func removalAction(_ choice: ProviderFormChoice) -> String {
        choice == .other ? ProvidersFormText.removeProvider : ProvidersFormText.deleteKey
    }

    // MARK: Actions

    private func reload() {
        let keyed = RemoteTargets.keyedPresets()
        var modelIDs: [ProviderPresetID: String] = [:]
        for preset in ProviderPreset.all {
            modelIDs[preset.id] = RemoteTargets.modelID(for: preset)
        }
        let custom = RemoteTargets.customStatus(isRequested: customRequested)
        customStored = custom.exists
        customKeyStored = custom.hasKey
        cards = ProviderCardList.cards(keyed: keyed, modelIDs: modelIDs, custom: custom)
    }

    private func changed() {
        reload()
        onChange()
    }

    private func addCustom() {
        customRequested = true
        expandedID = ProviderFormChoice.other.id
        reload()
    }

    private func savePreset(_ preset: ProviderPreset, card: ProviderCardSummary) {
        guard let typed = APIKeyInput.normalized(typedKeys[card.id] ?? "") else {
            messages[card.id] = ProvidersFormText.enterKey
            return
        }
        do {
            try KeychainStore.save(typed, for: preset.keychainAccount)
        } catch {
            messages[card.id] = ProvidersFormText.keySaveFailed
            return
        }
        typedKeys[card.id] = nil
        messages[card.id] = ProvidersFormText.savedMessage(preset)
        changed()
    }

    private func saveCustom(_ card: ProviderCardSummary) {
        let defaults = UserDefaults.standard
        let result = CustomProviderSave.plan(
            address: address, model: modelID, typedKey: typedKeys[card.id] ?? "",
            hasStoredKey: hasCustomKey, storedKeyOrigin: CustomProvider.stored(in: defaults)?.keyOrigin)
        switch result {
        case .failure(let refusal):
            messages[card.id] = refusal.message
        case .success(let plan):
            switch plan.keyChange {
            case .keep:
                break
            case .store(let typed):
                do {
                    try KeychainStore.save(typed, for: CustomProvider.keychainAccount)
                } catch {
                    messages[card.id] = ProvidersFormText.keySaveFailed
                    return
                }
            case .delete:
                KeychainStore.delete(for: CustomProvider.keychainAccount)
            }
            plan.entry.store(in: defaults)
            typedKeys[card.id] = nil
            address = plan.entry.address
            modelID = plan.entry.modelID
            messages[card.id] = plan.message
            changed()
        }
    }

    private func remove(_ choice: ProviderFormChoice) {
        switch choice {
        case .preset(let id):
            KeychainStore.delete(for: ProviderPreset.preset(id).keychainAccount)
            messages[choice.id] = ProvidersFormText.keyDeletedMessage(ProviderPreset.preset(id).displayName)
        case .other:
            CustomProvider.clear(in: .standard)
            KeychainStore.delete(for: CustomProvider.keychainAccount)
            address = ""
            modelID = ""
            customRequested = false
            if expandedID == choice.id { expandedID = nil }
        }
        typedKeys[choice.id] = nil
        changed()
    }
}

/// Terminal's replacement for the shared settings' key rows: one link to «Proveedores».
struct ProvidersLinkSection: View {
    let onChange: () -> Void
    @State private var savedCount = 0

    var body: some View {
        Section {
            NavigationLink {
                ProvidersForm(onChange: onChange)
                    .onDisappear { savedCount = Self.count() }
            } label: {
                LabeledContent(ProvidersFormText.title, value: ProvidersFormText.savedCount(savedCount))
            }
            .accessibilityIdentifier("settings.providers")
        } header: {
            Text("Claves API")
        } footer: {
            Text(verbatim: ProvidersFormText.linkFooter)
        }
        .onAppear { savedCount = Self.count() }
    }

    /// Presets with a key, plus the «Otro» entry once anything of it is stored.
    private static func count() -> Int {
        RemoteTargets.keyedPresets().count + (RemoteTargets.customStatus().exists ? 1 : 0)
    }
}
