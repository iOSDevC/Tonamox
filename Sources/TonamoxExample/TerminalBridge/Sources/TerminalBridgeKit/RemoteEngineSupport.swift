import Foundation

// Pure parts of TonamoxTerminal's remote reply engine: no network, no Tonamox import.

/// What a cumulative update adds to the text already emitted.
public enum TextDelta: Hashable, Sendable {
    /// Text to append; empty when the update repeats what was emitted.
    case append(String)
    /// The update does not start with what was emitted, so it cannot be turned into a delta.
    case diverged
}

/// Turns a stream of cumulative texts (each update is the whole answer so far) into deltas.
public struct CumulativeTextDiffer: Sendable {
    // Unicode scalars, not Characters: a combining mark arriving in the next update changes the last Character
    // of the emitted text, which a Character prefix check would report as a divergence.
    private var emitted: [Unicode.Scalar] = []

    public init() {}

    public mutating func next(_ cumulative: String) -> TextDelta {
        let scalars = Array(cumulative.unicodeScalars)
        guard !scalars.isEmpty else { return .append("") }
        guard scalars.count >= emitted.count, scalars.starts(with: emitted) else { return .diverged }
        var delta = String.UnicodeScalarView()
        delta.append(contentsOf: scalars[emitted.count...])
        emitted = scalars
        return .append(String(delta))
    }
}

/// Why a server address typed by the user was refused.
public enum ServerAddressRefusal: Error, Hashable, Sendable {
    case empty
    case invalid
    case unsupportedScheme
    case missingHost
    case containsCredentials
    case containsQueryOrFragment
    case plainHTTPOutsideLocalNetwork

    public var message: String {
        switch (self, AppLanguage.current) {
        case (.empty, .es):
            "Escribe la dirección del servidor, por ejemplo http://192.168.1.20:8080/v1."
        case (.empty, .en):
            "Type the server address, for example http://192.168.1.20:8080/v1."
        case (.empty, .ko):
            "서버 주소를 입력하십시오. 예: http://192.168.1.20:8080/v1"
        case (.empty, .zhHans):
            "输入服务器地址，例如http://192.168.1.20:8080/v1。"
        case (.invalid, .es):
            "La dirección no es válida."
        case (.invalid, .en):
            "The address is not valid."
        case (.invalid, .ko):
            "주소가 유효하지 않습니다."
        case (.invalid, .zhHans):
            "地址无效。"
        case (.unsupportedScheme, .es):
            "Solo se admiten direcciones que empiecen por http:// o https://."
        case (.unsupportedScheme, .en):
            "Only addresses starting with http:// or https:// are accepted."
        case (.unsupportedScheme, .ko):
            "http:// 또는 https://로 시작하는 주소만 사용할 수 있습니다."
        case (.unsupportedScheme, .zhHans):
            "仅支持以http://或https://开头的地址。"
        case (.missingHost, .es):
            "Falta el servidor en la dirección."
        case (.missingHost, .en):
            "The address is missing the server."
        case (.missingHost, .ko):
            "주소에 서버가 없습니다."
        case (.missingHost, .zhHans):
            "地址中缺少服务器。"
        case (.containsCredentials, .es):
            "Quita el usuario y la contraseña de la dirección: la clave va en su propio campo."
        case (.containsCredentials, .en):
            "Remove the user and password from the address: the key goes in its own field."
        case (.containsCredentials, .ko):
            "주소에서 사용자 이름과 암호를 제거하십시오. 키는 별도의 필드에 입력합니다."
        case (.containsCredentials, .zhHans):
            "请从地址中移除用户名和密码：密钥应填写在单独的字段中。"
        case (.containsQueryOrFragment, .es):
            "La dirección no puede llevar ? ni #."
        case (.containsQueryOrFragment, .en):
            "The address cannot contain ? or #."
        case (.containsQueryOrFragment, .ko):
            "주소에는 ? 또는 # 문자를 사용할 수 없습니다."
        case (.containsQueryOrFragment, .zhHans):
            "地址不能包含“?”或“#”。"
        case (.plainHTTPOutsideLocalNetwork, .es):
            "Con http:// solo se admite una dirección IP de tu red local (por ejemplo 192.168.1.20) o 127.0.0.1. "
                + "Para un nombre o un servidor de internet usa https://."
        case (.plainHTTPOutsideLocalNetwork, .en):
            "With http:// only an IP address on your local network (for example 192.168.1.20) or 127.0.0.1 is "
                + "accepted. For a name or an internet server use https://."
        case (.plainHTTPOutsideLocalNetwork, .ko):
            "http:// 주소에는 로컬 네트워크의 IP 주소(예: 192.168.1.20) 또는 127.0.0.1만 사용할 수 있습니다. 호스트 이름이나 인터넷 서버에는 https:// 주소를 사용하십시오."
        case (.plainHTTPOutsideLocalNetwork, .zhHans):
            "使用http://时，仅接受你本地网络中的IP地址（例如192.168.1.20）或127.0.0.1。如果使用主机名或互联网服务器，请使用https://。"
        }
    }
}

