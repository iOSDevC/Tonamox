import Foundation

/// Copy of «Generar pruebas» and of the generated sets.
public enum GeneratedTestText {
    public static var generate: String {
        AppLanguage.current.pick(es: "Generar pruebas", en: "Generate Tests", ko: "테스트 생성", zh: "生成测试")
    }
    public static var generateHint: String {
        AppLanguage.current.pick(es: "Pide a un motor remoto que ya configuraste pruebas nuevas para un área.",
                                 en: "Asks a remote engine you already set up for new tests for an area.",
                                 ko: "이미 설정한 원격 실행 엔진에 한 영역의 새 테스트를 요청합니다.",
                                 zh: "让已设置的远程引擎为某个领域编写新测试。")
    }
    public static var screenTitle: String {
        AppLanguage.current.pick(es: "Generar pruebas", en: "Generate Tests", ko: "테스트 생성", zh: "生成测试")
    }
    public static var area: String { AppLanguage.current.pick(es: "Área", en: "Area", ko: "영역", zh: "领域") }
    public static var engine: String {
        AppLanguage.current.pick(es: "Motor remoto", en: "Remote Engine", ko: "원격 실행 엔진", zh: "远程引擎")
    }
    public static var send: String {
        AppLanguage.current.pick(es: "Generar con este motor", en: "Generate with This Engine",
                                 ko: "이 실행 엔진으로 생성", zh: "使用此引擎生成")
    }
    public static var sending: String {
        AppLanguage.current.pick(es: "Generando…", en: "Generating…", ko: "생성 중…", zh: "正在生成…")
    }
    public static var noRemoteEngine: String {
        let (page, providers) = (SettingsMenuEntry.remoteSettings.title, ProvidersFormText.title)
        return AppLanguage.current.pick(
            es: "Para generar pruebas añade la clave de un proveedor remoto en «\(page)» › «\(providers)».",
            en: "To generate tests, add a remote provider's key in “\(page)” › “\(providers)”.",
            ko: "테스트를 생성하려면 ‘\(page)’ › ‘\(providers)’에서 원격 제공업체의 키를 추가하십시오.",
            zh: "要生成测试，请在“\(page)”›“\(providers)”中添加远程提供商的密钥。")
    }
    public static var whatIsSentTitle: String {
        AppLanguage.current.pick(es: "Qué se envía", en: "What Is Sent", ko: "보내는 내용", zh: "发送的内容")
    }
    public static var whatIsSent: String {
        AppLanguage.current.pick(
            es: "Una sola petición con el área y el número de pruebas, y las instrucciones del formato. No se "
                + "envía ninguna respuesta de tus modelos ni nada de tu terminal. Antes de enviarla verás el texto "
                + "exacto, el modelo y el coste previsto; el límite de gasto de la sesión se aplica.",
            en: "A single request with the area, the number of tests and the format instructions. No reply from "
                + "your models and nothing from your terminal is sent. Before sending it you see the exact text, the "
                + "model and the expected cost; the session's spending limit applies.",
            ko: """
                영역, 테스트 수, 형식 지침이 담긴 요청 하나만 보냅니다. 모델의 답변이나 터미널의 내용은 전혀 보내지 않습니다. 보내기 전에 \
                정확한 내용, 모델, 예상 비용이 표시되며, 세션의 비용 한도가 적용됩니다.
                """,
            zh: """
                只发送一个请求，其中包含领域、测试数量和格式说明。不会发送你的模型的任何回答，也不会发送终端中的任何内容。发送前，你会看到\
                确切文本、模型和预计费用；本次会话的费用上限同样适用。
                """)
    }
    public static var exactText: String {
        AppLanguage.current.pick(es: "Texto exacto de la petición", en: "Exact Text of the Request",
                                 ko: "요청의 정확한 내용", zh: "请求的确切文本")
    }
    public static var cancel: String { AppLanguage.current.pick(es: "Cancelar", en: "Cancel", ko: "취소", zh: "取消") }
    public static var oneRequestNote: String {
        AppLanguage.current.pick(es: "Cada pulsación envía una petición; nunca se repite sola.",
                                 en: "Each tap sends one request; it is never repeated on its own.",
                                 ko: "탭할 때마다 요청을 하나 보내며, 자동으로 반복하지 않습니다.",
                                 zh: "每次轻点发送一个请求；绝不会自动重复。")
    }
    public static var resultTitle: String {
        AppLanguage.current.pick(es: "Resultado", en: "Result", ko: "결과", zh: "结果")
    }
    public static var keptSection: String {
        AppLanguage.current.pick(es: "Pruebas válidas", en: "Valid Tests", ko: "유효한 테스트", zh: "有效测试")
    }
    public static var droppedSection: String {
        AppLanguage.current.pick(es: "Descartadas", en: "Dropped", ko: "폐기됨", zh: "已舍弃")
    }
    public static var save: String {
        AppLanguage.current.pick(es: "Guardar conjunto", en: "Save Set", ko: "세트 저장", zh: "保存测试集")
    }
    public static var discard: String { AppLanguage.current.pick(es: "Descartar", en: "Discard", ko: "폐기", zh: "放弃") }
    public static var nothingKept: String {
        AppLanguage.current.pick(es: "Ninguna prueba pasó la validación; no hay nada que guardar.",
                                 en: "No test passed validation; there is nothing to save.",
                                 ko: "검증을 통과한 테스트가 없어 저장할 항목이 없습니다.",
                                 zh: "没有测试通过验证；没有可保存的内容。")
    }
    public static var setsSection: String {
        AppLanguage.current.pick(es: "Pruebas generadas", en: "Generated Tests", ko: "생성된 테스트", zh: "生成的测试")
    }
    public static var setsFooter: String {
        AppLanguage.current.pick(
            es: "Se guardan solo en este iPhone. Sus resultados se muestran aparte: no cuentan en los niveles, en "
                + "las áreas de pericia ni en la comparación.",
            en: "They are kept only on this iPhone. Their results are shown apart: they do not count in the "
                + "levels, the expertise areas or the comparison.",
            ko: "이 iPhone에만 저장됩니다. 결과는 따로 표시되며 레벨별 결과, 영역별 결과, 비교에 반영되지 않습니다.",
            zh: "仅保存在此iPhone上。其结果单独显示：不计入各级别和各领域的结果，也不计入比较。")
    }
    public static var rename: String {
        AppLanguage.current.pick(es: "Renombrar", en: "Rename", ko: "이름 변경", zh: "重新命名")
    }
    public static var name: String { AppLanguage.current.pick(es: "Nombre", en: "Name", ko: "이름", zh: "名称") }
    public static var deleteSet: String {
        AppLanguage.current.pick(es: "Borrar conjunto", en: "Delete Set", ko: "세트 삭제", zh: "删除测试集")
    }
    public static var deleteSetMessage: String {
        AppLanguage.current.pick(es: "Se borran sus pruebas y su último resultado. No se puede deshacer.",
                                 en: "Its tests and its last result are deleted. This cannot be undone.",
                                 ko: "이 세트의 테스트와 마지막 결과가 삭제됩니다. 이 동작은 취소할 수 없습니다.",
                                 zh: "其中的测试和上次结果将被删除。此操作不能撤销。")
    }
    public static var deleteItem: String {
        AppLanguage.current.pick(es: "Borrar prueba", en: "Delete Test", ko: "테스트 삭제", zh: "删除测试")
    }
    public static var run: String {
        AppLanguage.current.pick(es: "Ejecutar con el modelo seleccionado", en: "Run with the Selected Model",
                                 ko: "선택한 모델로 실행", zh: "使用所选模型运行")
    }
    public static var lastRun: String {
        AppLanguage.current.pick(es: "Última ejecución", en: "Last Run", ko: "마지막 실행", zh: "上次运行")
    }
    public static var noRunYet: String {
        AppLanguage.current.pick(es: "Aún no se ha ejecutado.", en: "Not run yet.", ko: "아직 실행하지 않았습니다.", zh: "尚未运行。")
    }
    public static var runningOther: String {
        AppLanguage.current.pick(
            es: "Se está ejecutando un conjunto de pruebas generadas; su resultado sale en su página.",
            en: "A set of generated tests is running; its result appears on its page.",
            ko: "생성된 테스트 세트를 실행 중입니다. 결과는 해당 세트의 페이지에 표시됩니다.",
            zh: "正在运行一个生成的测试集；结果会显示在其页面上。")
    }
    public static var generatedRunOver: String {
        AppLanguage.current.pick(
            es: "Lo último que se ejecutó fue un conjunto de pruebas generadas; su resultado está en su página.",
            en: "The last thing that ran was a set of generated tests; its result is on its page.",
            ko: "마지막으로 실행한 것은 생성된 테스트 세트입니다. 결과는 해당 세트의 페이지에 있습니다.",
            zh: "上次运行的是一个生成的测试集；结果在其页面上。")
    }
    public static var backToBattery: String {
        AppLanguage.current.pick(es: "Volver a la batería", en: "Back to the Battery",
                                 ko: "테스트 모음으로 돌아가기", zh: "返回测试套件")
    }
    public static var replaceBatteryTitle: String {
        AppLanguage.current.pick(es: "¿Descartar los resultados de la batería?", en: "Discard the battery's results?",
                                 ko: "테스트 모음의 결과를 폐기하겠습니까?", zh: "放弃测试套件的结果？")
    }
    public static var replaceBatteryMessage: String {
        AppLanguage.current.pick(
            es: "La batería tiene resultados que no se guardaron en un informe. Al ejecutar este conjunto se "
                + "pierden.",
            en: "The battery has results that were not saved in a report. Running this set discards them.",
            ko: "테스트 모음에 보고서로 저장하지 않은 결과가 있습니다. 이 세트를 실행하면 해당 결과가 사라집니다.",
            zh: "测试套件中有尚未保存到报告的结果。运行此测试集会丢失这些结果。")
    }
    public static var replaceBatteryConfirm: String {
        AppLanguage.current.pick(es: "Descartar y ejecutar", en: "Discard and Run", ko: "폐기하고 실행", zh: "放弃并运行")
    }
    public static var itemsSection: String { AppLanguage.current.pick(es: "Pruebas", en: "Tests", ko: "테스트", zh: "测试") }
    public static var expectedLabel: String {
        AppLanguage.current.pick(es: "Respuesta esperada", en: "Expected Answer", ko: "예상 답변", zh: "预期答案")
    }
    public static var ruleLabel: String { AppLanguage.current.pick(es: "Regla", en: "Rule", ko: "규칙", zh: "规则") }
    public static var newerStore: String {
        AppLanguage.current.pick(
            es: "Los conjuntos guardados son de una versión más nueva de la app: no se pueden leer ni cambiar "
                + "aquí.",
            en: "The saved sets are from a newer version of the app: they cannot be read or changed here.",
            ko: "저장된 세트는 더 최신 버전의 앱에서 만든 것이므로 여기에서 읽거나 변경할 수 없습니다.",
            zh: "已保存的测试集来自更新版本的App：无法在此读取或更改。")
    }
    public static var damagedStore: String {
        AppLanguage.current.pick(
            es: "Los conjuntos guardados están dañados: no se pueden leer, y no se cambian para no perderlos.",
            en: "The saved sets are damaged: they cannot be read, and they are left unchanged so they are not lost.",
            ko: "저장된 세트가 손상되어 읽을 수 없습니다. 세트가 사라지지 않도록 변경하지 않고 그대로 둡니다.",
            zh: "已保存的测试集已损坏：无法读取，并会保持原样以免丢失。")
    }

