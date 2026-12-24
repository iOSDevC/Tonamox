import Foundation

/// Where a task's second step goes. Raw values are stored in UserDefaults.
public enum TaskDestinationChoice: String, CaseIterable, Sendable {
    case device
    case localNetwork
    case claude
    case venice

    public static let defaultsKey = "terminal.taskDestination"

    /// ``device`` until a remote one is picked, so the first task never asks to send anything.
    public static func stored(_ raw: String?) -> TaskDestinationChoice {
        raw.flatMap(TaskDestinationChoice.init(rawValue:)) ?? .device
    }
}

/// Copy of the chat's «Tarea» mode, in ``AppLanguage/current``; ``TaskModeText`` has origins, spend and approval.
public enum TaskChatText {
    public enum Template: String, CaseIterable, Sendable {
        case draftAndReview
        case diagnoseOutput
    }

    public enum StepState: String, CaseIterable, Sendable {
        case waiting
        /// Another turn, the web server's, holds the model.
        case waitingForModel
        case loadingModel
        case running
        case awaitingApproval
        case sending
        case finished
        case stopped
        case failed
        /// Nothing answered it and the task went on with the earlier step.
        case skipped
    }

    /// Why the chip cannot be used now.
    public enum ChipBlock: String, CaseIterable, Sendable {
        case attachedImage
        case testMode
        case capabilityRun
    }

    public enum Ending: String, CaseIterable, Sendable {
        case finished
        case stopped
        case failed
    }

    // MARK: Chip and menu

    public static var chipTitle: String {
        AppLanguage.current.pick(es: "Tarea", en: "Task", ko: "작업", zh: "任务")
    }

    /// «Tarea», or «Tarea · Claude» while it is on.
    public static func chipLabel(isOn: Bool, destination: TaskDestinationChoice) -> String {
        guard isOn else { return chipTitle }
        return chipTitle + TaskModeText.separator + (destination == .device ? "iPhone" : name(of: destination))
    }

    public static func chipAccessibilityLabel(isOn: Bool, destination: TaskDestinationChoice) -> String {
        let language = AppLanguage.current
        guard isOn else {
            return chipTitle + language.pick(es: ", desactivada", en: ", off", ko: ", 끔", zh: "，关闭")
        }
        guard destination != .device else {
            return chipTitle + language.pick(es: ", activada, solo en este iPhone. ", en: ", on, this iPhone only. ",
                                             ko: ", 켬, 이 iPhone에서만 실행. ", zh: "，打开，仅在此iPhone上运行。")
                + deviceNote
        }
        return chipTitle + language.pick(es: ", activada, segundo paso: ", en: ", on, second step: ",
                                         ko: ", 켬, 두 번째 단계: ", zh: "，打开，第二步：")
            + name(of: destination)
    }

    public static var chipHint: String {
        AppLanguage.current.pick(
            es: "Dos pasos: el primero en el iPhone y el segundo donde elijas.",
            en: "Two steps: the first on the iPhone and the second where you choose.",
            ko: "두 단계로 진행됩니다. 첫 번째 단계는 iPhone에서, 두 번째 단계는 선택한 곳에서 실행됩니다.", zh: "分两步进行：第一步在iPhone上运行，第二步在你选择的位置运行。")
    }

    /// Under «Solo este iPhone»: a draft has no second step there.
    public static var deviceNote: String {
        AppLanguage.current.pick(es: "El borrador no se revisa; una salida pegada se diagnostica aquí.",
                                 en: "The draft is not reviewed; pasted output is diagnosed here.",
                                 ko: "초안은 검토하지 않으며, 붙여넣은 출력은 이 iPhone에서 진단합니다.", zh: "草稿不会经过审阅；粘贴的输出会在此iPhone上诊断。")
    }

