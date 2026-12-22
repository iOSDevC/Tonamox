import Foundation

/// Copy of the side drawer, the saved history and the temporary chat, in ``AppLanguage/current``.
public enum TerminalHistoryText {
    public static var drawerTitle: String { AppLanguage.current.pick(es: "Conversaciones", en: "Conversations") }
    public static var openDrawer: String { AppLanguage.current.pick(es: "Abrir menú", en: "Open Menu") }
    public static let openDrawerSymbol = "line.3.horizontal"
    public static var closeDrawer: String { AppLanguage.current.pick(es: "Cerrar menú", en: "Close Menu") }

    public static var newConversation: String {
        AppLanguage.current.pick(es: "Nueva conversación", en: "New Conversation")
    }
    public static let newConversationSymbol = "square.and.pencil"
    public static var temporaryConversation: String {
        AppLanguage.current.pick(es: "Conversación temporal", en: "Temporary Conversation")
    }
    public static let temporarySymbol = "eye.slash"
    public static var untitled: String {
        AppLanguage.current.pick(es: "Conversación sin título", en: "Untitled Conversation")
    }

    public static var today: String { AppLanguage.current.pick(es: "Hoy", en: "Today") }
    public static var yesterday: String { AppLanguage.current.pick(es: "Ayer", en: "Yesterday") }
    public static var older: String { AppLanguage.current.pick(es: "Anteriores", en: "Earlier") }
    public static var empty: String {
        AppLanguage.current.pick(es: "Aún no hay conversaciones guardadas.", en: "No saved conversations yet.")
    }

    public static var temporaryBanner: String {
        AppLanguage.current.pick(
            es: "Temporal: no se guarda en este dispositivo. Las órdenes que envías al Mac (también las copiadas) y "
                + "los proveedores remotos siguen sus propias reglas de retención.",
            en: "Temporary: not saved on this device. Commands you send to the Mac (copied ones too) and remote "
                + "providers follow their own retention rules.")
    }
    public static var singleTurnNote: String {
        AppLanguage.current.pick(es: "Cada mensaje se envía solo", en: "Each message is sent on its own")
    }
    public static var imageNotSaved: String {
        AppLanguage.current.pick(es: "[imagen no guardada]", en: "[image not saved]")
    }
    public static var switchBlocked: String {
        AppLanguage.current.pick(
            es: "Espera a que termine la respuesta o la batería para cambiar de conversación.",
            en: "Wait for the reply or the battery to finish before switching conversations.")
    }
    public static var imageInTemporary: String {
        AppLanguage.current.pick(es: "Las conversaciones temporales no admiten imágenes.",
                                 en: "Temporary conversations do not support images.")
    }
    public static var privacyCoverMessage: String {
        AppLanguage.current.pick(es: "El contenido de una conversación temporal se oculta fuera de la app.",
                                 en: "A temporary conversation's content is hidden outside the app.")
    }
    /// Spoken after the row title of the open conversation.
    public static var currentConversation: String { AppLanguage.current.pick(es: "Abierta", en: "Open") }

    public static var deleteOne: String {
        AppLanguage.current.pick(es: "Borrar conversación", en: "Delete Conversation")
    }
    public static let deleteOneSymbol = "trash"
    public static var deleteOneMessage: String {
        AppLanguage.current.pick(es: "Se borra de este iPhone. No se puede deshacer.",
                                 en: "It is deleted from this iPhone. This cannot be undone.")
    }
    public static var deleteAll: String {
        AppLanguage.current.pick(es: "Historial: borrar todo", en: "History: Delete All")
    }
    public static var deleteAllTitle: String {
        AppLanguage.current.pick(es: "¿Borrar todo el historial?", en: "Delete the whole history?")
    }
    public static var cancel: String { AppLanguage.current.pick(es: "Cancelar", en: "Cancel") }
    public static var delete: String { AppLanguage.current.pick(es: "Borrar", en: "Delete") }

    public static func deleteOneTitle(_ title: String) -> String {
        AppLanguage.current.pick(es: "¿Borrar «" + title + "»?", en: "Delete “" + title + "”?")
    }

    /// Names the files this build cannot read, because «Borrar todo» deletes them too.
    public static func deleteAllMessage(saved: Int, unreadable: Int) -> String {
        let language = AppLanguage.current
        var parts: [String] = []
        if saved > 0 {
            parts.append(language.pick(es: deleted(saved) + conversations(saved) + " de este iPhone.",
                                       en: conversations(saved) + deletedEN(saved) + " from this iPhone."))
        }
        if unreadable > 0 {
            switch language {
            case .es:
                let files = unreadableFiles(unreadable) + " que esta versión de la app no puede abrir."
                parts.append(saved > 0 ? "También " + files : deleted(unreadable) + files)
            case .en:
                let files = unreadableFiles(unreadable) + " this version of the app cannot open"
                parts.append(files + deletedEN(unreadable) + (saved > 0 ? " too." : "."))
            }
        }
        parts.append(language.pick(es: "No se puede deshacer.", en: "This cannot be undone."))
        return parts.joined(separator: " ")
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
        }
    }

    public static func blocked(_ reason: HistoryBlockReason) -> String {
        switch AppLanguage.current {
        case .es: blockedES(reason)
        case .en: blockedEN(reason)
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

    public static func openFailed(_ reason: HistoryUnreadableReason) -> String {
        switch (reason, AppLanguage.current) {
        case (.newer, .es): "No se pudo abrir: esta conversación se guardó con otra versión de la app."
        case (.damaged, .es): "No se pudo abrir: la copia guardada de esta conversación está dañada."
        case (.newer, .en): "Could not open: this conversation was saved with another version of the app."
        case (.damaged, .en): "Could not open: the saved copy of this conversation is damaged."
        }
    }

    private static func conversations(_ count: Int) -> String {
        switch (AppLanguage.current, count == 1) {
        case (.es, true): "1 conversación"
        case (.es, false): "\(count) conversaciones"
        case (.en, true): "1 conversation"
        case (.en, false): "\(count) conversations"
        }
    }

    private static func unreadableFiles(_ count: Int) -> String {
        switch (AppLanguage.current, count == 1) {
        case (.es, true): "1 archivo"
        case (.es, false): "\(count) archivos"
        case (.en, true): "1 file"
        case (.en, false): "\(count) files"
        }
    }

    private static func megabytes(_ bytes: Int) -> Int {
        bytes / (1024 * 1024)
    }
}
