import Foundation

/// Copy of TonamoxTerminal's «Teclado Bluetooth» screen. The diagnostics log is not here: it stays Spanish.
public enum BluetoothKeyboardText {
    public static var focusWarning: String {
        AppLanguage.current.pick(
            es: "El texto se escribe en la ventana que tenga el foco en el ordenador. Nunca se pulsa Enter: revisa la "
                + "orden allí y pulsa Enter tú. El teléfono no ve la salida.",
            en: "The text is typed into whichever window has the focus on the computer. Enter is never pressed: "
                + "check the command there and press Enter yourself. The phone does not see the output.",
            ko: """
                텍스트는 컴퓨터에서 초점이 있는 윈도우에 입력됩니다. Return 키는 절대 누르지 않습니다. 컴퓨터에서 명령어를 확인한 후 직접 \
                Return 키를 누르십시오. iPhone은 출력을 볼 수 없습니다.
                """,
            zh: "文本会输入到电脑上当前获得焦点的窗口中。App绝不会按下Return键：请在电脑上检查命令，然后自行按下Return键。iPhone看不到输出。")
    }

    public static var layoutWarning: String {
        AppLanguage.current.pick(
            es: "Si la distribución no coincide con la del ordenador saldrán otros caracteres; no uses las variantes "
                + "«Internacional». En Terminal de macOS, desactiva «Usar Opción como tecla Meta». No toques el "
                + "teclado del ordenador mientras se teclea: sus teclas Control o Comando se combinarían con las de "
                + "Tonamox.",
            en: "If the layout does not match the computer's, other characters will come out; do not use the "
                + "“International” variants. In macOS Terminal, turn off “Use Option as Meta key”. Do not touch the "
                + "computer's keyboard while typing: its Control or Command keys would combine with Tonamox's.",
            ko: """
                키보드 레이아웃이 컴퓨터의 레이아웃과 일치하지 않으면 다른 문자가 입력됩니다. ‘다국어(International)’ 변형은 사용하지 \
                마십시오. macOS의 터미널에서 ‘Option을 Meta 키로 사용’ 설정을 끄십시오. 입력하는 동안 컴퓨터의 키보드를 건드리지 \
                마십시오. 컴퓨터의 Control 또는 Command 키가 Tonamox의 키 입력과 결합됩니다.
                """,
            zh: """
                如果键盘布局与电脑的键盘布局不一致，会输入其他字符；请勿使用“国际”变体。在macOS的“终端”中，请关闭“将Option键用作Meta键”。\
                输入期间请勿触碰电脑的键盘：其Control键或Command键会与Tonamox的按键组合在一起。
                """)
    }

    public static var probeFooter: String {
        AppLanguage.current.pick(
            es: "Abre un editor de texto en el ordenador, pulsa Probar y compara carácter por carácter. No pulses "
                + "Enter.",
            en: "Open a text editor on the computer, tap Test and compare character by character. Do not press "
                + "Enter.",
            ko: "컴퓨터에서 텍스트 편집기를 열고 ‘테스트’를 탭한 후 문자를 하나씩 비교하십시오. Return 키를 누르지 마십시오.",
            zh: "请在电脑上打开文本编辑器，轻点“测试”，然后逐个字符进行比较。请勿按下Return键。")
    }

    public static var pairing: String {
        let name = HIDKeyboardDescriptor.deviceName
        return AppLanguage.current.pick(
            es: "En el ordenador abre los ajustes de Bluetooth y conecta «\(name)».",
            en: "On the computer, open the Bluetooth settings and connect “\(name)”.",
            ko: "컴퓨터에서 Bluetooth 설정을 열고 ‘\(name)’ 기기에 연결하십시오.",
            zh: "请在电脑上打开蓝牙设置，然后连接“\(name)”。")
    }

