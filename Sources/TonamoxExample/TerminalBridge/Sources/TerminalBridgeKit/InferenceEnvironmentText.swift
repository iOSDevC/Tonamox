import Foundation

/// The inference environment in exports and on the comparison page. Labels follow the app language; values are
/// verbatim identifiers, never localized.
public enum InferenceEnvironmentText {
    public static var section: String {
        AppLanguage.current.pick(es: "Entorno de inferencia", en: "Inference environment")
    }
    public static var notRecorded: String {
        AppLanguage.current.pick(es: "Entorno no registrado", en: "Environment not recorded")
    }
    public static var engineColumn: String { AppLanguage.current.pick(es: "Motor", en: "Engine") }
    static var mixedShort: String {
        AppLanguage.current.pick(es: "entornos mezclados", en: "mixed environments")
    }

    /// "llama.cpp", "MLX", "Apple Intelligence"; an engine this build does not know, as stored.
    public static func engineName(_ engine: String) -> String {
        switch engine {
        case "llamaCpp": "llama.cpp"
        case "mlx": "MLX"
        case "appleIntelligence": "Apple Intelligence"
        default: engine
        }
    }

    /// "llama.cpp b12655 (969d733)".
    public static func engineSummary(_ environment: InferenceEnvironment) -> String {
        [engineName(environment.engine), environment.engineVersion,
         environment.engineCommit.map { "(" + String($0.prefix(7)) + ")" }].compactMap { $0 }.joined(separator: " ")
    }

    public static func versionSourceText(_ source: InferenceVersionSource) -> String {
        let language = AppLanguage.current
        return switch source {
        case .pinned: language.pick(es: "versión fijada", en: "pinned version")
        case .runtime: language.pick(es: "versión leída del motor", en: "version read from the engine")
        }
    }

    /// "Motor: llama.cpp b12655 (969d733) · LocalLLMClient 0.5.0 … · versión fijada".
    public static func engineLine(_ environment: InferenceEnvironment) -> String {
        let parts = [engineSummary(environment), environment.wrapperVersion,
                     environment.mlxCoreVersion.map { "MLX core " + $0 },
                     environment.engineBinaryUUID.map { "UUID " + $0 },
                     environment.versionSource.map(versionSourceText)]
        return engineColumn + ": " + parts.compactMap { $0 }.joined(separator: " · ")
    }

    /// "Dispositivo: iPhone18,2 · iOS 27.2.0 (24A100) · Apple M1 · RAM 12,9 GB · app 1.0 (42)"; nil when nothing is
    /// known.
    public static func deviceLine(_ environment: InferenceEnvironment) -> String? {
        let system = [environment.osName, environment.osVersion].compactMap { $0 }.joined(separator: " ")
        let build = environment.osBuild.map { "(" + $0 + ")" }
        let app = [environment.appVersion, environment.appBuild.map { "(" + $0 + ")" }].compactMap { $0 }
        let parts = [environment.deviceModel, [system, build ?? ""].filter { !$0.isEmpty }.joined(separator: " "),
                     environment.chip, environment.physicalMemoryBytes.map { "RAM " + gigabytes($0) },
                     app.isEmpty ? nil : "app " + app.joined(separator: " ")].compactMap { $0 }.filter { !$0.isEmpty }
        guard !parts.isEmpty else { return nil }
        return AppLanguage.current.pick(es: "Dispositivo: ", en: "Device: ") + parts.joined(separator: " · ")
    }

    /// "Modelo: qwen3-4b-q4_k_m.gguf · 2,5 GB · Q4_K_M · sha256 …"; nil when nothing is known.
    public static func modelLine(_ environment: InferenceEnvironment) -> String? {
        let language = AppLanguage.current
        let template = environment.chatTemplateSource.map { source in
            language.pick(es: "plantilla ", en: "template ") + source
                + (environment.chatTemplateSHA256.map { " " + $0 } ?? "")
        }
        let parts = [environment.fileName ?? environment.repoID,
                     environment.fileSizeBytes.map(gigabytes),
                     environment.quantization,
                     environment.parameterCount.map { language.pick(es: "\($0) parámetros", en: "\($0) parameters") },
                     environment.trainedContext.map {
                         language.pick(es: "contexto de entrenamiento \($0)", en: "trained context \($0)")
                     },
                     environment.sha256.map { "sha256 " + String($0.prefix(16)) },
                     template].compactMap { $0 }
        guard !parts.isEmpty else { return nil }
        return language.pick(es: "Modelo: ", en: "Model: ") + parts.joined(separator: " · ")
    }

