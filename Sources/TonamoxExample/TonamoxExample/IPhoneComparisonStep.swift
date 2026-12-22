#if os(macOS)
import AppKit
import Foundation
import SwiftUI
import TerminalBridgeUSB
import TonamoxCore
import UniformTypeIdentifiers

enum ComparisonStatus: Equatable {
    case notRun
    /// `tonamox serve` is looked up and checked before the phone side starts.
    case checkingReference
    case running(side: String, progress: ClassificationProgress?)
    case done(ClassificationOutcome)
    case failed(String)
}

/// Step 5b: the labelled-classification run. The phone side goes over the usbmux tunnel with the key
/// from the keychain; the optional Mac side uses the owner's `tonamox serve`, as step 6b finds it, checked before
/// the phone starts. One request at a time, the phone first.
extension IPhoneAssistant {
    static let cableLostDuringComparison = "Se perdió el cable USB durante la comparación: no se guarda ninguna "
        + "vuelta a medias."

    var isComparing: Bool {
        switch comparison {
        case .checkingReference, .running: true
        case .notRun, .done, .failed: false
        }
    }

    func runComparison(setURL: URL, label: ClassificationRunLabel, runs: Int, includeMac: Bool) {
        guard let udid = selectedUDID, let saved = endpoints[udid], link.route.isUSB, !isBusy,
              case .passed(let model, false) = keyCheck else { return }
        let set: ClassificationSet
        do {
            set = try ClassificationSet.load(from: setURL)
            try ClassificationRunner.check(set, label: label, runs: runs)
        } catch let error as ClassificationSetError {
            comparison = .failed(error.message)
            return
        } catch let error as ClassificationRunError {
            comparison = .failed(error.message)
            return
        } catch {
            comparison = .failed(error.localizedDescription)
            return
        }
        guard let key = saved.readKey() else {
            comparison = .failed("No hay clave de este iPhone en el llavero: vincula este Mac (paso 3).")
            return
        }
        let api = makeAPI(udid: udid, timeout: ClassificationSpec.timeout)
        let phone = ClassificationComparisonRun.Target(
            name: ClassificationSideName.usable(saved.sideTag), model: model.id,
            runner: ClassificationRunner { try await api.chatCompletion(body: $0, apiKey: key) })
        let reference: (@Sendable () async throws -> ClassificationComparisonRun.Target)? = includeMac ? {
            let target = try await LocalServe.checkedServer(timeout: ClassificationSpec.timeout) {
                await LocalServe.listeners()
            }
            return ClassificationComparisonRun.Target(name: ClassificationSideName.reference, model: target.model.id,
                                                      runner: ClassificationRunner {
                                                          try await target.chatCompletion(body: $0)
                                                      })
        } : nil
        stopProbe()
        let run = stepRuns.begin(udid: udid)
        comparison = includeMac ? .checkingReference : .running(side: phone.name, progress: nil)
        stepTask = Task {
            defer { endStep(run) }
            do {
                let outcome = try await ClassificationComparisonRun.run(set, label: label, runs: runs, measured: phone,
                                                                        reference: reference) { side, progress in
                    await self.show(progress, side: side, run: run)
                }
                guard stepRuns.isCurrent(run) else { return }
                comparison = .done(outcome)
            } catch {
                guard stepRuns.isCurrent(run) else { return }
                comparison = Task.isCancelled || error is CancellationError
                    ? .failed("Cancelada: no se guarda ninguna vuelta a medias.")
                    : .failed(Self.describeComparison(error))
            }
        }
    }

    private func show(_ progress: ClassificationProgress?, side: String, run: IPhoneStepRuns.Run) {
        guard stepRuns.isCurrent(run) else { return }
        comparison = .running(side: side, progress: progress)
    }

    private static func describeComparison(_ error: any Error) -> String {
        switch error {
        case let error as ClassificationReferenceError: error.message
        case let error as ClassificationReportError: error.message
        case let error as ClassificationRunError: error.message
        default: describe(error)
        }
    }
}

struct IPhoneComparisonSection: View {
    @Bindable var assistant: IPhoneAssistant
    let reference: MacReference
    @State private var setURL: URL?
    @State private var setInfo: String?
    @State private var label: ClassificationRunLabel = .quickCheck
    @State private var runs = 3
    @State private var includeMac = true
    @State private var exportNotice: String?