    public static func chipBlocked(_ cause: ChipBlock) -> String {
        let language = AppLanguage.current
        let testMode = SettingsMenuEntry.testMode.title
        return switch cause {
        case .attachedImage:
            language.pick(es: "Las tareas no admiten imágenes. Quita la imagen para usar una.",
                          en: "Tasks do not accept images. Remove the image to use one.",
                          ko: "작업에서는 이미지를 사용할 수 없습니다. 작업을 사용하려면 이미지를 제거하십시오.", zh: "任务不支持图片。若要使用任务，请移除图片。")
        case .testMode:
            language.pick(es: "Las tareas no están disponibles en el \(testMode).",
                          en: "Tasks are not available in \(testMode).",
                          ko: "\(testMode)에서는 작업을 사용할 수 없습니다.", zh: "\(testMode)下无法使用任务。")
        case .capabilityRun:
            language.pick(es: "Espera a que terminen las pruebas del modelo para usar una tarea.",
                          en: "Wait for the model's tests to finish before using a task.",
                          ko: "작업을 사용하려면 모델 테스트가 끝날 때까지 기다리십시오.", zh: "请等待模型测试完成后再使用任务。")
        }
    }

    public static func name(of destination: TaskDestinationChoice) -> String {
        let language = AppLanguage.current
        return switch destination {
        case .device: language.pick(es: "Solo este iPhone", en: "This iPhone Only", ko: "이 iPhone만", zh: "仅此iPhone")
        case .localNetwork: language.pick(es: "Servidor de tu red local", en: "Server on Your Local Network",
                                          ko: "로컬 네트워크 서버", zh: "本地网络服务器")
        case .claude: "Claude"
        case .venice: "Venice"
        }
    }

    public static var destinationTitle: String {
        AppLanguage.current.pick(es: "Segundo paso", en: "Second Step", ko: "두 번째 단계", zh: "第二步")
    }

    /// One menu item each: a menu cuts an item after three lines.
    public static var limitsNotes: [String] {
        let language = AppLanguage.current
        return [
            language.pick(es: "No busca en la web, aunque esté activada.", en: "No web search, even when it is on.",
                          ko: "웹 검색이 켜져 있어도 웹을 검색하지 않습니다.", zh: "即使网页搜索已打开，也不会搜索网页。"),
            language.pick(es: "No envía órdenes al ordenador.", en: "Sends no commands to the computer.",
                          ko: "컴퓨터로 명령어를 보내지 않습니다.", zh: "不会向电脑发送命令。"),
            localStepsNote,
        ]
    }

    /// Also the hint of the «Pensamiento» chip while tasks are on.
    public static var localStepsNote: String {
        AppLanguage.current.pick(es: "En el iPhone: sin pensamiento y respuestas cortas.",
                                 en: "On the iPhone: no thinking, short answers.",
                                 ko: "iPhone에서: 생각하기 없이 짧게 답변합니다.", zh: "在iPhone上：不进行思考，回答简短。")
    }

    // MARK: Templates and steps

    public static func name(of template: Template) -> String {
        let language = AppLanguage.current
        return switch template {
        case .draftAndReview: language.pick(es: "Borrador y revisión", en: "Draft and Review",
                                            ko: "초안 및 검토", zh: "草稿与审阅")
        case .diagnoseOutput: language.pick(es: "Diagnosticar salida", en: "Diagnose Output", ko: "출력 진단", zh: "诊断输出")
        }
    }

    public static func name(of step: TaskStepPrompt.Step) -> String {
        let language = AppLanguage.current
        return switch step {
        case .draft: language.pick(es: "Borrador", en: "Draft", ko: "초안", zh: "草稿")
        case .review: language.pick(es: "Revisión", en: "Review", ko: "검토", zh: "审阅")
        case .extract: language.pick(es: "Extracto", en: "Extract", ko: "추출", zh: "提取")
        case .answer: language.pick(es: "Respuesta", en: "Answer", ko: "답변", zh: "回答")
        }
    }

    public static func name(of state: StepState) -> String {
        let language = AppLanguage.current
        return switch state {
        case .waiting: language.pick(es: "pendiente", en: "waiting", ko: "대기 중", zh: "等待中")
        case .waitingForModel: language.pick(es: "esperando el modelo", en: "waiting for the model",
                                             ko: "모델을 기다리는 중", zh: "正在等待模型")
        case .loadingModel: language.pick(es: "cargando el modelo", en: "loading the model",
                                          ko: "모델 로드 중", zh: "正在加载模型")
        case .running: language.pick(es: "en curso", en: "in progress", ko: "진행 중", zh: "进行中")
        case .awaitingApproval: language.pick(es: "esperando tu permiso", en: "waiting for your permission",
                                              ko: "사용자의 승인을 기다리는 중", zh: "正在等待你批准")
        case .sending: language.pick(es: "esperando la respuesta remota", en: "waiting for the remote answer",
                                     ko: "원격 답변을 기다리는 중", zh: "正在等待远程回答")
        case .finished: language.pick(es: "terminado", en: "finished", ko: "완료됨", zh: "已完成")
        case .stopped: language.pick(es: "detenido", en: "stopped", ko: "중단됨", zh: "已停止")
        case .failed: language.pick(es: "con error", en: "failed", ko: "실패", zh: "失败")
        case .skipped: language.pick(es: "sin hacer", en: "not done", ko: "실행 안 함", zh: "未执行")
        }
    }

