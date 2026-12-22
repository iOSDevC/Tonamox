#if os(macOS)
import Foundation
import SwiftUI
import TerminalBridgeKit
import TonamoxCore

enum LocalServeStatus: Equatable {
    case notRun
    case running
    case done(port: UInt16, model: WorkerModel, completion: WorkerCompletion, verdict: WorkerSmokeVerdict)
    case failed(String)
}

/// Step 6: the Mac reference side. The wired limit is only read: the owner runs the `sudo` command shown, and the
/// value read before stays saved until the reading returns to it or the Mac reboots. `tonamox serve` is started by
/// the owner (Q7). Owned by ContentView so the restore reminder shows on every tab.
@MainActor
@Observable
final class MacReference {
    static let pollInterval: Duration = .seconds(2)
    private static let changeKey = "tonamox.iphones.wiredLimitChange"
    static let physicalMemoryMB = Int(ProcessInfo.processInfo.physicalMemory / 1_048_576)

    private(set) var wiredCurrent: Int?
    private(set) var wiredReadFailed = false
    private(set) var wiredChange: WiredLimitChange?
    private(set) var wiredNotice: String?
    var targetText = String(WiredLimit.suggestedMegabytes)
    private(set) var local: LocalServeStatus = .notRun
    private var localTask: Task<Void, Never>?
    /// The iPhones tab is open: read every poll even with no change saved.
    var isWatched = false
    /// DEBUG preview: nothing is loaded from or written to UserDefaults.
    let isPreview: Bool

    init(isPreview: Bool) {
        self.isPreview = isPreview
        guard !isPreview, var saved = UserDefaults.standard.data(forKey: Self.changeKey)
            .flatMap({ try? JSONDecoder().decode(WiredLimitChange.self, from: $0) }) else { return }
        // Checked before the first frame, so a reminder from before a reboot never shows.
        if saved.observe(nil, bootSession: WiredLimit.bootSession()) == .rebooted {
            wiredNotice = Self.rebootNotice
            save(nil)
        } else {
            wiredChange = saved
        }
    }

    private static let rebootNotice = "El Mac se reinició desde que preparaste el cambio: el límite volvió a su valor "
        + "de arranque y no hay nada que restaurar."

    var target: Int? { WiredLimit.target(targetText, physicalMemoryMB: Self.physicalMemoryMB) }

    /// Runs for the app's lifetime; reads only while the tab is open or a change is saved. sysctl runs off the main
    /// actor.
    func watchWiredLimit() async {
        while !Task.isCancelled {
            if isWatched || wiredChange != nil {
                await readWiredLimit()
            }
            try? await Task.sleep(for: Self.pollInterval)
        }
    }

    func readWiredLimit() async {
        let value = await Task.detached { WiredLimit.read() }.value
        wiredCurrent = value
        wiredReadFailed = value == nil
        guard var change = wiredChange else { return }
        switch change.observe(value, bootSession: WiredLimit.bootSession()) {
        case .none:
            break
        case .changed(let now):
            wiredNotice = "El límite cambió a \(now) MB. Restáuralo a \(change.before) MB al terminar."
            save(change)
        case .restored:
            wiredNotice = "Límite restaurado a \(change.before) MB."
            save(nil)
        case .rebooted:
            wiredNotice = Self.rebootNotice
            save(nil)
        }
    }

    /// Saves the value read now as the one to restore and shows the command; nothing runs with privileges here.
    func prepareChange() {
        guard wiredChange == nil, let current = wiredCurrent, let target else { return }
        guard let change = WiredLimitChange(before: current, target: target,
                                            bootSession: WiredLimit.bootSession()) else {
            wiredNotice = "El límite ya es \(target) MB: no hay nada que cambiar."
            return
        }
        wiredNotice = nil
        save(change)
    }

    /// Before the command ran: nothing to restore.
    func cancelChange() {
        guard wiredChange?.needsRestore == false else { return }
        wiredNotice = nil
        save(nil)
    }

    /// For a case the boot check misses (an unreadable boot session, or a record saved without one).
    func dismissRestore() {
        wiredNotice = nil
        save(nil)
    }

    private func save(_ change: WiredLimitChange?) {
        wiredChange = change
        guard !isPreview else { return }
        if let change, let data = try? JSONEncoder().encode(change) {
            UserDefaults.standard.set(data, forKey: Self.changeKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.changeKey)
        }
    }

    /// Finds the owner's `tonamox serve` with lsof, then the same checks and smoke as for an iPhone. Not while
    /// step 5b runs: its requests would land inside the comparison's timings.
    func checkLocalServe(whileComparing comparing: Bool) {
        guard local != .running, !comparing else { return }
        local = .running
        localTask = Task {
            do {
                // lsof is terminated on cancel; the key file is never read after it.
                let target = try await LocalServe.checkedServer { await LocalServe.listeners() }
                let completion = try await target.complete(prompt: IPhoneAssistant.smokePrompt,
                                                           maxTokens: IPhoneAssistant.smokeMaxTokens)
                local = .done(port: target.port, model: target.model, completion: completion,
                              verdict: WorkerSmokeVerdict(completion))
            } catch {
                local = Task.isCancelled ? .notRun : .failed(LocalServe.message(for: error))
            }
        }
    }

    func cancelLocalServe() {
        localTask?.cancel()
    }
}

/// Shown at the top of the iPhones tab, and as a bar above every other tab, until the reading is back to the value
/// read before or the Mac reboots.
struct WiredLimitRestoreBanner: View {
    let reference: MacReference

