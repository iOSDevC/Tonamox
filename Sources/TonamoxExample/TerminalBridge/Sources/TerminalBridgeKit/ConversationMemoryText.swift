/// Whether the chosen model can take earlier turns, and why not.
public enum ConversationMemorySupport: Hashable, Sendable, CaseIterable {
    case reusesPrompt
    /// It reads the whole prompt again on every message: allowed, but slower.
    case rereadsPrompt
    /// Its experts are read from storage, so reading the conversation again takes too long.
    case tooSlow
    case remoteModel
    case appleIntelligence

    public var isAvailable: Bool {
        switch self {
        case .reusesPrompt, .rereadsPrompt: true
        case .tooSlow, .remoteModel, .appleIntelligence: false
        }
    }

    /// Under the switch: why it is off for this model, or that it waits longer. Nil when there is nothing to say.
    public var note: String? {
        let language = AppLanguage.current
        return switch self {
        case .reusesPrompt: nil
        case .rereadsPrompt:
            language.pick(
                es: "Este modelo vuelve a leer todos los mensajes recordados en cada envío: cuantos más sean, más "
                    + "tarda en empezar la respuesta.",
                en: "This model reads all the remembered messages again every time: the more there are, the longer "
                    + "the reply takes to start.",
                ko: "이 모델은 메시지를 보낼 때마다 기억한 메시지를 모두 다시 읽습니다. 기억한 메시지가 많을수록 답변이 늦게 시작됩니다.",
                zh: "每次发送时，此模型都会重新读取所有记住的消息：消息越多，回答开始得越慢。")
        case .tooSlow:
            language.pick(
                es: "No disponible con este modelo: lee sus expertos del almacenamiento, y releer la conversación en "
                    + "cada mensaje tardaría demasiado.",
                en: "Not available with this model: it reads its experts from storage, and reading the conversation "
                    + "again with each message would take too long.",
                ko: "이 모델에서는 사용할 수 없습니다. 이 모델은 전문가를 저장 공간에서 읽으므로 메시지마다 대화를 다시 읽으면 시간이 너무 오래 걸립니다.",
                zh: "不适用于此模型：它从储存空间读取专家，每条消息都重新读取对话会耗时过长。")
        case .remoteModel:
            language.pick(
                es: "No disponible con modelos remotos: los mensajes anteriores solo se vuelven a enviar a un modelo "
                    + "de este dispositivo.",
                en: "Not available with remote models: earlier messages are only sent again to a model on this "
                    + "device.",
                ko: "원격 모델에서는 사용할 수 없습니다. 이전 메시지는 이 기기에 있는 모델에만 다시 전송됩니다.",
                zh: "不适用于远程模型：之前的消息只会再次发送给此设备上的模型。")
        case .appleIntelligence:
            language.pick(
                es: "No disponible con Apple Intelligence: solo funciona con modelos descargados.",
                en: "Not available with Apple Intelligence: it only works with downloaded models.",
                ko: "Apple Intelligence에서는 사용할 수 없습니다. 다운로드한 모델에서만 작동합니다.",
                zh: "不适用于Apple Intelligence：仅适用于已下载的模型。")
        }
    }
}

/// Copy of «Recordar la conversación»: the setting, the lines in the chat and the ones inside the prompt.
public enum ConversationMemoryText {
    public static var toggleTitle: String {
        AppLanguage.current.pick(es: "Recordar la conversación", en: "Remember the Conversation",
                                 ko: "대화 기억하기", zh: "记住对话")
    }
    public static var toggleFooter: String {
        AppLanguage.current.pick(
            es: "Con «Recordar la conversación», cada mensaje vuelve a enviar los recientes que quepan, solo al modelo "
                + "de este dispositivo. No se vuelven a enviar la salida pegada, los resultados web, las imágenes, "
                + "las tareas, el Modo Test ni las respuestas que fallaron. La respuesta puede tardar más en empezar.",
            en: "With “Remember the Conversation” on, each message also sends again the recent ones that fit, only to "
                + "the model on this device. Pasted output, web results, images, tasks, Test Mode and replies that "
                + "failed are not sent again. The reply may take longer to start.",
            ko: """
                ‘대화 기억하기’를 켜면 메시지를 보낼 때마다 컨텍스트에 들어가는 최근 메시지를 이 기기의 모델에만 다시 보냅니다. 붙여넣은 출력, 웹 검색 결과, \
                이미지, 작업, 테스트 모드, 실패한 답변은 다시 보내지 않습니다. 답변이 시작되기까지 시간이 더 걸릴 수 있습니다.
                """,
            zh: """
                开启“记住对话”后，每次发送消息时，会将上下文能容纳的近期消息再次发送，且仅发送给此设备上的模型。粘贴的输出、网页搜索结果、图片、任务、测试模式和失败的回答不会再次发送。\
                回答可能需要更长时间才会开始。
                """)
    }

