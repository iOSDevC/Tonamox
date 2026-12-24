import Foundation

/// The inference environment in exports and on the comparison page. Labels follow the app language; values are
/// verbatim identifiers, never localized.
public enum InferenceEnvironmentText {
    public static var section: String {
        AppLanguage.current.pick(es: "Entorno de inferencia", en: "Inference environment", ko: "실행 환경", zh: "运行环境")
    }
    public static var notRecorded: String {
        AppLanguage.current.pick(es: "Entorno no registrado", en: "Environment not recorded", ko: "환경이 기록되지 않음",
                                 zh: "未记录环境")
    }
    public static var engineColumn: String { AppLanguage.current.pick(es: "Motor", en: "Engine", ko: "실행 엔진",
                                                                      zh: "运行引擎") }
    static var mixedShort: String {
        AppLanguage.current.pick(es: "entornos mezclados", en: "mixed environments", ko: "혼합 환경", zh: "混合环境")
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
        case .pinned: language.pick(es: "versión fijada", en: "pinned version", ko: "고정된 버전", zh: "固定版本")
        case .runtime: language.pick(es: "versión leída del motor", en: "version read from the engine",
                                     ko: "엔진에서 읽은 버전", zh: "从引擎读取的版本")
        }
    }

    /// "Motor: llama.cpp b12655 (969d733) · LocalLLMClient 0.5.0 … · versión fijada".
    public static func engineLine(_ environment: InferenceEnvironment) -> String {
        let parts = [engineSummary(environment), environment.wrapperVersion,
                     environment.mlxCoreVersion.map { "MLX core " + $0 },
                     environment.engineBinaryUUID.map { "UUID " + $0 },
                     environment.versionSource.map(versionSourceText)]
        return AppLanguage.current.labelled(engineColumn, parts.compactMap { $0 }.joined(separator: " · "))
    }

    /// "Dispositivo: iPhone18,2 · iOS 27.2.0 (24A100) · Apple M1 · RAM 12,9 GB · app 1.0 (42)"; nil when nothing is
    /// known.
    public static func deviceLine(_ environment: InferenceEnvironment) -> String? {
        let system = [environment.osName, environment.osVersion].compactMap { $0 }.joined(separator: " ")
        let build = environment.osBuild.map { "(" + $0 + ")" }
        let app = [environment.appVersion, environment.appBuild.map { "(" + $0 + ")" }].compactMap { $0 }
        let appName = AppLanguage.current.pick(es: "app ", en: "app ", ko: "앱 버전 ", zh: "App版本")
        let parts = [environment.deviceModel, [system, build ?? ""].filter { !$0.isEmpty }.joined(separator: " "),
                     environment.chip, environment.physicalMemoryBytes.map { "RAM " + gigabytes($0) },
                     app.isEmpty ? nil : appName + app.joined(separator: " ")].compactMap { $0 }.filter { !$0.isEmpty }
        guard !parts.isEmpty else { return nil }
        return AppLanguage.current.pick(es: "Dispositivo: ", en: "Device: ", ko: "기기: ",
                                        zh: "设备：") + parts.joined(separator: " · ")
    }

    /// "Modelo: qwen3-4b-q4_k_m.gguf · 2,5 GB · Q4_K_M · sha256 …"; nil when nothing is known.
    public static func modelLine(_ environment: InferenceEnvironment) -> String? {
        let language = AppLanguage.current
        let template = environment.chatTemplateSource.map { source in
            language.pick(es: "plantilla ", en: "template ", ko: "템플릿 ", zh: "模板：") + source
                + (environment.chatTemplateSHA256.map { " " + $0 } ?? "")
        }
        let parts = [environment.fileName ?? environment.repoID,
                     environment.fileSizeBytes.map(gigabytes),
                     environment.quantization,
                     environment.parameterCount.map {
                         language.pick(es: "\($0) parámetros", en: "\($0) parameters",
                                       ko: "매개변수 \($0)개", zh: "\($0)个参数")
                     },
                     environment.trainedContext.map {
                         language.pick(es: "contexto de entrenamiento \($0)", en: "trained context \($0)",
                                       ko: "학습 컨텍스트 \($0)", zh: "训练上下文\($0)")
                     },
                     environment.sha256.map { "sha256 " + String($0.prefix(16)) },
                     template].compactMap { $0 }
        guard !parts.isEmpty else { return nil }
        return language.pick(es: "Modelo: ", en: "Model: ", ko: "모델: ", zh: "模型：") + parts.joined(separator: " · ")
    }

    /// "Ajustes del motor: contexto 8192 · lote 512 · 4 hilos · …"; nil when nothing is known.
    public static func settingsLine(_ environment: InferenceEnvironment) -> String? {
        let language = AppLanguage.current
        let context = environment.contextRequested.map { requested -> String in
            let asked = language.pick(es: "contexto \(requested)", en: "context \(requested)",
                                      ko: "컨텍스트 \(requested)", zh: "上下文\(requested)")
            return environment.contextEffective.map { effective in
                language.bracketed(asked, language.pick(es: "efectivo \(effective)", en: "effective \(effective)",
                                                        ko: "실제 \(effective)", zh: "实际\(effective)"))
            } ?? asked
        }
        let parts = [context,
                     environment.batch.map {
                         language.pick(es: "lote \($0)", en: "batch \($0)", ko: "배치 \($0)", zh: "批大小\($0)")
                     },
                     environment.microBatch.map {
                         language.pick(es: "microlote \($0)", en: "micro-batch \($0)",
                                       ko: "마이크로 배치 \($0)", zh: "微批大小\($0)")
                     },
                     environment.threads.map {
                         language.pick(es: "\($0) hilos", en: "\($0) threads", ko: "스레드 \($0)개", zh: "\($0)个线程")
                     },
                     environment.gpuLayers.map {
                         language.pick(es: "capas en GPU ", en: "GPU layers ", ko: "GPU 레이어 ", zh: "GPU层数：") + $0
                     },
                     environment.expertsOnCPU.map {
                         language.pick(es: "expertos en CPU: ", en: "experts on CPU: ", ko: "CPU에서 전문가 실행: ",
                                       zh: "专家在CPU上运行：") + yesNo($0)
                     },
                     expertCache(environment),
                     environment.flashAttention.map { "flash attention " + $0 },
                     environment.kvCacheType.map {
                         language.pick(es: "caché KV ", en: "KV cache ", ko: "KV 캐시 ", zh: "KV缓存：") + $0
                     },
                     environment.prefillStep.map {
                         language.pick(es: "prefill ", en: "prefill ", ko: "프리필 ", zh: "预填充") + "\($0)"
                     },
                     environment.speculative.map {
                         language.pick(es: "especulación ", en: "speculative ", ko: "추측 디코딩 ", zh: "推测解码：") + $0
                     },
                     environment.lowPowerModeAtStart.map {
                         language.pick(es: "modo de bajo consumo: ", en: "Low Power Mode: ", ko: "저전력 모드: ",
                                       zh: "低电量模式：") + yesNo($0)
                     }].compactMap { $0 }
        guard !parts.isEmpty else { return nil }
        return language.pick(es: "Ajustes del motor: ", en: "Engine settings: ", ko: "엔진 설정: ",
                             zh: "引擎设置：") + parts.joined(separator: " · ")
    }

    /// "caché de expertos 2 GiB, lectura directa (reservada)"; nil when off.
    private static func expertCache(_ environment: InferenceEnvironment) -> String? {
        guard let bytes = environment.expertCacheBytes, bytes > 0 else { return nil }
        let language = AppLanguage.current
        let reads: String? = switch environment.expertCacheReads {
        case "automatic": language.pick(es: "lectura automática", en: "automatic reads", ko: "자동 읽기", zh: "自动读取")
        case "mapped": language.pick(es: "lectura mapeada", en: "mapped reads", ko: "매핑 읽기", zh: "映射读取")
        case "direct": language.pick(es: "lectura directa", en: "direct reads", ko: "직접 읽기", zh: "直接读取")
        case let other: other.map { language.pick(es: "lectura ", en: "reads ", ko: "읽기 ", zh: "读取：") + $0 }
        }
        let state = switch environment.expertCacheAllocatedBytes {
        case nil: language.pick(es: "sin confirmar", en: "unconfirmed", ko: "확인되지 않음", zh: "未确认")
        case .some(let allocated) where allocated > 0: language.pick(es: "reservada", en: "allocated", ko: "할당됨",
                                                                     zh: "已分配")
        default: language.pick(es: "no reservada", en: "not allocated", ko: "할당되지 않음", zh: "未分配")
        }
        let size = language.pick(es: "caché de expertos ", en: "expert cache ", ko: "전문가 캐시 ",
                                 zh: "专家缓存") + ExpertCacheText.size(bytes)
        return language.bracketed([size, reads].compactMap { $0 }.joined(separator: language.clauseComma), state)
    }

    /// "Muestreo: top-p 0,95 · top-k 40 · … · semilla random (no reproducible)"; nil when nothing is known.
    public static func samplingLine(_ environment: InferenceEnvironment) -> String? {
        let language = AppLanguage.current
        let penalty = environment.repeatPenalty.map { value in
            let window = environment.repeatLastN.map {
                language.pick(es: " en \($0) tokens", en: " over \($0) tokens",
                              ko: "(최근 \($0)토큰)", zh: "（最近\($0)个token）")
            }
            return language.pick(es: "penalización por repetición ", en: "repeat penalty ",
                                 ko: "반복 페널티 ", zh: "重复惩罚") + decimal(value)
                + (window ?? "")
        }
        let seed = environment.seed.map { value -> String in
            let text = language.pick(es: "semilla ", en: "seed ", ko: "시드 ", zh: "种子：") + value
            guard value == "random" else { return text }
            return language.bracketed(text, language.pick(es: "no reproducible", en: "not reproducible",
                                                          ko: "재현할 수 없음", zh: "不可复现"))
        }
        let parts = [environment.topP.map { "top-p " + decimal($0) }, environment.topK.map { "top-k \($0)" },
                     environment.minP.map { "min-p " + decimal($0) },
                     environment.typicalP.map { "typical-p " + decimal($0) }, penalty, seed].compactMap { $0 }
        guard !parts.isEmpty else { return nil }
        return language.pick(es: "Muestreo: ", en: "Sampling: ", ko: "샘플링: ",
                             zh: "采样：") + parts.joined(separator: " · ")
    }

    public static func endingText(_ ending: BatteryRunEnding?) -> String {
        let language = AppLanguage.current
        return switch ending {
        case .finished: language.pick(es: "terminada", en: "finished", ko: "완료", zh: "已完成")
        case .incomplete: language.pick(es: "incompleta", en: "incomplete", ko: "미완료", zh: "未完成")
        case .stoppedInBackground: language.pick(es: "detenida en segundo plano", en: "stopped in the background",
                                                 ko: "백그라운드에서 중단됨", zh: "在后台停止")
        case .stoppedForMemory: language.pick(es: "detenida por un aviso de memoria", en: "stopped by a memory warning",
                                              ko: "메모리 경고로 중단됨", zh: "因内存警告停止")
        case .stopped: language.pick(es: "detenida por un fallo del motor", en: "stopped by an engine failure",
                                     ko: "엔진 오류로 중단됨", zh: "因引擎故障停止")
        case nil: language.pick(es: "sin final registrado", en: "no recorded end", ko: "종료 기록 없음", zh: "未记录结束情况")
        }
    }

    /// "sin interrupciones", or "interrupciones: servidor ocupado 1 · …".
    public static func interruptionsText(_ attempts: ProbeAttempts) -> String {
        let language = AppLanguage.current
        guard !attempts.isEmpty else { return language.pick(es: "sin interrupciones", en: "no interruptions",
                                                            ko: "중단 없음", zh: "无中断") }
        let counts = [
            (attempts.busyRetries, language.pick(es: "servidor ocupado", en: "server busy", ko: "서버 사용 중",
                                                 zh: "服务器繁忙")),
            (attempts.backgroundCuts, language.pick(es: "cortes en segundo plano", en: "background cuts",
                                                    ko: "백그라운드 전환으로 끊김", zh: "因进入后台而中断")),
            (attempts.thermalPauses, language.pick(es: "pausas térmicas", en: "thermal pauses", ko: "발열로 일시 정지",
                                                   zh: "因过热暂停")),
        ].filter { $0.0 > 0 }.map {
            $0.1 + language.pick(es: " \($0.0)", en: " \($0.0)", ko: " \($0.0)회", zh: "\($0.0)次")
        }
        return language.pick(es: "interrupciones: ", en: "interruptions: ", ko: "중단: ",
                             zh: "中断：") + counts.joined(separator: " · ")
    }

    /// "carga del modelo 12,3 s (solo la carga: …), memoria disponible antes 8,1 GB, después 3,2 GB", or why there is no time.
    public static func loadText(_ load: BatteryModelLoad) -> String {
        let language = AppLanguage.current
        if load == .unfinished {
            return language.pick(es: "carga del modelo sin terminar: sin tiempo de carga",
                                 en: "model load not finished: no load time", ko: "모델 로드가 완료되지 않음: 로드 시간 없음",
                                 zh: "模型加载未完成：无加载时间")
        }
        guard let figures = load.figures else {
            return language.pick(es: "modelo ya cargado: sin tiempo de carga",
                                 en: "model already loaded: no load time", ko: "모델이 이미 로드됨: 로드 시간 없음",
                                 zh: "模型已加载：无加载时间")
        }
        let seconds = CapabilityText.secondsText(figures.seconds) ?? ""
        let time = language.pick(
            es: "carga del modelo \(seconds) (solo la carga: los pesos mapeados se leen después)",
            en: "model load \(seconds) (the load only: mapped weights are read later)",
            ko: "모델 로드 \(seconds)(로드에 걸린 시간만 해당: 매핑된 가중치는 나중에 읽음)",
            zh: "模型加载\(seconds)（仅指加载本身：映射的权重稍后才读取）")
        let memory = [
            figures.availableBeforeBytes.map {
                language.pick(es: "antes ", en: "before ", ko: "로드 전 ", zh: "加载前") + gigabytes($0)
            },
            figures.availableAfterBytes.map {
                language.pick(es: "después ", en: "after ", ko: "로드 후 ", zh: "加载后") + gigabytes($0)
            },
        ].compactMap { $0 }.joined(separator: language.clauseComma)
        guard !memory.isEmpty else { return time }
        return time + language.pick(es: ", memoria disponible ", en: ", available memory ",
                                    ko: ", 사용 가능한 메모리: ", zh: "，可用内存：") + memory
    }

    /// "Ejecución abcd1234: 2027-01-15T08:00:00Z · 60,0 s · terminada · sin interrupciones". `rows`: the row
    /// numbers the run produced, named when the report holds more than one run.
    public static func runLine(_ run: BatteryRun, rows: [Int]?, showsIdentity: Bool) -> String {
        let language = AppLanguage.current
        var parts = [ExportText.isoDate(run.startedAt), CapabilityText.secondsText(run.duration),
                     endingText(run.ending), interruptionsText(run.interruptions),
                     run.firstLoad.map(loadText)].compactMap { $0 }
        if showsIdentity {
            parts.insert(contentsOf: identityParts(run.environment), at: 0)
        }
        if let hash = run.environment.probeBankHash {
            parts.append(language.pick(es: "banco de pruebas ", en: "test bank ", ko: "문제 은행 ", zh: "测试题库：") + hash)
        }
        if let rows, !rows.isEmpty {
            parts.append(language.pick(es: "pruebas ", en: "tests ", ko: "테스트 ", zh: "测试")
                + rows.map(String.init).joined(separator: language.itemComma))
        }
        let name = language.pick(es: "Ejecución ", en: "Run ", ko: "실행 ", zh: "运行") + run.id
        return language.labelled(name, parts.joined(separator: " · "))
    }

    private static func identityParts(_ environment: InferenceEnvironment) -> [String] {
        let app = environment.appBuild.map {
            AppLanguage.current.pick(es: "app ", en: "app ", ko: "앱 빌드 ", zh: "App构建") + $0
        }
        return [engineSummary(environment), environment.deviceModel, environment.osBuild, app].compactMap { $0 }
    }

    /// "Ejecuciones en entornos distintos: versión del motor."; nil unless the report is mixed.
    public static func mixedLine(_ report: CapabilityReport) -> String? {
        guard report.hasMixedEnvironments else { return nil }
        let fields = differingFields(report.runs.map(\.environment), includesModel: true)
        let titles = AppLanguage.current.list(fields.map(\.title))
        return AppLanguage.current.pick(es: "Ejecuciones en entornos distintos: \(titles).",
                                        en: "Runs in different environments: \(titles).",
                                        ko: "서로 다른 환경에서 실행됨: \(titles).", zh: "各次运行的环境不同：\(titles)。")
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
        let language = AppLanguage.current
        return value ? language.pick(es: "sí", en: "yes", ko: "예", zh: "是")
            : language.pick(es: "no", en: "no", ko: "아니요", zh: "否")
    }
}

