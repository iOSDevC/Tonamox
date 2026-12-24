import Foundation

/// Copy for the measurements screen, its export and the battery figures it adds.
public enum MeasurementText {
    public static var title: String {
        AppLanguage.current.pick(es: "Mediciones", en: "Measurements", ko: "측정", zh: "测量")
    }

    /// Announced by VoiceOver.
    public static var revealed: String {
        AppLanguage.current.pick(es: "Se ha mostrado «Mediciones»", en: "“Measurements” is now shown",
                                 ko: "‘측정’이 표시됨", zh: "已显示“测量”")
    }

    public static var intro: String {
        AppLanguage.current.pick(
            es: "Pruebas para decidir ajustes. Los resultados se quedan en el iPhone hasta que los compartas.",
            en: "Tests used to choose settings. Results stay on the iPhone until you share them.",
            ko: "설정을 결정하기 위한 테스트입니다. 결과는 공유하기 전까지 iPhone에만 저장됩니다.",
            zh: "用于决定设置的测试。在你共享之前，结果只保存在iPhone上。")
    }

    // MARK: Blockers

    public static func blocker(_ blocker: MeasurementBlocker) -> String {
        let language = AppLanguage.current
        return switch blocker {
        case .chatBusy: language.pick(es: "Espera a que termine la respuesta.", en: "Wait for the reply to finish.",
                                      ko: "답변이 끝날 때까지 기다리십시오.", zh: "请等待回答完成。")
        case .batteryRunning: language.pick(es: "Espera a que terminen las pruebas del modelo.",
                                            en: "Wait for the model's tests to finish.",
                                            ko: "모델 테스트가 끝날 때까지 기다리십시오.", zh: "请等待模型测试完成。")
        case .downloading: language.pick(es: "Hay una descarga en curso.", en: "A download is in progress.",
                                         ko: "다운로드가 진행 중입니다.", zh: "有下载正在进行。")
        case .webServer: language.pick(es: "Detén el servidor web.", en: "Stop the web server.",
                                       ko: "웹 서버를 중지하십시오.", zh: "请停止网页服务器。")
        case .notActive: language.pick(es: "La app no está en primer plano.", en: "The app is not in the foreground.",
                                       ko: "앱이 포그라운드에 있지 않습니다.", zh: "App不在前台。")
        case .noLocalFile: language.pick(es: "Elige un modelo GGUF guardado en el iPhone.",
                                         en: "Choose a GGUF model stored on the iPhone.",
                                         ko: "iPhone에 저장된 GGUF 모델을 선택하십시오.", zh: "请选择保存在iPhone上的GGUF模型。")
        case .noExpertCache: language.pick(es: "Este modelo no admite la caché de expertos.",
                                           en: "This model does not support the expert cache.",
                                           ko: "이 모델은 전문가 캐시를 지원하지 않습니다.", zh: "此模型不支持专家缓存。")
        case .lowPower: language.pick(es: "Desactiva el modo de bajo consumo.", en: "Turn off Low Power Mode.",
                                      ko: "저전력 모드를 끄십시오.", zh: "请关闭低电量模式。")
        case .charging: language.pick(es: "Desconecta el cargador.", en: "Unplug the charger.",
                                      ko: "충전기를 분리하십시오.", zh: "请拔掉充电器。")
        case .tooHot: language.pick(es: "Espera a que el iPhone se enfríe.", en: "Wait for the iPhone to cool down.",
                                    ko: "iPhone이 식을 때까지 기다리십시오.", zh: "请等待iPhone降温。")
        }
    }

    /// Why the web server refuses to start.
    public static var running: String {
        AppLanguage.current.pick(es: "Hay una medición en curso.", en: "A measurement is running.",
                                 ko: "측정이 진행 중입니다.", zh: "测量正在进行。")
    }

    public static var notSaved: String {
        AppLanguage.current.pick(es: "No se pudo guardar el resultado.", en: "The result could not be saved.",
                                 ko: "결과를 저장할 수 없습니다.", zh: "无法保存结果。")
    }

    // MARK: Battery figures

    public static var batteryFigures: String {
        AppLanguage.current.pick(es: "Anotar recursos en las pruebas", en: "Record Resources in Tests",
                                 ko: "테스트에 리소스 기록", zh: "在测试中记录资源")
    }

