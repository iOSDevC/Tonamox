import Foundation

/// Copy for the reaction to memory warnings: chat, web server, expert cache and the log. With `isManual` the app ran
/// the handler itself, so the text must not say that iOS warned.
public enum MemoryPressureText {
    // MARK: Chat

    public static func replyStopped(isManual: Bool) -> String {
        isManual
            ? AppLanguage.current.pick(es: "Respuesta detenida: prueba manual.", en: "Reply stopped: manual test.",
                                       ko: "답변 중단됨: 수동 테스트.", zh: "回答已停止：手动测试。")
            : AppLanguage.current.pick(es: "Respuesta detenida: iOS avisó de que queda muy poca memoria.",
                                       en: "Reply stopped: iOS warned that very little memory is left.",
                                       ko: "답변 중단됨: iOS에서 남은 메모리가 매우 부족하다고 알렸습니다.",
                                       zh: "回答已停止：iOS警告剩余内存极少。")
    }

    /// After a critical event.
    public static var unloaded: String {
        AppLanguage.current.pick(
            es: "El modelo se descargó de la memoria. Se cargará de nuevo con el próximo mensaje.",
            en: "The model was unloaded from memory. It will load again with the next message.",
            ko: "모델이 메모리에서 해제되었습니다. 다음 메시지를 보내면 다시 로드됩니다.",
            zh: "模型已从内存中卸载。发送下一条消息时会重新加载。")
    }

    public static var notFreedYet: String {
        AppLanguage.current.pick(es: "El modelo aún no ha liberado toda la memoria.",
                                 en: "The model has not freed all its memory yet.",
                                 ko: "모델이 아직 메모리를 모두 해제하지 않았습니다.", zh: "模型尚未释放全部内存。")
    }

    /// After a warning with the expert cache on.
    public static func unloadedAfterWarning(isManual: Bool) -> String {
        isManual
            ? AppLanguage.current.pick(
                es: "Prueba manual. El modelo se descargó de la memoria y la próxima vez se cargará sin la caché de "
                    + "expertos.",
                en: "Manual test. The model was unloaded from memory and will load without the expert cache next time.",
                ko: "수동 테스트. 모델이 메모리에서 해제되었으며 다음에는 전문가 캐시 없이 로드됩니다.",
                zh: "手动测试。模型已从内存中卸载，下次加载时不使用专家缓存。")
            : AppLanguage.current.pick(
                es: "iOS avisó de poca memoria. El modelo se descargó de la memoria y la próxima vez se cargará sin "
                    + "la caché de expertos.",
                en: "iOS warned of low memory. The model was unloaded from memory and will load without the expert "
                    + "cache next time.",
                ko: "iOS에서 메모리 부족을 알렸습니다. 모델이 메모리에서 해제되었으며 다음에는 전문가 캐시 없이 로드됩니다.",
                zh: "iOS发出内存不足警告。模型已从内存中卸载，下次加载时不使用专家缓存。")
    }

    /// The chat's notice once the release ended.
    public static func releaseNotice(level: MemoryEventLevel, outcome: BackgroundReleaseOutcome,
                                     cacheTurnedOff: Bool, isManual: Bool) -> String {
        let isFreed = outcome == .released
        if level == .warning, isFreed, cacheTurnedOff { return unloadedAfterWarning(isManual: isManual) }
        let first = isFreed ? unloaded : notFreedYet
        guard cacheTurnedOff else { return first }
        return first + AppLanguage.current.pick(es: " ", en: " ", ko: " ", zh: "") + cacheOff
    }

    // MARK: Expert cache

    public static var cacheOff: String {
        AppLanguage.current.pick(es: "La caché de expertos queda desactivada para este modelo.",
                                 en: "The expert cache is now off for this model.",
                                 ko: "이 모델의 전문가 캐시가 꺼졌습니다.", zh: "此模型的专家缓存已关闭。")
    }

    public static func cacheTurnedOff(_ record: ExpertCacheTurnedOff) -> String {
        guard record.reason == .appClosed else { return cacheOff }
        let title = AppLanguage.current.quoted(record.modelTitle)
        return AppLanguage.current.pick(
            es: "La última vez, la app se cerró con \(title) en memoria o cargándose y la caché de expertos activada. "
                + "No se sabe por qué. La caché queda desactivada para este modelo.",
            en: "Last time, the app closed with \(title) in memory or loading and the expert cache on. The reason is "
                + "not known. The cache is now off for this model.",
            ko: "지난번에 전문가 캐시를 켠 상태에서 \(title) 모델이 메모리에 있거나 로드되는 중에 앱이 종료되었습니다. 이유는 알 수 없습니다. "
                + "이 모델의 캐시가 꺼졌습니다.",
            zh: "上次App关闭时，\(title)正在内存中或正在加载，且专家缓存已开启。原因不明。此模型的缓存已关闭。")
    }

