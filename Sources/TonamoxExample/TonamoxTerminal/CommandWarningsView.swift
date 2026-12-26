import SwiftUI
import TerminalBridgeKit

/// The way in to «Avisos de comandos» from «Configuración», with how many kinds do not ask.
struct CommandWarningsRow: View {
    @AppStorage(WarningPreferences.defaultsKey) private var silenced = WarningPreferences.nothingSilenced

    var body: some View {
        NavigationLink {
            CommandWarningsView()
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: CommandWarningText.pageTitle)
                Text(verbatim: CommandWarningText.summary(silenced))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("chat.commandWarnings")
    }
}

/// «Avisos de comandos»: which warnings ask before a line is sent, typed or copied.
struct CommandWarningsView: View {
    @AppStorage(WarningPreferences.defaultsKey) private var silenced = WarningPreferences.nothingSilenced
    @State private var confirmsSilencingAll = false

    var body: some View {
        List {
            everyKindSection
            ForEach(WarningGroup.allCases, id: \.self) { group in
                Section(group.title) {
                    ForEach(group.kinds, id: \.self, content: toggle)
                }
            }
        }
        .navigationTitle(CommandWarningText.pageTitle)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var everyKindSection: some View {
        Section {
            Button(CommandWarningText.askAboutAll) { silenced.askAboutEveryKind() }
                .disabled(silenced.silencedKinds.isEmpty)
                .accessibilityIdentifier("commandWarnings.askAll")
            Button(CommandWarningText.askAboutNone, role: .destructive) { confirmsSilencingAll = true }
                .disabled(silenced.silencesEveryKind)
                .accessibilityIdentifier("commandWarnings.askNone")
                .confirmationDialog(CommandWarningText.askAboutNoneTitle, isPresented: $confirmsSilencingAll,
                                    titleVisibility: .visible) {
                    Button(CommandWarningText.askAboutNone, role: .destructive) { silenced.silenceEveryKind() }
                    Button("Cancelar", role: .cancel) {}
                } message: {
                    Text(verbatim: CommandWarningText.askAboutNoneMessage)
                }
        } footer: {
            Text(verbatim: CommandWarningText.footer)
        }
    }

    private func toggle(_ kind: RiskyRule) -> some View {
        Toggle(isOn: Binding(get: { silenced.asks(about: kind) }, set: { silenced.setAsks($0, about: kind) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: kind.title)
                Text(verbatim: kind.explanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityHint(Text(verbatim: CommandWarningText.toggleHint))
        .accessibilityIdentifier("commandWarnings.\(kind.id)")
    }
}
