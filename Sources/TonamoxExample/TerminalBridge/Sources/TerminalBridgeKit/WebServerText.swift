import Foundation

// Pure parts of TonamoxTerminal's "Servidor web" screen. The app maps the SDK's types onto these, so this package
// never imports the SDK.

/// Why a typed port was refused.
public enum WebServerPortRefusal: Error, Hashable, Sendable {
    case empty
    case notANumber
    case outOfRange

    public var message: String {
        let low = WebServerPort.range.lowerBound
        let high = WebServerPort.range.upperBound
        return switch (self, AppLanguage.current) {
        case (.empty, .es): "Escribe un número de puerto, por ejemplo \(WebServerPort.defaultPort)."
        case (.empty, .en): "Type a port number, for example \(WebServerPort.defaultPort)."
        case (.empty, .ko): "포트 번호를 입력하십시오(예: \(WebServerPort.defaultPort))."
        case (.empty, .zhHans): "请输入端口号，例如\(WebServerPort.defaultPort)。"
        case (.notANumber, .es): "El puerto solo puede llevar cifras."
        case (.notANumber, .en): "The port can only contain digits."
        case (.notANumber, .ko): "포트에는 숫자만 사용할 수 있습니다."
        case (.notANumber, .zhHans): "端口只能包含数字。"
        case (.outOfRange, .es): "Usa un puerto entre \(low) y \(high)."
        case (.outOfRange, .en): "Use a port between \(low) and \(high)."
        case (.outOfRange, .ko): "\(low)에서 \(high) 사이의 포트를 사용하십시오."
        case (.outOfRange, .zhHans): "请使用\(low)到\(high)之间的端口。"
        }
    }
}

public enum WebServerPort {
    public static let defaultPort: UInt16 = 47830
    /// Below 1024 are the well-known service ports; no reason to take one on a phone.
    public static let range: ClosedRange<UInt16> = 1024...65535

    public static func validate(_ text: String) -> Result<UInt16, WebServerPortRefusal> {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return .failure(.empty) }
        guard trimmed.unicodeScalars.allSatisfy({ ("0"..."9").contains($0) }) else { return .failure(.notANumber) }
        // Digits only, so a failed conversion means the value is larger than any port.
        guard trimmed.count <= 5, let value = UInt16(trimmed), range.contains(value) else {
            return .failure(.outOfRange)
        }
        return .success(value)
    }
}

/// What a network interface probably is (the SDK guesses it from the interface name).
public enum WebServerInterfaceKind: Hashable, Sendable {
    case wifi
    case personalHotspot
    case wired
    case other

    public var title: String {
        let language = AppLanguage.current
        return switch self {
        case .wifi: "Wi-Fi"
        case .personalHotspot: language.pick(es: "Punto de acceso personal", en: "Personal Hotspot",
                                             ko: "개인용 핫스팟", zh: "个人热点")
        case .wired: language.pick(es: "Cable (USB o Ethernet)", en: "Cable (USB or Ethernet)",
                                   ko: "유선(USB 또는 이더넷)", zh: "有线（USB或以太网）")
        case .other: language.pick(es: "Otra red local", en: "Other local network",
                                   ko: "기타 로컬 네트워크", zh: "其他本地网络")
        }
    }

    /// One row of the "where it listens" picker: plain name, address, and the system name for the curious.
    public func rowTitle(address: String, interfaceName: String) -> String {
        let latin = "\(title): \(address) (\(interfaceName))"
        return AppLanguage.current.pick(es: latin, en: latin, ko: "\(title): \(address)(\(interfaceName))",
                                        zh: "\(title)：\(address)（\(interfaceName)）")
    }

    /// Shown before starting on this network: no encryption, so the conversation is readable there.
    public var networkWarning: String {
        switch AppLanguage.current {
        case .es:
            let who = switch self {
            case .wifi: "cualquier equipo conectado a esta misma Wi-Fi"
            case .personalHotspot: "cualquier equipo conectado a tu punto de acceso personal"
            case .wired: "cualquier equipo conectado por este cable o red"
            case .other: "cualquier equipo de esta red"
            }
            return "Sin cifrado: \(who) puede leer y cambiar lo que viaja, la conversación y las claves incluidas. "
                + "Úsalo solo en una red en la que confíes."
        case .en:
            let who = switch self {
            case .wifi: "any device on this same Wi-Fi"
            case .personalHotspot: "any device connected to your Personal Hotspot"
            case .wired: "any device connected through this cable or network"
            case .other: "any device on this network"
            }
            return "No encryption: \(who) can read and change what travels, including the conversation and the "
                + "keys. Use it only on a network you trust."
        case .ko:
            let place = switch self {
            case .wifi: "이 Wi-Fi에 함께 연결된"
            case .personalHotspot: "사용자의 개인용 핫스팟에 연결된"
            case .wired: "이 케이블이나 네트워크로 연결된"
            case .other: "이 네트워크에 있는"
            }
            return """
                암호화되지 않음: \(place) 모든 기기가 대화와 키를 포함하여 전송되는 내용을 읽고 변경할 수 있습니다. \
                신뢰하는 네트워크에서만 사용하십시오.
                """
        case .zhHans:
            let place = switch self {
            case .wifi: "连接到同一Wi-Fi的"
            case .personalHotspot: "连接到你的个人热点的"
            case .wired: "通过此连接线或网络连接的"
            case .other: "此网络中的"
            }
            return "未加密：\(place)任何设备都可以读取和更改传输的内容，包括对话和密钥。请仅在你信任的网络上使用。"
        }
    }

