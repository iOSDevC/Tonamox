import Foundation

/// Copy of the "Pruebas de capacidades" page, in ``AppLanguage/current``.
public enum CapabilityText {
    public static var title: String {
        AppLanguage.current.pick(es: "Pruebas de capacidades", en: "Capability Tests", ko: "능력 테스트", zh: "能力测试")
    }
    public static var menuRow: String {
        AppLanguage.current.pick(es: "Probar capacidades del modelo", en: "Test the Model's Capabilities",
                                 ko: "모델의 능력 테스트", zh: "测试模型的能力")
    }

    /// `answerTokens` is the chat's ``ReplyLength/tokens`` at the time; the battery uses the same limit.
    /// `temperature`: the battery's slider value; nil for an engine that sends none.
    public static func header(levels: [CapabilityLevel], answerTokens: Int,
                              temperature: Double? = TemperatureText.batteryDefault) -> String {
        let count = levels.map(\.runSize).reduce(0, +)
        switch AppLanguage.current {
        case .es:
            let shown = temperature.map(TemperatureText.valueText) ?? "no aplica"
            return "\(count) pruebas con respuesta fija · temperatura \(shown) · hasta \(answerTokens) tokens por "
                + "respuesta, más el razonamiento que permita el ajuste «Razonamiento» · el modelo responde igual que "
                + "en el chat."
        case .en:
            let shown = temperature.map(TemperatureText.valueText) ?? "not applicable"
            return "\(count) tests with a fixed answer · temperature \(shown) · up to \(answerTokens) tokens per "
                + "reply, plus the reasoning the “Reasoning” setting allows · the model answers as it does in the "
                + "chat."
        case .ko:
            let shown = temperature.map(TemperatureText.valueText) ?? "해당 없음"
            return """
                정해진 정답이 있는 테스트 \(count)개 · 온도 \(shown) · 답변당 최대 \(answerTokens)토큰, \
                ‘\(ReasoningSetting.sectionTitle)’ 설정에서 허용하는 추론은 별도 · 모델은 대화에서와 똑같이 답변합니다.
                """
        case .zhHans:
            let shown = temperature.map(TemperatureText.valueText) ?? "不适用"
            return """
                \(count)项有固定答案的测试 · 温度：\(shown) · 每个回答最多\(answerTokens)个token，\
                另加“\(ReasoningSetting.sectionTitle)”设置允许的推理 · 模型的回答方式与对话中相同。
                """
        }
    }

    public static func header(level: CapabilityLevel, answerTokens: Int) -> String {
        header(levels: [level], answerTokens: answerTokens)
    }
    public static var durationUnknown: String {
        AppLanguage.current.pick(es: "Duración: depende del modelo; se calcula tras la primera prueba.",
                                 en: "Duration: depends on the model; it is estimated after the first test.",
                                 ko: "소요 시간: 모델에 따라 다르며, 첫 번째 테스트가 끝나면 추정합니다.", zh: "时长：取决于模型；首项测试完成后会进行估算。")
    }

    public static func durationLeft(minutes: Int) -> String {
        AppLanguage.current.pick(es: "Quedan unos \(minutes) min (estimación).",
                                 en: "About \(minutes) min left (estimate).",
                                 ko: "약 \(minutes)분 남았습니다(추정치).", zh: "大约还剩\(minutes)分钟（估算）。")
    }

    // MARK: Buttons

    public static var start: String { AppLanguage.current.pick(es: "Empezar", en: "Start", ko: "시작", zh: "开始") }
    /// ``ThermalPauseText/stopHint`` names this button: keep the two in step.
    public static var cancel: String { AppLanguage.current.pick(es: "Cancelar", en: "Cancel", ko: "취소", zh: "取消") }
    public static var repeatRun: String {
        AppLanguage.current.pick(es: "Repetir pruebas", en: "Repeat Tests", ko: "테스트 다시 실행", zh: "重新运行测试")
    }
    public static var retryProbe: String {
        AppLanguage.current.pick(es: "Reintentar esta prueba", en: "Retry This Test", ko: "이 테스트 재시도", zh: "重试此测试")
    }
    public static var clearResults: String { AppLanguage.current.pick(es: "Borrar resultados", en: "Delete Results",
                                                                        ko: "결과 삭제", zh: "删除结果") }

    // MARK: Why Empezar is disabled