    public static var batteryFiguresFooter: String {
        AppLanguage.current.pick(
            es: "Añade a cada prueba del modelo y a su exportación el tiempo de CPU, la memoria y lo leído del "
                + "archivo.",
            en: "Adds CPU time, memory and the data read from the file to each of the model's tests and to its export.",
            ko: "각 모델 테스트와 내보내기에 CPU 시간, 메모리, 파일에서 읽은 양을 추가합니다.",
            zh: "在每项模型测试及其导出内容中加入CPU时间、内存和从文件读取的数据量。")
    }

    // MARK: Storage

    public static var storage: String {
        AppLanguage.current.pick(es: "Almacenamiento", en: "Storage", ko: "저장 공간", zh: "存储")
    }

    public static var measure: String {
        AppLanguage.current.pick(es: "Medir", en: "Measure", ko: "측정", zh: "测量")
    }

    public static var storageFooter: String {
        AppLanguage.current.pick(es: "Lee hasta 4,7 GiB del archivo, sin cambiarlo.",
                                 en: "Reads up to 4.7 GiB of the file without changing it.",
                                 ko: "파일을 변경하지 않고 최대 4.7GiB를 읽습니다.", zh: "最多读取文件的4.7 GiB，不会更改文件。")
    }

    /// "Fallos de página · 4 hilos".
    public static func kind(_ kind: StorageTestPlan.ReadKind) -> String {
        let language = AppLanguage.current
        let method = switch kind {
        case .fault1, .fault4: language.pick(es: "Fallos de página", en: "Page faults", ko: "페이지 폴트", zh: "缺页读取")
        case .readAhead4: language.pick(es: "Lectura adelantada", en: "Read-ahead", ko: "미리 읽기", zh: "预读")
        case .uncached4, .uncached8: language.pick(es: "Sin caché", en: "Uncached", ko: "캐시 없음", zh: "无缓存")
        }
        let count = kind.threads
        let threads = count == 1
            ? language.pick(es: "1 hilo", en: "1 thread", ko: "스레드 1개", zh: "1个线程")
            : language.pick(es: "\(count) hilos", en: "\(count) threads", ko: "스레드 \(count)개", zh: "\(count)个线程")
        return method + " · " + threads
    }

    public static var fileTooSmall: String {
        AppLanguage.current.pick(es: "El archivo es demasiado pequeño para esta prueba.",
                                 en: "The file is too small for this test.",
                                 ko: "이 테스트를 하기에는 파일이 너무 작습니다.", zh: "文件太小，无法进行此测试。")
    }

    public static var stillInMemory: String {
        AppLanguage.current.pick(
            es: "El archivo seguía en memoria. Reinicia el iPhone y mide antes de cargar un modelo.",
            en: "The file was still in memory. Restart the iPhone and measure before loading a model.",
            ko: "파일이 아직 메모리에 있습니다. iPhone을 재시동하고 모델을 로드하기 전에 측정하십시오.",
            zh: "文件仍在内存中。请重新启动iPhone，并在加载模型前测量。")
    }

    public static var readFailed: String {
        AppLanguage.current.pick(es: "No se pudo leer el archivo.", en: "The file could not be read.",
                                 ko: "파일을 읽을 수 없습니다.", zh: "无法读取文件。")
    }

    public static var residencyUnknown: String {
        AppLanguage.current.pick(
            es: "iOS no dijo cuánto del archivo estaba en memoria: estas velocidades pueden no ser del "
                + "almacenamiento.",
            en: "iOS did not say how much of the file was in memory: these speeds may not be the storage's.",
            ko: "iOS에서 파일이 메모리에 얼마나 있었는지 알려 주지 않았습니다. 이 속도는 저장 공간의 속도가 아닐 수 있습니다.",
            zh: "iOS未说明文件有多少在内存中：这些速度可能不是存储的速度。")
    }

    public static func problem(_ problem: StorageTestResult.Problem) -> String {
        switch problem {
        case .readFailed: readFailed
        case .stillInMemory: stillInMemory
        case .unchecked: residencyUnknown
        }
    }

    public static var notChecked: String {
        AppLanguage.current.pick(es: "sin comprobar", en: "not checked", ko: "확인 안 됨", zh: "未检查")
    }