    /// The line above the first remembered turn.
    public static var startLine: String {
        AppLanguage.current.pick(es: "El modelo recuerda desde aquí", en: "The model remembers from here",
                                 ko: "모델이 여기부터 기억합니다", zh: "模型从这里开始记住对话")
    }
    /// VoiceOver does not show where «aquí» is.
    public static var startLineSpoken: String {
        AppLanguage.current.pick(es: "El modelo recuerda la conversación desde el mensaje que hay debajo.",
                                 en: "The model remembers the conversation from the message below.",
                                 ko: "모델이 바로 아래 메시지부터 대화를 기억합니다.",
                                 zh: "模型从下方的消息开始记住对话。")
    }
    /// Above the first message shown when the earlier ones are collapsed.
    static var hiddenStartLine: String {
        AppLanguage.current.pick(es: "El modelo recuerda desde un mensaje anterior que no se muestra",
                                 en: "The model remembers from an earlier message that is not shown",
                                 ko: "모델이 여기에 표시되지 않은 이전 메시지부터 기억합니다",
                                 zh: "模型从一条未显示的更早消息开始记住对话")
    }
    /// ``MemorySelection/nothingFit``.
    static func nothingFit(_ advice: ConversationMemoryLine.Advice) -> String {
        let language = AppLanguage.current
        return switch advice {
        case .moreRoom:
            language.pick(
                es: "Los mensajes anteriores no caben y este se envió solo. Para que quepan, acorta el mensaje o elige "
                    + "una respuesta más corta o menos razonamiento.",
                en: "The earlier messages do not fit, so this one was sent on its own. To make room, shorten the "
                    + "message or choose a shorter reply or less reasoning.",
                ko: "이전 메시지가 들어갈 공간이 없어 이 메시지만 전송되었습니다. 공간을 확보하려면 메시지, 답변 길이 또는 추론 한도를 줄이십시오.",
                zh: "之前的消息容纳不下，因此仅发送了这条消息。如需留出空间，请缩短消息，或选择更短的回答或更少的推理。")
        case .moreRoomOrContext:
            language.pick(
                es: "Los mensajes anteriores no caben y este se envió solo. Para que quepan, acorta el mensaje o elige "
                    + "una respuesta más corta, menos razonamiento o un contexto mayor.",
                en: "The earlier messages do not fit, so this one was sent on its own. To make room, shorten the "
                    + "message or choose a shorter reply, less reasoning or a larger context.",
                ko: """
                    이전 메시지가 들어갈 공간이 없어 이 메시지만 전송되었습니다. 공간을 확보하려면 메시지, 답변 길이 또는 추론 한도를 줄이거나 컨텍스트를 늘리십시오.
                    """,
                zh: "之前的消息容纳不下，因此仅发送了这条消息。如需留出空间，请缩短消息，或选择更短的回答、更少的推理或更大的上下文。")
        case .noneHelps:
            language.pick(
                es: "El mensaje anterior y su respuesta son demasiado largos para volver a enviarlos, así que este se "
                    + "envió solo.",
                en: "The previous message and its reply are too long to send again, so this one was sent on its own.",
                ko: "이전 메시지와 답변이 너무 길어 다시 보낼 수 없으므로 이 메시지만 전송되었습니다.",
                zh: "上一条消息及其回答过长，无法再次发送，因此仅发送了这条消息。")
        }
    }

    /// Part of the prompt: English keeps the Spanish line.
    static func omissionLine(_ attachment: RememberedEntry.Attachment) -> String {
        let language = AppLanguage.current
        switch attachment {
        case .pastedOutput:
            let spanish = "(La salida de terminal pegada en este mensaje no se incluye aquí.)"
            return language.pick(es: spanish, en: spanish, ko: "(이 메시지에 붙여넣은 터미널 출력은 여기에 포함되지 않습니다.)",
                                 zh: "（此消息中粘贴的终端输出未包含在此处。）")
        case .webResults:
            let spanish = "(Los resultados web de este mensaje no se incluyen aquí.)"
            return language.pick(es: spanish, en: spanish, ko: "(이 메시지의 웹 검색 결과는 여기에 포함되지 않습니다.)",
                                 zh: "（此消息的网页搜索结果未包含在此处。）")
        case .image:
            let spanish = "(La imagen de este mensaje no se incluye aquí.)"
            return language.pick(es: spanish, en: spanish, ko: "(이 메시지의 이미지는 여기에 포함되지 않습니다.)",
                                 zh: "（此消息的图片未包含在此处。）")
        }
    }
}
