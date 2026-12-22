#if os(macOS)
import Foundation
import SwiftUI
import TerminalBridgeKit
import TerminalBridgeUSB
import TonamoxCore

enum EnrollmentStatus: Equatable {
    case idle
    case connecting
    /// The six digits both screens show, ungrouped; the owner approves on the phone.
    case comparing(String)
    case linked(String)
    case failed(String)
}

enum KeyCheckStatus: Equatable {
    case notRun
    case running
    case passed(WorkerModel, modelChanged: Bool)
    case failed(String)
}

enum LinkStep {
    case link, keyCheck, smoke, comparison
}

enum SmokeStatus: Equatable {
    case notRun
    case running
    case done(WorkerCompletion, WorkerSmokeVerdict)
    case failed(String)
}

/// Steps 3-5: link this Mac (enrollment over usbmux), check with the key, one non-streamed answer.
extension IPhoneAssistant {
    private static let endpointsKey = "tonamox.iphones.endpoints"
    static let checkTimeout: Duration = .seconds(30)
    static let smokePrompt = "Responde solo con la palabra: listo"
    static let smokeMaxTokens = 16

    var selectedEndpoint: WorkerEndpoint? {
        selectedUDID.flatMap { endpoints[$0] }
    }

    var isBusy: Bool { stepRuns.isBusy }

    /// The step whose task is running, so its own section offers «Cancelar».
    var runningStep: LinkStep? {
        guard isBusy else { return nil }
        if isComparing { return .comparison }
        if smoke == .running { return .smoke }
        if keyCheck == .running { return .keyCheck }
        switch enrollment {
        case .connecting, .comparing: return .link
        default: return nil
        }
    }

    var canLink: Bool { selectedUDID != nil && link.route.isUSB && !isBusy }

    /// Opens a tunnel to the phone's enrollment port, shows the comparison code and stores the key it gets.
    func linkThisMac() {
        guard let mux, let udid = selectedUDID, canLink else { return }
        enrollment = .connecting
        let name = macName
        let run = stepRuns.begin(udid: udid)
        stepTask = Task {
            defer { endStep(run) }
            let grant: WorkerEnrollmentGrant
            do {
                let tunnel = try await mux.connectUSB(udid: udid, port: WorkerEnrollmentConstants.port)
                grant = try await WorkerEnrollmentClient.enroll(over: BridgeChannel(connection: tunnel),
                                                                macName: name) { code in
                    await MainActor.run {
                        guard self.stepRuns.isCurrent(run) else { return }
                        self.enrollment = .comparing(code)
                    }
                }
            } catch {
                if stepRuns.isCurrent(run) { enrollment = .failed(Self.describeLink(error)) }
                return
            }
            // The key exists on the phone now: keep it for the iPhone it came from even if the owner moved on.
            let kept = keep(grant, for: udid)
            if stepRuns.isCurrent(run) {
                enrollment = kept.linked ? .linked(kept.message) : .failed(kept.message)
                keyCheck = .notRun
                smoke = .notRun
            }
        }
    }

    /// Stores a received key under `udid`; when the keychain refuses it, records the id so the owner can revoke it.
    private func keep(_ grant: WorkerEnrollmentGrant, for udid: String) -> (linked: Bool, message: String) {
        var saved = endpoints[udid] ?? WorkerEndpoint(name: "iPhone " + udid.suffix(6), udid: udid,
                                                      port: Self.phonePort)
        let shortID = WorkerEnrollmentText.shortID(grant.keyID)
        do {
            try saved.storeKey(grant.secret)
        } catch {
            saved.recordStrayKey(grant.keyID)
            store(saved)
            return (false, "El iPhone creó la clave «\(grant.label)» (id \(shortID)) pero no se pudo guardar en el "
                + "llavero de este Mac (\(Self.describe(error))). Revócala en Tonamox Remote › Servidor web › Claves "
                + "API y vuelve a vincular.")
        }
        let replaced = saved.keyID.flatMap { $0 == grant.keyID ? nil : $0 }
        saved.recordLink(keyID: grant.keyID, label: grant.label)
        store(saved)
        var message = "Clave guardada en este Mac (id \(shortID), «\(grant.label)»)."
        if let replaced {
            message += " La clave anterior (id \(WorkerEnrollmentText.shortID(replaced))) sigue válida en el iPhone: "
                + "revócala allí."
        }
        return (true, message)
    }

