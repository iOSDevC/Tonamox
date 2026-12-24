import Foundation
import Testing
@testable import TerminalBridgeKit

private func english<T>(_ body: () throws -> T) rethrows -> T {
    try AppLanguage.$override.withValue(.en, operation: body)
}

private func spanish<T>(_ body: () throws -> T) rethrows -> T {
    try AppLanguage.$override.withValue(.es, operation: body)
}

@Suite struct ExpertCacheSettingTests {
    private static let gibibyte = 1_073_741_824

    private static func cache(_ gibibytes: Int, _ reads: ExpertCacheSetting.ReadMode = .automatic)
        -> ExpertCacheSetting {
        .cache(bytes: gibibytes * gibibyte, reads: reads)
    }

    @Test func offersOffAndTheSizesThatFit() {
        let all = ExpertCacheSummary(stored: nil) { _, _ in true }
        #expect(all.options == [.off, Self.cache(2), Self.cache(3), Self.cache(4)])
        #expect(all.selected == .off)
        #expect(all.memoryNote == nil && all.warning == nil)
        let small = ExpertCacheSummary(stored: nil) { bytes, _ in bytes < 3 * Self.gibibyte }
        #expect(small.options == [.off, Self.cache(2)])
        #expect(ExpertCacheSummary(stored: nil) { _, _ in false }.options == [.off])
    }

    @Test func storedSizeThatNoLongerFitsStaysSelectedWithAWarning() {
        spanish {
            let summary = ExpertCacheSummary(stored: Self.cache(4, .direct)) { bytes, _ in bytes < 3 * Self.gibibyte }
            #expect(summary.selected == Self.cache(4, .direct))
            #expect(summary.options == [.off, Self.cache(2, .direct), Self.cache(4, .direct)])
            #expect(summary.warning == ExpertCacheText.doesNotFit)
            #expect(summary.memoryNote == "Usa 4 GiB más de memoria; con poca memoria iOS puede cerrar la app.")
            let fitting = ExpertCacheSummary(stored: Self.cache(2)) { _, _ in true }
            #expect(fitting.warning == nil)
            #expect(fitting.memoryNote != nil)
        }
    }