    /// "Volver a activar la caché (2 GiB)".
    public static func turnCacheOnAgain(bytes: Int) -> String {
        let size = ExpertCacheText.size(bytes)
        return AppLanguage.current.pick(es: "Volver a activar la caché (\(size))",
                                        en: "Turn the Cache Back On (\(size))",
                                        ko: "캐시 다시 켜기(\(size))", zh: "重新开启缓存（\(size)）")
    }

    public static var dismiss: String { AppLanguage.current.pick(es: "Cerrar", en: "Close", ko: "닫기", zh: "关闭") }

    // MARK: Web server

    public static func serverUnloaded(isManual: Bool) -> String {
        isManual
            ? AppLanguage.current.pick(
                es: "Prueba manual: el modelo se descargó. El servidor sigue abierto, sin modelo.",
                en: "Manual test: the model was unloaded. The server is still open, without a model.",
                ko: "수동 테스트: 모델이 해제되었습니다. 서버는 모델 없이 계속 열려 있습니다.",
                zh: "手动测试：模型已卸载。服务器仍然开启，但没有模型。")
            : AppLanguage.current.pick(
                es: "iOS avisó de que queda muy poca memoria y el modelo se descargó. El servidor sigue abierto, sin "
                    + "modelo.",
                en: "iOS warned that very little memory is left and the model was unloaded. The server is still open, "
                    + "without a model.",
                ko: "iOS에서 남은 메모리가 매우 부족하다고 알려 모델이 해제되었습니다. 서버는 모델 없이 계속 열려 있습니다.",
                zh: "iOS警告剩余内存极少，模型已卸载。服务器仍然开启，但没有模型。")
    }

    public static var loadModel: String {
        AppLanguage.current.pick(es: "Cargar el modelo", en: "Load the Model", ko: "모델 로드", zh: "加载模型")
    }

    public static func startInterrupted(isManual: Bool) -> String {
        isManual
            ? AppLanguage.current.pick(es: "Interrumpido: prueba manual.", en: "Interrupted: manual test.",
                                       ko: "중단됨: 수동 테스트.", zh: "已中断：手动测试。")
            : AppLanguage.current.pick(es: "Interrumpido: iOS avisó de que queda muy poca memoria.",
                                       en: "Interrupted: iOS warned that very little memory is left.",
                                       ko: "중단됨: iOS에서 남은 메모리가 매우 부족하다고 알렸습니다.",
                                       zh: "已中断：iOS警告剩余内存极少。")
    }

    // MARK: Switch and log

    public static var reactionSwitch: String {
        AppLanguage.current.pick(es: "Reaccionar a los avisos de memoria", en: "React to Memory Warnings",
                                 ko: "메모리 경고에 대응", zh: "响应内存警告")
    }

    public static var reactionFooter: String {
        AppLanguage.current.pick(
            es: "Desactivado, los avisos solo se anotan: la app no detiene la respuesta ni descarga el modelo.",
            en: "When off, warnings are only logged: the app does not stop the reply or unload the model.",
            ko: "끄면 경고를 기록만 합니다. 앱이 답변을 중단하거나 모델을 해제하지 않습니다.",
            zh: "关闭后仅记录警告：App不会停止回答，也不会卸载模型。")
    }

    public static var logTitle: String {
        AppLanguage.current.pick(es: "Avisos de memoria", en: "Memory Warnings", ko: "메모리 경고", zh: "内存警告")
    }

    public static var logEmpty: String {
        AppLanguage.current.pick(es: "Aún no hay ningún aviso.", en: "No warnings yet.",
                                 ko: "아직 경고가 없습니다.", zh: "还没有警告。")
    }

    /// "Crítico · respuesta detenida y modelo descargado · 1,2 s".
    public static func headline(_ entry: MemoryEventEntry, launchID: UUID) -> String {
        let language = AppLanguage.current
        let level = switch entry.level {
        case .warning: language.pick(es: "Aviso", en: "Warning", ko: "경고", zh: "警告")
        case .critical: language.pick(es: "Crítico", en: "Critical", ko: "위험", zh: "严重")
        }
        let manual = language.pick(es: "prueba manual", en: "manual test", ko: "수동 테스트", zh: "手动测试")
        let duration = entry.milliseconds.map(BackgroundReleaseText.duration)
        return [entry.origin == .manual ? language.bracketed(level, manual) : level,
                result(entry, launchID: launchID), duration].compactMap { $0 }.joined(separator: " · ")
    }

