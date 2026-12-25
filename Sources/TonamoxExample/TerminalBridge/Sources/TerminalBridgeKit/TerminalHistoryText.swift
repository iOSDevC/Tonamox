import Foundation

/// Copy of the side drawer, the saved history and the temporary chat, in ``AppLanguage/current``.
public enum TerminalHistoryText {
    public static var drawerTitle: String { AppLanguage.current.pick(es: "Conversaciones", en: "Conversations",
                                                                     ko: "대화", zh: "对话") }
    public static var openDrawer: String { AppLanguage.current.pick(es: "Abrir menú", en: "Open Menu",
                                                                    ko: "메뉴 열기", zh: "打开菜单") }
    public static let openDrawerSymbol = "line.3.horizontal"
    public static var closeDrawer: String { AppLanguage.current.pick(es: "Cerrar menú", en: "Close Menu",
                                                                     ko: "메뉴 닫기", zh: "关闭菜单") }

    public static var newConversation: String {
        AppLanguage.current.pick(es: "Nueva conversación", en: "New Conversation", ko: "새 대화", zh: "新对话")
    }
    public static let newConversationSymbol = "square.and.pencil"
    public static var temporaryConversation: String {
        AppLanguage.current.pick(es: "Conversación temporal", en: "Temporary Conversation", ko: "임시 대화", zh: "临时对话")
    }
    public static let temporarySymbol = "eye.slash"
    public static var untitled: String {
        AppLanguage.current.pick(es: "Conversación sin título", en: "Untitled Conversation",
                                 ko: "제목 없는 대화", zh: "无标题对话")
    }

    public static var today: String { AppLanguage.current.pick(es: "Hoy", en: "Today", ko: "오늘", zh: "今天") }
    public static var yesterday: String { AppLanguage.current.pick(es: "Ayer", en: "Yesterday", ko: "어제", zh: "昨天") }
    public static var older: String { AppLanguage.current.pick(es: "Anteriores", en: "Earlier", ko: "이전", zh: "更早") }
    public static var empty: String {
        AppLanguage.current.pick(es: "Aún no hay conversaciones guardadas.", en: "No saved conversations yet.",
                                 ko: "아직 저장된 대화가 없습니다.", zh: "还没有保存的对话。")
    }

    public static var temporaryBanner: String {
        AppLanguage.current.pick(
            es: "Temporal: no se guarda en este dispositivo. Las órdenes que envías al Mac (también las copiadas) y "
                + "los proveedores remotos siguen sus propias reglas de retención.",
            en: "Temporary: not saved on this device. Commands you send to the Mac (copied ones too) and remote "
                + "providers follow their own retention rules.",
            ko: "임시: 이 기기에 저장되지 않습니다. Mac으로 보내는 명령어(복사한 명령어 포함)와 원격 제공업체에는 각각의 보관 규칙이 적용됩니다.",
            zh: "临时：不会保存在此设备上。发送到Mac的命令（包括拷贝的命令）和远程提供商遵循各自的数据保留规则。")
    }
    public static var singleTurnNote: String {
        AppLanguage.current.pick(es: "Cada mensaje se envía solo", en: "Each message is sent on its own",
                                 ko: "각 메시지는 따로 전송됩니다", zh: "每条消息单独发送")
    }
    public static var imageNotSaved: String {
        AppLanguage.current.pick(es: "[imagen no guardada]", en: "[image not saved]",
                                 ko: "[이미지 저장되지 않음]", zh: "[图片未保存]")
    }
    public static var switchBlocked: String {
        AppLanguage.current.pick(
            es: "Espera a que termine la respuesta o la batería para cambiar de conversación.",
            en: "Wait for the reply or the battery to finish before switching conversations.",
            ko: "대화를 전환하려면 답변이나 테스트 모음 실행이 끝날 때까지 기다리십시오.",
            zh: "请等待回答或测试套件结束后再切换对话。")
    }
    public static var imageInTemporary: String {
        AppLanguage.current.pick(es: "Las conversaciones temporales no admiten imágenes.",
                                 en: "Temporary conversations do not support images.",
                                 ko: "임시 대화에서는 이미지를 사용할 수 없습니다.",
                                 zh: "临时对话不支持图片。")
    }
    public static var privacyCoverMessage: String {
        AppLanguage.current.pick(es: "El contenido de una conversación temporal se oculta fuera de la app.",
                                 en: "A temporary conversation's content is hidden outside the app.",
                                 ko: "임시 대화의 내용은 앱 밖에서 가려집니다.",
                                 zh: "离开App时，临时对话的内容会被隐藏。")
    }
    /// Spoken after the row title of the open conversation.
    public static var currentConversation: String { AppLanguage.current.pick(es: "Abierta", en: "Open",
                                                                             ko: "열려 있음", zh: "已打开") }