    public static var peerLockExplanation: String {
        AppLanguage.current.pick(
            es: "Bloqueo de equipo: el primer ordenador que se empareje o use una clave pasa a ser el único que puede "
                + "conectarse. «Permitir otro equipo» deja entrar a uno más durante 2 minutos.",
            en: "Device lock: the first computer that pairs or uses a key becomes the only one that can connect. "
                + "“Allow Another Device” lets one more in for 2 minutes.",
            ko: """
                기기 잠금: 가장 먼저 페어링하거나 키를 사용한 컴퓨터만 연결할 수 있게 됩니다. ‘다른 기기 허용’을 사용하면 2분 동안 \
                기기 한 대가 추가로 연결할 수 있습니다.
                """,
            zh: "设备锁定：第一台完成配对或使用密钥的电脑将成为唯一可以连接的电脑。“允许其他设备”可在2分钟内再允许一台设备连接。")
    }
}

public enum WebServerSuspendReason: Hashable, Sendable {
    case appBackgrounded
    case interfaceLost(String)
    /// `minutes`: the server's idle shutdown.
    case idle(minutes: Int)

    /// Only a background pause reopens the port by itself; the others stay paused until "Detener".
    public var reopensByItself: Bool {
        if case .appBackgrounded = self { return true }
        return false
    }
}

public enum WebServerFailure: Hashable, Sendable {
    case portInUse(UInt16)
    case alreadyRunning
    case listener(String)
    case interfaceUnavailable(String)
}

/// The server's state with only plain values, for the Spanish text on screen.
public enum WebServerStatus: Hashable, Sendable {
    case stopped
    case starting
    case listening(url: String, observableByNetwork: Bool)
    case suspended(WebServerSuspendReason)
    case failed(WebServerFailure)

    public var title: String {
        let language = AppLanguage.current
        return switch self {
        case .stopped: language.pick(es: "Detenido", en: "Stopped", ko: "중단됨", zh: "已停止")
        case .starting: language.pick(es: "Arrancando…", en: "Starting…", ko: "시작하는 중…", zh: "正在启动…")
        case .listening: language.pick(es: "Escuchando", en: "Listening", ko: "수신 대기 중", zh: "正在监听")
        case .suspended: language.pick(es: "En pausa", en: "Paused", ko: "일시 정지됨", zh: "已暂停")
        case .failed: language.pick(es: "No pudo arrancar", en: "Could Not Start", ko: "시작할 수 없음", zh: "无法启动")
        }
    }

    public var detail: String {
        let language = AppLanguage.current
        return switch self {
        case .stopped:
            language.pick(
                es: "Nadie puede conectarse. El servidor solo arranca cuando tocas «Iniciar» y no vuelve a arrancar "
                    + "solo al abrir la app otra vez.",
                en: "Nobody can connect. The server only starts when you tap “Start” and does not start again by "
                    + "itself when you reopen the app.",
                ko: "아무도 연결할 수 없습니다. 서버는 ‘시작’을 탭할 때만 시작되며, 앱을 다시 열어도 저절로 다시 시작되지 않습니다.",
                zh: "任何人都无法连接。只有轻点“启动”时服务器才会启动，重新打开App时不会自动再次启动。")
        case .starting:
            language.pick(es: "Abriendo el puerto…", en: "Opening the port…", ko: "포트를 여는 중…", zh: "正在打开端口…")
        case .listening(_, let observable):
            observable
                ? language.pick(es: "Abre esta dirección en el navegador del otro equipo. La conexión no está cifrada.",
                                en: "Open this address in the other device's browser. The connection is not "
                                    + "encrypted.",
                                ko: "다른 기기의 브라우저에서 이 주소를 여십시오. 연결은 암호화되지 않습니다.",
                                zh: "请在其他设备的浏览器中打开此地址。连接未加密。")
                : language.pick(
                    es: "Solo este iPhone, o un ordenador conectado por cable con un reenvío a 127.0.0.1, puede abrir "
                        + "esta dirección.",
                    en: "Only this iPhone, or a computer connected by cable with a forward to 127.0.0.1, can open "
                        + "this address.",
                    ko: "이 iPhone이나, 케이블로 연결되고 127.0.0.1로 포트 포워딩이 설정된 컴퓨터만 이 주소를 열 수 있습니다.",
                    zh: "只有此iPhone，或通过连接线连接并设置了到127.0.0.1的端口转发的电脑，才能打开此地址。")
        case .suspended(let reason):
            Self.describe(reason)
        case .failed(let failure):
            Self.describe(failure)
        }
    }