    private static func result(_ entry: MemoryEventEntry, launchID: UUID) -> String {
        let language = AppLanguage.current
        guard entry.reaction != .none else {
            return language.pick(es: "solo anotado", en: "only logged", ko: "기록만 함", zh: "仅记录")
        }
        return switch entry.outcome {
        case nil where entry.launchID == launchID:
            language.pick(es: "descarga pendiente", en: "unload pending", ko: "해제 대기 중", zh: "等待卸载")
        case nil:
            language.pick(es: "la app terminó antes de descargar", en: "the app ended before the unload",
                          ko: "해제되기 전에 앱이 종료됨", zh: "卸载之前App已终止")
        case .timedOut: language.pick(es: "memoria sin liberar del todo", en: "memory not fully freed",
                                      ko: "메모리가 완전히 해제되지 않음", zh: "内存未完全释放")
        case .cancelled: language.pick(es: "sin descarga", en: "no unload", ko: "해제 안 함", zh: "未卸载")
        case .released where entry.reaction == .releaseAfterReplies:
            language.pick(es: "descargado tras la respuesta", en: "unloaded after the reply",
                          ko: "답변 후 해제됨", zh: "回答后已卸载")
        case .released where entry.activity == .idle || entry.activity == .load:
            language.pick(es: "modelo descargado", en: "model unloaded", ko: "모델 해제됨", zh: "模型已卸载")
        case .released:
            language.pick(es: "respuesta detenida y modelo descargado", en: "reply stopped and model unloaded",
                          ko: "답변 중단 및 모델 해제됨", zh: "已停止回答并卸载模型")
        }
    }

    /// "23 dic 2026, 10:15:03 · Durante una respuesta · Qwen4 · caché 2 GiB · 3 señales".
    public static func detail(_ entry: MemoryEventEntry) -> String {
        let language = AppLanguage.current
        let activity = switch entry.activity {
        case .idle: language.pick(es: "sin respuesta ni carga en marcha", en: "no reply or load running",
                                  ko: "진행 중인 답변이나 로드 없음", zh: "没有正在进行的回答或加载")
        case .reply: language.pick(es: "durante una respuesta", en: "during a reply", ko: "답변 중", zh: "回答期间")
        case .load: language.pick(es: "durante la carga del modelo", en: "during a model load",
                                  ko: "모델 로드 중", zh: "模型加载期间")
        case .battery: language.pick(es: "durante las pruebas del modelo", en: "during the model's tests",
                                     ko: "모델 테스트 중", zh: "模型测试期间")
        case .server: language.pick(es: "durante una petición del servidor web", en: "during a web server request",
                                    ko: "웹 서버 요청 처리 중", zh: "处理网页服务器请求期间")
        }
        let cache = entry.expertCacheBytes.map(ExpertCacheText.size).map { size in
            language.pick(es: "caché de expertos \(size)", en: "expert cache \(size)", ko: "전문가 캐시 \(size)",
                          zh: "专家缓存\(size)")
        }
        let count = entry.signalCount
        let signals = count < 2 ? nil : language.pick(es: "\(count) señales", en: "\(count) signals",
                                                      ko: "신호 \(count)회", zh: "\(count)次信号")
        return [BackgroundReleaseText.time(entry.startedAt), activity, entry.modelTitle, cache, signals]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// "Aviso + 5,0 s: app 0,4 GB · disponible 2,1 GB · fija (todo el iPhone) 4,0 GB · libre (todo el iPhone) sin
    /// datos".
    public static func figures(_ sample: MemorySample) -> String {
        let language = AppLanguage.current
        let stage = switch sample.countedFrom {
        case .signal: language.pick(es: "Aviso", en: "Warning", ko: "경고", zh: "警告")
        case .release: language.pick(es: "Descarga", en: "Unload", ko: "해제", zh: "卸载")
        }
        let moment = stage + " + " + BackgroundReleaseText.duration(sample.milliseconds)
        let whole = language.pick(es: "todo el iPhone", en: "whole iPhone", ko: "iPhone 전체", zh: "整台iPhone")
        let wired = language.pick(es: "fija", en: "wired", ko: "고정", zh: "固定")
        let free = language.pick(es: "libre", en: "free", ko: "여유", zh: "空闲")
        let parts = [
            (language.pick(es: "app", en: "app", ko: "앱", zh: "App"), sample.footprintBytes),
            (language.pick(es: "disponible", en: "available", ko: "사용 가능", zh: "可用"), sample.availableBytes),
            (language.bracketed(wired, whole), sample.wiredBytes),
            (language.bracketed(free, whole), sample.freeBytes),
        ].map { name, bytes in name + " " + (bytes.map(InferenceEnvironmentText.gigabytes) ?? noData) }
        return moment + language.pick(es: ": ", en: ": ", ko: ": ", zh: "：") + parts.joined(separator: " · ")
    }

    public static var figuresTitle: String {
        AppLanguage.current.pick(es: "Memoria medida", en: "Measured Memory", ko: "측정된 메모리", zh: "测得的内存")
    }

    private static var noData: String {
        AppLanguage.current.pick(es: "sin datos", en: "no data", ko: "데이터 없음", zh: "无数据")
    }
}