    public static func quality(_ quality: StoragePassResult.Quality) -> String {
        let language = AppLanguage.current
        return switch quality {
        case .cold: language.pick(es: "desde el almacenamiento", en: "from storage", ko: "저장 공간에서 읽음", zh: "来自存储")
        case .inMemory: language.pick(es: "en memoria", en: "in memory", ko: "메모리에 있음", zh: "在内存中")
        case .unchecked: notChecked
        case .failed: language.pick(es: "lectura fallida", en: "read failed", ko: "읽기 실패", zh: "读取失败")
        }
    }

    /// "iOS cuenta las páginas leídas: sí".
    public static func counter(_ counts: Bool?) -> String {
        let language = AppLanguage.current
        let name = language.pick(es: "iOS cuenta las páginas leídas", en: "iOS counts pages read",
                                 ko: "iOS의 읽은 페이지 집계", zh: "iOS统计读取的页面")
        let answer = switch counts {
        case true?: language.pick(es: "sí", en: "yes", ko: "예", zh: "是")
        case false?: language.pick(es: "no, usa el tiempo de CPU", en: "no, use CPU time",
                                   ko: "아니요, CPU 시간 사용", zh: "否，请看CPU时间")
        case nil: notChecked
        }
        return language.labelled(name, answer)
    }

    /// "Lectura adelantada frente a fallos de página: 2,1 veces"; the plan's minimum is not repeated here.
    public static func readAheadGain(_ gain: Double) -> String {
        let language = AppLanguage.current
        let name = language.pick(es: "Lectura adelantada frente a fallos de página",
                                 en: "Read-ahead against page faults",
                                 ko: "페이지 폴트 대비 미리 읽기", zh: "预读与缺页读取之比")
        return language.labelled(name, times(gain))
    }

    public static func speed(_ gigabytesPerSecond: Double?) -> String {
        gigabytesPerSecond.map { decimal($0) + " GB/s" } ?? "—"
    }

    /// "2,10 GB/s", or "2,10 GB/s · sin comprobar" when only unchecked passes give one.
    public static func speed(_ kind: StorageTestPlan.ReadKind, in result: StorageTestResult) -> String {
        if let checked = result.medianGBs(kind) { return speed(checked) }
        guard let unchecked = result.uncheckedMedianGBs(kind) else { return speed(nil) }
        return speed(unchecked) + " · " + notChecked
    }

    public static var dropNow: String {
        AppLanguage.current.pick(es: "Vaciar ahora", en: "Drop Now", ko: "지금 비우기", zh: "立即清除")
    }

    /// Nil when the comparison restarts the phone instead and iOS gave no figure: nothing was to be dropped.
    public static func dropResult(_ arm: ComparisonArm, preparation: DropMethod) -> String? {
        guard preparation == .pageDrop || arm.residentBeforeDrop != nil || arm.residentAfterDrop != nil else {
            return nil
        }
        return dropResult(before: arm.residentBeforeDrop, after: arm.residentAfterDrop)
    }

    /// "En memoria: antes 1,3 GB, después 0,0 GB".
    public static func dropResult(before: Int?, after: Int?) -> String {
        let (first, last) = (size(before), size(after))
        return AppLanguage.current.pick(es: "En memoria: antes \(first), después \(last)",
                                        en: "In memory: before \(first), after \(last)",
                                        ko: "메모리: 이전 \(first), 이후 \(last)", zh: "内存中：之前\(first)，之后\(last)")
    }

    // MARK: Comparison

    public static var comparison: String {
        AppLanguage.current.pick(es: "Comparar la caché de expertos", en: "Compare the Expert Cache",
                                 ko: "전문가 캐시 비교", zh: "比较专家缓存")
    }

    public static var comparisonFooter: String {
        AppLanguage.current.pick(
            es: "Cuatro cargas: sin caché, con, con, sin. Diez minutos de descanso antes de cada una. No salgas de la "
                + "app.",
            en: "Four loads: cache off, on, on, off. Ten minutes of rest before each one. Do not leave the app.",
            ko: "캐시 끔, 켬, 켬, 끔 순서로 네 번 로드합니다. 매번 먼저 10분간 쉽니다. 앱에서 나가지 마십시오.",
            zh: "加载四次：关、开、开、关。每次之前休息十分钟。请不要离开App。")
    }