    /// «Paso 1 de 2 · Borrador · en curso».
    public static func progress(_ step: TaskStepPrompt.Step, number: Int, of total: Int, state: StepState) -> String {
        [position(number, of: total), name(of: step), name(of: state)].joined(separator: TaskModeText.separator)
    }

    public static func stepAccessibilityLabel(_ step: TaskStepPrompt.Step, number: Int, of total: Int,
                                              state: StepState) -> String {
        [position(number, of: total), name(of: step), name(of: state)]
            .joined(separator: AppLanguage.current.clauseComma)
    }

    private static func position(_ number: Int, of total: Int) -> String {
        AppLanguage.current.pick(es: "Paso \(number) de \(total)", en: "Step \(number) of \(total)",
                                 ko: "\(total)단계 중 \(number)단계", zh: "第\(number)步，共\(total)步")
    }

    public static var stepsTitle: String { AppLanguage.current.pick(es: "Pasos de la tarea", en: "Task Steps",
                                                                    ko: "작업 단계", zh: "任务步骤") }
    public static var stepHint: String {
        AppLanguage.current.pick(es: "Muestra el texto, el uso y lo que se envió en este paso.",
                                 en: "Shows this step's text, usage and what was sent.",
                                 ko: "이 단계의 텍스트, 사용량 및 전송된 내용을 표시합니다.", zh: "显示此步骤的文本、用量以及发送的内容。")
    }
    public static var stepTextTitle: String { AppLanguage.current.pick(es: "Texto", en: "Text", ko: "텍스트", zh: "文本") }
    public static var sentTitle: String { AppLanguage.current.pick(es: "Qué se envió", en: "What Was Sent",
                                                                   ko: "전송된 내용", zh: "发送的内容") }
    /// `wasCalled`: the text left, or may have left, so it cannot say that the step stayed.
    public static func keptTitle(wasCalled: Bool) -> String {
        wasCalled
            ? AppLanguage.current.pick(es: "Por qué no se usó la respuesta remota",
                                       en: "Why the Remote Answer Was Not Used",
                                       ko: "원격 답변을 사용하지 않은 이유", zh: "未使用远程回答的原因")
            : AppLanguage.current.pick(es: "Por qué se quedó en el iPhone", en: "Why It Stayed on the iPhone",
                                       ko: "iPhone에서만 실행된 이유", zh: "仅在iPhone上运行的原因")
    }
    public static var inputCut: String {
        AppLanguage.current.pick(es: "El texto de entrada no cabía entero y se recortó.",
                                 en: "The input text did not fit whole and was shortened.",
                                 ko: "입력 텍스트가 전부 들어가지 않아 줄였습니다.", zh: "输入文本过长，无法全部放入，已被缩短。")
    }
    public static var answerCut: String {
        AppLanguage.current.pick(es: "El texto se cortó al llegar al límite de respuesta.",
                                 en: "The text was cut at the reply limit.",
                                 ko: "답변 한도에 도달하여 텍스트가 잘렸습니다.", zh: "文本在达到回答上限时被截断。")
    }

    // MARK: Paste preview

