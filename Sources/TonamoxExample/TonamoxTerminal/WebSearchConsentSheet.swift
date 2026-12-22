import SwiftUI
import TerminalBridgeKit
import TonamoxCore

/// «¿Buscar en la web?» for one chat turn: the source, the exact query that leaves the device, pages per search and
/// what the source receives. Dismissing it declines.
struct WebSearchConsentSheet: View {
    let pending: WebSearchConsentGate.Prompt
    let gate: WebSearchConsentGate

    private var request: WebSearchApprovalRequest { pending.request }
    private var isSimulated: Bool { ChatWebSearchSources.isSimulated(sourceName: request.info.name) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text(verbatim: WebSearchSourceKind.displayName(sourceName: request.info.name))
                        if isSimulated {
                            Spacer()
                            Text(verbatim: WebSearchChatText.simulatedBadge)
                                .font(.caption.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Color.orange.opacity(0.2), in: Capsule())
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(Text(verbatim: WebSearchChatText.sourceLabel(
                        name: request.info.name, isSimulated: isSimulated)))
                    Text(verbatim: WebSearchChatText.pagesLine(request.pagesPerSearch))
                        .font(.callout)
                    Text(verbatim: WebSearchChatText.approvalScope(searches: request.searchLimit))
                        .font(.callout)
                        .accessibilityIdentifier("webSearchConsent.scope")
                } header: {
                    Text(verbatim: WebSearchChatText.sourceSection)
                } footer: {
                    if isSimulated {
                        Text(verbatim: WebSearchChatText.simulatedFooter)
                    }
                }
                Section {
                    Text(verbatim: request.query ?? "")
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                        .accessibilityIdentifier("webSearchConsent.query")
                } header: {
                    Text(verbatim: WebSearchChatText.querySection)
                } footer: {
                    Text(verbatim: WebSearchChatText.queryFooter)
                }
                Section {
                    Text(verbatim: request.info.egress)
                        .font(.callout)
                    if let retention = request.info.retentionNote {
                        Text(verbatim: retention)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text(verbatim: WebSearchChatText.egressSection)
                } footer: {
                    Text(verbatim: WebSearchChatText.resultsFooter)
                }
            }
            .navigationTitle(WebSearchChatText.sheetTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(WebSearchChatText.decline) { gate.resolve(false, requestID: pending.id) }
                        .accessibilityIdentifier("webSearchConsent.decline")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(WebSearchChatText.accept) { gate.resolve(true, requestID: pending.id) }
                        .accessibilityIdentifier("webSearchConsent.search")
                }
            }
            .interactiveDismissDisabled()
            // Fail closed: a sheet that goes away without an answer declines.
            .onDisappear { gate.resolve(false, requestID: pending.id) }
        }
    }
}
