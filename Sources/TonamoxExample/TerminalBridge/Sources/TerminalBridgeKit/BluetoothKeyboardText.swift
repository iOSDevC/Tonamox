import Foundation

/// Copy of TonamoxTerminal's «Teclado Bluetooth» screen. The diagnostics log is not here: it stays Spanish.
public enum BluetoothKeyboardText {
    public static var focusWarning: String {
        AppLanguage.current.pick(
            es: "El texto se escribe en la ventana que tenga el foco en el ordenador. Nunca se pulsa Enter: revisa la "
                + "orden allí y pulsa Enter tú. El teléfono no ve la salida.",
            en: "The text is typed into whichever window has the focus on the computer. Enter is never pressed: "
                + "check the command there and press Enter yourself. The phone does not see the output.")
    }

    public static var layoutWarning: String {
        AppLanguage.current.pick(
            es: "Si la distribución no coincide con la del ordenador saldrán otros caracteres; no uses las variantes "
                + "«Internacional». En Terminal de macOS, desactiva «Usar Opción como tecla Meta». No toques el "
                + "teclado del ordenador mientras se teclea: sus teclas Control o Comando se combinarían con las de "
                + "Tonamox.",
            en: "If the layout does not match the computer's, other characters will come out; do not use the "
                + "“International” variants. In macOS Terminal, turn off “Use Option as Meta key”. Do not touch the "
                + "computer's keyboard while typing: its Control or Command keys would combine with Tonamox's.")
    }

    public static var probeFooter: String {
        AppLanguage.current.pick(
            es: "Abre un editor de texto en el ordenador, pulsa Probar y compara carácter por carácter. No pulses "
                + "Enter.",
            en: "Open a text editor on the computer, tap Test and compare character by character. Do not press "
                + "Enter.")
    }

    public static var pairing: String {
        let name = HIDKeyboardDescriptor.deviceName
        return AppLanguage.current.pick(
            es: "En el ordenador abre los ajustes de Bluetooth y conecta «" + name + "».",
            en: "On the computer, open the Bluetooth settings and connect “" + name + "”.")
    }

    /// The variant names as each OS shows them in that language (macOS: AppleKeyboardLayouts, macOS 27.2).
    public static var unsupportedVariants: String {
        AppLanguage.current.pick(
            es: "No compatibles: «Estados Unidos-Internacional» de Windows, us(intl) y us(altgr-intl) de Linux, «ABC "
                + "- Extendido» y «EE. UU. Internacional - PC» de macOS.",
            en: "Not supported: Windows “United States-International”, Linux us(intl) and us(altgr-intl), macOS "
                + "“ABC – Extended” and “U.S. International – PC”.")
    }

