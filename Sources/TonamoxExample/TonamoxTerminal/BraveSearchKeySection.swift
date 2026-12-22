import SwiftUI
import TerminalBridgeKit

/// «Búsqueda web» in «Proveedores»: add, see masked and delete the Brave Search API key.
struct BraveSearchKeySection: View {
    var onChange: () -> Void = {}

    @State private var typedKey = ""
    @State private var maskedKey: String?
    @State private var message: String?
    @State private var confirmingDelete = false

    var body: some View {
        Section {
            if let maskedKey {
                LabeledContent(BraveSearchKeyText.storedKeyRow, value: maskedKey)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: BraveSearchKeyText.storedKeySpokenLabel))
                    .accessibilityIdentifier("providers.webSearch.stored")
            }
            SecureField(BraveSearchKeyText.keyField, text: $typedKey,
                        prompt: Text(verbatim: maskedKey == nil
                                     ? BraveSearchKeyText.keyField : BraveSearchKeyText.replaceKeyPrompt))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("providers.webSearch.key")
            Button(BraveSearchKeyText.save, action: save)
                .disabled(APIKeyInput.normalized(typedKey) == nil)
                .accessibilityIdentifier("providers.webSearch.save")
            Link(destination: BraveSearchKeyText.consoleURL) {
                Label(BraveSearchKeyText.getKey, systemImage: BraveSearchKeyText.getKeySymbol)
            }
            .accessibilityHint(Text(verbatim: BraveSearchKeyText.getKeyHint))
            .accessibilityIdentifier("providers.webSearch.getKey")
            if maskedKey != nil {
                Button(BraveSearchKeyText.deleteKey, role: .destructive) { confirmingDelete = true }
                    .accessibilityIdentifier("providers.webSearch.delete")
            }
            if let message {
                Text(verbatim: message)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("providers.webSearch.message")
            }
        } header: {
            Text(verbatim: BraveSearchKeyText.sectionTitle)
        } footer: {
            Text(verbatim: BraveSearchKeyText.footer)
                .accessibilityIdentifier("providers.webSearch.note")
        }
        .confirmationDialog(BraveSearchKeyText.deleteConfirmation, isPresented: $confirmingDelete,
                            titleVisibility: .visible) {
            Button(BraveSearchKeyText.deleteKey, role: .destructive, action: delete)
        }
        .onAppear(perform: reload)
    }

    private func reload() {
        maskedKey = BraveSearchKey.storedKey().map(BraveSearchKeyText.masked)
    }

    private func save() {
        guard let key = APIKeyInput.normalized(typedKey) else {
            message = BraveSearchKeyText.enterKey
            return
        }
        do {
            try BraveSearchKey.save(key)
        } catch {
            message = BraveSearchKeyText.saveFailed
            return
        }
        typedKey = ""
        message = BraveSearchKeyText.saved
        reload()
        onChange()
    }

    private func delete() {
        BraveSearchKey.delete()
        typedKey = ""
        message = BraveSearchKeyText.deleted
        reload()
        onChange()
    }
}