    /// "Ajustes del motor: contexto 8192 · lote 512 · 4 hilos · …"; nil when nothing is known.
    public static func settingsLine(_ environment: InferenceEnvironment) -> String? {
        let language = AppLanguage.current
        let context = environment.contextRequested.map { requested in
            language.pick(es: "contexto \(requested)", en: "context \(requested)")
                + (environment.contextEffective.map { language.pick(es: " (efectivo \($0))", en: " (effective \($0))") }
                    ?? "")
        }
        let parts = [context,
                     environment.batch.map { language.pick(es: "lote \($0)", en: "batch \($0)") },
                     environment.microBatch.map { language.pick(es: "microlote \($0)", en: "micro-batch \($0)") },
                     environment.threads.map { language.pick(es: "\($0) hilos", en: "\($0) threads") },
                     environment.gpuLayers.map { language.pick(es: "capas en GPU ", en: "GPU layers ") + $0 },
                     environment.expertsOnCPU.map {
                         language.pick(es: "expertos en CPU: ", en: "experts on CPU: ") + yesNo($0)
                     },
                     expertCache(environment),
                     environment.flashAttention.map { "flash attention " + $0 },
                     environment.kvCacheType.map { language.pick(es: "caché KV ", en: "KV cache ") + $0 },
                     environment.prefillStep.map { "prefill \($0)" },
                     environment.speculative.map { language.pick(es: "especulación ", en: "speculative ") + $0 },
                     environment.lowPowerModeAtStart.map {
                         language.pick(es: "modo de bajo consumo: ", en: "Low Power Mode: ") + yesNo($0)
                     }].compactMap { $0 }
        guard !parts.isEmpty else { return nil }
        return language.pick(es: "Ajustes del motor: ", en: "Engine settings: ") + parts.joined(separator: " · ")
    }

    /// "caché de expertos 2 GiB, lectura directa (reservada)"; nil when off.
    private static func expertCache(_ environment: InferenceEnvironment) -> String? {
        guard let bytes = environment.expertCacheBytes, bytes > 0 else { return nil }
        let language = AppLanguage.current
        let reads: String? = switch environment.expertCacheReads {
        case "automatic": language.pick(es: "lectura automática", en: "automatic reads")
        case "mapped": language.pick(es: "lectura mapeada", en: "mapped reads")
        case "direct": language.pick(es: "lectura directa", en: "direct reads")
        case let other: other.map { language.pick(es: "lectura ", en: "reads ") + $0 }
        }
        let state = switch environment.expertCacheAllocatedBytes {
        case nil: language.pick(es: "sin confirmar", en: "unconfirmed")
        case .some(let allocated) where allocated > 0: language.pick(es: "reservada", en: "allocated")
        default: language.pick(es: "no reservada", en: "not allocated")
        }
        let size = language.pick(es: "caché de expertos ", en: "expert cache ") + ExpertCacheText.size(bytes)
        return [size, reads].compactMap { $0 }.joined(separator: ", ") + " (" + state + ")"
    }

    /// "Muestreo: top-p 0,95 · top-k 40 · … · semilla random (no reproducible)"; nil when nothing is known.
    public static func samplingLine(_ environment: InferenceEnvironment) -> String? {
        let language = AppLanguage.current
        let penalty = environment.repeatPenalty.map { value in
            let window = environment.repeatLastN.map { language.pick(es: " en \($0) tokens", en: " over \($0) tokens") }
            return language.pick(es: "penalización por repetición ", en: "repeat penalty ") + decimal(value)
                + (window ?? "")
        }
        let seed = environment.seed.map { value in
            language.pick(es: "semilla ", en: "seed ") + value
                + (value == "random" ? language.pick(es: " (no reproducible)", en: " (not reproducible)") : "")
        }
        let parts = [environment.topP.map { "top-p " + decimal($0) }, environment.topK.map { "top-k \($0)" },
                     environment.minP.map { "min-p " + decimal($0) },
                     environment.typicalP.map { "typical-p " + decimal($0) }, penalty, seed].compactMap { $0 }
        guard !parts.isEmpty else { return nil }
        return language.pick(es: "Muestreo: ", en: "Sampling: ") + parts.joined(separator: " · ")
    }