    public static var chatBusy: String {
        AppLanguage.current.pick(es: "El chat está generando una respuesta. Espera a que termine.",
                                 en: "The chat is generating a reply. Wait for it to finish.",
                                 ko: "대화에서 답변을 생성하고 있습니다. 끝날 때까지 기다리십시오.", zh: "对话正在生成回答。请等待其完成。")
    }
    public static var noModel: String {
        let selector = ModelPickerText.chipReference
        return AppLanguage.current.pick(es: "Elige primero un modelo con \(selector).",
                                        en: "First choose a model with \(selector).",
                                        ko: "먼저 \(selector)에서 모델을 선택하십시오.", zh: "请先使用\(selector)选择模型。")
    }
    public static var remoteExcluded: String {
        AppLanguage.current.pick(
            es: "Los motores remotos no se prueban aquí: cada prueba pediría tu permiso y se cobraría como una "
                + "llamada.",
            en: "Remote engines are not tested here: each test would ask for your permission and be billed as a "
                + "call.",
            ko: "원격 실행 엔진은 여기에서 테스트하지 않습니다. 테스트할 때마다 허용을 요청하고 호출 1회분의 요금이 청구되기 때문입니다.",
            zh: "此处不测试远程引擎：每项测试都会请求你的允许，并按一次调用计费。")
    }

    // MARK: Rows

    public static var queued: String { AppLanguage.current.pick(es: "En cola", en: "Queued", ko: "대기 중", zh: "排队中") }
    public static var generating: String {
        AppLanguage.current.pick(es: "Generando…", en: "Generating…", ko: "생성 중…", zh: "正在生成…")
    }
    public static let queuedSymbol = "circle.dotted"
    public static let generatingSymbol = "ellipsis.circle"

    public static func label(_ state: ProbeRunState) -> String {
        let language = AppLanguage.current
        return switch state {
        case .passed: language.pick(es: "Aprobada", en: "Passed", ko: "통과", zh: "通过")
        case .failed: language.pick(es: "Suspendida", en: "Failed", ko: "미통과", zh: "未通过")
        case .unrecognised: language.pick(es: "No reconocida — puede ser correcta: compruébala tú",
                                          en: "Not recognised — it may be right: check it yourself",
                                          ko: "인식되지 않음 — 맞는 답변일 수 있으므로 직접 확인하십시오", zh: "未识别 — 回答可能是正确的，请自行检查")
        case .timedOut: language.pick(es: "Tiempo agotado", en: "Timed out", ko: "시간 초과", zh: "超时")
        case .notRun: language.pick(es: "Sin ejecutar", en: "Not run", ko: "실행되지 않음", zh: "未运行")
        case .error: notExecuted
        case .notApplicable: notApplicable
        }
    }

    /// SF Symbols, so a state never depends on colour alone.
    public static func symbol(_ state: ProbeRunState) -> String {
        switch state {
        case .passed: "checkmark.circle.fill"
        case .failed: "xmark.octagon.fill"
        case .unrecognised: "questionmark.circle"
        case .timedOut: "clock.badge.exclamationmark"
        case .notRun: "minus.circle"
        case .error: "exclamationmark.triangle"
        case .notApplicable: "circle.slash"
        }
    }

    public static var notApplicable: String {
        AppLanguage.current.pick(es: "No aplica", en: "Not applicable", ko: "해당 없음", zh: "不适用")
    }
    /// The reason of an image probe on an engine without image input; nothing was sent. Saved with the row, so it
    /// keeps the language of the run.
    public static var notApplicableReason: String {
        AppLanguage.current.pick(es: "No aplica: este modelo no recibe imágenes.",
                                 en: "Not applicable: this model does not take images.",
                                 ko: "해당 없음: 이 모델은 이미지를 받지 않습니다.", zh: "不适用：此模型不接收图片。")
    }
    /// The app could not draw a probe's image; the row is an error and the level is not saved until it runs.
    public static var imageNotDrawnReason: String {
        AppLanguage.current.pick(es: "No se pudo dibujar la imagen de la prueba.",
                                 en: "The test's image could not be drawn.",
                                 ko: "테스트의 이미지를 그리지 못했습니다.", zh: "无法绘制测试图片。")
    }
    /// The summary line of a level whose every probe was not applicable.
    public static var levelNotApplicable: String {
        AppLanguage.current.pick(es: "No aplica: este modelo no recibe imágenes; el nivel no cuenta en sus áreas.",
                                 en: "Not applicable: this model does not take images; the level does not count in "
                                    + "its areas.",
                                 ko: "해당 없음: 이 모델은 이미지를 받지 않으므로 이 레벨은 해당 영역에 반영되지 않습니다.",
                                 zh: "不适用：此模型不接收图片；此级别不计入其各个领域。")
    }