    /// The variant names as each OS shows them in that language (macOS: AppleKeyboardLayouts, macOS 27.2). Windows'
    /// Korean and Chinese names are not known here, so its English one stays.
    public static var unsupportedVariants: String {
        AppLanguage.current.pick(
            es: "No compatibles: «Estados Unidos-Internacional» de Windows, us(intl) y us(altgr-intl) de Linux, «ABC "
                + "- Extendido» y «EE. UU. Internacional - PC» de macOS.",
            en: "Not supported: Windows “United States-International”, Linux us(intl) and us(altgr-intl), macOS "
                + "“ABC – Extended” and “U.S. International – PC”.",
            ko: """
                지원되지 않음: Windows의 ‘United States-International’, Linux의 us(intl) 및 us(altgr-intl), macOS의 \
                ‘ABC – 확장’ 및 ‘U.S. 다국어 – PC’.
                """,
            zh: """
                不支持：Windows的“United States-International”、Linux的us(intl)和us(altgr-intl)，以及macOS的“ABC – 扩展”和\
                “美国国际 – PC”。
                """)
    }

    /// The footer of the computer section.
    public static func inputSourceFooter(_ layout: HostKeyboardLayout) -> String {
        let language = AppLanguage.current
        let source = layout.hostInputSource
        // Names that list alternatives carry their own quotes; wrapping them again nests the marks.
        let shown = source.contains { "“«‘".contains($0) } ? source : language.quoted(source)
        let choice = language.pick(es: "En el ordenador elige la fuente de entrada \(shown).",
                                   en: "On the computer, choose the input source \(shown).",
                                   ko: "컴퓨터에서 다음 입력 소스를 선택하십시오: \(shown).", zh: "请在电脑上选择输入法：\(shown)。")
        return language.sentences([choice, unsupportedVariants])
    }

    public enum BluetoothProblem: Hashable, Sendable {
        case keyboardServiceRejected
        case poweredOff
        case unauthorized
        case unsupported
        case resetting
        case notReady
        case unknown
    }

    public static func problem(_ problem: BluetoothProblem) -> String {
        switch (problem, AppLanguage.current) {
        case (.keyboardServiceRejected, .es): "iOS no aceptó el servicio de teclado (HID)."
        case (.keyboardServiceRejected, .en): "iOS did not accept the keyboard service (HID)."
        case (.keyboardServiceRejected, .ko): "iOS에서 키보드 서비스(HID)를 허용하지 않았습니다."
        case (.keyboardServiceRejected, .zhHans): "iOS未接受键盘服务（HID）。"
        case (.poweredOff, .es): "Bluetooth está desactivado en el iPhone."
        case (.poweredOff, .en): "Bluetooth is off on the iPhone."
        case (.poweredOff, .ko): "iPhone의 Bluetooth가 꺼져 있습니다."
        case (.poweredOff, .zhHans): "iPhone的蓝牙已关闭。"
        case (.unauthorized, .es):
            "Tonamox Remote no tiene permiso para usar Bluetooth (Ajustes > Privacidad > Bluetooth)."
        case (.unauthorized, .en):
            "Tonamox Remote does not have permission to use Bluetooth (Settings > Privacy & Security > Bluetooth)."
        case (.unauthorized, .ko):
            "Tonamox Remote에 Bluetooth 사용 권한이 없습니다(설정 > 개인정보 보호 및 보안 > Bluetooth)."
        case (.unauthorized, .zhHans): "Tonamox Remote没有使用蓝牙的权限（“设置”›“隐私与安全性”›“蓝牙”）。"
        case (.unsupported, .es): "Este dispositivo no permite usar Bluetooth como teclado."
        case (.unsupported, .en): "This device does not allow using Bluetooth as a keyboard."
        case (.unsupported, .ko): "이 기기에서는 Bluetooth를 키보드로 사용할 수 없습니다."
        case (.unsupported, .zhHans): "此设备不支持将蓝牙用作键盘。"
        case (.resetting, .es): "Bluetooth se está reiniciando."
        case (.resetting, .en): "Bluetooth is restarting."
        case (.resetting, .ko): "Bluetooth를 재시동하는 중입니다."
        case (.resetting, .zhHans): "蓝牙正在重新启动。"
        case (.notReady, .es): "Bluetooth aún no está listo."
        case (.notReady, .en): "Bluetooth is not ready yet."
        case (.notReady, .ko): "Bluetooth가 아직 준비되지 않았습니다."
        case (.notReady, .zhHans): "蓝牙尚未就绪。"
        case (.unknown, .es): "Estado de Bluetooth desconocido."
        case (.unknown, .en): "Unknown Bluetooth state."
        case (.unknown, .ko): "알 수 없는 Bluetooth 상태입니다."
        case (.unknown, .zhHans): "蓝牙状态未知。"
        }
    }