    public static var deleteOne: String {
        AppLanguage.current.pick(es: "Borrar conversación", en: "Delete Conversation", ko: "대화 삭제", zh: "删除对话")
    }
    public static let deleteOneSymbol = "trash"
    public static var deleteOneMessage: String {
        AppLanguage.current.pick(es: "Se borra de este iPhone. No se puede deshacer.",
                                 en: "It is deleted from this iPhone. This cannot be undone.",
                                 ko: "이 iPhone에서 삭제됩니다. 이 동작은 취소할 수 없습니다.",
                                 zh: "将从此iPhone上删除。此操作不能撤销。")
    }
    public static var deleteAll: String {
        AppLanguage.current.pick(es: "Historial: borrar todo", en: "History: Delete All",
                                 ko: "기록: 모두 삭제", zh: "历史记录：全部删除")
    }
    public static var deleteAllTitle: String {
        AppLanguage.current.pick(es: "¿Borrar todo el historial?", en: "Delete the whole history?",
                                 ko: "모든 기록을 삭제하겠습니까?", zh: "要删除全部历史记录吗？")
    }
    public static var cancel: String { AppLanguage.current.pick(es: "Cancelar", en: "Cancel", ko: "취소", zh: "取消") }
    public static var delete: String { AppLanguage.current.pick(es: "Borrar", en: "Delete", ko: "삭제", zh: "删除") }

    public static func deleteOneTitle(_ title: String) -> String {
        AppLanguage.current.pick(es: "¿Borrar «" + title + "»?", en: "Delete “" + title + "”?",
                                 ko: "‘\(title)’ 대화를 삭제하겠습니까?", zh: "删除“\(title)”？")
    }

    /// Names the files this build cannot read and an open chat with no saved copy, because «Borrar todo» ends them too.
    public static func deleteAllMessage(saved: Int, unreadable: Int, losesOpenChat: Bool = false) -> String {
        let openChat = losesOpenChat ? openChatLost : ""
        return switch AppLanguage.current {
        case .es: deleteAllES(saved: saved, unreadable: unreadable) + openChat + "No se puede deshacer."
        case .en: deleteAllEN(saved: saved, unreadable: unreadable) + openChat + "This cannot be undone."
        case .ko: deleteAllKO(saved: saved, unreadable: unreadable) + openChat + "이 동작은 취소할 수 없습니다."
        case .zhHans: deleteAllZH(saved: saved, unreadable: unreadable) + openChat + "此操作不能撤销。"
        }
    }

    private static var openChatLost: String {
        AppLanguage.current.pick(es: "También se pierde la conversación abierta, que no está guardada. ",
                                 en: "The open conversation, which is not saved, is lost too. ",
                                 ko: "저장되지 않은 현재 열린 대화도 사라집니다. ", zh: "当前打开的对话尚未保存，也会丢失。")
    }