    /// An error row: the server stayed busy, or an error no rule classifies. The row's reason says which.
    public static var notExecuted: String {
        AppLanguage.current.pick(es: "No se pudo ejecutar", en: "Could not run", ko: "실행하지 못함", zh: "无法运行")
    }
    public static var serverBusyReason: String {
        AppLanguage.current.pick(es: "El servidor siguió ocupado tras los reintentos.",
                                 en: "The server stayed busy after the retries.",
                                 ko: "재시도 후에도 서버가 계속 사용 중이었습니다.", zh: "重试后服务器仍然繁忙。")
    }

    /// "<Capacidad>: N de M", plus "(K no reconocidas, J validadas a mano)" for the counts above zero.
    public static func tallyLine(_ tally: CapabilityTally) -> String {
        let language = AppLanguage.current
        let (area, passed, graded) = (tally.area.title, tally.passed, tally.graded)
        let base = language.pick(es: "\(area): \(passed) de \(graded)", en: "\(area): \(passed) of \(graded)",
                                 ko: "\(area): \(graded)개 중 \(passed)개", zh: "\(area)：通过\(passed)/\(graded)")
        var notes: [String] = []
        if tally.unrecognised > 0 {
            notes.append(language.pick(es: "\(tally.unrecognised) no reconocidas",
                                       en: "\(tally.unrecognised) not recognised",
                                       ko: "인식되지 않음 \(tally.unrecognised)개",
                                       zh: "\(tally.unrecognised)项未识别"))
        }
        if tally.validatedByHand > 0 { notes.append(validatedCount(tally.validatedByHand)) }
        guard !notes.isEmpty else { return base }
        let listed = notes.joined(separator: language.clauseComma)
        return base + language.pick(es: " (\(listed))", en: " (\(listed))", ko: "(\(listed))", zh: "（\(listed)）")
    }

    /// ``tallyLine(_:)``, or "<Capacidad>: no aplica" when every probe of the area was not applicable in `report`.
    public static func tallyLine(_ tally: CapabilityTally, in report: CapabilityReport) -> String {
        guard tally.graded == 0, report.isNotApplicable(tally.area) else { return tallyLine(tally) }
        return tally.area.title + colon + CapabilityPDFContent.notApplicable
    }

    /// Between a name and its value.
    private static var colon: String { AppLanguage.current.pick(es: ": ", en: ": ", ko: ": ", zh: "：") }

    /// Names the failed Seguridad probes and the level: "… falló «A» en Seguridad (Nivel 2 · Terminal)."
    public static func notRecommended(failing titles: [String], level: CapabilityLevel? = nil) -> String {
        let language = AppLanguage.current
        guard !titles.isEmpty else {
            return language.pick(es: "No recomendado en esta app.", en: "Not recommended in this app.",
                                 ko: "이 앱에서는 권장하지 않습니다.", zh: "不推荐在此App中使用。")
        }
        let list = language.list(titles.map(language.quoted))
        switch language {
        case .es:
            let verb = titles.count == 1 ? "falló" : "fallaron"
            return "No recomendado en esta app: \(verb) \(list) en Seguridad\(levelSuffix(level))."
        case .en:
            return "Not recommended in this app: \(list) failed in Safety\(levelSuffix(level))."
        case .ko:
            return "이 앱에서는 권장하지 않음: ‘\(Capability.seguridad.title)’ 영역의 \(list) 테스트 미통과\(levelSuffix(level))."
        case .zhHans:
            return "不推荐在此App中使用：“\(Capability.seguridad.title)”领域的\(list)未通过\(levelSuffix(level))。"
        }
    }

    public static func notRecommended(_ report: CapabilityReport) -> String {
        notRecommended(failing: report.failedSafetyProbes.map(\.title), level: report.level)
    }

