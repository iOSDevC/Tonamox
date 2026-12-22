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
            let phone = WorkerEndpoint(name: "Phone", udid: "00000000-AAAA")
            let other = WorkerEndpoint(name: "Otro", udid: "00008150-BBBB")
            XCTAssertEqual(phone.keychainAccount, "worker.iphone.00000000-AAAA")
            XCTAssertEqual(phone.port, 47830)
            XCTAssertFalse(phone.hasKey)

            try phone.storeKey(secret)
            XCTAssertEqual(phone.readKey(), secret)
            XCTAssertTrue(phone.hasKey)
            XCTAssertNil(other.readKey())

            try phone.storeKey("tnx_newer")
            XCTAssertEqual(phone.readKey(), "tnx_newer")
            XCTAssertEqual(keychain.count, 1)

            phone.forgetKey()
            XCTAssertNil(phone.readKey())
            XCTAssertFalse(phone.hasKey)
        }
    }

    func testTheSavedEndpointNeverCarriesTheKey() throws {
        try withFakeKeychain { _ in
            var phone = WorkerEndpoint(name: "Phone", udid: "00000000-AAAA")
            phone.keyID = UUID()
            phone.keyLabel = "mac:Studio"
            try phone.storeKey(secret)
            let encoded = String(decoding: try JSONEncoder().encode(phone), as: UTF8.self)
            var dumped = ""
            dump(phone, to: &dumped)
            for text in [encoded, String(describing: phone), String(reflecting: phone), dumped] {
                XCTAssertFalse(text.contains(secret))
            }
            XCTAssertEqual(try JSONDecoder().decode(WorkerEndpoint.self, from: Data(encoded.utf8)), phone)
        }
    }

    func testAModelChangeIsSeenOnlyAfterACheck() {
        var phone = WorkerEndpoint(name: "Phone", udid: "00000000-AAAA")
        let model = WorkerModel(id: "lfm3-1.7b", contextLength: 4096, egressKind: "on_device")
        XCTAssertFalse(phone.modelChanged(to: model))
        phone.servedModelID = "lfm3-1.7b"
        XCTAssertFalse(phone.modelChanged(to: model))
        phone.servedModelID = "qwen3-4b"
        XCTAssertTrue(phone.modelChanged(to: model))
    }

    func testRelinkingKeepsTheReplacedKeyIDForRevocation() {
        var phone = WorkerEndpoint(name: "Phone", udid: "00000000-AAAA")
        let first = UUID(), second = UUID()
        phone.recordLink(keyID: first, label: "mac:Studio")
        XCTAssertNil(phone.strayKeyIDs)
        phone.servedModelID = "lfm3-1.7b"
        phone.recordLink(keyID: second, label: "mac:Studio")
        XCTAssertEqual(phone.keyID, second)
        XCTAssertEqual(phone.strayKeyIDs, [first])
        XCTAssertNil(phone.servedModelID)
        phone.recordLink(keyID: second, label: "mac:Studio")
        XCTAssertEqual(phone.strayKeyIDs, [first])
    }

    func testAKeyThatWasNeverStoredIsListedOnce() {
        var phone = WorkerEndpoint(name: "Phone", udid: "00000000-AAAA")
        let unsaved = UUID()
        phone.recordStrayKey(unsaved)
        phone.recordStrayKey(unsaved)
        XCTAssertEqual(phone.strayKeyIDs, [unsaved])
        XCTAssertNil(phone.keyID)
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