    public static func endingText(_ ending: BatteryRunEnding?) -> String {
        let language = AppLanguage.current
        return switch ending {
        case .finished: language.pick(es: "terminada", en: "finished")
        case .incomplete: language.pick(es: "incompleta", en: "incomplete")
        case .stoppedInBackground: language.pick(es: "detenida en segundo plano", en: "stopped in the background")
        case .stopped: language.pick(es: "detenida por un fallo del motor", en: "stopped by an engine failure")
        case nil: language.pick(es: "sin final registrado", en: "no recorded end")
        }
    }

    /// "sin interrupciones", or "interrupciones: servidor ocupado 1 · …".
    public static func interruptionsText(_ attempts: ProbeAttempts) -> String {
        let language = AppLanguage.current
        guard !attempts.isEmpty else { return language.pick(es: "sin interrupciones", en: "no interruptions") }
        let counts = [
            (attempts.busyRetries, language.pick(es: "servidor ocupado", en: "server busy")),
            (attempts.backgroundCuts, language.pick(es: "cortes en segundo plano", en: "background cuts")),
            (attempts.thermalPauses, language.pick(es: "pausas térmicas", en: "thermal pauses")),
        ].filter { $0.0 > 0 }.map { $0.1 + " \($0.0)" }
        return language.pick(es: "interrupciones: ", en: "interruptions: ") + counts.joined(separator: " · ")
    }

    /// "Ejecución abcd1234: 2027-01-15T08:00:00Z · 60,0 s · terminada · sin interrupciones". `rows`: the row
    /// numbers the run produced, named when the report holds more than one run.
    public static func runLine(_ run: BatteryRun, rows: [Int]?, showsIdentity: Bool) -> String {
        let language = AppLanguage.current
        var parts = [ExportText.isoDate(run.startedAt), CapabilityText.secondsText(run.duration),
                     endingText(run.ending), interruptionsText(run.interruptions)].compactMap { $0 }
        if showsIdentity {
            parts.insert(contentsOf: identityParts(run.environment), at: 0)
        }
        if let hash = run.environment.probeBankHash {
            parts.append(language.pick(es: "banco de pruebas ", en: "test bank ") + hash)
        }
        if let rows, !rows.isEmpty {
            parts.append(language.pick(es: "pruebas ", en: "tests ") + rows.map(String.init).joined(separator: ", "))
        }
        return language.pick(es: "Ejecución ", en: "Run ") + run.id + ": " + parts.joined(separator: " · ")
    }

    private static func identityParts(_ environment: InferenceEnvironment) -> [String] {
        [engineSummary(environment), environment.deviceModel, environment.osBuild,
         environment.appBuild.map { "app " + $0 }].compactMap { $0 }
    }

    /// "Ejecuciones en entornos distintos: versión del motor."; nil unless the report is mixed.
    public static func mixedLine(_ report: CapabilityReport) -> String? {
        guard report.hasMixedEnvironments else { return nil }
        let fields = differingFields(report.runs.map(\.environment), includesModel: true)
        return AppLanguage.current.pick(es: "Ejecuciones en entornos distintos: ",
                                        en: "Runs in different environments: ")
            + CapabilityComparison.list(fields.map(\.title)) + "."
    }

    /// Identity fields that differ between any two of `environments`, in ``InferenceIdentityField`` order.
    /// `includesModel` false leaves out the engine kind and the model, which a comparison of models changes on
    /// purpose.
    static func differingFields(
        _ environments: [InferenceEnvironment],
        includesModel: Bool
    ) -> [InferenceIdentityField] {
        var found = Set<InferenceIdentityField>()
        for (index, first) in environments.enumerated() {
            for second in environments[(index + 1)...] {
                found.formUnion(first.identityDifferences(from: second))
            }
        }
        if !includesModel { found.subtract([.engine, .model]) }
        return InferenceIdentityField.allCases.filter(found.contains)
    }