    public static var start: String { CapabilityText.start }
    public static var stop: String {
        AppLanguage.current.pick(es: "Detener", en: "Stop", ko: "중지", zh: "停止")
    }
    /// After the app closed between two loads.
    public static var goOn: String {
        AppLanguage.current.pick(es: "Continuar", en: "Continue", ko: "계속", zh: "继续")
    }

    public static var replaceQuestion: String {
        AppLanguage.current.pick(es: "El resultado anterior se sustituirá.",
                                 en: "The previous result will be replaced.",
                                 ko: "이전 결과가 대체됩니다.", zh: "之前的结果将被替换。")
    }

    public static var cacheSize: String {
        AppLanguage.current.pick(es: "Tamaño de la caché", en: "Cache Size", ko: "캐시 크기", zh: "缓存大小")
    }

    public static var noSizeFits: String {
        AppLanguage.current.pick(es: "Ningún tamaño de caché cabe en la memoria.", en: "No cache size fits in memory.",
                                 ko: "메모리에 맞는 캐시 크기가 없습니다.", zh: "没有适合内存的缓存大小。")
    }

    public static var preparation: String {
        AppLanguage.current.pick(es: "Preparación", en: "Preparation", ko: "준비", zh: "准备")
    }

    public static func preparation(_ method: DropMethod) -> String {
        let language = AppLanguage.current
        return switch method {
        case .pageDrop: language.pick(es: "Vaciar páginas", en: "Drop Pages", ko: "페이지 비우기", zh: "清除页面")
        case .restart: language.pick(es: "Reiniciar el iPhone", en: "Restart the iPhone", ko: "iPhone 재시동",
                                     zh: "重新启动iPhone")
        }
    }

    public static var restartNow: String {
        AppLanguage.current.pick(es: "Reinicia el iPhone y vuelve aquí.", en: "Restart the iPhone and come back here.",
                                 ko: "iPhone을 재시동한 후 여기로 돌아오십시오.", zh: "重新启动iPhone，然后返回此处。")
    }

    public static var restarted: String {
        AppLanguage.current.pick(es: "Ya lo he reiniciado", en: "I Restarted It", ko: "재시동함", zh: "已重新启动")
    }

    public static func loadRule(seconds: Double) -> String {
        let time = CapabilityText.secondsText(seconds) ?? "—"
        return AppLanguage.current.pick(
            es: "Carga: \(time). Si no está a menos del 20 % de la carga tras reiniciar, usa reinicios.",
            en: "Load: \(time). If it is not within 20% of the load after a restart, use restarts.",
            ko: "로드: \(time). 재시동 후 로드 시간과 20% 이내로 차이 나지 않으면 재시동을 사용하십시오.",
            zh: "加载：\(time)。如果与重新启动后的加载时间相差超过20%，请使用重新启动。")
    }

    // MARK: Progress

    public enum Step: Equatable, Sendable {
        case unloading, resting(minutes: Int), cooling, droppingPages, loading, replying(Int)
    }

    /// "Carga 2 de 4 · descanso, quedan 6 min".
    public static func progress(position: Int, step: Step) -> String {
        let language = AppLanguage.current
        let (number, total) = (position + 1, ComparisonSession.order.count)
        let load = language.pick(es: "Carga \(number) de \(total)", en: "Load \(number) of \(total)",
                                 ko: "로드 \(number)/\(total)", zh: "第\(number)次加载（共\(total)次）")
        return load + " · " + self.step(step)
    }

    public static func step(_ step: Step) -> String {
        let language = AppLanguage.current
        let messages = FixedPrompt.allCases.count
        return switch step {
        case .unloading: language.pick(es: "descargando el modelo de la memoria", en: "unloading the model",
                                       ko: "모델 메모리 해제 중", zh: "正在从内存中卸载模型")
        case .resting(let minutes): language.pick(
            es: "descanso, quedan \(minutes) min", en: "resting, \(minutes) min left",
            ko: "휴식 중, \(minutes)분 남음", zh: "休息中，剩余\(minutes)分钟")
        case .cooling: language.pick(es: "esperando a que se enfríe", en: "waiting for it to cool down",
                                     ko: "식을 때까지 대기 중", zh: "正在等待降温")
        case .droppingPages: language.pick(es: "vaciando páginas", en: "dropping pages", ko: "페이지 비우는 중",
                                           zh: "正在清除页面")
        case .loading: language.pick(es: "cargando el modelo", en: "loading the model", ko: "모델 로드 중",
                                     zh: "正在加载模型")
        case .replying(let number): language.pick(
            es: "mensaje \(number) de \(messages)", en: "message \(number) of \(messages)",
            ko: "메시지 \(number)/\(messages)", zh: "第\(number)条消息（共\(messages)条）")
        }
    }

