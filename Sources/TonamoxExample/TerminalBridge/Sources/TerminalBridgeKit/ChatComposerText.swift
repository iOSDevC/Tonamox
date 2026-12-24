import Foundation

/// Copy of the chat's composer, its «Añadir al chat» sheet and the empty transcript, in ``AppLanguage/current``.
public enum ChatComposerText {
    public static var placeholder: String {
        AppLanguage.current.pick(es: "Pide una orden…", en: "Ask for a command…", ko: "명령어를 요청하십시오…", zh: "描述所需命令…")
    }
    public static var intro: String {
        AppLanguage.current.pick(
            es: "Pide lo que quieres hacer en la terminal. Cada orden se escribe en la Mac sin pulsar Enter: la "
                + "revisas allí y pulsas Enter tú.",
            en: "Ask for what you want to do in the terminal. Each command is typed on the Mac without pressing "
                + "Return: you review it there and press Return yourself.",
            ko: "터미널에서 하려는 작업을 요청하십시오. 각 명령어는 Return 키를 누르지 않은 상태로 Mac에 입력됩니다. Mac에서 내용을 확인한 뒤 직접 Return 키를 누르십시오.",
            zh: "说明想在终端中完成的操作。每条命令都会输入到Mac上，但不会按下Return键：请在Mac上检查后自行按下Return键。")
    }
    public static var noModels: String {
        switch AppLanguage.current {
        case .es:
            "No hay modelos en este iPhone. Toca " + ModelPickerText.chipReference + ", y busca uno en «"
                + ModelBrowserText.explore + "»."
        case .en:
            "There are no models on this iPhone. Tap " + ModelPickerText.chipReference + " and find one in “"
                + ModelBrowserText.explore + "”."
        case .ko:
            "이 iPhone에 모델이 없습니다. \(ModelPickerText.chipReference) 버튼을 탭한 뒤 ‘\(ModelBrowserText.explore)’ 화면에서 모델을 찾으십시오."
        case .zhHans:
            "此iPhone上没有模型。请轻点\(ModelPickerText.chipReference)，然后在“\(ModelBrowserText.explore)”中查找模型。"
        }
    }

    /// Above the field while the capability tests hold the model.
    public static var modelTestsRunning: String {
        AppLanguage.current.pick(es: "Las pruebas del modelo están en curso. Podrás enviar cuando terminen.",
                                 en: "The model's tests are running. You can send when they finish.",
                                 ko: "모델 테스트가 진행 중입니다. 테스트가 끝나면 보낼 수 있습니다.",
                                 zh: "模型测试正在进行。测试结束后即可发送。")
    }

    /// Under the image rows, for the same reason.
    public static var modelTestsBlockImages: String {
        AppLanguage.current.pick(es: "Las pruebas del modelo están en curso. Podrás añadir imágenes cuando terminen.",
                                 en: "The model's tests are running. You can add images when they finish.",
                                 ko: "모델 테스트가 진행 중입니다. 테스트가 끝나면 이미지를 추가할 수 있습니다.",
                                 zh: "模型测试正在进行。测试结束后即可添加图片。")
    }

    public static var send: String { AppLanguage.current.pick(es: "Enviar", en: "Send", ko: "보내기", zh: "发送") }
    public static let sendSymbol = "arrow.up"
    public static var stop: String { AppLanguage.current.pick(es: "Detener", en: "Stop", ko: "중단", zh: "停止") }
    public static let stopSymbol = "stop.fill"

    public static var addTitle: String { AppLanguage.current.pick(es: "Añadir al chat", en: "Add to Chat",
                                                                  ko: "대화에 추가", zh: "添加到对话") }
    public static let addSymbol = "plus"
    public static var addHint: String {
        AppLanguage.current.pick(es: "Pega la salida del ordenador o añade la línea que limpia las capturas.",
                                 en: "Paste the computer's output or add the line that cleans up the captures.",
                                 ko: "컴퓨터의 출력을 붙여넣거나 캡처를 정리하는 줄을 추가합니다.",
                                 zh: "粘贴电脑的输出，或添加一行用于清理捕获文件的命令。")
    }
    public static var done: String { AppLanguage.current.pick(es: "Listo", en: "Done", ko: "완료", zh: "完成") }

    /// The system paste control's label is always «Pegar», so this row title names the action.
    public static var pasteTitle: String {
        AppLanguage.current.pick(es: "Pegar salida del ordenador", en: "Paste Computer Output",
                                 ko: "컴퓨터 출력 붙여넣기", zh: "粘贴电脑输出")
    }
    public static var pasteDetail: String {
        AppLanguage.current.pick(
            es: "Trae la salida que copiaste en la Mac. Antes de enviarla verás exactamente lo que recibe el modelo.",
            en: "Brings in the output you copied on the Mac. Before sending it you see exactly what the model gets.",
            ko: "Mac에서 복사한 출력을 가져옵니다. 보내기 전에 모델이 받을 내용을 정확히 확인할 수 있습니다.",
            zh: "导入在Mac上拷贝的输出。发送前可以看到模型将收到的确切内容。")
    }
    public static var pasteHint: String {
        AppLanguage.current.pick(
            es: "Trae al chat la salida copiada del ordenador; antes verás lo que recibe el modelo.",
            en: "Brings the output copied on the computer into the chat; first you see what the model gets.",
            ko: "컴퓨터에서 복사한 출력을 대화로 가져옵니다. 먼저 모델이 받을 내용이 표시됩니다.",
            zh: "将电脑上拷贝的输出导入对话；会先显示模型将收到的内容。")
    }
    public static let pasteSymbol = "doc.on.clipboard"

