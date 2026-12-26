import Foundation

/// Copy for turning the questions about a line's warnings off and on: dialogs, chips and «Avisos de comandos».
public enum CommandWarningText {
    public static let silencedSymbol = "bell.slash"

    // MARK: Dialogs

    public static var writeAndSilence: String {
        AppLanguage.current.pick(es: "Escribir y no volver a preguntar", en: "Type and Don't Ask Again",
                                 ko: "입력하고 다시 묻지 않기", zh: "输入且不再询问")
    }
    public static var typeAndSilence: String {
        AppLanguage.current.pick(es: "Teclear y no volver a preguntar", en: "Type and Don't Ask Again",
                                 ko: "입력하고 다시 묻지 않기", zh: "输入且不再询问")
    }
    public static var copyAndSilence: String {
        AppLanguage.current.pick(es: "Copiar y no volver a preguntar", en: "Copy and Don't Ask Again",
                                 ko: "복사하고 다시 묻지 않기", zh: "拷贝且不再询问")
    }

    static func silencingNote(_ kinds: [RiskyRule]) -> String {
        let titles = RiskyRule.joinedTitles(kinds)
        return AppLanguage.current.pick(
            es: "Si eliges no volver a preguntar, la app dejará de hacerlo por: \(titles). Puedes volver a activarlo "
                + "en «Avisos de comandos», dentro de «Añadir al chat».",
            en: "If you choose not to be asked again, the app stops asking about: \(titles). You can turn it back on "
                + "in “Command Warnings”, inside “Add to Chat”.",
            ko: "다시 묻지 않기를 선택하면 앱이 다음 경고에 대해 더 이상 묻지 않습니다: \(titles). ‘대화에 추가’의 ‘명령어 경고’에서 다시 켤 수 있습니다.",
            zh: "如果选择不再询问，App将不再询问以下警告：\(titles)。你可以在“添加到对话”的“命令警告”中重新打开。")
    }

    static var silencedHeading: String {
        AppLanguage.current.pick(es: "Avisos que no preguntan:", en: "Warnings that do not ask:",
                                 ko: "묻지 않는 경고:", zh: "不询问的警告：")
    }

    // MARK: Chip

    /// VoiceOver does not read the crossed bell.
    public static func silencedChipAccessibility(_ kind: RiskyRule) -> String {
        let title = kind.title
        return AppLanguage.current.pick(es: "\(title), aviso que no pregunta",
                                        en: "\(title), warning that does not ask",
                                        ko: "\(title), 묻지 않는 경고", zh: "\(title)，不询问的警告")
    }

    // MARK: «Avisos de comandos»

    public static var pageTitle: String {
        AppLanguage.current.pick(es: "Avisos de comandos", en: "Command Warnings", ko: "명령어 경고", zh: "命令警告")
    }

    /// Under the row in «Configuración».
    public static func summary(_ preferences: WarningPreferences) -> String {
        let language = AppLanguage.current
        let count = preferences.silencedKinds.count
        if count == 0 {
            return language.pick(es: "Preguntan todos", en: "All of them ask", ko: "모두 물어봄", zh: "全部询问")
        }
        if preferences.silencesEveryKind {
            return language.pick(es: "No pregunta ninguno", en: "None of them asks", ko: "모두 묻지 않음", zh: "全部不询问")
        }
        return language.pick(es: count == 1 ? "1 tipo no pregunta" : "\(count) tipos no preguntan",
                             en: count == 1 ? "1 kind does not ask" : "\(count) kinds do not ask",
                             ko: "\(count)개 유형은 묻지 않음", zh: "\(count)种不询问")
    }

    public static var askAboutAll: String {
        AppLanguage.current.pick(es: "Preguntar por todos", en: "Ask About All", ko: "모두 묻기", zh: "全部询问")
    }
    public static var askAboutNone: String {
        AppLanguage.current.pick(es: "No preguntar por ninguno", en: "Ask About None", ko: "모두 묻지 않기",
                                 zh: "全部不询问")
    }