    // MARK: Verdict

    public static func verdict(_ verdict: ComparisonVerdict, session: ComparisonSession) -> String {
        let language = AppLanguage.current
        return switch verdict {
        case .keep: language.pick(
            es: "Supera el mínimo (1,25 veces) y el ruido, con el mismo texto.",
            en: "Above the minimum (1.25 times) and the noise, with the same text.",
            ko: "최소 기준(1.25배)과 노이즈를 넘었고 텍스트가 같습니다.", zh: "超过最低要求（1.25倍）和噪声，且文本相同。")
        case .noResult: language.pick(
            es: "No llega al mínimo, no supera el ruido o una de las dos cargas con caché no fue más rápida: no es un "
                + "resultado.",
            en: "Below the minimum, inside the noise, or one of the two loads with the cache was not faster: not a "
                + "result.",
            ko: "최소 기준에 못 미치거나, 노이즈 범위 안이거나, 캐시를 켠 두 번의 로드 중 하나가 더 빠르지 않았으므로 결과로 볼 수 없습니다.",
            zh: "未达到最低要求、在噪声范围内，或两次开启缓存的加载中有一次并未更快：不算结果。")
        case .unclear: unclear(ComparisonFigures(session)?.noise ?? 0)
        case .firstWordLater: language.pick(
            es: "Más rápida, pero la primera palabra del mensaje largo tarda más.",
            en: "Faster, but the first word of the long message takes longer.",
            ko: "더 빠르지만 긴 메시지의 첫 단어가 더 늦게 나옵니다.", zh: "速度更快，但长消息的首个词出现得更晚。")
        case .textDiffers: language.pick(
            es: "Más rápida, pero el texto cambia. Decide tú si lo aceptas.",
            en: "Faster, but the text changes. You decide whether to accept it.",
            ko: "더 빠르지만 텍스트가 달라집니다. 허용할지 직접 결정하십시오.", zh: "速度更快，但文本有变化。由你决定是否接受。")
        case .incomplete: ending(session.ending ?? .stopped, lastVoid: session.arms.last?.void)
        }
    }

    private static func unclear(_ noise: Double) -> String {
        let language = AppLanguage.current
        let share = language.percent(Int((noise * 100).rounded()))
        return language.pick(es: "No concluyente: las dos cargas sin caché difieren un \(share).",
                             en: "Unclear: the two loads without the cache differ by \(share).",
                             ko: "판단 불가: 캐시 없는 두 번의 결과가 \(share) 다릅니다.",
                             zh: "无法判断：两次关闭缓存的结果相差\(share)。")
    }

    private static func ending(_ ending: ComparisonEnding, lastVoid: ArmVoid?) -> String {
        let reason: ArmVoid = switch ending {
        case .closedWithOption: .appClosed
        case .memory: .memoryReaction
        case .tooHot: .hot
        case .tooSlow: .tooSlow
        case .tooShort: .replyTooShort
        case .repeatedVoid, .finished: lastVoid ?? .replyFailed
        case .stopped: .stopped
        }
        let language = AppLanguage.current
        guard reason != .appClosed || ending != .closedWithOption else {
            return language.pick(
                es: "La app se cerró con la caché activada. No se sabe por qué. La comparación termina aquí.",
                en: "The app closed with the cache on. The reason is not known. The comparison ends here.",
                ko: "캐시를 켠 상태에서 앱이 종료되었습니다. 이유는 알 수 없습니다. 비교를 여기서 끝냅니다.",
                zh: "App在缓存开启时关闭。原因不明。比较到此结束。")
        }
        let unfinished = language.pick(es: "Sin terminar", en: "Not finished", ko: "완료되지 않음", zh: "未完成")
        return language.withPeriod(language.labelled(unfinished, void(reason)))
    }