    private static func deleteAllES(saved: Int, unreadable: Int) -> String {
        let conversations = saved == 1 ? "1 conversación" : "\(saved) conversaciones"
        let files = (unreadable == 1 ? "1 archivo" : "\(unreadable) archivos")
            + " que esta versión de la app no puede abrir."
        let first = saved > 0 ? deleted(saved) + conversations + " de este iPhone. " : ""
        let second = unreadable > 0 ? (saved > 0 ? "También " : deleted(unreadable)) + files + " " : ""
        return first + second
    }

    private static func deleteAllEN(saved: Int, unreadable: Int) -> String {
        let conversations = saved == 1 ? "1 conversation" : "\(saved) conversations"
        let files = (unreadable == 1 ? "1 file" : "\(unreadable) files") + " this version of the app cannot open"
        let first = saved > 0 ? conversations + deletedEN(saved) + " from this iPhone. " : ""
        let second = unreadable > 0 ? files + deletedEN(unreadable) + (saved > 0 ? " too. " : ". ") : ""
        return first + second
    }

    private static func deleteAllKO(saved: Int, unreadable: Int) -> String {
        let first = saved > 0 ? "이 iPhone에서 대화 \(saved)개가 삭제됩니다. " : ""
        let second = saved > 0 ? "이 버전의 앱에서 열 수 없는 파일 \(unreadable)개도 삭제됩니다. "
            : "이 버전의 앱에서 열 수 없는 파일 \(unreadable)개가 삭제됩니다. "
        return first + (unreadable > 0 ? second : "")
    }

    private static func deleteAllZH(saved: Int, unreadable: Int) -> String {
        let first = saved > 0 ? "将从此iPhone上删除\(saved)个对话。" : ""
        let second = saved > 0 ? "还会删除此版本App无法打开的\(unreadable)个文件。" : "将删除此版本App无法打开的\(unreadable)个文件。"
        return first + (unreadable > 0 ? second : "")
    }

    private static func deleted(_ count: Int) -> String {
        count == 1 ? "Se borra " : "Se borran "
    }

    private static func deletedEN(_ count: Int) -> String {
        count == 1 ? " is deleted" : " are deleted"
    }

    public static func unreadableNote(_ count: Int) -> String {
        switch (AppLanguage.current, count == 1) {
        case (.es, true): "1 conversación no se puede abrir con esta versión de la app; no se modifica."
        case (.es, false): "\(count) conversaciones no se pueden abrir con esta versión de la app; no se modifican."
        case (.en, true): "1 conversation cannot be opened with this version of the app; it is left as it is."
        case (.en, false): "\(count) conversations cannot be opened with this version of the app; they are left "
            + "as they are."
        case (.ko, _): "이 버전의 앱에서 열 수 없는 대화가 \(count)개 있습니다. 해당 대화는 변경되지 않습니다."
        case (.zhHans, _): "有\(count)个对话无法用此版本的App打开；这些对话不会被更改。"
        }
    }

    public static func blocked(_ reason: HistoryBlockReason) -> String {
        switch AppLanguage.current {
        case .es: blockedES(reason)
        case .en: blockedEN(reason)
        case .ko: blockedKO(reason)
        case .zhHans: blockedZH(reason)
        }
    }

    private static func blockedES(_ reason: HistoryBlockReason) -> String {
        switch reason {
        case .conversationLimit(let limit):
            "No se guardó: ya hay \(limit) conversaciones guardadas. Borra alguna en el menú para guardar esta; "
                + "sigue abierta mientras tanto."
        case .textLimit(let limit):
            "No se guardó: esta conversación pasa de \(megabytes(limit)) MB de texto. Sigue abierta, pero los "
                + "mensajes nuevos no se guardan; empieza una nueva conversación."
        case .unreadableFile(.newer):
            "No se guardó: la copia guardada de esta conversación es de otra versión de la app y no se sobrescribe."
        case .unreadableFile(.damaged):
            "No se guardó: la copia guardada de esta conversación está dañada y no se sobrescribe."
        case .writeFailed:
            "No se pudo guardar ahora (el iPhone puede estar bloqueado); se reintenta con el próximo mensaje."
        }
    }