    var body: some View {
        Section("5b. Comparación (clasificación etiquetada)") {
            Text("Repite la clasificación de referencia desde aquí: calentamiento y \(String(runs)) vueltas "
                + "del conjunto, una petición cada vez, con las reglas de g1.py. El conjunto no se copia: se lee del "
                + "archivo que elijas.")
                .foregroundStyle(.secondary)
            HStack {
                Button("Elegir conjunto…") { pickSet() }
                if let setURL {
                    Text(setURL.lastPathComponent).monospaced()
                }
            }
            if let setInfo {
                Text(setInfo).font(.callout).foregroundStyle(.secondary)
            }
            Picker("Etiqueta", selection: $label) {
                ForEach(ClassificationRunLabel.allCases, id: \.self) { option in
                    Text(option.title).tag(option)
                }
            }
            Stepper("Vueltas: \(String(runs))", value: $runs, in: 1...5)
            Toggle("También contra «tonamox serve» de este Mac (referencia)", isOn: $includeMac)
            status
            HStack {
                Button("Ejecutar") {
                    guard let setURL else { return }
                    exportNotice = nil
                    assistant.runComparison(setURL: setURL, label: label, runs: runs, includeMac: includeMac)
                }
                // «Buscar y probar» in step 6b would put its own requests inside the timings.
                .disabled(setURL == nil || !IPhoneLinkSections.checkPassed(assistant.keyCheck) || assistant.isBusy
                    || reference.local == .running)
                if assistant.runningStep == .comparison {
                    Button("Cancelar", role: .cancel) { assistant.cancelStep() }
                }
            }
            if !IPhoneLinkSections.checkPassed(assistant.keyCheck) {
                Text("Antes: paso 4 «Comprobar» con el modelo que se va a medir.").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        switch assistant.comparison {
        case .notRun:
            EmptyView()
        case .checkingReference:
            ProgressView("Buscando y comprobando «tonamox serve» (referencia)…")
        case .running(let side, let progress):
            if let progress {
                ProgressView(value: Double(progress.done), total: Double(max(progress.items, 1))) {
                    Text("Lado «\(side)»: vuelta \(String(progress.run)) de \(String(progress.runs)), "
                        + "\(String(progress.done)) de \(String(progress.items))")
                }
                if let waiting = progress.waiting {
                    Text("Límite por minuto: esperando \(String(Int(waiting))) s (no cuenta en el tiempo).")
                        .foregroundStyle(.orange)
                }
            } else {
                ProgressView("Lado «\(side)»: calentamiento…")
            }
        case .done(let outcome):
            ComparisonResultCard(outcome: outcome)
            HStack {
                Button("Exportar JSONL…") { export(outcome) }
                if let exportNotice {
                    Text(exportNotice).font(.callout).foregroundStyle(.secondary)
                }
            }
        case .failed(let reason):
            Label(reason, systemImage: "xmark.octagon").foregroundStyle(.red)
        }
    }

    private func pickSet() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.message = "Elige el conjunto (por ejemplo g1-set.json). No se copia a la app."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setURL = url
        do {
            let set = try ClassificationSet.load(from: url)
            setInfo = "\(set.items.count) elementos, sha \(set.sha)"
                + (set.isRegisteredG1
                    ? " (el registrado para la clasificación de referencia)"
                    : " (no es el de la clasificación de referencia: solo comprobación rápida)")
            if !set.isRegisteredG1 { label = .quickCheck }
        } catch {
            setInfo = (error as? ClassificationSetError)?.message ?? error.localizedDescription
        }
    }

    private func export(_ outcome: ClassificationOutcome) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.message = "Carpeta para g1-<lado>.jsonl y report.json. No se sobrescribe nada."
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        do {
            try ClassificationExport.write(outcome, to: directory)
            exportNotice = "Exportado en \(directory.lastPathComponent)."
        } catch {
            exportNotice = error.localizedDescription
        }
    }
}

/// Per side: median job time, accuracy with its Wilson interval, failed and invalid; with a Mac side, the pass gate.
struct ComparisonResultCard: View {
    let outcome: ClassificationOutcome

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(outcome.title).font(.headline)
            Text("Conjunto sha \(outcome.setSHA)").font(.caption).monospaced().foregroundStyle(.secondary)
            sideRows(outcome.measured, role: "iPhone")
            if let mac = outcome.reference {
                sideRows(mac, role: "Mac (referencia)")
            }
            if let comparison = outcome.comparison {
                gateRows(comparison)
            } else if let problem = outcome.referenceProblem {
                Label("Referencia sin resultado: \(problem) Se conservan las cifras del iPhone.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            } else {
                Text("Sin lado de referencia: no hay veredicto, solo las cifras del iPhone.")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func sideRows(_ side: ClassificationSideResult, role: String) -> some View {
        let summary = side.summary
        return VStack(alignment: .leading, spacing: 2) {
            Text("\(role): «\(side.name)», \(summary.model)").bold()
            LabeledContent("Tiempo de trabajos (mediana)", value: "\(Self.decimal(summary.wallMedian)) s")
            LabeledContent("Acierto (mediana)", value: "\(Self.percent(summary.accuracyMedian)) "
                + "(IC 95 % \(Self.percent(summary.accuracyCI95.first ?? 0))–"
                + "\(Self.percent(summary.accuracyCI95.last ?? 0)))")
            LabeledContent("Fallidos / no válidos (mediana)",
                           value: "\(Self.decimal(summary.failedMedian)) / \(Self.decimal(summary.invalidMedian))")
            LabeledContent("Vueltas", value: String(summary.runs))
        }
    }

    private func gateRows(_ comparison: ClassificationComparison) -> some View {
        let gate = comparison.gate
        return VStack(alignment: .leading, spacing: 2) {
            Label(gate.pass ? "Puerta superada frente a la referencia" : "Puerta no superada frente a la referencia",
                  systemImage: gate.pass ? "checkmark.seal" : "xmark.seal")
                .foregroundStyle(gate.pass ? .green : .red)
                .font(.headline)
            check("Tiempo ≤ mitad de la referencia", gate.timeAtMostHalf)
            check("Acierto ≥ 80 %", gate.accuracyAtLeast80)
            check("Acierto a ≤ 5 puntos de la referencia", gate.accuracyWithin5Points)
            check("≤ 3 fallidos", gate.failedAtMost3)
            LabeledContent("Coincidencia con la vuelta 1 de la referencia", value: Self.percent(comparison.agreement))
        }
    }

    private func check(_ text: String, _ passed: Bool) -> some View {
        Label(text, systemImage: passed ? "checkmark.circle" : "xmark.circle")
            .foregroundStyle(passed ? .green : .red)
    }

    private static func decimal(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }

    private static func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0...1)))
    }
}
#endif
