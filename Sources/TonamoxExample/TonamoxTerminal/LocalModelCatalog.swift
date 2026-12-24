import Foundation
import TerminalBridgeKit
import TonamoxAppleIntelligence
import TonamoxCore
#if canImport(FoundationModels)
import FoundationModels
#endif

/// One row of the model picker.
struct ModelChoice: Identifiable, Hashable {
    enum ChoiceKind: Hashable {
        /// Weights already on disk. GGUF entries are always `.localFile` models, so loading one cannot download.
        case onDisk(Model)
        case appleIntelligence
        /// Sent off the device after consent on every turn; never a default choice.
        case remote(RemoteEngineKind)
        #if DEBUG
        case echo
        #endif
    }

    let id: String
    let title: String
    /// One line: format, quantization and size, or the model id for a remote engine.
    let detail: String
    let kind: ChoiceKind
    /// Decides the sheet group and the chip's "where it runs" word.
    let source: ModelEngineSource
    /// A ``ModifiedModelHeuristic`` term in the weights' names, or a catalogue entry flagged `Model.isUncensored`.
    var safetyFiltersRemoved = false
    /// What `detail` is built from; nil for Apple, remote and debug engines.
    var weights: LocalWeightsSummary?
    /// Shared storage's `<org>/<repo>` ("" for a file directly in its root) or the catalogue entry's repo.
    var repoID: String?
    /// The catalogue entry the weights belong to; `fileChoice` drops its metadata, so cards look it up by id.
    var catalogueID: String?
}

enum RemoteEngineKind: Hashable {
    case preset(ProviderPresetID)
    case compatibleServer
}

/// A remote engine in the picker; a locked row says why and its tap leads to what unlocks it.
struct RemoteChoiceRow: Equatable, Identifiable {
    let choice: ModelChoice
    let lock: RemoteLock?

    var id: String { choice.id }
    var blocker: String? { lock?.message }
}

enum AppleModelAvailability: Equatable {
    case available
    /// `short` fits on one line under the row; `full` is the VoiceOver hint.
    case unavailable(short: String, full: String)

    static func unavailable(_ reason: String) -> Self { .unavailable(short: reason, full: reason) }
}

/// What the picker can offer right now.
struct CatalogListing: Equatable {
    var onDevice: [ModelChoice] = []
    var ggufFiles: [ModelChoice] = []
    var apple: AppleModelAvailability = .unavailable(String(localized: "Comprobando…"))
    var debugChoices: [ModelChoice] = []
    var remote: [RemoteChoiceRow] = []
    /// False until ``LocalModelCatalog/listing()`` read the disk: an empty list then means nothing is installed.
    var isLoaded = false

    /// True when there is a model on this device; the DEBUG echo engine and remote engines do not count.
    var hasModels: Bool {
        !onDevice.isEmpty || !ggufFiles.isEmpty || apple == .available
    }

    /// Every choice that can be selected: the local ones, then the unblocked remote ones.
    var selectable: [ModelChoice] {
        defaultSelectable + remote.filter { $0.blocker == nil }.map(\.choice)
    }

    /// The local choices, in the order a default is picked. A remote engine is only ever chosen with a tap.
    var defaultSelectable: [ModelChoice] {
        let appleRows = apple == .available ? [LocalModelCatalog.appleChoice] : []
        #if DEBUG && targetEnvironment(simulator)
        // The Simulator's Apple model depends on the Mac, so the deterministic engine is the default there.
        return onDevice + ggufFiles + debugChoices + appleRows
        #else
        return onDevice + ggufFiles + appleRows + debugChoices
        #endif
    }
}

enum CatalogError: LocalizedError {
    case notOnDevice
    case mlxInSimulator
    case appleNeedsNewerSystem

    var errorDescription: String? {
        switch self {
        case .notOnDevice: String(localized: "El modelo ya no está en el dispositivo. Vuelve a descargarlo desde «Buscar en Hugging Face».")
        case .mlxInSimulator: String(localized: "Los modelos MLX no funcionan en el simulador.")
        case .appleNeedsNewerSystem: String(localized: "Apple Intelligence requiere iOS 27.")
        }
    }
}