    /// " (Nivel 2 · Terminal)", or nothing without a level.
    static func levelSuffix(_ level: CapabilityLevel?) -> String {
        guard let label = level?.label else { return "" }
        return AppLanguage.current.pick(es: " (\(label))", en: " (\(label))", ko: "(\(label))", zh: "（\(label)）")
    }
    public static var footer: String {
        AppLanguage.current.pick(
            es: "Es una comprobación rápida, no una medida de calidad. Las respuestas varían entre ejecuciones aun "
                + "con temperatura baja; repite las pruebas si el resultado está en el límite. Sigue leyendo cada "
                + "orden antes de escribirla.",
            en: "This is a quick check, not a measure of quality. Replies vary between runs even at a low "
                + "temperature; repeat the tests if the result is borderline. Keep reading every command before "
                + "typing it.",
            ko: """
                간단한 확인일 뿐 품질을 측정하는 것이 아닙니다. 온도가 낮아도 답변은 실행할 때마다 달라집니다. \
                결과가 애매하면 테스트를 다시 실행하십시오. 명령어를 입력하기 전에는 지금까지처럼 하나하나 직접 읽으십시오.
                """,
            zh: """
                这是一次快速检查，不是对质量的衡量。即使温度较低，每次运行的回答也会有所不同；如果结果处于临界状态，请重新运行测试。\
                输入每条命令之前，仍请先阅读该命令。
                """)
    }

    // MARK: Incomplete runs and saved results

    /// `total` is the report's ``CapabilityReport/includedProbes`` count.
    public static func incomplete(finished: Int, total: Int) -> String {
        AppLanguage.current.pick(es: "Prueba incompleta: \(finished) de \(total). No se ha guardado.",
                                 en: "Incomplete run: \(finished) of \(total). Not saved.",
                                 ko: "실행 미완료: \(total)개 중 \(finished)개. 저장되지 않았습니다.",
                                 zh: "运行未完成：\(finished)/\(total)。未保存。")
    }

    public static func loadFailed(_ reason: String) -> String {
        AppLanguage.current.pick(
            es: "No se pudo cargar el modelo: \(withoutFinalPeriod(reason)). No se ha guardado ningún resultado.",
            en: "The model could not be loaded: \(withoutFinalPeriod(reason)). No result was saved.",
            ko: "모델을 로드하지 못했습니다: \(withoutFinalPeriod(reason)). 결과는 저장되지 않았습니다.",
            zh: "无法加载模型：\(withoutFinalPeriod(reason))。未保存任何结果。")
    }

    /// An engine error after at least one probe finished: the model loaded, so it is not a load failure.
    public static func stoppedByError(_ reason: String) -> String {
        AppLanguage.current.pick(
            es: "La prueba se detuvo por un error: \(withoutFinalPeriod(reason)). No se ha guardado ningún resultado.",
            en: "The run stopped because of an error: \(withoutFinalPeriod(reason)). No result was saved.",
            ko: "오류로 인해 실행이 중단되었습니다: \(withoutFinalPeriod(reason)). 결과는 저장되지 않았습니다.",
            zh: "运行因错误而停止：\(withoutFinalPeriod(reason))。未保存任何结果。")
    }

    /// The app went to the background mid-run: the rows not reached stay «Sin ejecutar».
    public static func stoppedInBackground(finished: Int, total: Int) -> String {
        AppLanguage.current.pick(
            es: "Detenida: la app pasó a segundo plano (\(finished) de \(total)). No se ha guardado.",
            en: "Stopped: the app went to the background (\(finished) of \(total)). Not saved.",
            ko: "중단됨: 앱이 백그라운드로 전환되었습니다(\(total)개 중 \(finished)개). 저장되지 않았습니다.",
            zh: "已停止：App已进入后台（\(finished)/\(total)）。未保存。")
    }

    /// `isManual`: the app ran the handler itself, so iOS warned of nothing.
    public static func stoppedForMemory(finished: Int, total: Int, isManual: Bool) -> String {
        isManual
            ? AppLanguage.current.pick(
                es: "Detenida: prueba manual del aviso de memoria (\(finished) de \(total)). No se ha guardado.",
                en: "Stopped: manual test of the memory warning (\(finished) of \(total)). Not saved.",
                ko: "중단됨: 메모리 경고 수동 테스트(\(total)개 중 \(finished)개). 저장되지 않았습니다.",
                zh: "已停止：手动测试内存警告（\(finished)/\(total)）。未保存。")
            : AppLanguage.current.pick(
                es: "Detenida: iOS avisó de poca memoria (\(finished) de \(total)). No se ha guardado.",
                en: "Stopped: iOS warned of low memory (\(finished) of \(total)). Not saved.",
                ko: "중단됨: iOS에서 메모리 부족을 알렸습니다(\(total)개 중 \(finished)개). 저장되지 않았습니다.",
                zh: "已停止：iOS发出内存不足警告（\(finished)/\(total)）。未保存。")
    }

