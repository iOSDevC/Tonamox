import SwiftUI
import TerminalBridgeKit

/// The chat's reply settings, shared by «Añadir al chat» and «Pruebas de capacidades».
struct ReplySettingsSection: View {
    @ObservedObject var chat: TerminalChatViewModel
    /// Off for the capability tests: each test fixes its own system prompt (TerminalContextGroup).
    var showsTerminalContext = true
    @AppStorage(TerminalSystemPrompt.defaultsKey) private var terminalContext = false
    @AppStorage(ReasoningSetting.defaultsKey) private var reasoning: ReasoningSetting = .medium
    @AppStorage(ReplyLength.defaultsKey) private var length: ReplyLength = .short
    @AppStorage(MeasuredDecodeArchive.defaultsKey) private var measuredDecodes: Data?

    var body: some View {
        Section {
            if showsTerminalContext {
                Toggle(TerminalSystemPrompt.toggleTitle, isOn: $terminalContext)
                    .accessibilityHint(Text(verbatim: TerminalSystemPrompt.toggleFooter))
            }
            Picker(selection: $length) {
                ForEach(ReplyLength.allCases, id: \.self) { option in
                    Text(verbatim: option.title).tag(option)
                }
            } label: {
                Text(verbatim: ReplyLength.sectionTitle)
            }
            .disabled(chat.isRunningCapabilityTests)
            .accessibilityIdentifier("model.replyLength")
            Picker(selection: $reasoning) {
                ForEach(ReasoningSetting.allCases, id: \.self) { setting in
                    Text(verbatim: setting.title).tag(setting)
                }
            } label: {
                Text(verbatim: ReasoningSetting.sectionTitle)
            }
            .disabled(chat.isRunningCapabilityTests)
            .accessibilityIdentifier("model.reasoning")
        } header: {
            Text(verbatim: "Configuración")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if let cost = costLine {
                    Text(verbatim: cost)
                        .accessibilityIdentifier("model.replyCost")
                }
                Text(verbatim: ReplyLength.footer)
                Text(verbatim: ReasoningSetting.footer)
            }
        }
    }

    private var costLine: String? {
        guard let id = chat.selectedChoiceID else { return nil }
        return MeasuredDecodeArchive.decode(measuredDecodes)[id]?.costLine(length: length, reasoning: reasoning)
    }
}
