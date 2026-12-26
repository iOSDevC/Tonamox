import Combine
import Foundation
import TerminalBridgeKit
import TonamoxCore
import TonamoxServer
import UIKit
import UniformTypeIdentifiers

/// One bubble. Replies are parsed once, when they end, so candidate IDs stay stable for the write states.
///
/// Saved history (`TerminalHistoryMapping.swift`), field by field; re-check whenever a field is added:
/// saved: `role`, `text`, `createdAt`, `reasoning`, `pasteDetail`, `isError`, `spokenText`, `webOrigin`,
/// `remoteUsage`, `sentInClear`, `possiblyTruncated` (as a flag), `captureLines`, `image` and `hadUnsavedImage`
/// (together as the `hadImage` flag only);
/// re-derived on load: `id`, `segments`, `replyOrdinal`, `candidateIndex`;
/// never saved: `testQuestionID`, `testGrade`, `testGeneration` (Test Mode turns are not saved), image bytes,
/// `resumeSource` (a restored reply offers no «Continuar»), `taskID` (a restored task has no steps to show).
struct TerminalEntry: Identifiable {
    enum Author {
        case user
        case assistant
        case notice
        /// Lines the app generated (read-back, cleanup); rendered and guarded like a reply's lines.
        case capture
    }

    /// What a "Pegar salida" turn sent: the bubble shows the size and, on request, the exact prompt.
    struct PastedTurn {
        /// "Salida pegada" or where a network output came from.
        var title = String(localized: "Salida pegada")
        let byteCount: Int
        var prompt: String
        /// The prompt names the last captured command.
        var includesCommand = false
    }

    let id = UUID()
    let role: Author
    let text: String
    var segments: [ReplySegment] = []
    /// Position among assistant replies; part of the accessibility identifiers.
    var replyOrdinal = 0
    /// Position of each candidate inside this reply.
    var candidateIndex: [UUID: Int] = [:]
    /// The last line of a reply that ends inside an unclosed block may be cut mid-command.
    var possiblyTruncated: Set<UUID> = []
    /// An error notice, or a reply that failed part-way: its text stays, but no later message remembers it.
    var isError = false
    var pasteDetail: PastedTurn?
    /// The reply's leading reasoning; `text` and `segments` hold the answer only.
    var reasoning: ReplyReasoning?
    /// Set on a Test Mode prompt and on its reply.
    var testQuestionID: Int?
    /// Display only: nothing reads it to send, copy or type.
    var testGrade: TestModeGrade?
    /// The Test Mode generation that recorded `testGrade`; nil when the session ignored it, so no override applies.
    var testGeneration: Int?
    /// The image sent with a user turn; in memory only, like the rest of the transcript.
    var image: ChatAttachment?
    /// VoiceOver text when `text` is a compact line (the web search label).
    var spokenText: String?
    /// Set when the turn put web results in the prompt, or a paste turn inherited it; every command of a marked
    /// reply asks before any channel sends it.
    var webOrigin: WebTurnMark?
    /// What a Claude or Venice reply consumed, shown as one caption inside its bubble.
    var remoteUsage: RemoteUsageCaption?
    /// Display only, never part of a prompt: the turn went in clear to a model that offers end-to-end encryption.
    var sentInClear = false
    var createdAt = Date.now
    /// A capture turn's lines; `text` is only its caption.
    var captureLines: [String]?
    /// A restored turn that carried an image; the bytes are never saved.
    var hadUnsavedImage = false

    /// What «Continuar» sends for a local reply the background cut off.
    struct CutTurn {
        /// The prompt the cut turn sent, web results included.
        let question: String
        let partialAnswer: String
        /// The model that was cut; «Continuar» goes only to it.
        let choiceID: String
    }

    var resumeSource: CutTurn?
    /// The task this entry ended, a key of `ChatSession.taskReports`.
    var taskID: UUID?

    /// Its row has a text that VoiceOver can focus as a whole; the others are containers.
    var isSingleElement: Bool {
        switch role {
        case .user: pasteDetail == nil
        case .notice: true
        case .assistant, .capture: false
        }
    }
}

/// Each prompt goes alone to the engine unless «Recordar la conversación» applies (``ConversationMemory``). Persistent
/// conversations are saved on the device as text (``TerminalHistoryStore``); a temporary one never is.
final class TerminalChatViewModel: ObservableObject {
    /// The open conversation; replaced whole on new, open or temporary.
    @Published private(set) var conversation = ChatSession()
    private(set) var entries: [TerminalEntry] {
        get { conversation.entries }
        set {
            conversation.entries = newValue
            conversation.needsSave = true
        }
    }
    /// The drawer's rows; nil until first listed.
    @Published private(set) var drawerListing: HistoryListing?
    /// Why the open conversation is not saved, or why a saved one did not open; shown under the composer.
    @Published private(set) var historyStatus: String?
    /// Nil when Application Support cannot be resolved; then nothing is saved.
    private let historyStore: TerminalHistoryStore?
    /// Store calls run one after another, so an older snapshot never lands after a newer one.
    private var historyWork: Task<Void, Never>?
    private var openGate = ConversationOpenGate()
    /// Published for its question, asked before a conversation whose save was refused is left.
    @Published private var leaveGate = ConversationLeaveGate<ChatSession>()
    /// Tickets of a conversation that was left; the web server cancels them and drops their outputs.
    var ticketsAbandoned: ((Set<UUID>) -> Void)?
    /// The answer part of the reply being streamed; the reasoning goes to `streamingReasoning`.
    @Published private(set) var streamingText = ""
    @Published private(set) var streamingReasoning: ReplyReasoning?
    @Published private(set) var progress = ""
    @Published private(set) var isBusy = false {
        // A turn that started keeps its conversation on screen.
        didSet { if isBusy { leaveGate.cancel() } }
    }
    /// The capability battery holds the model: the chat sends nothing until it ends.
    @Published private(set) var isRunningCapabilityTests = false
    private(set) var commandStates: [UUID: CommandSendState] {
        get { conversation.stores.commandStates }
        set { conversation.stores.commandStates = newValue }
    }
    private(set) var keyboardStates: [UUID: KeyboardSendState] {
        get { conversation.stores.keyboardStates }
        set { conversation.stores.keyboardStates = newValue }
    }
    private(set) var clipboardStates: [UUID: ClipboardCopyState] {
        get { conversation.stores.clipboardStates }
        set { conversation.stores.clipboardStates = newValue }
    }
    /// Capture wrappers by candidate id; set only while every channel of the line is idle.
    private(set) var captures: [UUID: CaptureLines] {
        get { conversation.stores.captures }
        set { conversation.stores.captures = newValue }
    }
    private(set) var captureRefusals: [UUID: String] {
        get { conversation.stores.captureRefusals }
        set { conversation.stores.captureRefusals = newValue }
    }
    /// Captured lines a channel finished sending, oldest first. Session only, never on disk.
    private(set) var capturedHistory: [CaptureLines] {
        get { conversation.stores.capturedHistory }
        set { conversation.stores.capturedHistory = newValue }
    }
    /// The image the next typed turn sends; one per turn, replaced by a newer one.
    private(set) var pendingImage: ChatAttachment? {
        get { conversation.pendingImage }
        set { conversation.pendingImage = newValue }
    }
    private(set) var isPreparingImage: Bool {
        get { conversation.isPreparingImage }
        set { conversation.isPreparingImage = newValue }
    }
    private var attachmentTask: Task<Void, Never>?
    /// Sanitised paste waiting in the preview; nothing reaches the model until the user sends it.
    private(set) var pendingPaste: PastedOutput? {
        get { conversation.stores.pendingPaste }
        set { conversation.stores.pendingPaste = newValue }
    }
    /// Where `pendingPaste` came from; a network output carries its provenance into the preview.
    private(set) var pendingPasteSource: PasteSource {
        get { conversation.pendingPasteSource }
        set { conversation.pendingPasteSource = newValue }
    }
    var pendingPasteWindow: Int { conversation.pendingPasteWindow }
    /// Network suffixes by candidate id; changed only while every channel of the line is idle, like a capture.
    private(set) var networkLines: [UUID: NetworkOutputLine] {
        get { conversation.stores.networkLines }
        set { conversation.stores.networkLines = newValue }
    }
    private(set) var networkRefusals: [UUID: String] {
        get { conversation.stores.networkRefusals }
        set { conversation.stores.networkRefusals = newValue }
    }
    private(set) var networkPhases: [UUID: NetworkTicketPhase] {
        get { conversation.stores.networkPhases }
        set { conversation.stores.networkPhases = newValue }
    }
    /// Lines whose ticket is being made: their capture and network toggles wait.
    private(set) var networkPending: Set<UUID> {
        get { conversation.stores.networkPending }
        set { conversation.stores.networkPending = newValue }
    }
    /// Tickets the server refused another post for; flags the line and the preview of its output.
    private var refusedTickets: Set<UUID> {
        get { conversation.stores.refusedTickets }
        set { conversation.stores.refusedTickets = newValue }
    }
    /// Made with the paste, so the preview shows the exact prompt that "Enviar al modelo" sends.
    private var pendingPasteNonce: String? {
        get { conversation.stores.pendingPasteNonce }
        set { conversation.stores.pendingPasteNonce = newValue }
    }
    /// A paste turn waiting for the preview sheet to finish dismissing, so a consent sheet can present.
    private var queuedPasteTurn: (prompt: String, entry: TerminalEntry)? {
        get { conversation.queuedPasteTurn }
        set { conversation.queuedPasteTurn = newValue }
    }
    /// Lines whose helper failure was the app's own refusal before anything reached the Mac.
    private var helperRefusedLocally: Set<UUID> {
        get { conversation.stores.helperRefusedLocally }
        set { conversation.stores.helperRefusedLocally = newValue }
    }
    /// The keyboard activation in which the Option-as-Meta notice was accepted.
    @Published private(set) var optionNoticeActivation: Int?
    @Published private(set) var catalog = CatalogListing()
    @Published var selectedChoiceID: String? {
        didSet {
            testSession.switchModel(to: selectedChoiceID)
            conversation.memory.switchModel(to: selectedChoiceID)
            refreshReasoningCapability()
            refreshMemorySupport()
        }
    }
    /// «Recordar la conversación», for every conversation; kept in UserDefaults.
    @Published var remembersConversation = ConversationMemory.isStoredOn(in: .standard) {
        didSet {
            UserDefaults.standard.set(remembersConversation, forKey: ConversationMemory.defaultsKey)
            if !remembersConversation { conversation.memory.reset() }
        }
    }
    /// Whether the selected model can take earlier turns; nil without one.
    @Published private(set) var memorySupport: ConversationMemorySupport?
    /// The selected model has a larger «Contexto» to choose.
    private var canEnlargeContext = false
    /// The selected model's reasoning controls; `.unknown` (no chip, nothing sent) until its template is probed.
    @Published private(set) var reasoningCapability: ReasoningCapability = .unknown
    private var capabilityLookup: Task<Void, Never>?
    @Published var isTestModeOn = false
    /// Questions left and the score for the selected model; in memory, started over on a model change.
    @Published private(set) var testSession = TestModeSession()

