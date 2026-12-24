import Foundation
import Testing
@testable import TerminalBridgeKit

private func texts(_ body: () -> String) -> [String] {
    AppLanguage.allCases.map { AppLanguage.$override.withValue($0) { body() } }
}

private func hasHangul(_ text: String) -> Bool {
    text.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) }
}

private func hasHan(_ text: String) -> Bool {
    text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
}

private struct QueuedOutput: Identifiable, Sendable {
    let id: Int
}

/// Korean and Chinese texts of group 3B: web server, pairing and keyboard.
@Suite struct Korean3BTests {
    /// Files with texts still in English. `LanguageCoverageTests` fails when a finished one stays here.
    static let pendingFiles: [String] = []

    // MARK: Keyboard lines of the chat

    @Test func lineRefusalsStayInOneLanguage() {
        let split = CommandCandidate(text: "ls \\", sourceLine: "ls \\", lineIndex: 0, isPartOfMultilineCommand: true)
        let single = CommandCandidate(text: "ls", sourceLine: "ls", lineIndex: 0, isPartOfMultilineCommand: false)
        #expect(texts { KeyboardWriteFlow.lineRefusal(split, isPossiblyTruncated: false) ?? "" } == [
            "Forma parte de un comando de varias líneas: no se puede escribir línea a línea. Pide una versión en una sola "
                + "línea. No se ha enviado nada.",
            "Part of a multi-line command: it cannot be typed line by line. Ask for a one-line version. Nothing was sent.",
            "여러 줄로 된 명령어의 일부이므로 한 줄씩 입력할 수 없습니다. 한 줄로 된 버전을 요청하십시오. 아무것도 보내지 않았습니다.",
            "属于多行命令的一部分，无法逐行输入。请让模型提供单行版本。未发送任何内容。",
        ])
        #expect(texts { KeyboardWriteFlow.lineRefusal(single, isPossiblyTruncated: true) ?? "" } == [
            "La respuesta terminó dentro del bloque: esta línea puede estar cortada. No se ha enviado nada.",
            "The reply ended inside the block: this line may be cut off. Nothing was sent.",
            "답변이 블록 안에서 끝났습니다. 이 줄이 잘렸을 수 있습니다. 아무것도 보내지 않았습니다.",
            "回答在代码块内结束：此行可能被截断。未发送任何内容。",
        ])
        #expect(KeyboardWriteFlow.lineRefusal(single, isPossiblyTruncated: false) == nil)
    }

    @Test func blockedReasonsAreTranslated() {
        #expect(texts { KeyboardWriteFlow.helperBusyReason } == [
            "El ayudante de la Mac está escribiendo esta línea.", "The Mac helper is typing this line.",
            "Mac 도우미가 이 줄을 입력하고 있습니다.", "Mac助手正在输入此行。",
        ])
        #expect(texts { KeyboardReadiness.multipleHosts(2).message ?? "" }.suffix(2) == [
            "컴퓨터가 두 대 이상 연결되어 있습니다(2대). 명령어를 받을 컴퓨터만 연결된 상태로 두십시오.",
            "已连接多台电脑（2台）；请只保留应接收命令的那一台。",
        ])
        #expect(texts { SendChannelOffer.noChannelReason }.suffix(2)
            == ["Mac에 연결되어 있지 않습니다. Bluetooth 키보드가 켜져 있지 않습니다.", "未连接到Mac。蓝牙键盘未打开。"])
        for readiness in [KeyboardReadiness.off, .waitingForHost, .capsLockOn, .busy] {
            Self.expectFourTexts { readiness.message ?? "" }
        }
    }

    @Test func typingEndsAreTranslated() {
        let ends: [KeyboardTransmissionEnd] = [
            .completed, .cancelled, .hostDisconnected, .bluetoothOff, .appInactive, .keyHeldTooLong, .capsLockTurnedOn,
            .unsafeReport,
        ]
        for end in ends {
            Self.expectFourTexts { end.message }
            Self.expectFourTexts { end.message(afterSending: 0) }
        }
        #expect(texts { KeyboardTransmissionEnd.cancelled.message(afterSending: 0) } == [
            "Se canceló el tecleo. No se ha enviado nada.", "Typing was cancelled. Nothing was sent.",
            "입력을 취소했습니다. 아무것도 보내지 않았습니다.", "已取消输入。未发送任何内容。",
        ])
        #expect(texts { KeyboardTransmissionEnd.cancelled.message }.suffix(2) == [
            "입력을 취소했습니다. 컴퓨터에 일부만 입력된 텍스트가 있을 수 있습니다. 계속하기 전에 삭제하십시오.",
            "已取消输入。电脑上可能有只输入了一部分的文本。请先将其删除，再继续。",
        ])
    }

    @Test func bluetoothProblemsAndRefusalsAreTranslated() {
        let problems: [BluetoothKeyboardText.BluetoothProblem] = [
            .keyboardServiceRejected, .poweredOff, .unauthorized, .unsupported, .resetting, .notReady, .unknown,
        ]
        for problem in problems { Self.expectFourTexts { BluetoothKeyboardText.problem(problem) } }
        for reason in [BluetoothKeyboardText.RefusalReason.keyNotReleased, .noKeyboardReport, .notSubscribed] {
            Self.expectFourTexts { BluetoothKeyboardText.refusal(reason) }
        }
    }

    // MARK: Web server

    @Test func serverStatesAreTranslated() {
        for refusal in [WebServerPortRefusal.empty, .notANumber, .outOfRange] {
            Self.expectFourTexts { refusal.message }
        }
        for refusal in [APIKeyLabelRefusal.empty, .unsupportedLetters] { Self.expectFourTexts { refusal.message } }
        let states: [WebServerStatus] = [
            .stopped, .starting, .listening(url: "u", observableByNetwork: true),
            .listening(url: "u", observableByNetwork: false), .suspended(.appBackgrounded),
            .suspended(.interfaceLost("en0")), .suspended(.idle(minutes: 30)), .failed(.portInUse(8080)),
            .failed(.alreadyRunning), .failed(.listener("x")), .failed(.interfaceUnavailable("en0")),
        ]
        for state in states {
            Self.expectFourTexts { state.title }
            Self.expectFourTexts { state.detail }
        }
        for kind in [WebServerInterfaceKind.wifi, .personalHotspot, .wired, .other] {
            Self.expectFourTexts { kind.networkWarning }
        }
        #expect(texts { WebServerStatus.suspended(.idle(minutes: 1)).detail }.suffix(2) == [
            "1분 동안 네트워크 사용이 없어 일시 정지되었습니다. 계속하려면 서버를 중단한 후 다시 시작하십시오.",
            "网络连续1分钟无活动，服务器已暂停。要继续，请停止服务器，然后重新启动。",
        ])
        #expect(texts { WebServerInterfaceKind.wired.rowTitle(address: "10.0.0.2", interfaceName: "en0") } == [
            "Cable (USB o Ethernet): 10.0.0.2 (en0)", "Cable (USB or Ethernet): 10.0.0.2 (en0)",
            "유선(USB 또는 이더넷): 10.0.0.2(en0)", "有线（USB或以太网）：10.0.0.2（en0）",
        ])
        #expect(texts { WebServerInterfaceKind.wifi.networkWarning }.suffix(2) == [
            """
            암호화되지 않음: 이 Wi-Fi에 함께 연결된 모든 기기가 대화와 키를 포함하여 전송되는 내용을 읽고 변경할 수 있습니다. \
            신뢰하는 네트워크에서만 사용하십시오.
            """,
            "未加密：连接到同一Wi-Fi的任何设备都可以读取和更改传输的内容，包括对话和密钥。请仅在你信任的网络上使用。",
        ])
    }

    @Test func servedModelTextsAreTranslated() {
        #expect(texts { WebServerModelPicker.emptyList }.suffix(2) == [
            "이 iPhone에는 제공할 수 있는 모델이 없습니다. 대화 제목의 모델 선택기에서 모델을 다운로드하십시오.",
            "此iPhone上没有可供服务器使用的模型。请通过对话标题中的模型选择器下载一个。",
        ])
        #expect(texts { WebServerModelPicker.listFooter }.last
            == "仅限在此iPhone上运行的模型；不提供远程引擎。对话使用同一模型：在此处更改后，对话中的模型也会更改。")
        #expect(texts {
            WebServerModelPicker.accessibilityLabel(state: .loading, modelTitle: "Qwen", safetyFiltersRemoved: false,
                                                    progress: "")
        } == [
            "Modelo servido, Qwen, Cargando el modelo…", "Served Model, Qwen, Loading the model…",
            "제공 중인 모델, Qwen, 모델을 로드하는 중…", "服务器所用模型，Qwen，正在加载模型…",
        ])
        for state in [ServedModelRowState.beforeStart, .loading, .serving, .notServed] {
            Self.expectFourTexts { WebServerModelPicker.rowTitle(state) }
            Self.expectFourTexts { WebServerModelPicker.accessibilityHint(state, isRunningCapabilityTests: false) }
        }
    }

    // MARK: Keys

    @Test func storedKeyTextsAreTranslated() {
        Self.expectFourTexts { APIKeyStorage.keychain.footer }
        Self.expectFourTexts { APIKeyStorage.memoryOnly.footer }
        Self.expectFourTexts { APIKeyStorage.memoryOnly.warning ?? "" }
        #expect(texts { APIKeyStorageText.issueNotSaved(status: -34018) } == [
            "No se pudo guardar la clave en el llavero (OSStatus -34018), así que no se creó. Inténtalo otra vez.",
            "The key could not be saved in the Keychain (OSStatus -34018), so it was not created. Try again.",
            "키를 키체인에 저장할 수 없습니다(OSStatus -34018). 따라서 키가 생성되지 않았습니다. 다시 시도하십시오.",
            "无法将密钥保存到钥匙串（OSStatus -34018），因此未创建密钥。请重试。",
        ])
        #expect(texts { APIKeyStorageText.startRefusedUnreadable(status: nil) }.suffix(2) == [
            "키체인에 저장된 키를 읽을 수 없습니다. 처음부터 다시 시작하려면 ‘모두 철회’를 탭하십시오. 그때까지 서버는 시작되지 않습니다.",
            "无法读取保存在钥匙串中的密钥。要从头开始，请轻点“全部撤销”。在此期间，服务器不会启动。",
        ])
        #expect(texts { APIKeyStorageText.revokeNotSaved(status: nil) }.suffix(2) == [
            """
            앱이 열려 있는 동안 이 키는 더 이상 작동하지 않지만, 키체인에서 삭제할 수 없었습니다. 다시 철회하십시오. \
            그 전에 앱을 닫으면 키가 다시 작동하게 됩니다.
            """,
            "在App保持打开期间，此密钥已失效，但无法将其从钥匙串中删除。请再次撤销；如果在此之前关闭App，密钥会重新生效。",
        ])
        #expect(texts { APIKeyStorageText.revokeAllTitle(count: 1) }.suffix(2) == ["키를 철회하겠습니까?", "撤销密钥？"])
        #expect(texts { APIKeyStorageText.revokeAllTitle(count: 3) }.suffix(2)
            == ["키 3개를 철회하겠습니까?", "撤销3个密钥？"])
        #expect(texts { APIKeyStorageText.issueRefusal(liveKeys: 20) ?? "" }.suffix(2) == [
            "만료되지 않은 키가 이미 20개 있습니다. 다른 키를 만들기 전에 하나를 철회하십시오.",
            "已有20个未过期的密钥。请先撤销一个，再创建新的密钥。",
        ])
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(texts { APIKeyStorageText.expiry(expiresAt: now + 9, now: now, formatted: "7/1/27") }
            == ["caduca 7/1/27", "expires 7/1/27", "만료: 7/1/27", "将于7/1/27过期"])
    }

    @Test func braveKeyTextsAreTranslated() {
        #expect(texts { BraveSearchKeyText.egressNote }.suffix(2) == [
            """
            검색할 때 검색어(감지된 개인정보는 제외)와 이 키가 사용자의 IP 주소와 함께 api.search.brave.com으로 전송됩니다. \
            검색을 승인하기 전에는 아무것도 iPhone 외부로 전송되지 않으며, 한 번의 승인은 제한된 횟수의 검색에만 적용됩니다.
            """,
            """
            搜索时，查询内容（不含检测到的个人数据）和此密钥会连同你的IP地址一起发送到api.search.brave.com。\
            在你批准搜索之前，任何内容都不会离开iPhone；每次批准仅涵盖有限次数的搜索。
            """,
        ])
        Self.expectFourTexts { BraveSearchKeyText.costNote }
        Self.expectFourTexts { BraveSearchKeyText.deleteConfirmation }
        let footer = texts { BraveSearchKeyText.footer }
        #expect(footer[3].hasPrefix(texts { BraveSearchKeyText.egressNote + BraveSearchKeyText.costNote }[3]))
        #expect(footer[2].hasPrefix(texts { BraveSearchKeyText.egressNote + " " + BraveSearchKeyText.costNote + " " }[2]))
    }

    @Test func theBraveConsentKeepsTheSDKTextInSpanishAndIsTranslatedOtherwise() {
        let egress = texts { WebSearchChatText.braveEgress(spanish: "La consulta se envía a Brave.") }
        let retention = texts { WebSearchChatText.braveRetention(spanish: "Brave no publica el plazo.") }
        #expect(egress[0] == "La consulta se envía a Brave.")
        #expect(retention[0] == "Brave no publica el plazo.")
        #expect(egress.dropFirst().allSatisfy { $0.contains("api.search.brave.com") && $0.contains("IP") })
        #expect(retention.dropFirst().allSatisfy { $0.contains("Enterprise") })
        #expect(hasHangul(egress[2]) && hasHangul(retention[2]) && hasHan(egress[3]) && hasHan(retention[3]))
        #expect(egress[1].contains("two pages") && egress[2].contains("두 페이지") && egress[3].contains("两页"))
    }

    @Test func braveFailuresAreTranslatedAndSpanishKeepsTheSDKReason() {
        let failures: [BraveSearchFailure] = [
            .missingKey, .emptyQuery, .queryTooLong(maxCharacters: 600, maxWords: 75), .invalidPage, .invalidKey,
            .noSubscription, .billing, .rateLimited, .quotaExhausted, .redirected(302), .server(503), .http(418),
            .malformedResponse, .network(code: -1009),
        ]
        for failure in failures {
            Self.expectFourTexts { failure.text(spanish: "motivo") }
            #expect(texts { failure.text(spanish: "motivo") }[0] == "motivo")
        }
        #expect(texts { BraveSearchFailure.invalidKey.text(spanish: "motivo") } == [
            "motivo", "Brave rejected the API key. Check it in “Providers” › “Web Search”.",
            "Brave에서 API 키를 거부했습니다. ‘제공업체’ › ‘웹 검색’에서 키를 확인하십시오.",
            "Brave拒绝了API密钥。请在“提供商”›“网页搜索”中检查密钥。",
        ])
        #expect(texts { BraveSearchFailure.network(code: -1009).text(spanish: "motivo") }.dropFirst()
            .allSatisfy { $0.contains("-1009") })
    }

    // MARK: Capture and network sending

    @Test func captureRefusalsAreTranslated() {
        let refusals: [CaptureRefusal] = [
            .policy([.empty]), .unbalancedQuoting, .comment, .compound("&&"), .redirection, .changesShellState("cd"),
            .interactive("vim"), .follows("tail"), .missingWrappedCommand("sudo"), .specialParameter("$_"),
            .writesClipboard("pbcopy"), .backtick, .tooLongWhenWrapped(bytes: 600),
        ]
        for refusal in refusals {
            Self.expectFourTexts { refusal.message }
            Self.expectFourTexts { NetworkOutputRefusal.rule(refusal).message }
        }
        #expect(texts { CaptureRefusal.changesShellState("cd").message } == [
            """
            «cd» cambia el estado de la sesión (carpeta, variables, alias u opciones). Capturada se ejecutaría en un \
            subshell y ese cambio se perdería. Se puede enviar sin capturar.
            """,
            """
            “cd” changes the session's state (folder, variables, aliases or options). Captured, it would run in a \
            subshell and that change would be lost. It can be sent without capturing.
            """,
            """
            ‘cd’ 명령어는 세션 상태(폴더, 변수, 별칭 또는 옵션)를 변경합니다. 캡처하면 서브셸에서 실행되어 변경된 상태가 사라지게 \
            됩니다. 캡처하지 않고 보낼 수 있습니다.
            """,
            "“cd”会更改会话状态（文件夹、变量、别名或选项）。捕获时，命令会在子shell中运行，更改将会丢失。可以不捕获，直接发送命令。",
        ])
        let policy = CaptureRefusal.policy([.tooLong(bytes: 600), .leadingSpace])
        #expect(texts { policy.message } == [
            "La orden no cumple las reglas de texto: La orden ocupa 600 bytes; el máximo es 512.; Empieza con un espacio..",
            """
            The command does not meet the text rules: The command takes 600 bytes, over the maximum of 512; It starts \
            with a space.
            """,
            "명령어가 텍스트 규칙에 맞지 않음: 명령어 크기(600바이트)가 최대 크기(512바이트)를 초과합니다; 공백으로 시작합니다.",
            "命令不符合文本规则：命令占用600字节，超过512字节的上限；以空格开头。",
        ])
    }

    @Test func networkRefusalsNeverOfferTheCaptureNote() {
        #expect(texts { NetworkOutputRefusal.rule(.comment).message } == [
            """
            Sin envío por red (mismas reglas que «Capturar salida»): Tiene un comentario (#): la captura quedaría \
            comentada. Se puede enviar sin el envío por red.
            """,
            """
            No network sending (same rules as “Capture Output”): It has a comment (#): the capture would be commented \
            out. It can be sent without network sending.
            """,
            """
            네트워크 전송을 사용할 수 없음(‘출력 캡처’와 같은 규칙): 주석(#)이 있습니다. 캡처가 주석으로 처리됩니다. \
            네트워크 전송 없이 보낼 수 있습니다.
            """,
            "无法使用网络发送（规则与“捕获输出”相同）。包含注释（#）：捕获代码会变成注释。可以不使用网络发送，直接发送命令。",
        ])
        for refusal in [CaptureRefusal.unbalancedQuoting, .policy([.empty])] {
            let notes = texts { NetworkOutputRefusal.sendWithout }
            let messages = texts { NetworkOutputRefusal.rule(refusal).message }
            #expect(zip(messages, notes).allSatisfy { !$0.contains($1) })
        }
        #expect(texts { NetworkOutputRefusal.tooLong(bytes: 600, suffixBytes: 90).message }.suffix(2) == [
            """
            네트워크 전송을 사용하면 이 줄의 크기가 600바이트가 됩니다. 최대 크기는 512바이트이며, 링크가 포함된 끝부분이 \
            90바이트를 차지합니다. 네트워크 전송 없이 보낼 수 있습니다.
            """,
            "使用网络发送时，此行将占用600字节；上限为512字节，而带有链接的结尾部分占用90字节。可以不使用网络发送，直接发送命令。",
        ])
        Self.expectFourTexts { NetworkOutputRefusal.windows.message }
        Self.expectFourTexts { NetworkOutputRefusal.invalidSuffix.message }
        Self.expectFourTexts { NetworkOutputLine.loopbackForwardHint(port: 8080).explanation }
        #expect(Set(texts { NetworkOutputLine.loopbackForwardHint(port: 8080).command }).count == 1)
    }

    @Test func linkStatesAreTranslated() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        func phase(_ phase: NetworkTicketPhase) -> [String] { texts { phase.text(now: now, time: { _ in "12:30" }) } }
        let phases: [NetworkTicketPhase] = [
            .open(expiresAt: now), .open(expiresAt: now + 9), .used(receivedAt: now),
            .used(receivedAt: now, laterPostRefused: true), .cancelledByServerStop,
        ]
        for item in phases { Self.expectFourTexts { item.text(now: now, time: { _ in "12:30" }) } }
        #expect(phase(.open(expiresAt: now + 9)).suffix(2) == [
            """
            일회성 링크이며 12:30에 만료됩니다. 컴퓨터에서 명령어를 실행하면 출력이 이 iPhone에 도착하고, 사용자가 검토한 후에 \
            모델로 보냅니다. 링크는 비밀이지만 명령어가 실행되는 동안 컴퓨터의 ‘ps’에 표시되며, 줄을 복사하면 유니버설 \
            클립보드를 통해 전달됩니다(2분). 다른 프로그램이 먼저 사용하면 경고가 표시됩니다.
            """,
            """
            一次性链接，将于12:30过期。在电脑上运行命令后，输出会到达此iPhone，由你检查后再发送给模型。链接是保密的，\
            但命令运行期间会显示在电脑的“ps”中；如果拷贝此行，链接还会经过通用剪贴板（2分钟）。\
            如果其他程序先使用了链接，你会看到警告。
            """,
        ])
    }

    @Test func receivedOutputLinesAreTranslated() throws {
        let facts = IncomingOutputFacts(label: "3.1 git", peer: "10.0.0.2", receivedBytes: 18, exitStatus: 0,
                                        invalidSequences: 3, peerMatchesLock: false, laterPostRefused: true)
        let paste = try #require(NetworkPaste.make(text: "ok", facts: facts, command: nil))
        #expect(texts { paste.provenanceLines.joined(separator: "\n") } == [
            """
            Enlace: «3.1 git»\nEnviada desde: 10.0.0.2\nRecibidos: 18 bytes\nEstado de salida: 0\n\
            Secuencias UTF-8 no válidas sustituidas: 3\nRecortada: no
            """,
            """
            Link: “3.1 git”\nSent from: 10.0.0.2\nReceived: 18 bytes\nExit status: 0\n\
            Invalid UTF-8 sequences replaced: 3\nTruncated: no
            """,
            "링크: ‘3.1 git’\n보낸 곳: 10.0.0.2\n수신: 18바이트\n종료 상태: 0\n대치된 잘못된 UTF-8 시퀀스: 3개\n잘림: 아니요",
            "链接：“3.1 git”\n发送自：10.0.0.2\n已接收：18字节\n退出状态：0\n已替换的无效UTF-8序列：3个\n已截断：否",
        ])
        #expect(paste.warnings.count == 2)
        for index in paste.warnings.indices { Self.expectFourTexts { paste.warnings[index] } }
        Self.expectFourTexts { NetworkPaste.emptyMessage }

        var queue = IncomingOutputQueue<QueuedOutput>()
        for id in 1...18 { queue.append(QueuedOutput(id: id)) }
        #expect(texts { queue.badgeText ?? "" } == [
            "16 salidas recibidas (se descartaron 2 antiguas)", "16 outputs received (2 old ones dropped)",
            "받은 출력 16개(오래된 출력 2개 폐기됨)", "已收到16个输出（已丢弃2个旧输出）",
        ])
    }

    // MARK: Linking a Mac

    @Test func linkingAnswersAreTranslated() throws {
        for refusal in WorkerEnrollmentRefusal.allCases { Self.expectFourTexts { refusal.message } }
        let id = try #require(UUID(uuidString: "12345678-0000-0000-0000-000000000000"))
        let errors: [WorkerEnrollmentClientError] = [
            .refused(.denied), .invalidName, .closed, .timedOut, .unexpectedReply, .invalidGrant(keyID: id),
            .transport("NWError"), .cancelled,
        ]
        for error in errors { Self.expectFourTexts { error.message } }
        #expect(texts { WorkerEnrollmentClientError.invalidGrant(keyID: id).message } == [
            """
            El iPhone devolvió una clave que no corresponde a esta solicitud; no se guardó. Revoca en el iPhone la clave \
            con id 12345678 (Servidor web › Claves API).
            """,
            """
            The iPhone returned a key that does not belong to this request; it was not saved. On the iPhone, revoke the \
            key with id 12345678 (Web Server › API Keys).
            """,
            """
            iPhone이 이 요청에 해당하지 않는 키를 보냈으며, 키는 저장되지 않았습니다. iPhone에서 다음 ID의 키를 철회하십시오: \
            12345678(웹 서버 › API 키).
            """,
            "iPhone返回的密钥与此请求不符；密钥未保存。请在iPhone上撤销ID为12345678的密钥（“网页服务器”›“API密钥”）。",
        ])
    }

    // MARK: Bluetooth keyboard

    @Test func keyboardScreenTextsAreTranslated() {
        #expect(texts { BluetoothKeyboardText.focusWarning }.suffix(2) == [
            """
            텍스트는 컴퓨터에서 초점이 있는 윈도우에 입력됩니다. Return 키는 절대 누르지 않습니다. 컴퓨터에서 명령어를 확인한 후 \
            직접 Return 키를 누르십시오. iPhone은 출력을 볼 수 없습니다.
            """,
            """
            文本会输入到电脑上当前获得焦点的窗口中。App绝不会按下Return键：请在电脑上检查命令，然后自行按下Return键。\
            iPhone看不到输出。
            """,
        ])
        Self.expectFourTexts { BluetoothKeyboardText.layoutWarning }
        Self.expectFourTexts { BluetoothKeyboardText.probeFooter }
        Self.expectFourTexts { BluetoothKeyboardText.pairing }
        for isOn in [nil, true, false] as [Bool?] { Self.expectFourTexts { BluetoothKeyboardText.capsLock(isOn: isOn) } }
        #expect(texts { BluetoothKeyboardText.connection(subscribers: 2, isAdvertising: false, isActive: true) }.suffix(2)
            == ["컴퓨터 2대 연결됨", "已连接2台电脑"])
        #expect(texts { BluetoothKeyboardText.probeTyped(layoutTitle: "ABC") }.suffix(2) == [
            "테스트를 입력했습니다(ABC). 문자를 하나씩 비교하십시오. Return 키를 누르지 마십시오.",
            "已输入测试内容（ABC）。请逐个字符进行比较；请勿按下Return键。",
        ])
        #expect(texts { BluetoothKeyboardText.probeProgress(sent: 3, total: 9) } == [
            "Tecleando la prueba… 3/9", "Typing the test… 3/9", "테스트를 입력하는 중(3/9)…", "正在输入测试内容（3/9）…",
        ])
        #expect(texts { BluetoothKeyboardText.serviceState(acceptedWithFullUUID: true, failed: false) }
            == ["aceptado con UUID de 128 bits", "accepted with 128-bit UUID", "128비트 UUID로 수락됨", "已接受（128位UUID）"])
        #expect(texts { BluetoothKeyboardText.service(.battery) }
            == ["Batería 180F", "Battery 180F", "배터리 180F", "电池（180F）"])
    }

    @Test func inputSourceIsQuotedOnce() {
        func choice(_ layout: HostKeyboardLayout) -> [String] {
            texts {
                BluetoothKeyboardText.inputSourceFooter(layout)
                    .replacingOccurrences(of: BluetoothKeyboardText.unsupportedVariants, with: "")
            }.suffix(2)
        }
        #expect(choice(.macSpanishISO)
            == ["컴퓨터에서 다음 입력 소스를 선택하십시오: ‘스페인’(스페인어 - ISO 레이아웃). ",
                "请在电脑上选择输入法：“西班牙”（西班牙语 - ISO布局）。"])
        #expect(choice(.windowsLatinAmerican)
            == ["컴퓨터에서 다음 입력 소스를 선택하십시오: ‘라틴 아메리카(0000080A)’. ",
                "请在电脑上选择输入法：“拉丁美洲（0000080A）”。"])
        #expect(choice(.linuxSpanish)
            == ["컴퓨터에서 다음 입력 소스를 선택하십시오: ‘xkb es’ 레이아웃. ", "请在电脑上选择输入法：“xkb es”布局。"])
    }

    @Test func layoutsSayWhatWasVerified() {
        for layout in HostKeyboardLayout.all {
            Self.expectFourTexts { layout.title }
            Self.expectFourTexts { layout.verification.summary }
        }
        let partial = LayoutVerification(verifiedCharacters: ["a"], evidence: nil)
        #expect(texts { partial.summary }.suffix(2) == [
            "하드웨어에서 95자 중 1자를 확인했습니다. 나머지는 확인하지 않았습니다.", "已在硬件上验证1个字符，共95个。其余字符未验证。",
        ])
    }

    private static func expectFourTexts(_ body: () -> String) {
        let all = texts(body)
        #expect(Set(all).count == 4 && hasHangul(all[2]) && hasHan(all[3]), "\(all)")
    }
}
