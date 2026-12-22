import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct OfflineAttachmentTextTests {
    @Test func anImageShowsItsAltTextAndNeverItsURL() {
        let shown = OfflineAttachmentText.placeholder(kind: .image, text: "logo")
        #expect(shown == "[Imagen no cargada: logo]")
        #expect(OfflineAttachmentText.placeholder(kind: .image, text: "") == "[Imagen no cargada]")
        #expect(OfflineAttachmentText.accessibilityLabel(kind: .image, text: "logo")
            == "Imagen no cargada: la app no descarga imágenes de las respuestas. Texto alternativo: logo.")
    }

    @Test func anEmojiShowsItsOwnText() {
        #expect(OfflineAttachmentText.placeholder(kind: .emoji, text: ":tada:") == ":tada:")
        #expect(OfflineAttachmentText.placeholder(kind: .emoji, text: "") == "[Emoji no cargado]")
        #expect(OfflineAttachmentText.accessibilityLabel(kind: .emoji, text: ":tada:") == "Emoji no cargado: :tada:.")
    }

    @Test func altTextIsFlattenedStrippedAndCapped() {
        let shown = OfflineAttachmentText.placeholder(kind: .image, text: "a\nb\u{202E}c\u{200B}d\t e")
        #expect(shown == "[Imagen no cargada: a bcd e]")
        let long = OfflineAttachmentText.cleaned(String(repeating: "x", count: 200))
        #expect(long.unicodeScalars.count == OfflineAttachmentText.maxAltScalars + 1)
        #expect(long.hasSuffix("…"))
    }
}