extension InferenceIdentityField {
    public var title: String {
        let language = AppLanguage.current
        return switch self {
        case .engine: language.pick(es: "motor", en: "engine", ko: "실행 엔진", zh: "运行引擎")
        case .engineVersion: language.pick(es: "versión del motor", en: "engine version", ko: "엔진 버전", zh: "引擎版本")
        case .engineBinary: language.pick(es: "binario del motor", en: "engine binary", ko: "엔진 바이너리", zh: "引擎二进制文件")
        case .osVersion: language.pick(es: "versión del sistema", en: "OS version", ko: "시스템 버전", zh: "系统版本")
        case .osBuild: language.pick(es: "compilación del sistema", en: "OS build", ko: "시스템 빌드", zh: "系统构建版本")
        case .deviceModel: language.pick(es: "modelo de dispositivo", en: "device model", ko: "기기 모델", zh: "设备型号")
        case .appBuild: language.pick(es: "compilación de la app", en: "app build", ko: "앱 빌드", zh: "App构建版本")
        case .model: language.pick(es: "modelo", en: "model", ko: "모델", zh: "模型")
        case .expertCache: language.pick(es: "caché de expertos", en: "expert cache", ko: "전문가 캐시", zh: "专家缓存")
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
        var parts = fields.isEmpty ? [] : [AppLanguage.current.list(fields.map(\.title))]
        if !mixed.isEmpty {
            let short = InferenceEnvironmentText.mixedShort
            let letters = AppLanguage.current.list(mixed)
            parts.append(AppLanguage.current.pick(es: "\(short) en \(letters)", en: "\(short) in \(letters)",
                                                  ko: "\(short)(\(letters) 모델)", zh: "\(letters)为\(short)"))
        }
        let detail = parts.joined(separator: AppLanguage.current.clauseSemicolon)
        return AppLanguage.current.pick(es: "Se ejecutaron en entornos distintos: \(detail).",
                                        en: "Ran in different environments: \(detail).",
                                        ko: "서로 다른 환경에서 실행됨: \(detail).", zh: "运行环境不同：\(detail)。")
    }
}