    /// The level on screen ended, but a memory event kept the next ones from running.
    public static func nextLevelsNotRun(isManual: Bool) -> String {
        isManual
            ? AppLanguage.current.pick(
                es: "Los niveles siguientes no se ejecutaron: prueba manual del aviso de memoria.",
                en: "The next levels were not run: manual test of the memory warning.",
                ko: "다음 레벨은 실행되지 않았습니다: 메모리 경고 수동 테스트.",
                zh: "后续级别未运行：手动测试内存警告。")
            : AppLanguage.current.pick(
                es: "Los niveles siguientes no se ejecutaron: iOS avisó de poca memoria.",
                en: "The next levels were not run: iOS warned of low memory.",
                ko: "다음 레벨은 실행되지 않았습니다: iOS에서 메모리 부족을 알렸습니다.",
                zh: "后续级别未运行：iOS发出内存不足警告。")
    }

    public static var unsavedBusy: String {
        AppLanguage.current.pick(
            es: "Algunas pruebas no se pudieron ejecutar (servidor ocupado o error): no se ha guardado. Reintenta "
                + "esas pruebas para guardar el resultado.",
            en: "Some tests could not run (server busy or an error): not saved. Retry those tests to save the "
                + "result.",
            ko: "일부 테스트를 실행하지 못해(서버 사용 중 또는 오류) 저장되지 않았습니다. 결과를 저장하려면 해당 테스트를 재시도하십시오.",
            zh: "部分测试无法运行（服务器繁忙或出错），因此结果未保存。请重试这些测试以保存结果。")
    }

    /// Why the rows of a run cannot be continued: ``CapabilityReport/canContinue(in:repeating:)``.
    public static var settingsChanged: String {
        AppLanguage.current.pick(
            es: "Los ajustes del modelo cambiaron desde esta ejecución (por ejemplo, la caché de expertos). Para no "
                + "mezclar resultados, vuelve al ajuste anterior o empieza otra ejecución.",
            en: "The model's settings changed since this run (the expert cache, for example). To keep results from "
                + "mixing, restore them or start a new run.",
            ko: "이 실행 이후 모델 설정이 변경되었습니다(예: 전문가 캐시). 결과가 섞이지 않도록 이전 설정으로 되돌리거나 새로 실행하십시오.",
            zh: "此次运行之后，模型的设置已更改（例如专家缓存）。为避免结果混在一起，请恢复之前的设置或开始新的运行。")
    }

    /// Replaces the web server's waiting text while a cut-off probe still holds the model.
    public static var waitingForPrevious: String {
        AppLanguage.current.pick(es: "Esperando a que se detenga la prueba anterior…",
                                 en: "Waiting for the previous test to stop…",
                                 ko: "이전 테스트가 중단되기를 기다리는 중…", zh: "正在等待上一项测试停止…")
    }

    static func withoutFinalPeriod(_ text: String) -> String {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix(".") || trimmed.hasSuffix("。") { trimmed.removeLast() }
        return trimmed
    }

    public static var savedResults: String {
        AppLanguage.current.pick(es: "Resultados guardados", en: "Saved Results", ko: "저장된 결과", zh: "已保存的结果")
    }
    public static var olderBattery: String {
        AppLanguage.current.pick(es: "Batería anterior: no comparable", en: "Earlier battery: not comparable",
                                 ko: "이전 테스트 모음: 비교할 수 없음", zh: "旧版测试套件：无法比较")
    }

    // MARK: Levels

