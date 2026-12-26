import SwiftUI
import TerminalBridgeKit

/// A fenced block of a reply. Shell lines get their own row with send and copy buttons; other lines are shown
/// verbatim, without buttons: only a `CommandCandidate` goes through the outgoing-line checks.
struct CommandBlockView: View {
    let block: CodeBlock
    let entry: TerminalEntry
    @ObservedObject var chat: TerminalChatViewModel
    @ObservedObject var bridge: BridgeServer
    @ObservedObject var keyboard: BluetoothKeyboard
    let webServer: WebServerController

    private struct BlockLine: Identifiable {
        let id: Int
        let text: String
        let candidate: CommandCandidate?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !block.language.isEmpty {
                Text(verbatim: block.language)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }
            ForEach(lines) { line in
                if let candidate = line.candidate {
                    CommandLineRow(
                        candidate: candidate,
                        position: position(of: candidate),
                        isPossiblyTruncated: entry.possiblyTruncated.contains(candidate.id),
                        offersCapture: entry.role != .capture,
                        orderNote: orderNote(for: candidate),
                        chat: chat,
                        bridge: bridge,
                        keyboard: keyboard,
                        webServer: webServer
                    )
                } else {
                    VerbatimCommandText(text: line.text, isSecondary: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if !block.isShell {
                Text("Bloque marcado como «\(block.language)», no como shell: no se puede escribir desde aquí.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !block.isClosed {
                Text("El bloque no se cerró: la respuesta puede estar incompleta.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 10))
    }

    private var lines: [BlockLine] {
        let byLine = Dictionary(uniqueKeysWithValues: block.candidates.map { ($0.lineIndex, $0) })
        return block.lines.indices.compactMap { index in
            makeLine(index: index, candidate: byLine[index])
        }
    }

    private func makeLine(index: Int, candidate: CommandCandidate?) -> BlockLine? {
        let text = block.lines[index]
        if candidate == nil && text.trimmingCharacters(in: .whitespaces).isEmpty { return nil }
        return BlockLine(id: index, text: text, candidate: candidate)
    }

    /// Over the whole reply, whose lines may be spread over several blocks. The app's own lines carry no note.
    private func orderNote(for candidate: CommandCandidate) -> String? {
        guard entry.role == .assistant else { return nil }
        return CommandBatchGate.note(
            for: candidate.id, in: entry.segments.flatMap { TerminalChatViewModel.candidates(in: $0) })
    }

    private func position(of candidate: CommandCandidate) -> String {
        "\(entry.replyOrdinal).\(entry.candidateIndex[candidate.id] ?? candidate.lineIndex)"
    }
}

/// One command line: the exact text that would be typed with its icon buttons (one send per available channel,
/// copy, and the "Más" menu: capture, network send, read-back line), its warnings and each channel's status.
struct CommandLineRow: View {
    let candidate: CommandCandidate
    /// "<reply>.<line>", used in the accessibility identifiers.
    let position: String
    let isPossiblyTruncated: Bool
    /// False for the app's own read-back and cleanup lines: capturing them would only nest captures.
    let offersCapture: Bool
    /// Set when an earlier line of the reply should be sent, and its output pasted, first.
    let orderNote: String?
    @ObservedObject var chat: TerminalChatViewModel
    @ObservedObject var bridge: BridgeServer
    @ObservedObject var keyboard: BluetoothKeyboard
    let webServer: WebServerController
    @AppStorage(KeyboardLayoutPreference.hostOSKey) private var hostOSRaw = KeyboardLayoutPreference.defaultHostOS
    @AppStorage(KeyboardLayoutPreference.layoutKey) private var layoutRaw = ""
    @AppStorage(WarningPreferences.defaultsKey) private var silenced = WarningPreferences.nothingSilenced

    static var networkNote: String {
        String(localized: "El ordenador envía a este iPhone la salida y los errores (de la última orden si hay una tubería) por http sin cifrar. La orden se ejecuta dentro de una tubería, por eso cd, export y similares no se permiten. Nada llega al modelo hasta que lo revises.")
    }

    private var sendState: CommandSendState { chat.sendState(for: candidate) }
    private var capture: CaptureLines? { chat.captures[candidate.id] }
    private var network: NetworkOutputLine? { chat.networkLines[candidate.id] }
    private var layout: HostKeyboardLayout {
        KeyboardLayoutPreference.resolve(hostOSRaw: hostOSRaw, layoutRaw: layoutRaw)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Verbatim and never truncated: the owner must see the whole line that will be typed.
            if capture == nil && network == nil {
                VStack(alignment: .leading, spacing: 6) {
                    CommandCodeRow(
                        text: candidate.text, textIdentifier: "command.text.\(position)", buttonsSortPriority: -1
                    ) { actionCluster }
                    warningsAndNotes
                }
                .accessibilityElement(children: .contain)
            } else {
                VerbatimCommandText(text: candidate.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("command.text.\(position)")
                warningsAndNotes
            }
            captureSection
            networkSection
            statusText
            if CommandRowActions.showsKeyboardStatus(
                keyboardActive: keyboard.isActive, keyboard: chat.keyboardState(for: candidate)
            ) {
                keyboardControls(.status)
            }
            ClipboardLineControls(candidate: candidate, position: position, chat: chat, silenced: $silenced)
            if isTypeable, let reason = channelOffer.unavailableReason {
                Text(verbatim: reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("command.noChannel.\(position)")
            }
        }
        .alert(confirmationTitle, isPresented: confirmationBinding) {
            confirmationButtons
        } message: {
            Text(verbatim: confirmationMessage)
        }
    }

    // MARK: Pieces

    /// The original's rules, any the capture wrapper adds (none today, pinned by a kit test), and those the helper
    /// reports.
    private var warningRules: [RiskyRule] {
        CommandWriteFlow.visibleWarnings(for: sendState, local: localWarnings).compactMap(RiskyRule.init(rawValue:))
    }

    private var lineCaution: LineCaution {
        chat.caution(for: candidate)
    }

    @ViewBuilder
    private var warningsAndNotes: some View {
        if !warningRules.isEmpty || lineCaution.requiresConfirmation {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { cautionChips; warningChips }
                VStack(alignment: .leading, spacing: 4) { cautionChips; warningChips }
            }
        }
        notes
    }

    /// The web mark first: it says where the line came from, the rest say what it does.
    @ViewBuilder
    private var cautionChips: some View {
        if lineCaution.fromWebTurn {
            Label(LineCautionText.chip(lineCaution), systemImage: "globe")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .foregroundStyle(.purple)
                .background(.purple.opacity(0.15), in: Capsule())
                .accessibilityLabel(Text(verbatim: LineCautionText.chipAccessibility(lineCaution)))
                .accessibilityIdentifier("command.webOrigin.\(position)")
        }
        ForEach(lineCaution.egress, id: \.self) { rule in
            Label(rule.title, systemImage: "network")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .foregroundStyle(.orange)
                .background(.orange.opacity(0.15), in: Capsule())
                .accessibilityLabel(Text(verbatim: AppLanguage.current.labelled(rule.title, rule.explanation)))
                .accessibilityIdentifier("command.egress.\(position).\(rule.rawValue)")
        }
    }

    private var warningChips: some View {
        ForEach(warningRules, id: \.self) { rule in
            let asks = silenced.asks(about: rule)
            Label(rule.title, systemImage: asks ? "exclamationmark.triangle.fill" : CommandWarningText.silencedSymbol)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .foregroundStyle(.orange)
                .background(.orange.opacity(0.15), in: Capsule())
                .accessibilityLabel(Text(verbatim: asks
                    ? rule.title : CommandWarningText.silencedChipAccessibility(rule)))
                .accessibilityIdentifier("command.warning.\(position).\(rule.id)")
        }
    }

    @ViewBuilder
    private var notes: some View {
        if candidate.isPartOfMultilineCommand {
            Text(verbatim: CommandCandidate.multilineNote)
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
        ForEach(Array(candidate.violations.enumerated()), id: \.offset) { item in
            Text(verbatim: item.element.displayMessage)
                .font(.caption)
                .foregroundStyle(.red)
        }
        if isPossiblyTruncated {
            Text("La respuesta terminó dentro del bloque: esta línea puede estar cortada.")
                .font(.caption)
                .foregroundStyle(.red)
        }
        if let orderNote {
            Text(verbatim: orderNote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("command.orderNote.\(position)")
        }
        if let macOnlyRefusal {
            Text(verbatim: macOnlyRefusal)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("command.channelRefusal.\(position)")
        }
    }

    @ViewBuilder
    private var captureSection: some View {
        if let capture {
            VStack(alignment: .leading, spacing: 4) {
                Text("Se enviará:")
                    .font(.caption.weight(.semibold))
                CommandCodeRow(
                    text: capture.wrapped, isSecondary: true, textIdentifier: "command.captureLine.\(position)"
                ) { actionCluster }
                Text("Archivo en el ordenador: \(capture.filePath)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: CaptureNote.text(for: capture.host))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("command.capture.section.\(position)")
        } else if let refusal = chat.captureRefusals[candidate.id] {
            Text("Sin captura: \(refusal)")
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("command.captureRefusal.\(position)")
        }
    }

    @ViewBuilder
    private var networkSection: some View {
        if let network {
            VStack(alignment: .leading, spacing: 4) {
                Text("Se enviará:")
                    .font(.caption.weight(.semibold))
                CommandCodeRow(
                    text: network.line, isSecondary: true, textIdentifier: "command.networkLine.\(position)"
                ) { actionCluster }
                Text(verbatim: AppLanguage.current.sentences([
                    String(localized: "\(network.line.utf8.count) de \(CommandTextPolicy.maxBytes) bytes."), Self.networkNote
                ]))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let port = webServer.loopbackIngestPort {
                    let hint = NetworkOutputLine.loopbackForwardHint(port: port)
                    Text(verbatim: hint.explanation)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    VerbatimCommandText(text: hint.command, isSecondary: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("command.networkForward.\(position)")
                }
                networkPhaseText
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("command.network.section.\(position)")
        } else if chat.networkPending.contains(candidate.id) {
            HStack(spacing: 6) {
                ProgressView()
                Text("Creando el enlace de un solo uso…")
                    .font(.caption)
            }
        } else {
            if let refusal = chat.networkRefusals[candidate.id] {
                Text(verbatim: refusal)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("command.networkRefusal.\(position)")
            }
            networkPhaseText
        }
    }

    @ViewBuilder
    private var networkPhaseText: some View {
        if let phase = chat.networkPhases[candidate.id] {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(verbatim: phase.text(now: context.date, time: WebServerView.timeFormatter.string(from:)))
                    .font(.caption)
                    .foregroundStyle(Self.phaseTint(phase, now: context.date))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("command.networkState.\(position)")
            }
        }
    }

    private static func phaseTint(_ phase: NetworkTicketPhase, now: Date) -> Color {
        switch phase {
        case .open where phase.isExpired(now: now), .cancelledByServerStop, .used(_, true): .orange
        case .open: .secondary
        case .used: .green
        }
    }

    private var moreMenu: some View {
        Menu {
            if offersCapture {
                Toggle(isOn: captureBinding) {
                    Label("Capturar salida", systemImage: "tray.and.arrow.down")
                }
                .disabled(!canToggleCapture || network != nil)
                .accessibilityIdentifier("command.capture.\(position)")
            }
            if offersCapture, webServer.ingestEndpoint != nil || network != nil {
                Toggle(isOn: networkBinding) {
                    Label("Enviar salida al iPhone por red", systemImage: "network")
                }
                .disabled(!canToggleNetwork)
                .accessibilityIdentifier("command.network.\(position)")
            }
            if let capture, chat.wasSent(capture) {
                Button {
                    chat.appendReadBack(for: capture)
                } label: {
                    Label("Línea para recuperar la salida", systemImage: "arrow.uturn.backward")
                }
                .accessibilityIdentifier("command.readBack.\(position)")
            }
        } label: {
            Image(systemName: CommandRowActions.moreSymbol)
                .font(.body)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .accessibilityLabel(Text(verbatim: CommandRowActions.moreLabel))
        .accessibilityHint(Text(verbatim: captureHint))
        .accessibilityIdentifier("command.more.\(position)")
    }

    /// Send buttons for every available channel, copy, then the menu; always acts on the outgoing line.
    @ViewBuilder
    private var actionCluster: some View {
        if channelOffer.channels.contains(.keyboard) {
            keyboardControls(.button)
        }
        if channelOffer.channels.contains(.helper) {
            helperButton
        }
        copyButton
        if hasMenuItems {
            moreMenu
        }
    }

    private var helperButton: some View {
        CommandIconButton(
            symbol: SendChannel.helper.symbol,
            label: SendChannel.helper.accessibilityLabel(CommandIconPhase(helper: sendState)),
            hint: blockedReason
                ?? (isKeyboardBusy ? String(localized: "Esta línea se está tecleando por Bluetooth.")
                    : String(localized: "Escribe la orden en la Mac sin pulsar Enter.")),
            isInFlight: CommandIconPhase(helper: sendState) == .inFlight,
            successID: CommandRowActions.successID(helper: sendState),
            action: primaryAction
        )
        .disabled(!canTap)
        .disabled(isKeyboardBusy)
        .accessibilityIdentifier("command.write.\(position)")
    }

    private var copyButton: some View {
        let copyState = chat.clipboardState(for: candidate)
        return CommandIconButton(
            symbol: CommandRowActions.copySymbol,
            label: CommandRowActions.copyLabel,
            hint: ClipboardCopyFlow.blockedReason(
                copyState,
                helper: chat.helperActivity(for: candidate),
                keyboard: chat.keyboardActivity(for: candidate),
                isTypeable: isTypeable
            ) ?? String(localized: "Copia la orden al portapapeles para pegarla en la Mac."),
            successID: CommandRowActions.successID(clipboard: copyState),
            announcement: CommandRowActions.copiedAnnouncement
        ) {
            chat.requestCopy(for: candidate, silenced: silenced)
        }
        .disabled(!canCopy)
        .accessibilityIdentifier("command.copy.\(position)")
    }

    private func keyboardControls(_ section: KeyboardLineControls.Part) -> some View {
        KeyboardLineControls(
            candidate: candidate,
            position: position,
            isTypeable: isOutgoingReady,
            helper: HelperLineActivity(sendState),
            layout: layout,
            section: section,
            chat: chat,
            keyboard: keyboard,
            silenced: $silenced
        )
    }

    private var channelOffer: SendChannelOffer {
        SendChannelOffer.make(
            helperConnected: bridge.isConnected,
            helperInFlight: CommandRowActions.isInFlight(helper: sendState),
            keyboardActive: keyboard.isActive,
            keyboardInFlight: CommandRowActions.isInFlight(keyboard: chat.keyboardState(for: candidate))
        )
    }

    private var hasMenuItems: Bool {
        if offersCapture { return true }
        guard let capture else { return false }
        return chat.wasSent(capture)
    }

    @ViewBuilder
    private var statusText: some View {
        switch sendState {
        case .sent(_, let ack, let target):
            sentStatus(ack, target: target)
                .accessibilityIdentifier("command.state.\(position)")
        case .failed(_, let reason, _):
            Text(verbatim: reason)
                .font(.caption)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("command.state.\(position)")
        case .idle, .confirming, .sending:
            EmptyView()
        }
    }

    @ViewBuilder
    private func sentStatus(_ ack: WriteAck, target: String) -> some View {
        switch ack.result {
        case .typed where ack.verified:
            Text("Escrito en \(target) · verificado. Pulsa Enter en la Mac para ejecutarla.")
                .font(.caption)
                .foregroundStyle(.green)
                .fixedSize(horizontal: false, vertical: true)
        case .typed:
            // Copy mode cannot be detected before typing, so an unverified write is a visible warning.
            Text("Escrito en \(target) · no verificado: puede haber ido a un aviso o al modo copia de screen. Revisa la terminal antes de pulsar Enter.")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        case .alreadyTyped:
            Text("Ya estaba escrito en \(target); no se escribió otra vez.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        case .unrecognized(let value):
            Text("Respuesta desconocida de la Mac: \(value)")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }

    // MARK: Behaviour

    /// The line's own gates (policy, multi-line, possibly cut), unchanged from before the capture existed.
    private var isLineTypeable: Bool {
        candidate.isTypeable && !isPossiblyTruncated
    }

    /// The outgoing line (original or wrapped) passed the safeguards on both texts.
    private var isOutgoingReady: Bool {
        guard isLineTypeable, case .success = chat.outgoingLine(for: candidate) else { return false }
        return true
    }

    /// The helper and Universal Clipboard only reach a Mac, so a Linux or Windows capture cannot use them.
    private var macOnlyRefusal: String? {
        CaptureToggle.channelRefusal(capture: capture, channelReachesOnlyMac: true)
    }

    private var isTypeable: Bool {
        isOutgoingReady && macOnlyRefusal == nil
    }

    private var localWarnings: [String] {
        chat.localWarnings(for: candidate)
    }

    private var canToggleCapture: Bool {
        isLineTypeable && chat.canChangeCapture(for: candidate)
    }

    private var captureHint: String {
        if !isLineTypeable { return String(localized: "Esta línea no se puede enviar.") }
        if !offersCapture { return String(localized: "Línea para recuperar la salida.") }
        if !chat.canChangeCapture(for: candidate) {
            return String(localized: "La captura solo se cambia antes de enviar la línea por cualquier canal.")
        }
        return String(localized: "Capturar la salida y otras opciones.")
    }

    private var canToggleNetwork: Bool {
        guard isLineTypeable, chat.canChangeNetwork(for: candidate) else { return false }
        // Turning off is always offered; turning on needs a listening server.
        return network != nil || webServer.ingestEndpoint != nil
    }

    private var networkBinding: Binding<Bool> {
        Binding(
            get: { network != nil },
            set: { _ in
                chat.toggleNetworkOutput(for: candidate, position: position, host: layout.host, server: webServer)
            }
        )
    }

    private var captureBinding: Binding<Bool> {
        Binding(
            get: { capture != nil },
            set: { _ in chat.toggleCapture(for: candidate, host: layout.host) }
        )
    }

    private var canCopy: Bool {
        ClipboardCopyFlow.canTap(
            chat.clipboardState(for: candidate),
            helper: chat.helperActivity(for: candidate),
            keyboard: chat.keyboardActivity(for: candidate),
            isTypeable: isTypeable
        )
    }

    /// Why the button is off, when it is not obvious from the notes above.
    private var blockedReason: String? {
        CommandWriteFlow.blockedReason(sendState, isTypeable: isTypeable, isConnected: bridge.isConnected)
    }

    private var canTap: Bool {
        CommandWriteFlow.canTap(sendState, isTypeable: isTypeable, isConnected: bridge.isConnected)
    }

    /// The two outputs never type the same line at once.
    private var isKeyboardBusy: Bool {
        switch chat.keyboardState(for: candidate) {
        case .confirming, .typing: true
        case .idle, .typed, .failed: false
        }
    }

    /// The last two outputs pasted for this command are equal.
    private var repeatsWithoutChange: Bool {
        CommandBatchGate.lastAttemptChangedNothing(candidate.text, pastes: chat.conversation.stores.pasteRecords)
    }

    private func primaryAction() {
        let step = CommandWriteFlow.step(for: sendState, localWarnings: localWarnings, caution: lineCaution,
                                         silenced: silenced, newID: UUID.init)
        switch CommandBatchGate.step(step, afterNoChange: repeatsWithoutChange) {
        case .write(let writeID, let acknowledged):
            chat.write(candidate, writeID: writeID, acknowledged: acknowledged, confirmedCaution: nil, bridge: bridge)
        case .confirm(let writeID):
            chat.beginConfirmation(for: candidate, writeID: writeID)
        case .nothing:
            break
        }
    }

    // MARK: Confirmation

    private var pending: CommandConfirmation? {
        CommandWriteFlow.confirmation(for: sendState, localWarnings: localWarnings, caution: lineCaution,
                                      silenced: silenced)
    }

    private var confirmationBinding: Binding<Bool> {
        Binding(
            get: { pending != nil },
            set: { isShown in
                if !isShown { chat.cancelConfirmation(for: candidate) }
            }
        )
    }

    private var mainReason: CommandConfirmation.Headline {
        pending?.mainReason(repeatsWithoutChange: repeatsWithoutChange) ?? .caution
    }

    private var confirmationTitle: String {
        switch mainReason {
        case .noChange: CommandBatchGate.noChangeTitle
        case .rewrite: String(localized: "¿Escribir de nuevo?")
        case .warnings: String(localized: "Esta orden tiene avisos")
        case .caution: LineCautionText.title(pending?.caution ?? .none)
        }
    }

    private var confirmationMessage: String {
        let lead: String? = switch mainReason {
        case .noChange: CommandBatchGate.noChangeMessage
        case .rewrite: String(localized: "Se escribirá otra vez en la terminal.")
        case .warnings, .caution: nil
        }
        let tail = String(localized: "Se escribe sin pulsar Enter: revísala en la Mac antes de ejecutarla.")
        let cautions = LineCautionText.lines(pending?.caution ?? .none)
        let lines = [lead].compactMap { $0 } + cautions + (pending?.warningLines ?? []) + [tail]
        return (lines + [pending?.silencingNote].compactMap { $0 }).joined(separator: "\n")
    }

    @ViewBuilder
    private var confirmationButtons: some View {
        // Values are captured now: the alert may reset the state before the button action runs.
        if let pending {
            Button(pending.isPlain ? "Escribir" : "Escribir igualmente", role: pending.isPlain ? nil : .destructive) {
                write(pending)
            }
            if !pending.kindsToSilence.isEmpty {
                Button(CommandWarningText.writeAndSilence, role: .destructive) {
                    write(pending)
                    silenced.silence(pending.kindsToSilence)
                }
            }
        }
        Button("Cancelar", role: .cancel) {
            chat.cancelConfirmation(for: candidate)
        }
    }

    private func write(_ confirmed: CommandConfirmation) {
        chat.write(candidate, writeID: confirmed.writeID, acknowledged: confirmed.acknowledged,
                   confirmedCaution: confirmed.caution, bridge: bridge)
    }
}

/// The Bluetooth keyboard side of one line: its icon buttons, or its status and its own confirmation dialog.
struct KeyboardLineControls: View {
    /// The buttons sit in the row's trailing cluster, the status under the row; the dialog stays with the status.
    enum Part {
        case button
        case status
    }

    let candidate: CommandCandidate
    let position: String
    let isTypeable: Bool
    let helper: HelperLineActivity
    let layout: HostKeyboardLayout
    let section: Part
    @ObservedObject var chat: TerminalChatViewModel
    @ObservedObject var keyboard: BluetoothKeyboard
    @Binding var silenced: WarningPreferences

    static var optionNotice: String {
        String(localized: "Esta orden usa la tecla Opción. Si Terminal tiene «Usar Opción como tecla Meta», llegará como Escape más una tecla y puede alterar o enviar la línea.")
    }

    private var sendState: KeyboardSendState { chat.keyboardState(for: candidate) }

    var body: some View {
        switch section {
        case .button: buttons
        case .status: status
        }
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 6) {
            statusText
            if let refusal = previewRefusal {
                Text(verbatim: refusal)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("command.bluetoothRefusal.\(position)")
            } else if let blockedReason {
                Text(verbatim: blockedReason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .alert(confirmationTitle, isPresented: confirmationBinding) {
            confirmationButtons
        } message: {
            Text(verbatim: confirmationMessage)
        }
    }

    // MARK: Pieces

    @ViewBuilder
    private var buttons: some View {
        if case .typing = sendState {
            CommandIconButton(symbol: "stop.fill", label: String(localized: "Detener el tecleo"), role: .destructive) {
                keyboard.cancelTyping(.cancelled)
            }
            .foregroundStyle(.red)
            .accessibilityIdentifier("command.bluetoothStop.\(position)")
        }
        CommandIconButton(
            symbol: SendChannel.keyboard.symbol,
            label: SendChannel.keyboard.accessibilityLabel(CommandIconPhase(keyboard: sendState)),
            hint: blockedReason ?? previewRefusal
                ?? String(localized: "Teclea la orden en la ventana con el foco del ordenador, sin pulsar Enter."),
            isInFlight: CommandIconPhase(keyboard: sendState) == .inFlight,
            successID: CommandRowActions.successID(keyboard: sendState),
            action: primaryAction
        )
        .disabled(!canTap)
        .accessibilityIdentifier("command.bluetooth.\(position)")
    }

    @ViewBuilder
    private var statusText: some View {
        switch sendState {
        case .typing(_, let sent, let total):
            Text("Tecleando… \(sent)/\(total)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("command.bluetoothState.\(position)")
        case .typed(_, let layoutID, _, let unverified):
            VStack(alignment: .leading, spacing: 2) {
                Text("Tecleado por Bluetooth (\(HostKeyboardLayout.layout(layoutID).title)). Compruébalo en el ordenador antes de pulsar Enter.")
                    .foregroundStyle(.green)
                if !unverified.isEmpty {
                    Text("Incluye caracteres no verificados en esta distribución: \(unverified)")
                        .foregroundStyle(.orange)
                }
            }
            .font(.caption)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("command.bluetoothState.\(position)")
        case .failed(_, let reason, _):
            Text(verbatim: reason)
                .font(.caption)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("command.bluetoothState.\(position)")
        case .idle, .confirming:
            EmptyView()
        }
    }

    // MARK: Behaviour

    private var localWarnings: [String] {
        chat.localWarnings(for: candidate)
    }

    private var lineCaution: LineCaution {
        chat.caution(for: candidate)
    }

    /// The plan the outgoing line (original or capture) would get now, warnings taken as acknowledged; nil for
    /// lines the helper rules reject.
    private var preview: Result<KeyboardTypingPlan, KeyboardTypingRefusal>? {
        guard isTypeable else { return nil }
        return chat.keyboardPreview(for: candidate, layout: layout)
    }

    /// Shown before any tap: the whole line is refused when one character cannot be typed on this layout, or
    /// when its capture was built for another system.
    private var previewRefusal: String? {
        if isTypeable, let reason = chat.keyboardChannelRefusal(for: candidate, layout: layout) { return reason }
        guard case .failure(let refusal)? = preview else { return nil }
        return refusal.displayMessage
    }

    private var isEncodable: Bool {
        guard case .success? = preview, chat.keyboardChannelRefusal(for: candidate, layout: layout) == nil else {
            return false
        }
        return true
    }

    private var needsOptionNotice: Bool {
        guard case .success(let plan)? = preview else { return false }
        return chat.needsOptionNotice(usesOptionChords: plan.usesOptionChords, keyboard: keyboard)
    }

    private var canTap: Bool {
        KeyboardWriteFlow.canTap(sendState, helper: helper, isTypeable: isEncodable, readiness: keyboard.readiness)
    }

    private var blockedReason: String? {
        KeyboardWriteFlow.blockedReason(sendState, helper: helper, isTypeable: isEncodable, readiness: keyboard.readiness)
    }

    private func primaryAction() {
        let step = KeyboardWriteFlow.step(
            for: sendState,
            helper: helper,
            localWarnings: localWarnings,
            caution: lineCaution,
            needsOptionNotice: needsOptionNotice,
            silenced: silenced,
            newID: UUID.init
        )
        switch step {
        case .write(let jobID, let acknowledged):
            chat.typeOverBluetooth(
                candidate, jobID: jobID, acknowledged: acknowledged, confirmedCaution: nil,
                expectedLayout: layout.id, layout: layout, keyboard: keyboard
            )
        case .confirm(let jobID):
            chat.beginKeyboardConfirmation(for: candidate, jobID: jobID, layoutID: layout.id)
        case .nothing:
            break
        }
    }

    // MARK: Confirmation

    private var pending: KeyboardConfirmation? {
        KeyboardWriteFlow.confirmation(
            for: sendState, helper: helper, localWarnings: localWarnings, caution: lineCaution,
            needsOptionNotice: needsOptionNotice, silenced: silenced
        )
    }

    private var confirmationBinding: Binding<Bool> {
        Binding(
            get: { pending != nil },
            set: { isShown in
                if !isShown { chat.cancelKeyboardConfirmation(for: candidate) }
            }
        )
    }

    private var confirmationTitle: String {
        switch pending?.mainReason ?? .optionChords {
        case .warnings: String(localized: "Esta orden tiene avisos")
        case .caution: LineCautionText.title(pending?.caution ?? .none)
        case .afterPartialTyping: String(localized: "¿Teclear otra vez tras un corte?")
        case .retype: String(localized: "¿Teclear de nuevo?")
        case .optionChords: String(localized: "Esta orden usa la tecla Opción")
        }
    }

    private var confirmationMessage: String {
        guard let pending else { return "" }
        let leads = LineCautionText.lines(pending.caution) + pending.causes.compactMap { Self.lead($0) }
        let confirmed = HostKeyboardLayout.layout(pending.layoutID)
        let target = String(localized: "Se teclea con la distribución «\(confirmed.title)» de \(confirmed.host.title), en la ventana que tenga el foco en el ordenador y sin pulsar Enter: revísala allí antes de ejecutarla.")
        return (leads + pending.warningLines + [target] + [pending.silencingNote].compactMap { $0 })
            .joined(separator: "\n")
    }

    private static func lead(_ cause: KeyboardConfirmation.Prompt) -> String? {
        switch cause {
        case .warnings: nil
        case .retype: String(localized: "Esta línea ya se tecleó por Bluetooth; se tecleará otra vez.")
        case .afterPartialTyping:
            String(localized: "El intento anterior se cortó: borra en el ordenador el texto a medias antes de seguir.")
        case .helperAlreadyTyped: String(localized: "Esta línea ya se escribió con el ayudante de la Mac.")
        case .helperMayHaveTyped:
            String(localized: "El ayudante de la Mac falló al escribir esta línea y pudo haberla escrito: revisa el prompt.")
        case .optionChords: optionNotice
        case .webOrigin, .egress: nil
        }
    }

    @ViewBuilder
    private var confirmationButtons: some View {
        // Values are captured now: the alert may reset the state before the button action runs.
        if let pending {
            Button(pending.isPlain ? "Teclear" : "Teclear igualmente", role: pending.isPlain ? nil : .destructive) {
                type(pending)
            }
            if !pending.kindsToSilence.isEmpty {
                Button(CommandWarningText.typeAndSilence, role: .destructive) {
                    type(pending)
                    silenced.silence(pending.kindsToSilence)
                }
            }
        }
        Button("Cancelar", role: .cancel) {
            chat.cancelKeyboardConfirmation(for: candidate)
        }
    }

    private func type(_ confirmed: KeyboardConfirmation) {
        if confirmed.causes.contains(.optionChords) { chat.acceptOptionNotice(keyboard: keyboard) }
        chat.typeOverBluetooth(
            candidate, jobID: confirmed.jobID, acknowledged: confirmed.acknowledged,
            confirmedCaution: confirmed.caution,
            expectedLayout: confirmed.layoutID, layout: layout, keyboard: keyboard
        )
    }
}

/// The clipboard status of one line and its own confirmation dialog; the copy button is in the row's cluster.
struct ClipboardLineControls: View {
    let candidate: CommandCandidate
    let position: String
    @ObservedObject var chat: TerminalChatViewModel
    @Binding var silenced: WarningPreferences

    static var exposureNote: String {
        String(localized: "Reemplazó lo que tenías en el portapapeles, y cualquier app de la Mac puede leerla o cambiarla.")
    }
    static var reachNote: String {
        String(localized: "Solo llega a la Mac con la misma cuenta de Apple y Bluetooth, Wi-Fi y Handoff activados en los dos. Sin verificar en hardware.")
    }

    private var copyState: ClipboardCopyState { chat.clipboardState(for: candidate) }

    var body: some View {
        // A stack even when empty, so the alert stays attached to a view that exists.
        VStack(alignment: .leading, spacing: 4) {
            statusText
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .alert(confirmationTitle, isPresented: confirmationBinding) {
            confirmationButtons
        } message: {
            Text(verbatim: confirmationMessage)
        }
    }

    @ViewBuilder
    private var statusText: some View {
        switch copyState {
        case .copied(_, let text, let expiresAt):
            // Not `.explicit([expiresAt])`: before that date it already reports it, so the copy reads as expired.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                if ClipboardCopyFlow.isExpired(copyState, now: context.date) {
                    Text("La copia caducó en el iPhone a las \(expiresAt, style: .time). Cópiala otra vez si la necesitas.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("command.copyState.\(position)")
                } else {
                    copiedStatus(text, expiresAt: expiresAt)
                }
            }
        case .failed(_, let reason):
            Text(verbatim: reason)
                .font(.caption)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("command.copyState.\(position)")
        case .idle, .confirming:
            EmptyView()
        }
    }

    private func copiedStatus(_ text: String, expiresAt: Date) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Copiada:")
                .foregroundStyle(.green)
            VerbatimCommandText(text: text, isSecondary: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Caduca a las \(expiresAt, style: .time). Pégala en la Mac con Cmd+V y revísala antes de pulsar Enter.")
            Text(verbatim: Self.exposureNote)
                .foregroundStyle(.orange)
            Text(verbatim: Self.reachNote)
                .foregroundStyle(.secondary)
        }
        .font(.caption)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("command.copyState.\(position)")
    }

    // MARK: Confirmation

    private var localWarnings: [String] {
        chat.localWarnings(for: candidate)
    }

    private var pending: ClipboardConfirmation? {
        ClipboardCopyFlow.confirmation(
            for: copyState,
            helper: chat.helperActivity(for: candidate),
            keyboard: chat.keyboardActivity(for: candidate),
            localWarnings: localWarnings,
            caution: chat.caution(for: candidate),
            silenced: silenced
        )
    }

    private var confirmationBinding: Binding<Bool> {
        Binding(
            get: { pending != nil },
            set: { isShown in
                if !isShown { chat.cancelCopyConfirmation(for: candidate) }
            }
        )
    }

    private var confirmationTitle: String {
        switch pending?.mainReason ?? .copy {
        case .warnings: String(localized: "Esta orden tiene avisos")
        case .caution: LineCautionText.title(pending?.caution ?? .none)
        case .copy: String(localized: "¿Copiar para pegar?")
        }
    }

    private var confirmationMessage: String {
        guard let pending else { return "" }
        let leads = LineCautionText.lines(pending.caution) + pending.causes.compactMap { Self.lead($0) }
        let tail = String(localized: "Se copia al portapapeles para pegarla en la Mac: revísala allí antes de pulsar Enter.")
        return (leads + pending.warningLines + [tail] + [pending.silencingNote].compactMap { $0 })
            .joined(separator: "\n")
    }

    private static func lead(_ cause: ClipboardConfirmation.Prompt) -> String? {
        switch cause {
        case .warnings: nil
        case .helperTyped:
            String(localized: "Esta línea ya se escribió con el ayudante de la Mac: si además la pegas, quedará dos veces.")
        case .helperMayHaveTyped:
            String(localized: "El ayudante de la Mac falló al escribir esta línea y pudo haberla escrito: revisa el prompt antes de pegar.")
        case .keyboardTyped:
            String(localized: "Esta línea ya se tecleó por Bluetooth: si además la pegas, quedará dos veces.")
        case .keyboardMayHaveTyped:
            String(localized: "El tecleo por Bluetooth de esta línea se cortó: borra en el ordenador el texto a medias antes de pegar.")
        case .webOrigin, .egress: nil
        }
    }

    @ViewBuilder
    private var confirmationButtons: some View {
        // Values are captured now: the alert may reset the state before the button action runs.
        if let pending {
            Button(pending.isPlain ? "Copiar" : "Copiar igualmente", role: pending.isPlain ? nil : .destructive) {
                copy(pending)
            }
            if !pending.kindsToSilence.isEmpty {
                Button(CommandWarningText.copyAndSilence, role: .destructive) {
                    copy(pending)
                    silenced.silence(pending.kindsToSilence)
                }
            }
        }
        Button("Cancelar", role: .cancel) {
            chat.cancelCopyConfirmation(for: candidate)
        }
    }

    private func copy(_ confirmed: ClipboardConfirmation) {
        chat.copy(candidate, copyID: confirmed.copyID, acknowledged: confirmed.acknowledged,
                  confirmedCaution: confirmed.caution)
    }
}

/// What a capture changes, per host, shown under the wrapped line.
enum CaptureNote {
    static var undetectable: String { String(localized: "La app no detecta tus alias ni funciones que cambien la sesión.") }

    static func text(for host: HostOS) -> String {
        switch host {
        case .macOS:
            AppLanguage.current.sentences([
                String(localized: "Al terminar se copian al portapapeles de la Mac los últimos \(CaptureWrapper.readBackBytes) bytes: usa «Pegar salida» aquí. Eso sustituye lo que tenías copiado, no caduca en la Mac, cualquier programa de la Mac puede leerlo, Portapapeles Universal puede llevarlo a tus otros dispositivos y los gestores de historial lo guardan. El archivo sigue en el ordenador hasta que envíes «Limpiar capturas». Se ejecuta en un subshell: no cambia la carpeta, las variables ni las opciones de la sesión, y su estado de salida es la línea [estado: N], no el del shell."),
                undetectable
            ])
        case .linux:
            AppLanguage.current.sentences([
                String(localized: "La salida se queda en un archivo del ordenador; no vuelve al iPhone sin software extra. Se ejecuta en un subshell: no cambia la carpeta, las variables ni las opciones de la sesión, y su estado de salida es la línea [estado: N]."),
                undetectable
            ])
        case .windows:
            String(localized: "La salida se queda en un archivo del ordenador; no vuelve al iPhone sin software extra. Solo para PowerShell 5.1 o 7 (en cmd.exe no funciona). El estado de salida del shell pasa a ser el de la tubería. Los permisos del archivo no se han comprobado.")
        }
    }
}