    /// Where the two steps of a pasted output run.
    public static func pastePlan(_ destination: TaskDestinationChoice) -> String {
        let language = AppLanguage.current
        guard destination != .device else {
            return language.pick(es: "Se hará como tarea, con los dos pasos en este iPhone: un extracto y la respuesta.",
                                 en: "It runs as a task, with both steps on this iPhone: an extract and the answer.",
                                 ko: "작업으로 실행되며 추출과 답변 두 단계 모두 이 iPhone에서 진행됩니다.", zh: "将作为任务运行，提取和回答两个步骤都在此iPhone上进行。")
        }
        let target = language.quoted(name(of: destination))
        return language.pick(
            es: "Se hará como tarea: un extracto en este iPhone y la respuesta en \(target), que pide permiso antes de "
                + "enviar.",
            en: "It runs as a task: an extract on this iPhone and the answer on \(target), which asks before sending.",
            ko: "작업으로 실행됩니다. 추출은 이 iPhone에서, 답변은 \(target)에서 진행되며 보내기 전에 승인을 요청합니다.",
            zh: "将作为任务运行：在此iPhone上提取，由\(target)回答；发送前会请求你的批准。")
    }

    public static var pasteCut: String {
        AppLanguage.current.pick(es: "sí: al primer paso solo le llega el final",
                                 en: "yes: only the end reaches the first step",
                                 ko: "예. 첫 번째 단계에는 끝부분만 전달됨", zh: "是：只有末尾部分会传给第一步")
    }

    /// `window` is ``TaskStepPrompt/window(chosen:measured:)``'s.
    public static func pasteLimit(window: Int) -> String {
        let language = AppLanguage.current
        let tokens = MoneyText.count(window)
        let limit = language.pick(
            es: "El primer paso lee el final de la salida que quepa, con la pregunta y su respuesta, en \(tokens) tokens; "
                + "sin secuencias de escape ni caracteres de control salvo salto de línea y tabulador.",
            en: "The first step reads the end of the output that fits, with the question and its answer, in \(tokens) "
                + "tokens; without escape sequences or control characters except line breaks and tabs.",
            ko: "첫 번째 단계는 질문과 답변까지 합해 \(tokens)토큰에 들어가는 만큼만 출력의 끝부분을 읽습니다. 이스케이프 시퀀스와 제어 문자(줄바꿈과 탭 제외)는 포함되지 않습니다.",
            zh: "第一步会读取输出末尾能够容纳的部分，连同问题及其回答共\(tokens)个token；不含转义序列和控制字符（换行符和制表符除外）。")
        guard window > TaskStepPrompt.defaultWindow else { return limit }
        return language.sentences([limit, language.pick(
            es: "Si el modelo carga con menos contexto, el texto se acorta más y el paso lo indica.",
            en: "If the model loads with less context, the text is cut further and the step says so.",
            ko: "모델이 더 작은 컨텍스트로 로드되면 텍스트가 더 줄어들며 해당 단계에 표시됩니다.",
            zh: "如果模型以更小的上下文加载，文本会进一步缩短，该步骤会注明这一点。")])
    }

    // MARK: Before starting

    public static var localModelNeeded: String {
        AppLanguage.current.pick(es: "Elige un modelo de este iPhone para los pasos locales.",
                                 en: "Choose a model on this iPhone for the local steps.",
                                 ko: "로컬 단계에 사용할 이 iPhone의 모델을 선택하십시오.", zh: "请为本地步骤选择此iPhone上的模型。")
    }
    public static var requestTooLong: String {
        AppLanguage.current.pick(
            es: "La petición es demasiado larga para una tarea. Acórtala o desactiva «\(chipTitle)».",
            en: "The request is too long for a task. Shorten it or turn off “\(chipTitle)”.",
            ko: "요청이 너무 길어 작업으로 실행할 수 없습니다. 요청을 줄이거나 ‘\(chipTitle)’ 설정을 끄십시오.",
            zh: "请求过长，无法作为任务运行。请缩短请求，或关闭“\(chipTitle)”。")
    }

    // MARK: Notices

    public static var noRemoteChosen: String {
        AppLanguage.current.pick(es: "Solo en este iPhone: no hay motor remoto elegido.",
                                 en: "On this iPhone only: no remote engine is chosen.",
                                 ko: "이 iPhone에서만 실행: 선택한 원격 실행 엔진이 없습니다.", zh: "仅在此iPhone上运行：未选择远程引擎。")
    }

    /// The chosen remote cannot be used; no other one takes its place.
    public static func remoteLocked(_ lock: RemoteLock, destination: TaskDestinationChoice) -> String {
        let language = AppLanguage.current
        let target = language.quoted(name(of: destination))
        return language.sentences([
            language.pick(es: "Solo en este iPhone: no se puede usar \(target).",
                          en: "On this iPhone only: cannot use \(target).",
                          ko: "이 iPhone에서만 실행: \(target)을(를) 사용할 수 없습니다.",
                          zh: "仅在此iPhone上运行：无法使用\(target)。"),
            lock.message,
        ])
    }