    /// The state needs the user's attention (shown in orange or red).
    public var isProblem: Bool {
        switch self {
        case .suspended, .failed: true
        case .stopped, .starting, .listening: false
        }
    }

    /// After a start that failed: only one cut off by the background ends in `.stopped`, whose text gives no reason.
    public var explainsFailedStart: Bool { self != .stopped }

    /// The toolbar indicator is on: the port is open or will reopen by itself on return to the foreground.
    public var isActive: Bool {
        switch self {
        case .listening, .starting: true
        case .suspended(let reason): reason.reopensByItself
        case .stopped, .failed: false
        }
    }

    public static func describe(_ reason: WebServerSuspendReason) -> String {
        switch (reason, AppLanguage.current) {
        case (.appBackgrounded, .es):
            "La app pasó a segundo plano: el puerto se cerró y se volverá a abrir al volver a la app."
        case (.appBackgrounded, .en):
            "The app went to the background: the port closed and will reopen when you return to the app."
        case (.appBackgrounded, .ko):
            "앱이 백그라운드로 전환되어 포트가 닫혔습니다. 앱으로 돌아오면 다시 열립니다."
        case (.appBackgrounded, .zhHans):
            "App已进入后台：端口已关闭，返回App时会重新打开。"
        case (.interfaceLost(let name), .es):
            "La red elegida (\(name)) cambió de dirección o desapareció. Detén el servidor y elige la red de nuevo."
        case (.interfaceLost(let name), .en):
            "The chosen network (\(name)) changed its address or disappeared. Stop the server and choose the network "
                + "again."
        case (.interfaceLost(let name), .ko):
            "선택한 네트워크(\(name))의 주소가 변경되었거나 네트워크가 사라졌습니다. 서버를 중단하고 네트워크를 다시 선택하십시오."
        case (.interfaceLost(let name), .zhHans):
            "所选网络（\(name)）的地址已更改，或网络已消失。请停止服务器，然后重新选择网络。"
        case (.idle(let minutes), .es):
            "Se pausó tras \(minutes) \(minutes == 1 ? "minuto" : "minutos") sin uso en la red. Detén el servidor y "
                + "vuelve a iniciarlo para seguir."
        case (.idle(let minutes), .en):
            "Paused after \(minutes) \(minutes == 1 ? "minute" : "minutes") without network use. Stop the server and "
                + "start it again to continue."
        case (.idle(let minutes), .ko):
            "\(minutes)분 동안 네트워크 사용이 없어 일시 정지되었습니다. 계속하려면 서버를 중단한 후 다시 시작하십시오."
        case (.idle(let minutes), .zhHans):
            "网络连续\(minutes)分钟无活动，服务器已暂停。要继续，请停止服务器，然后重新启动。"
        }
    }