    public static var cleanupTitle: String { AppLanguage.current.pick(es: "Limpiar capturas", en: "Clean Up Captures",
                                                                      ko: "캡처 정리", zh: "清理捕获文件") }
    public static var cleanupDetail: String {
        AppLanguage.current.pick(es: "Añade la línea que borra los archivos de captura; la envías tú.",
                                 en: "Adds the line that deletes the capture files; you send it yourself.",
                                 ko: "캡처 파일을 삭제하는 줄을 추가합니다. 보내기는 직접 해야 합니다.",
                                 zh: "添加一行用于删除捕获文件的命令，由你自己发送。")
    }
    public static var cleanupHint: String { cleanupDetail }
    public static let cleanupSymbol = "text.badge.plus"

    public static var arrivalsHint: String {
        AppLanguage.current.pick(
            es: "Abre la revisión de la salida más antigua; nada va al modelo hasta que la envíes.",
            en: "Opens the review of the oldest output; nothing goes to the model until you send it.",
            ko: "가장 오래된 출력의 검토 화면을 엽니다. 직접 보내기 전에는 모델에 아무것도 전달되지 않습니다.",
            zh: "打开最早一条输出的检查页面；在你发送之前，不会有任何内容传给模型。")
    }

    /// "3 salidas recibidas: revisar", from the arrivals queue's own badge text.
    public static func arrivalsBadge(_ badge: String) -> String {
        badge + AppLanguage.current.pick(es: ": revisar", en: ": review", ko: ": 검토", zh: "：检查")
    }
}

/// How a chat turn or a task ended, as the one sentence VoiceOver hears.
public enum ChatTurnEnding: Hashable, Sendable {
    case answered
    case empty
    case stopped
    /// The background or the device guard ended it, not the user.
    case interrupted
    /// Also a turn refused before it ran, which left no text.
    case failed(String, leftText: Bool)

    public enum Subject: Sendable {
        case reply
        case task
    }

    public enum Stop: Sendable {
        case user
        case interruption
    }

    static let maximumReasonCharacters = 160

    public init(answer: String, stop: Stop?, failure: String?) {
        let hasText = !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if let failure {
            self = .failed(failure, leftText: hasText)
        } else if let stop {
            self = stop == .user ? .stopped : .interrupted
        } else {
            self = hasText ? .answered : .empty
        }
    }

    public func announcement(for subject: Subject) -> String {
        let language = AppLanguage.current
        return switch (subject, self) {
        case (.reply, .answered): language.pick(es: "Respuesta terminada.", en: "Reply finished.",
                                                ko: "답변이 끝났습니다.", zh: "回答已完成。")
        case (.reply, .empty): language.pick(es: "La respuesta llegó vacía.", en: "The reply came back empty.",
                                             ko: "답변이 비어 있습니다.", zh: "回答为空。")
        case (.reply, .stopped): language.pick(es: "Respuesta detenida.", en: "Reply stopped.",
                                               ko: "답변을 중단했습니다.", zh: "回答已停止。")
        case (.reply, .interrupted): language.pick(es: "Respuesta interrumpida.", en: "Reply interrupted.",
                                                   ko: "답변이 도중에 끊겼습니다.", zh: "回答被中断。")
        case (.reply, .failed(let reason, leftText: false)):
            language.pick(es: "Sin respuesta: ", en: "No reply: ", ko: "답변 없음: ", zh: "没有回答：") + Self.shortened(reason)
        case (.reply, .failed(let reason, leftText: true)):
            language.pick(es: "La respuesta se cortó por un error: ", en: "The reply was cut off by an error: ",
                          ko: "오류로 답변이 끊김: ", zh: "回答因错误中断：")
                + Self.shortened(reason)
        case (.task, .answered): language.pick(es: "Tarea terminada.", en: "Task finished.",
                                               ko: "작업이 끝났습니다.", zh: "任务已完成。")
        case (.task, .empty): language.pick(es: "La tarea terminó sin texto.", en: "The task finished without text.",
                                            ko: "작업이 텍스트 없이 끝났습니다.", zh: "任务已结束，但没有文本。")
        case (.task, .stopped): language.pick(es: "Tarea detenida.", en: "Task stopped.",
                                              ko: "작업을 중단했습니다.", zh: "任务已停止。")
        case (.task, .interrupted): language.pick(es: "Tarea interrumpida.", en: "Task interrupted.",
                                                  ko: "작업이 도중에 끊겼습니다.", zh: "任务被中断。")
        case (.task, .failed(let reason, leftText: false)):
            language.pick(es: "Tarea sin respuesta: ", en: "Task without a reply: ",
                          ko: "작업에 답변이 없음: ", zh: "任务没有回答：") + Self.shortened(reason)
        case (.task, .failed(let reason, leftText: true)):
            language.pick(es: "La tarea terminó con un error: ", en: "The task ended with an error: ",
                          ko: "작업이 오류로 끝남: ", zh: "任务因错误结束：")
                + Self.shortened(reason)
        }
    }

    private static func shortened(_ reason: String) -> String {
        let line = reason.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard line.count > maximumReasonCharacters else { return line }
        return line.prefix(maximumReasonCharacters).trimmingCharacters(in: .whitespaces) + "…"
    }
}

/// Keeps what VoiceOver would not say while the app is not in front, until the user returns.
public struct TurnAnnouncements: Sendable {
    private var waiting: String?

    public init() {}

    /// What to say now; nil when it waits for ``returnedToApp()``.
    public mutating func ended(_ sentence: String, isAppActive: Bool) -> String? {
        waiting = isAppActive ? nil : sentence
        return isAppActive ? sentence : nil
    }

    public mutating func returnedToApp() -> String? {
        defer { waiting = nil }
        return waiting
    }
}
