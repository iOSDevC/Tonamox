import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct ExpertCacheMarkTests {
    private static let direct = ExpertCacheSetting.cache(bytes: 2 << 30, reads: .direct)

    @Test func aLeftoverMarkIsTakenOnce() throws {
        try withDefaults { defaults in
            let store = ExpertCacheMarkStore(defaults: defaults)
            #expect(store.takeLeftover() == nil)
            let mark = ExpertCacheMark(modelID: "m", modelTitle: "Qwen4", startedAt: Date(timeIntervalSince1970: 1))
            store.write(mark)
            #expect(ExpertCacheMarkStore(defaults: defaults).takeLeftover() == mark)
            #expect(store.takeLeftover() == nil)
            store.write(mark)
            store.clear()
            #expect(store.takeLeftover() == nil)
            defaults.set(Data("x".utf8), forKey: ExpertCacheMarkStore.defaultsKey)
            #expect(store.takeLeftover() == nil && defaults.object(forKey: ExpertCacheMarkStore.defaultsKey) == nil)
        }
    }

    @Test func aLeftoverTurnsTheCacheOffAndTheUserCanTurnItOnAgain() throws {
        try withDefaults { defaults in
            let (preferences, store) = (ExpertCachePreferences(defaults: defaults),
                                        ExpertCacheTurnedOffStore(defaults: defaults))
            preferences.set(Self.direct, for: "m")
            preferences.set(Self.direct, for: "other")
            #expect(store.turnOff(modelID: "m", title: "Qwen4", reason: .appClosed))
            #expect(preferences.setting(for: "m") == nil && preferences.setting(for: "other") == Self.direct)
            #expect(store.value(for: "m")?.setting == Self.direct && store.value(for: "m")?.reason == .appClosed)
            #expect(!store.turnOff(modelID: "m", title: "Qwen4", reason: .memoryCritical), "already off")
            #expect(store.value(for: "m")?.reason == .appClosed)

            store.dismiss(modelID: "m")
            #expect(store.value(for: "m")?.isDismissed == true)
            store.turnOnAgain(modelID: "m")
            #expect(preferences.setting(for: "m") == Self.direct, "size and read mode")
            #expect(store.all.isEmpty)
        }
    }

    @Test func aChoiceInTheControlForgetsTheRecord() throws {
        try withDefaults { defaults in
            let store = ExpertCacheTurnedOffStore(defaults: defaults)
            ExpertCachePreferences(defaults: defaults).set(Self.direct, for: "m")
            store.turnOff(modelID: "m", title: "Qwen4", reason: .memoryWarning)
            store.forget(modelID: "m")
            #expect(store.value(for: "m") == nil)
            #expect(ExpertCachePreferences(defaults: defaults).setting(for: "m") == nil)
        }
    }

    @Test func aModelWithoutACacheIsNotRecorded() throws {
        try withDefaults { defaults in
            let store = ExpertCacheTurnedOffStore(defaults: defaults)
            #expect(!store.turnOff(modelID: "m", title: "Qwen4", reason: .appClosed))
            #expect(store.all.isEmpty)
        }
    }

    @Test func onlyAClosureNamesTheModelAndNoneNamesACause() {
        let closed = ExpertCacheTurnedOff(modelTitle: "Qwen4", savedSetting: Self.direct.rawValue, reason: .appClosed,
                                          isDismissed: false)
        let warned = ExpertCacheTurnedOff(modelTitle: "Qwen4", savedSetting: Self.direct.rawValue,
                                          reason: .memoryWarning, isDismissed: false)
        let texts = [AppLanguage.es, .en, .ko, .zhHans].map { language in
            AppLanguage.$override.withValue(language) { MemoryPressureText.cacheTurnedOff(closed) }
        }
        #expect(texts.allSatisfy { $0.contains("Qwen4") && !$0.contains("iOS") } && Set(texts).count == 4)
        #expect(texts[1].contains("The reason is not known."))
        #expect(MemoryPressureText.cacheTurnedOff(warned) == MemoryPressureText.cacheOff)
        #expect(MemoryPressureText.turnCacheOnAgain(bytes: 2 << 30) == "Volver a activar la caché (2 GiB)")
    }
}