    public static func void(_ why: ArmVoid) -> String {
        let language = AppLanguage.current
        return switch why {
        case .noProof: language.pick(es: "no hay prueba de que la opción se usara",
                                     en: "no proof that the option was used",
                                     ko: "옵션이 사용되었다는 증거 없음", zh: "没有选项已生效的证据")
        case .wrongOption: language.pick(es: "la opción era otra", en: "another option was set",
                                         ko: "다른 옵션이 설정됨", zh: "选项不符")
        case .otherWindow: language.pick(es: "el contexto era otro", en: "the context size was different",
                                         ko: "컨텍스트 크기가 다름", zh: "上下文大小不同")
        case .alreadyLoaded: language.pick(es: "el modelo ya estaba cargado", en: "the model was already loaded",
                                           ko: "모델이 이미 로드됨", zh: "模型已加载")
        case .pagesStayed: language.pick(es: "no se vaciaron las páginas", en: "the pages were not dropped",
                                         ko: "페이지가 비워지지 않음", zh: "页面未清除")
        case .leftApp: language.pick(es: "saliste de la app", en: "you left the app", ko: "앱에서 나감", zh: "离开了App")
        case .hot: language.pick(es: "calor", en: "heat", ko: "발열", zh: "发热")
        case .lowPower: language.pick(es: "bajo consumo", en: "Low Power Mode", ko: "저전력 모드", zh: "低电量模式")
        case .charging: language.pick(es: "cargador", en: "charger", ko: "충전기", zh: "充电器")
        case .memoryReaction: language.pick(es: "aviso de memoria", en: "memory warning", ko: "메모리 경고", zh: "内存警告")
        case .appClosed: language.pick(es: "la app se cerró", en: "the app closed", ko: "앱이 종료됨", zh: "App已关闭")
        case .replyFailed: language.pick(es: "la respuesta falló", en: "the reply failed", ko: "답변 실패", zh: "回答失败")
        case .replyTooShort: language.pick(es: "respuesta demasiado corta", en: "reply too short",
                                           ko: "답변이 너무 짧음", zh: "回答太短")
        case .tooSlow: language.pick(es: "tardó demasiado", en: "it took too long", ko: "시간이 너무 오래 걸림",
                                     zh: "耗时过长")
        case .stopped: language.pick(es: "la detuviste", en: "you stopped it", ko: "직접 중지함", zh: "你已停止")
        }
    }

    public static func text(_ outcome: TextOutcome) -> String {
        let language = AppLanguage.current
        return switch outcome {
        case .same: language.pick(es: "Mismo texto", en: "Same text", ko: "같은 텍스트", zh: "文本相同")
        case .withOption: language.pick(es: "El texto cambia con la caché", en: "The text changes with the cache",
                                        ko: "캐시를 켜면 텍스트가 달라짐", zh: "使用缓存时文本有变化")
        case .engineVaries: language.pick(es: "También cambia sin la caché", en: "It also changes without the cache",
                                          ko: "캐시 없이도 달라짐", zh: "不使用缓存时也有变化")
        }
    }

    public static func difference(_ difference: TextDifference?) -> String {
        guard let number = difference?.character else { return text(.same) }
        return AppLanguage.current.pick(es: "Primera diferencia: carácter \(number)",
                                        en: "First difference: character \(number)",
                                        ko: "첫 차이: \(number)번째 문자", zh: "首处差异：第\(number)个字符")
    }

    /// "Corto · Carga 2 · con caché · Primera diferencia: carácter 4, «uno» / «dos»": the first load's text, then this
    /// one's.
    public static func difference(_ reply: ReplyDifference) -> String {
        let language = AppLanguage.current
        let texts = [reply.found.first, reply.found.other].map { text in
            language.quoted(ExportText.revealingInvisibles(text).replacingOccurrences(of: "\n", with: "↵"))
        }
        return [prompt(reply.prompt), arm(number: reply.load, isOn: reply.isOn),
                difference(reply.found) + language.clauseComma + texts.joined(separator: " / ")]
            .joined(separator: " · ")
    }