    public static func describe(_ failure: WebServerFailure) -> String {
        switch (failure, AppLanguage.current) {
        case (.portInUse(let port), .es):
            "Otra app ya usa el puerto \(port). Elige otro puerto y vuelve a iniciar."
        case (.portInUse(let port), .en):
            "Another app already uses port \(port). Choose another port and start again."
        case (.portInUse(let port), .ko):
            "다른 앱이 이미 \(port)번 포트를 사용하고 있습니다. 다른 포트를 선택한 후 다시 시작하십시오."
        case (.portInUse(let port), .zhHans):
            "其他App已在使用端口\(port)。请选择其他端口，然后重新启动。"
        case (.alreadyRunning, .es):
            "El servidor ya estaba en marcha."
        case (.alreadyRunning, .en):
            "The server was already running."
        case (.alreadyRunning, .ko):
            "서버가 이미 실행 중이었습니다."
        case (.alreadyRunning, .zhHans):
            "服务器此前已在运行。"
        case (.listener, .es):
            "El sistema no dejó abrir el puerto. Vuelve a intentarlo o elige otro puerto."
        case (.listener, .en):
            "The system did not allow opening the port. Try again or choose another port."
        case (.listener, .ko):
            "시스템에서 포트를 여는 것을 허용하지 않았습니다. 다시 시도하거나 다른 포트를 선택하십시오."
        case (.listener, .zhHans):
            "系统不允许打开端口。请重试或选择其他端口。"
        case (.interfaceUnavailable(let name), .es):
            "La red elegida (\(name)) ya no está disponible. Elige otra o usa «Solo este iPhone»."
        case (.interfaceUnavailable(let name), .en):
            "The chosen network (\(name)) is no longer available. Choose another or use “Only This iPhone”."
        case (.interfaceUnavailable(let name), .ko):
            """
            선택한 네트워크를 더 이상 사용할 수 없습니다(\(name)). 다른 네트워크를 선택하거나 \
            ‘이 iPhone 및 USB 케이블만’ 항목을 사용하십시오.
            """
        case (.interfaceUnavailable(let name), .zhHans):
            "所选网络（\(name)）已不可用。请选择其他网络，或使用“仅此iPhone和USB连接线”。"
        }
    }
}

/// «Mantener la pantalla encendida mientras sirve»: Auto-Lock backgrounds the app, and iOS closes the port there.
public enum WebServerScreenAwake {
    public static let defaultsKey = "webServer.keepsScreenAwake"
    public static let defaultEnabled = true

    public static var toggleTitle: String {
        AppLanguage.current.pick(es: "Mantener la pantalla encendida mientras sirve",
                                 en: "Keep the Screen On While Serving",
                                 ko: "서버가 실행되는 동안 화면을 켠 상태로 유지", zh: "服务器运行期间保持屏幕常亮")
    }

    public static var footer: String {
        AppLanguage.current.pick(
            es: "Evita que el bloqueo automático mande la app a segundo plano. Gasta más batería. Si sales de la app o "
                + "bloqueas el iPhone, el puerto se cierra igual.",
            en: "Keeps Auto-Lock from sending the app to the background. Uses more battery. If you leave the app or "
                + "lock the iPhone, the port closes anyway.",
            ko: """
                자동 잠금 때문에 앱이 백그라운드로 전환되는 것을 막습니다. 배터리를 더 많이 사용합니다. 이 설정을 켜도 앱에서 나가거나 \
                iPhone을 잠그면 포트가 닫힙니다.
                """,
            zh: "防止自动锁定使App进入后台，但会消耗更多电量。如果离开App或锁定iPhone，端口仍会关闭。")
    }

    /// A missing value is the default, so the toggle starts on.
    public static func isEnabled(stored: Bool?) -> Bool {
        stored ?? defaultEnabled
    }

    /// Held while the port is open or opening, with the toggle on and the app in front. A pause that needs
    /// «Detener», a failure or a stop releases it.
    public static func holdsScreen(status: WebServerStatus, enabled: Bool, inForeground: Bool) -> Bool {
        guard enabled, inForeground else { return false }
        switch status {
        case .starting, .listening: return true
        case .stopped, .suspended, .failed: return false
        }
    }
}

/// `m:ss` left in a countdown; never negative.
public enum WebServerCountdown {
    public static func secondsLeft(until deadline: Date, now: Date) -> Int {
        max(0, Int(deadline.timeIntervalSince(now).rounded(.up)))
    }

    public static func format(secondsLeft: Int) -> String {
        let seconds = max(0, secondsLeft)
        let rest = seconds % 60
        return "\(seconds / 60):" + (rest < 10 ? "0" : "") + "\(rest)"
    }
}

public enum APIKeyLabelRefusal: Error, Hashable, Sendable {
    case empty
    /// The text had Korean or Chinese letters and no Latin one.
    case unsupportedLetters

    public var message: String {
        let language = AppLanguage.current
        return switch self {
        case .empty:
            language.pick(es: "Escribe un nombre para la clave, por ejemplo «editor» o «Mac del trabajo».",
                          en: "Type a name for the key, for example “editor” or “work Mac”.",
                          ko: "키 이름을 입력하십시오(예: ‘editor’ 또는 ‘work Mac’).",
                          zh: "请输入密钥名称，例如“editor”或“work Mac”。")
        case .unsupportedLetters:
            language.pick(es: "El nombre solo admite letras latinas, cifras, espacios, «.», «_» y «-».",
                          en: "The name can only have Latin letters, digits, spaces, “.”, “_” and “-”.",
                          ko: "이름에는 로마자, 숫자, 공백, ‘.’, ‘_’, ‘-’만 사용할 수 있습니다.",
                          zh: "名称只能包含拉丁字母、数字、空格、“.”、“_”和“-”。")
        }
    }
}