    @Test(arguments: AppLanguage.allCases)
    func sizeThatFitsTheLimitButNotTheMemoryFreeNowStaysSelectedWithAWarning(language: AppLanguage) {
        AppLanguage.$override.withValue(language) {
            let summary = ExpertCacheSummary(stored: Self.cache(3, .direct), fitsNow: { bytes, reads in
                bytes < 3 * Self.gibibyte && reads == .direct
            }, fits: { _, _ in true })
            #expect(summary.warning == ExpertCacheText.doesNotFitNow)
            #expect(summary.selected == Self.cache(3, .direct))
            #expect(summary.options
                    == [.off, Self.cache(2, .direct), Self.cache(3, .direct), Self.cache(4, .direct)])
        }
    }

    @Test func theMemoryFreeNowOnlyWarnsAboutASelectedSizeThatFitsTheLimit() {
        let nothingFits: ExpertCacheSummary.FitCheck = { _, _ in false }
        let everythingFits: ExpertCacheSummary.FitCheck = { _, _ in true }
        let overLimit = ExpertCacheSummary(stored: Self.cache(4), fitsNow: nothingFits, fits: nothingFits)
        #expect(overLimit.warning == ExpertCacheText.doesNotFit)
        #expect(ExpertCacheSummary(stored: nil, fitsNow: nothingFits, fits: everythingFits).warning == nil)
        #expect(ExpertCacheSummary(stored: .off, fitsNow: nothingFits, fits: everythingFits).warning == nil)
        #expect(ExpertCacheSummary(stored: Self.cache(3), fitsNow: everythingFits, fits: everythingFits).warning == nil)
        #expect(ExpertCacheSummary(stored: Self.cache(3), fitsNow: nil, fits: everythingFits).warning == nil)
    }

    @Test func freeMemoryWarningInEveryLanguage() {
        let texts = AppLanguage.allCases.map { language in
            AppLanguage.$override.withValue(language) { ExpertCacheText.doesNotFitNow }
        }
        #expect(texts == [
            "Ahora no hay memoria libre suficiente para este tamaño y el modelo no se cargaría. Elige uno menor o "
                + "desactiva la caché.",
            "There is not enough free memory for this size right now, so the model would not load. Choose a smaller "
                + "size or turn the cache off.",
            "지금은 이 크기를 사용하기에 여유 메모리가 부족하여 모델이 로드되지 않습니다. 더 작은 크기를 선택하거나 캐시를 끄십시오.",
            "目前空闲内存不足，无法使用此容量，模型将无法加载。请选择更小的容量，或关闭缓存。",
        ])
    }

    /// Mapped reads need no staging buffer, so a size can fit in one mode only.
    @Test func theFitIsAskedInTheSelectedReadMode() {
        let fits = { (_: Int, reads: ExpertCacheSetting.ReadMode) in reads == .mapped }
        #expect(ExpertCacheSummary(stored: Self.cache(2, .mapped), fits: fits).warning == nil)
        #expect(ExpertCacheSummary(stored: Self.cache(2, .direct), fits: fits).warning != nil)
        #expect(ExpertCacheSummary(stored: nil, fits: fits).options == [.off])
    }

    @Test func readModeChangesKeepTheSizeAndNeverTurnTheCacheOn() {
        #expect(Self.cache(3).reading(.direct) == Self.cache(3, .direct))
        #expect(ExpertCacheSetting.off.reading(.direct) == .off)
        #expect(ExpertCacheSetting.off.bytes == nil && ExpertCacheSetting.off.reads == nil)
    }

    @Test func rawValueRoundTripsOnlyListedSizesAndModes() {
        let settings = [.off] + ExpertCacheSetting.sizes.flatMap { bytes in
            ExpertCacheSetting.ReadMode.allCases.map { ExpertCacheSetting.cache(bytes: bytes, reads: $0) }
        }
        #expect(settings.compactMap { ExpertCacheSetting(rawValue: $0.rawValue) } == settings)
        #expect(Self.cache(2, .direct).rawValue == "2147483648:direct")
        for raw in ["", "2147483648", "2147483648:", "2147483648:fast", "1073741824:direct", "2147483648:direct:x"] {
            #expect(ExpertCacheSetting(rawValue: raw) == nil)
        }
    }

    /// TonamoxCore's `ExpertCacheOptions.ReadMode` uses the same raw values; the app maps one to the other by them.
    @Test func readModesKeepTheNamesTheEngineLayerUses() {
        #expect(ExpertCacheSetting.ReadMode.allCases.map(\.rawValue) == ["automatic", "mapped", "direct"])
    }

    @Test func preferencesAreKeptPerModelAndOffRemovesTheEntry() throws {
        let suite = "ExpertCacheSettingTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = ExpertCachePreferences(defaults: defaults)

        preferences.set(Self.cache(2, .direct), for: "local__qwen4.gguf")
        preferences.set(Self.cache(3), for: "local__other.gguf")
        #expect(preferences.setting(for: "local__qwen4.gguf") == Self.cache(2, .direct))
        #expect(defaults.dictionary(forKey: "terminal.expertCache.v1")?.count == 2)
        preferences.set(.off, for: "local__qwen4.gguf")
        #expect(preferences.setting(for: "local__qwen4.gguf") == nil)
        #expect(defaults.dictionary(forKey: "terminal.expertCache.v1")?.keys.sorted() == ["local__other.gguf"])
    }

    @Test func controlTextInBothLanguages() {
        spanish {
            #expect(ExpertCacheText.title == "Caché de expertos (experimental)")
            #expect(ExpertCacheText.optionTitle(.off) == "Desactivada")
            #expect(ExpertCacheText.optionTitle(Self.cache(2)) == "2 GiB")
            #expect(ExpertCacheText.readsTitle == "Lectura")
            #expect(ExpertCacheSetting.ReadMode.allCases.map(ExpertCacheText.readsOption)
                == ["Automática", "Mapeada", "Directa"])
            #expect(ExpertCacheText.footer == "Guarda en memoria los expertos más usados. Puede acelerar la "
                + "respuesta, no los mensajes largos. Se aplica al recargar el modelo.")
            #expect(ExpertCacheText.doesNotFit == "No cabe con este contexto. Elige un tamaño menor o desactívala.")
            #expect(ExpertCacheText.engineRefused
                == "El motor no pudo crear la caché. Desactívala o elige otro tamaño.")
        }
        english {
            #expect(ExpertCacheText.title == "Expert cache (experimental)")
            #expect(ExpertCacheText.optionTitle(.off) == "Off")
            #expect(ExpertCacheText.readsTitle == "Reads")
            #expect(ExpertCacheSetting.ReadMode.allCases.map(ExpertCacheText.readsOption)
                == ["Automatic", "Mapped", "Direct"])
            #expect(ExpertCacheText.footer == "Keeps the most used experts in memory. It may speed up the reply, "
                + "not long messages. Applies when the model reloads.")
            #expect(ExpertCacheText.memoryNote(bytes: 2 * Self.gibibyte)
                == "Uses 2 GiB more memory; when memory is low, iOS may close the app.")
            #expect(ExpertCacheText.doesNotFit
                == "Does not fit with this context. Choose a smaller size or turn it off.")
            #expect(ExpertCacheText.engineRefused
                == "The engine could not create the cache. Turn it off or choose another size.")
        }
    }

    @Test func lastUseInBothLanguages() {
        let loaded = Self.gibibyte * 32 / 10
        let used = ExpertCacheLastUse.used(hits: 71, misses: 29, uploadedBytes: loaded, directReadBytes: loaded,
                                           directReadsFailed: false)
        #expect(spanish { ExpertCacheText.lastUse(used) }
            == "Último uso: 71 % de aciertos, 3,2 GiB cargados, 3,2 GiB con lectura directa")
        #expect(english { ExpertCacheText.lastUse(used) }
            == "Last use: 71% hits, 3.2 GiB loaded, 3.2 GiB with direct reads")
        #expect(spanish { ExpertCacheText.lastUse(.notUsed) } == "Último uso: la caché no se usó")
        #expect(english { ExpertCacheText.lastUse(.notUsed) } == "Last use: the cache was not used")
        #expect(spanish { ExpertCacheText.lastUse(.noData) } == "Último uso: sin datos")
        #expect(english { ExpertCacheText.lastUse(.noData) } == "Last use: no data")
        #expect(spanish { ExpertCacheText.lastUse(.notUsedInReply) }
            == "Último uso: la caché no se usó en la respuesta")
        #expect(english { ExpertCacheText.lastUse(.notUsedInReply) }
            == "Last use: the cache was not used for the reply")
    }

    @Test func lastUseClaimsDirectReadsOnlyWhenTheyWorked() {
        english {
            for bytes in [nil, 0] as [Int?] {
                #expect(ExpertCacheText.lastUse(.used(hits: 1, misses: 1, uploadedBytes: 512 << 20,
                                                      directReadBytes: bytes, directReadsFailed: false))
                    == "Last use: 50% hits, 512 MiB loaded")
            }
            #expect(ExpertCacheText.lastUse(.used(hits: 0, misses: 0, uploadedBytes: 0, directReadBytes: 1 << 30,
                                                  directReadsFailed: true))
                == "Last use: 0% hits, 0 MiB loaded, direct reads failed")
        }
    }
}