    private static func blockedEN(_ reason: HistoryBlockReason) -> String {
        switch reason {
        case .conversationLimit(let limit):
            "Not saved: there are already \(limit) saved conversations. Delete one in the menu to save this one; it "
                + "stays open meanwhile."
        case .textLimit(let limit):
            "Not saved: this conversation is over \(megabytes(limit)) MB of text. It stays open, but new messages "
                + "are not saved; start a new conversation."
        case .unreadableFile(.newer):
            "Not saved: the saved copy of this conversation is from another version of the app and is not "
                + "overwritten."
        case .unreadableFile(.damaged):
            "Not saved: the saved copy of this conversation is damaged and is not overwritten."
        case .writeFailed:
            "Could not save now (the iPhone may be locked); it is retried with the next message."
        }
    }

    private static func blockedKO(_ reason: HistoryBlockReason) -> String {
        switch reason {
        case .conversationLimit(let limit):
            """
            저장되지 않음: 저장된 대화가 이미 \(limit)개입니다. 이 대화를 저장하려면 메뉴에서 다른 대화를 삭제하십시오. \
            그동안 이 대화는 열린 상태로 유지됩니다.
            """
        case .textLimit(let limit):
            """
            저장되지 않음: 이 대화의 텍스트가 \(megabytes(limit)) MB를 초과했습니다. 대화는 열린 상태로 유지되지만 \
            새 메시지는 저장되지 않습니다. 새 대화를 시작하십시오.
            """
        case .unreadableFile(.newer):
            "저장되지 않음: 이 대화의 저장된 사본은 다른 버전의 앱에서 만든 것이므로 덮어쓰지 않습니다."
        case .unreadableFile(.damaged):
            "저장되지 않음: 이 대화의 저장된 사본이 손상되었으며 덮어쓰지 않습니다."
        case .writeFailed:
            "지금 저장할 수 없습니다(iPhone이 잠겨 있을 수 있음). 다음 메시지를 보낼 때 다시 시도합니다."
        }
    }

    private static func blockedZH(_ reason: HistoryBlockReason) -> String {
        switch reason {
        case .conversationLimit(let limit):
            "未保存：已有\(limit)个保存的对话。请在菜单中删除一个对话，以便保存此对话；在此期间，此对话会保持打开。"
        case .textLimit(let limit):
            "未保存：此对话的文本超过\(megabytes(limit)) MB。对话会保持打开，但新消息不会保存；请开始新对话。"
        case .unreadableFile(.newer):
            "未保存：此对话的已保存副本来自其他版本的App，不会被覆盖。"
        case .unreadableFile(.damaged):
            "未保存：此对话的已保存副本已损坏，不会被覆盖。"
        case .writeFailed:
            "暂时无法保存（iPhone可能已锁定）；将在发送下一条消息时重试。"
        }
    }

    public static func openFailed(_ reason: HistoryUnreadableReason) -> String {
        switch (reason, AppLanguage.current) {
        case (.newer, .es): "No se pudo abrir: esta conversación se guardó con otra versión de la app."
        case (.damaged, .es): "No se pudo abrir: la copia guardada de esta conversación está dañada."
        case (.newer, .en): "Could not open: this conversation was saved with another version of the app."
        case (.damaged, .en): "Could not open: the saved copy of this conversation is damaged."
        case (.newer, .ko): "열 수 없음: 이 대화는 다른 버전의 앱에서 저장되었습니다."
        case (.damaged, .ko): "열 수 없음: 이 대화의 저장된 사본이 손상되었습니다."
        case (.newer, .zhHans): "无法打开：此对话由其他版本的App保存。"
        case (.damaged, .zhHans): "无法打开：此对话的已保存副本已损坏。"
        }
    }

    private static func megabytes(_ bytes: Int) -> Int {
        bytes / (1024 * 1024)
    }
}