    /// 401 without the key, then 200 with it and an `on_device` model.
    func checkWithKey() {
        guard let udid = selectedUDID, let saved = endpoints[udid], link.route.isUSB, !isBusy else { return }
        guard let key = saved.readKey() else {
            keyCheck = .failed("No hay clave de este iPhone en el llavero: vincula este Mac (paso 3).")
            return
        }
        keyCheck = .running
        smoke = .notRun
        let api = makeAPI(udid: udid, timeout: Self.checkTimeout)
        let run = stepRuns.begin(udid: udid)
        stepTask = Task {
            defer { endStep(run) }
            do {
                let model = try await api.checkedModel(apiKey: key)
                guard stepRuns.isCurrent(run), let current = endpoints[udid] else { return }
                keyCheck = .passed(model, modelChanged: current.modelChanged(to: model))
                if current.servedModelID == nil { rememberModel(model.id, for: udid) }
            } catch {
                if stepRuns.isCurrent(run) { keyCheck = .failed(Self.describeCheck(error)) }
            }
        }
    }

    /// The owner accepts the phone's new model as the one to compare against.
    func acceptServedModel() {
        guard let udid = selectedUDID, case .passed(let model, true) = keyCheck else { return }
        rememberModel(model.id, for: udid)
        keyCheck = .passed(model, modelChanged: false)
    }

    func runSmoke() {
        guard let udid = selectedUDID, let saved = endpoints[udid], case .passed(let model, false) = keyCheck,
              !isBusy else { return }
        guard let key = saved.readKey() else {
            smoke = .failed("No hay clave de este iPhone en el llavero: vincula este Mac (paso 3).")
            return
        }
        smoke = .running
        let api = makeAPI(udid: udid, timeout: WorkerHTTPClient.defaultTimeout)
        let run = stepRuns.begin(udid: udid)
        stepTask = Task {
            defer { endStep(run) }
            do {
                let completion = try await api.complete(model: model.id, prompt: Self.smokePrompt,
                                                        maxTokens: Self.smokeMaxTokens, apiKey: key)
                if stepRuns.isCurrent(run) { smoke = .done(completion, WorkerSmokeVerdict(completion)) }
            } catch {
                if stepRuns.isCurrent(run) { smoke = .failed(Self.describeCheck(error)) }
            }
        }
    }

    func cancelStep() {
        stepTask?.cancel()
    }

    /// The tag names the side's export file (`g1-<tag>.jsonl`); `nil` when saved, otherwise why it was refused.
    func setSideTag(_ tag: String) -> String? {
        guard let udid = selectedUDID, var saved = endpoints[udid] else { return nil }
        let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, let problem = ClassificationSideName.problem(trimmed) { return problem }
        saved.sideTag = trimmed.isEmpty ? nil : trimmed
        store(saved)
        return nil
    }

    /// Deletes this Mac's copy of the key and the saved iPhone; the key itself is revoked on the phone.
    func forgetSelected() {
        guard mux != nil, let udid = selectedUDID, let saved = endpoints[udid] else { return }
        saved.forgetKey()
        endpoints[udid] = nil
        Self.saveEndpoints(endpoints)
        resetLinkSteps()
    }

    /// A step still running stays cancelled but can no longer write the steps' state or end the next step.
    func resetLinkSteps() {
        stepTask?.cancel()
        stepTask = nil
        stepRuns.invalidate()
        enrollment = .idle
        keyCheck = .notRun
        smoke = .notRun
        comparison = .notRun
    }

    func endStep(_ run: IPhoneStepRuns.Run) {
        if stepRuns.finish(run) { stepTask = nil }
    }

    private func rememberModel(_ id: String, for udid: String) {
        guard var saved = endpoints[udid] else { return }
        saved.servedModelID = id
        store(saved)
    }

    private func store(_ endpoint: WorkerEndpoint) {
        endpoints[endpoint.udid] = endpoint
        Self.saveEndpoints(endpoints)
    }

