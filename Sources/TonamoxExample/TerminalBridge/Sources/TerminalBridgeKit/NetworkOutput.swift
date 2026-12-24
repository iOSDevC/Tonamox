import Foundation

// MARK: - Line with the ingest suffix

/// A command with the web server's ingest suffix appended, so the computer posts its output to this iPhone.
/// Pure text: the app passes the suffix (`IngestTicket.curlSuffix(on:)`); this package never sees the server.
public struct NetworkOutputLine: Hashable, Sendable {
    public let ticketID: UUID
    public let host: HostOS
    public let original: String
    public let suffix: String
    /// `original + suffix`: the single line any channel sends instead of `original`.
    public let line: String

    /// What every suffix starts with; anything else is not a suffix this app made.
    static let suffixPrefix = " 2>&1 | curl "

    /// Checked before a ticket exists: Windows, then the capture's refusal rules, since appending `| curl` puts the
    /// command in a pipeline exactly like the capture wrapper does (cd, export and assignments would be lost, a
    /// comment or an open quote would swallow the suffix, an endless program would never post).
    public static func refusal(for original: String, host: HostOS) -> NetworkOutputRefusal? {
        // PowerShell's `curl` is Invoke-WebRequest in 5.1 and `2>&1 |` differs; only POSIX shells are supported.
        if host == .windows { return .windows }
        return CaptureRefusalRules.refusal(for: original, host: host).map(NetworkOutputRefusal.rule)
    }

    public static func make(
        original: String,
        suffix: String,
        host: HostOS,
        ticketID: UUID
    ) -> Result<NetworkOutputLine, NetworkOutputRefusal> {
        if let refusal = refusal(for: original, host: host) { return .failure(refusal) }
        guard suffix.hasPrefix(suffixPrefix), !suffix.contains(where: \.isNewline) else {
            return .failure(.invalidSuffix)
        }
        let line = original + suffix
        let bytes = line.utf8.count
        if bytes > CommandTextPolicy.maxBytes { return .failure(.tooLong(bytes: bytes, suffixBytes: suffix.utf8.count)) }
        guard CommandTextPolicy.validate(line).isEmpty else { return .failure(.invalidSuffix) }
        return .success(NetworkOutputLine(ticketID: ticketID, host: host, original: original, suffix: suffix, line: line))
    }

    /// `<position> <program>`, for example "3.1 git"; the server filters it to `[A-Za-z0-9 ._-]` and 40 characters.
    public static func ticketLabel(position: String, original: String) -> String {
        let words = ShellCommandParser.commands(in: ShellLexer.tokenize(original)).first?.words ?? []
        let program = ShellCommandParser.resolve(words[...]).names.last ?? "orden"
        let kept = (position + " " + program).filter { $0.isASCII && ($0.isLetter || $0.isNumber || " ._-".contains($0)) }
        return String(kept.prefix(40))
    }

    /// A loopback server is reachable from the computer only through a USB forward of the same port; without it
    /// curl posts to the computer's own 127.0.0.1.
    public static func loopbackForwardHint(port: UInt16) -> (command: String, explanation: String) {
        ("iproxy -s 127.0.0.1 \(port):\(port)",
         AppLanguage.current.pick(
            es: "El servidor escucha solo en 127.0.0.1: antes de ejecutar la orden, deja corriendo en el ordenador "
                + "este reenvío por cable USB. Sin él, curl envía la salida al propio ordenador y no llega al iPhone.",
            en: "The server listens only on 127.0.0.1: before running the command, keep this USB cable forward "
                + "running on the computer. Without it, curl sends the output to the computer itself and it never "
                + "reaches the iPhone.",
            ko: """
                서버는 127.0.0.1에서만 연결을 받습니다. 명령어를 실행하기 전에 컴퓨터에서 이 USB 케이블 포트 포워딩을 실행해 두십시오. \
                포트 포워딩이 없으면 curl이 출력을 컴퓨터 자체로 보내므로 iPhone에 도달하지 않습니다.
                """,
            zh: """
                服务器仅在127.0.0.1上监听：运行命令之前，请先在电脑上运行此USB连接线端口转发，并保持其运行。否则，curl会将输出发送到电脑自身，\
                无法到达iPhone。
                """))
    }
}

