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
}

/// Produces one reply for one prompt. v1 is single-turn: no engine receives history.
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
}

extension ReplyEngine {
    var lastReplyReasoningCut: Bool { false }
    var lastReplyLimit: ReplyBudget.Clamp? { nil }
    var lastReplyFilledWindow: Int? { nil }
    var lastReplyCutAt: Int? { nil }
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
    /// `reasoning` and `topP` apply to on-disk models only; `length` and `temperature` to every engine. The chat
    /// passes ``chatSampling(for:)``, the battery its own temperature; the web server keeps the default.
    static func make(for choice: ModelChoice, turnstile: GenerationTurnstile,
                     reasoning: ReasoningSetting = reasoningSetting,
                     length: ReplyLength = replyLength,
                     temperature: Float = defaultTemperature,
                     topP: Float? = nil) throws -> any ReplyEngine {
        switch choice.kind {
        case .onDisk:
            return TonamoxReplyEngine(choiceID: choice.id, turnstile: turnstile, reasoning: reasoning,
                                      answerTokens: length.tokens, temperature: temperature, topP: topP)
        case .appleIntelligence:
            guard #available(iOS 27, *) else { throw CatalogError.appleNeedsNewerSystem }
            return AppleReplyEngine(turnstile: turnstile, answerTokens: length.tokens, temperature: temperature)
        case .remote(let kind):
            return RemoteReplyEngine(kind: kind, answerTokens: length.tokens, temperature: temperature)
        #if DEBUG
        case .echo:
            return EchoReplyEngine()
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
/// releasing unloads instances a decode could otherwise be using. An instance at another temperature is not
/// resident, so loading this one releases it first.
struct SharedModelCache: ResidentModelCache {
    var temperature = ReplyEngines.defaultTemperature
    /// Nil: the backend default, as the web server loads it.
    var topP: Float?
    let onProgress: (@MainActor (String) -> Void)?

    func isResident(_ weights: Model) -> Bool {
        ModelManager.shared.isLoaded(weights, temperature: temperature, topP: topP)
    }

    func releaseAll() async -> Bool {
        await ModelManager.shared.evictAllAndWait() == .released
    }

    func releaseAllButMostRecent() {
        ModelManager.shared.evictAllButMostRecent()
    }

    func load(_ weights: Model) async throws -> Tonamox {
        try await ModelManager.shared.load(weights, temperature: temperature, topP: topP, onProgress: onProgress)
    }
}

/// A model from disk through ModelManager. GGUF is a `.localFile` model: a missing file fails, never downloads.
/// The instance is ModelManager's cached one, which the web server serves too; every turn waits in the shared
/// turnstile.
final class TonamoxReplyEngine: ReplyEngine {
    private let choiceID: String
    private let turnstile: GenerationTurnstile
    private let reasoning: ReasoningSetting
    private let answerTokens: Int
    private let temperature: Float
    private let topP: Float?
    private var loading: Model?
    private(set) var lastReplyReasoningCut = false
    private(set) var lastReplyLimit: ReplyBudget.Clamp?
    private(set) var lastReplyFilledWindow: Int?
    private(set) var lastReplyCutAt: Int?

    init(choiceID: String, turnstile: GenerationTurnstile, reasoning: ReasoningSetting, answerTokens: Int,
         temperature: Float, topP: Float? = nil) {
        self.choiceID = choiceID
        self.turnstile = turnstile
        self.reasoning = reasoning
        self.answerTokens = answerTokens
        self.temperature = temperature
        self.topP = topP
    }

    /// The setting's budgets, bounded by the loaded model's window (``ReplyBudget/planned``).
    static func budget(for llm: Tonamox, prompt: String, systemPrompt: String, reasoning: ReasoningSetting,
                       answerTokens: Int) -> (budget: ReplyBudget, options: ReasoningOptions) {
        let plan = ReplyBudget.planned(
            answer: answerTokens, reasoning: reasoning, enforcesBudget: llm.reasoningSupport.enforcesBudget,
            window: llm.contextWindow,
            promptTokens: ReplyBudget.estimatedPromptTokens(systemPrompt: systemPrompt, prompt: prompt))
        return (plan.budget, plan.reasoningRequest.map(ReasoningOptions.budgeted) ?? .disabled)
    }

    /// The window a finished reply may have filled. Only llama.cpp's measured stream counts one piece per token and
    /// stops at a full window; MLX's rotating cache drops old context instead.
    static func filledWindow(of llm: Tonamox, prompt: String, systemPrompt: String, answerLimit: Int) -> Int? {
        guard let window = llm.contextWindow, let stats = llm.lastGenerationStats, stats.source == .measured else {
            return nil
        }
        let maximum = ReplyBudget.maximumPromptTokens(systemPrompt: systemPrompt, prompt: prompt)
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

    static let waitingText = "Esperando: el servidor web está usando el modelo…"

    func reply(to turn: ReplyTurn, progress: @escaping @MainActor (String) -> Void) async throws
        -> AsyncThrowingStream<String, Error> {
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
        let answerTokens = self.answerTokens
        let choiceID = self.choiceID
        let temperature = self.temperature
        let topP = self.topP
        lastReplyReasoningCut = false
        lastReplyLimit = nil
        lastReplyFilledWindow = nil
        lastReplyCutAt = nil
        return AsyncThrowingStream { continuation in
            let producer = Task { @MainActor [weak self] in
                do {
                    if turnstile.isBusy { progress(Self.waitingText) }
                    // The load waits in the turnstile too: it unloads every other cached model first, which must not
                    // happen while the server decodes on one. `generate` returns only after the decode stopped, so a
                    // stopped turn frees the turnstile only when the context is free.
                    try await turnstile.run {
                        self?.loading = weights
                        defer { self?.loading = nil }
                        let llm: Tonamox
                        do {
                            llm = try await SingleResidentLoad.load(
                                weights, in: SharedModelCache(temperature: temperature, topP: topP, onProgress: progress)
                            )
                        } catch let error where ModelLoadFailure.wraps(error) {
                            throw ModelLoadFailure(message: TerminalChatViewModel.describe(error))
                        }
                        // A cancelled load can still return an instance; don't generate with it.
                        try Task.checkCancellation()
                        if let image {
                            try await Self.generateVision(llm, image: image, prompt: prompt,
                                                          systemPrompt: systemPrompt, answerTokens: answerTokens) {
                                continuation.yield($0)
                            }
                            MeasuredDecodeStore.record(
                                llm.lastGenerationStats, for: choiceID, reasoningCounts: false,
                                contextWindow: llm.contextWindow, thinks: false)
                            return
                        }
                        let (budget, options) = Self.budget(for: llm, prompt: prompt, systemPrompt: systemPrompt,
                                                            reasoning: reasoning, answerTokens: answerTokens)
                        self?.lastReplyLimit = budget.limit
                        if let refusal = budget.limit?.refusal { throw ReplyBudgetRefusal(message: refusal) }
                        // The template opened the block in the prompt: without the tag, reasoning cut off by the
                        // token limit would read as the answer and its fences as commands.
                        let opened = llm.promptOpenedReasoningTag(for: options) ?? ""
                        if !opened.isEmpty { continuation.yield(opened) }
                        do {
                            try await llm.generate(prompt, systemPrompt: systemPrompt,
                                                   maxTokens: budget.answerTokens,
                                                   reasoning: options) { continuation.yield($0) }
                            self?.lastReplyReasoningCut = llm.lastReasoningTurn?.wasCut ?? false
                            self?.lastReplyFilledWindow = Self.filledWindow(of: llm, prompt: prompt,
                                                                            systemPrompt: systemPrompt,
                                                                            answerLimit: budget.answerTokens)
                            self?.lastReplyCutAt = Self.cutAt(of: llm, answerLimit: budget.answerTokens)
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

/// The prompt leaves no room for an answer in the model's window; nothing was decoded.
struct ReplyBudgetRefusal: LocalizedError {
    let message: String

    var errorDescription: String? { message }
}

enum LocalTurnError: LocalizedError {
    case serverBusy

    var errorDescription: String? {
        switch self {
        case .serverBusy:
            "El servidor web está usando el modelo y tiene peticiones en cola. Espera un momento y vuelve a enviar."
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
    /// Also the output the consent sheet shows and the cost cap projects.
    private let answerTokens: Int
    private let temperature: Float

    init(kind: RemoteEngineKind, answerTokens: Int, temperature: Float) {
        self.kind = kind
        self.answerTokens = answerTokens
        self.temperature = temperature
    }

    func reply(to turn: ReplyTurn, progress: @escaping @MainActor (String) -> Void) async throws
        -> AsyncThrowingStream<String, Error> {
        if turn.image != nil, let refusal = ChatImageSupport.refusal(for: Self.imageEngine(kind)) {
            throw ImageNotAccepted(message: refusal)
        }
        let target = try RemoteTargets.target(for: kind)
        progress("Esperando tu confirmación…")
        let authorized: RemoteEscalation.Authorized
        do {
            authorized = try await RemoteEscalation.authorize(
                target: target,
                systemPrompt: turn.resolvedSystemPrompt,
                question: turn.prompt,
                maxTokens: answerTokens,
                consentRule: .always,
                disclosures: RemoteTurnDisclosure.lines(
                    pastedOutputBytes: turn.pastedOutputBytes, isCloud: !target.isLocalNetwork,
                    includesCapturedCommand: turn.includesCapturedCommand, image: turn.image),
                temperature: temperature,
                image: turn.image.map { RemoteImage(data: $0.jpegData, mediaType: "image/jpeg") }
            )
        } catch let failure as RemoteEscalation.Failure {
            throw RemoteReplyError(failure)
        }
        return AsyncThrowingStream { continuation in
            let feed = DeltaFeed(continuation: continuation)
            let producer = Task { @MainActor in
                do {
                    let result = try await authorized.send { feed.take($0) }
                    // The cache path reports the answer once; for a streamed one this repeats the last update.
                    feed.take(result.answer)
                    feed.finish()
                } catch TonamoxError.remoteFailed(let status, _) {
                    // The body is server-controlled text; show only the status.
                    feed.finish(throwing: RemoteReplyError.serverStatus(status))
                } catch {
                    feed.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in producer.cancel() }
        }
    }

    func cancelLoad() {
        HybridSettings.shared.consent.declinePending()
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
    case serverStatus(Int)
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
        case .refused(.policyOff): "El envío remoto está desactivado en «Claves API y envío remoto»."
        case .refused(.cloudNotAllowed):
            "Activa «Allow cloud providers» en «Claves API y envío remoto» para usar este motor."
        case .refused(.offline): "Sin conexión: el motor en la nube no está disponible."
        case .refused(.overCostCap):
            "Superarías el límite de gasto de la sesión. Súbelo en «Claves API y envío remoto» o empieza una "
                + "sesión nueva."
        case .declined: "No se envió nada: rechazaste el envío."
        case .busy: "No se envió nada: ya hay otra petición de permiso abierta."
        case .serverStatus(let status) where (300..<400).contains(status):
            "El servidor intentó redirigir la petición a otra dirección (código \(status)); no se siguió."
        case .serverStatus(let status) where status < 0: "El servidor no devolvió una respuesta HTTP."
        case .serverStatus(let status): "El servidor respondió con un error (código \(status))."
        case .missingKey(let provider):
            "Falta la clave de \(provider). Añádela en «Claves API y envío remoto» › «Proveedores»."
        case .modelNotChosen(let provider):
            "Elige el modelo de \(provider) con el botón de información (i) de su fila en «Selecciona un modelo»."
        case .serverNotConfigured: "Configura el servidor compatible con OpenAI antes de usarlo."
        case .inconsistentStream: "La respuesta remota cambió a mitad de camino; se descartó el resto."
        }
    }
}

#if DEBUG
/// Deterministic engine for the end-to-end test: the prompt comes back as a one-line bash block.
final class EchoReplyEngine: ReplyEngine {
    static func echoReply(for prompt: String) -> String {
        "```bash\n" + prompt + "\n```"
    }

    func reply(to turn: ReplyTurn, progress: @escaping @MainActor (String) -> Void) async throws
        -> AsyncThrowingStream<String, Error> {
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
        let text = Self.echoReply(for: turn.prompt)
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