    private struct TestSettlement {
        let id: Int
        let grade: TestModeGrade
        let generation: Int?
    }

    private enum StopCause: Equatable {
        case user
        case background
        /// `isManual`: the app ran the handler itself.
        case memory(isManual: Bool)

        var ending: ChatTurnEnding.Stop {
            switch self {
            case .user: .user
            case .background, .memory: .interruption
            }
        }

        /// Neither the user nor a failure ended the turn, so it can go on from the cut.
        var isByApp: Bool { self != .user }
    }

    /// A conversation as it was when its save was asked for; another may be open when the save runs.
    private struct UnsavedCopy {
        let contents: HistoryConversation
        let persistence: ChatPersistence
    }

    private struct PreviewKey: Hashable {
        let line: UUID
        /// The outgoing text, so a plan built for the unwrapped line is never reused for the wrapped one.
        let text: String
        let layout: HostKeyboardLayoutID
    }

    private struct OutgoingKey: Hashable {
        let line: UUID
        let capture: CaptureID?
        let ticket: UUID?
    }

    enum PasteSource {
        case clipboard
        case network(NetworkPaste, ticketID: UUID)
    }

    /// Not published: filled while rendering, and a plan depends only on the text and the layout.
    private var previewCache: [PreviewKey: Result<KeyboardTypingPlan, KeyboardTypingRefusal>] = [:]
    /// Not published: rows re-render on every streamed chunk, and a line's result depends only on its capture.
    private var outgoingCache: [OutgoingKey: Result<OutgoingLine, OutgoingLineRefusal>] = [:]
    private var work: Task<Void, Never>?
    private var activeEngine: (any ReplyEngine)?
    private var pendingStop: StopCause?
    /// The running turn's engine loads or decodes a model on disk.
    private(set) var isUsingModelOnDisk = false
    private var replyCount: Int {
        get { conversation.replyCount }
        set { conversation.replyCount = newValue }
    }
    /// The Test Mode question of the running turn and the model it was sent to.
    private var activeTestQuestion: (id: Int, modelID: String)?
    /// The running turn's web mark, copied onto its reply. With memory it is not the user entry's: it covers the
    /// remembered turns, every candidate until the engine picks.
    private var activeWebOrigin: WebTurnMark?
    var streamingFromWebTurn: Bool { activeWebOrigin != nil }
    private var splitter = ReasoningSplitter()
    private var reasoningID = UUID()
    /// A leading block can only start with the first chunk, so that is where the reasoning time starts.
    private var reasoningStart: ContinuousClock.Instant?
    private var reasoningEnd: ContinuousClock.Instant?
    let taskMode = TaskModeController()
    private var announcements = TurnAnnouncements()
    /// Shared with the web server: one decode at a time on the loaded model.
    private let turnstile: GenerationTurnstile

    /// Called after a turn on an on-disk model, which may have replaced the web server's copy; set by the app.
    var onDiskModelUsed: (@MainActor () -> Void)?

    init(turnstile: GenerationTurnstile) {
        self.turnstile = turnstile
        historyStore = try? TerminalHistoryStore(directory: TerminalHistoryStore.defaultDirectory())
    }

    var selectedChoice: ModelChoice? {
        catalog.selectable.first { $0.id == selectedChoiceID }
    }

    // MARK: Models

    func refreshCatalog() {
        RemoteTargets.saveCloudPermission()
        catalog = LocalModelCatalog.listing().applyingImportedNames()
        if selectedChoice == nil {
            selectedChoiceID = catalog.defaultSelectable.first?.id
        }
        // A remote model change arrives here too, and changes the capability without changing the selection.
        refreshReasoningCapability()
        refreshMemorySupport()
        LocalModelCatalog.checkAppleModelIfNeeded { [weak self] in self?.refreshCatalog() }
        // Deleting a model unloads it on its own.
        ExpertCacheMarkStore().clearIfNothingLoaded()
    }

    func refreshReasoningCapability() {
        capabilityLookup?.cancel()
        capabilityLookup = nil
        guard let choice = selectedChoice else {
            reasoningCapability = .unknown
            return
        }
        if let cached = ReasoningControls.cachedCapability(for: choice) {
            reasoningCapability = cached
            return
        }
        reasoningCapability = .unknown
        capabilityLookup = Task { [weak self] in
            let found = await ReasoningControls.capabilityProbingInBackground(for: choice)
            guard let self, !Task.isCancelled, self.selectedChoiceID == choice.id else { return }
            self.reasoningCapability = found
        }
    }

    // MARK: Conversations

    /// Switching waits for the reply and the battery, like Downloads.
    var canSwitchConversation: Bool {
        !isBusy && !isRunningCapabilityTests
    }

    /// A temporary chat writes no export file.
    var allowsExport: Bool {
        conversation.persistenceKind.allowsExport
    }

    /// The composer note: a save refusal first, then the reminder that a restored chat is not context.
    var composerNote: String? {
        let isAlone = ConversationMemory.showsSingleTurnNote(isRestored: conversation.isRestored,
                                                             nextMessageRemembers: nextMessageRemembers)
        return historyStatus ?? (isAlone ? TerminalHistoryText.singleTurnNote : nil)
    }

    private var nextMessageRemembers: Bool {
        ConversationMemory.applies(stored: remembersConversation, support: memorySupport,
                                   hasImage: pendingImage != nil, isTestQuestion: false,
                                   isTask: taskMode.isOn && taskChipBlock == nil)
    }

    private func refreshMemorySupport() {
        let choice = selectedChoice
        canEnlargeContext = choice?.contextOptions?.hasLargerOption == true
        memorySupport = choice?.memorySupport
    }

    /// The line about what the last message carried, for a transcript shown from `firstShown`.
    func memoryLine(firstShown: Int) -> ConversationMemoryLine? {
        conversation.memory.line(for: selectedChoiceID, entryIDs: entries.map(\.id), firstShown: firstShown,
                                 canEnlargeContext: canEnlargeContext)
    }

    func startNewConversation(temporary: Bool = false) {
        guard canSwitchConversation else { return }
        openGate.cancel()
        leaveConversation(for: ChatSession(isTemporary: temporary))
    }

    func openConversation(_ id: UUID) {
        guard canSwitchConversation, id != conversation.id else { return }
        leaveGate.cancel()
        let token = openGate.begin(id)
        withHistoryStore { store in
            let outcome = await store.load(id)
            let isLatest = self.openGate.claim(token)
            if case .loaded(let saved) = outcome, isLatest, self.canSwitchConversation {
                self.leaveConversation(for: ChatSession(restoring: saved))
            } else if case .unreadable(let reason) = outcome, isLatest {
                self.historyStatus = TerminalHistoryText.openFailed(reason)
            }
            self.drawerListing = try? await store.listing()
        }
    }

    /// Deleting the open conversation also clears it from the screen, without saving it again.
    func deleteConversation(_ id: UUID) {
        if id == conversation.id {
            guard canSwitchConversation else { return }
            replaceConversation(with: ChatSession())
        }
        openGate.cancel(ifOpening: id)
        if leaveGate.pendingDestination?.id == id { leaveGate.cancel() }
        withHistoryStore { store in
            try? await store.delete(id)
            self.drawerListing = try? await store.listing()
        }
    }

    /// The open chat has no saved copy, so «Borrar todo» loses it without counting it.
    var deletingAllLosesOpenChat: Bool {
        let savable = conversation.savable
        return ConversationDrawerRules.deletingAllLosesOpenChat(
            listing: drawerListing, openID: conversation.id, persistence: savable.persistence,
            hasPrompt: savable.hasPrompt)
    }

    /// Unreadable and newer files go too. A temporary chat is not in the history and stays open.
    func deleteAllHistory() {
        if !conversation.isTemporary {
            guard canSwitchConversation else { return }
            replaceConversation(with: ChatSession())
        }
        openGate.cancel()
        leaveGate.cancel()
        withHistoryStore { store in
            try? await store.deleteAll()
            self.drawerListing = try? await store.listing()
        }
    }

    func refreshHistory() {
        withHistoryStore { store in
            self.drawerListing = try? await store.listing()
        }
    }

    // MARK: Leaving a conversation

    typealias UnsavedQuestion = ConversationLeaveGate<ChatSession>.UnsavedQuestion

    /// Asked before the turns of a refused save are dropped; nil while nothing is asked.
    var leaveQuestion: UnsavedQuestion? { leaveGate.openQuestion }

    /// A leave is saving or asking.
    var isLeavingConversation: Bool { leaveGate.pendingDestination != nil }

    func answerUnsaved(_ question: UnsavedQuestion, with choice: ConversationLeaveGate<ChatSession>.Choice) {
        runLeaveStep(leaveGate.answer(question, with: choice))
    }

    /// The only way to another conversation except deleting the open one.
    private func leaveConversation(for next: ChatSession) {
        let savable = conversation.savable
        runLeaveStep(leaveGate.begin(next, persistence: savable.persistence, hasPrompt: savable.hasPrompt))
    }

    private func runLeaveStep(_ step: ConversationLeaveGate<ChatSession>.Step) {
        switch step {
        case .switchTo(let next): replaceConversation(with: next)
        case .save(let token): saveBeforeLeaving(token)
        case .none: break
        }
    }

    /// Looks for unsaved turns only after the saves already queued, whose refusal is not known before.
    private func saveBeforeLeaving(_ token: Int) {
        guard historyStore != nil else {
            runLeaveStep(leaveGate.saveEnded(token, outcome: .blocked(.writeFailed), hasNewTurns: false))
            return
        }
        withHistoryStore { store in
            var outcome: HistorySaveOutcome?
            if let copy = self.takeUnsavedCopy() { outcome = await self.write(copy, to: store) }
            guard self.canSwitchConversation else { return self.leaveGate.cancel() }
            self.runLeaveStep(self.leaveGate.saveEnded(token, outcome: outcome,
                                                       hasNewTurns: self.conversation.needsSave))
        }
    }

    // MARK: Saving

    /// Called when a turn starts and when it ends, and on `.inactive`. A refused save keeps the in-memory copy and is
    /// retried by the next call. While a leave is saving, it takes the turns itself.
    func saveConversation() {
        guard !leaveGate.isSaving, let copy = takeUnsavedCopy() else { return }
        withHistoryStore { store in _ = await self.write(copy, to: store) }
    }

    /// Nil when nothing changed, and for temporary and test-only chats: their transcript is not even mapped.
    private func takeUnsavedCopy() -> UnsavedCopy? {
        guard conversation.needsSave else { return nil }
        conversation.needsSave = false
        return conversation.snapshot(modelName: selectedChoice?.title, now: .now).map {
            UnsavedCopy(contents: $0, persistence: conversation.persistenceKind)
        }
    }

