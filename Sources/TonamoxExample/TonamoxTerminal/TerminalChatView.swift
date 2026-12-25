import SwiftUI
import Textual
import TerminalBridgeKit
import TonamoxCore
import TonamoxServer
import TonamoxUI
import UIKit

/// Root screen: the model selector as title, connection indicator, screen status banner, replies with command rows
/// and the composer.
struct TerminalChatView: View {
    @ObservedObject var bridge: BridgeServer
    @ObservedObject var chat: TerminalChatViewModel
    @ObservedObject var keyboard: BluetoothKeyboard
    let webServer: WebServerController
    @ObservedObject var capabilities: CapabilityRunner
    let screenSwitch: ChatScreenAwakeController
    /// The app's only consent presenter, so one remote request maps to one sheet.
    @ObservedObject private var consentGate = HybridSettings.shared.consent
    @ObservedObject private var webSearchGate = WebSearchConsentGate.shared
    @ObservedObject private var judge = ClaudeJudgeService.shared
    @State private var draft = ""
    @State private var showsPairing = false
    @State private var showsKeyboard = false
    @State private var showsModels = false
    @State private var showsWebServer = false
    @State private var showsCapabilityTests = false
    @State private var showsRemoteSettings = false
    @State private var showsSharedStorage = false
    @State private var showsDownloads = false
    @State private var showsOpenSource = false
    @State private var showsAddToChat = false
    /// The task whose steps are being exported.
    @State private var exportedTaskID: UUID?
    /// Settings or shared storage was opened from the model sheet, which comes back when it closes.
    @State private var returnsToModels = false
    /// The one sheet on screen; see `SheetQueue`.
    @State private var shownSheet: RootSheet?
    /// The sheet whose content appeared, until its dismissal ends.
    @State private var presentedSheet: RootSheet?
    /// Reasoning blocks the user opened, by `ReplyReasoning.id`; everything else stays collapsed.
    @State private var expandedReasoning: Set<UUID> = []
    @State private var shownHistory = TranscriptWindow()
    @Environment(\.accessibilityEnabled) private var hasAccessibilityClient
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(KeyboardLayoutPreference.hostOSKey) private var hostOSRaw = KeyboardLayoutPreference.defaultHostOS
    @State private var isDrawerOpen = false
    @AccessibilityFocusState private var focusesDrawerButton: Bool
    @AccessibilityFocusState private var focusedEntry: UUID?
    @State private var containerWidth: CGFloat = 0
    /// The saved conversation waiting for the delete confirmation.
    @State private var pendingDeletion: HistoryRow?
    @State private var confirmsDeleteAll = false
    /// The question about unsaved turns on screen; it waits for any other sheet or alert.
    @State private var questionOnScreen: TerminalChatViewModel.UnsavedQuestion?
    @State private var asksAboutUnsaved = false
    /// The drawer closed while a leave was pending: VoiceOver returns to the menu button once it is settled.
    @State private var owesDrawerButtonFocus = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .leading) {
            navigationStack
                .simultaneousGesture(edgeSwipe)
            if isDrawerOpen {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { closeDrawer() }
                    .accessibilityHidden(true)
                    .transition(.opacity)
                    // Without a zIndex a removed ZStack child animates out behind the chat, so closing looked instant.
                    .zIndex(1)
                    .accessibilityIdentifier("terminal.drawer.dim")
                ConversationDrawerPanel(chat: chat, webServer: webServer, close: closeDrawer(then:),
                                        openSetting: openSetting,
                                        askDelete: { pendingDeletion = $0 },
                                        askDeleteAll: { confirmsDeleteAll = true }, keyboard: keyboard,
                                        screenSwitch: screenSwitch)
                    .frame(width: CGFloat(ConversationDrawerRules.width(containerWidth: Double(containerWidth))))
                    .frame(maxHeight: .infinity)
                    .background(Color(uiColor: .systemBackground).ignoresSafeArea())
                    .gesture(DragGesture(minimumDistance: 20).onEnded { value in
                        if ConversationDrawerRules.swipeCloses(translationX: value.translation.width,
                                                               translationY: value.translation.height) {
                            closeDrawer()
                        }
                    })
                    .transition(reduceMotion ? .opacity : .move(edge: .leading))
                    .zIndex(2)
            }
        }
        .coordinateSpace(.named(Self.drawerSpace))
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { containerWidth = $0 }
        .modifier(TemporaryPrivacyCover(isTemporary: chat.conversation.isTemporary))
        .alert(deletionTitle, isPresented: deletionBinding, presenting: pendingDeletion) { row in
            Button(TerminalHistoryText.delete, role: .destructive) { chat.deleteConversation(row.id) }
            Button(TerminalHistoryText.cancel, role: .cancel) {}
        } message: { _ in
            Text(verbatim: TerminalHistoryText.deleteOneMessage)
        }
        .alert(TerminalHistoryText.deleteAllTitle, isPresented: $confirmsDeleteAll) {
            Button(TerminalHistoryText.delete, role: .destructive) { chat.deleteAllHistory() }
            Button(TerminalHistoryText.cancel, role: .cancel) {}
        } message: {
            Text(verbatim: TerminalHistoryText.deleteAllMessage(saved: chat.drawerListing?.rows.count ?? 0,
                                                                unreadable: chat.drawerListing?.unreadable.count ?? 0,
                                                                losesOpenChat: chat.deletingAllLosesOpenChat))
        }
        // Here and not in the drawer panel, which is removed as it closes and would take the alert with it.
        .alert(ConversationLeaveText.title(isAfterRetry: questionOnScreen?.isAfterRetry ?? false),
               isPresented: $asksAboutUnsaved, presenting: questionOnScreen) { question in
            Button(ConversationLeaveText.retry) { chat.answerUnsaved(question, with: .retry) }
                .accessibilityIdentifier("terminal.unsaved.retry")
            Button(ConversationLeaveText.leaveWithoutSaving, role: .destructive) {
                chat.answerUnsaved(question, with: .leaveWithoutSaving)
            }
            .accessibilityIdentifier("terminal.unsaved.leave")
            Button(ConversationLeaveText.stay, role: .cancel) { chat.answerUnsaved(question, with: .stay) }
                .accessibilityIdentifier("terminal.unsaved.stay")
        } message: { question in
            Text(verbatim: ConversationLeaveText.message(question.reason))
        }
        .onChange(of: askableUnsavedQuestion, initial: true) { _, question in
            if let question {
                questionOnScreen = question
                asksAboutUnsaved = true
            } else if chat.leaveQuestion == nil {
                asksAboutUnsaved = false
            }
        }
        .onChange(of: chat.isLeavingConversation) { _, isLeaving in
            guard !isLeaving, owesDrawerButtonFocus else { return }
            owesDrawerButtonFocus = false
            focusesDrawerButton = !isDrawerOpen
        }
    }

    /// SwiftUI shows one sheet or alert at a time and may drop the second, so the question waits for the others.
    private var askableUnsavedQuestion: TerminalChatViewModel.UnsavedQuestion? {
        let isFree = requestedSheets.isEmpty && shownSheet == nil && presentedSheet == nil && pendingDeletion == nil
            && !confirmsDeleteAll && !chat.isPresentingPasteOrCommandDialog
        return isFree ? chat.leaveQuestion : nil
    }

    private static let drawerSpace = "terminal.drawer.space"

    private var navigationStack: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ConnectionStatusRow(bridge: bridge)
                if chat.conversation.isTemporary {
                    TemporaryChatBanner()
                }
                if let banner = targetBanner {
                    StatusBannerView(banner: banner)
                }
                transcript
                Divider()
                if chat.isTestModeOn {
                    TestModePanel(chat: chat)
                }
                arrivalsBadge
                ExpertCacheClosureBanner(chat: chat)
                composer
            }
            // On the content and on each toolbar item: the bar is UIKit and ignores a modifier on the stack.
            .accessibilityHidden(isDrawerOpen)
            // Kept for the back button of pushed pages; the principal item replaces it on screen.
            .navigationTitle("Terminal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Never disabled: the sheet's rows refuse a switch mid-run.
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 6) {
                        ModelTitleButton(choice: chat.selectedChoice,
                                         otherTitles: chat.catalog.defaultSelectable.map(\.title)) {
                            showsModels = true
                        }
                        ToolbarThermalIcon()
                    }
                    .accessibilityHidden(isDrawerOpen)
                }
                ToolbarItem(placement: .topBarLeading) {
                    DrawerButton(webServer: webServer, keyboard: keyboard, action: openDrawer)
                        .accessibilityHidden(isDrawerOpen)
                        .accessibilityFocused($focusesDrawerButton)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NewConversationMenu(chat: chat)
                        .accessibilityHidden(isDrawerOpen)
                }
            }
            // One sheet for all: SwiftUI refuses a second sheet silently, so a browser's pairing code or a consent
            // request arriving over another sheet would never show.
            .sheet(item: sheetBinding, onDismiss: sheetDismissed) { route in
                sheetContent(route)
                    .onAppear { presentedSheet = route }
                    .modifier(TemporaryPrivacyCover(isTemporary: chat.conversation.isTemporary))
            }
            .navigationDestination(isPresented: $showsWebServer) {
                WebServerView(controller: webServer, chat: chat)
            }
            .navigationDestination(isPresented: $showsCapabilityTests) {
                CapabilityTestView(runner: capabilities, chat: chat)
            }
            .navigationDestination(isPresented: $showsDownloads) {
                DownloadedModelsList(extraFolders: [URL.documentsDirectory])
                    .onDisappear(perform: chat.refreshCatalog)
            }
            .navigationDestination(isPresented: $showsOpenSource) {
                OpenSourceNoticesView()
            }
        }
        .onAppear {
            chat.refreshCatalog()
            chat.refreshHistory()
            webServer.selectionChanged(to: chat.selectedChoice)
        }
        .onChange(of: chat.selectedChoiceID) {
            webServer.selectionChanged(to: chat.selectedChoice)
        }
        .onChange(of: sheetDemands, initial: true) { _, demands in
            shownSheet = SheetQueue.next(showing: shownSheet, presented: presentedSheet, demands: demands)
        }
        .onChange(of: webServer.refusalCount) {
            chat.noteRefusals(webServer.refusedTickets)
        }
        .onChange(of: webServer.arrivalCount) {
            chat.noteArrivals(webServer.arrivals.waiting)
            if let output = webServer.takeArrivalForAutomaticOpen(isPresenting: isPresenting) {
                chat.prepareNetworkPaste(output)
            }
        }
        .onChange(of: webServer.ingestSession) { old, new in
            if old != nil, old != new { chat.ingestSessionEnded() }
        }
        .onSharedStorageChange([.models]) {
            // Registry first, so the catalog sees MLX models another app downloaded.
            ModelDownloadCenter.shared.reloadSharedState()
            chat.refreshCatalog()
        }
    }

    /// Any sheet or alert this screen can show: a received output never opens on top of one.
    private var isPresenting: Bool {
        !sheetDemands.isEmpty || chat.isPresentingPasteOrDialog || pendingDeletion != nil || confirmsDeleteAll
    }

    // MARK: Drawer

    /// The leading-edge swipe belongs to the system's back gesture while a page is pushed or a sheet is up.
    private var isAtStackRoot: Bool {
        !(showsWebServer || showsCapabilityTests || showsDownloads || showsOpenSource) && shownSheet == nil
    }

    private var edgeSwipe: some Gesture {
        DragGesture(minimumDistance: 15, coordinateSpace: .named(Self.drawerSpace))
            .onEnded { value in
                if ConversationDrawerRules.edgeSwipeOpens(startX: value.startLocation.x,
                                                          translationX: value.translation.width,
                                                          translationY: value.translation.height,
                                                          isAtRoot: isAtStackRoot, isOpen: isDrawerOpen) {
                    openDrawer()
                }
            }
    }

    private var drawerAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .snappy(duration: 0.3)
    }

    private func openDrawer() {
        // The keyboard would cover the pinned settings.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        chat.refreshHistory()
        withAnimation(drawerAnimation) { isDrawerOpen = true }
    }

    private func closeDrawer(then action: (() -> Void)?) {
        guard isDrawerOpen else {
            action?()
            return
        }
        withAnimation(drawerAnimation) {
            isDrawerOpen = false
        } completion: {
            // A follow-up push or sheet takes focus itself; otherwise VoiceOver returns to the menu button.
            if let action {
                action()
            } else if chat.isLeavingConversation {
                // The question about unsaved turns takes the focus.
                owesDrawerButtonFocus = true
            } else {
                focusesDrawerButton = true
            }
        }
    }

    private func closeDrawer() {
        closeDrawer(then: nil)
    }

    private var deletionTitle: String {
        TerminalHistoryText.deleteOneTitle(pendingDeletion?.title ?? TerminalHistoryText.untitled)
    }

    private var deletionBinding: Binding<Bool> {
        Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } })
    }

    /// None opens over the question about unsaved turns; they follow once it is answered.
    private var sheetDemands: [RootSheet] {
        asksAboutUnsaved ? [] : requestedSheets
    }

    /// Every sheet something asks for, most urgent first: a pairing code expires in two minutes and a consent
    /// request holds a turn, so they go before the paste preview and the sheets the user opened.
    private var requestedSheets: [RootSheet] {
        var demands: [RootSheet] = []
        if let request = webServer.livePairingRequest { demands.append(.browserPairing(request.id)) }
        if let request = webServer.macEnrollment.pending { demands.append(.macEnrollment(request.id)) }
        if let request = consentGate.pending { demands.append(.consent(request.id)) }
        if let pending = webSearchGate.pending { demands.append(.webSearchConsent(pending.id)) }
        if chat.pendingPaste != nil { demands.append(.pastePreview) }
        if showsPairing { demands.append(.bridgePairing) }
        if showsModels { demands.append(.models) }
        if showsKeyboard { demands.append(.keyboard) }
        if showsRemoteSettings { demands.append(.remoteSettings) }
        if showsSharedStorage { demands.append(.sharedStorage) }
        if showsAddToChat { demands.append(.addToChat) }
        if let exportedTaskID { demands.append(.taskExport(exportedTaskID)) }
        return demands
    }

    private var sheetBinding: Binding<RootSheet?> {
        // Read here, during `body`, so observation re-renders the sheet when a demand arrives or ends.
        let current = shownSheet
        return Binding(
            get: { current },
            set: { route in
                if route == nil, SheetQueue.endsDemand(showing: current, presented: presentedSheet) {
                    endDemand(for: current)
                }
            }
        )
    }

    /// The user swiped the sheet away: end what it showed, as each sheet's own close would.
    private func endDemand(for route: RootSheet?) {
        switch route {
        case .browserPairing: webServer.denyPendingPairing()
        case .macEnrollment(let id): webServer.macEnrollment.deny(id)
        case .consent(let id): consentGate.resolve(false, requestID: id)
        case .webSearchConsent(let id): webSearchGate.resolve(false, requestID: id)
        case .pastePreview: chat.discardPaste()
        case .bridgePairing: showsPairing = false
        case .models: showsModels = false
        case .keyboard: showsKeyboard = false
        case .addToChat: showsAddToChat = false
        case .taskExport: exportedTaskID = nil
        case .remoteSettings:
            showsRemoteSettings = false
            // Policy and keys decide which remote rows are locked.
            chat.refreshCatalog()
            reopenModelsIfNeeded()
        case .sharedStorage:
            showsSharedStorage = false
            chat.refreshCatalog()
            reopenModelsIfNeeded()
        case nil: break
        }
        shownSheet = SheetQueue.next(showing: nil, presented: presentedSheet, demands: sheetDemands)
    }

    private func reopenModelsIfNeeded() {
        if returnsToModels { showsModels = true }
        returnsToModels = false
    }

    /// Swaps the model sheet for a root sheet; dropping the `.models` demand lets SheetQueue show the new one.
    private func leaveModels(for route: RootSheet) {
        returnsToModels = true
        showsModels = false
        switch route {
        case .remoteSettings: showsRemoteSettings = true
        case .sharedStorage: showsSharedStorage = true
        default: break
        }
    }

    private func openSetting(_ entry: SettingsMenuEntry) {
        switch entry {
        case .webServer: showsWebServer = true
        case .keyboard: showsKeyboard = true
        case .pairing: showsPairing = true
        case .remoteSettings: showsRemoteSettings = true
        case .downloads: showsDownloads = true
        case .capabilityTests: showsCapabilityTests = true
        case .testMode: chat.isTestModeOn.toggle()
        case .keepScreenOn: screenSwitch.isEnabled.toggle()
        case .openSource: showsOpenSource = true
        }
    }

    /// The paste turn starts after the preview is gone, so a remote engine's consent sheet can present.
    private func sheetDismissed() {
        presentedSheet = nil
        chat.startQueuedPasteTurn()
        shownSheet = SheetQueue.next(showing: shownSheet, demands: sheetDemands)
    }

    @ViewBuilder
    private func sheetContent(_ route: RootSheet) -> some View {
        switch route {
        case .bridgePairing:
            PairingView(bridge: bridge)
        case .models:
            ModelPickerView(
                chat: chat,
                archive: capabilities.archive,
                onTestCapabilities: { showsCapabilityTests = true },
                onOpenSettings: { leaveModels(for: .remoteSettings) },
                onOpenSharedStorage: { leaveModels(for: .sharedStorage) }
            )
        case .remoteSettings:
            HybridSettingsView(cloudKeys: AnyView(ProvidersLinkSection(onChange: chat.refreshCatalog)))
        case .sharedStorage:
            SharedModelsView()
        case .keyboard:
            BluetoothKeyboardView(keyboard: keyboard)
        case .addToChat:
            AddToChatSheet(chat: chat, isPresented: $showsAddToChat) {
                chat.appendCleanupLines(configured: HostOS(rawValue: hostOSRaw) ?? .macOS)
                showsAddToChat = false
            }
        case .taskExport(let id):
            if let report = chat.conversation.taskReports[id] {
                TaskExportSheet(trace: report.result.trace)
            }
        case .pastePreview:
            if let output = chat.pendingPaste {
                PastedOutputPreview(output: output, command: chat.pasteCommand, source: chat.pendingPasteSource,
                                    chat: chat)
            }
        case .consent(let id):
            if let request = consentGate.pending, request.id == id {
                RemoteConsentSheet(request: request, gate: consentGate)
            }
        case .webSearchConsent(let id):
            if let pending = webSearchGate.pending, pending.id == id {
                WebSearchConsentSheet(pending: pending, gate: webSearchGate)
            }
        case .macEnrollment(let id):
            if let request = webServer.macEnrollment.pending, request.id == id {
                MacEnrollmentSheet(request: request, isApproving: webServer.macEnrollment.isApproving) {
                    webServer.macEnrollment.approve(id, issuer: webServer)
                } onDeny: {
                    webServer.macEnrollment.deny(id)
                }
            }
        case .browserPairing(let id):
            if let request = webServer.livePairingRequest, request.id == id {
                BrowserPairingSheet(request: request, onDeny: webServer.denyPendingPairing) {
                    webServer.pairing.dismiss(request.id)
                }
            }
        }
    }

    // MARK: Transcript

    private var transcript: some View {
        ScrollViewReader { scroll in
            ScrollView {
                Group {
                    // With an accessibility client a LazyVStack also places a page around the visible one, limited by
                    // its own estimated height: a short last row is placed and dropped for ever and the app hangs.
                    if hasAccessibilityClient {
                        VStack(alignment: .leading, spacing: 12) {
                            transcriptRows(from: shownHistory.firstShown(of: chat.entries.count,
                                                                             in: chat.conversation.instance)) {
                                showEarlierMessages(in: scroll)
                            }
                        }
                    } else {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            transcriptRows(from: 0) {}
                        }
                    }
                }
                .padding()
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .background { ChatBackgroundPattern() }
        }
        .onChange(of: chat.entries.last { $0.role == .user }?.id, initial: true) {
            shownHistory.messageSent(count: chat.entries.count, firstInUse: chat.firstEntryInUse,
                                     in: chat.conversation.instance)
        }
    }

    @ViewBuilder
    private func transcriptRows(from start: Int, onEarlier: @escaping () -> Void) -> some View {
        if chat.entries.isEmpty && !chat.isBusy {
            emptyState
        }
        if start > 0 {
            Button(TranscriptWindowText.earlier, systemImage: "arrow.up", action: onEarlier)
                .font(.callout)
                .buttonStyle(.bordered)
                .controlSize(.large)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier(TranscriptWindowText.earlierIdentifier)
        }
        let memoryLine = chat.memoryLine(firstShown: start)
        ForEach(chat.entries[start...]) { entry in
            if let memoryLine, memoryLine.entryID == entry.id {
                ConversationMemoryLineRow(line: memoryLine)
            }
            bubble(for: entry)
        }
        if chat.isBusy {
            if !chat.taskMode.liveSteps.isEmpty {
                TaskStepsView(rows: chat.taskMode.liveSteps, allowsSelection: !chat.streamingFromWebTurn)
            }
            streamingBubble
        }
    }

    /// The message that was first stays at the top and VoiceOver goes to it or next to it: the button it was on moves
    /// up, or goes away with the first message.
    private func showEarlierMessages(in scroll: ScrollViewProxy) {
        let session = chat.conversation.instance
        let entries = chat.entries
        let previous = shownHistory.firstShown(of: entries.count, in: session)
        guard entries.indices.contains(previous) else { return }
        shownHistory.revealEarlier(of: entries.count, in: session)
        let shown = entries[shownHistory.firstShown(of: entries.count, in: session)...]
        let target = TranscriptWindow.focusTarget(near: previous - shown.startIndex,
                                                  isSingleElement: shown.map(\.isSingleElement))
        Task {
            scroll.scrollTo(entries[previous].id, anchor: .top)
            focusedEntry = target.map { shown[shown.startIndex + $0].id }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        // The intro lives only in «Añadir al chat».
        VStack(alignment: .leading, spacing: 8) {
            if !chat.catalog.hasModels {
                Text(verbatim: ChatComposerText.noModels)
                    .foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("terminal.emptyState")
    }

    @ViewBuilder
    private func bubble(for entry: TerminalEntry) -> some View {
        switch entry.role {
        case .user:
            if let detail = entry.pasteDetail {
                pastedBubble(question: entry.text, detail: detail)
            } else {
                VStack(alignment: .trailing, spacing: 4) {
                    if let id = entry.testQuestionID {
                        Text("Modo Test · pregunta \(id)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    if let image = entry.image {
                        ChatImageThumbnail(attachment: image, side: 120)
                    } else if entry.hadUnsavedImage {
                        Text(verbatim: TerminalHistoryText.imageNotSaved)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(verbatim: entry.text)
                }
                .padding(10)
                .background(.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityElement(children: .combine)
                .accessibilityFocused($focusedEntry, equals: entry.id)
                .accessibilityIdentifier("terminal.prompt")
            }
        case .capture:
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: entry.text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(Array(entry.segments.enumerated()), id: \.offset) { item in
                    segmentView(item.element, in: entry)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("terminal.capture.\(entry.replyOrdinal)")
        case .assistant:
            VStack(alignment: .leading, spacing: 10) {
                if let mark = chat.citedWebOrigin(of: entry) {
                    webReplyBanner(mark, ordinal: entry.replyOrdinal)
                }
                if let reasoning = entry.reasoning {
                    ReasoningBlockView(reasoning: reasoning, isExpanded: reasoningExpansion(reasoning.id),
                                       identifier: "terminal.reasoning.\(entry.replyOrdinal)",
                                       allowsSelection: entry.webOrigin == nil)
                }
                ForEach(Array(entry.segments.enumerated()), id: \.offset) { item in
                    segmentView(item.element, in: entry)
                }
                if let grade = entry.testGrade {
                    testGradeRow(grade, in: entry)
                }
                taskSteps(of: entry)
                if chat.canContinue(entry) {
                    Button(ChatContinuationText.action, systemImage: "arrow.forward.circle") {
                        chat.continueReply(entry.id)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityHint(Text(verbatim: ChatContinuationText.hint))
                    .accessibilityIdentifier(ChatContinuationText.identifier(replyOrdinal: entry.replyOrdinal))
                }
                if let usage = entry.remoteUsage {
                    Text(verbatim: usage.line)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .accessibilityLabel(Text(verbatim: usage.spoken))
                        .accessibilityIdentifier("terminal.reply.usage.\(entry.replyOrdinal)")
                }
                if entry.sentInClear {
                    Label(VenicePlaintextText.turnLabel, systemImage: "lock.open")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .accessibilityLabel(Text(verbatim: VenicePlaintextText.turnLabelSpoken))
                        .accessibilityIdentifier("terminal.reply.plaintext.\(entry.replyOrdinal)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // A container, so the identifier does not override the identifiers of the rows inside.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("terminal.reply.\(entry.replyOrdinal)")
        case .notice:
            Text(verbatim: entry.text)
                .font(.caption)
                .foregroundStyle(entry.isError ? .red : .secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .accessibilityLabel(Text(verbatim: entry.spokenText ?? entry.text))
                .accessibilityFocused($focusedEntry, equals: entry.id)
                .accessibilityIdentifier("terminal.notice")
            taskSteps(of: entry)
        }
    }

    @ViewBuilder
    private func taskSteps(of entry: TerminalEntry) -> some View {
        if let id = entry.taskID, let report = chat.conversation.taskReports[id] {
            if report.showsNotReviewed {
                Label(TaskChatText.notReviewed, systemImage: "exclamationmark.circle")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.orange)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: TaskChatText.notReviewed))
                    .accessibilityIdentifier("terminal.taskNotReviewed")
            }
            TaskStepsView(rows: report.rows, allowsSelection: entry.webOrigin == nil, report: report,
                          onExport: chat.allowsExport ? { exportedTaskID = id } : nil)
        }
    }

    private func testGradeRow(_ grade: TestModeGrade, in entry: TerminalEntry) -> some View {
        let identifier = "terminal.testGrade.\(entry.replyOrdinal)"
        let current = entry.testQuestionID.flatMap { id in
            entry.testGeneration.flatMap { chat.testSession.outcome(for: id, generation: $0) }
        }
        guard let current, let id = entry.testQuestionID else {
            return TestGradeRow(outcome: TestModeOutcome(automatic: grade), identifier: identifier)
        }
        let note = entry.testGeneration.flatMap { generation in
            judge.note(scope: TerminalChatViewModel.testJudgeScope, key: "\(generation).\(id)",
                       answer: chat.testSession.answers[id]?.answer)
        }
        return TestGradeRow(outcome: current, identifier: identifier,
                            secondOpinion: chat.testSession.secondOpinions[id], judgeNote: note) { action in
            chat.applyTestOverride(action, to: entry.id)
        }
    }

    @ViewBuilder
    private func segmentView(_ segment: ReplySegment, in entry: TerminalEntry) -> some View {
        switch segment {
        case .prose(let text):
            // Full Markdown via Textual, offline: links are discarded and images are never fetched.
            // A web reply's prose is not selectable: a command written outside a fence would skip the confirmation.
            OfflineStructuredText(markdown: BoxedAnswer.display(text))
                .modifier(ReplySelection(allowsCopy: entry.webOrigin == nil))
                .fixedSize(horizontal: false, vertical: true)
        case .code(let block):
            CommandBlockView(block: block, entry: entry, chat: chat, bridge: bridge, keyboard: keyboard,
                             webServer: webServer)
        }
    }

    private func pastedBubble(question: String, detail: TerminalEntry.PastedTurn) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(detail.title) (\(detail.byteCount) bytes)")
                .font(.callout.weight(.semibold))
            if !question.isEmpty {
                Text(verbatim: question)
            }
            DisclosureGroup("Lo que recibió el modelo") {
                Text(verbatim: detail.prompt)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(Text("Texto enviado al modelo, \(detail.prompt.utf8.count) bytes"))
                    .accessibilityValue(Text(verbatim: detail.prompt))
            }
            .font(.caption)
        }
        .padding(10)
        .background(.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("terminal.pastedPrompt")
    }

    private func webReplyBanner(_ mark: WebTurnMark, ordinal: Int) -> some View {
        Label(LineCautionText.banner(mark), systemImage: "globe")
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .foregroundStyle(.purple)
            .background(.purple.opacity(0.15), in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: LineCautionText.bannerAccessibility(mark)))
            .accessibilityIdentifier("terminal.reply.webOrigin.\(ordinal)")
    }

    private var streamingBubble: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let reasoning = chat.streamingReasoning {
                ReasoningBlockView(reasoning: reasoning, isExpanded: reasoningExpansion(reasoning.id),
                                   identifier: "terminal.streaming.reasoning",
                                   allowsSelection: !chat.streamingFromWebTurn)
            }
            if chat.streamingText.isEmpty {
                if chat.streamingReasoning == nil {
                    loadingRow
                }
            } else {
                Text(verbatim: chat.streamingText)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("terminal.streaming")
    }

    private var loadingRow: some View {
        HStack(spacing: 8) {
            ProgressView()
            Text(verbatim: chat.progress.isEmpty ? String(localized: "Pensando…") : chat.progress)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func reasoningExpansion(_ id: UUID) -> Binding<Bool> {
        Binding(
            get: { expandedReasoning.contains(id) },
            set: { isOpen in
                if isOpen { expandedReasoning.insert(id) } else { expandedReasoning.remove(id) }
            }
        )
    }

    // MARK: Composer

    /// Outputs that arrived while something else was showing; each opens the same review as a paste. Above the
    /// composer, not in «Añadir al chat», because a waiting output is time-sensitive.
    @ViewBuilder
    private var arrivalsBadge: some View {
        if let badge = webServer.arrivals.badgeText {
            Button {
                if let output = webServer.takeArrivalForTap(isPresenting: isPresenting) {
                    chat.prepareNetworkPaste(output)
                }
            } label: {
                Label {
                    Text(verbatim: ChatComposerText.arrivalsBadge(badge))
                } icon: {
                    Image(systemName: "tray.full.fill")
                }
                .font(.caption.weight(.semibold))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.bordered)
            .tint(.orange)
            .disabled(chat.isPresentingPasteOrDialog)
            .accessibilityHint(Text(verbatim: ChatComposerText.arrivalsHint))
            .accessibilityIdentifier("terminal.receivedOutputs")
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
            .padding(.top, 6)
        }
    }

    private var composer: some View {
        TerminalComposer(
            draft: $draft,
            isFieldEnabled: chat.selectedChoice != nil,
            isBusy: chat.isBusy,
            canSend: canSend,
            attachment: chat.pendingImage,
            imageRefusal: chat.pendingImage == nil ? nil : chat.imageRefusal,
            onRemoveImage: { chat.removePendingImage() },
            note: chat.composerNote(for: draft),
            reasoningChip: chat.reasoningCapability.showsChip ? ReasoningChip(chat: chat) : nil,
            modeChip: chat.selectedChoice == nil ? nil : TaskChip(chat: chat),
            onAdd: { showsAddToChat = true },
            onSend: submit,
            onStop: { chat.stop() }
        )
    }

    /// An attached image can go without text, but never to an engine that cannot take it.
    private var canSend: Bool {
        guard chat.selectedChoice != nil, !chat.isRunningCapabilityTests, !chat.isPreparingImage else { return false }
        if chat.pendingImage != nil { return chat.imageRefusal == nil }
        return !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && chat.taskRefusal(for: draft) == nil
    }

    private func submit() {
        guard canSend, !chat.isBusy else { return }
        chat.send(draft)
        draft = ""
        // At accessibility sizes the keyboard and the composer leave the transcript no height to show the reply.
        if typeSize.isAccessibilitySize {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
    }

    // MARK: Status

    private var targetBanner: StatusBanner? {
        guard bridge.isConnected, let status = bridge.latestStatus else { return nil }
        if status.target.state == .promptNotIdle, let target = bridge.pendingTypedTarget {
            return StatusBanner(text: TargetStatusText.pendingEnter(target), isWarning: false)
        }
        return TargetStatusText.banner(for: status).map { StatusBanner(text: $0, isWarning: true) }
    }
}

/// The root screen's sheets; one shows at a time.
enum RootSheet: Hashable, Identifiable {
    case bridgePairing
    case models
    case keyboard
    case pastePreview
    case remoteSettings
    case sharedStorage
    case addToChat
    case taskExport(UUID)
    case consent(UUID)
    case webSearchConsent(UUID)
    case browserPairing(UUID)
    case macEnrollment(UUID)

    var id: Self { self }
}

struct StatusBanner {
    let text: String
    /// False for the expected "press Enter on the Mac" state right after a write.
    let isWarning: Bool
}

struct StatusBannerView: View {
    let banner: StatusBanner

    var body: some View {
        Label {
            Text(verbatim: banner.text)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: banner.isWarning ? "exclamationmark.triangle.fill" : "return")
        }
        .font(.footnote)
        .foregroundStyle(banner.isWarning ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(banner.isWarning ? Color.orange.opacity(0.12) : Color.blue.opacity(0.08))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(banner.isWarning ? "terminal.statusBanner" : "terminal.pendingEnter")
    }
}

/// Banner text for a screen target that cannot take a write right now.
enum TargetStatusText {
    static func pendingEnter(_ target: String) -> String {
        String(localized: "Orden escrita en \(target). Revísala en la Mac y pulsa Enter para ejecutarla (o bórrala con Ctrl-U) antes de escribir otra.")
    }

    static func banner(for status: StatusMessage) -> String? {
        let target = status.target
        switch target.state {
        case .ready:
            return nil
        case .sessionMissing:
            let command = status.hint ?? "screen -S \(target.session)"
            return String(localized: "En la Mac: \(command)")
        case .ambiguousSession:
            return String(localized: "Hay varias sesiones de screen llamadas \(target.session).")
        case .windowMissing:
            return String(localized: "No existe la ventana \(target.window) de la sesión \(target.session).")
        case .multipleWindows:
            return String(localized: "La sesión \(target.session) tiene varias ventanas; usa una sesión con una sola.")
        case .promptNotIdle:
            return String(localized: "El shell de \(target.session) no está en un prompt vacío: hay texto escrito o una pregunta pendiente.")
        case .foregroundNotShell:
            let program = target.foreground ?? String(localized: "otro programa")
            return String(localized: "Ventana ocupada por \(program).")
        case .screenUnavailable:
            return String(localized: "screen no está disponible en la Mac.")
        case .unrecognized(let value):
            return String(localized: "Estado desconocido en la Mac: \(value).")
        }
    }
}

/// How the bridge connection is shown in the wrapping status row.
struct ConnectionLook {
    let text: String
    let tint: Color
    /// Stable token for UI tests, used in the row's accessibility identifier.
    let token: String
    /// What to do next, when there is something to do.
    var hint: String?

    #if targetEnvironment(simulator)
    static let runCommand = "tonamox-bridge run --simulator"
    #else
    static let runCommand = "tonamox-bridge run --device UDID"
    #endif

    @MainActor
    static func current(for bridge: BridgeServer) -> ConnectionLook {
        switch bridge.connectionState {
        case .connected:
            guard let target = bridge.targetLabel else {
                return ConnectionLook(text: String(localized: "Conectando"), tint: .yellow, token: "connecting")
            }
            return ConnectionLook(text: String(localized: "Mac · \(target)"), tint: .green, token: "connected")
        case .listening:
            if bridge.hasRecentRejection() {
                return ConnectionLook(
                    text: String(localized: "Rechazado (\(bridge.rejectedAttempts))"),
                    tint: .red,
                    token: "rejected",
                    hint: String(localized: "Una Mac no supo el código. Si lo regeneraste, empareja otra vez en la Mac.")
                )
            }
            return ConnectionLook(
                text: String(localized: "Esperando Mac"),
                tint: .gray,
                token: "listening",
                hint: String(localized: "En la Mac: \(runCommand)")
            )
        case .stopped, .failed(.alreadyStarted), .failed(.stopped):
            return ConnectionLook(text: String(localized: "Detenido"), tint: .gray, token: "stopped")
        case .failed(.portInUse(let port)):
            return ConnectionLook(text: String(localized: "Error: puerto \(port) en uso"), tint: .red, token: "failed")
        case .failed(.failed):
            return ConnectionLook(
                text: String(localized: "Error al escuchar en 127.0.0.1:\(BridgeConstants.defaultPort)"),
                tint: .red,
                token: "failed"
            )
        }
    }
}

struct ConnectionStatusRow: View {
    @ObservedObject var bridge: BridgeServer

    var body: some View {
        let look = ConnectionLook.current(for: bridge)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle()
                .fill(look.tint)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: look.text)
                    .font(.footnote.weight(.semibold))
                if let hint = look.hint {
                    Text(verbatim: hint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("terminal.connection.\(look.token)")
            Spacer(minLength: 0)
            if case .failed = bridge.connectionState {
                Button("Reintentar") { bridge.start() }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("terminal.connection.retry")
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
    }
}

/// A growing UITextView without autocorrection or smart punctuation: curly quotes would make a command unusable.
/// Return inserts a line break; the composer's send button submits. Grows to `maxLines`, then scrolls.
struct CommandInputField: UIViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let isEnabled: Bool
    var maxLines = 6

    func makeCoordinator() -> Coordinator {
        Coordinator(owner: self)
    }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView(frame: .zero)
        view.backgroundColor = .clear
        view.autocorrectionType = .no
        view.autocapitalizationType = .none
        view.spellCheckingType = .no
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.smartInsertDeleteType = .no
        view.accessibilityIdentifier = "terminal.input"
        view.accessibilityLabel = placeholder
        view.font = .preferredFont(forTextStyle: .body)
        view.textColor = .label
        view.adjustsFontForContentSizeCategory = true
        view.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        view.textContainer.lineFragmentPadding = 0
        view.isScrollEnabled = false
        view.delegate = context.coordinator
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.owner = self
        if view.text != text { view.text = text }
        // Set only on change: every streamed update did it, and Pinyin then offered single syllables.
        guard view.isEditable != isEnabled else { return }
        view.isEditable = isEnabled
        view.textColor = isEnabled ? .label : .secondaryLabel
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: UITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? view.bounds.width
        guard width > 0 else { return nil }
        let fitting = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let lineHeight = view.font?.lineHeight ?? 20
        let cap = lineHeight * CGFloat(maxLines) + view.textContainerInset.top + view.textContainerInset.bottom
        let scrolls = fitting > cap
        if view.isScrollEnabled != scrolls {
            // Deferred: toggling scrolling during layout re-enters SwiftUI's size pass.
            DispatchQueue.main.async { view.isScrollEnabled = scrolls }
        }
        return CGSize(width: width, height: min(fitting, cap))
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var owner: CommandInputField

        init(owner: CommandInputField) {
            self.owner = owner
        }

        func textViewDidChange(_ textView: UITextView) {
            owner.text = textView.text
        }
    }
}