    /// The footer of the computer section.
    public static func inputSourceFooter(_ layout: HostKeyboardLayout) -> String {
        let language = AppLanguage.current
        let source = layout.hostInputSource
        // Names that list alternatives carry their own quotes; wrapping them again nests the marks.
        let shown = source.contains("“") || source.contains("«") ? source : language.quoted(source)
        return language.pick(es: "En el ordenador elige la fuente de entrada ",
                             en: "On the computer, choose the input source ")
            + shown + ". " + unsupportedVariants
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
        case (.poweredOff, .es): "Bluetooth está desactivado en el iPhone."
        case (.poweredOff, .en): "Bluetooth is off on the iPhone."
        case (.unauthorized, .es):
            "Tonamox Remote no tiene permiso para usar Bluetooth (Ajustes > Privacidad > Bluetooth)."
        case (.unauthorized, .en):
            "Tonamox Remote does not have permission to use Bluetooth (Settings > Privacy & Security > Bluetooth)."
        case (.unsupported, .es): "Este dispositivo no permite usar Bluetooth como teclado."
        case (.unsupported, .en): "This device does not allow using Bluetooth as a keyboard."
        case (.resetting, .es): "Bluetooth se está reiniciando."
        case (.resetting, .en): "Bluetooth is restarting."
        case (.notReady, .es): "Bluetooth aún no está listo."
        case (.notReady, .en): "Bluetooth is not ready yet."
        case (.unknown, .es): "Estado de Bluetooth desconocido."
        case (.unknown, .en): "Unknown Bluetooth state."
        }
    }

    /// `isOn` nil: the computer has not reported its LEDs yet.
    public static func capsLock(isOn: Bool?) -> String {
        switch (isOn, AppLanguage.current) {
        case (nil, .es): "desconocido (el ordenador aún no lo ha comunicado)"
        case (nil, .en): "unknown (the computer has not reported it yet)"
        case (true, .es): "activado"
        case (true, .en): "on"
        case (false, .es): "desactivado"
        case (false, .en): "off"
        }
    }

    public static func connection(subscribers: Int, isAdvertising: Bool, isActive: Bool) -> String {
        let language = AppLanguage.current
        if subscribers == 1 { return language.pick(es: "Ordenador conectado", en: "Computer connected") }
        if subscribers > 1 {
            return language.pick(es: "\(subscribers) ordenadores conectados", en: "\(subscribers) computers connected")
        }
        if isAdvertising {
            let name = HIDKeyboardDescriptor.deviceName
            return language.pick(es: "Anunciando como «\(name)». Esperando conexión",
                                 en: "Advertising as “\(name)”. Waiting for a connection")
        }
        return isActive
            ? language.pick(es: "Esperando conexión", en: "Waiting for a connection")
            : language.pick(es: "Desactivado", en: "Off")
    }

    public static var notStarted: String { AppLanguage.current.pick(es: "sin iniciar", en: "not started") }

    public enum RefusalReason: Hashable, Sendable {
        case keyNotReleased
        case noKeyboardReport
        case notSubscribed
    }

    public static func refusal(_ reason: RefusalReason) -> String {
        switch (reason, AppLanguage.current) {
        case (.keyNotReleased, .es): "La última tecla aún no se ha liberado en el ordenador; espera un momento."
        case (.keyNotReleased, .en): "The last key has not been released on the computer yet; wait a moment."
        case (.noKeyboardReport, .es): "No hay informe de teclado: el servicio HID no está publicado."
        case (.noKeyboardReport, .en): "There is no keyboard report: the HID service is not published."
        case (.notSubscribed, .es): "El ordenador no está suscrito al informe de teclado de este modo."
        case (.notSubscribed, .en): "The computer is not subscribed to the keyboard report of this mode."
        }
    }

    /// Appended to every refusal.
    public static var nothingSent: String {
        AppLanguage.current.pick(es: KeyboardTypingRefusal.nothingSent, en: "Nothing was sent.")
    }

    public static var probeTyping: String {
        AppLanguage.current.pick(es: "Tecleando la prueba…", en: "Typing the test…")
    }

    public static func probeProgress(sent: Int, total: Int) -> String {
        probeTyping + " \(sent)/\(total)"
    }

    public static func probeTyped(layoutTitle: String) -> String {
        AppLanguage.current.pick(
            es: "Prueba tecleada (\(layoutTitle)). Compárala carácter por carácter; no pulses Enter.",
            en: "Test typed (\(layoutTitle)). Compare it character by character; do not press Enter.")
    }

    public enum Service: Hashable, Sendable {
        case battery
        case deviceInformation
        case hid
    }

    /// A GATT service row: its name and 16-bit UUID.
    public static func service(_ service: Service) -> String {
        let language = AppLanguage.current
        return switch service {
        case .battery:
            language.pick(es: "Batería ", en: "Battery ")
                + HIDGATTIdentifier.shortUUIDString(HIDGATTIdentifier.batteryService)
        case .deviceInformation:
            language.pick(es: "Información del dispositivo ", en: "Device Information ")
                + HIDGATTIdentifier.shortUUIDString(HIDGATTIdentifier.deviceInformationService)
        case .hid: "HID " + HIDGATTIdentifier.shortUUIDString(HIDGATTIdentifier.hidService)
        }
    }

    /// `acceptedWithFullUUID`: true for the 128-bit form, false for the 16-bit one; nil when not accepted.
    public static func serviceState(acceptedWithFullUUID: Bool?, failed: Bool) -> String {
        let language = AppLanguage.current
        if let full = acceptedWithFullUUID {
            let form = full ? language.pick(es: "UUID de 128 bits", en: "128-bit UUID")
                : language.pick(es: "UUID de 16 bits", en: "16-bit UUID")
            return language.pick(es: "aceptado con ", en: "accepted with ") + form
        }
        return failed
            ? language.pick(es: "rechazado", en: "rejected")
            : language.pick(es: "sin publicar", en: "not published")
    }
}