    public static var askAboutNoneTitle: String {
        AppLanguage.current.pick(es: "¿No preguntar por ningún aviso?", en: "Turn Off Questions for All Warnings?",
                                 ko: "모든 경고에 대해 묻지 않겠습니까?", zh: "要对所有警告都不再询问吗？")
    }
    public static var askAboutNoneMessage: String {
        AppLanguage.current.pick(
            es: "La app enviará o copiará sin preguntar las órdenes con avisos, también las más peligrosas: rm -rf, "
                + "sudo y formatear discos. Los avisos que añada una versión posterior sí preguntarán.",
            en: "The app will send or copy commands with warnings without asking, including the most dangerous ones: "
                + "rm -rf, sudo and formatting disks. Warnings added by a later version will ask.",
            ko: "앱이 경고가 있는 명령어를 묻지 않고 보내거나 복사합니다. rm -rf, sudo, 디스크 포맷처럼 가장 위험한 명령어도 포함됩니다. 이후 버전에서 추가되는 경고는 물어봅니다.",
            zh: "App将不经询问直接发送或拷贝有警告的命令，包括最危险的命令：rm -rf、sudo和格式化磁盘。以后版本新增的警告仍会询问。")
    }

    public static var toggleHint: String {
        AppLanguage.current.pick(es: "Activado, la app pregunta antes de enviar o copiar una orden con este aviso.",
                                 en: "When on, the app asks before it sends or copies a command with this warning.",
                                 ko: "켜면 이 경고가 있는 명령어를 보내거나 복사하기 전에 앱이 물어봅니다.",
                                 zh: "打开后，App会在发送或拷贝带有此警告的命令前询问。")
    }

    public static var footer: String {
        let (sends, installs) = (EgressRule.upload.title, EgressRule.packageInstall.title)
        let (administrator, piped) = (RiskyRule.sudo.title, RiskyRule.pipeToShell.title)
        return AppLanguage.current.pick(
            es: "Con un aviso activado, la app pregunta antes de enviar o copiar una orden que lo tenga. Si lo "
                + "desactivas, la orden y su aviso se siguen viendo en el chat antes de enviarla, y nada pulsa Enter "
                + "en el ordenador. La app sigue preguntando por las órdenes de respuestas con resultados web y por "
                + "las que tienen un aviso que no está en esta lista, como «\(sends)» o «\(installs)». Si desactivas "
                + "«\(administrator)» o «\(piped)», puede no preguntar al instalar software con ellos. Este ajuste es "
                + "solo de este iPhone.",
            en: "With a warning on, the app asks before it sends or copies a command that has it. If you turn it off, "
                + "the command and its warning are still shown in the chat before it is sent, and nothing presses "
                + "Return on the computer. The app still asks about commands from replies with web results and about "
                + "those with a warning that is not on this list, such as “\(sends)” or “\(installs)”. If you turn off "
                + "“\(administrator)” or “\(piped)”, it may not ask when they are used to install software. This "
                + "setting is only for this iPhone.",
            ko: """
                경고를 켜면 그 경고가 있는 명령어를 보내거나 복사하기 전에 앱이 물어봅니다. 꺼도 보내기 전에 명령어와 경고가 대화에 계속 표시되며, 컴퓨터에서 Return 키를 \
                대신 누르지 않습니다. 웹 검색 결과를 사용한 답변의 명령어와 ‘\(sends)’ 또는 ‘\(installs)’처럼 이 목록에 없는 경고가 있는 명령어에 대해서는 계속 \
                물어봅니다. ‘\(administrator)’ 또는 ‘\(piped)’ 경고를 끄면 이를 사용하여 소프트웨어를 설치할 때 묻지 않을 수 있습니다. 이 설정은 이 iPhone에만 \
                적용됩니다.
                """,
            zh: """
                打开某个警告后，App会在发送或拷贝带有该警告的命令前询问。关闭后，发送前对话中仍会显示命令及其警告，也不会在电脑上按下Return键。对于来自含网页搜索结果的回答的命令，\
                以及带有此列表之外的警告（如“\(sends)”或“\(installs)”）的命令，App仍会询问。如果关闭“\(administrator)”或“\(piped)”，\
                使用它们安装软件时App可能不会询问。此设置仅适用于此iPhone。
                """)
    }
}