    var body: some View {
        if let change = reference.wiredChange, change.needsRestore {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Restaura el límite de memoria de la GPU a \(String(change.before)) MB (valor leído antes "
                          + "del cambio).", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.headline)
                    Text("En Terminal:").foregroundStyle(.secondary)
                    TerminalCommandText(change.restoreCommand)
                    Text("Este aviso desaparece cuando el valor leído vuelve a \(String(change.before)) MB o al "
                        + "reiniciar el Mac.")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// The reminder outside the iPhones tab: one line and the command, with a way to the tab.
struct WiredLimitRestoreBar: View {
    let reference: MacReference
    let openTab: () -> Void

    var body: some View {
        if let change = reference.wiredChange, change.needsRestore {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    .accessibilityHidden(true)
                Text("Restaura el límite de memoria de la GPU a \(String(change.before)) MB:")
                TerminalCommandText(change.restoreCommand)
                Spacer(minLength: 0)
                Button("Abrir iPhones", action: openTab)
            }
            .padding(8)
            .background(.bar)
        }
    }
}

/// Steps 6 and 7; neither needs a selected iPhone.
struct MacReferenceSections: View {
    @Bindable var reference: MacReference
    let assistant: IPhoneAssistant

    var body: some View {
        wiredSection
        localServeSection
        finishSection
    }

    private var wiredSection: some View {
        Section("6a. Referencia en este Mac (opcional): límite de memoria de la GPU") {
            Text("Para comparar con el modelo grande en este Mac. Este asistente solo lee el valor; el cambio lo "
                + "haces tú en Terminal con sudo.")
                .foregroundStyle(.secondary)
            LabeledContent(WiredLimit.sysctlName, value: wiredReading)
            if let notice = reference.wiredNotice {
                Text(notice)
            }
            if let change = reference.wiredChange {
                if !change.needsRestore {
                    Text("Valor guardado para restaurar: \(String(change.before)) MB. Ejecuta en Terminal:")
                    TerminalCommandText(change.setCommand)
                    ProgressView("Esperando a que cambie (se lee cada 2 s)…")
                    Button("Cancelar") { reference.cancelChange() }
                } else {
                    Button("Ya no hace falta restaurar", role: .destructive) {
                        reference.dismissRestore()
                    }
                }
            } else {
                TextField("Nuevo límite (MB)", text: $reference.targetText)
                if reference.target == nil {
                    Text("Escribe un número de 1 a \(String(MacReference.physicalMemoryMB)) MB.")
                        .foregroundStyle(.red)
                }
                Button("Preparar el cambio") { reference.prepareChange() }
                    .disabled(reference.target == nil || reference.wiredCurrent == nil)
            }
        }
    }

    private var wiredReading: String {
        if let current = reference.wiredCurrent { return "\(current) MB" }
        return reference.wiredReadFailed ? "no se pudo leer" : "leyendo…"
    }

    private var localServeSection: some View {
        Section("6b. Referencia en este Mac (opcional): tonamox serve") {
            Text("Arranca tú el servidor en Terminal, por ejemplo «tonamox serve --model <modelo> --port 47840» "
                + "(otro puerto si iproxy ocupa el 47830). Solo se usa un proceso «tonamox» que escuche en "
                + "127.0.0.1; la clave se lee de su archivo 0600 y no se muestra.")
                .foregroundStyle(.secondary)
            switch reference.local {
            case .notRun:
                EmptyView()
            case .running:
                ProgressView("Buscando «tonamox serve» y probando…")
            case .done(let port, let model, let completion, let verdict):
                LabeledContent("Puerto", value: String(port))
                LabeledContent("Modelo servido", value: model.id)
                LabeledContent("Contexto", value: model.contextLength.map { "\($0) tokens" } ?? "sin dato")
                SmokeResultRows(completion: completion, verdict: verdict,
                                verdictMessage: LocalServe.message(for: verdict))
            case .failed(let reason):
                Label(reason, systemImage: "xmark.octagon").foregroundStyle(.red)
            }
            HStack {
                Button("Buscar y probar") { reference.checkLocalServe(whileComparing: assistant.isComparing) }
                    .disabled(reference.local == .running || assistant.isComparing)
                if reference.local == .running {
                    Button("Cancelar", role: .cancel) { reference.cancelLocalServe() }
                }
            }
        }
    }

    private var finishSection: some View {
        Section("7. Terminar") {
            if let change = reference.wiredChange, change.needsRestore {
                Label("Restaura el límite de memoria de la GPU:", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                TerminalCommandText(change.restoreCommand)
            } else {
                Label("No hay ningún cambio del límite de memoria pendiente de restaurar.", systemImage: "checkmark")
                    .foregroundStyle(.secondary)
            }
            Text("Detén «tonamox serve» con Ctrl-C en su Terminal: su clave deja de valer al pararlo.")
                .foregroundStyle(.secondary)
            if let saved = assistant.selectedEndpoint {
                Text("«Olvidar este iPhone» borra la clave del llavero de este Mac. Para invalidarla también en el "
                    + "iPhone, revoca «\(saved.keyLabel ?? "mac:…")» en Tonamox Remote › Servidor web › Claves API.")
                    .foregroundStyle(.secondary)
                if let stray = saved.strayKeyIDs, !stray.isEmpty {
                    Label("Claves de este Mac que ya no se usan y siguen válidas en el iPhone hasta que las revoques "
                          + "allí: " + stray.map(WorkerEnrollmentText.shortID).joined(separator: ", ") + ".",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
                Button("Olvidar este iPhone", role: .destructive) { assistant.forgetSelected() }
            } else {
                Text("Ningún iPhone vinculado elegido.").foregroundStyle(.secondary)
            }
        }
    }
}

/// A command the owner types; selectable so it can be copied, never run from here.
private struct TerminalCommandText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(verbatim: text)
            .monospaced()
            .textSelection(.enabled)
            .padding(6)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
    }
}
#endif
