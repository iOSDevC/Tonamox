import Foundation

/// What the chat shows instead of a Markdown image or custom emoji: nothing is fetched, so a reply cannot send
/// data to a server through an image URL. The alt text comes from the model and is untrusted.
public enum OfflineAttachmentText {
    public enum Kind: Sendable {
        case image
        case emoji
    }

    static let maxAltScalars = 80

    /// `[Imagen no cargada: alt]`, or the emoji's own text (`:name:`).
    public static func placeholder(kind: Kind, text: String) -> String {
        let alt = cleaned(text)
        switch (kind, AppLanguage.current) {
        case (.image, .es):
            return alt.isEmpty ? "[Imagen no cargada]" : "[Imagen no cargada: \(alt)]"
        case (.image, .en):
            return alt.isEmpty ? "[Image not loaded]" : "[Image not loaded: \(alt)]"
        case (.emoji, .es):
            return alt.isEmpty ? "[Emoji no cargado]" : alt
        case (.emoji, .en):
            return alt.isEmpty ? "[Emoji not loaded]" : alt
        }
    }

    public static func accessibilityLabel(kind: Kind, text: String) -> String {
        let alt = cleaned(text)
        switch (kind, AppLanguage.current) {
        case (.image, .es):
            let lead = "Imagen no cargada: la app no descarga imágenes de las respuestas"
            return alt.isEmpty ? lead + "." : lead + ". Texto alternativo: \(alt)."
        case (.image, .en):
            let lead = "Image not loaded: the app does not download images from replies"
            return alt.isEmpty ? lead + "." : lead + ". Alternative text: \(alt)."
        case (.emoji, .es):
            return alt.isEmpty ? "Emoji no cargado." : "Emoji no cargado: \(alt)."
        case (.emoji, .en):
            return alt.isEmpty ? "Emoji not loaded." : "Emoji not loaded: \(alt)."
        }
    }

    /// One line of visible characters, capped; control, format and bidi scalars are dropped.
    static func cleaned(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator:
                if scalar == "\n" || scalar == "\t" || scalar == "\r" { scalars.append(" ") }
            default:
                scalars.append(scalar)
            }
        }
        let flat = String(scalars).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard flat.unicodeScalars.count > maxAltScalars else { return flat }
        return String(String.UnicodeScalarView(flat.unicodeScalars.prefix(maxAltScalars))) + "…"
    }
}
