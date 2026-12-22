import Foundation
import XCTest
@testable import TonamoxCore

/// In-memory keychain only: nothing here touches the login keychain.
final class WorkerEndpointTests: XCTestCase {
    private let secret = "tnx_SECRETVALUE0123456789abcdefghijklmnopqrstu"

    private func withFakeKeychain(_ body: (FakeKeychain) throws -> Void) throws {
        let keychain = FakeKeychain()
        let location = KeychainStore.Location(service: "dev.auralocal.tests.workers", accessGroup: nil)
        try KeychainStore.$backendOverride.withValue(keychain) {
            try KeychainStore.$locationOverride.withValue(location) { try body(keychain) }
        }
    }

    func testTheKeyLivesUnderItsOwnAccountAndCanBeForgotten() throws {
        try withFakeKeychain { keychain in
            let blue = WorkerEndpoint(name: "Phone", udid: "00000000-AAAA")
            let other = WorkerEndpoint(name: "Otro", udid: "00008150-BBBB")
            XCTAssertEqual(blue.keychainAccount, "worker.iphone.00000000-AAAA")
            XCTAssertEqual(blue.port, 47830)
            XCTAssertFalse(blue.hasKey)

            try blue.storeKey(secret)
            XCTAssertEqual(blue.readKey(), secret)
            XCTAssertTrue(blue.hasKey)
            XCTAssertNil(other.readKey())

            try blue.storeKey("tnx_newer")
            XCTAssertEqual(blue.readKey(), "tnx_newer")
            XCTAssertEqual(keychain.count, 1)

            blue.forgetKey()
            XCTAssertNil(blue.readKey())
            XCTAssertFalse(blue.hasKey)
        }
    }

    func testTheSavedEndpointNeverCarriesTheKey() throws {
        try withFakeKeychain { _ in
            var blue = WorkerEndpoint(name: "Phone", udid: "00000000-AAAA")
            blue.keyID = UUID()
            blue.keyLabel = "mac:Studio"
            try blue.storeKey(secret)
            let encoded = String(decoding: try JSONEncoder().encode(blue), as: UTF8.self)
            var dumped = ""
            dump(blue, to: &dumped)
            for text in [encoded, String(describing: blue), String(reflecting: blue), dumped] {
                XCTAssertFalse(text.contains(secret))
            }
            XCTAssertEqual(try JSONDecoder().decode(WorkerEndpoint.self, from: Data(encoded.utf8)), blue)
        }
    }

    func testAModelChangeIsSeenOnlyAfterACheck() {
        var blue = WorkerEndpoint(name: "Phone", udid: "00000000-AAAA")
        let model = WorkerModel(id: "lfm3-1.7b", contextLength: 4096, egressKind: "on_device")
        XCTAssertFalse(blue.modelChanged(to: model))
        blue.servedModelID = "lfm3-1.7b"
        XCTAssertFalse(blue.modelChanged(to: model))
        blue.servedModelID = "qwen3-4b"
        XCTAssertTrue(blue.modelChanged(to: model))
    }

    func testRelinkingKeepsTheReplacedKeyIDForRevocation() {
        var blue = WorkerEndpoint(name: "Phone", udid: "00000000-AAAA")
        let first = UUID(), second = UUID()
        blue.recordLink(keyID: first, label: "mac:Studio")
        XCTAssertNil(blue.strayKeyIDs)
        blue.servedModelID = "lfm3-1.7b"
        blue.recordLink(keyID: second, label: "mac:Studio")
        XCTAssertEqual(blue.keyID, second)
        XCTAssertEqual(blue.strayKeyIDs, [first])
        XCTAssertNil(blue.servedModelID)
        blue.recordLink(keyID: second, label: "mac:Studio")
        XCTAssertEqual(blue.strayKeyIDs, [first])
    }

    func testAKeyThatWasNeverStoredIsListedOnce() {
        var blue = WorkerEndpoint(name: "Phone", udid: "00000000-AAAA")
        let unsaved = UUID()
        blue.recordStrayKey(unsaved)
        blue.recordStrayKey(unsaved)
        XCTAssertEqual(blue.strayKeyIDs, [unsaved])
        XCTAssertNil(blue.keyID)
    }

    func testAnEndpointSavedBeforeStrayKeysStillDecodes() throws {
        let saved = #"{"name":"Phone","udid":"00000000-AAAA","port":47830,"#
            + #""keychainAccount":"worker.iphone.00000000-AAAA"}"#
        let decoded = try JSONDecoder().decode(WorkerEndpoint.self, from: Data(saved.utf8))
        XCTAssertEqual(decoded.udid, "00000000-AAAA")
        XCTAssertNil(decoded.strayKeyIDs)
    }

    private func completion(_ text: String, reasoning: String? = nil) -> WorkerCompletion {
        WorkerCompletion(text: text, reasoning: reasoning, finishReason: "stop", promptTokens: 12,
                         completionTokens: 2, wallTime: .milliseconds(300))
    }

    func testThinkingThatCameBackBlocksTheSmoke() {
        XCTAssertEqual(WorkerSmokeVerdict(completion("OK")), .passed)
        XCTAssertEqual(WorkerSmokeVerdict(completion("OK", reasoning: "Let me think")), .thinkingActive)
        XCTAssertEqual(WorkerSmokeVerdict(completion("<think>hmm</think>OK")), .thinkingActive)
        XCTAssertEqual(WorkerSmokeVerdict(completion("OK", reasoning: "  \n")), .passed)
        XCTAssertEqual(WorkerSmokeVerdict(completion(" \n")), .emptyReply)
        XCTAssertTrue(WorkerSmokeVerdict.thinkingActive.blocks)
        XCTAssertTrue(WorkerSmokeVerdict.thinkingActive.message.hasPrefix("Pensamiento sigue activo"))
        XCTAssertFalse(WorkerSmokeVerdict.passed.blocks)
    }
}
