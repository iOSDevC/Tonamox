import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct ChatSamplingTests {
    private func sampling(temperature: Double?, topP: Double?, mode: ChatTemperatureMode = .recommended,
                          custom: Double = 0.7, engine: ChatSamplingEngine = .onDevice) -> ChatSampling {
        ChatSampling.effective(recommendedTemperature: temperature, recommendedTopP: topP, mode: mode,
                               customTemperature: custom, engine: engine)
    }

    @Test func recommendationIsUsedOnDevice() {
        let granite = sampling(temperature: 1.0, topP: 0.95)
        #expect(granite == ChatSampling(origin: .recommended, temperature: 1.0, topP: 0.95, topPDropped: false))
        #expect(ChatSamplingText.summary(granite) == "Recomendada: 1,0 · top_p 0,95")
    }

    @Test func overrideReplacesTemperatureAndKeepsRecommendedTopP() {
        let custom = sampling(temperature: 0.1, topP: 0.95, mode: .custom, custom: 0.74)
        #expect(custom == ChatSampling(origin: .custom, temperature: 0.7, topP: 0.95, topPDropped: false))
        #expect(ChatSamplingText.summary(custom) == "Personalizada: 0,7 · top_p 0,95")
    }

    @Test func overrideIsClampedToTheSliderRange() {
        #expect(sampling(temperature: nil, topP: nil, mode: .custom, custom: 5).temperature == 1.2)
        #expect(sampling(temperature: nil, topP: nil, mode: .custom, custom: .nan).temperature
            == TemperatureText.initialValue)
    }

    @Test func modelWithoutRecommendationFallsBackToTwoTenths() {
        let imported = sampling(temperature: nil, topP: nil)
        #expect(imported == ChatSampling(origin: .fallback, temperature: 0.2, topP: nil, topPDropped: false))
        #expect(ChatSamplingText.summary(imported) == "Sin recomendación: 0,2")
    }

    @Test func topPWithoutTemperatureKeepsTheFallbackTemperature() {
        let only = sampling(temperature: nil, topP: 0.8)
        #expect(only == ChatSampling(origin: .fallback, temperature: 0.2, topP: 0.8, topPDropped: false))
    }

    @Test func presetWithoutTemperatureIsNotApplicable() {
        for mode in ChatTemperatureMode.allCases {
            let gemini = sampling(temperature: 1.0, topP: 0.95, mode: mode, engine: .ignoresTemperature)
            #expect(gemini == ChatSampling(origin: .notApplicable, temperature: nil, topP: nil, topPDropped: false))
            #expect(ChatSamplingText.summary(gemini) == ChatSamplingText.notApplicable)
        }
    }

    @Test func temperatureOnlyEnginesDropTopPAndSayIt() {
        let remote = sampling(temperature: 0.3, topP: 0.9, engine: .temperatureOnly)
        #expect(remote == ChatSampling(origin: .recommended, temperature: 0.3, topP: nil, topPDropped: true))
        #expect(ChatSamplingText.summary(remote) == "Recomendada: 0,3 · top_p no se envía a este motor")
        #expect(sampling(temperature: nil, topP: nil, engine: .temperatureOnly).topPDropped == false)
    }

    @Test func invalidRecommendationsCountAsAbsent() {
        #expect(sampling(temperature: -1, topP: 0).origin == .fallback)
        #expect(sampling(temperature: .infinity, topP: 1.5).topP == nil)
        #expect(sampling(temperature: 0, topP: 1).temperature == 0)
        #expect(sampling(temperature: 0, topP: 1).topP == 1)
    }

    @Test func storedModeDefaultsToRecommended() {
        #expect(ChatTemperatureMode.stored(nil) == .recommended)
        #expect(ChatTemperatureMode.stored("bogus") == .recommended)
        #expect(ChatTemperatureMode.stored("custom") == .custom)
    }

    @Test(arguments: [
        (AppLanguage.es, "Un modelo MLX del dispositivo se vuelve a cargar al cambiarla; uno GGUF no."),
        (.en, "An on-device MLX model is reloaded when it changes; a GGUF one is not."),
        (.ko, "온도를 변경하면 온디바이스 MLX 모델은 다시 로드하지만 GGUF 모델은 다시 로드하지 않습니다."),
        (.zhHans, "更改温度后，设备端MLX模型会重新加载，GGUF模型不会。")
    ])
    func footerSaysOnlyMLXReloads(_ language: AppLanguage, _ sentence: String) {
        AppLanguage.$override.withValue(language) {
            #expect(ChatSamplingText.footer.contains(sentence))
        }
    }

    @Test func numbersUseSpanishDecimals() {
        #expect(ChatSamplingText.number(0.1) == "0,1")
        #expect(ChatSamplingText.number(0.95) == "0,95")
        #expect(ChatSamplingText.number(1) == "1,0")
    }
}