    public static var declined: String {
        AppLanguage.current.pick(es: "No se envió: lo rechazaste.", en: "Not sent: you declined it.",
                                 ko: "보내지 않음: 사용자가 거부했습니다.", zh: "未发送：你已拒绝。")
    }
    public static var emptyLocalAnswer: String {
        AppLanguage.current.pick(es: "El modelo del iPhone no escribió ninguna respuesta.",
                                 en: "The iPhone's model wrote no answer.",
                                 ko: "iPhone의 모델이 답변을 작성하지 않았습니다.", zh: "iPhone上的模型没有写出任何回答。")
    }
    public static var emptyRemoteAnswer: String {
        AppLanguage.current.pick(es: "La respuesta remota llegó vacía.", en: "The remote answer came back empty.",
                                 ko: "원격 답변이 비어 있습니다.", zh: "远程回答为空。")
    }

    /// What the task did instead of the remote step; follows the reason.
    public static func fallback(_ template: Template) -> String {
        let language = AppLanguage.current
        return switch template {
        case .draftAndReview:
            language.pick(es: "Se muestra el borrador, sin revisar.", en: "The draft is shown, not reviewed.",
                          ko: "검토하지 않은 초안을 표시합니다.", zh: "显示的是未经审阅的草稿。")
        case .diagnoseOutput:
            language.pick(es: "El segundo paso se hace en el iPhone.", en: "The second step runs on the iPhone.",
                          ko: "두 번째 단계를 iPhone에서 실행합니다.", zh: "第二步在iPhone上运行。")
        }
    }

    public static var notReviewed: String { AppLanguage.current.pick(es: "Sin revisar", en: "Not Reviewed",
                                                                     ko: "검토 안 됨", zh: "未审阅") }

    /// The second step also failed on the iPhone, so the extract is all there is.
    public static var extractOnly: String {
        AppLanguage.current.pick(es: "Solo se completó el extracto; es lo que se muestra.",
                                 en: "Only the extract was completed; it is what is shown.",
                                 ko: "추출만 완료되었으며, 표시된 내용은 추출 결과입니다.", zh: "仅完成了提取；显示的就是提取的内容。")
    }

    /// The one saved notice. `sendCount` includes sends that failed or were stopped: they may have arrived.
    public static func summary(_ ending: Ending, finishedSteps: Int, sendCount: Int, destination: String) -> String {
        let language = AppLanguage.current
        let lead = switch ending {
        case .finished: language.pick(es: "Tarea: ", en: "Task: ", ko: "작업: ", zh: "任务：")
        case .stopped: language.pick(es: "Tarea detenida: ", en: "Task stopped: ", ko: "작업 중단됨: ", zh: "任务已停止：")
        case .failed: language.pick(es: "Tarea con error: ", en: "Task failed: ", ko: "작업 실패: ", zh: "任务失败：")
        }
        let steps = switch finishedSteps {
        case 0: language.pick(es: "ningún paso terminado", en: "no steps finished", ko: "완료된 단계 없음", zh: "没有完成的步骤")
        case 1: language.pick(es: "1 paso", en: "1 step", ko: "1개 단계", zh: "1个步骤")
        default: language.pick(es: "\(finishedSteps) pasos", en: "\(finishedSteps) steps",
                               ko: "\(finishedSteps)개 단계", zh: "\(finishedSteps)个步骤")
        }
        let target = TaskModeText.shown(destination)
        let sends = switch sendCount {
        case 0: language.pick(es: "sin envíos", en: "nothing sent", ko: "전송 없음", zh: "未发送内容")
        case 1: language.pick(es: "1 envío a \(target)", en: "1 send to \(target)",
                              ko: "\(target)에 1회 전송", zh: "向\(target)发送1次")
        default: language.pick(es: "\(sendCount) envíos a \(target)", en: "\(sendCount) sends to \(target)",
                               ko: "\(target)에 \(sendCount)회 전송", zh: "向\(target)发送\(sendCount)次")
        }
        return lead + steps + language.clauseComma + sends
    }
}
