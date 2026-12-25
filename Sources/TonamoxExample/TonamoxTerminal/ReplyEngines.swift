import Foundation
import TerminalBridgeKit
import TonamoxAppleIntelligence
import TonamoxCore
import TonamoxServer
import UIKit
#if canImport(FoundationModels)
import FoundationModels
#endif

/// One turn as an engine receives it.
struct ReplyTurn {
    /// The exact text sent to the model; for a "Pegar salida" turn, the delimited prompt.
    let prompt: String
    /// Size of the pasted terminal output inside `prompt`, nil when the turn has none.
    let pastedOutputBytes: Int?
    /// The paste turn names the last captured command.
    var includesCapturedCommand = false
    /// Set by the battery and Modo Test; nil uses the chat's «Contexto de terminal» setting.
    var systemPrompt: String?
    /// One image per turn, already scaled and stripped of metadata. Engines that cannot take it refuse the turn.
    var image: PreparedChatImage?
    /// A temporary chat's remote reply is not kept in the in-session response cache.
    var bypassesResponseCache = false
    /// An on-disk model whose window leaves the answer fewer tokens refuses the turn before decoding, instead of
    /// answering shorter.
    var minimumAnswerTokens: Int?

    /// Read once per turn, so the budget and the decode agree even if the setting changes meanwhile.
    var resolvedSystemPrompt: String { systemPrompt ?? TerminalSystemPrompt.current }
}

/// The last measured decode per model choice, for the cost line and the model cards. Kept in UserDefaults.
@MainActor
enum MeasuredDecodeStore {
    /// Shorter replies time mostly the first tokens and the forced close, not the steady decode speed.
    static let minimumTokens = 16

    static func record(_ stats: GenerationStats?, for choiceID: String, reasoningCounts: Bool, contextWindow: Int?,
                       thinks: Bool) {
        guard let stats, stats.generatedTokens >= minimumTokens, let speed = stats.decodeTokensPerSecond else { return }
        let defaults = UserDefaults.standard
        var entries = MeasuredDecodeArchive.decode(defaults.data(forKey: MeasuredDecodeArchive.defaultsKey))
        entries[choiceID] = MeasuredDecode(tokensPerSecond: speed, reasoningCounts: reasoningCounts,
                                           contextWindow: contextWindow, thinks: thinks)
        defaults.set(MeasuredDecodeArchive.encode(entries), forKey: MeasuredDecodeArchive.defaultsKey)
    }

    static func contextWindow(for choiceID: String) -> Int? {
        let data = UserDefaults.standard.data(forKey: MeasuredDecodeArchive.defaultsKey)
        return MeasuredDecodeArchive.decode(data)[choiceID]?.contextWindow
    }
}

/// Produces one reply for one prompt. A turn holds no history: only a ``RememberingReplyEngine`` can be given any.
protocol ReplyEngine: AnyObject {
    /// Loads whatever the engine needs, then returns the reply stream of deltas. Cancel the consuming task to
    /// stop it.
    func reply(to turn: ReplyTurn, progress: @escaping @MainActor (String) -> Void) async throws
        -> AsyncThrowingStream<String, Error>
    /// Cancels a load still in progress.
    func cancelLoad()
    /// The last reply's reasoning was closed by the reasoning budget; read once its stream ended.
    var lastReplyReasoningCut: Bool { get }
    /// What the context window took off the last reply's budgets; read once its stream ended.
    var lastReplyLimit: ReplyBudget.Clamp? { get }
    /// The window the last reply may have filled before it ended (``ReplyBudget/mayHaveFilledWindow``); read once its
    /// stream ended.
    var lastReplyFilledWindow: Int? { get }
    /// The answer limit the last reply was stopped at (``ReplyBudget/reachedAnswerLimit``); read once its stream ended.
    var lastReplyCutAt: Int? { get }
    /// The last reply's token counts and timings; nil when the engine cannot measure them (remote, Apple
    /// Intelligence, echo) or the reply did not finish. Read once its stream ended.
    var lastReplyStats: GenerationStats? { get }
    /// What the last remote reply cost and what its response said about the account; nil for local engines.
    /// Read once its stream ended and ``finishLastReply()`` returned.
    var lastReplyRemoteAccounting: RemoteReplyAccounting? { get }
    /// The last turn went in clear to a model that offers end-to-end encryption (``VenicePlaintextSend``).
    var lastReplySentInClear: Bool { get }
    /// What the loaded model ran the last reply with; nil for engines that cannot say. Read once its stream ended.
    var lastReplyRuntime: BackendRuntimeReport? { get }
    /// The load the last reply did, or that it found the model loaded; nil for engines that load nothing here. Set even
    /// when the reply was cut off, during its load too.
    var lastReplyLoad: BatteryModelLoad? { get }
    /// What the last reply used, its load left out; nil while «Mediciones» does not record it and for engines that load
    /// nothing here. Read once its stream ended.
    var lastReplyResources: ProbeResources? { get }
    /// The last reply has not got its turn to use the model yet; false for engines that never wait for one here.
    var isWaitingForTurn: Bool { get }
    /// Waits for the last reply's producer: a stop ends the stream before the producer records what was billed.
    func finishLastReply() async
}

