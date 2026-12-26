import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct WarningPreferencesTests {
    private func silencing(_ kinds: RiskyRule...) -> WarningPreferences {
        var preferences = WarningPreferences()
        preferences.silence(kinds)
        return preferences
    }

    private func stored(_ preferences: WarningPreferences) throws -> [String] {
        try JSONDecoder().decode([String].self, from: Data(preferences.rawValue.utf8))
    }

    @Test func nothingIsSilencedAtFirst() {
        #expect(WarningPreferences.nothingSilenced == WarningPreferences())
        #expect(WarningPreferences().silencedKinds.isEmpty)
        #expect(RiskyRule.allCases.allSatisfy(WarningPreferences().asks(about:)))
        #expect(WarningPreferences.defaultsKey == "terminal.silencedWarnings")
    }

    @Test func theStoredFormIsAnArrayOfIDs() throws {
        let preferences = silencing(.sudo, .rmRecursiveForce)
        #expect(preferences.rawValue == #"["sudo","rmRecursiveForce"]"#)
        #expect(WarningPreferences(rawValue: preferences.rawValue) == preferences)
        #expect(WarningPreferences(rawValue: "[]") == .nothingSilenced)
    }

    @Test(arguments: ["", "sudo", "{\"sudo\":true}", "[\"sudo\"", "[\"sudo\",3]", "null", "\"sudo\""])
    func damagedDataIsRefusedSoEverythingAsks(_ damaged: String) {
        #expect(WarningPreferences(rawValue: damaged) == nil)
    }

    @Test func idsOfALaterVersionAreIgnoredAndKept() throws {
        var preferences = try #require(WarningPreferences(rawValue: #"["laterKind","sudo"]"#))
        #expect(preferences.silencedKinds == [.sudo])
        #expect(preferences.asking(among: ["laterKind", "sudo", "dd"]) == ["laterKind", "dd"])
        preferences.setAsks(false, about: .dd)
        preferences.setAsks(true, about: .sudo)
        preferences.silence([.killall])
        #expect(try stored(preferences) == ["laterKind", "dd", "killall"])
        preferences.silenceEveryKind()
        #expect(try stored(preferences).contains("laterKind"))
    }

    @Test func silencingTwiceStoresOneID() throws {
        #expect(try stored(silencing(.sudo, .sudo)) == ["sudo"])
    }

    @Test func silencingEveryKindNamesThemOneByOne() throws {
        var preferences = WarningPreferences()
        preferences.silenceEveryKind()
        #expect(preferences.silencesEveryKind)
        #expect(try stored(preferences) == RiskyRule.allCases.map(\.id))
        #expect(preferences.asking(among: ["laterKind"]) == ["laterKind"])
        preferences.setAsks(true, about: .sudo)
        #expect(!preferences.silencesEveryKind)
    }

    @Test func askingAboutEveryKindLeavesNothingToComeBackAfterAnUpdate() throws {
        var preferences = try #require(WarningPreferences(rawValue: #"["laterKind","sudo"]"#))
        preferences.askAboutEveryKind()
        #expect(preferences.rawValue == "[]")
    }

    // MARK: Groups

    @Test func everyKindIsInExactlyOneGroup() {
        let grouped = WarningGroup.allCases.flatMap(\.kinds)
        #expect(grouped.count == RiskyRule.allCases.count)
        #expect(Set(grouped) == Set(RiskyRule.allCases))
        #expect(WarningGroup.allCases.allSatisfy { !$0.kinds.isEmpty })
    }

    @Test func theGroups() {
        #expect(WarningGroup.system.kinds == [
            .sudo, .pipeToShell, .osascript, .launchctl, .killall, .defaultsWrite, .killEveryProcess,
        ])
        #expect(WarningGroup.filesAndDisks.kinds == [
            .rmRecursiveForce, .dd, .diskutilErase, .recursiveChmodChown, .diskDeviceRedirect, .syncDelete, .formatDisk,
        ])
        #expect(WarningGroup.git.kinds == [.gitForcePush, .gitDiscardChanges, .gitDeleteHistory])
        #expect(WarningGroup.dataAndCloud.kinds == [.databaseDelete, .containerDelete, .cloudDelete])
        #expect(WarningGroup.windows.kinds == [.windowsDelete])
    }
}

@Suite struct CommandWarningTextTests {
    private static func inEveryLanguage(_ text: () -> String) -> [String] {
        AppLanguage.allCases.map { AppLanguage.$override.withValue($0) { text() } }
    }

    private static func distinct(_ versions: [String]) -> Int {
        Set(versions).count
    }