/// A name for an API key: shown in lists and in the server's content-free activity log.
public enum APIKeyLabel {
    public static let maxLength = 40

    /// Accents folded, then only ASCII letters, digits, space, `.`, `_` and `-` kept, runs of spaces collapsed.
    public static func sanitize(_ text: String) -> Result<String, APIKeyLabelRefusal> {
        let folded = text.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "es"))
        var kept = String.UnicodeScalarView()
        var lastWasSpace = true
        for scalar in folded.unicodeScalars {
            if scalar == " " || scalar == "\t" {
                if !lastWasSpace { kept.append(" ") }
                lastWasSpace = true
            } else if isAllowed(scalar) {
                kept.append(scalar)
                lastWasSpace = false
            }
        }
        let label = String(String(kept).trimmingCharacters(in: .whitespaces).prefix(maxLength))
            .trimmingCharacters(in: .whitespaces)
        guard label.isEmpty else { return .success(label) }
        return .failure(text.unicodeScalars.contains(where: isKoreanOrChineseLetter) ? .unsupportedLetters : .empty)
    }

    private static func isKoreanOrChineseLetter(_ scalar: Unicode.Scalar) -> Bool {
        TextTokenEstimate.Script(scalar) != .other && scalar.properties.isAlphabetic
            && PastedOutputSanitizer.isKept(scalar)
    }

    private static func isAllowed(_ scalar: Unicode.Scalar) -> Bool {
        ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) || ("0"..."9").contains(scalar)
            || scalar == "." || scalar == "_" || scalar == "-"
    }
}

/// How to use a new API key from a Mac without putting it on a command line (where `ps` shows it).
public struct APIKeyInstructions: Hashable, Sendable {
    /// Writes the copied header line into a file only the user can read.
    public let saveLine: String
    /// Lists the models with the saved header.
    public let testLine: String
    /// The base URL an OpenAI-compatible client asks for.
    public let openAIBaseURL: String

    public static let headerFile = "~/.tonamox-key"

    /// `baseURL` is the server's `http://host:port`, without a trailing slash.
    public init(baseURL: String) {
        let base = baseURL.hasSuffix("/") ? String(baseURL.dropLast()) : baseURL
        saveLine = "(umask 077; pbpaste > \(Self.headerFile))"
        // `~` does not expand after `@`, so the curl line names the file through $HOME.
        testLine = "curl -sS -H @\"$HOME/.tonamox-key\" \(base)/v1/models"
        openAIBaseURL = base + "/v1"
    }
}

/// The id a served model gets in `/v1/models`: the server refuses `%` in a path, so only URL-safe ASCII.
public enum ServedModelName {
    public static let fallback = "modelo-local"
    public static let maxLength = 64

    public static func id(from title: String) -> String {
        let folded = title.folding(options: [.diacriticInsensitive, .widthInsensitive, .caseInsensitive],
                                   locale: Locale(identifier: "es"))
        var kept = String.UnicodeScalarView()
        var lastWasDash = true
        for scalar in folded.unicodeScalars {
            if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) || scalar == "." || scalar == "_" {
                kept.append(scalar)
                lastWasDash = false
            } else if !lastWasDash {
                kept.append("-")
                lastWasDash = true
            }
        }
        let trimmed = String(String(kept).prefix(maxLength)).trimmingCharacters(in: CharacterSet(charactersIn: "-."))
        return trimmed.isEmpty ? fallback : trimmed
    }
}

/// Which of the root screen's sheets shows. SwiftUI presents one sheet at a time and refuses a second one silently,
/// so every sheet is a demand in priority order: the one on screen stays while it is still demanded, and when it
/// ends the first remaining demand shows. Nothing is dropped and nothing on screen is replaced.
///
/// `presented` is the sheet whose content appeared and whose dismissal has not finished. SwiftUI reports that dismissal
/// late, so a new sheet waits for it: otherwise the report would end the new sheet, and decline a question unseen.
public enum SheetQueue {
    public static func next<Route: Hashable>(showing: Route?, presented: Route? = nil, demands: [Route]) -> Route? {
        if let showing, demands.contains(showing) { return showing }
        return presented == nil ? demands.first : nil
    }

    /// Whether a dismissal SwiftUI reports is the user closing `showing`, not the end of an earlier sheet.
    public static func endsDemand<Route: Hashable>(showing: Route?, presented: Route?) -> Bool {
        showing != nil && showing == presented
    }
}
