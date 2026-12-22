import Combine
import Foundation
import TerminalBridgeKit
import TonamoxCore

/// The user's generated test sets, in this app's own `UserDefaults.standard` (never the App Group), apart from the
/// battery's reports. A store this build cannot read (newer or damaged) is shown as unreadable and never overwritten.
final class GeneratedTestStore: ObservableObject {
    @Published private(set) var sets: [GeneratedTestSet]
    let unreadable: GeneratedTestArchive.Unreadable?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let decoded = GeneratedTestArchive.decode(defaults.data(forKey: GeneratedTestArchive.defaultsKey))
        sets = decoded.sets
        unreadable = decoded.unreadable
    }

    var isWritable: Bool { unreadable == nil }

    func set(withID id: UUID) -> GeneratedTestSet? {
        sets.first { $0.id == id }
    }

    /// Newest first.
    func add(_ set: GeneratedTestSet) {
        store([set] + sets)
    }

    func rename(_ id: UUID, to name: String) {
        update(id) { $0.renamed(name) }
    }

    func removeItem(_ itemID: UUID, from id: UUID) {
        update(id) { $0.removingItem(itemID) }
    }

    func record(_ run: GeneratedSetRun, setID: UUID) {
        update(setID) { $0.recording(run) }
    }

    func delete(_ id: UUID) {
        store(sets.filter { $0.id != id })
    }

    private func update(_ id: UUID, _ change: (GeneratedTestSet) -> GeneratedTestSet?) {
        guard let index = sets.firstIndex(where: { $0.id == id }), let changed = change(sets[index]) else { return }
        var updated = sets
        updated[index] = changed
        store(updated)
    }

    private func store(_ updated: [GeneratedTestSet]) {
        guard isWritable, updated != sets, let data = GeneratedTestArchive.encode(updated) else { return }
        defaults.set(data, forKey: GeneratedTestArchive.defaultsKey)
        sets = updated
    }
}

/// Sends the one generation request after the remote engines' own checks and consent sheet, then validates the
/// reply. One request per call and none while one is in flight; it never retries on its own.
@MainActor
final class GeneratedTestGenerator: ObservableObject {
    struct Outcome: Equatable {
        let request: GeneratedTestRequest
        let origin: GeneratedTestOrigin
        let validation: GeneratedTestValidation
        /// The request went in clear to a Venice model that offers end-to-end encryption.
        var sentInClear = false
    }

    enum Phase: Equatable {
        case idle
        case sending
        case finished(Outcome)
        case failed(String)
    }

    @Published private(set) var phase = Phase.idle
    private var work: Task<Void, Never>?

    var isSending: Bool { phase == .sending }

    /// The presets with a saved key and a model id; the «Otro» server, local models and Apple Intelligence never
    /// generate.
    static func availablePresets() -> [ProviderPreset] {
        ProviderPreset.all.filter { RemoteTargets.hasKey($0) && RemoteTargets.modelID(for: $0) != nil }
    }

    func generate(_ request: GeneratedTestRequest, with preset: ProviderPreset) {
        guard work == nil else { return }
        phase = .sending
        work = Task {
            phase = await Self.send(request, preset: preset)
            work = nil
        }
    }

    /// Declines a consent sheet still open and stops a request in flight; what was already sent may be billed.
    func cancel() {
        HybridSettings.shared.consent.declinePending()
        work?.cancel()
    }

    func reset() {
        guard work == nil else { return }
        phase = .idle
    }

    private static func send(_ request: GeneratedTestRequest, preset: ProviderPreset) async -> Phase {
        // Set once consent is given; a failed send keeps it, as the request may already have reached Venice.
        var sendsInClear = false
        do {
            let target = try RemoteTargets.target(for: .preset(preset.id))
            let authorized = try await RemoteEscalation.authorize(
                target: target,
                systemPrompt: GeneratedTestPrompt.system,
                question: GeneratedTestPrompt.user(request),
                maxTokens: preset.requestMaxTokens(GeneratedTestPrompt.maxOutputTokens),
                consentRule: .always,
                disclosures: [GeneratedTestText.whatIsSent]
            )
            sendsInClear = RemoteTargets.sendsInClearToEncryptedModel(
                providerID: target.provider.id, modelID: target.modelID)
            let result = try await authorized.send { _ in }
            let marked = VenicePlaintextSend.marksTurn(applies: sendsInClear, fromCache: result.fromCache)
            let origin = GeneratedTestOrigin(engine: preset.displayName, model: target.modelID)
            switch GeneratedTestValidator.read(result.answer, request: request) {
            case .success(let validation):
                return .finished(Outcome(request: request, origin: origin, validation: validation,
                                         sentInClear: marked))
            case .failure(let failure):
                return .failed(Self.marked(failure.reason, inClear: marked))
            }
        } catch let failure as RemoteEscalation.Failure {
            return .failed(Self.marked(RemoteReplyError(failure).errorDescription ?? "", inClear: sendsInClear))
        } catch TonamoxError.remoteFailed(let status, let body) {
            let failure = RemoteTargets.httpFailure(kind: .preset(preset.id), status: status, body: body)
            return .failed(Self.marked(RemoteReplyError.serverStatus(failure).errorDescription ?? "",
                                       inClear: sendsInClear))
        } catch is CancellationError {
            return .idle
        } catch {
            return .failed(Self.marked(TerminalChatViewModel.describe(error), inClear: sendsInClear))
        }
    }

    private static func marked(_ message: String, inClear: Bool) -> String {
        inClear ? message + "\n" + VenicePlaintextText.turnLabel : message
    }
}