    func makeAPI(udid: String, timeout: Duration) -> WorkerAPI {
        let mux = mux
        return WorkerAPI(http: WorkerHTTPClient(hostPort: Self.phonePort, timeout: timeout)) {
            guard let mux else { throw IPhonesPreview.NoUSB() }
            return try await mux.connectUSB(udid: udid, port: Self.phonePort)
        }
    }

    static func loadEndpoints() -> [String: WorkerEndpoint] {
        guard let data = UserDefaults.standard.data(forKey: endpointsKey),
              let decoded = try? JSONDecoder().decode([String: WorkerEndpoint].self, from: data) else { return [:] }
        return decoded
    }

    private static func saveEndpoints(_ endpoints: [String: WorkerEndpoint]) {
        guard let data = try? JSONEncoder().encode(endpoints) else { return }
        UserDefaults.standard.set(data, forKey: endpointsKey)
    }

    private static func describeLink(_ error: any Error) -> String {
        if case USBMuxError.result(let number) = error {
            return "El iPhone no aceptó la conexión al puerto \(WorkerEnrollmentConstants.port) (usbmuxd Result "
                + "\(number)): toca «Vincular un Mac por USB» en Tonamox Remote, en Servidor web."
        }
        return describe(error)
    }

    private static func describeCheck(_ error: any Error) -> String {
        switch error {
        case WorkerFailure.unauthorized:
            "La clave no es válida, caducó o fue revocada: vincula este Mac otra vez (paso 3)."
        case WorkerFailure.rateLimited(let retryAfter):
            "Límite de peticiones por minuto alcanzado; espera \(retryAfter ?? 60) s y repite."
        default:
            describe(error)
        }
    }
}

struct IPhoneLinkSections: View {
    @Bindable var assistant: IPhoneAssistant
    @State private var sideTag = ""
    @State private var sideTagProblem: String?

    private var isReady: Bool {
        assistant.link.route.isUSB && assistant.link.server == .listening && assistant.link.probe == .passed
    }

    var body: some View {
        linkSection
        checkSection
        smokeSection
    }

    private var linkSection: some View {
        Section("3. Vincular este Mac") {
            Text("En el iPhone: Servidor web › Claves API › «Vincular un Mac por USB». Después pulsa «Vincular» aquí. "
                + "La clave va directa al llavero de este Mac: no se muestra ni se copia.")
                .foregroundStyle(.secondary)
            TextField("Nombre de este Mac", text: $assistant.macName)
            if let saved = assistant.selectedEndpoint, let keyID = saved.keyID {
                Label("Ya vinculado: clave «\(saved.keyLabel ?? "")» (id \(WorkerEnrollmentText.shortID(keyID))). "
                      + "Vincular otra vez crea otra clave; la anterior hay que revocarla en el iPhone.",
                      systemImage: "key")
            }
            switch assistant.enrollment {
            case .idle:
                EmptyView()
            case .connecting:
                ProgressView("Conectando con el iPhone…")
            case .comparing(let code):
                VStack(alignment: .leading, spacing: 6) {
                    Text("Comprueba que el iPhone muestra este código y toca «Aprobar» allí:")
                    Text(verbatim: WorkerEnrollmentCode.grouped(code))
                        .font(.system(size: 34, weight: .bold, design: .monospaced))
                        .accessibilityLabel(Text("Código"))
                        .accessibilityValue(Text(verbatim: code).speechSpellsOutCharacters())
                    Text("Si no coincide, recházalo en el iPhone.").foregroundStyle(.secondary)
                }
            case .linked(let text):
                Label(text, systemImage: "checkmark.seal").foregroundStyle(.green)
            case .failed(let reason):
                Label(reason, systemImage: "xmark.octagon").foregroundStyle(.red)
            }
            HStack {
                Button("Vincular") { assistant.linkThisMac() }
                    .disabled(!assistant.canLink || !isReady)
                cancelButton(for: .link)
            }
        }
    }

