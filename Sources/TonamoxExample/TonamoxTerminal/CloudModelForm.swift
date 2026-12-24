import SwiftUI
import TerminalBridgeKit
import TonamoxCore

/// Which model id a cloud preset's key is used with. The id is sent as typed; the provider rejects one it does not know.
struct CloudModelForm: View {
    let preset: ProviderPreset
    let onChange: () -> Void
    @AppStorage private var model: String
    @State private var saved: CustomModelList
    @State private var showsFullList = false
    @State private var listLoad: Task<Void, Never>?
    private var lists: ProviderModelListStore { .shared }

    init(preset: ProviderPreset, onChange: @escaping () -> Void) {
        self.preset = preset
        self.onChange = onChange
        _model = AppStorage(wrappedValue: "", preset.modelDefaultsKey)
        _saved = State(initialValue: CustomModelList.decoded(
            UserDefaults.standard.data(forKey: CustomModelList.defaultsKey(for: preset))))
    }

    static var footer: String {
        String(localized: "El identificador se envía tal cual. Si el proveedor no lo conoce, el mensaje falla y lo verás en el chat.")
    }

    var body: some View {
        Form {
            let fallback = RemoteTargets.defaultModel(for: preset)
            let typed = model.trimmingCharacters(in: .whitespacesAndNewlines)
            let options = (fallback.map { [$0] } ?? []) + preset.suggestions.filter { $0 != fallback }
            let isCustom = !typed.isEmpty && !options.contains(typed) && !saved.ids.contains(typed)
            if !options.isEmpty {
                Section {
                    ForEach(options, id: \.self) { option in
                        optionRow(option, isDefault: option == fallback,
                                  isSelected: typed.isEmpty ? option == fallback : option == typed) {
                            model = option == fallback ? "" : option
                        }
                    }
                } header: {
                    Text(verbatim: preset.displayName)
                }
            }
            if !saved.ids.isEmpty {
                savedSection(typed: typed)
            }
            if let endpoint = preset.modelCatalog {
                fullListSection(endpoint)
            }
            Section {
                TextField("Identificador del modelo", text: $model)
                    .font(.body.monospaced())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Identificador del modelo")
                    .accessibilityIdentifier("cloudModel." + preset.id.rawValue)
                    .accessibilityAddTraits(isCustom ? .isSelected : [])
                Button(CustomModelList.saveTitle) { save(typed, builtIn: options) }
                    .disabled(!isCustom || !CustomModelList.isSavable(typed))
                    .accessibilityIdentifier("cloudModel.save." + preset.id.rawValue)
            } header: {
                Text(options.isEmpty ? "Identificador" : "Otro identificador")
            } footer: {
                Text(verbatim: AppLanguage.current.sentences([Self.footer, ProvidersFormText.costNote(preset)]))
            }
        }
        .navigationTitle(Text("Modelo de \(ModelChipText.shortName(preset.displayName))"))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: model) { onChange() }
        .onDisappear {
            listLoad?.cancel()
            listLoad = nil
        }
        .navigationDestination(isPresented: $showsFullList) {
            if case .loaded(let entries) = lists.phase(preset.id) {
                ProviderModelListView(preset: preset, entries: entries, model: $model,
                                      fallback: RemoteTargets.defaultModel(for: preset))
            }
        }
    }

    /// Ids the owner saved; swipe to delete. Deleting the one in use goes back to the default.
    private func savedSection(typed: String) -> some View {
        Section {
            ForEach(saved.ids, id: \.self) { id in
                optionRow(id, isDefault: false, isSelected: typed == id) { model = id }
            }
            .onDelete { offsets in
                offsets.map { saved.ids[$0] }.forEach(delete)
            }
        } header: {
            Text(verbatim: CustomModelList.savedHeader)
        }
        .accessibilityIdentifier("cloudModel.saved." + preset.id.rawValue)
    }

    private func save(_ id: String, builtIn: [String]) {
        saved = saved.adding(id, builtIn: builtIn)
        persist()
    }

    private func delete(_ id: String) {
        saved = saved.removing(id)
        model = CustomModelList.selection(afterDeleting: id, selected: model)
        persist()
    }

    private func persist() {
        UserDefaults.standard.set(saved.encoded(), forKey: CustomModelList.defaultsKey(for: preset))
    }

    /// Fetched only on this tap; a failure leaves the suggestions above and says why. Leaving the form cancels it.
    @ViewBuilder
    private func fullListSection(_ endpoint: ProviderModelListEndpoint) -> some View {
        let phase = lists.phase(preset.id)
        Section {
            Button {
                listLoad?.cancel()
                listLoad = Task {
                    let loaded = await lists.load(preset)
                    if loaded, !Task.isCancelled { showsFullList = true }
                }
            } label: {
                HStack {
                    Label(ProviderModelListText.showAll(preset), systemImage: "list.bullet")
                    Spacer()
                    if phase == .loading {
                        ProgressView()
                            .accessibilityLabel(ProviderModelListText.loading)
                    }
                }
            }
            .disabled(phase == .loading)
            .accessibilityIdentifier("cloudModel.fullList." + preset.id.rawValue)
            if case .failed(let message) = phase {
                Text(verbatim: message)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        } footer: {
            Text(verbatim: ProviderModelListText.footer(endpoint))
        }
    }

    /// The default first, then the suggestions, each with a checkmark when in use.
    private func optionRow(
        _ option: String, isDefault: Bool, isSelected: Bool, select: @escaping () -> Void
    ) -> some View {
        Button(action: select) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: option)
                        .font(.body.monospaced())
                        .foregroundStyle(Color.primary)
                    if isDefault {
                        Text("Por defecto")
                            .font(.caption)
                            .foregroundStyle(Color.secondary)
                    }
                }
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