extension ReplyEngine {
    var lastReplyReasoningCut: Bool { false }
    var lastReplyLimit: ReplyBudget.Clamp? { nil }
    var lastReplyFilledWindow: Int? { nil }
    var lastReplyCutAt: Int? { nil }
    var lastReplyStats: GenerationStats? { nil }
    var lastReplyRemoteAccounting: RemoteReplyAccounting? { nil }
    var lastReplySentInClear: Bool { false }
    var lastReplyRuntime: BackendRuntimeReport? { nil }
    var lastReplyLoad: BatteryModelLoad? { nil }
    var lastReplyResources: ProbeResources? { nil }
    var isWaitingForTurn: Bool { false }
    func finishLastReply() async {}
}

/// The earlier turns a chat message may carry, and what the engine did with them.
struct TurnMemory {
    let request: ConversationMemoryRequest
    /// Called before decoding, so a reply that is stopped is accounted for too.
    let onSelection: @MainActor (MemorySelection) -> Void
    /// How many of the newest selected exchanges the model's prompt really held; also after a stop, when the turn may
    /// be over.
    let onKept: @MainActor (Int) -> Void
}

/// An engine on this device that can send earlier turns with a message. Remote engines and Apple Intelligence do not
/// adopt it, so they are never handed any.
protocol RememberingReplyEngine: ReplyEngine {
    /// Without `memory` it is ``ReplyEngine/reply(to:progress:)``.
    func reply(to turn: ReplyTurn, remembering memory: TurnMemory?, progress: @escaping @MainActor (String) -> Void)
        async throws -> AsyncThrowingStream<String, Error>
}

extension RememberingReplyEngine {
    func reply(to turn: ReplyTurn, progress: @escaping @MainActor (String) -> Void) async throws
        -> AsyncThrowingStream<String, Error> {
        try await reply(to: turn, remembering: nil, progress: progress)
    }
}

enum ReplyEngines {
    static let defaultTemperature: Float = 0.2

    /// The model sheet's choices, read when an engine is made, so a capability run keeps one setting throughout.
    static var reasoningSetting: ReasoningSetting {
        ReasoningSetting.stored(UserDefaults.standard.string(forKey: ReasoningSetting.defaultsKey))
    }

    static var replyLength: ReplyLength {
        ReplyLength.stored(UserDefaults.standard.string(forKey: ReplyLength.defaultsKey))
    }

    /// `turnstile` is the one the web server shares, so the chat and a served request never decode at once.
    /// `reasoning` is the global «Límite de razonamiento», resolved with the model's stored «Pensamiento» and
    /// «Esfuerzo» (the battery uses them too); `topP` applies to on-disk models only; `length` and
    /// `temperature` to every engine. The chat passes ``chatSampling(for:)``, the battery its own temperature; the web
    /// server keeps the default. `resolved` replaces that resolution: the battery keeps the one its report is labelled
    /// with for the whole run.
    static func make(for choice: ModelChoice, turnstile: GenerationTurnstile,
                     reasoning: ReasoningSetting = reasoningSetting,
                     resolved fixed: ResolvedReasoning? = nil,
                     length: ReplyLength = replyLength,
                     temperature: Float = defaultTemperature,
                     topP: Float? = nil) throws -> any ReplyEngine {
        let resolved = fixed ?? ReasoningControls.resolved(for: choice, level: reasoning)
        switch choice.kind {
        case .onDisk(let weights):
            return TonamoxReplyEngine(choiceID: choice.id, turnstile: turnstile, reasoning: resolved,
                                      engine: ReasoningControls.localEngineKind(of: weights),
                                      answerTokens: length.tokens, temperature: temperature, topP: topP)
        case .appleIntelligence:
            guard #available(iOS 27, *) else { throw CatalogError.appleNeedsNewerSystem }
            return AppleReplyEngine(turnstile: turnstile, answerTokens: length.tokens, temperature: temperature)
        case .remote(let kind):
            return RemoteReplyEngine(kind: kind, answerTokens: length.tokens, temperature: temperature,
                                     reasoning: resolved)
        #if DEBUG
        case .echo:
            return EchoReplyEngine(answerTokens: length.tokens, reasoning: ResolvedReasoning(budget: reasoning.budget))
        #endif
        }
    }

    /// The chat's sampling for `choice`: the catalogue entry's recommendation or the user's temperature.
    @MainActor
    static func chatSampling(for choice: ModelChoice) -> ChatSampling {
        let defaults = UserDefaults.standard
        let entry = recommendationSource(of: choice)
        return ChatSampling.effective(
            recommendedTemperature: entry?.recommendedTemperature, recommendedTopP: entry?.recommendedTopP,
            mode: .stored(defaults.string(forKey: ChatTemperatureMode.defaultsKey)),
            customTemperature: defaults.object(forKey: ChatTemperatureMode.customValueKey) as? Double
                ?? TemperatureText.initialValue,
            engine: samplingEngine(of: choice))
    }