public enum NetworkOutputRefusal: Error, Hashable, Sendable {
    /// One of the capture's refusal rules.
    case rule(CaptureRefusal)
    case windows
    /// The whole line exceeds `CommandTextPolicy.maxBytes`.
    case tooLong(bytes: Int, suffixBytes: Int)
    /// The suffix is not a single printable-ASCII line starting with ` 2>&1 | curl `.
    case invalidSuffix

    static var sendWithout: String {
        AppLanguage.current.pick(es: "Se puede enviar sin el envío por red.",
                                 en: "It can be sent without network sending.",
                                 ko: "네트워크 전송 없이 보낼 수 있습니다.", zh: "可以不使用网络发送，直接发送命令。")
    }

    /// Says how to go on where there is a way.
    public var message: String {
        let language = AppLanguage.current
        return switch self {
        case .rule(let refusal):
            refusal.canBeSentWithoutCapture ? language.sentences([reason, Self.sendWithout]) : reason
        case .tooLong: language.sentences([reason, Self.sendWithout])
        case .windows, .invalidSuffix: reason
        }
    }

    private var reason: String {
        switch (self, AppLanguage.current) {
        case (.rule(let refusal), .es): "Sin envío por red (mismas reglas que «Capturar salida»): \(refusal.reason)"
        case (.rule(let refusal), .en): "No network sending (same rules as “Capture Output”): \(refusal.reason)"
        case (.rule(let refusal), .ko): "네트워크 전송을 사용할 수 없음(‘출력 캡처’와 같은 규칙): \(refusal.reason)"
        case (.rule(let refusal), .zhHans): "无法使用网络发送（规则与“捕获输出”相同）。\(refusal.reason)"
        case (.windows, .es):
            "El envío por red usa curl y una tubería de shell POSIX; en Windows (PowerShell) no funciona. Elige macOS "
                + "o Linux como sistema del ordenador si es el caso."
        case (.windows, .en):
            "Network sending uses curl and a POSIX shell pipe; it does not work on Windows (PowerShell). Choose "
                + "macOS or Linux as the computer's system if that is the case."
        case (.windows, .ko):
            """
            네트워크 전송은 curl과 POSIX 셸 파이프를 사용하므로 Windows(PowerShell)에서는 작동하지 않습니다. 컴퓨터가 macOS 또는 \
            Linux라면 ‘컴퓨터 운영 체제’에서 해당 항목을 선택하십시오.
            """
        case (.windows, .zhHans):
            "网络发送使用curl和POSIX shell管道，在Windows（PowerShell）上无法使用。如果你的电脑运行的是macOS或Linux，请在“电脑系统”中选择对应的系统。"
        case (.tooLong(let bytes, let suffixBytes), .es):
            "Con el envío por red la línea ocuparía \(bytes) bytes; el máximo es \(CommandTextPolicy.maxBytes) y el "
                + "final con el enlace ocupa \(suffixBytes)."
        case (.tooLong(let bytes, let suffixBytes), .en):
            "With network sending the line would take \(bytes) bytes; the maximum is \(CommandTextPolicy.maxBytes) "
                + "and the ending with the link takes \(suffixBytes)."
        case (.tooLong(let bytes, let suffixBytes), .ko):
            """
            네트워크 전송을 사용하면 이 줄의 크기가 \(bytes)바이트가 됩니다. 최대 크기는 \(CommandTextPolicy.maxBytes)바이트이며, \
            링크가 포함된 끝부분이 \(suffixBytes)바이트를 차지합니다.
            """
        case (.tooLong(let bytes, let suffixBytes), .zhHans):
            """
            使用网络发送时，此行将占用\(bytes)字节；上限为\(CommandTextPolicy.maxBytes)字节，\
            而带有链接的结尾部分占用\(suffixBytes)字节。
            """
        case (.invalidSuffix, .es):
            "El enlace del servidor no tiene la forma esperada; no se ha añadido nada."
        case (.invalidSuffix, .en):
            "The server's link does not have the expected form; nothing was added."
        case (.invalidSuffix, .ko):
            "서버 링크가 예상한 형식이 아닙니다. 아무것도 추가하지 않았습니다."
        case (.invalidSuffix, .zhHans):
            "服务器链接的格式不符合预期；未添加任何内容。"
        }
    }
}

// MARK: - Ticket state

