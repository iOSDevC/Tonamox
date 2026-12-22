import Foundation
import Observation
import SwiftUI
import TerminalBridgeKit
import TonamoxServer

/// «Vincular un Mac por USB»: the owner opens a 120 s window, the Mac's request shows a comparison code here, and an
/// approval issues a `mac:<name>` key that goes straight to the Mac. The secret never reaches this object's state,
/// the screen, the pasteboard or `WebServerController.issuedKey`.
@MainActor @Observable
final class MacEnrollmentController {
    private(set) var openUntil: Date?
    private(set) var pending: WorkerEnrollmentPending?
    private(set) var isOpening = false
    private(set) var isApproving = false
    /// The last outcome, for the key section.
    private(set) var outcome: String?
    private(set) var outcomeIsProblem = false

    @ObservationIgnored private let host: WorkerEnrollmentHost
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var openTask: Task<Void, Never>?
    /// Why the last issue failed, in the controller's words; the wire only says `issue_failed`.
    @ObservationIgnored private var issueProblem: String?

    init(host: WorkerEnrollmentHost = WorkerEnrollmentHost()) {
        self.host = host
        let events = host.events
        eventTask = Task { [weak self] in
            for await event in events {
                self?.apply(event)
            }
        }
    }

    var isOpen: Bool { openUntil != nil }

    func open() {
        guard !isOpening else { return }
        isOpening = true
        outcome = nil
        openTask = Task {
            defer { isOpening = false }
            do {
                try await host.open()
                // close() ran before open() reached the host: the host had nothing to shut yet.
                if Task.isCancelled { await host.close() }
            } catch LoopbackListenerError.stopped {
                // Closed while the listener started: nothing to report.
            } catch LoopbackListenerError.portInUse(let port) {
                report(String(localized: "El puerto \(String(port)) del iPhone está ocupado: no se pudo abrir la ventana."),
                       problem: true)
            } catch {
                report(String(localized: "No se pudo abrir la ventana para vincular un Mac."), problem: true)
            }
        }
    }

    /// Also on background, server stop and every session reset: the window never outlives the visit.
    func close() {
        openTask?.cancel()
        pending = nil
        openUntil = nil
        Task { await host.close() }
    }

    /// Ignored while an approval runs: the key may already be on its way, so «Rechazar» would promise what it cannot.
    func deny(_ id: UUID) {
        guard pending?.id == id, !isApproving else { return }
        pending = nil
        Task { await host.deny(id) }
    }

    /// Approves the request the sheet shows; `issuer` makes and saves the key.
    func approve(_ id: UUID, issuer: WebServerController) {
        guard pending?.id == id, !isApproving else { return }
        isApproving = true
        issueProblem = nil
        Task {
            defer { isApproving = false }
            let approval = await host.approve(id) { label in
                try await MainActor.run {
                    do {
                        let issued = try issuer.issueEnrollmentKey(label: label)
                        return WorkerEnrollmentGrant(keyID: issued.client.id, label: issued.client.label,
                                                     secret: issued.secret)
                    } catch {
                        self.issueProblem = (error as? EnrollmentIssueRefusal)?.message
                        throw error
                    }
                }
            }
            pending = nil
            switch approval {
            case .linked(_, let label):
                report(MacEnrollmentText.linked(label: label), problem: false)
            case .refused(.issueFailed):
                report(issueProblem ?? WorkerEnrollmentRefusal.issueFailed.message, problem: true)
            case .refused(let refusal):
                report(refusal.message, problem: true)
            case .undelivered(let keyID):
                issuer.revokeKey(keyID)
                report(MacEnrollmentText.undelivered, problem: true)
            }
        }
    }