    /// A catalogue GGUF is rebuilt as a local file without the catalogue fields, so its entry is looked up by id.
    @MainActor
    private static func recommendationSource(of choice: ModelChoice) -> Model? {
        guard case .onDisk(let weights) = choice.kind else { return nil }
        return choice.catalogueID.flatMap { ModelRegistry.shared.model(id: $0) } ?? weights
    }

    private static func samplingEngine(of choice: ModelChoice) -> ChatSamplingEngine {
        switch choice.kind {
        case .onDisk: .onDevice
        case .remote(.preset(let id)): ProviderPreset.preset(id).honoursTemperature ? .temperatureOnly
            : .ignoresTemperature
        case .appleIntelligence, .remote(.compatibleServer): .temperatureOnly
        #if DEBUG
        case .echo: .temperatureOnly
        #endif
        }
    }
}

/// ModelManager as the chat and the web server share it, for ``SingleResidentLoad``. Call it inside the turnstile:
/// releasing unloads instances a decode could otherwise be using. A loaded GGUF is resident at any temperature; an MLX
/// model at another one is not, so loading this one releases it first.
struct SharedModelCache: ResidentModelCache {
    var temperature = ReplyEngines.defaultTemperature
    /// Nil: the backend default, as the web server loads it.
    var topP: Float?
    let onProgress: (@MainActor (String) -> Void)?

    func isResident(_ weights: Model) -> Bool {
        ModelManager.shared.isLoaded(weights, temperature: temperature, topP: topP)
    }

    func releaseAll() async -> Bool {
        guard await ModelManager.shared.evictAllAndWait(timeout: .seconds(30)) == .released else { return false }
        ExpertCacheMarkStore().clear()
        return true
    }

    func releaseAllButMostRecent() {
        ModelManager.shared.evictAllButMostRecent()
    }

    func load(_ weights: Model) async throws -> Tonamox {
        // Before the load, which can already use up the memory and end the app.
        let marks = ExpertCacheMarkStore()
        if weights.expertCache == nil {
            marks.clear()
        } else {
            marks.write(ExpertCacheMark(modelID: weights.id, modelTitle: weights.displayName, startedAt: .now))
        }
        do {
            return try await ModelManager.shared.load(weights, temperature: temperature, topP: topP,
                                                      onProgress: onProgress)
        } catch {
            marks.clear()
            guard let fit = Self.refusedFit(of: weights, for: error) else { throw error }
            throw ModelLoadFailure(message: fit.title)
        }
    }

    /// The card's verdict when the load was refused for it. A refused context window throws the same case, but the
    /// model fits and that text says to choose a smaller window.
    private static func refusedFit(of weights: Model, for error: any Error) -> DeviceFit? {
        if error is UnsupportedGGUFChipError { return .needsNewerChip }
        guard case TonamoxError.modelTooLarge = error else { return nil }
        let sized = (weights.withLocalHeaderMetadata() ?? weights).withContextWindow(nil)
        return HardwareAnalyzer.assess(sized).fitLevel.on(.current) == .tooLarge ? .tooLarge : nil
    }
}

/// A model from disk through ModelManager. GGUF is a `.localFile` model: a missing file fails, never downloads.
/// The instance is ModelManager's cached one for its temperature; the web server's has the same GGUF context. Every
/// turn waits in the shared turnstile.
final class TonamoxReplyEngine: RememberingReplyEngine {
    private let choiceID: String
    private let turnstile: GenerationTurnstile
    private let reasoning: ResolvedReasoning
    private let engine: ReasoningEngineKind
    private let answerTokens: Int
    private let temperature: Float
    private let topP: Float?
    /// Only for a measurement: replaces the stored setting, and the reply leaves no speed on the model's card.
    private let cacheOverride: ExpertCacheSetting?
    /// Only with `cacheOverride`: replaces the stored window.
    private let windowOverride: Int?
    private var loading: Model?
    private(set) var lastReplyReasoningCut = false
    private(set) var lastReplyLimit: ReplyBudget.Clamp?
    private(set) var lastReplyFilledWindow: Int?
    private(set) var lastReplyCutAt: Int?
    private(set) var lastReplyRuntime: BackendRuntimeReport?
    private var statsSlot = LatestReplySlot<GenerationStats>()
    var lastReplyStats: GenerationStats? { statsSlot.latest }
    private var loadSlot = LatestReplySlot<BatteryModelLoad>()
    var lastReplyLoad: BatteryModelLoad? { loadSlot.latest }
    private var resourcesSlot = LatestReplySlot<ProbeResources>()
    var lastReplyResources: ProbeResources? { resourcesSlot.latest }
    private var turnSlot = LatestReplySlot<Bool>()
    var isWaitingForTurn: Bool { turnSlot.latest == false }

    init(choiceID: String, turnstile: GenerationTurnstile, reasoning: ResolvedReasoning, engine: ReasoningEngineKind,
         answerTokens: Int, temperature: Float, topP: Float? = nil, cacheOverride: ExpertCacheSetting? = nil,
         windowOverride: Int? = nil) {
        self.choiceID = choiceID
        self.turnstile = turnstile
        self.reasoning = reasoning
        self.engine = engine
        self.answerTokens = answerTokens
        self.temperature = temperature
        self.topP = topP
        self.cacheOverride = cacheOverride
        self.windowOverride = windowOverride
    }