public enum NetworkTicketPhase: Hashable, Sendable {
    case open(expiresAt: Date)
    /// `laterPostRefused`: the server refused another post with this ticket (raced or after use).
    case used(receivedAt: Date, laterPostRefused: Bool = false)
    case cancelledByServerStop

    public func isExpired(now: Date) -> Bool {
        guard case .open(let expiresAt) = self else { return false }
        return now >= expiresAt
    }

    /// The server run ended: an open ticket died with it; a used one keeps saying its output arrived.
    public func endedByServerStop() -> NetworkTicketPhase {
        guard case .open = self else { return self }
        return .cancelledByServerStop
    }

    /// The output arrived; `laterPostRefused` carries a refusal seen while the ticket was still open (a race).
    public func arrived(at date: Date, laterPostRefused: Bool) -> NetworkTicketPhase {
        guard case .open = self else { return self }
        return .used(receivedAt: date, laterPostRefused: laterPostRefused)
    }

    public func refusingLaterPost() -> NetworkTicketPhase {
        guard case .used(let receivedAt, _) = self else { return self }
        return .used(receivedAt: receivedAt, laterPostRefused: true)
    }

    /// The status line under the command; `time` formats a date as hours and minutes.
    public func text(now: Date, time: (Date) -> String) -> String {
        switch AppLanguage.current {
        case .es: spanishText(now: now, time: time)
        case .en: englishText(now: now, time: time)
        case .ko: koreanText(now: now, time: time)
        case .zhHans: chineseText(now: now, time: time)
        }
    }

    private func koreanText(now: Date, time: (Date) -> String) -> String {
        switch self {
        case .open(let expiresAt) where now >= expiresAt:
            """
            링크가 \(time(expiresAt))에 만료되어 서버에서 더 이상 받지 않습니다. 새 링크를 받으려면 \
            ‘네트워크를 통해 iPhone으로 출력 보내기’를 껐다가 다시 켜십시오.
            """
        case .open(let expiresAt):
            """
            일회성 링크이며 \(time(expiresAt))에 만료됩니다. 컴퓨터에서 명령어를 실행하면 출력이 이 iPhone에 도착하고, 사용자가 \
            검토한 후에 모델로 보냅니다. 링크는 비밀이지만 명령어가 실행되는 동안 컴퓨터의 ‘ps’에 표시되며, 줄을 복사하면 유니버설 \
            클립보드를 통해 전달됩니다(2분). 다른 프로그램이 먼저 사용하면 경고가 표시됩니다.
            """
        case .used(let receivedAt, false):
            "링크 사용됨: 출력이 \(time(receivedAt))에 도착했습니다. 같은 링크로 다시 보내면 거부됩니다."
        case .used(let receivedAt, true):
            """
            링크 사용됨: 출력이 \(time(receivedAt))에 도착했으며, 그 후 같은 링크로 다시 보낸 내용은 거부되었습니다. \
            다른 프로그램이나 기기가 링크를 보았을 수 있습니다. 받은 출력이 본인의 것인지 확인하십시오.
            """
        case .cancelledByServerStop:
            "링크 취소됨: 웹 서버가 중단되었습니다. 이미 줄을 입력했다면 실행할 때 curl이 실패합니다."
        }
    }

    private func chineseText(now: Date, time: (Date) -> String) -> String {
        switch self {
        case .open(let expiresAt) where now >= expiresAt:
            "链接已于\(time(expiresAt))过期：服务器不再接受此链接。请关闭“通过网络将输出发送到iPhone”，然后重新打开，以获取新链接。"
        case .open(let expiresAt):
            """
            一次性链接，将于\(time(expiresAt))过期。在电脑上运行命令后，输出会到达此iPhone，由你检查后再发送给模型。链接是保密的，\
            但命令运行期间会显示在电脑的“ps”中；如果拷贝此行，链接还会经过通用剪贴板（2分钟）。如果其他程序先使用了链接，你会看到警告。
            """
        case .used(let receivedAt, false):
            "链接已使用：输出已于\(time(receivedAt))到达。使用同一链接再次发送会被拒绝。"
        case .used(let receivedAt, true):
            """
            链接已使用：输出已于\(time(receivedAt))到达，之后使用同一链接的另一次发送被拒绝。其他程序或设备可能看到了此链接：\
            请确认收到的输出确实来自你的命令。
            """
        case .cancelledByServerStop:
            "链接已取消：网页服务器已停止。如果你已经输入此行，运行时curl会失败。"
        }
    }