/// Builds the local choices from what is on disk only, plus the remote rows. It never calls a download or
/// registry-refresh API.
enum LocalModelCatalog {
    static let appleChoice = ModelChoice(
        id: "apple",
        title: "Apple Intelligence",
        detail: ModelPickerText.appleDetail,
        kind: .appleIntelligence,
        source: .apple
    )

    #if DEBUG
    static let echoChoice = ModelChoice(
        id: "echo",
        title: String(localized: "Eco (sin modelo)"),
        detail: ModelPickerText.echoDetail,
        kind: .echo,
        source: .echo
    )
    #endif

    static func listing() -> CatalogListing {
        let disk = diskChoices()
        var listing = CatalogListing(onDevice: disk.onDevice, ggufFiles: disk.files, apple: appleAvailability())
        listing.remote = RemoteTargets.rows(policy: HybridSettings.shared.policy)
        listing.isLoaded = true
        #if DEBUG
        listing.debugChoices = [echoChoice]
        #endif
        return listing
    }

    /// Rebuilds the catalog and checks the weights again right before a load.
    static func readyModel(for choiceID: String) throws -> Model {
        let disk = diskChoices()
        let match = (disk.onDevice + disk.files).first { $0.id == choiceID }
        guard let match, case .onDisk(let weights) = match.kind else { throw CatalogError.notOnDevice }
        switch weights.format {
        case .gguf:
            guard let file = weights.localFileURL, DownloadedModels.isInstalled(at: file) else { throw CatalogError.notOnDevice }
        case .mlx:
            #if targetEnvironment(simulator)
            throw CatalogError.mlxInSimulator
            #else
            // TOCTOU: if the `.complete` marker vanishes before the load, MLXBackend would fetch the snapshot.
            guard weights.isDownloaded else { throw CatalogError.notOnDevice }
            #endif
        }
        return weights
    }

    // MARK: Disk

    private static func diskChoices() -> (onDevice: [ModelChoice], files: [ModelChoice]) {
        let flagged = SafetyFiltersMark.flaggedCatalogueFiles()
        let onDevice = Model.textModels.filter(\.isDownloaded).compactMap { catalogChoice($0, flagged: flagged) }
        let modified = uncensoredTextModels.filter(\.isDownloaded).compactMap { catalogChoice($0, flagged: flagged) }
        let documents = LocalGGUFFiles.list(in: URL.documentsDirectory, loadsSplit: DownloadedModels.isLoadable(at:))
            .compactMap { documentsChoice($0, flagged: flagged) }
        let shared = DownloadedModels.scan()
            .filter { LocalGGUFFiles.isModelFile($0.fileURL, loadsSplit: DownloadedModels.isLoadable(at:)) }
            .compactMap { sharedChoice($0, flagged: flagged) }
        // ModelManager caches by Model.id ("local__<filename>"), so a second file with the same name is left out.
        let rows = InstalledModelRows(catalogue: onDevice, modified: modified, files: documents + shared,
                                      id: modelID(of:))
        return (rows.catalogue, rows.files)
    }

    /// The chat models `Model.textModels` leaves out. Listed once on disk whatever the browser's switch says.
    static var uncensoredTextModels: [Model] {
        Model.uncensoredModels.filter { $0.category == .text }
    }

    private static func catalogChoice(_ catalogModel: Model, flagged: Set<String>) -> ModelChoice? {
        switch catalogModel.format {
        case .mlx:
            #if targetEnvironment(simulator)
            return nil
            #else
            let weights = mlxWeights(catalogModel)
            return ModelChoice(
                id: "mlx:" + catalogModel.id,
                title: catalogModel.displayName,
                detail: weights.detail,
                kind: .onDisk(catalogModel),
                source: .mlx,
                safetyFiltersRemoved: catalogModel.isUncensored || ModifiedModelHeuristic.applies(
                    repoID: catalogModel.repoID, displayName: catalogModel.displayName),
                weights: weights,
                repoID: catalogModel.repoID,
                catalogueID: catalogModel.id
            )
            #endif
        case .gguf:
            // Download records predate the draft-head rule, so a sidecar fetched earlier can still be registered.
            guard let file = catalogModel.resolvedFileURL,
                  !LocalGGUFFiles.isDraftHead(fileName: file.lastPathComponent) else { return nil }
            // `fileChoice` rebuilds the model as a local file, which drops `isUncensored`; `flagged` keeps it.
            return fileChoice(file, title: catalogModel.displayName, repoID: catalogModel.repoID,
                              catalogueID: catalogModel.id, flagged: flagged)
        }
    }

