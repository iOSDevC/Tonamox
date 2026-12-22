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
}