    private func englishText(now: Date, time: (Date) -> String) -> String {
        switch self {
        case .open(let expiresAt) where now >= expiresAt:
            "Link expired at \(time(expiresAt)): the server no longer accepts it. Turn “Send Output to the iPhone "
                + "over the Network” off and on again to get a new one."
        case .open(let expiresAt):
            "Single-use link, expires at \(time(expiresAt)). When you run the command on the computer, the output "
                + "reaches this iPhone and you review it before sending it to the model. The link is secret, but "
                + "while the command runs it shows in the computer's “ps”, and if you copy the line it travels "
                + "through Universal Clipboard (2 minutes): if another program uses it first, you will see a warning."
        case .used(let receivedAt, false):
            "Link used: the output arrived at \(time(receivedAt)). Another post with the same link is refused."
        case .used(let receivedAt, true):
            "Link used: the output arrived at \(time(receivedAt)) and another post with the same link was refused "
                + "afterwards. Another program or device may have seen it: check that the output received is yours."
        case .cancelledByServerStop:
            "Link cancelled: the web server stopped. If you already typed the line, curl will fail when it runs."
        }
    }

    private func spanishText(now: Date, time: (Date) -> String) -> String {
        switch self {
        case .open(let expiresAt) where now >= expiresAt:
            "Enlace caducado a las \(time(expiresAt)): el servidor ya no lo acepta. Desactiva y vuelve a activar "
                + "«Enviar salida al iPhone por red» para tener uno nuevo."
        case .open(let expiresAt):
            "Enlace de un solo uso, caduca a las \(time(expiresAt)). Cuando ejecutes la orden en el ordenador, la "
                + "salida llega a este iPhone y la revisas antes de enviarla al modelo. El enlace es secreto, pero "
                + "mientras la orden corre se ve en «ps» del ordenador, y si copias la línea viaja por el portapapeles "
                + "universal (2 minutos): si otro programa lo usa antes, verás un aviso."
        case .used(let receivedAt, false):
            "Enlace usado: la salida llegó a las \(time(receivedAt)). Otro envío con el mismo enlace se rechaza."
        case .used(let receivedAt, true):
            "Enlace usado: la salida llegó a las \(time(receivedAt)) y después se rechazó otro envío con el mismo "
                + "enlace. Otro programa o equipo pudo verlo: comprueba que la salida recibida es la tuya."
        case .cancelledByServerStop:
            "Enlace cancelado: el servidor web se detuvo. Si ya escribiste la línea, al ejecutarla curl fallará."
        }
    }
}

// MARK: - Received output into the paste preview

/// What the server reported about one received output, copied out of the SDK type by the app.
public struct IncomingOutputFacts: Hashable, Sendable {
    public let label: String
    public let peer: String
    /// Bytes received, before decoding and sanitising.
    public let receivedBytes: Int
    public let exitStatus: Int32?
    /// Invalid UTF-8 sequences the server replaced while decoding.
    public let invalidSequences: Int
    public let peerMatchesLock: Bool
    /// Another post arrived with this ticket after it was used.
    public let laterPostRefused: Bool

    public init(
        label: String,
        peer: String,
        receivedBytes: Int,
        exitStatus: Int32?,
        invalidSequences: Int,
        peerMatchesLock: Bool,
        laterPostRefused: Bool
    ) {
        self.label = label
        self.peer = peer
        self.receivedBytes = receivedBytes
        self.exitStatus = exitStatus
        self.invalidSequences = invalidSequences
        self.peerMatchesLock = peerMatchesLock
        self.laterPostRefused = laterPostRefused
    }

    public func markingLaterPostRefused() -> IncomingOutputFacts {
        IncomingOutputFacts(label: label, peer: peer, receivedBytes: receivedBytes, exitStatus: exitStatus,
                            invalidSequences: invalidSequences, peerMatchesLock: peerMatchesLock,
                            laterPostRefused: true)
    }
}

/// A received output prepared for the paste preview. The one mapping from the server's output to what the model
/// sees: the decoded text goes through `PastedOutput.sanitize` and later `PastedOutputPrompt.make`, the same cap,
/// sanitiser and nonce framing as a clipboard paste. The SDK's own `untrustedBlock` framing is not used, so the
/// model only ever sees one framing.
public struct NetworkPaste: Hashable, Sendable {
    public let output: PastedOutput
    public let facts: IncomingOutputFacts
    /// The command whose line carried the ticket, when the app made the ticket for a line.
    public let command: String?