    public static func unreadableStore(_ unreadable: GeneratedTestArchive.Unreadable) -> String {
        switch unreadable {
        case .newerFormat: newerStore
        case .damaged: damagedStore
        }
    }

    // MARK: Reply reasons

    public static var emptyReply: String {
        AppLanguage.current.pick(es: "El motor no devolvió nada.", en: "The engine returned nothing.",
                                 ko: "실행 엔진이 아무것도 반환하지 않았습니다.", zh: "引擎未返回任何内容。")
    }
    public static var notJSON: String {
        AppLanguage.current.pick(es: "La respuesta no es un JSON (solo o en un bloque ```json): no se puede leer.",
                                 en: "The reply is not JSON (alone or in a ```json block): it cannot be read.",
                                 ko: "답변이 JSON(단독 또는 ```json 블록)이 아니어서 읽을 수 없습니다.",
                                 zh: "回答不是JSON（单独或位于```json代码块中）：无法读取。")
    }
    public static var missingItems: String {
        AppLanguage.current.pick(es: "La respuesta no tiene la lista «items» que se pidió.",
                                 en: "The reply does not have the “items” list that was asked for.",
                                 ko: "답변에 요청한 ‘items’ 목록이 없습니다.",
                                 zh: "回答中没有所要求的“items”列表。")
    }

