import Foundation

/// Venice's `e2ee-*` models accept a normal request and answer it in TEE mode, so Venice receives the text in clear.
/// Tonamox does not implement their client-side encryption; these sends are labelled, not blocked (owner, 2026-12-01).
public enum VenicePlaintextSend {
    public static let modelPrefix = "e2ee-"

    /// True when a send to `modelID` through `preset` goes in clear to a model that offers end-to-end encryption.
    /// Either signal marks it: a missing or stale list flag never hides an `e2ee-` id.
    public static func applies(preset: ProviderPresetID?, modelID: String, listedEncryption: Bool? = nil) -> Bool {
        guard preset == .venice else { return false }
        if listedEncryption == true { return true }
        return modelID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix(modelPrefix)
    }

    /// The same decision from a provider id (its keychain account), as the consent sheet's target carries it.
    public static func applies(providerID: String, modelID: String, listedEncryption: Bool? = nil) -> Bool {
        applies(preset: ProviderPreset.preset(providerID: providerID)?.id, modelID: modelID,
                listedEncryption: listedEncryption)
    }

    /// Whether a turn shows the mark: only when the request went out. A reply served from the response cache sent
    /// nothing; a failed send keeps the mark, as the request may already have reached Venice.
    public static func marksTurn(applies: Bool, fromCache: Bool) -> Bool {
        applies && !fromCache
    }

    /// The flag of `modelID` in a loaded list; nil when the list is not loaded or does not name it.
    public static func listedEncryption(of modelID: String, in entries: [ProviderModelEntry]?) -> Bool? {
        entries?.first { $0.id == modelID }?.offersEndToEndEncryption
    }
}

/// Texts for a plaintext send to an end-to-end-encryption model. Never says «privado» or «cifrado» for it.
public enum VenicePlaintextText {
    /// The consent sheet's line under «Destino».
    public static var consentLine: String {
        AppLanguage.current.pick(
            es: "Este modelo admite cifrado de extremo a extremo, pero Tonamox no lo usa: la petición va sin cifrar "
                + "y Venice ve el texto.",
            en: "This model supports end-to-end encryption, but Tonamox does not use it: the request is sent "
                + "unencrypted and Venice sees the text.")
    }
    /// The short mark on the reply of each such turn.
    public static var turnLabel: String { AppLanguage.current.pick(es: "Enviado sin cifrar", en: "Sent Unencrypted") }
    public static var turnLabelSpoken: String {
        AppLanguage.current.pick(
            es: "Enviado sin cifrar: Tonamox no usa el cifrado de extremo a extremo de este modelo y Venice ve el "
                + "texto.",
            en: "Sent unencrypted: Tonamox does not use this model's end-to-end encryption and Venice sees the text.")
    }
}
