import Foundation
import Testing
import TerminalBridgeKit

@Suite struct TypedTextTests {
    private static let korean = "문서 각 한글.txt 파일을 옮겨 줘"

    @Test func decomposedKoreanIsSentComposed() {
        let typed = " \n" + Self.korean.decomposedStringWithCanonicalMapping + "\n"
        #expect(TypedText.prepared(typed).utf8.elementsEqual(Self.korean.utf8))
    }

    @Test func oldJamoAndHalfComposedSyllablesAreHandled() {
        #expect(TypedText.prepared("\u{AC00}\u{11A8}").utf8.elementsEqual("각".utf8))
        let archaic = "\u{1112}\u{119E}\u{11AB}"
        #expect(TypedText.prepared(archaic).utf8.elementsEqual(archaic.utf8))
    }

    @Test(arguments: [
        "¿Qué pasó con «año»?", "cafe\u{301} \u{212B} \u{1FEF}", "请看 \u{F900}", "ㅋㅋㅋ", "👩‍👩‍👧 x\r\ny", "",
    ])
    func otherTextIsOnlyTrimmed(_ text: String) {
        #expect(TypedText.prepared("  " + text + "\n").utf8.elementsEqual(text.utf8))
    }

    @Test func decomposedSpanishNextToKoreanStaysAsTyped() {
        let typed = "cafe\u{301} " + "한글".decomposedStringWithCanonicalMapping
        #expect(TypedText.prepared(typed).utf8.elementsEqual("cafe\u{301} 한글".utf8))
    }
}