    /// The resolved choice's budgets, bounded by the loaded model's window (``ReplyBudget/planned``).
    static func budget(
        for llm: Tonamox, prompt: String, systemPrompt: String, history: [RememberedExchange],
        reasoning: ResolvedReasoning, engine: ReasoningEngineKind, answerTokens: Int
    ) -> (budget: ReplyBudget, options: ReasoningOptions) {
        let plan = ReplyBudget.planned(
            answer: answerTokens, resolved: reasoning, engine: engine,
            enforcesBudget: llm.reasoningSupport.enforcesBudget, window: llm.contextWindow,
            promptTokens: ReplyBudget.estimatedPromptTokens(systemPrompt: systemPrompt, prompt: prompt,
                                                            history: history))
        return (plan.budget, ReasoningControls.options(plan.request))
    }

    /// The window a finished reply may have filled. Only llama.cpp's measured stream counts one piece per token and
    /// stops at a full window; MLX's rotating cache drops old context instead.
    static func filledWindow(of llm: Tonamox, prompt: String, systemPrompt: String, history: [RememberedExchange],
                             answerLimit: Int) -> Int? {
        guard let window = llm.contextWindow, let stats = llm.lastGenerationStats, stats.source == .measured else {
            return nil
        }
        let maximum = ReplyBudget.fullWindowPromptTokens(systemPrompt: systemPrompt, prompt: prompt, history: history)
        let answered = llm.lastReasoningTurn?.answerTokens ?? stats.generatedTokens
        let filled = ReplyBudget.mayHaveFilledWindow(window: window, maximumPromptTokens: maximum,
                                                     decoded: stats.generatedTokens, answered: answered,
                                                     answerLimit: answerLimit)
        return filled ? window : nil
    }

    /// `answerLimit` when the finished reply was stopped there. Text-length estimates (tool rounds) are not counts.
    static func cutAt(of llm: Tonamox, answerLimit: Int) -> Int? {
        let stats = llm.lastGenerationStats
        let generated = stats?.source == .estimated ? nil : stats?.generatedTokens
        let reached = ReplyBudget.reachedAnswerLimit(
            answerLimit, answerTokens: llm.lastReasoningTurn?.answerTokens, generatedTokens: generated,
            enforcesReasoningBudget: llm.reasoningSupport.enforcesBudget)
        return reached ? answerLimit : nil
    }

    static var waitingText: String { String(localized: "Esperando: el servidor web está usando el modelo…") }