    /// "1,31 veces la velocidad sin caché · ruido 3 %".
    public static func gain(_ figures: ComparisonFigures) -> String {
        let language = AppLanguage.current
        let (ratio, share) = (times(figures.gain), language.percent(Int((figures.noise * 100).rounded())))
        return language.pick(es: "\(ratio) la velocidad sin caché · ruido \(share)",
                             en: "\(ratio) the speed without the cache · noise \(share)",
                             ko: "캐시 없는 속도의 \(ratio) · 노이즈 \(share)", zh: "为无缓存速度的\(ratio) · 噪声\(share)")
    }

    /// "Carga 2 · con caché".
    public static func arm(_ arm: ComparisonArm) -> String {
        self.arm(number: arm.position + 1, isOn: arm.isOn)
    }

    private static func arm(number: Int, isOn: Bool) -> String {
        let language = AppLanguage.current
        return isOn
            ? language.pick(es: "Carga \(number) · con caché", en: "Load \(number) · cache on",
                            ko: "로드 \(number) · 캐시 켬", zh: "第\(number)次加载 · 缓存开")
            : language.pick(es: "Carga \(number) · sin caché", en: "Load \(number) · cache off",
                            ko: "로드 \(number) · 캐시 끔", zh: "第\(number)次加载 · 缓存关")
    }

    public static func notCounted(_ why: ArmVoid) -> String {
        let language = AppLanguage.current
        let name = language.pick(es: "No cuenta", en: "Does not count", ko: "집계 제외", zh: "不计入")
        return language.labelled(name, void(why))
    }

    public static func prompt(_ prompt: FixedPrompt) -> String {
        let language = AppLanguage.current
        return switch prompt {
        case .short: language.pick(es: "Corto", en: "Short", ko: "짧음", zh: "短")
        case .medium: language.pick(es: "Medio", en: "Medium", ko: "중간", zh: "中")
        case .mediumAgain: language.pick(es: "Medio, otra vez", en: "Medium, again", ko: "중간, 반복", zh: "中，重复")
        case .long: language.pick(es: "Largo", en: "Long", ko: "긴 메시지", zh: "长")
        }
    }

    // MARK: Memory

    public static var testWarning: String {
        AppLanguage.current.pick(es: "Probar el aviso crítico", en: "Test the Critical Warning",
                                 ko: "위험 경고 테스트", zh: "测试严重警告")
    }

    public static func warningConfirmation(reacts: Bool) -> String {
        reacts
            ? AppLanguage.current.pick(es: "El modelo se descargará de la memoria.",
                                       en: "The model will be unloaded from memory.",
                                       ko: "모델이 메모리에서 해제됩니다.", zh: "模型将从内存中卸载。")
            : AppLanguage.current.pick(es: "Reaccionar está desactivado: solo se anotará.",
                                       en: "Reacting is off: it will only be logged.",
                                       ko: "대응이 꺼져 있어 기록만 합니다.", zh: "响应已关闭：仅作记录。")
    }

    public static var loadModelFirst: String {
        AppLanguage.current.pick(es: "Carga antes el modelo: envía un mensaje en el chat.",
                                 en: "Load the model first: send a message in the chat.",
                                 ko: "먼저 채팅에서 메시지를 보내 모델을 로드하십시오.", zh: "请先在聊天中发送消息以加载模型。")
    }

    public static var withCache: String {
        AppLanguage.current.pick(es: "Con la caché", en: "With the cache", ko: "캐시 켬", zh: "使用缓存")
    }

    /// "Memoria fija tras 4 min: bajó 0,5 GB, supera 0,3 GiB"; "sin comprobar" without both figures.
    public static func wiredDrop(_ entry: MemoryEventEntry) -> String {
        let language = AppLanguage.current
        let name = language.pick(es: "Memoria fija tras 4 min", en: "Wired memory after 4 min", ko: "4분 후 고정 메모리",
                                 zh: "4分钟后的固定内存")
        guard let bytes = entry.wiredDropBytes(after: MemoryDropRule.delay),
              let isReached = MemoryDropRule.isReached(entry) else { return language.labelled(name, notChecked) }
        let amount = size(abs(bytes))
        let change = bytes < 0
            ? language.pick(es: "subió \(amount)", en: "rose \(amount)", ko: "\(amount) 증가", zh: "增加\(amount)")
            : language.pick(es: "bajó \(amount)", en: "fell \(amount)", ko: "\(amount) 감소", zh: "减少\(amount)")
        let limit = isReached
            ? language.pick(es: "llega a 0,3 GiB", en: "reaches 0.3 GiB", ko: "0.3GiB 이상", zh: "达到0.3 GiB")
            : language.pick(es: "no llega a 0,3 GiB", en: "does not reach 0.3 GiB", ko: "0.3GiB 미만", zh: "未达到0.3 GiB")
        return language.labelled(name, change + language.clauseComma + limit)
    }

