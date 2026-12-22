import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct NewConversationChoiceTests {
    @Test func menuOffersNewThenTemporaryWithTheDrawerTexts() {
        #expect(NewConversationChoice.allCases == [.standard, .temporary])
        #expect(NewConversationChoice.standard.title == "Nueva conversación")
        #expect(NewConversationChoice.standard.symbol == TerminalHistoryText.newConversationSymbol)
        #expect(NewConversationChoice.temporary.title == "Conversación temporal")
        #expect(NewConversationChoice.temporary.symbol == TerminalHistoryText.temporarySymbol)
    }

    @Test func onlyTheTemporaryItemStartsATemporaryChat() {
        #expect(!NewConversationChoice.standard.isTemporary)
        #expect(NewConversationChoice.temporary.isTemporary)
    }

    @Test func menuExplainsWhyItsItemsAreDisabledOnlyWhenBlocked() {
        #expect(NewConversationChoice.menuAccessibilityHint(canSwitch: true).isEmpty)
        #expect(NewConversationChoice.menuAccessibilityHint(canSwitch: false) == TerminalHistoryText.switchBlocked)
    }

    @Test func identifiersNameTheMenuItems() {
        #expect(NewConversationChoice.menuIdentifier == "terminal.newConversationMenu")
        #expect(NewConversationChoice.standard.menuItemIdentifier == "terminal.newConversationMenu.new")
        #expect(NewConversationChoice.temporary.menuItemIdentifier == "terminal.newConversationMenu.temporary")
    }
}

@Suite struct DrawerStatusTests {
    private static let listening = WebServerStatus.listening(url: "http://127.0.0.1:8080", observableByNetwork: false)
    private static let failed = WebServerStatus.failed(.alreadyRunning)

    @Test func drawerButtonDotCombinesWebServerAndKeyboard() {
        let dot = DrawerStatus.drawerButtonDot
        #expect(dot(.stopped, .off) == nil)
        #expect(dot(.stopped, .ready) == nil)
        #expect(dot(Self.listening, .off) == .active)
        #expect(dot(Self.listening, .ready) == .active)
        #expect(dot(.suspended(.appBackgrounded), .off) == .problem)
        #expect(dot(Self.failed, .off) == .problem)
        #expect(dot(.suspended(.idle(minutes: 10)), .ready) == .problem)
        #expect(dot(.stopped, .waitingForHost) == .problem)
        #expect(dot(Self.listening, .capsLockOn) == .problem)
        #expect(dot(.stopped, .bluetoothUnavailable("Bluetooth está apagado.")) == .problem)
        #expect(dot(.stopped, .multipleHosts(2)) == .problem)
    }

    @Test func typingIsNotAProblemOnTheDrawerButton() {
        #expect(DrawerStatus.drawerButtonDot(webServer: .stopped, keyboard: .busy) == nil)
        #expect(DrawerStatus.drawerButtonDot(webServer: Self.listening, keyboard: .busy) == .active)
        #expect(DrawerStatus.drawerButtonAccessibilityValue(webServer: .stopped, keyboard: .busy) == "")
    }

    @Test func drawerButtonValueNamesEachSourceOfTheDot() {
        let value = DrawerStatus.drawerButtonAccessibilityValue
        #expect(value(.stopped, .off) == "")
        #expect(value(.stopped, .ready) == "")
        #expect(value(Self.listening, .off) == "Servidor web: Escuchando")
        #expect(value(.stopped, .waitingForHost)
            == "Teclado Bluetooth: Ningún ordenador conectado al teclado Bluetooth.")
        #expect(value(Self.failed, .capsLockOn)
            == "Servidor web: No pudo arrancar; Teclado Bluetooth: "
            + "Bloq Mayús está activado en el ordenador; desactívalo antes de teclear.")
    }

    @Test func keyboardRowShowsItsStateOnlyWhileOn() {
        #expect(DrawerStatus.keyboardRowDot(.off) == nil)
        #expect(DrawerStatus.keyboardRowCaption(.off) == nil)
        #expect(DrawerStatus.keyboardRowAccessibilityValue(.off) == "")

        #expect(DrawerStatus.keyboardRowDot(.ready) == .active)
        #expect(DrawerStatus.keyboardRowCaption(.ready) == nil)
        #expect(DrawerStatus.keyboardRowAccessibilityValue(.ready) == "listo")

        for readiness in [KeyboardReadiness.waitingForHost, .capsLockOn, .busy, .multipleHosts(3),
                          .bluetoothUnavailable("Bluetooth está apagado.")] {
            #expect(DrawerStatus.keyboardRowDot(readiness) == .problem)
            #expect(DrawerStatus.keyboardRowCaption(readiness) == readiness.message)
            #expect(DrawerStatus.keyboardRowAccessibilityValue(readiness) == readiness.message)
        }
    }
}
