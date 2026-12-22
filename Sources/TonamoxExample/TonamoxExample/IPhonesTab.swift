#if os(macOS)
import SwiftUI
import Network
import TerminalBridgeKit
import TerminalBridgeUSB
import TonamoxCore

/// DEBUG `-tnxIPhonesPreview`: the tab without usbmuxd and without the saved state. No usbmux socket is opened, no
/// UDID, endpoint or wired-limit change is loaded or written, and nothing touches the keychain.
enum IPhonesPreview {
    static let isOn: Bool = {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-tnxIPhonesPreview")
        #else
        false
        #endif
    }()

    struct NoUSB: LocalizedError {
        var errorDescription: String? { "Vista previa: no se conecta con ningún iPhone." }
    }
}

/// The iPhone worker assistant (plan 2026-12-02-mac-worker-assistant): pick a USB iPhone, wait for its server, check
/// it refuses a request without a key, link this Mac, check with the key and run one answer. Nothing listens on the
/// Mac; every request is a usbmux tunnel.
@MainActor
@Observable
final class IPhoneAssistant {
    /// TonamoxTerminal's default server port; the phone answers only `Host: 127.0.0.1:47830`.
    static let phonePort: UInt16 = 47830
    static let pollInterval: Duration = .seconds(2)
    /// The keyless probe is one small request; a full minute would stall the assistant for nothing.
    static let probeTimeout: Duration = .seconds(10)
    private static let selectionKey = "tonamox.iphones.udid"
    static let macNameKey = "tonamox.iphones.macName"

    private(set) var devices: [USBMuxDevice] = []
    private(set) var muxProblem: String?
    private(set) var link: IPhoneLinkState
    private var probeTask: Task<Void, Never>?

    // Steps 3-5 (IPhoneLinkSteps.swift). The key is read from the keychain for each call and never stored here.
    var macName: String {
        didSet {
            guard mux != nil else { return }
            UserDefaults.standard.set(macName, forKey: Self.macNameKey)
        }
    }
    var enrollment: EnrollmentStatus = .idle
    var keyCheck: KeyCheckStatus = .notRun
    var smoke: SmokeStatus = .notRun
    var endpoints: [String: WorkerEndpoint]
    var stepTask: Task<Void, Never>?
    var stepRuns = IPhoneStepRuns()
    // Step 5b (IPhoneComparisonStep.swift).
    var comparison: ComparisonStatus = .notRun {
        didSet { link.isMeasuring = isComparing }
    }

    var selectedUDID: String? {
        get { link.selectedUDID }
        set {
            guard newValue != link.selectedUDID else { return }
            if mux != nil { UserDefaults.standard.set(newValue, forKey: Self.selectionKey) }
            probeTask?.cancel()
            resetLinkSteps()
            link.select(newValue)
            Task { await self.refreshRoute() }
        }
    }

    /// `nil` in the preview: every usbmux path then stops before opening a socket.
    let mux: USBMuxClient?

    init(isPreview: Bool) {
        let defaults = UserDefaults.standard
        mux = isPreview ? nil : USBMuxClient()
        link = IPhoneLinkState(selectedUDID: isPreview ? nil : defaults.string(forKey: Self.selectionKey))
        let savedName = isPreview ? nil : defaults.string(forKey: Self.macNameKey)
        macName = savedName ?? Host.current().localizedName ?? "Mac"
        endpoints = isPreview ? [:] : Self.loadEndpoints()
    }

    var pickerRows: [IPhoneLinkState.PickerRow] {
        IPhoneLinkState.pickerRows(selected: selectedUDID, attached: devices.map(\.serialNumber))
    }

    /// Follows Attached/Detached; a dropped Listen socket is retried every poll interval.
    func watchDevices() async {
        guard let mux else { return }
        while !Task.isCancelled {
            for await list in await mux.usbDeviceUpdates() {
                muxProblem = nil
                devices = list
                await refreshRoute()
            }
            devices = []
            muxProblem = "usbmuxd no responde; reintentando…"
            await refreshRoute()
            try? await Task.sleep(for: Self.pollInterval)
        }
        await mux.stop()
    }