    func reply(to turn: ReplyTurn, remembering memory: TurnMemory?,
               progress: @escaping @MainActor (String) -> Void) async throws -> AsyncThrowingStream<String, Error> {
        let replyID = statsSlot.begin()
        let loadID = loadSlot.begin()
        let resourcesID = resourcesSlot.begin()
        let turnID = turnSlot.begin()
        let weights = try LocalModelCatalog.readyModel(for: choiceID)
        if turn.image != nil, let refusal = ChatImageSupport.refusal(for: .localModel(
            acceptsImages: weights.capabilities.contains(.vision), isGGUF: weights.format == .gguf)) {
            throw ImageNotAccepted(message: refusal)
        }
        let image = turn.image
        let turnstile = self.turnstile
        let prompt = turn.prompt
        let systemPrompt = turn.resolvedSystemPrompt
        let reasoning = self.reasoning
        let engine = self.engine
        let answerTokens = self.answerTokens
        let minimumAnswerTokens = turn.minimumAnswerTokens
        let choiceID = self.choiceID
        let temperature = self.temperature
        let topP = self.topP
        let cacheOverride = self.cacheOverride
        let windowOverride = self.windowOverride
        let recordsResources = cacheOverride != nil || MeasurementPreferences.recordsBatteryFigures
        lastReplyReasoningCut = false
        lastReplyLimit = nil
        lastReplyFilledWindow = nil
        lastReplyCutAt = nil
        turnSlot.publish(false, for: turnID)
        return AsyncThrowingStream { continuation in
            let producer = Task { @MainActor [weak self] in
                defer { self?.turnSlot.publish(nil, for: turnID) }
                do {
                    if turnstile.isBusy { progress(Self.waitingText) }
                    // The load waits in the turnstile too: it unloads every other cached model first, which must not
                    // happen while the server decodes on one. `generate` returns only after the decode stopped, so a
                    // stopped turn frees the turnstile only when the context is free.
                    try await turnstile.run {
                        self?.turnSlot.publish(true, for: turnID)
                        // A memory event may have turned the cache off while this turn waited.
                        let turnedOff = ExpertCacheTurnedOffStore().value(for: weights.id) != nil
                        let weights = if let cacheOverride {
                            weights.withExpertCache(ExpertCacheOptions(cacheOverride))
                                .withContextWindow(windowOverride ?? weights.contextWindowOverride)
                        } else {
                            turnedOff ? weights.withExpertCache(nil) : weights
                        }
                        self?.loading = weights
                        defer { self?.loading = nil }
                        let llm: Tonamox
                        do {
                            llm = try await SingleResidentLoad.load(
                                weights,
                                in: SharedModelCache(temperature: temperature, topP: topP, onProgress: progress),
                                availableMemory: HardwareProfile.availableMemoryBytes,
                                willLoad: { self?.loadSlot.publish(.unfinished, for: loadID) },
                                report: { self?.loadSlot.publish($0, for: loadID) }
                            )
                        } catch let error where ModelLoadFailure.wraps(error) {
                            throw ModelLoadFailure(message: TerminalChatViewModel.describe(error))
                        }
                        // A cancelled load can still return an instance; don't generate with it.
                        try Task.checkCancellation()
                        self?.lastReplyRuntime = llm.runtimeReport
                        let recordResources = { (meter: ReplyMeter?) in
                            guard let meter else { return }
                            let reused = llm.lastGenerationStats?.cachedPromptBytes
                            self?.resourcesSlot.publish(meter.finish(cachedPromptBytes: reused), for: resourcesID)
                        }
                        if let image {
                            let meter = recordsResources ? ReplyMeter() : nil
                            try await Self.generateVision(llm, image: image, prompt: prompt,
                                                          systemPrompt: systemPrompt, answerTokens: answerTokens) {
                                continuation.yield($0)
                            }
                            recordResources(meter)
                            self?.statsSlot.publish(llm.lastGenerationStats, for: replyID)
                            guard cacheOverride == nil else { return }
                            MeasuredDecodeStore.record(
                                llm.lastGenerationStats, for: choiceID, reasoningCounts: false,
                                contextWindow: llm.contextWindow, thinks: false)
                            return
                        }
                        let selection = memory?.request.selection(
                            window: llm.contextWindow, answer: answerTokens, resolved: reasoning, engine: engine,
                            enforcesBudget: llm.reasoningSupport.enforcesBudget, systemPrompt: systemPrompt,
                            prompt: prompt)
                        let history = selection?.exchanges ?? []
                        let (budget, options) = Self.budget(for: llm, prompt: prompt, systemPrompt: systemPrompt,
                                                            history: history, reasoning: reasoning, engine: engine,
                                                            answerTokens: answerTokens)
                        self?.lastReplyLimit = budget.limit
                        if let refusal = budget.limit?.refusal { throw ReplyBudgetRefusal(message: refusal) }
                        if let limit = budget.limit, let minimumAnswerTokens,
                           limit.leavesLess(than: minimumAnswerTokens) {
                            throw ReplyBudgetRefusal(message: limit.note ?? "")
                        }
                        if let selection { memory?.onSelection(selection) }
                        // The template opened the block in the prompt: without the tag, reasoning cut off by the
                        // token limit would read as the answer and its fences as commands.
                        let opened = llm.promptOpenedReasoningTag(for: options) ?? ""
                        if !opened.isEmpty { continuation.yield(opened) }
                        do {
                            defer { if let kept = llm.lastHistoryKept { memory?.onKept(kept) } }
                            let meter = recordsResources ? ReplyMeter() : nil
                            try await Self.generate(llm, prompt: prompt, history: history, systemPrompt: systemPrompt,
                                                    maxTokens: budget.answerTokens,
                                                    reasoning: options) { continuation.yield($0) }
                            recordResources(meter)
                            self?.lastReplyReasoningCut = llm.lastReasoningTurn?.wasCut ?? false
                            let read = history.suffix(llm.lastHistoryKept ?? history.count)
                            self?.lastReplyFilledWindow = Self.filledWindow(of: llm, prompt: prompt,
                                                                            systemPrompt: systemPrompt,
                                                                            history: Array(read),
                                                                            answerLimit: budget.answerTokens)
                            self?.lastReplyCutAt = Self.cutAt(of: llm, answerLimit: budget.answerTokens)
                            self?.statsSlot.publish(llm.lastGenerationStats, for: replyID)
                            guard cacheOverride == nil else { return }
                            MeasuredDecodeStore.record(
                                llm.lastGenerationStats, for: choiceID,
                                reasoningCounts: llm.reasoningSupport.enforcesBudget,
                                contextWindow: llm.contextWindow,
                                thinks: llm.reasoningSupport.canDisableThinking
                                    || (llm.lastReasoningTurn?.reasoningTokens ?? 0) > 0)
                        } catch let stop as GenerationInterrupted where !opened.isEmpty {
                            throw GenerationInterrupted(reason: stop.reason, partialText: opened + stop.partialText)
                        }
                    }
                    continuation.finish()
                } catch ServedModelError.busy {
                    continuation.finish(throwing: LocalTurnError.serverBusy)
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in producer.cancel() }
        }
    }

    func cancelLoad() {
        guard let loading else { return }
        ModelManager.shared.cancelLoad(loading)
    }

    /// Without earlier turns, the plain single-turn call.
    private static func generate(_ llm: Tonamox, prompt: String, history: [RememberedExchange], systemPrompt: String,
                                 maxTokens: Int, reasoning: ReasoningOptions,
                                 onPiece: @escaping @MainActor (String) -> Void) async throws {
        guard !history.isEmpty else {
            return try await llm.generate(prompt, systemPrompt: systemPrompt, maxTokens: maxTokens,
                                          reasoning: reasoning, onPiece: onPiece)
        }
        let earlier = history.map { ChatExchange(question: $0.question, answer: $0.answer) }
        try await llm.generate(prompt, history: earlier, systemPrompt: systemPrompt, maxTokens: maxTokens,
                               reasoning: reasoning, onPiece: onPiece)
    }

    /// The SDK's image path takes no system prompt and no reasoning options, so the system prompt goes in front of
    /// the question and the answer limit is the plain one.
    static func generateVision(_ llm: Tonamox, image: PreparedChatImage, prompt: String, systemPrompt: String,
                               answerTokens: Int, onPiece: @escaping @MainActor (String) -> Void) async throws {
        guard let picture = UIImage(data: image.jpegData) else {
            throw ImageNotAccepted(message: ChatImageText.unreadable)
        }
        let text = systemPrompt.isEmpty ? prompt : systemPrompt + "\n\n" + prompt
        try await llm.generateVision(text, image: picture, maxTokens: answerTokens, onPiece: onPiece)
    }
}

/// The model could not be loaded, so every later turn would fail the same way: the battery stops on it, unlike on
/// an error of one turn. Its text is the load error's.
struct ModelLoadFailure: LocalizedError {
    let message: String