    // MARK: Item reasons

    public static var notAnObject: String {
        AppLanguage.current.pick(es: "No es un objeto con pregunta, respuesta y regla.",
                                 en: "It is not an object with a question, an answer and a rule.",
                                 ko: "질문, 답변, 규칙을 갖춘 객체가 아닙니다.",
                                 zh: "不是包含问题、答案和规则的对象。")
    }
    public static var missingPrompt: String {
        AppLanguage.current.pick(es: "Falta la pregunta.", en: "The question is missing.", ko: "질문이 없습니다.", zh: "缺少问题。")
    }
    public static var missingExpected: String {
        AppLanguage.current.pick(es: "Falta la respuesta esperada.", en: "The expected answer is missing.",
                                 ko: "예상 답변이 없습니다.", zh: "缺少预期答案。")
    }
    public static var otherArea: String {
        AppLanguage.current.pick(es: "Es de otra área.", en: "It belongs to another area.",
                                 ko: "다른 영역에 속합니다.", zh: "属于其他领域。")
    }
    public static var missingRule: String {
        AppLanguage.current.pick(es: "Falta la regla de corrección.", en: "The grading rule is missing.",
                                 ko: "채점 규칙이 없습니다.", zh: "缺少评分规则。")
    }
    public static var repeatsBattery: String {
        AppLanguage.current.pick(es: "Repite una pregunta de la batería.",
                                 en: "It repeats a question from the battery.",
                                 ko: "테스트 모음의 질문과 중복됩니다.",
                                 zh: "与测试套件中的问题重复。")
    }
    public static var repeatsSet: String {
        AppLanguage.current.pick(es: "Repite otra pregunta de este conjunto.",
                                 en: "It repeats another question of this set.",
                                 ko: "이 세트의 다른 질문과 중복됩니다.",
                                 zh: "与此测试集中的另一个问题重复。")
    }