    /// Connect-only every poll interval: a keyless request every 2 s would fill the server's log. The 401 probe
    /// runs in its own task when the server starts answering, and again every `probeRefreshInterval`.
    func pollServer() async {
        guard mux != nil else { return }
        while !Task.isCancelled {
            await pollOnce()
            try? await Task.sleep(for: Self.pollInterval)
        }
        probeTask?.cancel()
    }

    func repeatProbe() {
        guard !isComparing else { return }
        startProbe(force: true)
    }

    func stopProbe() {
        probeTask?.cancel()
    }

    private func pollOnce() async {
        await refreshRoute()
        // A comparison keeps one request in flight on the phone; extra tunnels would land inside its timings.
        guard !isComparing else { return }
        if let attempt = link.beginReach() {
            let problem = await reach(attempt.udid)
            link.finishReach(attempt, listening: problem == nil, problem: problem ?? "")
        }
        startProbe(force: false)
    }

    /// Network routes publish no update, so the Wi-Fi-only case is read again on each poll.
    private func refreshRoute() async {
        guard let mux, let udid = link.selectedUDID else { return }
        let route = await mux.route(for: udid)
        guard udid == link.selectedUDID else { return }
        let wasUSB = link.route.isUSB
        link.update(route: route)
        if wasUSB, !route.isUSB {
            let wasComparing = isComparing
            probeTask?.cancel()
            resetLinkSteps()
            if wasComparing { comparison = .failed(Self.cableLostDuringComparison) }
        }
    }

    private func startProbe(force: Bool) {
        guard let mux, let attempt = link.beginProbe(now: .now, force: force) else { return }
        probeTask?.cancel()
        probeTask = makeProbeTask(attempt, mux: mux)
    }

    private func makeProbeTask(_ attempt: IPhoneLinkState.Attempt, mux: USBMuxClient) -> Task<Void, Never> {
        Task {
            let outcome = await Self.probe(udid: attempt.udid, mux: mux)
            link.finishProbe(attempt, outcome: outcome, now: .now)
        }
    }

    private static func probe(udid: String, mux: USBMuxClient) async -> IPhoneLinkState.ProbeOutcome {
        let api = WorkerAPI(http: WorkerHTTPClient(hostPort: phonePort, timeout: probeTimeout)) {
            try await mux.connectUSB(udid: udid, port: phonePort)
        }
        do {
            try await api.checkKeyRequired()
            return .passed
        } catch {
            // Cancelling ends the tunnel, which can surface as any transport error.
            if Task.isCancelled || error is CancellationError { return .cancelled }
            return .refused(describe(error))
        }
    }

    /// `nil` when the phone's port accepted the tunnel.
    private func reach(_ udid: String) async -> String? {
        guard let mux else { return IPhonesPreview.NoUSB().localizedDescription }
        do {
            let tunnel = try await mux.connectUSB(udid: udid, port: Self.phonePort, deviceWait: .seconds(1))
            tunnel.cancel()
            return nil
        } catch {
            return Self.describe(error)
        }
    }

    static func describe(_ error: any Error) -> String {
        switch error {
        // Which Result number means "nothing listening" on a real iPhone is not verified; none is singled out.
        case USBMuxError.result(let number):
            "El iPhone no aceptó la conexión al puerto \(phonePort) (usbmuxd Result \(number)): inicia el servidor "
                + "en Tonamox Remote y déjala en primer plano."
        case let error as USBMuxError: error.message
        case let error as WorkerFailure: error.message
        case let error as WorkerHTTPError: error.message
        case let error as WorkerEnrollmentClientError: error.message
        case KeychainStore.KeychainError.status(let status):
            "No se pudo guardar la clave en el llavero de este Mac (\(status))."
        default: error.localizedDescription
        }
    }
}

struct IPhonesTab: View {
    @State private var assistant = IPhoneAssistant(isPreview: IPhonesPreview.isOn)
    /// Owned by ContentView: its restore reminder and poll outlive this tab.
    let reference: MacReference