    private func write(_ copy: UnsavedCopy, to store: TerminalHistoryStore) async -> HistorySaveOutcome {
        let outcome = await store.save(copy.contents, persistence: copy.persistence)
        if case .saved = outcome { drawerListing = try? await store.listing() }
        guard conversation.id == copy.contents.id else { return outcome }
        switch outcome {
        case .saved:
            historyStatus = nil
        case .skipped:
            break
        case .blocked(let reason):
            conversation.needsSave = true
            historyStatus = TerminalHistoryText.blocked(reason)
        }
        return outcome
    }

    private func withHistoryStore(_ operation: @escaping @MainActor (TerminalHistoryStore) async -> Void) {
        guard let historyStore else { return }
        let previous = historyWork
        historyWork = Task {
            await previous?.value
            await operation(historyStore)
        }
    }

    /// The whole per-conversation state goes at once: entries, stores, pending image and paste. The image
    /// still being prepared is cancelled, line caches are dropped, and the left conversation's tickets are cancelled
    /// so a late output is never pasted here. It saves nothing: ``leaveConversation(for:)`` settles that first.
    private func replaceConversation(with next: ChatSession) {
        let left = conversation
        openGate.cancel()
        leaveGate.cancel()
        attachmentTask?.cancel()
        attachmentTask = nil
        previewCache = [:]
        outgoingCache = [:]
        conversation = next
        historyStatus = nil
        // Test Mode answers given in a temporary chat are temporary too: no later export can write them.
        if left.isTemporary, left.entries.contains(where: { $0.testQuestionID != nil }) { testSession.reset() }
        let tickets = left.stores.ticketIDs
        if !tickets.isEmpty { ticketsAbandoned?(tickets) }
    }

    // MARK: Sending

    /// With an image attached, an empty prompt sends ``ChatImageText/defaultQuestion``.
    func send(_ prompt: String) {
        var trimmed = TypedText.prepared(prompt)
        guard !isBusy, !isRunningCapabilityTests, selectedChoice != nil else { return }
        if let pendingImage {
            if let imageRefusal {
                appendNotice(imageRefusal, isError: true)
                announce(.failed(imageRefusal, leftText: false))
                return
            }
            if trimmed.isEmpty { trimmed = ChatImageText.defaultQuestion }
            var entry = TerminalEntry(role: .user, text: trimmed)
            entry.image = pendingImage
            if start(prompt: trimmed, userEntry: entry) { self.pendingImage = nil }
            return
        }
        guard !trimmed.isEmpty else { return }
        let entry = TerminalEntry(role: .user, text: trimmed)
        if taskMode.isOn, taskChipBlock == nil {
            startTask(.draftAndReview, question: trimmed, userEntry: entry)
        } else if searchesWeb {
            startWithWebSearch(question: trimmed, userEntry: entry)
        } else {
            start(prompt: trimmed, userEntry: entry)
        }
    }

    // MARK: Tasks

    var taskChipBlock: TaskChatText.ChipBlock? {
        TaskStartRule.chipBlock(hasImage: pendingImage != nil, isTestMode: isTestModeOn,
                                isCapabilityRun: isRunningCapabilityTests)
    }

    /// Why the typed question cannot start the task the chip asks for; nil when it can or no task would run.
    func taskRefusal(for question: String) -> String? {
        guard taskMode.isOn, taskChipBlock == nil else { return nil }
        return TaskModeController.refusal(for: TypedText.prepared(question), choice: selectedChoice)
    }

    /// The same for a paste, which never carries the attached image.
    func pasteTaskRefusal(for question: String) -> String? {
        guard runsPasteAsTask else { return nil }
        return TaskModeController.refusal(for: TypedText.prepared(question), choice: selectedChoice)
    }

    /// Under the field: why Send is off or the task cannot start, then the chat's own note.
    func composerNote(for question: String) -> String? {
        TaskStartRule.composerNote(isTestingModel: isRunningCapabilityTests, refusal: taskRefusal(for: question),
                                   note: composerNote)
    }

    var runsPasteAsTask: Bool { taskMode.isOn && !isTestModeOn && !isRunningCapabilityTests }

    /// Runs a task. One that cannot start says why and never becomes a normal turn.
    private func startTask(_ plan: TaskChatText.Template, question: String, paste: TaskPaste? = nil,
                           userEntry: TerminalEntry) {
        guard !isBusy, !isRunningCapabilityTests, let choice = selectedChoice else { return }
        entries.append(userEntry)
        if let refusal = TaskModeController.refusal(for: question, choice: choice) {
            appendNotice(refusal, isError: true)
            announce(.failed(refusal, leftText: false), for: .task)
            return
        }
        activeWebOrigin = userEntry.webOrigin
        _ = conversation.memory.begin(userEntry.id, modelID: choice.id, entries: nil)
        isBusy = true
        isUsingModelOnDisk = choice.holdsModelMemory
        pendingStop = nil
        resetSplit()
        saveConversation()
        let request = TaskRequest(plan: plan, question: question, paste: paste, choice: choice,
                                  window: paste?.window ?? TaskModeController.window(for: choice),
                                  usesResponseCache: !conversation.isTemporary)
        work = Task {
            let outcome = await taskMode.run(request, turnstile: turnstile) { [weak self] in self?.progress = $0 }
            if let sent = outcome.shortenedPaste, let index = entries.firstIndex(where: { $0.id == userEntry.id }) {
                entries[index].pasteDetail?.prompt = sent
            }
            finishTask(outcome)
            if case .onDisk = choice.kind { onDiskModelUsed?() }
            isBusy = false
            isUsingModelOnDisk = false
            progress = ""
            work = nil
            activeWebOrigin = nil
            saveConversation()
        }
    }

    private func finishTask(_ outcome: TaskTurnOutcome) {
        conversation.taskReports[outcome.id] = outcome.report
        let settled = outcome.accountings.compactMap { ProviderAccountStore.shared.settle($0) }
        let usage = settled.compactMap(\.caption).last
        let written = outcome.report.result.answer
        let answer = TaskAnswer.bubbleText(written?.text ?? "", writtenBy: written?.stepID?.rawValue)
        finishReply(answer, reasoning: nil, usage: usage, sentInClear: outcome.sentInClear, taskID: outcome.id)
        for notice in settled.compactMap(\.lowBalanceNotice) { appendNotice(notice, isError: false) }
        appendNotice(outcome.notice, isError: false, taskID: answer.isEmpty ? outcome.id : nil)
        var stop: StopCause?
        if case .stopped = outcome.report.result.ending {
            let cause = pendingStop ?? (outcome.wasInterrupted ? .background : .user)
            appendNotice(Self.notice(for: cause), isError: false)
            stop = cause
        }
        if let failure = outcome.failure { appendNotice(failure, isError: true) }
        announce(ChatTurnEnding(answer: answer, stop: stop?.ending, failure: outcome.failure), for: .task)
    }

    // MARK: Web search

    /// The saved toggle, only while a source exists (read now, so a deleted key turns it off); this path only serves
    /// typed text turns.
    private var searchesWeb: Bool {
        let stored = UserDefaults.standard.bool(forKey: WebSearchChatPolicy.defaultsKey)
        // Checked before the keychain read, so a turn with the toggle off never touches the keychain.
        guard stored, WebSearchChatPolicy.isEligible(isTestQuestion: false, isPaste: false, hasImage: false,
                                                     isBattery: isRunningCapabilityTests) else { return false }
        return WebSearchChatPolicy.isEffective(stored: stored, sourceAvailable: ChatWebSearchSources.kind() != nil,
                                               modelBlocksSearch: webSearchBlockedByModel)
    }

    /// The selected model has its safety filters removed (catalogue flag or name heuristic, remote model ids too).
    var webSearchBlockedByModel: Bool {
        guard let choice = selectedChoice else { return false }
        return WebSearchChatPolicy.modelBlocksSearch(safetyFiltersRemoved: choice.safetyFiltersRemoved,
                                                     remoteModelID: Self.remoteModelID(of: choice))
    }

    private static func remoteModelID(of choice: ModelChoice) -> String? {
        guard case .remote(let kind) = choice.kind else { return nil }
        switch kind {
        case .preset(let id): return RemoteTargets.modelID(for: ProviderPreset.preset(id))
        case .compatibleServer: return RemoteTargets.serverConfig()?.modelID
        }
    }

    /// Asks for the search on the consent sheet, then answers with or without the results. They go in the user
    /// message only; the turn's system prompt is never touched.
    private func startWithWebSearch(question: String, userEntry: TerminalEntry) {
        guard !isBusy, !isRunningCapabilityTests, let choice = selectedChoice else { return }
        guard let source = ChatWebSearchSources.available() else {
            start(prompt: question, userEntry: userEntry)
            return
        }
        let searchedFor = selectedChoiceID
        entries.append(userEntry)
        isBusy = true
        isUsingModelOnDisk = choice.holdsModelMemory
        pendingStop = nil
        progress = WebSearchChatText.progress
        saveConversation()
        let configuration = WebSearchConfiguration(source: source, approver: WebSearchConsentGate.shared,
                                                   limits: .chatTurn)
        work = Task {
            let result = await WebSearchTurn.run(enabled: true, query: question, title: "Chat",
                                                 configuration: configuration)
            let failure = await (source as? BraveChatSearchSource)?.failureNote.last
            let stopped = Task.isCancelled || self.pendingStop != nil
            let mark = Self.webMark(result, question: question)
            let blocked = self.webSearchBlockedByModel
            let refused = !stopped && mark != nil && !WebSearchChatPolicy.mayAnswerWithResults(
                startedWith: searchedFor, current: self.selectedChoiceID, modelBlocksSearch: blocked)
            let prompt = self.applyWebSearch(result, failure: failure, question: question,
                                             stopped: stopped || refused)
            var answered = userEntry
            answered.webOrigin = stopped || refused ? nil : mark
            if let index = self.entries.firstIndex(where: { $0.id == userEntry.id }) {
                self.entries[index].webOrigin = answered.webOrigin
            }
            self.isBusy = false
            self.isUsingModelOnDisk = false
            self.progress = ""
            self.work = nil
            if stopped {
                let cause = self.pendingStop ?? .user
                self.appendNotice(Self.notice(for: cause), isError: false)
                self.announce(ChatTurnEnding(answer: "", stop: cause.ending, failure: nil))
                self.pendingStop = nil
                self.saveConversation()
                return
            }
            if refused {
                let reason = blocked ? WebSearchChatText.uncensoredModelOff
                    : WebSearchChatText.modelChangedDuringSearch
                self.appendNotice(reason, isError: false)
                self.announce(.failed(reason, leftText: false))
                self.saveConversation()
                return
            }
            self.start(prompt: prompt, userEntry: answered, appendsEntry: false)
        }
    }

    /// Only a turn whose prompt holds results is marked: a declined, failed or empty search adds nothing.
    static func webMark(_ result: WebSearchTurnResult, question: String) -> WebTurnMark? {
        guard case .searched(.results(let digest), _) = result else { return nil }
        let shown = digest.shownResults.enumerated().map { index, result in
            WebTurnMark.Result(number: index + 1, host: result.url.host() ?? "", url: result.url.absoluteString)
        }
        return WebTurnMark(results: shown, question: question)
    }