    private static func documentsChoice(_ file: URL, flagged: Set<String>) -> ModelChoice? {
        fileChoice(file, title: file.lastPathComponent, flagged: flagged)
    }

    private static func sharedChoice(_ download: DownloadedGGUF, flagged: Set<String>) -> ModelChoice? {
        fileChoice(download.fileURL, title: download.fileURL.lastPathComponent, repoID: download.repoID,
                   flagged: flagged)
    }

    private static func fileChoice(
        _ file: URL, title: String, repoID: String? = nil, catalogueID: String? = nil, flagged: Set<String>
    ) -> ModelChoice? {
        // Only the chosen window and expert cache are set here; the router reads the KV shape from the file's header
        // at load. The ceiling is the one «Contexto» offers, so a stored tier past the file's trained context reads
        // as Automático.
        guard let plain = Model.from(.localFile(file), displayName: title) else { return nil }
        let ceiling = HardwareAnalyzer.contextWindowCeiling(for: sizingModel(for: plain, catalogueID: catalogueID))
        let chosen = ContextWindowSetting.resolved(ContextWindowPreferences().setting(for: plain.id), ceiling: ceiling)
        let local = applyingStoredExpertCache(to: plain.withContextWindow(chosen.chosenTokens),
                                              catalogueID: catalogueID)
        let weights = LocalWeightsSummary(
            format: .gguf, quantization: ModelPickerText.quantization(in: file.lastPathComponent),
            byteCount: DownloadedModels.sizeOnDisk(at: file))
        return ModelChoice(
            id: "file:" + file.standardizedFileURL.path(percentEncoded: false),
            title: title,
            detail: weights.detail,
            kind: .onDisk(local),
            source: .gguf,
            safetyFiltersRemoved: ModifiedModelHeuristic.applies(
                fileName: file.lastPathComponent, repoID: repoID, displayName: title, flaggedFileNames: flagged),
            weights: weights,
            repoID: repoID,
            catalogueID: catalogueID
        )
    }

    private static func modelID(of choice: ModelChoice) -> String? {
        guard case .onDisk(let weights) = choice.kind else { return nil }
        return weights.id
    }

    // MARK: Apple

    static func appleAvailability() -> AppleModelAvailability {
        guard #available(iOS 27, *) else { return .unavailable(String(localized: "Requiere iOS 27.")) }
        switch AIAvailability.status {
        case .available:
            #if targetEnvironment(simulator)
            return SimulatorAppleProbe.shared.result
                ?? .unavailable(short: String(localized: "Comprobando…"), full: String(localized: "Comprobando con una respuesta de prueba…"))
            #else
            return .available
            #endif
        case .unavailable(let reason):
            return describeAppleReason(reason)
        }
    }

    /// Simulator only: runs the trial generation once when the system claims the model is available.
    static func checkAppleModelIfNeeded(then refresh: @escaping () -> Void) {
        #if targetEnvironment(simulator)
        guard #available(iOS 27, *), AIAvailability.status == .available else { return }
        SimulatorAppleProbe.shared.start(then: refresh)
        #endif
    }

    static func describeAppleReason(_ reason: String) -> AppleModelAvailability {
        if reason.contains("appleIntelligenceNotEnabled") {
            return .unavailable(short: String(localized: "No activado en Ajustes"),
                                full: String(localized: "Apple Intelligence no está activado en este dispositivo."))
        }
        if reason.contains("deviceNotEligible") {
            return .unavailable(short: String(localized: "No compatible con este dispositivo"),
                                full: String(localized: "Este dispositivo no es compatible con Apple Intelligence."))
        }
        if reason.contains("modelNotReady") {
            return .unavailable(short: String(localized: "Aún no está listo"), full: String(localized: "El modelo de Apple aún no está listo."))
        }
        return .unavailable(short: String(localized: "No disponible"), full: String(localized: "Apple Intelligence no está disponible (\(reason))."))
    }
}