    public static func promptLength(_ range: ClosedRange<Int>) -> String {
        switch AppLanguage.current {
        case .es: "La pregunta debe tener entre \(range.lowerBound) y \(range.upperBound) caracteres."
        case .en: "The question must have between \(range.lowerBound) and \(range.upperBound) characters."
        case .ko: "질문은 \(range.lowerBound)~\(range.upperBound)자여야 합니다."
        case .zhHans: "问题长度必须在\(range.lowerBound)到\(range.upperBound)个字符之间。"
        }
    }

    public static func expectedLength(_ range: ClosedRange<Int>) -> String {
        switch AppLanguage.current {
        case .es: "La respuesta esperada debe tener entre \(range.lowerBound) y \(range.upperBound) caracteres."
        case .en: "The expected answer must have between \(range.lowerBound) and \(range.upperBound) characters."
        case .ko: "예상 답변은 \(range.lowerBound)~\(range.upperBound)자여야 합니다."
        case .zhHans: "预期答案长度必须在\(range.lowerBound)到\(range.upperBound)个字符之间。"
        }
    }

    public static func unknownRule(_ type: String) -> String {
        switch (AppLanguage.current, type.isEmpty) {
        case (.es, true): "La regla no dice su tipo."
        case (.es, false): "Regla desconocida: «\(type)»."
        case (.en, true): "The rule does not state its type."
        case (.en, false): "Unknown rule: “\(type)”."
        case (.ko, true): "규칙에 유형이 지정되어 있지 않습니다."
        case (.ko, false): "알 수 없는 규칙: ‘\(type)’."
        case (.zhHans, true): "规则未说明其类型。"
        case (.zhHans, false): "未知规则：“\(type)”。"
        }
    }

    public static func badParameters(_ kind: GeneratedRuleKind) -> String {
        switch AppLanguage.current {
        case .es: "Los parámetros de la regla «\(kind.title)» no son válidos."
        case .en: "The parameters of the “\(kind.title)” rule are not valid."
        case .ko: "‘\(kind.title)’ 규칙의 매개변수가 유효하지 않습니다."
        case .zhHans: "“\(kind.title)”规则的参数无效。"
        }
    }