    private var checkSection: some View {
        Section("4. Comprobar con clave") {
            Text("401 sin clave, 200 con clave y un modelo que se ejecuta en el iPhone (on_device).")
                .foregroundStyle(.secondary)
            switch assistant.keyCheck {
            case .notRun:
                EmptyView()
            case .running:
                ProgressView("Comprobando…")
            case .passed(let model, let changed):
                LabeledContent("Modelo servido", value: model.id)
                LabeledContent("Contexto", value: model.contextLength.map { "\($0) tokens" } ?? "sin dato")
                LabeledContent("Ejecución", value: model.egressKind ?? "sin dato")
                if changed {
                    Label("El modelo cambió en el iPhone: los resultados no son comparables con los anteriores.",
                          systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    Button("Usar este modelo desde ahora") { assistant.acceptServedModel() }
                }
            case .failed(let reason):
                Label(reason, systemImage: "xmark.octagon").foregroundStyle(.red)
            }
            if assistant.selectedEndpoint != nil {
                TextField("Etiqueta del lado (por ejemplo iphone-spark)", text: $sideTag)
                    .onSubmit { sideTagProblem = assistant.setSideTag(sideTag) }
                    .onAppear { sideTag = assistant.selectedEndpoint?.sideTag ?? "" }
                if let sideTagProblem {
                    Label(sideTagProblem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            }
            HStack {
                Button("Comprobar") { assistant.checkWithKey() }
                    .disabled(assistant.selectedEndpoint?.keyID == nil || !isReady || assistant.isBusy)
                cancelButton(for: .keyCheck)
            }
        }
    }

    private var smokeSection: some View {
        Section("5. Prueba de respuesta") {
            Text("Una petición sin streaming: «\(IPhoneAssistant.smokePrompt)», "
                + "\(String(IPhoneAssistant.smokeMaxTokens)) tokens como máximo.")
                .foregroundStyle(.secondary)
            switch assistant.smoke {
            case .notRun:
                EmptyView()
            case .running:
                ProgressView("Esperando la respuesta…")
            case .done(let completion, let verdict):
                SmokeResultRows(completion: completion, verdict: verdict)
            case .failed(let reason):
                Label(reason, systemImage: "xmark.octagon").foregroundStyle(.red)
            }
            HStack {
                Button("Probar") { assistant.runSmoke() }
                    .disabled(!Self.checkPassed(assistant.keyCheck) || assistant.isBusy)
                cancelButton(for: .smoke)
            }
        }
    }

    @ViewBuilder
    private func cancelButton(for step: LinkStep) -> some View {
        if assistant.runningStep == step {
            Button("Cancelar", role: .cancel) { assistant.cancelStep() }
        }
    }

    static func checkPassed(_ status: KeyCheckStatus) -> Bool {
        if case .passed(_, false) = status { return true }
        return false
    }
}

/// The smoke answer as both the iPhone and the Mac reference step show it.
struct SmokeResultRows: View {
    let completion: WorkerCompletion
    let verdict: WorkerSmokeVerdict
    /// The Mac's `tonamox serve` passes its own wording; the iPhone uses the verdict's.
    var verdictMessage: String?

    var body: some View {
        LabeledContent("Tiempo total", value: "\(Self.milliseconds(completion.wallTime)) ms")
        LabeledContent("Tokens", value: "\(completion.promptTokens.map(String.init) ?? "?") de entrada, "
            + "\(completion.completionTokens.map(String.init) ?? "?") de salida")
        LabeledContent("finish_reason", value: completion.finishReason ?? "sin dato")
        LabeledContent("reasoning_content", value: completion.reasoning == nil ? "no llegó" : "llegó")
        LabeledContent("Respuesta", value: String(completion.text.prefix(80)))
        if verdict.blocks {
            Label(verdictMessage ?? verdict.message, systemImage: "exclamationmark.octagon.fill")
                .foregroundStyle(.red)
                .font(.headline)
        } else {
            Label(verdictMessage ?? verdict.message, systemImage: "checkmark.circle").foregroundStyle(.green)
        }
    }

    private static func milliseconds(_ duration: Duration) -> Int {
        let parts = duration.components
        return Int(parts.seconds) * 1000 + Int(parts.attoseconds / 1_000_000_000_000_000)
    }
}
#endif