    var body: some View {
        NavigationStack {
            Form {
                WiredLimitRestoreBanner(reference: reference)
                cableSection
                readySection
                probeSection
                IPhoneLinkSections(assistant: assistant)
                IPhoneComparisonSection(assistant: assistant, reference: reference)
                MacReferenceSections(reference: reference, assistant: assistant)
            }
            .formStyle(.grouped)
            .navigationTitle("iPhones")
        }
        .task { await assistant.watchDevices() }
        .task { await assistant.pollServer() }
        .onAppear {
            reference.isWatched = true
            // A fresh value before «Preparar el cambio» can save it as the one to restore.
            Task { await reference.readWiredLimit() }
        }
        .onDisappear { reference.isWatched = false }
    }

    private var cableSection: some View {
        Section("1. Cable") {
            Text("Conecta tu iPhone por USB. Por Wi-Fi no se usa.")
            if let problem = assistant.muxProblem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            if assistant.devices.isEmpty {
                Text("Ningún iPhone conectado por USB.").foregroundStyle(.secondary)
            }
            let rows = assistant.pickerRows
            if !rows.isEmpty {
                // usbmuxd gives no device name, only the UDID.
                Picker("iPhone (UDID)", selection: $assistant.selectedUDID) {
                    Text("Elige uno").tag(String?.none)
                    ForEach(rows, id: \.tag) { row in
                        pickerLabel(row).tag(Optional(row.tag))
                    }
                }
                .pickerStyle(.inline)
            }
            if let udid = assistant.selectedUDID {
                cableStatus(udid)
            }
        }
    }

    private func pickerLabel(_ row: IPhoneLinkState.PickerRow) -> some View {
        Text(row.isAttached ? row.tag : "\(row.tag) (no conectado)")
            .monospaced()
            .foregroundStyle(row.isAttached ? .primary : .secondary)
            .accessibilityLabel(row.isAttached ? "iPhone con UDID \(row.tag)"
                                               : "iPhone con UDID \(row.tag), no conectado")
    }

    @ViewBuilder
    private func cableStatus(_ udid: String) -> some View {
        switch assistant.link.route {
        case .usb:
            EmptyView()
        case .networkOnly:
            Label(USBMuxError.notOnUSB(udid).message, systemImage: "cable.connector").foregroundStyle(.orange)
        case .absent:
            Text("El iPhone elegido no está conectado por USB.").foregroundStyle(.secondary)
        }
    }

    private var readySection: some View {
        Section("2. iPhone listo") {
            Label("Tonamox Remote abierta y en primer plano", systemImage: "app")
            Label("«Mantener pantalla encendida» activado", systemImage: "sun.max")
            Label("Modelo elegido y «Pensamiento» desactivado", systemImage: "cpu")
            Label("Servidor iniciado en 127.0.0.1:\(String(IPhoneAssistant.phonePort))", systemImage: "network")
            serverStatus
        }
    }

    @ViewBuilder
    private var serverStatus: some View {
        switch assistant.link.server {
        case .idle:
            Text("Elige un iPhone conectado para empezar.").foregroundStyle(.secondary)
        case .checking:
            Label("Buscando el servidor (cada 2 s)…", systemImage: "hourglass")
        case .listening:
            Label("El servidor del iPhone acepta conexiones.", systemImage: "checkmark.circle")
                .foregroundStyle(.green)
        case .unreachable(let reason):
            Label(reason, systemImage: "xmark.circle").foregroundStyle(.orange)
        }
    }

    private var probeSection: some View {
        Section("Comprobación sin clave") {
            Text("/v1/models sin clave debe responder 401. Si responde 200, este iPhone se rechaza.")
                .foregroundStyle(.secondary)
            switch assistant.link.probe {
            case .notRun:
                Text("Pendiente: se ejecuta cuando el servidor responde y se repite cada minuto.")
                    .foregroundStyle(.secondary)
            case .running:
                ProgressView("Comprobando…")
            case .passed:
                Label("401 sin clave: correcto.", systemImage: "lock.fill").foregroundStyle(.green)
            case .refused(let reason):
                Label(reason, systemImage: "xmark.octagon").foregroundStyle(.red)
            }
            Button("Repetir comprobación") {
                assistant.repeatProbe()
            }
            .disabled(assistant.link.server != .listening || assistant.link.probe == .running
                || assistant.isComparing)
        }
    }
}
#endif