    var errorDescription: String? { message }

    /// Cancellation, a background stop and a busy server keep their own handling.
    static func wraps(_ error: any Error) -> Bool {
        !(error is CancellationError || error is GenerationInterrupted || error is ServedModelError)
    }
}

/// The prompt leaves no room for an answer in the model's window, or less than the turn asks for; nothing was decoded.
struct ReplyBudgetRefusal: LocalizedError {
    let message: String

    var errorDescription: String? { message }
}

enum LocalTurnError: LocalizedError {
    case serverBusy

    var errorDescription: String? {
        switch self {
        case .serverBusy:
            String(localized: "El servidor web está usando el modelo y tiene peticiones en cola. Espera un momento y vuelve a enviar.")
        }
    }
}

/// Waits in the shared turnstile like the on-disk engine, since the web server can serve Apple Intelligence too.
@available(iOS 27, *)
final class AppleReplyEngine: ReplyEngine {
    private let turnstile: GenerationTurnstile
    private let answerTokens: Int
    private let temperature: Float

    init(turnstile: GenerationTurnstile, answerTokens: Int, temperature: Float) {
        self.turnstile = turnstile
        self.answerTokens = answerTokens
        self.temperature = temperature
    }

    func reply(to turn: ReplyTurn, progress: @escaping @MainActor (String) -> Void) async throws
        -> AsyncThrowingStream<String, Error> {
        let image = try turn.image.map(Self.cgImage)
        let session = try AISession(instructions: turn.resolvedSystemPrompt)
        let prompt = turn.prompt
        // `streamDeltas` returns only once the model stopped, so a stopped turn frees the turnstile after its decode.
        #if canImport(FoundationModels)
        let options = GenerationOptions(
            temperature: Double(temperature),
            maximumResponseTokens: answerTokens
        )
        let generate: (@Sendable (String) -> Void) async throws -> Void = { onDelta in
            if let image {
                try await session.streamDeltas(prompt, image: image, options: options, onDelta: onDelta)
            } else {
                try await session.streamDeltas(prompt, options: options, onDelta: onDelta)
            }
        }
        #else
        let generate: (@Sendable (String) -> Void) async throws -> Void = {
            try await session.streamDeltas(prompt, onDelta: $0)
        }
        #endif
        let turnstile = self.turnstile
        return AsyncThrowingStream { continuation in
            let producer = Task { @MainActor in
                do {
                    if turnstile.isBusy { progress(TonamoxReplyEngine.waitingText) }
                    try await turnstile.run {
                        try await generate { _ = continuation.yield($0) }
                    }
                    continuation.finish()
                } catch ServedModelError.busy {
                    continuation.finish(throwing: LocalTurnError.serverBusy)
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in producer.cancel() }
        }
    }

    /// Refuses before a session exists when the system model takes no images on this OS.
    private static func cgImage(_ image: PreparedChatImage) throws -> CGImage {
        if let refusal = ChatImageSupport.refusal(for: .appleIntelligence(acceptsImages: AISession.acceptsImages)) {
            throw ImageNotAccepted(message: refusal)
        }
        guard let picture = UIImage(data: image.jpegData)?.cgImage else {
            throw ImageNotAccepted(message: ChatImageText.unreadable)
        }
        return picture
    }

    func cancelLoad() {}
}

/// A remote model the user picked. Every turn goes through `RemoteEscalation` with `.always`: policy and cost cap
/// first, then the Spanish consent sheet with the exact payload. The answer only proposes commands, like any other.
final class RemoteReplyEngine: ReplyEngine {
    private let kind: RemoteEngineKind
    /// Plus ``reasoningAllowance``: the output the consent sheet shows and the cost cap projects.
    private let answerTokens: Int
    private let temperature: Float
    /// nil sends no reasoning field: the provider's default.
    private let reasoning: RemoteReasoning?
    /// Output tokens for the model's thinking, so it does not eat the answer.
    private let reasoningAllowance: Int
    private var accountingSlot = LatestReplySlot<RemoteReplyAccounting>()
    private var producer: Task<Void, Never>?
    var lastReplyRemoteAccounting: RemoteReplyAccounting? { accountingSlot.latest }
    private(set) var lastReplySentInClear = false