/// The base URL of an OpenAI-compatible server (the part `chat/completions` is appended to).
public struct CompatibleServerAddress: Hashable, Sendable {
    public let url: URL
    /// The host is a loopback or private IP literal. Names, `.local` included, never count: they may resolve
    /// anywhere.
    public let isLocalNetwork: Bool

    /// Host and port as the consent sheet names them, e.g. `192.168.1.20:8080` or `[fe80::1]`.
    public var hostLabel: String {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var host = components?.host ?? "?"
        if host.contains(":") && !host.hasPrefix("[") { host = "[" + host + "]" }
        return components?.port.map { host + ":\($0)" } ?? host
    }

    /// Scheme, host and port with the default port filled in: what a saved key is bound to.
    public var origin: String {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let scheme = components?.scheme?.lowercased() ?? ""
        var host = (components?.host ?? "").lowercased()
        if host.contains(":") && !host.hasPrefix("[") { host = "[" + host + "]" }
        let port = components?.port ?? (scheme == "https" ? 443 : 80)
        return "\(scheme)://\(host):\(port)"
    }

    /// Plain http is accepted only for loopback and private IP literals; anything else needs https.
    public static func parse(_ raw: String) -> Result<CompatibleServerAddress, ServerAddressRefusal> {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .failure(.empty) }
        guard let components = URLComponents(string: text), let url = components.url,
              let scheme = components.scheme?.lowercased() else { return .failure(.invalid) }
        guard scheme == "http" || scheme == "https" else { return .failure(.unsupportedScheme) }
        guard let host = components.host, !host.isEmpty else { return .failure(.missingHost) }
        guard components.user == nil, components.password == nil else { return .failure(.containsCredentials) }
        guard components.query == nil, components.fragment == nil else {
            return .failure(.containsQueryOrFragment)
        }
        let isLocal = isPrivateIPLiteral(host)
        if scheme == "http" && !isLocal { return .failure(.plainHTTPOutsideLocalNetwork) }
        return .success(CompatibleServerAddress(url: url, isLocalNetwork: isLocal))
    }

    /// Loopback, RFC 1918, link-local, `::1`, `fc00::/7` and `fe80::/10` literals.
    static func isPrivateIPLiteral(_ rawHost: String) -> Bool {
        var host = rawHost
        if host.hasPrefix("[") && host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        if let zone = host.firstIndex(of: "%") { host = String(host[..<zone]) }
        var v4 = in_addr()
        if inet_pton(AF_INET, host, &v4) == 1 {
            let b = withUnsafeBytes(of: &v4) { Array($0) }
            return b[0] == 127 || b[0] == 10
                || (b[0] == 172 && (16...31).contains(b[1]))
                || (b[0] == 192 && b[1] == 168)
                || (b[0] == 169 && b[1] == 254)
        }
        var v6 = in6_addr()
        if inet_pton(AF_INET6, host, &v6) == 1 {
            let b = withUnsafeBytes(of: &v6) { Array($0) }
            if b[0..<15].allSatisfy({ $0 == 0 }) && b[15] == 1 { return true }
            if b[0] & 0xFE == 0xFC { return true }
            return b[0] == 0xFE && b[1] & 0xC0 == 0x80
        }
        return false
    }
}

/// Why a remote engine cannot be chosen right now, in the order the user has to fix it.
public enum RemoteEngineReadiness {
    public static func blocker(
        modeIsOff: Bool, isCloud: Bool, cloudAllowed: Bool, hasKey: Bool, isConfigured: Bool
    ) -> String? {
        RemoteLock.evaluate(
            modeIsOff: modeIsOff, isCloud: isCloud, cloudAllowed: cloudAllowed, hasKey: hasKey, isConfigured: isConfigured
        )?.message
    }
}