    public static var emptyMessage: String {
        AppLanguage.current.pick(
            es: "La salida recibida por red no tiene texto visible después de quitar códigos de control. No se ha "
                + "enviado nada al modelo.",
            en: "The output received over the network has no visible text after removing control codes. Nothing was "
                + "sent to the model.",
            ko: "네트워크로 받은 출력에서 제어 코드를 제거한 후 남은 텍스트가 없습니다. 모델에 아무것도 보내지 않았습니다.",
            zh: "通过网络收到的输出在移除控制代码后没有可见文本。未向模型发送任何内容。")
    }

    /// `text` is the server's lossy UTF-8 decoding (U+FFFD for invalid sequences, NUL removed); the sanitiser
    /// removes the replacement characters and counts them.
    public static func make(text: String, facts: IncomingOutputFacts, command: String?) -> NetworkPaste? {
        guard case .success(let output) = PastedOutput.sanitize(text) else { return nil }
        return NetworkPaste(output: output, facts: facts, command: command)
    }

    /// The same paste with the "posted again" warning, for a refusal reported after the preview opened.
    public func markingLaterPostRefused() -> NetworkPaste {
        NetworkPaste(output: output, facts: facts.markingLaterPostRefused(), command: command)
    }

    /// Provenance lines for the preview, in a fixed order.
    public var provenanceLines: [String] {
        let language = AppLanguage.current
        var lines = [
            language.pick(es: "Enlace: «\(facts.label)»", en: "Link: “\(facts.label)”", ko: "링크: ‘\(facts.label)’",
                          zh: "链接：“\(facts.label)”"),
            language.pick(es: "Enviada desde: \(facts.peer)", en: "Sent from: \(facts.peer)",
                          ko: "보낸 곳: \(facts.peer)", zh: "发送自：\(facts.peer)"),
            language.pick(es: "Recibidos: \(facts.receivedBytes) bytes", en: "Received: \(facts.receivedBytes) bytes",
                          ko: "수신: \(facts.receivedBytes)바이트", zh: "已接收：\(facts.receivedBytes)字节"),
        ]
        if let status = facts.exitStatus {
            lines.append(language.pick(es: "Estado de salida: \(status)", en: "Exit status: \(status)",
                                       ko: "종료 상태: \(status)", zh: "退出状态：\(status)"))
        }
        if facts.invalidSequences > 0 {
            let count = facts.invalidSequences
            lines.append(language.pick(es: "Secuencias UTF-8 no válidas sustituidas: \(count)",
                                       en: "Invalid UTF-8 sequences replaced: \(count)",
                                       ko: "대치된 잘못된 UTF-8 시퀀스: \(count)개", zh: "已替换的无效UTF-8序列：\(count)个"))
        }
        let cut = switch (language, output.wasCut) {
        case (.es, true): "Recortada: sí, al modelo solo llegan los últimos \(output.byteCount) bytes"
        case (.es, false): "Recortada: no"
        case (.en, true): "Truncated: yes, only the last \(output.byteCount) bytes reach the model"
        case (.en, false): "Truncated: no"
        case (.ko, true): "잘림: 예. 마지막 \(output.byteCount)바이트만 모델에 전달됩니다"
        case (.ko, false): "잘림: 아니요"
        case (.zhHans, true): "已截断：是，只有最后\(output.byteCount)字节会到达模型"
        case (.zhHans, false): "已截断：否"
        }
        lines.append(cut)
        return lines
    }

