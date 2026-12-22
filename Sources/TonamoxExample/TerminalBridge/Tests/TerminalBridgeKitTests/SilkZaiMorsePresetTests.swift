import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct SilkZaiMorsePresetTests {
    private static func chatURL(_ preset: ProviderPreset) -> String {
        preset.baseURL.appending(path: "chat/completions").absoluteString
    }

    @Test func silkComputeMatchesItsDocumentation() {
        let silk = ProviderPreset.silkCompute
        #expect(ProviderPresetID.silkCompute.rawValue == "silkcompute")
        #expect(Self.chatURL(silk) == "https://api.silkcompute.com/chat/completions")
        #expect(silk.dialect == .openAICompatible)
        #expect(silk.keychainAccount == "cloud.silkcompute")
        #expect(silk.modelDefaultsKey == "remote.silkcompute.model")
        #expect(silk.choiceID == "remote:silkcompute")
        #expect(silk.keyConsoleURL.absoluteString == "https://platform.silkcompute.com/api-keys")
        #expect(silk.streaming)
        #expect(silk.honoursTemperature)
        #expect(!silk.isPriced)
        #expect(silk.modelCatalog == nil)
    }

    @Test func silkComputeOffersNoUncensoredModelByDefault() {
        let silk = ProviderPreset.silkCompute
        #expect(silk.defaultModel == nil)
        #expect(silk.suggestions.isEmpty)
        #expect(silk.modelID(saved: nil) == nil)
        #expect(ProvidersFormText.savedMessage(silk).contains("Elige un modelo"))
    }

    @Test func silkComputeOffersEffortForAnyModelWithTheMinimumPreselected() throws {
        let silk = ProviderPreset.silkCompute
        #expect(silk.extraBodyFields.isEmpty)
        #expect(silk.reasoningDialect == .reasoningEffort)
        for model in ["glm-5.3-flash-uncensored", "hy4-uncensored", "a-model-typed-later"] {
            let capability = RemoteReasoningTable.capability(preset: .silkCompute, model: model)
            #expect(capability.thinking == .alwaysOn, "\(model)")
            let control = try #require(capability.effort)
            #expect(control.values == ["none", "low", "high", "max"])
            #expect(control.defaultValue == "none")
            #expect(control.offValue == nil)
            #expect(silk.defaultRemoteReasoning(model: model) == RemoteReasoningFields(effort: "none"))
        }
        #expect(RemoteReasoningTable.capability(preset: .silkCompute, model: " ") == .unknown)
        #expect(silk.behaviourNote?.contains("Mínimo del modelo") == true)
    }

    @Test func silkMinimumIsNamedAsAMinimumNotAsOff() throws {
        let capability = RemoteReasoningTable.capability(preset: .silkCompute, model: "hy4-uncensored")
        let control = try #require(capability.effort)
        #expect(ReasoningControlText.pickerTitle("none", control: control) == "Mínimo del modelo (predeterminado)")
        #expect(ReasoningControlText.pickerTitle("low", control: control) == "Bajo")
        let resolved = ReasoningResolution.resolve(capability: capability, choice: .modelDefault, level: .medium,
                                                   engine: .remote)
        #expect(resolved.effort == "none")
        #expect(resolved.allowance == ReasoningAllowance.low)
        #expect(ReasoningControlText.chipLabel(resolved, control: control) == "Pensamiento · Mínimo del modelo")
        #expect(ReasoningControlText.accessibilityLabel(resolved, control: control)
            == "Pensamiento, activado, esfuerzo mínimo del modelo")
        #expect(ReasoningControlText.effortOptions(control).map(\.value) == ["none", "low", "high", "max"])
    }

    @Test func zAIMatchesItsDocumentation() {
        let zAI = ProviderPreset.zAI
        #expect(ProviderPresetID.zAI.rawValue == "zai")
        #expect(Self.chatURL(zAI) == "https://api.z.ai/api/paas/v4/chat/completions")
        #expect(!zAI.baseURL.absoluteString.contains("coding"))
        #expect(zAI.keychainAccount == "cloud.zai")
        #expect(zAI.defaultModel == "glm-5.3-flash")
        #expect(zAI.suggestions == ["glm-5.4"])
        #expect(zAI.keyConsoleURL.absoluteString == "https://z.ai/manage-apikey/apikey-list")
        #expect(zAI.modelCatalog == nil)
    }

    @Test func zAIAvoidsUndocumentedFieldsAndForcedMaxEffort() throws {
        let zAI = ProviderPreset.zAI
        #expect(!zAI.streaming)
        #expect(!zAI.honoursTemperature)
        #expect(zAI.extraBodyFields.isEmpty)
        #expect(zAI.reasoningDialect == .reasoningEffort)
        for model in ["glm-5.3-flash", "glm-5.4", "glm-5.3", "GLM-5.4"] {
            let control = try #require(RemoteReasoningTable.capability(preset: .zAI, model: model).effort)
            #expect(control.values == ["low", "high", "max"], "\(model)")
            #expect(control.defaultValue == "low", "\(model)")
        }
        #expect(RemoteReasoningTable.capability(preset: .zAI, model: "glm-4.6") == .unknown)
        #expect(zAI.defaultRemoteReasoning(model: "glm-4.6") == nil)
        let note = zAI.behaviourNote ?? ""
        #expect(note.contains("entera al final"))
        #expect(note.contains("Coding Plan"))
    }

    @Test func morseMatchesItsDocumentation() {
        let morse = ProviderPreset.morse
        #expect(ProviderPresetID.morse.rawValue == "morse")
        #expect(Self.chatURL(morse) == "https://inference.trymorse.ai/v1/chat/completions")
        #expect(morse.keychainAccount == "cloud.morse")
        #expect(morse.defaultModel == "deepseek/deepseek-v4.1-flash")
        #expect(morse.suggestions == ["moonshotai/kimi-k3.1-pro"])
        #expect(morse.keyConsoleURL.absoluteString == "https://console.trymorse.ai")
        #expect(morse.streaming)
        #expect(morse.honoursTemperature)
        #expect(morse.extraBodyFields.isEmpty)
        #expect(morse.modelCatalog == nil)
    }

    @Test func morseOffersEffortOnTheDocumentedModelsWithoutNone() throws {
        let morse = ProviderPreset.morse
        #expect(morse.reasoningDialect == .reasoningEffort)
        for model in ["deepseek/deepseek-v4.1-flash", "moonshotai/kimi-k3.1-pro", "z-ai/glm-5.3-flash"] {
            let control = try #require(RemoteReasoningTable.capability(preset: .morse, model: model).effort)
            #expect(control.values == ["low", "high", "max"], "\(model)")
            #expect(control.defaultValue == "low", "\(model)")
            #expect(morse.defaultRemoteReasoning(model: model) == RemoteReasoningFields(effort: "low"))
        }
        #expect(RemoteReasoningTable.capability(preset: .morse, model: "openai/gpt-oss-120b") == .unknown)
        #expect(morse.defaultRemoteReasoning(model: "openai/gpt-oss-120b") == nil)
    }

    @Test func noChoiceEverSendsThinkingOffOrAnUnlistedEffort() {
        let models: [(ProviderPresetID, String)] = [
            (.silkCompute, "hy4-uncensored"), (.zAI, "glm-5.4"), (.morse, "z-ai/glm-5.3-flash"),
        ]
        let choices = [ReasoningChoice(), ReasoningChoice(thinking: false), ReasoningChoice(effort: "max"),
                       ReasoningChoice(effort: "xhigh")]
        for (preset, model) in models {
            let capability = RemoteReasoningTable.capability(preset: preset, model: model)
            let values = Set(capability.effort?.values ?? [])
            for choice in choices {
                for globalOff in [false, true] {
                    let fields = ReasoningResolution.resolve(capability: capability, choice: choice,
                                                             globalThinkingOff: globalOff, level: .medium,
                                                             engine: .remote).remoteFields
                    #expect(fields?.thinking == nil, "\(preset) \(choice)")
                    #expect(fields?.effort.map(values.contains) == true, "\(preset) \(choice)")
                }
            }
        }
    }

    @Test func newPresetsSitBeforeVeniceAndBedrock() throws {
        let ids = ProviderPreset.all.map(\.id)
        let orca = try #require(ids.firstIndex(of: .orcaRouter))
        #expect(Array(ids[(orca + 1)...(orca + 3)]) == [.silkCompute, .zAI, .morse])
        for preset in [ProviderPreset.silkCompute, .zAI, .morse] {
            #expect(ProviderPreset.preset(preset.id) == preset)
            #expect(ProviderPreset.preset(providerID: preset.keychainAccount) == preset)
            #expect(preset.iconName != nil)
            #expect(preset.minimumReplyTokens == nil)
            #expect(!ChatImageSupport.acceptsImages(preset.id))
            #expect(!preset.sendsThinkingOffByDefault(model: preset.defaultModel ?? ""))
            for model in [preset.defaultModel ?? ""] + preset.suggestions where !model.isEmpty {
                #expect(RemoteReasoningTable.capability(preset: preset.id, model: model).showsEffort, "\(model)")
            }
            #expect(preset.retentionNote.hasPrefix("Se envía a"))
            #expect(ProvidersFormText.presetFooter(preset).contains(ProvidersFormText.unknownCost))
            #expect(ProvidersFormText.linkFooter.contains(preset.shortName))
        }
    }
}