    /// `reason` is a grader reason, which stays Spanish.
    public static func expectedFailsRule(_ reason: String) -> String {
        AppLanguage.current.pick(es: "La respuesta esperada no cumple su propia regla: ",
                                 en: "The expected answer does not meet its own rule: ",
                                 ko: "예상 답변이 자체 규칙을 충족하지 않습니다: ", zh: "预期答案不符合其自身的规则：")
            + CapabilityGrader.sentence(reason)
    }

    public static func surplus(requested: Int) -> String {
        AppLanguage.current.pick(es: "Sobra: se pidieron \(requested).", en: "Surplus: \(requested) were requested.",
                                 ko: "초과됨: \(requested)개를 요청했습니다.", zh: "超出数量：只请求了\(requested)项。")
    }

    // MARK: Lines

    public static func count(_ count: Int) -> String {
        AppLanguage.current.pick(es: "Número de pruebas: \(count)", en: "Number of tests: \(count)",
                                 ko: "테스트 수: \(count)", zh: "测试数量：\(count)")
    }

    public static func summary(kept: Int, dropped: Int) -> String {
        switch AppLanguage.current {
        case .es:
            (kept == 1 ? "1 prueba válida" : "\(kept) pruebas válidas") + ", "
                + (dropped == 1 ? "1 descartada" : "\(dropped) descartadas") + "."
        case .en:
            (kept == 1 ? "1 valid test" : "\(kept) valid tests") + ", \(dropped) dropped."
        case .ko: "유효한 테스트 \(kept)개, 폐기됨 \(dropped)개."
        case .zhHans: "\(kept)项有效测试，\(dropped)项已舍弃。"
        }
    }

    /// Saved as the set's name, so it keeps the language it was created in.
    public static func defaultName(area: Capability, count: Int) -> String {
        let tests = switch (AppLanguage.current, count == 1) {
        case (.es, true): "1 prueba"
        case (.es, false): "\(count) pruebas"
        case (.en, true): "1 test"
        case (.en, false): "\(count) tests"
        case (.ko, _): "테스트 \(count)개"
        case (.zhHans, _): "\(count)项测试"
        }
        return "\(area.title) · \(tests)"
    }

    public static func origin(_ origin: GeneratedTestOrigin) -> String {
        AppLanguage.current.pick(es: "Generado con \(origin.engine) (\(origin.model))",
                                 en: "Generated with \(origin.engine) (\(origin.model))",
                                 ko: "생성한 실행 엔진: \(origin.engine)(\(origin.model))",
                                 zh: "由\(origin.engine)（\(origin.model)）生成")
    }

    /// "4 de 6 superadas · Modelo".
    public static func runLine(_ run: GeneratedSetRun) -> String {
        AppLanguage.current.pick(es: "\(run.passedCount) de \(run.gradedCount) superadas · \(run.modelTitle)",
                                 en: "\(run.passedCount) of \(run.gradedCount) passed · \(run.modelTitle)",
                                 ko: "\(run.gradedCount)개 중 \(run.passedCount)개 통과 · \(run.modelTitle)",
                                 zh: "通过\(run.passedCount)/\(run.gradedCount) · \(run.modelTitle)")
    }

    public static func itemTitle(number: Int, prompt: String) -> String {
        "\(number). " + promptStart(prompt)
    }

    /// The first line of a prompt, at most 60 characters.
    public static func promptStart(_ prompt: String) -> String {
        let line = prompt.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.count > 60 ? String(trimmed.prefix(59)) + "…" : trimmed
    }

    public static func dropped(_ item: DroppedGeneratedItem) -> String {
        let language = AppLanguage.current
        let (number, reason) = (item.position, item.reason)
        guard !item.promptStart.isEmpty else {
            return language.pick(es: "Prueba \(number): \(reason)", en: "Test \(number): \(reason)",
                                 ko: "테스트 \(number): \(reason)", zh: "测试\(number)：\(reason)")
        }
        let start = language.quoted(item.promptStart)
        return language.pick(es: "Prueba \(number) \(start): \(reason)", en: "Test \(number) \(start): \(reason)",
                             ko: "테스트 \(number) \(start): \(reason)", zh: "测试\(number)\(start)：\(reason)")
    }
}