    public static var notMeasuredWithCache: String {
        AppLanguage.current.pick(es: "Aviso crítico con la caché: sin medir",
                                 en: "Critical warning with the cache: not measured",
                                 ko: "캐시 켬 상태의 위험 경고: 측정 안 됨", zh: "使用缓存时的严重警告：未测量")
    }

    // MARK: Trace

    public static var trace: String {
        AppLanguage.current.pick(es: "Registro de expertos", en: "Expert Trace", ko: "전문가 기록", zh: "专家记录")
    }

    public static var record: String {
        AppLanguage.current.pick(es: "Grabar", en: "Record", ko: "기록", zh: "录制")
    }

    public static var delete: String {
        AppLanguage.current.pick(es: "Borrar", en: "Delete", ko: "삭제", zh: "删除")
    }

    public static var traceFooter: String {
        AppLanguage.current.pick(
            es: "Anota qué expertos usa cada respuesta a los mensajes fijos. Necesita la caché y no mide velocidad. "
                + "Máximo 64 MiB.",
            en: "Notes which experts each reply to the fixed messages uses. Needs the cache and does not measure "
                + "speed. 64 MiB at most.",
            ko: "고정 메시지에 대한 답변마다 사용된 전문가를 기록합니다. 캐시가 필요하며 속도는 측정하지 않습니다. 최대 64MiB.",
            zh: "记录对固定消息的每次回答使用了哪些专家。需要缓存，不测量速度。最多64 MiB。")
    }

    public static func traceFacts(_ facts: ExpertTraceFacts) -> String {
        let language = AppLanguage.current
        let amount = "\((facts.bytes + 1023) / 1024) KiB"
        return switch facts.state {
        case .complete: amount
        case .overLimit: amount + " · " + language.pick(es: "detenido al llegar al máximo", en: "stopped at the limit",
                                                        ko: "최대 크기에서 중지됨", zh: "已达上限并停止")
        case .restarted: amount + " · " + language.pick(es: "incompleto: el motor lo empezó de nuevo",
                                                        en: "incomplete: the engine started it again",
                                                        ko: "불완전: 실행 엔진이 다시 시작함", zh: "不完整：引擎重新开始了记录")
        case .notATrace: language.pick(es: "El motor no escribió el registro.", en: "The engine wrote no trace.",
                                       ko: "실행 엔진이 기록을 남기지 않았습니다.", zh: "引擎未写入记录。")
        }
    }

    // MARK: End rows

    public static var share: String {
        AppLanguage.current.pick(es: "Compartir", en: "Share", ko: "공유", zh: "共享")
    }

    public static var deleteResults: String {
        AppLanguage.current.pick(es: "Borrar los resultados", en: "Delete the Results", ko: "결과 삭제", zh: "删除结果")
    }

    public static var hide: String {
        AppLanguage.current.pick(es: "Ocultar esta pantalla", en: "Hide This Screen", ko: "이 화면 숨기기", zh: "隐藏此屏幕")
    }

    // MARK: Amounts

    /// "1,31 veces".
    static func times(_ ratio: Double) -> String {
        let amount = decimal(ratio)
        return AppLanguage.current.pick(es: "\(amount) veces", en: "\(amount) times", ko: "\(amount)배",
                                        zh: "\(amount)倍")
    }

    /// Two decimals, cut and not rounded: 1.249 must not read as the 1.25 it does not reach.
    static func decimal(_ value: Double) -> String {
        let hundredths = Int((max(0, value) * 100 + 1e-6).rounded(.down))
        let rest = hundredths % 100
        return "\(hundredths / 100)" + AppLanguage.current.decimalMark + (rest < 10 ? "0" : "") + "\(rest)"
    }

    private static func size(_ bytes: Int?) -> String {
        bytes.map(InferenceEnvironmentText.gigabytes) ?? notChecked
    }
}