    /// `isOn` nil: the computer has not reported its LEDs yet.
    public static func capsLock(isOn: Bool?) -> String {
        switch (isOn, AppLanguage.current) {
        case (nil, .es): "desconocido (el ordenador aún no lo ha comunicado)"
        case (nil, .en): "unknown (the computer has not reported it yet)"
        case (nil, .ko): "알 수 없음(컴퓨터에서 아직 알리지 않음)"
        case (nil, .zhHans): "未知（电脑尚未报告）"
        case (true, .es): "activado"
        case (true, .en): "on"
        case (true, .ko): "켜짐"
        case (true, .zhHans): "已打开"
        case (false, .es): "desactivado"
        case (false, .en): "off"
        case (false, .ko): "꺼짐"
        case (false, .zhHans): "已关闭"
        }
    }

    public static func connection(subscribers: Int, isAdvertising: Bool, isActive: Bool) -> String {
        let language = AppLanguage.current
        if subscribers == 1 {
            return language.pick(es: "Ordenador conectado", en: "Computer connected", ko: "컴퓨터 연결됨", zh: "电脑已连接")
        }
        if subscribers > 1 {
            return language.pick(es: "\(subscribers) ordenadores conectados", en: "\(subscribers) computers connected",
                                 ko: "컴퓨터 \(subscribers)대 연결됨", zh: "已连接\(subscribers)台电脑")
        }
        if isAdvertising {
            let name = HIDKeyboardDescriptor.deviceName
            return language.pick(es: "Anunciando como «\(name)». Esperando conexión",
                                 en: "Advertising as “\(name)”. Waiting for a connection",
                                 ko: "‘\(name)’ 이름으로 알리는 중. 연결 대기 중", zh: "正在以“\(name)”的名称广播。正在等待连接")
        }
        return isActive
            ? language.pick(es: "Esperando conexión", en: "Waiting for a connection", ko: "연결 대기 중", zh: "正在等待连接")
            : language.pick(es: "Desactivado", en: "Off", ko: "꺼짐", zh: "已关闭")
    }

    public static var notStarted: String {
        AppLanguage.current.pick(es: "sin iniciar", en: "not started", ko: "시작 안 됨", zh: "未启动")
    }

    public enum RefusalReason: Hashable, Sendable {
        case keyNotReleased
        case noKeyboardReport
        case notSubscribed
    }