    /// Notes in the transcript what was sent and used, and returns the prompt for the turn.
    private func applyWebSearch(_ result: WebSearchTurnResult, failure: BraveSearchFailure?, question: String,
                                stopped: Bool) -> String {
        guard case .searched(let outcome, let entry) = result else { return question }
        if let entry {
            let digest: WebSearchDigest?
            if case .results(let found) = outcome { digest = found } else { digest = nil }
            appendWebSearchLabel(entry: entry, digest: digest, wasUsed: !stopped)
        }
        guard !stopped else { return question }
        switch outcome {
        case .results(let digest):
            return WebSearchChatPolicy.prompt(question: question, untrustedResults: digest.rendered)
        case .notApproved:
            appendNotice(WebSearchChatText.notApproved, isError: false)
        case .emptyQuery:
            appendNotice(WebSearchChatText.noQuery, isError: false)
        case .failed(let reason):
            appendNotice(WebSearchChatText.failed(reason: failure?.text(spanish: reason) ?? reason),
                         isError: false)
        }
        return question
    }

    private func appendWebSearchLabel(entry: WebSearchLogEntry, digest: WebSearchDigest?, wasUsed: Bool) {
        let summary = WebSearchSentSummary(
            query: entry.query, sourceName: entry.sourceName, isSimulated: ChatWebSearchSources.isSimulated(sourceName: entry.sourceName),
            pagesFetched: entry.pagesFetched, pagesRequested: entry.pagesRequested,
            singlePageSource: entry.singlePageSource, resultCount: digest?.shownResults.count ?? 0,
            totalResults: digest?.results.count, hosts: digest?.shownResults.compactMap { $0.url.host() } ?? [],
            wasUsed: wasUsed)
        var notice = TerminalEntry(role: .notice, text: WebSearchChatText.sentLabel(summary))
        notice.spokenText = WebSearchChatText.sentAccessibilityLabel(summary)
        entries.append(notice)
    }

    // MARK: Images

    /// Why the selected engine cannot take an image; nil when it can.
    var imageRefusal: String? {
        guard conversation.persistenceKind.allowsImageAttach else { return TerminalHistoryText.imageInTemporary }
        return ChatImageSupport.refusal(for: selectedChoice?.imageEngine)
    }

    /// Loads (from the photo picker) and prepares an image as the next turn's; nil data reports it unreadable.
    func attachImage(loading load: @escaping () async -> Data?) {
        prepareAttachment {
            guard let data = await load() else { return nil }
            return await ChatAttachment.prepare(imageData: data)
        }
    }

    func attachPhoto(_ photo: UIImage) {
        prepareAttachment { await ChatAttachment.prepare(photo: photo) }
    }

    func removePendingImage() {
        pendingImage = nil
    }

    /// A newer pick replaces one still being prepared, so the last pick wins rather than the last to finish.
    private func prepareAttachment(_ make: @escaping () async -> ChatAttachment?) {
        guard conversation.persistenceKind.allowsImageAttach else { return }
        attachmentTask?.cancel()
        isPreparingImage = true
        attachmentTask = Task {
            let attachment = await make()
            guard !Task.isCancelled else { return }
            isPreparingImage = false
            guard let attachment else {
                appendNotice(ChatImageText.unreadable, isError: true)
                return
            }
            pendingImage = attachment
        }
    }

    /// Sends a Test Mode question exactly as a typed message; its chip goes away while the turn runs.
    func sendTestQuestion(_ id: Int) {
        guard !isBusy, !isRunningCapabilityTests, let choice = selectedChoice,
              let question = testSession.take(id) else { return }
        var entry = TerminalEntry(role: .user, text: question.prompt)
        entry.testQuestionID = question.id
        if !start(prompt: question.prompt, userEntry: entry) {
            // No turn will answer it: drop the captioned bubble so a resend does not show two.
            entries.removeAll { $0.id == entry.id }
            testSession.putBack(question.id, modelID: choice.id)
        }
    }

    func resetTestQuestions() {
        testSession.reset()
    }

    /// The owner's verdict over a graded reply; it changes the score only, never the grader.
    func applyTestOverride(_ action: TestModeOverrideAction, to entryID: UUID) {
        guard let entry = entries.first(where: { $0.id == entryID }), let id = entry.testQuestionID,
              let generation = entry.testGeneration else { return }
        testSession.apply(action, to: id, generation: generation, reply: entry.text)
    }

    static let testJudgeScope = "testMode"

    /// Questions graded incorrect or «Revisar tú» with no verdict and no second opinion yet. The key carries the
    /// generation, so a judgment that arrives after a reset is dropped.
    var testJudgeSubjects: [(key: String, subject: ClaudeJudgeSubject)] {
        let session = testSession
        return session.judgeableIDs.compactMap { id in
            guard session.secondOpinions[id] == nil, let question = TestModeQuestions.question(id: id),
                  let grade = session.results[id],
                  let subject = ClaudeJudgeSubject(question: question, grade: grade, answer: session.answers[id])
            else { return nil }
            return ("\(session.generation).\(id)", subject)
        }
    }

    /// Kept only while the question still holds the answer that was judged.
    func recordTestSecondOpinion(_ judgment: ClaudeJudgment, key: String, judgedAnswer: String) {
        let parts = key.split(separator: ".")
        guard parts.count == 2, let generation = Int(parts[0]), let id = Int(parts[1]),
              testSession.answers[id]?.answer == judgedAnswer else { return }
        testSession.recordSecondOpinion(judgment, for: id, generation: generation)
    }

    /// False when no turn started.
    @discardableResult
    private func start(prompt: String, userEntry: TerminalEntry, appendsEntry: Bool = true) -> Bool {
        guard !isBusy, !isRunningCapabilityTests, let choice = selectedChoice else { return false }
        if appendsEntry { entries.append(userEntry) }
        let engine: any ReplyEngine
        let sampling = ReplyEngines.chatSampling(for: choice)
        do {
            engine = try ReplyEngines.make(
                for: choice, turnstile: turnstile,
                temperature: sampling.temperature.map(Float.init) ?? ReplyEngines.defaultTemperature,
                topP: sampling.topP.map(Float.init))
        } catch {
            let reason = Self.describe(error)
            appendNotice(reason, isError: true)
            announce(.failed(reason, leftText: false))
            return false
        }
        activeTestQuestion = userEntry.testQuestionID.map { ($0, choice.id) }
        let memory = beginMemory(for: userEntry, choice: choice)
        activeWebOrigin = memory?.request.webOrigin(own: userEntry.webOrigin) ?? userEntry.webOrigin
        isBusy = true
        isUsingModelOnDisk = choice.holdsModelMemory
        pendingStop = nil
        activeEngine = engine
        let turn = ReplyTurn(
            prompt: prompt, pastedOutputBytes: userEntry.pasteDetail?.byteCount,
            includesCapturedCommand: userEntry.pasteDetail?.includesCommand ?? false,
            systemPrompt: userEntry.testQuestionID.flatMap(TestModeQuestions.question(id:))?.systemPrompt,
            image: userEntry.image?.prepared,
            bypassesResponseCache: conversation.isTemporary)
        let isOnDisk = if case .onDisk = choice.kind { true } else { false }
        let isLocal = if case .remote = choice.kind { false } else { true }
        // iOS can close the app during a load or a long reply; the end of the turn saves again.
        saveConversation()
        work = Task {
            await self.run(turn, memory: memory, engine: engine, isLocal: isLocal, choiceID: choice.id)
            if isOnDisk { self.onDiskModelUsed?() }
            self.isBusy = false
            self.isUsingModelOnDisk = false
            self.progress = ""
            self.streamingText = ""
            self.streamingReasoning = nil
            self.activeEngine = nil
            self.work = nil
            self.activeTestQuestion = nil
            self.activeWebOrigin = nil
            // Also after a stop for the background, whose reply is appended after `.inactive` saved.
            self.saveConversation()
        }
        return true
    }

    /// The earlier turns this message may carry; nil when it goes alone, exactly as with the setting off.
    private func beginMemory(for userEntry: TerminalEntry, choice: ModelChoice) -> TurnMemory? {
        let applies = ConversationMemory.applies(
            stored: remembersConversation, support: memorySupport, hasImage: userEntry.image != nil,
            isTestQuestion: userEntry.testQuestionID != nil)
        let request = conversation.memory.begin(userEntry.id, modelID: choice.id,
                                                entries: applies ? entries.map(\.remembered) : nil,
                                                withoutWebTurns: choice.safetyFiltersRemoved)
        guard let request else { return nil }
        return TurnMemory(
            request: request,
            onSelection: { [weak self] selection in
                guard let self, self.conversation.memory.record(selection, for: userEntry.id) else { return }
                self.activeWebOrigin = selection.webOrigin(own: userEntry.webOrigin)
            },
            // The mark stays that of everything sent, so it never depends on the engine's count.
            onKept: { [weak self] in self?.conversation.memory.keepNewest($0, for: userEntry.id) })
    }

    /// False while a chat turn runs or another run holds the gate.
    func beginCapabilityRun() -> Bool {
        guard !isBusy, !isRunningCapabilityTests else { return false }
        isRunningCapabilityTests = true
        return true
    }

    func endCapabilityRun() {
        isRunningCapabilityTests = false
    }

    /// «Continuar» on the newest reply the app cut off, while no turn runs.
    func canContinue(_ entry: TerminalEntry) -> Bool {
        guard entry.resumeSource != nil, let index = entries.firstIndex(where: { $0.id == entry.id }) else {
            return false
        }
        let isLatest = !entries[(index + 1)...].contains { $0.role == .user || $0.role == .assistant }
        return ChatContinuation.isAvailable(
            isLatestReply: isLatest, isBusy: isBusy || isRunningCapabilityTests,
            sameModel: selectedChoiceID == entry.resumeSource?.choiceID)
    }