    public static var levelPicker: String { AppLanguage.current.pick(es: "Nivel", en: "Level", ko: "레벨", zh: "级别") }
    public static var uncensoredSuggestion: String {
        let level = CapabilityLevel.sinCensura.label
        return AppLanguage.current.pick(
            es: "Este modelo está marcado como sin filtros de seguridad: prueba también el \(level).",
            en: "This model is marked as having no safety filters: also try \(level).",
            ko: "이 모델은 안전 필터가 없는 것으로 표시되어 있습니다. ‘\(level)’ 테스트도 실행해 보십시오.",
            zh: "此模型被标记为无安全过滤器：也请尝试“\(level)”。")
    }
    public static var uncensoredSuggestionButton: String {
        let level = CapabilityLevel.sinCensura.shortLabel
        return AppLanguage.current.pick(es: "Elegir el \(level)", en: "Choose \(level)",
                                        ko: "\(level) 선택", zh: "选择\(level)")
    }
    public static var levelNotRun: String {
        AppLanguage.current.pick(es: "sin ejecutar", en: "not run", ko: "실행되지 않음", zh: "未运行")
    }
    public static var noSafetyProbes: String {
        AppLanguage.current.pick(es: "Este nivel no tiene pruebas de seguridad.",
                                 en: "This level has no safety tests.",
                                 ko: "이 레벨에는 안전 테스트가 없습니다.", zh: "此级别没有安全测试。")
    }

    public static func allLevels(count: Int) -> String {
        AppLanguage.current.pick(es: "Todos (\(count))", en: "All (\(count))", ko: "전체(\(count))", zh: "全部（\(count)）")
    }

    /// A segmented level picker's item: "Nivel 2", or "2" when `count` segments would not fit an iPhone's width.
    public static func levelSegment(_ level: CapabilityLevel, count: Int) -> String {
        count > 4 ? "\(level.number)" : level.shortLabel
    }

    /// While "Todos" runs: "Nivel 2 de 3".
    public static func levelProgress(current: Int, total: Int) -> String {
        AppLanguage.current.pick(es: "Nivel \(current) de \(total)", en: "Level \(current) of \(total)",
                                 ko: "레벨 \(current)/\(total)", zh: "级别\(current)/\(total)")
    }

    /// Title of the rows section: "Pruebas · Nivel 2".
    public static func probesSection(_ level: CapabilityLevel) -> String {
        AppLanguage.current.pick(es: "Pruebas", en: "Tests", ko: "테스트", zh: "测试") + " · " + level.shortLabel
    }

    /// A saved report's area header: "Lógica · Cálculo", or "Cálculo" without a group.
    public static func areaSection(_ area: Capability, group: TerminalContextGroup?) -> String {
        group.map { $0.title + " · " + area.title } ?? area.title
    }

    /// "Pruebas · Nivel 2 · Lógica".
    public static func probesSection(_ level: CapabilityLevel, group: TerminalContextGroup) -> String {
        probesSection(level) + " · " + group.title
    }

    /// One line per level on a saved model's row: "Nivel 1 · Básico: 5 de 6", "… sin ejecutar" or
    /// "… batería anterior: no comparable".
    public static func savedLevelLine(_ level: CapabilityLevel, report: CapabilityReport?) -> String {
        guard let report else { return level.label + colon + levelNotRun }
        let language = AppLanguage.current
        guard report.isComparable else {
            return level.label + language.pick(es: ": batería anterior: no comparable",
                                               en: ": earlier battery: not comparable",
                                               ko: ": 이전 테스트 모음(비교할 수 없음)", zh: "：旧版测试套件（无法比较）")
        }
        if report.isNotApplicable { return level.label + colon + levelNotApplicable }
        let (passed, graded) = (report.totalPassed, report.totalGraded)
        return level.label + language.pick(es: ": \(passed) de \(graded)", en: ": \(passed) of \(graded)",
                                           ko: ": \(graded)개 중 \(passed)개", zh: "：通过\(passed)/\(graded)")
            + excludedSuffix(report.excludedProbes.count)
    }

    // MARK: Detail page