    func finishLastReply() async {
        await producer?.value
    }

    init(kind: RemoteEngineKind, answerTokens: Int, temperature: Float, reasoning: ResolvedReasoning = .init()) {
        self.kind = kind
        self.answerTokens = answerTokens
        self.temperature = temperature
        self.reasoning = ReasoningControls.remoteReasoning(reasoning)
        reasoningAllowance = reasoning.allowance ?? 0
    }

    func reply(to turn: ReplyTurn, progress: @escaping @MainActor (String) -> Void) async throws
        -> AsyncThrowingStream<String, Error> {
        // Begun before any throw, so a declined consent does not settle the previous reply's accounting again.
        let replyID = accountingSlot.begin()
        producer = nil
        lastReplySentInClear = false
        if turn.image != nil, let refusal = ChatImageSupport.refusal(for: Self.imageEngine(kind)) {
            throw ImageNotAccepted(message: refusal)
        }
        let target = try RemoteTargets.target(for: kind)
        progress(String(localized: "Esperando tu confirmación…"))
        let authorized: RemoteEscalation.Authorized
        do {
            var made = try await RemoteEscalation.authorize(
                target: target,
                systemPrompt: turn.resolvedSystemPrompt,
                question: turn.prompt,
                maxTokens: Self.requestMaxTokens(kind, planned: answerTokens + reasoningAllowance),
                consentRule: .always,
                disclosures: RemoteTurnDisclosure.lines(
                    pastedOutputBytes: turn.pastedOutputBytes, isCloud: !target.isLocalNetwork,
                    includesCapturedCommand: turn.includesCapturedCommand, image: turn.image,
                    reasoningAllowance: reasoningAllowance),
                temperature: temperature,
                reasoning: reasoning,
                image: turn.image.map { RemoteImage(data: $0.jpegData, mediaType: "image/jpeg") }
            )
            made.usesResponseCache = !turn.bypassesResponseCache
            authorized = made
        } catch let failure as RemoteEscalation.Failure {
            throw RemoteReplyError(failure)
        }
        let sendsInClear = RemoteTargets.sendsInClearToEncryptedModel(
            providerID: target.provider.id, modelID: target.modelID)
        let kind = self.kind
        let presetID: ProviderPresetID? = if case .preset(let id) = kind { id } else { nil }
        let (stream, continuation) = AsyncThrowingStream<String, Error>.makeStream()
        let feed = DeltaFeed(continuation: continuation)
        let producer = Task { @MainActor [weak self] in
            var record: CostLedger.Record?
            do {
                let result = try await authorized.send(onToken: { feed.take($0) }, onRecord: { record = $0 })
                self?.lastReplySentInClear = VenicePlaintextSend.marksTurn(
                    applies: sendsInClear, fromCache: result.fromCache)
                self?.accountingSlot.publish(RemoteReplyAccounting(
                    presetID: presetID, costRecord: result.costRecord, responseInfo: result.responseInfo,
                    fromCache: result.fromCache, limit: nil, succeeded: true), for: replyID)
                // The cache path reports the answer once; for a streamed one this repeats the last update.
                feed.take(result.answer)
                feed.finish()
            } catch TonamoxError.remoteFailed(let status, let body) {
                let failure = RemoteTargets.httpFailure(kind: kind, status: status, body: body)
                self?.lastReplySentInClear = VenicePlaintextSend.marksTurn(applies: sendsInClear, fromCache: false)
                self?.accountingSlot.publish(RemoteReplyAccounting(
                    presetID: presetID, costRecord: record, responseInfo: nil, fromCache: false,
                    limit: failure.limit), for: replyID)
                feed.finish(throwing: RemoteReplyError.serverStatus(failure))
            } catch {
                self?.lastReplySentInClear = VenicePlaintextSend.marksTurn(applies: sendsInClear, fromCache: false)
                self?.accountingSlot.publish(RemoteReplyAccounting(
                    presetID: presetID, costRecord: record, responseInfo: nil, fromCache: false, limit: nil),
                    for: replyID)
                feed.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in producer.cancel() }
        self.producer = producer
        return stream
    }

    func cancelLoad() {
        HybridSettings.shared.consent.declinePending()
    }

    static func requestMaxTokens(_ kind: RemoteEngineKind, planned: Int) -> Int {
        switch kind {
        case .preset(let id): ProviderPreset.preset(id).requestMaxTokens(planned)
        case .compatibleServer: planned
        }
    }

    private static func imageEngine(_ kind: RemoteEngineKind) -> ChatImageEngine {
        switch kind {
        case .preset(let id): .remotePreset(id)
        case .compatibleServer: .compatibleServer
        }
    }
}

/// `RemoteBackend` reports the whole answer so far on each token; the chat appends, so it needs deltas.
private final class DeltaFeed {
    private let continuation: AsyncThrowingStream<String, Error>.Continuation
    private var differ = CumulativeTextDiffer()
    private var isDone = false

    init(continuation: AsyncThrowingStream<String, Error>.Continuation) {
        self.continuation = continuation
    }

