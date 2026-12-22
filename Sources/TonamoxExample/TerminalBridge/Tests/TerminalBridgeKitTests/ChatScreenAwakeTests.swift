import Testing
import TerminalBridgeKit

@Suite struct ChatScreenAwakeTests {
    @Test func startsOffWhenNothingIsStored() {
        #expect(!ChatScreenAwake.isEnabled(stored: nil))
        #expect(!ChatScreenAwake.defaultEnabled)
    }

    @Test(arguments: [true, false])
    func keepsTheStoredChoice(_ stored: Bool) {
        #expect(ChatScreenAwake.isEnabled(stored: stored) == stored)
    }

    @Test(arguments: [
        (true, true, true),
        (true, false, false),
        (false, true, false),
        (false, false, false),
    ])
    func holdsOnlyWhenOnAndActive(_ enabled: Bool, _ isSceneActive: Bool, _ expected: Bool) {
        #expect(ChatScreenAwake.holdsScreen(enabled: enabled, isSceneActive: isSceneActive) == expected)
    }

    @Test func leavingAndReturningToTheAppReleasesThenHoldsAgain() {
        let phases = [true, false, true]
        #expect(phases.map { ChatScreenAwake.holdsScreen(enabled: true, isSceneActive: $0) } == [true, false, true])
    }

    @Test func storedSeparatelyFromTheWebServerSwitch() {
        #expect(ChatScreenAwake.defaultsKey == "chat.keepsScreenAwake")
        #expect(ChatScreenAwake.defaultsKey != WebServerScreenAwake.defaultsKey)
    }

    @Test func drawerEntrySitsRightBelowTestMode() throws {
        let entries = SettingsMenuEntry.MenuSection.models.entries
        let testMode = try #require(entries.firstIndex(of: .testMode))
        #expect(entries.dropFirst(testMode + 1).first == .keepScreenOn)
        #expect(SettingsMenuEntry.keepScreenOn.title == "Mantener la pantalla encendida")
        #expect(SettingsMenuEntry.keepScreenOn.identifier == "terminal.settings.keepScreenOn")
    }

    @Test func captionNamesTheCostAndTheLimits() {
        #expect(ChatScreenAwake.caption.contains("bloqueo automático"))
        #expect(ChatScreenAwake.caption.contains("batería"))
        #expect(ChatScreenAwake.caption.contains("Si sales de la app o bloqueas el iPhone, el modelo sale de la memoria igual"))
        #expect(ChatScreenAwake.caption.contains("Acceso Guiado"))
    }
}