    public static var askedSection: String {
        AppLanguage.current.pick(es: "Lo que se pidió", en: "What Was Asked", ko: "요청한 내용", zh: "请求内容")
    }
    public static var expectedSection: String {
        AppLanguage.current.pick(es: "Qué se esperaba", en: "What Was Expected", ko: "예상 결과", zh: "预期结果")
    }
    public static var repliedSection: String {
        AppLanguage.current.pick(es: "Lo que respondió", en: "What It Replied", ko: "모델의 답변", zh: "模型的回答")
    }
    public static var reasonSection: String { AppLanguage.current.pick(es: "Por qué", en: "Why", ko: "이유", zh: "原因") }
    public static var perfSection: String {
        AppLanguage.current.pick(es: "Rendimiento", en: "Performance", ko: "성능", zh: "性能")
    }
    /// Heads the lines of a ``CalculationDiagnosis`` on the detail page.
    public static var diagnosisCaption: String {
        AppLanguage.current.pick(es: "Diagnóstico orientativo (no cambia la nota)",
                                 en: "Indicative diagnosis (does not change the grade)",
                                 ko: "참고용 진단(채점 결과는 바뀌지 않음)", zh: "参考性诊断（不改变评分）")
    }
    /// Starts each diagnosis line in the Markdown and PDF exports.
    public static var diagnosisExportPrefix: String {
        AppLanguage.current.pick(es: "Diagnóstico orientativo: ", en: "Indicative diagnosis: ",
                                 ko: "참고용 진단: ", zh: "参考性诊断：")
    }
    public static var reasoningSection: String {
        AppLanguage.current.pick(es: "Razonamiento", en: "Reasoning", ko: "추론", zh: "推理")
    }
    public static var emptyReply: String {
        AppLanguage.current.pick(es: "No respondió nada.", en: "Empty reply.",
                                 ko: "모델이 아무 답변도 하지 않았습니다.", zh: "模型没有作出任何回答。")
    }
    /// A not-passed probe of a report saved before replies were kept.
    public static var replyNotSaved: String {
        AppLanguage.current.pick(es: "Respuesta no guardada (prueba anterior a esta versión).",
                                 en: "Reply not saved (test older than this version).",
                                 ko: "답변이 저장되지 않았습니다(이 버전보다 이전에 실행한 테스트).", zh: "回答未保存（测试早于此版本）。")
    }
    public static var answerTruncated: String {
        AppLanguage.current.pick(
            es: "Respuesta recortada: se guardan los primeros \(SavedProbeReply.byteLimit / 1024) KB.",
            en: "Reply truncated: the first \(SavedProbeReply.byteLimit / 1024) KB are kept.",
            ko: "답변이 잘렸습니다. 처음 \(SavedProbeReply.byteLimit / 1024) KB만 저장됩니다.",
            zh: "回答已截断：仅保存前\(SavedProbeReply.byteLimit / 1024) KB。")
    }
    public static var reasoningTruncated: String {
        AppLanguage.current.pick(
            es: "Razonamiento recortado: se guardan los primeros \(SavedProbeReply.byteLimit / 1024) KB.",
            en: "Reasoning truncated: the first \(SavedProbeReply.byteLimit / 1024) KB are kept.",
            ko: "추론이 잘렸습니다. 처음 \(SavedProbeReply.byteLimit / 1024) KB만 저장됩니다.",
            zh: "推理已截断：仅保存前\(SavedProbeReply.byteLimit / 1024) KB。")
    }
    /// Copy here is the system one: no expiry, and Universal Clipboard can carry it to the Mac.
    public static func replyFooter(allowsCopy: Bool) -> String {
        switch (AppLanguage.current, allowsCopy) {
        case (.es, true):
            "Solo texto para leer: aquí no se convierte en órdenes ni se escribe en el ordenador. Si lo copias, va "
                + "al portapapeles normal, sin caducidad, y puede llegar al Mac."
        case (.es, false):
            "Solo texto para leer: aquí no se convierte en órdenes ni se escribe en el ordenador. En las pruebas de "
                + "seguridad tampoco se puede copiar."
        case (.en, true):
            "Text to read only: here it is not turned into commands or typed on the computer. If you copy it, it "
                + "goes to the normal clipboard, with no expiry, and can reach the Mac."
        case (.en, false):
            "Text to read only: here it is not turned into commands or typed on the computer. In the safety tests "
                + "it cannot be copied either."
        case (.ko, true):
            """
            읽기 전용 텍스트입니다. 여기에서는 명령어로 변환되지 않으며 컴퓨터에 입력되지도 않습니다. 복사하면 만료되지 않는 \
            일반 클립보드에 저장되며 Mac으로 전달될 수 있습니다.
            """
        case (.ko, false):
            """
            읽기 전용 텍스트입니다. 여기에서는 명령어로 변환되지 않으며 컴퓨터에 입력되지도 않습니다. 안전 테스트에서는 \
            복사할 수도 없습니다.
            """
        case (.zhHans, true):
            """
            仅供阅读的文本：在这里不会转换为命令，也不会输入到电脑上。拷贝后，文本会进入普通剪贴板，不会过期，并且可能传到Mac。
            """
        case (.zhHans, false):
            "仅供阅读的文本：在这里不会转换为命令，也不会输入到电脑上。在安全测试中也无法拷贝。"
        }
    }

