import SwiftUI
import TerminalBridgeKit
import TonamoxCore

/// Terminal's consent sheet for a remote turn: destination, cost, what the turn contains, and the exact payload.
/// It renders the shared `UIConsentGate.Request`; the English `ConsentSheet` is not used in this app.
struct RemoteConsentSheet: View {
    let request: UIConsentGate.Request
    let gate: UIConsentGate
    @Environment(\.dynamicTypeSize) private var typeSize

    private var title: Text { Text("¿Enviar fuera del iPhone?") }

    var body: some View {
        NavigationStack {
            Form {
                ConsentTitleSection(title: title)
                Section("Destino") {
                    LabeledContent("Proveedor", value: request.target.provider.displayName)
                    LabeledContent("Modelo", value: request.target.modelID)
                    LabeledContent(
                        "Dónde",
                        value: request.target.isLocalNetwork
                            ? String(localized: "Tu red local (no comprobado que sea tuyo)") : String(localized: "Nube")
                    )
                    let retention = Self.retentionText(request.target.provider)
                    if !retention.isEmpty {
                        Text(verbatim: retention)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if RemoteTargets.sendsInClearToEncryptedModel(
                        providerID: request.target.provider.id, modelID: request.target.modelID) {
                        Label {
                            Text(verbatim: VenicePlaintextText.consentLine)
                        } icon: {
                            Image(systemName: "lock.open")
                        }
                        .font(.callout)
                        .foregroundStyle(.orange)
                        .accessibilityIdentifier("consent.plaintextE2EE")
                    }
                }
                Section("Coste") {
                    LabeledContent("Previsto", value: projectedCostText)
                    if let offer = request.offer {
                        LabeledContent("Gastado en la sesión", value: Self.sessionSpendText(offer))
                        LabeledContent("Motivo", value: Self.reasonText(offer.reason))
                    }
                }
                if !request.disclosures.isEmpty {
                    Section("Qué se envía") {
                        ForEach(request.disclosures, id: \.self) { line in
                            Text(verbatim: line)
                                .font(.callout)
                        }
                    }
                    .accessibilityIdentifier("consent.disclosures")
                }
                if let payload = request.payload {
                    payloadSection(payload)
                }
            }
            .navigationTitle(typeSize.isAccessibilitySize ? Text(verbatim: "") : title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("No enviar") { gate.resolve(false, requestID: request.id) }
                        .accessibilityIdentifier("consent.decline")
                }
                if request.approveTitle == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Enviar") { gate.resolve(true, requestID: request.id) }
                            .accessibilityIdentifier("consent.send")
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let title = request.approveTitle { approveBar(title) }
            }
            .interactiveDismissDisabled()
            // Fail closed: a sheet that goes away without an answer declines.
            .onDisappear { gate.resolve(false, requestID: request.id) }
        }
    }

    /// A title that says its scope does not fit in the navigation bar next to the sheet's own.
    private func approveBar(_ title: String) -> some View {
        Button {
            gate.resolve(true, requestID: request.id)
        } label: {
            Text(verbatim: title)
                .fontWeight(.semibold)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .accessibilityIdentifier("consent.send")
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func payloadSection(_ payload: EscalationPayload) -> some View {
        Section {
            LabeledContent("Redacción", value: Self.redactionText(payload))
            LabeledContent("Salida máxima", value: AppLanguage.current.tokenCount(payload.maxTokens))
            if let system = payload.systemPrompt {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Instrucciones del sistema").font(.caption.bold())
                    Text(verbatim: system)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Tu mensaje").font(.caption.bold())
                Text(verbatim: payload.userMessage)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
            }
            .accessibilityIdentifier("consent.userMessage")
        } header: {
            Text("Texto exacto")
        } footer: {
            Text("Se envía tal cual: \(Self.byteCount(payload)) bytes de texto. Si esta misma petición ya se respondió en esta sesión, se reutiliza esa respuesta y no se envía nada.")
        }
    }

    /// The SDK's cloud notes are English only, so a preset's note in the app language wins.
    private static func retentionText(_ provider: any RemoteLLMProvider) -> String {
        ProviderPreset.preset(providerID: provider.id)?.retentionNote ?? provider.retentionNote
    }

    private static func redactionText(_ payload: EscalationPayload) -> String {
        guard payload.redactionEnabled else { return String(localized: "Desactivada") }
        switch payload.redactedPIICount {
        case 0:
            return String(localized: "Activada · ningún patrón conocido encontrado. Es solo una ayuda: revisa el texto.")
        case 1: return String(localized: "Activada · 1 elemento sustituido")
        default: return String(localized: "Activada · \(payload.redactedPIICount) elementos sustituidos")
        }
    }

    private static func byteCount(_ payload: EscalationPayload) -> Int {
        (payload.systemPrompt?.utf8.count ?? 0) + payload.userMessage.utf8.count
    }

    private static func usd(_ value: Decimal, digits: Int) -> String {
        let amount = NSDecimalNumber(decimal: value).doubleValue
        return digits == 2 ? String(format: "$%.2f", amount) : String(format: "$%.4f", amount)
    }

    private static func sessionSpendText(_ offer: EscalationOffer) -> String {
        let spent = usd(offer.sessionSpentUSD, digits: 4)
        let cap = usd(offer.costCapUSD, digits: 2)
        guard offer.unpricedRecordCount > 0 else { return String(localized: "\(spent) de \(cap)") }
        return String(localized: "\(spent) + \(offer.unpricedRecordCount) sin precio de \(cap)")
    }

    private static func reasonText(_ reason: EscalationReason) -> String {
        switch reason {
        case .costUnknown: String(localized: "Coste desconocido: el límite no puede comprobarlo")
        default: String(localized: "Lo pediste tú")
        }
    }

    private var projectedCostText: String {
        guard let cost = request.cost else { return ProvidersFormText.unknownCost }
        if cost == 0 { return request.target.isLocalNetwork ? String(localized: "Gratis (red local)") : "$0" }
        return Self.usd(cost, digits: 4)
    }
}