    /// Sends a turn that asks the model to go on from the cut; the web mark of the cut reply carries over.
    func continueReply(_ entryID: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == entryID }), canContinue(entries[index]),
              let source = entries[index].resumeSource else { return }
        var entry = TerminalEntry(role: .user, text: ChatContinuationText.userLine)
        entry.webOrigin = entries[index].webOrigin
        let prompt = ChatContinuation.prompt(question: source.question, partialAnswer: source.partialAnswer)
        if start(prompt: prompt, userEntry: entry) {
            entries[index].resumeSource = nil
        } else {
            entries.removeAll { $0.id == entry.id }
        }
    }

    /// Stops the load or the generation; the text generated so far stays on screen.
    func stop() {
        cancel(because: .user)
    }

    func interruptForBackground() {
        cancel(because: .background)
    }

    /// A critical memory event: only a turn whose model is about to be unloaded stops.
    func interruptForMemory(isManual: Bool) {
        guard isUsingModelOnDisk, pendingStop == nil else { return }
        cancel(because: .memory(isManual: isManual))
    }

    /// Says that a memory event unloaded the model, or could not. Nothing when the next message would not load one.
    func noteUnloaded(_ text: String) {
        guard selectedChoice?.holdsModelMemory == true else { return }
        guard case .memory = pendingStop, let work else { return appendUnloadNotice(text) }
        // The cut turn says first why it stopped.
        Task {
            await work.value
            appendUnloadNotice(text)
        }
    }

    private func appendUnloadNotice(_ text: String) {
        appendNotice(text, isError: false)
        saveConversation()
    }

    private func cancel(because cause: StopCause) {
        guard isBusy else { return }
        pendingStop = cause
        activeEngine?.cancelLoad()
        taskMode.cancelLoad()
        // Closes a sheet already shown; the session forwards the cancel to a prompt that is not up yet.
        WebSearchConsentGate.shared.declinePending()
        work?.cancel()
    }

    private func run(_ turn: ReplyTurn, memory: TurnMemory?, engine: any ReplyEngine, isLocal: Bool,
                     choiceID: String) async {
        var failure: String?
        // The device-conditions guard also throws GenerationInterrupted, but offers no «Continuar».
        var stoppedByDevice = false
        resetSplit()
        do {
            let stream = try await reply(to: turn, memory: memory, engine: engine)
            progress = ""
            for try await chunk in stream {
                take(chunk)
            }
        } catch let interrupted as GenerationInterrupted {
            if !interrupted.partialText.isEmpty { replaceSplit(with: interrupted.partialText) }
            let isForMemory = interrupted.reason == .memoryPressure
            stoppedByDevice = pendingStop == nil && !isForMemory && interrupted.reason != .appBackgrounded
            pendingStop = pendingStop ?? (isForMemory ? .memory(isManual: false) : .background)
        } catch is CancellationError {
            pendingStop = pendingStop ?? .user
        } catch {
            if Task.isCancelled {
                pendingStop = pendingStop ?? .user
            } else {
                failure = Self.describe(error)
            }
        }
        // Cancelling the consuming task ends the stream without an error.
        if Task.isCancelled, pendingStop == nil { pendingStop = .user }
        let endedInsideReasoning = splitter.isInsideReasoning
        _ = splitter.finish()
        publishSplit(at: .now)
        var reasoning = streamingReasoning
        let endedOnItsOwn = pendingStop == nil && failure == nil
        reasoning?.endedWithoutAnswer = splitter.isReasoningUnterminated && endedOnItsOwn
        reasoning?.wasInterrupted = endedInsideReasoning && !endedOnItsOwn
        reasoning?.wasCut = endedOnItsOwn && engine.lastReplyReasoningCut
        let offersContinue = ChatContinuation.isOffered(
            cutByApp: pendingStop?.isByApp == true && !stoppedByDevice, isLocalEngine: isLocal,
            isTestQuestion: activeTestQuestion != nil, hasImage: turn.image != nil,
            isPaste: turn.pastedOutputBytes != nil)
        let testGrade = settleTestQuestion(
            answer: splitter.answer, reasoningUnfinished: splitter.isReasoningUnterminated, endedOnItsOwn: endedOnItsOwn)
        await engine.finishLastReply()
        let accounting = engine.lastReplyRemoteAccounting.flatMap { ProviderAccountStore.shared.settle($0) }
        let bubbles = entries.count
        finishReply(splitter.answer, reasoning: reasoning, test: testGrade, usage: accounting?.caption,
                    sentInClear: engine.lastReplySentInClear,
                    resumeSource: offersContinue
                        ? .init(question: turn.prompt, partialAnswer: splitter.answer, choiceID: choiceID) : nil,
                    failed: failure != nil)
        let hasBubble = entries.count != bubbles
        // A failed turn that was still billed shows its cost even without a bubble.
        if !hasBubble, let caption = accounting?.caption, accounting?.isBilled == true {
            var notice = TerminalEntry(role: .notice, text: caption.line)
            notice.spokenText = caption.spoken
            entries.append(notice)
        }
        if !hasBubble, engine.lastReplySentInClear {
            var notice = TerminalEntry(role: .notice, text: VenicePlaintextText.turnLabel)
            notice.spokenText = VenicePlaintextText.turnLabelSpoken
            entries.append(notice)
        }
        if let lowBalance = accounting?.lowBalanceNotice { appendNotice(lowBalance, isError: false) }
        if let note = engine.lastReplyLimit?.note { appendNotice(note, isError: false) }
        if endedOnItsOwn, let window = engine.lastReplyFilledWindow {
            let note = ReplyBudget.windowFilledNote(window: window,
                                                    earlierTurns: conversation.memory.carriesEarlierTurns)
            appendNotice(note, isError: false)
        }
        if let pendingStop { appendNotice(Self.notice(for: pendingStop), isError: false) }
        if let failure { appendNotice(failure, isError: true) }
        announce(ChatTurnEnding(answer: splitter.answer, stop: pendingStop?.ending, failure: failure))
    }

    private func reply(to turn: ReplyTurn, memory: TurnMemory?,
                       engine: any ReplyEngine) async throws -> AsyncThrowingStream<String, Error> {
        let onProgress: @MainActor (String) -> Void = { [weak self] message in self?.progress = message }
        guard let memory, let engine = engine as? any RememberingReplyEngine else {
            return try await engine.reply(to: turn, progress: onProgress)
        }
        return try await engine.reply(to: turn, remembering: memory, progress: onProgress)
    }

    /// Once per turn, where it ends; never from ``appendNotice``, which a turn calls several times.
    private func announce(_ ending: ChatTurnEnding, for subject: ChatTurnEnding.Subject = .reply) {
        let isActive = UIApplication.shared.applicationState == .active
        guard let sentence = announcements.ended(ending.announcement(for: subject), isAppActive: isActive) else { return }
        AccessibilityNotification.Announcement(sentence).post()
    }

    /// Says how a turn ended while the app was not in front.
    func returnedToForeground() {
        guard let sentence = announcements.returnedToApp() else { return }
        var spoken = AttributedString(sentence)
        // VoiceOver reads the screen on return and would talk over a normal announcement.
        spoken.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(spoken).post()
    }

    private func resetSplit() {
        splitter = ReasoningSplitter()
        reasoningID = UUID()
        reasoningStart = nil
        reasoningEnd = nil
        streamingText = ""
        streamingReasoning = nil
    }

    private func take(_ chunk: String) {
        let now = ContinuousClock.now
        if reasoningStart == nil { reasoningStart = now }
        _ = splitter.consume(chunk)
        publishSplit(at: now)
    }

    /// An interrupted engine reports everything it generated; split it again, keeping the clock.
    private func replaceSplit(with partialText: String) {
        splitter = ReasoningSplitter()
        _ = splitter.consume(partialText)
        publishSplit(at: .now)
    }

    private func publishSplit(at now: ContinuousClock.Instant) {
        if splitter.isInsideReasoning {
            reasoningEnd = nil
        } else if splitter.hasReasoning, reasoningEnd == nil {
            reasoningEnd = now
        }
        streamingText = splitter.answer
        // An empty block (a model told not to think) shows nothing once it closed.
        guard splitter.hasReasoning,
              splitter.isInsideReasoning || splitter.isReasoningUnterminated
                || !ReasoningText.shown(splitter.reasoning).isEmpty else {
            streamingReasoning = nil
            return
        }
        var duration: Duration?
        if let reasoningStart, let reasoningEnd { duration = reasoningEnd - reasoningStart }
        streamingReasoning = ReplyReasoning(id: reasoningID, text: splitter.reasoning, duration: duration)
    }

    /// Grades a Test Mode turn that ended on its own, on the answer the splitter left; a stopped or failed turn
    /// puts its question back instead.
    private func settleTestQuestion(
        answer: String,
        reasoningUnfinished: Bool,
        endedOnItsOwn: Bool
    ) -> TestSettlement? {
        guard let active = activeTestQuestion, let question = TestModeQuestions.question(id: active.id) else {
            return nil
        }
        guard endedOnItsOwn else {
            testSession.putBack(active.id, modelID: active.modelID)
            return nil
        }
        let grade = TestModeGrader.grade(
            question, answer: answer, reasoningUnfinished: reasoningUnfinished, unboxing: BoxedAnswer.plain)
        let recorded = testSession.record(grade, for: active.id, modelID: active.modelID, answer: answer)
        return TestSettlement(id: active.id, grade: grade, generation: recorded ? testSession.generation : nil)
    }

    private func finishReply(
        _ reply: String,
        reasoning: ReplyReasoning?,
        test: TestSettlement? = nil,
        usage: RemoteUsageCaption? = nil,
        sentInClear: Bool = false,
        resumeSource: TerminalEntry.CutTurn? = nil,
        failed: Bool = false,
        taskID: UUID? = nil
    ) {
        let hasAnswer = !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        // A graded turn always gets a bubble, so an empty answer still shows its grade.
        guard hasAnswer || reasoning != nil || test != nil else { return }
        var entry = TerminalEntry(role: .assistant, text: reply)
        entry.reasoning = reasoning
        entry.testQuestionID = test?.id
        entry.testGrade = test?.grade
        entry.testGeneration = test?.generation
        entry.webOrigin = activeWebOrigin
        entry.remoteUsage = usage
        entry.sentInClear = sentInClear
        entry.resumeSource = resumeSource
        entry.isError = failed
        entry.taskID = taskID
        // Commands come from the answer only: a fence inside the reasoning must never become a sendable line.
        entry.segments = hasAnswer ? CodeBlockParser.parse(reply) : []
        entry.replyOrdinal = replyCount
        replyCount += 1
        let candidates = entry.segments.flatMap { Self.candidates(in: $0) }
        entry.candidateIndex = Dictionary(uniqueKeysWithValues: candidates.enumerated().map { ($1.id, $0) })
        // A token limit ends the stream like a normal reply, so any reply that stops inside a block counts.
        if !reply.hasSuffix("\n") {
            entry.possiblyTruncated = HistoryTurn.lastLineOfUnclosedBlock(in: entry.segments)
        }
        entries.append(entry)
    }

    private func appendNotice(_ text: String, isError: Bool, taskID: UUID? = nil) {
        var notice = TerminalEntry(role: .notice, text: text)
        notice.isError = isError
        notice.taskID = taskID
        entries.append(notice)
    }

    static func candidates(in segment: ReplySegment) -> [CommandCandidate] {
        guard case .code(let block) = segment else { return [] }
        return block.candidates
    }

    private static func notice(for cause: StopCause) -> String {
        switch cause {
        case .user: String(localized: "Detenido.")
        case .background: String(localized: "Interrumpido: la app pasó a segundo plano.")
        case .memory(let isManual): MemoryPressureText.replyStopped(isManual: isManual)
        }
    }

    static func describe(_ error: any Error) -> String {
        AppleSessionErrorText.message(for: error)
            ?? (error as? ExpertCacheError)?.terminalText
            ?? (error as? LocalizedError)?.errorDescription ?? String(describing: error)
    }

    // MARK: Writing

    func sendState(for candidate: CommandCandidate) -> CommandSendState {
        commandStates[candidate.id] ?? .idle
    }

    func beginConfirmation(for candidate: CommandCandidate, writeID: UUID) {
        commandStates[candidate.id] = CommandWriteFlow.beginConfirmation(sendState(for: candidate), writeID: writeID)
    }

    func cancelConfirmation(for candidate: CommandCandidate) {
        commandStates[candidate.id] = CommandWriteFlow.cancelConfirmation(sendState(for: candidate))
    }

    /// Types the line's outgoing text on the Mac without Enter. Reuse `writeID` to retry: the helper answers
    /// `alreadyTyped` (the capture cannot change until every channel is idle again, so the text is the same).
    /// `confirmedCaution` is the caution the dialog showed; the helper never sees it, so it is checked here.
    func write(
        _ candidate: CommandCandidate,
        writeID: UUID,
        acknowledged: [String],
        confirmedCaution: LineCaution?,
        bridge: BridgeServer
    ) {
        if case .sending = sendState(for: candidate) { return }
        let line: OutgoingLine
        switch outgoingLine(for: candidate) {
        case .success(let built):
            line = built
        case .failure(let refusal):
            commandStates[candidate.id] = .failed(writeID: writeID, reason: refusal.message, helperWarnings: [])
            helperRefusedLocally.insert(candidate.id)
            return
        }
        if let reason = CaptureToggle.channelRefusal(capture: line.capture, channelReachesOnlyMac: true) {
            commandStates[candidate.id] = .failed(writeID: writeID, reason: reason, helperWarnings: [])
            helperRefusedLocally.insert(candidate.id)
            return
        }
        guard line.caution.isSatisfied(by: confirmedCaution) else {
            commandStates[candidate.id] = .failed(
                writeID: writeID,
                reason: AppLanguage.current.sentences([
                    LineCautionText.unconfirmed, String(localized: "No se ha enviado nada.")
                ]),
                helperWarnings: [])
            helperRefusedLocally.insert(candidate.id)
            return
        }
        helperRefusedLocally.remove(candidate.id)
        commandStates[candidate.id] = .sending(writeID: writeID)
        let sessionInstance = conversation.instance
        Task {
            do {
                let ack = try await bridge.write(text: line.text, id: writeID, acknowledgedWarnings: acknowledged)
                bridge.noteTyped(ack)
                // A conversation left meanwhile took its rows and captures with it.
                guard conversation.instance == sessionInstance else { return }
                commandStates[candidate.id] = .sent(writeID: writeID, ack: ack, target: bridge.targetLabel ?? String(localized: "la Mac"))
                recordSent(line.capture)
            } catch {
                guard conversation.instance == sessionInstance else { return }
                commandStates[candidate.id] = .failed(
                    writeID: writeID,
                    reason: WriteFailureText.describe(error),
                    helperWarnings: WriteFailureText.helperWarnings(in: error)
                )
            }
        }
    }

    // MARK: Bluetooth keyboard

    func keyboardState(for candidate: CommandCandidate) -> KeyboardSendState {
        keyboardStates[candidate.id] ?? .idle
    }

    /// The Option-as-Meta notice is asked once per keyboard activation.
    func needsOptionNotice(usesOptionChords: Bool, keyboard: BluetoothKeyboard) -> Bool {
        usesOptionChords && optionNoticeActivation != keyboard.activationCount
    }

    /// The plan the line's outgoing text would get on `layout`, local warnings taken as acknowledged; built once
    /// per text and layout. Nil when the outgoing line itself is refused.
    func keyboardPreview(
        for candidate: CommandCandidate,
        layout: HostKeyboardLayout
    ) -> Result<KeyboardTypingPlan, KeyboardTypingRefusal>? {
        guard case .success(let line) = outgoingLine(for: candidate) else { return nil }
        let key = PreviewKey(line: candidate.id, text: line.text, layout: layout.id)
        if let cached = previewCache[key] { return cached }
        let built = KeyboardTypingPlan.make(text: line.text, layout: layout, acknowledged: line.localWarnings,
                                            caution: line.caution, confirmedCaution: line.caution)
        previewCache[key] = built
        return built
    }

    /// A capture is built for one host's shell; typing it into another would not work.
    func keyboardChannelRefusal(for candidate: CommandCandidate, layout: HostKeyboardLayout) -> String? {
        if let network = networkLines[candidate.id], network.host != layout.host {
            return String(localized: "El envío por red se preparó para \(network.host.title) y el teclado está configurado para \(layout.host.title). Desactívalo y vuelve a activarlo.")
        }
        guard let capture = captures[candidate.id], capture.host != layout.host else { return nil }
        return String(localized: "La captura se preparó para \(capture.host.title) y el teclado está configurado para \(layout.host.title). Desactívala y vuelve a activarla.")
    }

    func acceptOptionNotice(keyboard: BluetoothKeyboard) {
        optionNoticeActivation = keyboard.activationCount
    }

    func beginKeyboardConfirmation(for candidate: CommandCandidate, jobID: UUID, layoutID: HostKeyboardLayoutID) {
        keyboardStates[candidate.id] = KeyboardWriteFlow.beginConfirmation(
            keyboardState(for: candidate), jobID: jobID, layoutID: layoutID
        )
    }

    func cancelKeyboardConfirmation(for candidate: CommandCandidate) {
        keyboardStates[candidate.id] = KeyboardWriteFlow.cancelConfirmation(keyboardState(for: candidate))
    }

    /// Types `candidate` over Bluetooth without Enter. `expectedLayout` is the layout the user confirmed; any
    /// refusal happens before the first report.
    func typeOverBluetooth(
        _ candidate: CommandCandidate,
        jobID: UUID,
        acknowledged: [String],
        confirmedCaution: LineCaution?,
        expectedLayout: HostKeyboardLayoutID,
        layout: HostKeyboardLayout,
        keyboard: BluetoothKeyboard
    ) {
        if case .typing = keyboardState(for: candidate) { return }
        let lineID = candidate.id
        guard layout.id == expectedLayout else {
            keyboardStates[lineID] = .failed(jobID: jobID, reason: KeyboardTypingRefusal.layoutChanged.displayMessage,
                                             sentReports: 0)
            return
        }
        let line: OutgoingLine
        switch outgoingLine(for: candidate) {
        case .success(let built):
            line = built
        case .failure(let refusal):
            keyboardStates[lineID] = .failed(jobID: jobID, reason: refusal.message, sentReports: 0)
            return
        }
        if let reason = keyboardChannelRefusal(for: candidate, layout: layout) {
            keyboardStates[lineID] = .failed(jobID: jobID, reason: reason, sentReports: 0)
            return
        }
        let plan: KeyboardTypingPlan
        let made = KeyboardTypingPlan.make(text: line.text, layout: layout, acknowledged: acknowledged,
                                           caution: line.caution, confirmedCaution: confirmedCaution)
        switch made {
        case .success(let built):
            plan = built
        case .failure(let refusal):
            keyboardStates[lineID] = .failed(jobID: jobID, reason: refusal.displayMessage, sentReports: 0)
            return
        }
        keyboardStates[lineID] = .typing(jobID: jobID, sentReports: 0, totalReports: plan.reports.count)
        let sessionInstance = conversation.instance
        let start = keyboard.type(plan, jobID: jobID, progress: { [weak self] sent, total in
            guard let self, self.conversation.instance == sessionInstance else { return }
            self.keyboardStates[lineID] = .typing(jobID: jobID, sentReports: sent, totalReports: total)
        }, completion: { [weak self] outcome in
            guard let self, self.conversation.instance == sessionInstance else { return }
            self.keyboardStates[lineID] = Self.finalState(outcome, jobID: jobID, plan: plan)
            if outcome.end == .completed { self.recordSent(line.capture) }
        })
        if case .refused(let reason) = start {
            keyboardStates[lineID] = .failed(jobID: jobID, reason: reason, sentReports: 0)
        }
    }

    private static func finalState(
        _ outcome: KeyboardJobOutcome,
        jobID: UUID,
        plan: KeyboardTypingPlan
    ) -> KeyboardSendState {
        guard outcome.end == .completed else {
            return .failed(
                jobID: jobID,
                reason: outcome.end.message(afterSending: outcome.sentReports),
                sentReports: outcome.sentReports
            )
        }
        return .typed(
            jobID: jobID,
            layoutID: plan.layoutID,
            keystrokes: plan.keystrokeCount,
            unverified: String(plan.unverifiedCharacters)
        )
    }

    // MARK: Outgoing line and capture

    func isPossiblyTruncated(_ candidate: CommandCandidate) -> Bool {
        entries.contains { $0.possiblyTruncated.contains(candidate.id) }
    }

    /// The only text a channel may send for `candidate`: the original or its capture wrapper, after the
    /// safeguards ran on both.
    func outgoingLine(for candidate: CommandCandidate) -> Result<OutgoingLine, OutgoingLineRefusal> {
        let capture = captures[candidate.id]
        let network = networkLines[candidate.id]
        let key = OutgoingKey(line: candidate.id, capture: capture?.id, ticket: network?.ticketID)
        if let cached = outgoingCache[key] { return cached }
        let built = OutgoingLine.make(
            candidate: candidate,
            isPossiblyTruncated: isPossiblyTruncated(candidate),
            capture: capture,
            network: network,
            webOrigin: citedWebOrigin(forCandidateID: candidate.id)
        )
        outgoingCache[key] = built
        return built
    }

    /// RiskyRule ids every channel must get acknowledged for this line; the original's when the line is refused.
    func localWarnings(for candidate: CommandCandidate) -> [String] {
        guard case .success(let line) = outgoingLine(for: candidate) else { return candidate.warnings.map(\.id) }
        return line.localWarnings
    }

    /// The web mark and network/install class every channel must get confirmed for this line.
    func caution(for candidate: CommandCandidate) -> LineCaution {
        guard case .success(let line) = outgoingLine(for: candidate) else {
            return LineCaution(original: candidate.text, webOrigin: citedWebOrigin(forCandidateID: candidate.id))
        }
        return line.caution
    }

    /// The mark of the reply that holds the line; app-made capture lines have none.
    func webOrigin(forCandidateID id: UUID) -> WebTurnMark? {
        entries.first { $0.candidateIndex[id] != nil }?.webOrigin
    }

    private func citedWebOrigin(forCandidateID id: UUID) -> WebTurnMark? {
        entries.first { $0.candidateIndex[id] != nil }.flatMap(citedWebOrigin)
    }

    /// The mark of a reply for its banner and its dialogs (``ConversationMemory/cited(_:after:)``).
    func citedWebOrigin(of entry: TerminalEntry) -> WebTurnMark? {
        guard let mark = entry.webOrigin, let index = entries.firstIndex(where: { $0.id == entry.id }) else {
            return entry.webOrigin
        }
        return ConversationMemory.cited(mark, after: entries[..<index].lazy.map(\.remembered))
    }

    func canChangeCapture(for candidate: CommandCandidate) -> Bool {
        guard !networkPending.contains(candidate.id) else { return false }
        return CaptureToggle.canChange(
            helper: sendState(for: candidate),
            helperRefusedLocally: helperRefusedLocally.contains(candidate.id),
            keyboard: keyboardState(for: candidate),
            clipboard: clipboardState(for: candidate)
        )
    }

    /// Turns the wrapper on (a new random file per turn-on) or off. A refused wrap leaves the line unwrapped and
    /// keeps the reason for the row.
    func toggleCapture(for candidate: CommandCandidate, host: HostOS) {
        guard canChangeCapture(for: candidate), networkLines[candidate.id] == nil else { return }
        let lineID = candidate.id
        // A local refusal never reached the Mac; clearing it makes the next tap take a fresh write ID.
        if helperRefusedLocally.remove(lineID) != nil { commandStates[lineID] = nil }
        if captures[lineID] != nil {
            captures[lineID] = nil
            captureRefusals[lineID] = nil
            return
        }
        if let reason = KeyboardWriteFlow.lineRefusal(candidate, isPossiblyTruncated: isPossiblyTruncated(candidate)) {
            captureRefusals[lineID] = reason
            return
        }
        switch CaptureWrapper.wrap(candidate.text, host: host, id: CaptureID.random()) {
        case .success(let lines):
            captures[lineID] = lines
            captureRefusals[lineID] = nil
        case .failure(let refusal):
            captureRefusals[lineID] = refusal.message
        }
    }

    func wasSent(_ capture: CaptureLines) -> Bool {
        capturedHistory.contains { $0.id == capture.id }
    }

    /// Called when a channel finished with a captured line; the newest is the paste's default command.
    private func recordSent(_ capture: CaptureLines?) {
        guard let capture else { return }
        capturedHistory.removeAll { $0.id == capture.id }
        capturedHistory.append(capture)
    }

    /// Hosts with captures this session plus `configured`, in a fixed order, for the cleanup lines. The history is
    /// in memory only, so the configured host covers files left by an earlier launch.
    func cleanupHosts(configured: HostOS) -> [HostOS] {
        HostOS.allCases.filter { host in host == configured || capturedHistory.contains { $0.host == host } }
    }

    func appendReadBack(for capture: CaptureLines) {
        let caption = capture.returnsToClipboard
            ? String(localized: "Línea de la app: copia al portapapeles de la Mac los últimos \(CaptureWrapper.readBackBytes) bytes guardados en \(capture.filePath). Después usa «Pegar salida».")
            : String(localized: "Línea de la app: muestra en la pantalla del ordenador el final de \(capture.filePath). En \(capture.host.title) no vuelve al iPhone.")
        appendCaptureLines([capture.readBack], caption: caption)
    }

    func appendCleanupLines(configured: HostOS) {
        for host in cleanupHosts(configured: configured) {
            appendCaptureLines([CaptureWrapper.cleanupLine(host: host)], caption: Self.cleanupCaption(host))
        }
    }

    private static func cleanupCaption(_ host: HostOS) -> String {
        String(localized: "Línea de la app para \(host.title): borra los archivos de captura de esta app. Envíala al final de la sesión, solo a ese ordenador.")
    }

    /// App-generated lines get ordinary rows: the same parser, numbering and safeguards as a reply's lines.
    private func appendCaptureLines(_ lines: [String], caption: String) {
        var entry = TerminalEntry(role: .capture, text: caption)
        entry.captureLines = lines
        entry.segments = CodeBlockParser.parse(HistoryTurn.captureMarkdown(lines))
        entry.replyOrdinal = replyCount
        replyCount += 1
        let candidates = entry.segments.flatMap { Self.candidates(in: $0) }
        entry.candidateIndex = Dictionary(uniqueKeysWithValues: candidates.enumerated().map { ($1.id, $0) })
        entries.append(entry)
    }

    // MARK: Output over the network

    func canChangeNetwork(for candidate: CommandCandidate) -> Bool {
        canChangeCapture(for: candidate) && captures[candidate.id] == nil
    }

    /// Turns the network suffix on (a new one-time ticket) or off (the ticket is cancelled). The line is checked
    /// with the capture's rules before a ticket exists and with its full length after; a refusal keeps the line
    /// as it was and shows the reason.
    func toggleNetworkOutput(
        for candidate: CommandCandidate,
        position: String,
        host: HostOS,
        server: WebServerController
    ) {
        let lineID = candidate.id
        guard canChangeNetwork(for: candidate) else { return }
        if helperRefusedLocally.remove(lineID) != nil { commandStates[lineID] = nil }
        if let existing = networkLines[lineID] {
            networkLines[lineID] = nil
            networkPhases[lineID] = nil
            networkRefusals[lineID] = nil
            Task { await server.cancelTicket(existing.ticketID) }
            return
        }
        networkPhases[lineID] = nil
        if let reason = KeyboardWriteFlow.lineRefusal(candidate, isPossiblyTruncated: isPossiblyTruncated(candidate)) {
            networkRefusals[lineID] = reason
            return
        }
        if let refusal = NetworkOutputLine.refusal(for: candidate.text, host: host) {
            networkRefusals[lineID] = refusal.message
            return
        }
        networkPending.insert(lineID)
        let label = NetworkOutputLine.ticketLabel(position: position, original: candidate.text)
        let sessionInstance = conversation.instance
        Task {
            let result = await server.makeLineTicket(label: label)
            guard conversation.instance == sessionInstance else {
                // Made after its conversation was left, so the ticket list of that conversation missed it.
                if case .made(let ticket, _) = result { await server.cancelTicket(ticket.id) }
                return
            }
            defer { networkPending.remove(lineID) }
            switch result {
            case .refused(let message):
                networkRefusals[lineID] = message
            case .made(let ticket, let suffix):
                let made = NetworkOutputLine.make(original: candidate.text, suffix: suffix, host: host,
                                                  ticketID: ticket.id)
                switch made {
                case .success(let line) where !channelsFree(lineID) || captures[lineID] != nil:
                    // A channel sent the original while the ticket was being made: the line must not change now.
                    await server.cancelTicket(line.ticketID)
                    networkRefusals[lineID] = String(localized: "La orden se envió mientras se creaba el enlace; no se añadió nada.")
                case .success(let line):
                    networkLines[lineID] = line
                    networkPhases[lineID] = .open(expiresAt: ticket.expiresAt)
                    networkRefusals[lineID] = nil
                case .failure(let refusal):
                    await server.cancelTicket(ticket.id)
                    networkRefusals[lineID] = refusal.message
                }
            }
        }
    }

    /// The server run that issued the tickets ended, and its tickets with it. Lines nothing has sent go back to
    /// the original; lines already sent keep their text so the row still shows what was typed.
    func ingestSessionEnded() {
        for lineID in networkLines.keys {
            networkPhases[lineID] = networkPhases[lineID]?.endedByServerStop() ?? .cancelledByServerStop
            if channelsFree(lineID) { networkLines[lineID] = nil }
        }
    }

    private func channelsFree(_ lineID: UUID) -> Bool {
        CaptureToggle.canChange(
            helper: commandStates[lineID] ?? .idle,
            helperRefusedLocally: helperRefusedLocally.contains(lineID),
            keyboard: keyboardStates[lineID] ?? .idle,
            clipboard: clipboardStates[lineID] ?? .idle
        )
    }

    /// Marks the tickets of these arrivals used.
    func noteArrivals(_ outputs: [ReceivedOutput]) {
        for output in outputs {
            guard let lineID = networkLines.first(where: { $0.value.ticketID == output.ticketID })?.key,
                  let phase = networkPhases[lineID] else { continue }
            networkPhases[lineID] = phase.arrived(at: output.receivedAt,
                                                  laterPostRefused: refusedTickets.contains(output.ticketID))
        }
    }

    /// The server refused another post for these tickets: flag their lines and the preview showing one's output.
    func noteRefusals(_ tickets: Set<UUID>) {
        let fresh = tickets.subtracting(refusedTickets)
        guard !fresh.isEmpty else { return }
        refusedTickets.formUnion(fresh)
        for (lineID, line) in networkLines where fresh.contains(line.ticketID) {
            networkPhases[lineID] = networkPhases[lineID]?.refusingLaterPost()
        }
        if case .network(let paste, let ticketID) = pendingPasteSource, fresh.contains(ticketID) {
            pendingPasteSource = .network(paste.markingLaterPostRefused(), ticketID: ticketID)
        }
    }

    /// Opens the paste preview with a received output: same sanitiser, cap and framing as a clipboard paste.
    func prepareNetworkPaste(_ output: ReceivedOutput) {
        guard pendingPaste == nil, queuedPasteTurn == nil else { return }
        let command = networkLines.values.first { $0.ticketID == output.ticketID }?.original
        let facts = output.facts(laterPostRefused: refusedTickets.contains(output.ticketID))
        guard let paste = NetworkPaste.make(text: output.text, facts: facts, command: command) else {
            appendNotice(NetworkPaste.emptyMessage, isError: false)
            return
        }
        setPendingPaste(paste.output, source: .network(paste, ticketID: output.ticketID))
    }

    /// A sheet or an alert of this screen is up, or the paste sheet is still closing: no other sheet opens now.
    var isPresentingPasteOrDialog: Bool {
        isLeavingConversation || isPresentingPasteOrCommandDialog
    }

    /// What the question about unsaved turns waits for.
    var isPresentingPasteOrCommandDialog: Bool {
        if pendingPaste != nil || queuedPasteTurn != nil { return true }
        let helper = commandStates.values.contains { if case .confirming = $0 { true } else { false } }
        let keys = keyboardStates.values.contains { if case .confirming = $0 { true } else { false } }
        let copies = clipboardStates.values.contains { if case .confirming = $0 { true } else { false } }
        return helper || keys || copies
    }

    /// The first message with a line being confirmed, sent or typed: its row owns the dialog and the stop button.
    var firstEntryInUse: Int? {
        entries.firstIndex { entry in
            entry.segments.contains { Self.candidates(in: $0).contains(where: isInUse) }
        }
    }

    private func isInUse(_ candidate: CommandCandidate) -> Bool {
        if case .confirming = clipboardState(for: candidate) { return true }
        return helperActivity(for: candidate) == .inProgress || keyboardActivity(for: candidate) == .inProgress
    }

    // MARK: Clipboard

    func clipboardState(for candidate: CommandCandidate) -> ClipboardCopyState {
        clipboardStates[candidate.id] ?? .idle
    }

    func helperActivity(for candidate: CommandCandidate) -> LineChannelActivity {
        LineChannelActivity(helper: sendState(for: candidate))
    }

    func keyboardActivity(for candidate: CommandCandidate) -> LineChannelActivity {
        LineChannelActivity(keyboard: keyboardState(for: candidate))
    }

    /// "Copiar para pegar": copies at once or opens the line's clipboard dialog.
    func requestCopy(for candidate: CommandCandidate, silenced: WarningPreferences) {
        let step = ClipboardCopyFlow.step(
            for: clipboardState(for: candidate),
            helper: helperActivity(for: candidate),
            keyboard: keyboardActivity(for: candidate),
            localWarnings: localWarnings(for: candidate),
            caution: caution(for: candidate),
            silenced: silenced,
            newID: UUID.init
        )
        switch step {
        case .write(let copyID, let acknowledged):
            copy(candidate, copyID: copyID, acknowledged: acknowledged, confirmedCaution: nil)
        case .confirm(let copyID):
            clipboardStates[candidate.id] = ClipboardCopyFlow.beginConfirmation(clipboardState(for: candidate), copyID: copyID)
        case .nothing:
            break
        }
    }

    func cancelCopyConfirmation(for candidate: CommandCandidate) {
        clipboardStates[candidate.id] = ClipboardCopyFlow.cancelConfirmation(clipboardState(for: candidate))
    }

    /// Puts the outgoing text on the general pasteboard after the same checks as the other channels.
    func copy(_ candidate: CommandCandidate, copyID: UUID, acknowledged: [String], confirmedCaution: LineCaution?) {
        let lineID = candidate.id
        let line: OutgoingLine
        switch outgoingLine(for: candidate) {
        case .success(let built):
            line = built
        case .failure(let refusal):
            clipboardStates[lineID] = .failed(copyID: copyID, reason: refusal.message)
            return
        }
        if let reason = CaptureToggle.channelRefusal(capture: line.capture, channelReachesOnlyMac: true) {
            clipboardStates[lineID] = .failed(copyID: copyID, reason: reason)
            return
        }
        let made = ClipboardCopyPlan.make(
            line: line,
            acknowledged: acknowledged,
            confirmedCaution: confirmedCaution,
            helper: helperActivity(for: candidate),
            keyboard: keyboardActivity(for: candidate),
            now: .now
        )
        switch made {
        case .success(let plan):
            ClipboardWriter.write(plan)
            clipboardStates[lineID] = .copied(copyID: copyID, text: plan.text, expiresAt: plan.expiresAt)
            recordSent(line.capture)
        case .failure(let refusal):
            clipboardStates[lineID] = .failed(copyID: copyID, reason: refusal.message)
        }
    }

    // MARK: Pasted output

    /// Sanitises what the system paste control returned; the preview shows exactly the result.
    func preparePaste(_ raw: String) {
        switch PastedOutput.sanitize(raw) {
        case .success(let output):
            setPendingPaste(output, source: .clipboard)
        case .failure(let refusal):
            appendNotice(refusal.message, isError: false)
        }
    }

    private func setPendingPaste(_ output: PastedOutput, source: PasteSource) {
        // One retry when the nonce happens to occur in the output; the preview then says it cannot be sent.
        let first = PastedOutputPrompt.makeNonce()
        pendingPasteNonce = output.text.contains(first) ? PastedOutputPrompt.makeNonce() : first
        pendingPasteSource = source
        conversation.pendingPasteWindow = TaskModeController.window(for: selectedChoice)
        pendingPaste = output
    }

    /// The command the preview offers as context: the line that carried the ticket, or the newest capture.
    var pasteCommand: String? {
        switch pendingPasteSource {
        case .clipboard: capturedHistory.last?.original
        case .network(let paste, _): paste.command
        }
    }

    func discardPaste() {
        pendingPaste = nil
        pendingPasteNonce = nil
        pendingPasteSource = .clipboard
    }

    /// The exact turn "Enviar al modelo" sends; nil when the nonce occurs in the output, question or command.
    func pastePrompt(question: String, command: String?) -> String? {
        guard let output = pendingPaste, let nonce = pendingPasteNonce else { return nil }
        if runsPasteAsTask { return pasteTaskPrompt(question: question, command: command)?.message }
        return PastedOutputPrompt.make(output: output, question: TypedText.prepared(question), command: command,
                                       nonce: nonce)
    }

    /// The first step of the task a paste starts; nil when no task would run or the question is too long.
    func pasteTaskPrompt(question: String, command: String?) -> TaskStepPrompt.Prompt? {
        guard runsPasteAsTask, let output = pendingPaste, let nonce = pendingPasteNonce else { return nil }
        return TaskPaste(output: output, command: command, nonce: nonce, window: pendingPasteWindow)
            .firstPrompt(question: TypedText.prepared(question))
    }

    /// Sends the pending paste as one delimited turn. The reply is parsed like any other: any command it
    /// proposes still needs a tap on a channel.
    func sendPastedOutput(question: String, command: String?) {
        guard let output = pendingPaste, !isBusy, !isRunningCapabilityTests, selectedChoice != nil,
              pasteTaskRefusal(for: question) == nil else { return }
        guard let prompt = pastePrompt(question: question, command: command) else {
            discardPaste()
            let reason = String(localized: "No se pudo delimitar la salida pegada; no se envió nada al modelo.")
            appendNotice(reason, isError: true)
            announce(.failed(reason, leftText: false), for: runsPasteAsTask ? .task : .reply)
            return
        }
        let trimmed = TypedText.prepared(question)
        let keptCommand = command?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        var entry = TerminalEntry(role: .user, text: trimmed.isEmpty ? PastedOutputPrompt.defaultQuestion : trimmed)
        entry.pasteDetail = TerminalEntry.PastedTurn(
            byteCount: output.byteCount, prompt: prompt, includesCommand: keptCommand)
        if case .network(let paste, _) = pendingPasteSource {
            entry.pasteDetail?.title = String(localized: "Salida recibida por red de \(paste.facts.peer)")
        }
        entry.webOrigin = pasteWebOrigin(command: keptCommand ? command : nil)
        queuedPasteTurn = (prompt, entry)
        conversation.stores.recordPaste(output.text, command: keptCommand ? command : nil)
        conversation.queuedTaskPaste = runsPasteAsTask
            ? TaskPaste(output: output, command: keptCommand ? command : nil, nonce: pendingPasteNonce,
                        window: pendingPasteWindow) : nil
        discardPaste()
    }

    /// The network ticket's line gives the exact source; otherwise ``PasteWebInheritance`` (fail closed). Its reply
    /// then carries the mark too, so it chains through further pastes.
    private func pasteWebOrigin(command: String?) -> WebTurnMark? {
        if case .network(_, let ticketID) = pendingPasteSource,
           let lineID = networkLines.first(where: { $0.value.ticketID == ticketID })?.key {
            return webOrigin(forCandidateID: lineID)
        }
        var named = command
        if named == nil, case .network(let paste, _) = pendingPasteSource { named = paste.command }
        let replies = entries.filter { $0.role == .assistant }.map { reply in
            PasteWebInheritance.Reply(webOrigin: reply.webOrigin,
                                      commands: reply.segments.flatMap { Self.candidates(in: $0) }.map(\.text))
        }
        return PasteWebInheritance.webOrigin(command: named, replies: replies)
    }

    /// Runs the turn `sendPastedOutput` queued; called from the preview sheet's `onDismiss`.
    func startQueuedPasteTurn() {
        guard let queued = queuedPasteTurn else { return }
        queuedPasteTurn = nil
        if let paste = conversation.queuedTaskPaste {
            startTask(.diagnoseOutput, question: queued.entry.text, paste: paste, userEntry: queued.entry)
        } else {
            start(prompt: queued.prompt, userEntry: queued.entry)
        }
    }
}

