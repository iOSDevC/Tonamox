import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct VenicePlaintextSendTests {
    @Test func veniceWithE2EEPrefixIsPlaintextIgnoringCase() {
        #expect(VenicePlaintextSend.applies(preset: .venice, modelID: "e2ee-qwen-2-5-7b-p"))
        #expect(VenicePlaintextSend.applies(preset: .venice, modelID: "E2EE-Qwen-2-5-7b-p"))
        #expect(VenicePlaintextSend.applies(preset: .venice, modelID: " e2ee-glm "))
    }

    @Test func veniceWithListedFlagIsPlaintextWithoutPrefix() {
        #expect(VenicePlaintextSend.applies(preset: .venice, modelID: "private-glm", listedEncryption: true))
    }

    @Test func falseListFlagDoesNotHideThePrefix() {
        #expect(VenicePlaintextSend.applies(preset: .venice, modelID: "e2ee-glm", listedEncryption: false))
    }

    @Test func otherProvidersWithE2EEIdAreNotMarked() {
        #expect(!VenicePlaintextSend.applies(preset: .openRouter, modelID: "e2ee-qwen-2-5-7b-p"))
        #expect(!VenicePlaintextSend.applies(preset: nil, modelID: "e2ee-qwen-2-5-7b-p", listedEncryption: true))
        #expect(!VenicePlaintextSend.applies(providerID: "custom.server", modelID: "e2ee-qwen-2-5-7b-p"))
    }

    @Test func normalVeniceModelIsNotMarked() {
        #expect(!VenicePlaintextSend.applies(preset: .venice, modelID: "z-ai-glm-5-3"))
        #expect(!VenicePlaintextSend.applies(preset: .venice, modelID: "z-ai-glm-5-3", listedEncryption: false))
        #expect(!VenicePlaintextSend.applies(preset: .venice, modelID: "glm-e2ee-like"))
    }

    @Test func providerIDOfTheVenicePresetResolves() {
        #expect(VenicePlaintextSend.applies(providerID: ProviderPreset.venice.keychainAccount, modelID: "e2ee-glm"))
        #expect(!VenicePlaintextSend.applies(providerID: ProviderPreset.venice.keychainAccount, modelID: "kimi-k2-6"))
    }

    @Test func cacheHitIsNotMarkedButANetworkSendIs() {
        #expect(VenicePlaintextSend.marksTurn(applies: true, fromCache: false))
        #expect(!VenicePlaintextSend.marksTurn(applies: true, fromCache: true))
        #expect(!VenicePlaintextSend.marksTurn(applies: false, fromCache: false))
        #expect(!VenicePlaintextSend.marksTurn(applies: false, fromCache: true))
    }

    @Test func listedFlagIsReadFromTheLoadedList() {
        let entries = [ProviderModelEntry(id: "private-glm", offersEndToEndEncryption: true),
                       ProviderModelEntry(id: "kimi-k2-6")]
        #expect(VenicePlaintextSend.listedEncryption(of: "private-glm", in: entries) == true)
        #expect(VenicePlaintextSend.listedEncryption(of: "kimi-k2-6", in: entries) == false)
        #expect(VenicePlaintextSend.listedEncryption(of: "missing", in: entries) == nil)
        #expect(VenicePlaintextSend.listedEncryption(of: "private-glm", in: nil) == nil)
    }

    @Test func textsSayUnencryptedAndNeverClaimPrivacy() {
        #expect(VenicePlaintextText.turnLabel == "Enviado sin cifrar")
        for text in [VenicePlaintextText.consentLine, VenicePlaintextText.turnLabelSpoken,
                     ProviderModelListText.endToEndNote] {
            #expect(text.contains("sin cifrar"))
            #expect(!text.localizedCaseInsensitiveContains("privad"))
            #expect(!text.contains("podría rechaz"))
        }
        #expect(VenicePlaintextText.consentLine.contains("Venice ve el texto"))
        #expect(ProviderModelListText.endToEndNote.contains("Venice ve el texto"))
    }
}