    public static func refusal(_ reason: RefusalReason) -> String {
        switch (reason, AppLanguage.current) {
        case (.keyNotReleased, .es): "La última tecla aún no se ha liberado en el ordenador; espera un momento."
        case (.keyNotReleased, .en): "The last key has not been released on the computer yet; wait a moment."
        case (.keyNotReleased, .ko): "컴퓨터에서 마지막 키가 아직 해제되지 않았습니다. 잠시 기다리십시오."
        case (.keyNotReleased, .zhHans): "上一个按键在电脑上尚未释放；请稍等片刻。"
        case (.noKeyboardReport, .es): "No hay informe de teclado: el servicio HID no está publicado."
        case (.noKeyboardReport, .en): "There is no keyboard report: the HID service is not published."
        case (.noKeyboardReport, .ko): "키보드 보고서가 없습니다. HID 서비스가 게시되지 않았습니다."
        case (.noKeyboardReport, .zhHans): "没有键盘报告：HID服务尚未发布。"
        case (.notSubscribed, .es): "El ordenador no está suscrito al informe de teclado de este modo."
        case (.notSubscribed, .en): "The computer is not subscribed to the keyboard report of this mode."
        case (.notSubscribed, .ko): "컴퓨터가 이 모드의 키보드 보고서를 구독하지 않았습니다."
        case (.notSubscribed, .zhHans): "电脑未订阅此模式的键盘报告。"
        }
    }

    /// Appended to every refusal.
    public static var nothingSent: String { KeyboardTypingRefusal.nothingSentNote }

    public static var probeTyping: String {
        AppLanguage.current.pick(es: "Tecleando la prueba…", en: "Typing the test…", ko: "테스트를 입력하는 중…",
                                 zh: "正在输入测试内容…")
    }

    public static func probeProgress(sent: Int, total: Int) -> String {
        AppLanguage.current.pick(es: "Tecleando la prueba… \(sent)/\(total)", en: "Typing the test… \(sent)/\(total)",
                                 ko: "테스트를 입력하는 중(\(sent)/\(total))…", zh: "正在输入测试内容（\(sent)/\(total)）…")
    }

    public static func probeTyped(layoutTitle: String) -> String {
        AppLanguage.current.pick(
            es: "Prueba tecleada (\(layoutTitle)). Compárala carácter por carácter; no pulses Enter.",
            en: "Test typed (\(layoutTitle)). Compare it character by character; do not press Enter.",
            ko: "테스트를 입력했습니다(\(layoutTitle)). 문자를 하나씩 비교하십시오. Return 키를 누르지 마십시오.",
            zh: "已输入测试内容（\(layoutTitle)）。请逐个字符进行比较；请勿按下Return键。")
    }

    public enum Service: Hashable, Sendable {
        case battery
        case deviceInformation
        case hid
    }

    /// A GATT service row: its name and 16-bit UUID.
    public static func service(_ service: Service) -> String {
        let language = AppLanguage.current
        switch service {
        case .battery:
            let uuid = HIDGATTIdentifier.shortUUIDString(HIDGATTIdentifier.batteryService)
            return language.pick(es: "Batería \(uuid)", en: "Battery \(uuid)", ko: "배터리 \(uuid)", zh: "电池（\(uuid)）")
        case .deviceInformation:
            let uuid = HIDGATTIdentifier.shortUUIDString(HIDGATTIdentifier.deviceInformationService)
            return language.pick(es: "Información del dispositivo \(uuid)", en: "Device Information \(uuid)",
                                 ko: "기기 정보 \(uuid)", zh: "设备信息（\(uuid)）")
        case .hid: return "HID " + HIDGATTIdentifier.shortUUIDString(HIDGATTIdentifier.hidService)
        }
    }

    /// `acceptedWithFullUUID`: true for the 128-bit form, false for the 16-bit one; nil when not accepted.
    public static func serviceState(acceptedWithFullUUID: Bool?, failed: Bool) -> String {
        let language = AppLanguage.current
        if let full = acceptedWithFullUUID {
            let bits = full ? 128 : 16
            return language.pick(es: "aceptado con UUID de \(bits) bits", en: "accepted with \(bits)-bit UUID",
                                 ko: "\(bits)비트 UUID로 수락됨", zh: "已接受（\(bits)位UUID）")
        }
        return failed
            ? language.pick(es: "rechazado", en: "rejected", ko: "거부됨", zh: "已拒绝")
            : language.pick(es: "sin publicar", en: "not published", ko: "게시되지 않음", zh: "未发布")
    }
}
