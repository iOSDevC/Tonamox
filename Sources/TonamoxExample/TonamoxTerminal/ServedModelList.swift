import SwiftUI
import TerminalBridgeKit

/// «Modelo servido»: the models on this iPhone the web server can serve. A tap changes the app's one selection, so
/// the chat follows; a running server switches through ``WebServerController/selectionChanged(to:)``.
struct ServedModelList: View {
    @Bindable var controller: WebServerController
    @ObservedObject var chat: TerminalChatViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                let choices = servableChoices
                if choices.isEmpty {
                    Text(verbatim: WebServerModelPicker.emptyList)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("webServer.modelList.empty")
                }
                ForEach(choices) { choice in
                    row(choice)
                }
            } header: {
                Text(verbatim: ModelGroup.onDevice.title)
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if chat.isRunningCapabilityTests {
                        Text(verbatim: ModelPickerText.runningTestsFooter)
                    }
                    Text(verbatim: WebServerModelPicker.listFooter)
                }
            }
        }
        .navigationTitle(WebServerModelPicker.pageTitle)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: chat.refreshCatalog)
    }

    private var servableChoices: [ModelChoice] {
        let listed = chat.catalog.onDevice + chat.catalog.ggufFiles + [LocalModelCatalog.appleChoice]
        return WebServerModelPicker.servable(listed, source: \.source, appleIsServable: appleIsServable)
    }

    /// Mirrors `WebServerController.servingProblem(for:)` for Apple's model without asking the system again.
    private var appleIsServable: Bool {
        guard #available(iOS 27, *) else { return false }
        return chat.catalog.apple == .available
    }

    private var isLocked: Bool {
        controller.isLoadingModel || chat.isRunningCapabilityTests
    }

    private func row(_ choice: ModelChoice) -> some View {
        let isSelected = choice.id == chat.selectedChoiceID
        return Button {
            select(choice)
        } label: {
            ModelRowLabel(title: choice.title, detail: choice.detail,
                          safetyFiltersRemoved: choice.safetyFiltersRemoved,
                          accessory: isSelected ? .checkmark : .none)
        }
        .disabled(isLocked)
        .accessibilityLabel(Text(verbatim: ModelRowLabel.spokenLabel(
            title: choice.title, detail: choice.detail, placement: choice.source.placement,
            safetyFiltersRemoved: choice.safetyFiltersRemoved)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("webServer.modelChoice." + choice.id)
    }

    private func select(_ choice: ModelChoice) {
        if choice.id != chat.selectedChoiceID, !isLocked {
            chat.selectedChoiceID = choice.id
            // The chat screen reports the change too, but it may not update while this page covers it.
            controller.selectionChanged(to: chat.selectedChoice)
        }
        dismiss()
    }
}
