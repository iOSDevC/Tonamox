import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct BedrockPresetTests {
    private let bedrock = ProviderPreset.bedrock

    @Test func matchesAWSDocumentation() {
        #expect(ProviderPresetID.bedrock.rawValue == "bedrock")
        #expect(bedrock.displayName == "Amazon Bedrock")
        #expect(bedrock.baseURL.appending(path: "chat/completions").absoluteString
            == "https://bedrock-runtime.us-east-1.amazonaws.com/openai/v1/chat/completions")
        #expect(bedrock.dialect == .openAICompatible)
        #expect(bedrock.keychainAccount == "cloud.bedrock")
        #expect(bedrock.modelDefaultsKey == "remote.bedrock.model")
        #expect(bedrock.choiceID == "remote:bedrock")
        #expect(bedrock.defaultModel == "global.amazon.ergo-1.0")
        #expect(bedrock.suggestions == ["us.amazon.ergo-1.0"])
        #expect(bedrock.keyConsoleURL.absoluteString
            == "https://docs.aws.amazon.com/bedrock/latest/userguide/api-keys.html")
        #expect(!bedrock.streaming)
        #expect(!bedrock.isPriced)
        #expect(ProviderPreset.all.last == bedrock)
        #expect(ProviderPreset.preset(.bedrock) == bedrock)
    }

    @Test func showsItsIconAndVeniceToo() {
        #expect(ProviderPresetID.bedrock.iconName == "ProviderBedrock")
        #expect(ProviderPresetID.venice.iconName == "ProviderVenice")
        #expect(ProviderPresetID.allCases.allSatisfy { $0.iconName != nil })
    }

    @Test func textOnly() {
        #expect(!ChatImageSupport.acceptsImages(.bedrock))
        #expect(ChatImageSupport.refusal(for: .remotePreset(.bedrock)) != nil)
    }

    @Test func neverFetchesAModelList() {
        #expect(bedrock.modelCatalog == nil)
    }

    @Test func offersEffortLowByDefaultAndNeverNone() throws {
        #expect(bedrock.extraBodyFields.isEmpty)
        #expect(bedrock.reasoningDialect == .reasoningEffort)
        #expect(!bedrock.sendsThinkingOffByDefault(model: "global.amazon.ergo-1.0"))
        for model in [bedrock.defaultModel ?? ""] + bedrock.suggestions {
            let capability = RemoteReasoningTable.capability(preset: .bedrock, model: model)
            #expect(capability.thinking == .alwaysOn, "\(model)")
            let control = try #require(capability.effort)
            #expect(control.values == ["low", "medium", "high", "xhigh", "max"])
            #expect(control.defaultValue == "low")
            #expect(bedrock.defaultRemoteReasoning(model: model) == RemoteReasoningFields(effort: "low"))
        }
        #expect(RemoteReasoningTable.capability(preset: .bedrock, model: "eu.amazon.ergo-1.0") == .unknown)
        #expect(bedrock.defaultRemoteReasoning(model: "eu.amazon.ergo-1.0") == nil)
    }

    @Test func everyChoiceSendsAnEffortErgoAcceptsAndNeverThinkingOff() {
        let accepted: Set<String> = ["low", "medium", "high", "xhigh", "max"]
        let capability = RemoteReasoningTable.capability(preset: .bedrock, model: "global.amazon.ergo-1.0")
        let choices = [ReasoningChoice(), ReasoningChoice(thinking: false), ReasoningChoice(thinking: true),
                       ReasoningChoice(effort: "none")]
        for level in ReasoningSetting.allCases {
            for globalOff in [false, true] {
                for choice in choices {
                    let resolved = ReasoningResolution.resolve(capability: capability, choice: choice,
                                                               globalThinkingOff: globalOff, level: level,
                                                               engine: .remote)
                    let fields = resolved.remoteFields
                    #expect(fields?.thinking == nil, "\(level) \(choice) \(globalOff)")
                    #expect(fields?.effort.map(accepted.contains) == true, "\(level) \(choice) \(globalOff)")
                }
            }
        }
    }

    @Test func requestAsksForAtLeast8192Tokens() {
        #expect(bedrock.minimumReplyTokens == 8192)
        for length in ReplyLength.allCases {
            #expect(bedrock.requestMaxTokens(length.tokens) == 8192, "\(length)")
        }
        #expect(bedrock.requestMaxTokens(12_000) == 12_000)
        #expect(bedrock.requestMaxTokens(GeneratedTestPrompt.maxOutputTokens) == 8192)
    }

    @Test func otherPresetsKeepThePlannedTokens() {
        for preset in ProviderPreset.all where preset.id != .bedrock {
            #expect(preset.minimumReplyTokens == nil, "\(preset.id)")
            #expect(preset.requestMaxTokens(400) == 400, "\(preset.id)")
        }
    }

    @Test func notesAreFactualAndSpanish() {
        let note = bedrock.retentionNote
        #expect(note.hasPrefix("Se envía a Amazon Bedrock"))
        #expect(note.contains("1 de diciembre de 2026"))
        #expect(note.contains("registro de invocaciones"))
        #expect(!note.localizedCaseInsensitiveContains("privad"))
        let behaviour = try? #require(bedrock.behaviourNote)
        #expect(behaviour?.contains("entera al final") == true)
        #expect(behaviour?.contains("8192") == true)
        #expect(behaviour?.contains("«" + ProvidersFormText.otherTitle + "»") == true)
        #expect(behaviour?.contains("como máximo a las 12 horas") == true)
        #expect(note.contains("las peticiones ni las respuestas"))
        #expect(note.contains("operadores de AWS"))
        #expect(ProvidersFormText.presetFooter(bedrock).contains(ProvidersFormText.unknownCost))
        #expect(ProvidersFormText.getKeyHint(bedrock).contains("guía de AWS"))
        #expect(ProvidersFormText.getKeyHint(.miniMax).contains("consola de MiniMax"))
    }

    // Bedrock API keys are long base64 tokens; nothing may cut or reshape them.
    @Test func longKeyIsKeptIntact() {
        let key = "bedrock-api-key-" + String(repeating: "QUJDRGVm.Z2hp/aWprbA==+", count: 90)
        #expect(key.utf8.count > 2000)
        #expect(APIKeyInput.normalized(key) == key)
        #expect(APIKeyInput.normalized("  " + key + "\n") == key)
    }

    @Test func longKeyEchoedByTheServerIsRedacted() {
        let key = "bedrock-api-key-" + String(repeating: "QUJDRGVm.Z2hp/aWprbA==+", count: 90)
        let detail = RemoteHTTPErrorText.providerDetail(from: #"{"message":"bad "# + key + #""}"#, redacting: [key])
        #expect(detail?.contains(key) == false)
        #expect(detail?.contains("QUJDRGVm") == false)
    }
}