/// Localized text for the Apple Intelligence errors the chat and the capability tests show.
enum AppleSessionErrorText {
    static func message(for error: any Error) -> String? {
        guard #available(iOS 27, *), let session = error as? AISessionError else { return nil }
        return sessionMessage(session)
    }

    // Not an overload of message(for:): with a String? result the call resolved back to the existential one and
    // recursed until the stack overflowed.
    @available(iOS 27, *)
    static func sessionMessage(_ error: AISessionError) -> String {
        // The four prompt errors can end in a reason the judge reads, which is pinned to a language.
        let (strings, locale) = (AppLanguage.current.appStrings, AppLanguage.current.appStringsLocale)
        switch error {
        case .modelUnavailable(let reason):
            guard case .unavailable(_, let full) = LocalModelCatalog.describeAppleReason(reason) else {
                return String(localized: "Apple Intelligence no está disponible.")
            }
            return full
        case .assetsUnavailable:
            return String(localized: "El modelo de Apple aún no está listo en este dispositivo (se está descargando o le faltan recursos). Prueba más tarde.")
        case .guardrailViolation:
            return String(localized: "Los filtros de seguridad de Apple Intelligence bloquearon la petición. Reformula el mensaje.",
                          bundle: strings, locale: locale)
        case .refusal:
            return String(localized: "Apple Intelligence se negó a responder a esta petición. Reformula el mensaje.",
                          bundle: strings, locale: locale)
        case .contextWindowExceeded(let limit, let tokenCount):
            return String(localized: "El mensaje no cabe en la ventana de contexto de Apple Intelligence (\(tokenCount) de \(limit) tokens). Acórtalo o pega menos salida.",
                          bundle: strings, locale: locale)
        case .unsupportedLanguage(let language):
            return String(localized: "Apple Intelligence no admite este idioma o región (\(language)).",
                          bundle: strings, locale: locale)
        case .rateLimited(let resetDate):
            guard let resetDate else {
                return String(localized: "Apple Intelligence recibió demasiadas peticiones. Espera un momento y vuelve a enviar.")
            }
            let time = resetDate.formatted(date: .omitted, time: .shortened)
            return String(localized: "Apple Intelligence recibió demasiadas peticiones. Vuelve a enviar después de las \(time).")
        case .timeout:
            return String(localized: "Apple Intelligence tardó demasiado en responder. Vuelve a enviar.")
        case .concurrentRequest:
            return String(localized: "Apple Intelligence ya está respondiendo otra petición. Espera a que termine.")
        case .generationFailed(let detail):
            return String(localized: "Apple Intelligence no pudo generar la respuesta (\(detail)).")
        }
    }
}

#if targetEnvironment(simulator)
/// The Simulator reports the system model as available even when generation fails, because it borrows
/// the Mac's Apple Intelligence; one short trial generation decides instead.
final class SimulatorAppleProbe {
    static let shared = SimulatorAppleProbe()
    static let failureReason = String(localized: "En el simulador, Apple Intelligence usa el de la Mac y no respondió a una prueba.")

    private(set) var result: AppleModelAvailability?
    private var isRunning = false

    func start(then refresh: @escaping () -> Void) {
        guard result == nil, !isRunning else { return }
        isRunning = true
        Task {
            result = await Self.trial()
            isRunning = false
            refresh()
        }
    }

    private static func trial() async -> AppleModelAvailability {
        guard #available(iOS 27, *) else { return .unavailable(String(localized: "Requiere iOS 27.")) }
        do {
            let session = try AISession(instructions: "Responde solo: ok")
            #if canImport(FoundationModels)
            _ = try await session.respond(to: "ok", options: GenerationOptions(maximumResponseTokens: 4))
            #else
            _ = try await session.respond(to: "ok")
            #endif
            return .available
        } catch {
            return .unavailable(short: String(localized: "No responde en el simulador"), full: failureReason)
        }
    }
}
#endif