/// Where the app writes a command, or text that may hold commands, for the Mac. «Copiar preguntas» in the battery
/// writes the probe prompts itself (Seguridad payloads included), local-only with a one-hour expiry.
enum ClipboardWriter {
    /// Not `.localOnly`: Universal Clipboard has to carry the line to the Mac. The pairing code in PairingView is
    /// local-only because it is a secret. A line with the network suffix carries a one-time ingest ticket; it goes
    /// the same way, since the Mac needs it and it dies on use, on stop and after 10 minutes. The expiry exists
    /// because pasting a command late is dangerous. The battery's export of hand-validated replies comes here too
    /// (`ValidatedRepliesExport.plan`): multi-line, it would run line by line if pasted into a terminal.
    static func write(_ plan: ClipboardCopyPlan) {
        UIPasteboard.general.setItems(
            [[UTType.plainText.identifier: plan.text]],
            options: [.expirationDate: plan.expiresAt]
        )
    }
}

/// Text for write failures and helper error codes; the helper's own detail stays Spanish.
enum WriteFailureText {
    static func describe(_ error: any Error) -> String {
        guard let failure = error as? PhoneWriteError else { return TerminalChatViewModel.describe(error) }
        switch failure {
        case .notConnected:
            return String(localized: "Sin conexión con la Mac.")
        case .policy(let violations):
            return violations.map(\.displayMessage).joined(separator: "\n")
        case .unacknowledgedWarnings(let rules):
            let titles = RiskyRule.joinedTitles(rules)
            return String(localized: "Falta confirmar: \(titles)")
        case .rejected(let report):
            return describe(report)
        case .disconnected:
            return String(localized: "Se cortó la conexión antes de la respuesta. Reintentar no lo escribe dos veces.")
        case .timedOut:
            return String(localized: "La Mac no respondió a tiempo. Reintentar no lo escribe dos veces.")
        case .alreadyInFlight:
            return String(localized: "Ya se está enviando.")
        }
    }

