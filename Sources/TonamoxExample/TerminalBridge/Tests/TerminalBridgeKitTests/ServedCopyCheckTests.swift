import Testing
@testable import TerminalBridgeKit

@Suite struct ServedCopyCheckTests {
    private static func needsReload(served: String? = "file:m", copyIsLoaded: Bool? = true,
                                    isSwitching: Bool = false) -> Bool {
        ServedCopyCheck.needsReload(servedChoiceID: served, copyIsLoaded: copyIsLoaded, isSwitching: isSwitching)
    }

    @Test func onlyAReplacedCopyIsLoadedAgain() {
        #expect(!Self.needsReload())
        #expect(Self.needsReload(copyIsLoaded: false))
        #expect(!Self.needsReload(served: "apple", copyIsLoaded: nil))
    }

    @Test func aServerLeftWithoutAModelTriesAgain() {
        #expect(Self.needsReload(served: nil, copyIsLoaded: nil))
    }

    @Test func aSwitchInProgressIsLeftAlone() {
        #expect(!Self.needsReload(served: nil, copyIsLoaded: nil, isSwitching: true))
        #expect(!Self.needsReload(copyIsLoaded: false, isSwitching: true))
    }

    @Test func aModelUnloadedByACriticalMemoryEventIsNotLoadedAgainByItself() {
        #expect(!ServedCopyCheck.needsReload(servedChoiceID: nil, copyIsLoaded: nil, isSwitching: false,
                                             isHeldForMemory: true))
    }

    @Test func controlCenterDoesNotEndTheHold() {
        #expect(!ServedCopyCheck.reloadsOnReturn(wasInBackground: false, isHeldForMemory: true))
        #expect(ServedCopyCheck.reloadsOnReturn(wasInBackground: true, isHeldForMemory: true))
        #expect(ServedCopyCheck.reloadsOnReturn(wasInBackground: false, isHeldForMemory: false))
    }

    @Test func aStoppedServerIsNotSaidToBeOpen() {
        let open: [WebServerStatus] = [.listening(url: "http://127.0.0.1", observableByNetwork: false), .starting,
                                       .suspended(.appBackgrounded)]
        #expect(open.allSatisfy { ServedCopyCheck.shownHold("sin modelo", status: $0) == "sin modelo" })
        #expect(ServedCopyCheck.shownHold("sin modelo", status: .stopped) == nil)
        #expect(ServedCopyCheck.shownHold(nil, status: .starting) == nil)
    }
}