/// Lines the consent sheet shows above the payload of a remote turn.
public enum RemoteTurnDisclosure {
    public static func lines(pastedOutputBytes: Int?, isCloud: Bool, includesCapturedCommand: Bool = false,
                             image: PreparedChatImage? = nil, reasoningAllowance: Int? = nil) -> [String] {
        let language = AppLanguage.current
        let destination = isCloud
            ? language.pick(es: "Sale de tu red hacia un servidor de internet.",
                            en: "Leaves your network for an internet server.",
                            ko: "로컬 네트워크를 벗어나 인터넷 서버로 전송됩니다.",
                            zh: "将离开你的网络，发送到互联网服务器。")
            : language.pick(es: "Va a un servidor de tu red local; no se comprobó que sea tuyo.",
                            en: "Goes to a server on your local network; it was not checked to be yours.",
                            ko: "로컬 네트워크에 있는 서버로 전송됩니다. 사용자의 서버인지는 확인하지 않았습니다.",
                            zh: "将发送到你本地网络上的服务器；未核实它是否属于你。")
        let onlyThis = language.pick(es: "Solo se envía este mensaje: ni el historial ni otras órdenes.",
                                     en: "Only this message is sent: neither the history nor other commands.",
                                     ko: "이 메시지만 전송됩니다. 대화 기록이나 다른 명령어는 전송되지 않습니다.",
                                     zh: "仅发送此消息：不会发送历史记录或其他命令。")
        let scope = includesCapturedCommand
            ? language.sentences([language.pick(es: "Incluye la última orden capturada.",
                                                en: "Includes the last captured command.",
                                                ko: "마지막으로 캡처한 명령어가 포함됩니다.",
                                                zh: "包含上一条捕获的命令。"), onlyThis])
            : onlyThis
        let attached = image.map {
            ChatImageText.consentLine(bytes: $0.byteCount, width: $0.pixelWidth, height: $0.pixelHeight)
        }
        let reasoning = reasoningAllowance.flatMap {
            $0 > 0 ? ReasoningControlText.consentAllowanceLine(tokens: $0) : nil
        }
        return [
            destination,
            pastedLine(bytes: pastedOutputBytes),
            attached,
            reasoning,
            scope,
            language.pick(es: "Puede contener rutas, nombres de usuario o secretos de tu terminal. "
                              + "La redacción automática es solo una ayuda.",
                          en: "It may contain paths, usernames or secrets from your terminal. "
                              + "Automatic redaction is best effort.",
                          ko: """
                              터미널의 경로, 사용자 이름 또는 비밀 정보가 포함될 수 있습니다. 자동 가림 처리는 보조 \
                              수단일 뿐입니다.
                              """,
                          zh: "其中可能包含你终端中的路径、用户名或机密信息。自动脱敏只能起到辅助作用。"),
            language.pick(
                es: "La respuesta solo propone órdenes: nada se escribe en el ordenador sin que toques un canal.",
                en: "The reply only suggests commands: nothing is typed on the computer unless you tap a channel.",
                ko: "답변은 명령어를 제안하기만 합니다. 사용자가 전송 방법을 탭하지 않으면 컴퓨터에 아무것도 입력되지 않습니다.",
                zh: "回答仅提供命令建议：除非你轻点某种发送方式，否则不会在电脑上输入任何内容。"),
        ].compactMap { $0 }
    }

    private static func pastedLine(bytes: Int?) -> String {
        let language = AppLanguage.current
        guard let bytes else {
            return language.pick(es: "Este mensaje no incluye salida de terminal pegada.",
                                 en: "This message does not include pasted terminal output.",
                                 ko: "이 메시지에는 붙여넣은 터미널 출력이 포함되지 않습니다.",
                                 zh: "此消息不包含粘贴的终端输出。")
        }
        return language.pick(
            es: "Este mensaje incluye salida de terminal pegada (\(bytes) bytes), enviada como datos entre "
                + "delimitadores.",
            en: "This message includes pasted terminal output (\(bytes) bytes), sent as data between delimiters.",
            ko: "이 메시지에는 붙여넣은 터미널 출력(\(bytes)바이트)이 포함되며, 구분자 사이에 데이터로 전송됩니다.",
            zh: "此消息包含粘贴的终端输出（\(bytes)字节），置于分隔符之间，作为数据发送。")
    }
}