    private func apply(_ event: WorkerEnrollmentEvent) {
        switch event {
        case .opened(let until):
            openUntil = until
        case .pending(let request):
            // A request from a window this side already closed.
            guard openUntil != nil else { return }
            pending = request
        case .dropped(let id):
            if pending?.id == id { pending = nil }
        case .refused(let refusal):
            report(MacEnrollmentText.refusedRequest(refusal), problem: true)
        case .closed(let closure):
            openUntil = nil
            pending = nil
            if let text = MacEnrollmentText.closed(closure) { report(text, problem: closure != .byOwner) }
        }
    }

    private func report(_ text: String, problem: Bool) {
        outcome = text
        outcomeIsProblem = problem
    }
}

enum MacEnrollmentText {
    static var openButton: String { String(localized: "Vincular un Mac por USB") }
    static var footer: String {
        String(localized: "Abre la ventana aquí y pulsa «Vincular» en la pestaña iPhones del Mac. La clave va directa al llavero del Mac: no se muestra ni se copia.")
    }
    static var needsLoopback: String {
        String(localized: "Para vincular un Mac por USB, inicia el servidor en «Solo este iPhone y cable USB».")
    }
    static var undelivered: String { String(localized: "La clave no llegó al Mac y se revocó. Vuelve a intentarlo.") }

    static func waiting(secondsLeft: Int) -> String {
        let countdown = WebServerCountdown.format(secondsLeft: secondsLeft)
        return String(localized: "Esperando al Mac: pulsa «Vincular» en la pestaña iPhones. Quedan \(countdown).")
    }

    static func linked(label: String) -> String {
        String(localized: "Mac vinculado con la clave «\(label)». Está en la lista de claves; revócala ahí cuando quieras.")
    }

    static func refusedRequest(_ refusal: WorkerEnrollmentRefusal) -> String {
        String(localized: "Se rechazó una solicitud: \(refusal.message)")
    }

    static func closed(_ closure: WorkerEnrollmentClosure) -> String? {
        switch closure {
        // An approval reports its own outcome, with the reason; the close it causes must not replace it.
        case .linked, .byOwner, .failed: nil
        case .expired: WorkerEnrollmentRefusal.windowExpired.message
        case .tooManyRequests: WorkerEnrollmentRefusal.tooManyRequests.message
        }
    }
}

/// The comparison step: the owner checks the Mac shows the same six digits, then approves this request only.
struct MacEnrollmentSheet: View {
    let request: WorkerEnrollmentPending
    let isApproving: Bool
    let onApprove: () -> Void
    let onDeny: () -> Void

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Un Mac pide una clave para este servidor.")
                    .font(.headline)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nombre que envió el Mac (no verificado)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(verbatim: request.macName)
                }
                Text("Comprueba que el Mac muestra este mismo código:")
                Text(verbatim: WorkerEnrollmentCode.grouped(request.comparisonCode))
                    .font(.system(size: 44, weight: .bold, design: .monospaced))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .accessibilityLabel(Text("Código"))
                    .accessibilityValue(Text(verbatim: request.comparisonCode).speechSpellsOutCharacters())
                    .accessibilityIdentifier("macEnrollment.code")
                LabeledContent("Clave que se creará", value: request.keyLabel)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let left = WebServerCountdown.secondsLeft(until: request.expiresAt, now: context.date)
                    Text(verbatim: String(localized: "Caduca en \(WebServerCountdown.format(secondsLeft: left))."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Text("Si el código no coincide o no lo esperabas, recházalo.")
                    .font(.callout)
                HStack {
                    Button("Rechazar", role: .destructive, action: onDeny)
                        .buttonStyle(.bordered)
                        .disabled(isApproving)
                        .accessibilityIdentifier("macEnrollment.deny")
                    Spacer()
                    if isApproving {
                        ProgressView("Creando la clave…")
                    } else {
                        Button("Aprobar", action: onApprove)
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("macEnrollment.approve")
                    }
                }
                Spacer()
            }
            .padding()
            .interactiveDismissDisabled(isApproving)
            .navigationTitle("Vincular un Mac")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