    public var warnings: [String] {
        var warnings: [String] = []
        if !facts.peerMatchesLock {
            warnings.append(AppLanguage.current.pick(
                es: "Llegó de un equipo que no es el permitido (o aún no había ninguno): puede no ser la salida que "
                    + "esperas.",
                en: "It came from a device that is not the allowed one (or there was none yet): it may not be the "
                    + "output you expect.",
                ko: "허용된 기기가 아닌 다른 기기에서 왔거나, 아직 허용된 기기가 없을 때 도착했습니다. 예상한 출력이 아닐 수 있습니다.",
                zh: "此输出来自未获允许的设备（或当时还没有允许的设备）：可能不是你预期的输出。"))
        }
        if facts.laterPostRefused {
            warnings.append(AppLanguage.current.pick(
                es: "Alguien volvió a enviar con este enlace, a la vez o después, y se rechazó: otro programa o equipo "
                    + "pudo verlo (por ejemplo en «ps»). Esta salida puede no ser la de tu orden.",
                en: "Someone posted with this link again, at the same time or later, and it was refused: another "
                    + "program or device may have seen it (for example in “ps”). This output may not be your "
                    + "command's.",
                ko: """
                    누군가 동시에 또는 나중에 이 링크로 다시 보냈으며 그 내용은 거부되었습니다. 다른 프로그램이나 기기가 링크를 보았을 \
                    수 있습니다(예: ‘ps’에서). 이 출력은 사용자의 명령어에서 나온 것이 아닐 수 있습니다.
                    """,
                zh: """
                    有人在同一时间或之后再次使用此链接发送内容，已被拒绝：其他程序或设备可能看到了此链接（例如在“ps”中）。\
                    此输出可能并非来自你的命令。
                    """))
        }
        return warnings
    }
}

// MARK: - Arrivals waiting for the preview

/// Received outputs waiting for the paste preview. An arrival opens the preview at once only when no sheet or
/// dialog is showing and nothing else waits; otherwise it waits behind a badge until the user taps it. Bounded:
/// past `capacity` the oldest is dropped and counted, so a flood cannot grow memory and nothing goes silently.
public struct IncomingOutputQueue<Item: Identifiable & Sendable>: Sendable where Item.ID: Sendable {
    public static var capacity: Int { 16 }

    public private(set) var waiting: [Item] = []
    /// Arrivals dropped for capacity this session.
    public private(set) var dropped = 0

    public init() {}

    public mutating func append(_ item: Item) {
        waiting.append(item)
        if waiting.count > Self.capacity {
            waiting.removeFirst(waiting.count - Self.capacity)
            dropped += 1
        }
    }

    /// The newest arrival when it alone waits and nothing is showing; removed from the queue.
    public mutating func takeForAutomaticOpen(isPresenting: Bool) -> Item? {
        guard !isPresenting, waiting.count == 1 else { return nil }
        return waiting.removeFirst()
    }

    /// The oldest waiting item, for a tap on the badge; nil while something is showing.
    public mutating func takeForTap(isPresenting: Bool) -> Item? {
        guard !isPresenting, !waiting.isEmpty else { return nil }
        return waiting.removeFirst()
    }

    /// A specific item, for "Revisar" on the server screen; nil while something is showing.
    public mutating func take(_ id: Item.ID, isPresenting: Bool) -> Item? {
        guard !isPresenting, let index = waiting.firstIndex(where: { $0.id == id }) else { return nil }
        return waiting.remove(at: index)
    }

    public mutating func remove(_ id: Item.ID) {
        waiting.removeAll { $0.id == id }
    }

    public mutating func removeAll() {
        waiting.removeAll()
    }

    /// Drops every waiting item that matches, for example the outputs of a conversation's cancelled tickets.
    public mutating func removeAll(where shouldRemove: (Item) -> Bool) {
        waiting.removeAll(where: shouldRemove)
    }

    /// Badge text; nil when nothing waits.
    public var badgeText: String? {
        guard !waiting.isEmpty else { return nil }
        let count = switch (AppLanguage.current, waiting.count == 1) {
        case (.es, true): "1 salida recibida"
        case (.es, false): "\(waiting.count) salidas recibidas"
        case (.en, true): "1 output received"
        case (.en, false): "\(waiting.count) outputs received"
        case (.ko, _): "받은 출력 \(waiting.count)개"
        case (.zhHans, _): "已收到\(waiting.count)个输出"
        }
        let lost = switch (AppLanguage.current, dropped) {
        case (_, 0): ""
        case (.es, 1): " (se descartó 1 antigua)"
        case (.es, _): " (se descartaron \(dropped) antiguas)"
        case (.en, 1): " (1 old one dropped)"
        case (.en, _): " (\(dropped) old ones dropped)"
        case (.ko, _): "(오래된 출력 \(dropped)개 폐기됨)"
        case (.zhHans, _): "（已丢弃\(dropped)个旧输出）"
        }
        return count + lost
    }
}