    static func helperWarnings(in error: any Error) -> [String] {
        guard case .rejected(let report)? = error as? PhoneWriteError else { return [] }
        return report.warnings ?? []
    }

    /// The helper's detail is appended only where the base message has no specifics of its own.
    static func describe(_ report: ErrorReport) -> String {
        let base = message(for: report.code)
        guard let detail = report.detail, !detail.isEmpty else { return base }
        switch report.code {
        case .foregroundNotShell:
            return detail
        case .screenFailed, .screenUnavailable, .unrecognized:
            return AppLanguage.current.sentence(base, inBrackets: detail)
        default:
            return base
        }
    }

    static func message(for code: BridgeErrorCode) -> String {
        switch code {
        case .policy: String(localized: "La Mac rechazó el texto: solo ASCII imprimible, una línea, hasta 512 bytes.")
        case .unacknowledgedWarnings: String(localized: "La Mac pide confirmar avisos de esta orden.")
        case .sessionMissing: String(localized: "No hay sesión de screen.")
        case .ambiguousSession: String(localized: "Hay varias sesiones de screen con ese nombre.")
        case .windowMissing: String(localized: "La ventana de screen no existe.")
        case .multipleWindows: String(localized: "La sesión de screen tiene varias ventanas; usa una sesión con una sola.")
        case .promptNotIdle:
            String(localized: "La terminal de la Mac no está en un prompt vacío: ejecuta o borra (Ctrl-U) la línea escrita, o responde la pregunta pendiente, y reintenta.")
        case .foregroundNotShell: String(localized: "La ventana está ocupada por otro programa.")
        case .screenUnavailable: String(localized: "screen no está disponible en la Mac.")
        case .screenFailed: String(localized: "screen falló al escribir.")
        case .unsupportedIntent, .unsupportedMessage: String(localized: "La Mac no entiende esta petición; actualiza tonamox-bridge.")
        case .rateLimited: String(localized: "Demasiado rápido; espera un momento y reintenta.")
        case .busy: String(localized: "La Mac está ocupada; reintenta.")
        case .authFailed: String(localized: "Falló la autenticación.")
        case .unsupportedProtocol: String(localized: "Versión de protocolo no compatible.")
        case .unrecognized(let value): String(localized: "Error desconocido: \(value)")
        }
    }
}