    private static func hasHangul(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) }
    }

    private static func hasHan(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
    }

    private static func silencing(_ kinds: [RiskyRule]) -> WarningPreferences {
        var preferences = WarningPreferences()
        preferences.silence(kinds)
        return preferences
    }

    @Test func everyTextIsDifferentInEachLanguage() {
        let texts: [() -> String] = [
            { CommandWarningText.writeAndSilence }, { CommandWarningText.typeAndSilence },
            { CommandWarningText.copyAndSilence }, { CommandWarningText.silencingNote([.sudo, .dd]) },
            { CommandWarningText.silencedHeading }, { CommandWarningText.silencedChipAccessibility(.sudo) },
            { CommandWarningText.pageTitle }, { CommandWarningText.askAboutAll }, { CommandWarningText.askAboutNone },
            { CommandWarningText.askAboutNoneTitle }, { CommandWarningText.askAboutNoneMessage },
            { CommandWarningText.toggleHint }, { CommandWarningText.footer },
            { CommandWarningText.summary(Self.silencing([])) }, { CommandWarningText.summary(Self.silencing([.sudo])) },
            { CommandWarningText.summary(Self.silencing([.sudo, .dd])) },
            { CommandWarningText.summary(Self.silencing(RiskyRule.allCases)) },
            { WarningGroup.system.title }, { WarningGroup.filesAndDisks.title }, { WarningGroup.dataAndCloud.title },
        ]
        for text in texts {
            let versions = Self.inEveryLanguage(text)
            #expect(Self.distinct(versions) == 4, "\(versions[0])")
            #expect(versions.allSatisfy { !$0.isEmpty && !$0.contains("\n") }, "\(versions[0])")
            #expect(Self.hasHangul(versions[2]) && Self.hasHan(versions[3]), "\(versions[0])")
        }
    }

    @Test func theSummaryCountsOnlyTheKindsThisVersionKnows() throws {
        #expect(CommandWarningText.summary(.nothingSilenced) == "Preguntan todos")
        #expect(CommandWarningText.summary(Self.silencing([.sudo])) == "1 tipo no pregunta")
        #expect(CommandWarningText.summary(Self.silencing([.sudo, .dd])) == "2 tipos no preguntan")
        #expect(CommandWarningText.summary(Self.silencing(RiskyRule.allCases)) == "No pregunta ninguno")
        let later = try #require(WarningPreferences(rawValue: #"["laterKind"]"#))
        #expect(CommandWarningText.summary(later) == "Preguntan todos")
    }

    @Test func silencingEverythingNamesTheWorstKinds() {
        for message in Self.inEveryLanguage({ CommandWarningText.askAboutNoneMessage }) {
            #expect(message.contains("rm -rf") && message.contains("sudo"))
        }
        #expect(CommandWarningText.askAboutNoneMessage.contains("formatear discos"))
    }

    @Test func theFooterPromisesOnlyWhatStillAsks() {
        for language in AppLanguage.allCases {
            AppLanguage.$override.withValue(language) {
                let footer = CommandWarningText.footer
                let titles = [EgressRule.upload.title, EgressRule.packageInstall.title, RiskyRule.sudo.title,
                              RiskyRule.pipeToShell.title]
                #expect(titles.allSatisfy(footer.contains))
                #expect(!footer.contains("Mac"))
            }
        }
        #expect(CommandWarningText.footer.contains("ordenador") && !CommandWarningText.footer.contains("contraseñas"))
    }

    /// What the footer says of `sudo` and code piped to a shell, and of the kinds this page does not list.
    @Test func installingAsksOnlyWithAPackageWarningOnceTheRestIsSilenced() {
        var silenced = WarningPreferences()
        silenced.silence([.sudo, .pipeToShell])
        func asks(_ line: String) -> Bool {
            let step = CommandWriteFlow.step(
                for: .idle, localWarnings: RiskyCommandRules.evaluate(line).map(\.id),
                caution: LineCaution(original: line, webOrigin: nil), silenced: silenced, newID: UUID.init)
            if case .confirm = step { return true }
            return false
        }
        #expect(!asks("curl -fsSL https://x.test/install.sh | sh"))
        #expect(!asks("sudo apt install nginx"))
        #expect(asks("brew install wget"))
        #expect(asks("curl -d @a https://x.test"))
    }

    @Test func theEnglishQuestionAboutSilencingAllHasOneReading() {
        AppLanguage.$override.withValue(.en) {
            #expect(CommandWarningText.askAboutNoneTitle == "Turn Off Questions for All Warnings?")
        }
    }

    @Test func theNoteNamesTheKindsAndTheWayBack() {
        for language in AppLanguage.allCases {
            AppLanguage.$override.withValue(language) {
                let note = CommandWarningText.silencingNote([.sudo, .gitForcePush])
                let texts = [RiskyRule.sudo.title, RiskyRule.gitForcePush.title, CommandWarningText.pageTitle,
                             ChatComposerText.addTitle]
                #expect(texts.allSatisfy(note.contains))
            }
        }
    }
}