    func take(_ cumulative: String) {
        guard !isDone else { return }
        switch differ.next(cumulative) {
        case .append(let delta):
            if !delta.isEmpty { continuation.yield(delta) }
        case .diverged:
            finish(throwing: RemoteReplyError.inconsistentStream)
        }
    }

    func finish(throwing error: (any Error)? = nil) {
        guard !isDone else { return }
        isDone = true
        continuation.finish(throwing: error)
    }
}

enum RemoteReplyError: LocalizedError, Equatable {
    case refused(UserRequestRefusal)
    case declined
    case busy
    case serverStatus(RemoteHTTPFailure)
    case missingKey(provider: String)
    case modelNotChosen(provider: String)
    case serverNotConfigured
    case inconsistentStream

    init(_ failure: RemoteEscalation.Failure) {
        switch failure {
        case .refused(let refusal): self = .refused(refusal)
        case .declined: self = .declined
        case .busy: self = .busy
        }
    }

    var errorDescription: String? {
        switch self {
        case .refused(.policyOff): String(localized: "El envío remoto está desactivado en «Claves API y envío remoto».")
        case .refused(.cloudNotAllowed):
            String(localized: "Activa «Permitir proveedores en la nube» en «Claves API y envío remoto» para usar este motor.")
        case .refused(.offline): String(localized: "Sin conexión: el motor en la nube no está disponible.")
        case .refused(.overCostCap):
            String(localized: "Superarías el límite de gasto de la sesión. Súbelo en «Claves API y envío remoto» o empieza una sesión nueva.")
        case .declined: String(localized: "No se envió nada: rechazaste el envío.")
        case .busy: String(localized: "No se envió nada: ya hay otra petición de permiso abierta.")
        case .serverStatus(let failure): failure.message
        case .missingKey(let provider):
            String(localized: "Falta la clave de \(provider). Añádela en «Claves API y envío remoto» › «Proveedores».")
        case .modelNotChosen(let provider):
            String(localized: "Elige el modelo de \(provider) con el botón de información (i) de su fila en «Selecciona un modelo».")
        case .serverNotConfigured: String(localized: "Configura el servidor compatible con OpenAI antes de usarlo.")
        case .inconsistentStream: String(localized: "La respuesta remota cambió a mitad de camino; se descartó el resto.")
        }
    }
}

#if DEBUG
/// Deterministic engine for the end-to-end test: the prompt comes back as a one-line bash block. It picks earlier
/// turns like a model with a window of 4,096 tokens, and a prompt that starts with «memoria?» lists their questions.
final class EchoReplyEngine: RememberingReplyEngine {
    private static let window = 4096
    private static let memoryQuestion = "memoria?"

    private let answerTokens: Int
    private let reasoning: ResolvedReasoning

    init(answerTokens: Int, reasoning: ResolvedReasoning) {
        self.answerTokens = answerTokens
        self.reasoning = reasoning
    }

    static func echoReply(for prompt: String) -> String {
        "```bash\n" + prompt + "\n```"
    }

    /// The questions received, numbered; the first line is their count.
    private static func memoryReply(_ exchanges: [RememberedExchange]) -> String {
        let questions = exchanges.enumerated().map { "\($0.offset + 1). \($0.element.question)" }
        return (["\(memoryQuestion) \(exchanges.count)"] + questions).joined(separator: "\n\n")
    }

    func reply(to turn: ReplyTurn, remembering memory: TurnMemory?,
               progress: @escaping @MainActor (String) -> Void) async throws -> AsyncThrowingStream<String, Error> {
        let selection = memory?.request.selection(
            window: Self.window, answer: answerTokens, resolved: reasoning, engine: .gguf, enforcesBudget: true,
            systemPrompt: turn.resolvedSystemPrompt, prompt: turn.prompt)
        if let selection { memory?.onSelection(selection) }
        if let chunks = Self.reasoningChunks(for: turn.prompt) {
            return AsyncThrowingStream { continuation in
                let producer = Task {
                    for chunk in chunks where !Task.isCancelled {
                        continuation.yield(chunk)
                        try? await Task.sleep(for: .milliseconds(50))
                    }
                    continuation.finish()
                }
                continuation.onTermination = { _ in producer.cancel() }
            }
        }
        let text = turn.prompt.lowercased().hasPrefix(Self.memoryQuestion)
            ? Self.memoryReply(selection?.exchanges ?? []) : Self.echoReply(for: turn.prompt)
        return AsyncThrowingStream { continuation in
            continuation.yield(text)
            continuation.finish()
        }
    }

    /// Exercises the reasoning view without a model: a prompt that starts with `<think>` comes back verbatim, the
    /// two characters `\n` as line breaks, in three-character chunks so tags arrive split.
    static func reasoningChunks(for prompt: String) -> [String]? {
        guard prompt.hasPrefix("<think>") else { return nil }
        let characters = Array(prompt.replacingOccurrences(of: "\\n", with: "\n"))
        return stride(from: 0, to: characters.count, by: 3).map { start in
            String(characters[start..<min(start + 3, characters.count)])
        }
    }

    func cancelLoad() {}
}
#endif