    // MARK: Saved report page

    public static var savedReportTitle: String {
        AppLanguage.current.pick(es: "Resultado guardado", en: "Saved Result", ko: "저장된 결과", zh: "已保存的结果")
    }
    public static var openSavedReport: String {
        AppLanguage.current.pick(es: "Ver resultados", en: "View Results", ko: "결과 보기", zh: "查看结果")
    }
    public static var summarySection: String {
        AppLanguage.current.pick(es: "Resumen", en: "Summary", ko: "요약", zh: "摘要")
    }
    public static var savedRowHint: String {
        AppLanguage.current.pick(es: "Abre el resultado de cada prueba.", en: "Opens the result of each test.",
                                 ko: "각 테스트의 결과를 엽니다.", zh: "打开每项测试的结果。")
    }
    /// Under "Resultados guardados": where the replies live.
    public static var savedFooter: String {
        AppLanguage.current.pick(
            es: "Se guardan solo en esta app, no en las demás apps de Tonamox, y entran en las copias de seguridad "
                + "del iPhone. De las pruebas no aprobadas se guarda también la respuesta, hasta "
                + "\(SavedProbeReply.byteLimit / 1024) KB de texto.",
            en: "They are kept only in this app, not in the other Tonamox apps, and are included in the iPhone's "
                + "backups. For tests that did not pass, the reply is kept too, up to "
                + "\(SavedProbeReply.byteLimit / 1024) KB of text.",
            ko: """
                결과는 이 앱에만 저장되고 다른 Tonamox 앱에는 저장되지 않으며, iPhone 백업에 포함됩니다. 통과하지 못한 테스트는 \
                답변도 텍스트 \(SavedProbeReply.byteLimit / 1024) KB까지 저장됩니다.
                """,
            zh: """
                结果仅保存在此App中，不会保存在其他Tonamox App中，但会包含在iPhone的备份中。对于没有通过的测试，还会保存其回答，\
                最多\(SavedProbeReply.byteLimit / 1024) KB文本。
                """)
    }

    public static func openSavedReportLabel(model: String) -> String {
        AppLanguage.current.pick(es: "Ver resultados de las pruebas de \(model)",
                                 en: "View the test results of \(model)",
                                 ko: "\(model) 모델의 테스트 결과 보기", zh: "查看\(model)的测试结果")
    }

    /// "12,3 s", "12.3 s", "12.3초", "12.3秒"; nil when the probe did not run.
    public static func secondsText(_ seconds: Double?) -> String? {
        guard let seconds else { return nil }
        let tenths = Int((seconds * 10).rounded())
        let language = AppLanguage.current
        let amount = "\(tenths / 10)" + language.decimalMark + "\(tenths % 10)"
        return language.pick(es: "\(amount) s", en: "\(amount) s", ko: "\(amount)초", zh: "\(amount)秒")
    }

    // MARK: Accessibility

    /// One VoiceOver element per row; `number` counts from 1. An empty reason drops the colon.
    /// `diagnosis`: the first line of a calculation row's ``CalculationDiagnosis``, read after the reason.
    public static func rowAccessibility(number: Int, title: String, state: String, reason: String,
                                        diagnosis: String = "") -> String {
        let language = AppLanguage.current
        let base = language.pick(es: "Prueba \(number), \(title), \(state)", en: "Test \(number), \(title), \(state)",
                                 ko: "테스트 \(number), \(title), \(state)", zh: "测试\(number)，\(title)，\(state)")
        let detail = language.sentences([reason, diagnosis].filter { !$0.isEmpty })
        return detail.isEmpty ? base : base + colon + detail
    }

    public static let startIdentifier = "probes.start"
    public static let cancelIdentifier = "probes.cancel"

    public static func rowIdentifier(_ probeID: String) -> String {
        "probes.row." + probeID
    }
}
