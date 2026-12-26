import SwiftUI
import TerminalBridgeKit
import TonamoxCore

/// The chat's reply settings, shared by «Añadir al chat» and «Pruebas de capacidades».
struct ReplySettingsSection: View {
    @ObservedObject var chat: TerminalChatViewModel
    /// Off for the capability tests: each test fixes its own system prompt (TerminalContextGroup).
    var showsTerminalContext = true
    /// Off for the capability tests: each test goes alone.
    var showsConversationMemory = true
    /// Off for the capability tests: the battery has its own temperature.
    var showsChatTemperature = true
    /// On only in «Añadir al chat»; the toggle also needs a web search source, which release builds have only while a Brave key is saved.
    var showsWebSearch = false
    /// On only in «Añadir al chat»: the capability tests send no line.
    var showsCommandWarnings = false
    @AppStorage(TerminalSystemPrompt.defaultsKey) private var terminalContext = false
    @AppStorage(ReasoningSetting.defaultsKey) private var reasoning: ReasoningSetting = .medium
    @AppStorage(ReplyLength.defaultsKey) private var length: ReplyLength = .short
    @AppStorage(MeasuredDecodeArchive.defaultsKey) private var measuredDecodes: Data?
    @AppStorage(ChatTemperatureMode.defaultsKey) private var temperatureMode: ChatTemperatureMode = .recommended
    @AppStorage(ChatTemperatureMode.customValueKey) private var customTemperature = TemperatureText.initialValue
    @AppStorage(WebSearchChatPolicy.defaultsKey) private var webSearch = false
    @AppStorage(ReasoningChoiceArchive.defaultsKey) private var reasoningChoices: Data?
    @AppStorage(ReasoningSetting.thinkingOffDefaultsKey) private var thinkingOffByDefault = false

    var body: some View {
        // Read on every render, never stored: the key can change in «Proveedores» while this app runs.
        let webSource = showsWebSearch ? ChatWebSearchSources.kind() : nil
        content(webSource: webSource,
                offersWebSearch: WebSearchChatPolicy.offersToggle(onChatPage: showsWebSearch, source: webSource))
    }

    private func content(webSource: WebSearchSourceKind?, offersWebSearch: Bool) -> some View {
        let reasoningState = ReasoningControlState(chat: chat, choicesData: reasoningChoices,
                                                   globalOff: thinkingOffByDefault, level: reasoning)
        return Section {
            if showsTerminalContext {
                Toggle(TerminalSystemPrompt.toggleTitle, isOn: $terminalContext)
                    .accessibilityHint(Text(verbatim: TerminalSystemPrompt.toggleFooter))
            }
            if showsConversationMemory {
                ConversationMemoryControls(chat: chat)
            }
            if offersWebSearch {
                Toggle(isOn: $webSearch) {
                    HStack {
                        Text(verbatim: WebSearchChatText.toggleTitle)
                        if webSource?.isSimulated == true {
                            Text(verbatim: WebSearchChatText.simulatedBadge)
                                .font(.caption.bold())
                                .foregroundStyle(.orange)
                        }
                    }
                }
                .disabled(chat.isBusy || chat.isRunningCapabilityTests || chat.webSearchBlockedByModel)
                .accessibilityLabel(Text(verbatim: webSource?.isSimulated == true
                    ? AppLanguage.current.phrases([WebSearchChatText.toggleTitle, WebSearchChatText.simulatedBadge])
                    : WebSearchChatText.toggleTitle))
                .accessibilityHint(Text(verbatim: chat.webSearchBlockedByModel
                    ? WebSearchChatText.uncensoredModelAccessibility : WebSearchChatText.toggleFooter))
                .accessibilityIdentifier("chat.webSearch")
                if chat.webSearchBlockedByModel {
                    Text(verbatim: WebSearchChatText.uncensoredModelOff)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(Text(verbatim: WebSearchChatText.uncensoredModelAccessibility))
                        .accessibilityIdentifier("chat.webSearch.uncensored")
                }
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
            if let reasoningState {
                ReasoningSettingsRows(state: reasoningState, choicesData: $reasoningChoices,
                                      globalOff: $thinkingOffByDefault, level: $reasoning,
                                      isDisabled: chat.isRunningCapabilityTests)
            }
            if let choice = chat.selectedChoice, case .onDisk(let local) = choice.kind, local.format == .gguf {
                // A reload mid-turn or mid-run would swap weights under the decode.
                ContextWindowControls(choice: choice, local: local, onChange: chat.refreshCatalog)
                    .disabled(chat.isBusy || chat.isRunningCapabilityTests)
                ExpertCacheControls(choice: choice, local: local, onChange: chat.refreshCatalog)
                    .disabled(chat.isBusy || chat.isRunningCapabilityTests)
            }
            if showsChatTemperature {
                ChatTemperatureControls(mode: $temperatureMode, customValue: $customTemperature,
                                        sampling: chat.selectedChoice.map(ReplyEngines.chatSampling(for:)))
                    .disabled(chat.isRunningCapabilityTests)
            }
            if showsCommandWarnings {
                CommandWarningsRow()
            }
        } header: {
            Text("Configuración")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if let cost = costLine(thinkingOff: reasoningState?.resolved.isOn == false) {
                    Text(verbatim: cost)
                        .accessibilityIdentifier("model.replyCost")
                }
                if showsConversationMemory {
                    Text(verbatim: ConversationMemoryText.toggleFooter)
                }
                if offersWebSearch {
                    Text(verbatim: WebSearchChatText.toggleFooter)
                }
                Text(verbatim: ReplyLength.footer)
                if let footer = reasoningState?.rows.footer {
                    Text(verbatim: footer)
                }
                if thinkingOffByDefault, reasoningState?.engine != nil {
                    Text(verbatim: ReasoningControlText.globalThinkingOffFooter)
                }
                if showsChatTemperature {
                    Text(verbatim: ChatSamplingText.footer)
                }
            }
        }
    }

    /// With thinking off no reasoning budget is spent, so none is counted.
    private func costLine(thinkingOff: Bool) -> String? {
        guard let id = chat.selectedChoiceID else { return nil }
        return MeasuredDecodeArchive.decode(measuredDecodes)[id]?.costLine(
            length: length, reasoning: thinkingOff ? .disabled : reasoning)
    }
}