    /// The level's environment, one line each, for Markdown and the PDF cover: engine, device (unless
    /// `includesDevice` is false: the PDF prints it once for the whole cover), model, settings, sampling, then one
    /// line per run. «Entorno no registrado» for a report saved before runs were kept.
    public static func lines(_ report: CapabilityReport, includesDevice: Bool = true) -> [String] {
        guard let environment = report.latestEnvironment else { return [notRecorded] }
        var lines = [engineLine(environment)]
        if includesDevice, let device = deviceLine(environment) { lines.append(device) }
        lines += [modelLine(environment), settingsLine(environment), samplingLine(environment)].compactMap { $0 }
        let several = report.runs.count > 1
        let numbers = several ? rowNumbers(report) : [:]
        let mixed = report.hasMixedEnvironments
        lines += report.runs.map { run in
            runLine(run, rows: several ? numbers[run.id] ?? [] : nil, showsIdentity: mixed)
        }
        if let line = mixedLine(report) { lines.append(line) }
        return lines
    }

    private static func rowNumbers(_ report: CapabilityReport) -> [String: [Int]] {
        Dictionary(grouping: CapabilityExport.numberedResults(report).filter { $0.result.runID != nil }) {
            $0.result.runID ?? ""
        }.mapValues { $0.map(\.number) }
    }

    /// The device lines of every report's latest environment, without repeats, for the top of a PDF.
    public static func deviceLines(_ reports: [CapabilityReport]) -> [String] {
        var seen = Set<String>()
        return CapabilityExport.inLevelOrder(reports).compactMap { $0.latestEnvironment.flatMap(deviceLine) }
            .filter { seen.insert($0).inserted }
    }

    /// The comparison's engine cell: "llama.cpp b12655 (969d733)", «· entornos mezclados» after a mixed report,
    /// «Entorno no registrado», or "—" without a report.
    public static func engineCell(_ report: CapabilityReport?) -> String {
        guard let report else { return "—" }
        guard let environment = report.latestEnvironment else { return notRecorded }
        return engineSummary(environment) + (report.hasMixedEnvironments ? " · " + mixedShort : "")
    }

    /// "0,95" in Spanish, "0.95" in English.
    static func decimal(_ value: Double) -> String { CapabilityExport.temperatureText(value) }

    static func gigabytes(_ bytes: Int) -> String { ProbePerfText.gigabytes(bytes) + " GB" }

    private static func yesNo(_ value: Bool) -> String {
        value ? AppLanguage.current.pick(es: "sí", en: "yes") : "no"
    }
}

extension InferenceIdentityField {
    public var title: String {
        let language = AppLanguage.current
        return switch self {
        case .engine: language.pick(es: "motor", en: "engine")
        case .engineVersion: language.pick(es: "versión del motor", en: "engine version")
        case .engineBinary: language.pick(es: "binario del motor", en: "engine binary")
        case .osVersion: language.pick(es: "versión del sistema", en: "OS version")
        case .osBuild: language.pick(es: "compilación del sistema", en: "OS build")
        case .deviceModel: language.pick(es: "modelo de dispositivo", en: "device model")
        case .appBuild: language.pick(es: "compilación de la app", en: "app build")
        case .model: language.pick(es: "modelo", en: "model")
        case .expertCache: language.pick(es: "caché de expertos", en: "expert cache")
        }
    }
}

extension CapabilityComparison {
    /// "Se ejecutaron en entornos distintos: compilación de la app; entornos mezclados en B." for `level`; nil when
    /// every recorded run shares device, OS, app build and engine build. Different engine kinds and models are what
    /// a comparison is for and never warn; reports without runs never warn.
    public static func environmentNote(_ models: [ComparedModel], level: CapabilityLevel) -> String? {
        let recorded = models.compactMap { model in
            model.report(level).flatMap { report in report.runs.isEmpty ? nil : (model.letter, report) }
        }
        let fields = InferenceEnvironmentText.differingFields(recorded.compactMap(\.1.latestEnvironment),
                                                              includesModel: false)
        let mixed = recorded.filter(\.1.hasMixedEnvironments).map(\.0)
        guard !fields.isEmpty || !mixed.isEmpty else { return nil }
        var parts = fields.isEmpty ? [] : [list(fields.map(\.title))]
        if !mixed.isEmpty {
            parts.append(InferenceEnvironmentText.mixedShort + AppLanguage.current.pick(es: " en ", en: " in ")
                + list(mixed))
        }
        return AppLanguage.current.pick(es: "Se ejecutaron en entornos distintos: ",
                                        en: "Ran in different environments: ") + parts.joined(separator: "; ") + "."
    }
}
