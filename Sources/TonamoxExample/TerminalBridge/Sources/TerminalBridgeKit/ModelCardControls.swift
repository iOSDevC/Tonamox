import Foundation

// Pure parts of the model cards' download controls, the delete button and the «Recomendados» size floor.

/// Parameter count of a model, from its names or, failing that, from its file size and bits per weight.
public enum ModelParameterEstimate {
    /// «Recomendados para este iPhone» leaves out models below this many billion parameters; search still lists them.
    public static let recommendedMinimumBillions = 1.0

    /// "270M", "0.6B", "1.7B" or Gemma's "E2B" as a separate word. An "A3B" (active parameters of a mixture of
    /// experts) and "8x7B" are not read: the first is not the total, the second needs the size fallback.
    private static let expression: NSRegularExpression = {
        do {
            return try NSRegularExpression(pattern: #"(?:^|[^A-Za-z0-9.])[Ee]?(\d+(?:\.\d+)?)([MmBb])(?![A-Za-z0-9])"#)
        } catch {
            preconditionFailure("Invalid parameter-count pattern: \(error)")
        }
    }()

    /// The largest figure written in the first name that has one, in billions.
    public static func billions(inName name: String) -> Double? {
        let range = NSRange(name.startIndex..., in: name)
        let figures = expression.matches(in: name, range: range).compactMap { match -> Double? in
            guard let number = Range(match.range(at: 1), in: name), let unit = Range(match.range(at: 2), in: name),
                  let value = Double(name[number]) else { return nil }
            return name[unit].lowercased() == "m" ? value / 1000 : value
        }
        return figures.max()
    }

    /// From the names first; else bytes × 8 / bits. Nominal bits understate K-quants slightly, so the size estimate
    /// errs high, never hiding a model that is really above the floor. nil when neither is known.
    public static func billions(names: [String], byteCount: Int64?, bitsPerWeight: Int?) -> Double? {
        if let named = names.lazy.compactMap(billions(inName:)).first { return named }
        guard let byteCount, byteCount > 0, let bitsPerWeight, bitsPerWeight > 0 else { return nil }
        return Double(byteCount) * 8 / Double(bitsPerWeight) / 1_000_000_000
    }

    /// True only when the estimate is known and under ``recommendedMinimumBillions``.
    public static func isBelowRecommendedSize(names: [String], byteCount: Int64?, bitsPerWeight: Int?) -> Bool {
        guard let estimate = billions(names: names, byteCount: byteCount, bitsPerWeight: bitsPerWeight) else {
            return false
        }
        return estimate < recommendedMinimumBillions
    }

    /// Catalogue entries recommended despite the floor.
    public static let recommendedDespiteSize: Set<String> = ["qwen35_0_8b", "lfm2_5_230m_gguf", "lfm2_5_350m_gguf"]

    public static func isBelowRecommendedSize(catalogueID: String, names: [String], byteCount: Int64?,
                                              bitsPerWeight: Int?) -> Bool {
        guard !recommendedDespiteSize.contains(catalogueID) else { return false }
        return isBelowRecommendedSize(names: names, byteCount: byteCount, bitsPerWeight: bitsPerWeight)
    }
}

/// A download a card shows, mirrored from TonamoxCore's `ModelDownloadStatus`, which the Kit cannot import.
public enum CardDownloadState: Hashable, Sendable {
    /// `fraction` is nil until the size is known.
    case downloading(fraction: Double?)
    case paused(fraction: Double?)
    case failed(message: String, canResume: Bool)

    public var fraction: Double? {
        switch self {
        case .downloading(let fraction), .paused(let fraction): fraction
        case .failed: nil
        }
    }

    public var isTransferring: Bool {
        if case .downloading = self { return true }
        return false
    }

    /// «Cancelar» stops the transfer or throws the partial file away; a failure with nothing on disk has neither.
    public var canCancel: Bool { isTransferring || canResume }

    /// «Reanudar» continues from the partial file.
    public var canResume: Bool {
        switch self {
        case .downloading: false
        case .paused: true
        case .failed(_, let canResume): canResume
        }
    }

    /// «Reintentar» starts again from zero: the attempt failed before anything reached the disk.
    public var canRetry: Bool {
        if case .failed(_, let canResume) = self { return !canResume }
        return false
    }
}

public enum ModelCardDownloadText {
    public static var pause: String { AppLanguage.current.pick(es: "Pausar", en: "Pause", ko: "일시 정지", zh: "暂停") }
    public static var resume: String { AppLanguage.current.pick(es: "Reanudar", en: "Resume", ko: "재개", zh: "继续") }
    public static var retry: String { AppLanguage.current.pick(es: "Reintentar", en: "Retry", ko: "재시도", zh: "重试") }
    public static var cancel: String { AppLanguage.current.pick(es: "Cancelar", en: "Cancel", ko: "취소", zh: "取消") }
    public static let pauseSymbol = "pause.fill"
    public static let resumeSymbol = "play.fill"
    public static let retrySymbol = "arrow.clockwise"
    public static let cancelSymbol = "xmark"
    public static var cancelRefusalTitle: String {
        AppLanguage.current.pick(es: "No se puede cancelar", en: "Cannot Cancel", ko: "취소할 수 없음", zh: "无法取消")
    }
    public static var resumeBlockedHint: String {
        AppLanguage.current.pick(es: "Otra descarga está en curso; reanuda esta cuando termine.",
                                 en: "Another download is in progress; resume this one when it finishes.",
                                 ko: "다른 다운로드가 진행 중입니다. 완료되면 이 다운로드를 재개하십시오.", zh: "另一项下载正在进行；请在它完成后继续此下载。")
    }
    public static var retryBlockedHint: String {
        AppLanguage.current.pick(es: "Otra descarga está en curso; reinténtalo cuando termine.",
                                 en: "Another download is in progress; retry when it finishes.",
                                 ko: "다른 다운로드가 진행 중입니다. 완료되면 다시 시도하십시오.", zh: "另一项下载正在进行；请在它完成后重试。")
    }
    /// The file is downloading, but from another screen of the app that owns its controls.
    public static var downloadingElsewhere: String {
        AppLanguage.current.pick(es: "Se está descargando desde otra pantalla de la app.",
                                 en: "It is downloading from another screen of the app.",
                                 ko: "앱의 다른 화면에서 다운로드 중입니다.", zh: "正在从App的其他界面下载。")
    }

    /// «42 %» with a no-break space ("42%" in English), rounded down so a nearly finished download never reads 100.
    public static func percent(_ fraction: Double) -> String {
        let value = Int((min(max(fraction, 0), 1) * 100).rounded(.down))
        return AppLanguage.current.pick(es: "\(value)\u{00A0}%", en: "\(value)%", ko: "\(value)%", zh: "\(value)%")
    }

    /// «Descargando · 42 %», «En pausa · 42 %», «Descargando…» before the size is known.
    public static func statusLine(_ state: CardDownloadState) -> String {
        let language = AppLanguage.current
        switch state {
        case .downloading(let fraction):
            return fraction.map { statusWord(state) + " · " + percent($0) }
                ?? language.pick(es: "Descargando…", en: "Downloading…", ko: "다운로드 중…", zh: "正在下载…")
        case .paused(let fraction):
            return fraction.map { statusWord(state) + " · " + percent($0) } ?? statusWord(state)
        case .failed(let message, _):
            return language.pick(es: "La descarga falló: ", en: "The download failed: ",
                                 ko: "다운로드 실패: ", zh: "下载失败：") + message
        }
    }

    /// The progress bar's value for VoiceOver.
    public static func spokenProgress(_ state: CardDownloadState) -> String {
        state.fraction.map {
            AppLanguage.current.pick(es: percent($0) + " descargado", en: percent($0) + " downloaded",
                                     ko: "\(percent($0)) 다운로드됨", zh: "已下载\(percent($0))")
        } ?? statusLine(state)
    }

    /// The status without the percentage, so VoiceOver does not read it twice next to the progress value.
    public static func statusWord(_ state: CardDownloadState) -> String {
        switch state {
        case .downloading:
            AppLanguage.current.pick(es: "Descargando", en: "Downloading", ko: "다운로드 중", zh: "正在下载")
        case .paused:
            AppLanguage.current.pick(es: "En pausa", en: "Paused", ko: "일시 정지됨", zh: "已暂停")
        case .failed:
            AppLanguage.current.pick(es: "La descarga falló", en: "Download failed", ko: "다운로드 실패", zh: "下载失败")
        }
    }

    public static var cancelConfirmTitle: String {
        AppLanguage.current.pick(es: "¿Cancelar la descarga?", en: "Cancel the Download?",
                                 ko: "다운로드를 취소하겠습니까?", zh: "要放弃此次下载吗？")
    }
    /// A split keeps the parts that were on disk before the download.
    public static func cancelConfirmMessage(isSplit: Bool = false) -> String {
        guard !isSplit else {
            return AppLanguage.current.pick(
                es: "Se descarta lo que escribió esta descarga; las partes que ya estaban completas se conservan. Para "
                    + "seguir después, usa «\(pause)».",
                en: "What this download wrote is discarded; parts that were already complete are kept. To continue "
                    + "later, use “\(pause)”.",
                ko: "이번 다운로드로 저장된 내용은 폐기되며, 이미 완료되어 있던 부분은 유지됩니다. 나중에 계속하려면 ‘\(pause)’ 버튼을 사용하십시오.",
                zh: "此次下载写入的内容会被丢弃；此前已完整的部分会保留。若要稍后继续，请使用“\(pause)”。")
        }
        return AppLanguage.current.pick(
            es: "Se descarta lo ya descargado y la próxima vez empieza de cero. Para seguir después, usa «\(pause)».",
            en: "What was already downloaded is discarded and the next time starts from zero. To continue later, "
                + "use “\(pause)”.",
            ko: "이미 다운로드한 내용은 폐기되며 다음에는 처음부터 다시 시작합니다. 나중에 계속하려면 ‘\(pause)’ 버튼을 사용하십시오.",
            zh: "已下载的内容会被丢弃，下次将从头开始。若要稍后继续，请使用“\(pause)”。")
    }
    public static var cancelConfirm: String {
        AppLanguage.current.pick(es: "Descartar descarga", en: "Discard Download", ko: "다운로드 폐기", zh: "放弃下载")
    }

    public static func pauseLabel(name: String) -> String {
        AppLanguage.current.pick(es: "Pausar la descarga de " + name, en: "Pause the download of " + name,
                                 ko: "\(name) 다운로드 일시 정지", zh: "暂停下载\(name)")
    }
    public static func resumeLabel(name: String) -> String {
        AppLanguage.current.pick(es: "Reanudar la descarga de " + name, en: "Resume the download of " + name,
                                 ko: "\(name) 다운로드 재개", zh: "继续下载\(name)")
    }
    public static func retryLabel(name: String) -> String {
        AppLanguage.current.pick(es: "Reintentar la descarga de " + name, en: "Retry the download of " + name,
                                 ko: "\(name) 다운로드 재시도", zh: "重试下载\(name)")
    }
    public static func cancelLabel(name: String) -> String {
        AppLanguage.current.pick(es: "Cancelar la descarga de " + name, en: "Cancel the download of " + name,
                                 ko: "\(name) 다운로드 취소", zh: "取消下载\(name)")
    }
}

public enum ModelCardDeleteText {
    public static let symbol = "trash"
    public static var confirm: String { AppLanguage.current.pick(es: "Borrar", en: "Delete", ko: "삭제", zh: "删除") }
    public static var refusalTitle: String {
        AppLanguage.current.pick(es: "No se puede borrar", en: "Cannot Delete", ko: "삭제할 수 없음", zh: "无法删除")
    }
    public static var ok: String { AppLanguage.current.pick(es: "Aceptar", en: "OK", ko: "확인", zh: "好") }

    /// «Gemma 4 E2B Q4_K_M».
    private static func fullName(_ name: String, weights: LocalWeightsSummary) -> String {
        ([name] + [weights.quantization].compactMap { $0 }).joined(separator: " ")
    }

    public static func buttonLabel(name: String, weights: LocalWeightsSummary) -> String {
        let model = fullName(name, weights: weights)
        return AppLanguage.current.pick(es: "Borrar \(model)", en: "Delete \(model)",
                                        ko: "\(model) 삭제", zh: "删除\(model)")
    }

    public static func confirmTitle(name: String, weights: LocalWeightsSummary) -> String {
        let model = fullName(name, weights: weights)
        return AppLanguage.current.pick(es: "¿Borrar \(model)?", en: "Delete \(model)?",
                                        ko: "‘\(model)’ 모델을 삭제하겠습니까?", zh: "删除“\(model)”？")
    }

    /// Names the space it frees; an unknown size is not guessed.
    public static func confirmMessage(weights: LocalWeightsSummary) -> String {
        switch AppLanguage.current {
        case .es:
            let freed = weights.sizeText.map { "Se liberarán " + $0 + ". " } ?? ""
            return freed + "Para volver a usarlo tendrás que descargarlo o importarlo de nuevo."
        case .en:
            let freed = weights.sizeText.map { $0 + " will be freed. " } ?? ""
            return freed + "To use it again you will have to download or import it again."
        case .ko:
            let freed = weights.sizeText.map { ["\($0)의 공간이 확보됩니다."] } ?? []
            return AppLanguage.ko.sentences(freed + ["다시 사용하려면 새로 다운로드하거나 가져와야 합니다."])
        case .zhHans:
            let freed = weights.sizeText.map { ["将释放\($0)。"] } ?? []
            return AppLanguage.zhHans.sentences(freed + ["若要再次使用，需要重新下载或导入。"])
        }
    }

    /// The chat's model is loaded or about to be.
    public static func selectedRefusal(name: String) -> String {
        AppLanguage.current.pick(
            es: name + " es el modelo elegido para el chat (y lo sirve el servidor web si está activo). Elige otro "
                + "modelo antes de borrarlo.",
            en: name + " is the model chosen for the chat (and the web server serves it if it is on). Choose another "
                + "model before deleting it.",
            ko: "\(name): 현재 대화에 선택된 모델입니다(웹 서버가 켜져 있으면 웹 서버도 이 모델을 제공합니다). 삭제하기 전에 다른 모델을 선택하십시오.",
            zh: "\(name)是对话当前选择的模型（网页服务器打开时也提供此模型）。若要删除它，请先选择其他模型。")
    }

    public static var runningTestsRefusal: String {
        AppLanguage.current.pick(es: "Las pruebas de capacidades usan los modelos. Bórralo cuando terminen.",
                                 en: "The capability tests are using the models. Delete it when they finish.",
                                 ko: "능력 테스트에서 모델을 사용하고 있습니다. 테스트가 끝나면 삭제하십시오.", zh: "能力测试正在使用这些模型。请在测试完成后再删除。")
    }

    /// «Borrado. Se liberaron 3,2 GB.»; a symlink frees nothing on disk.
    public static func deleted(freedBytes: Int64) -> String {
        guard freedBytes > 0 else {
            return AppLanguage.current.pick(es: "Borrado.", en: "Deleted.", ko: "삭제했습니다.", zh: "已删除。")
        }
        let size = ModelPickerText.sizeText(freedBytes)
        return AppLanguage.current.pick(es: "Borrado. Se liberaron " + size + ".", en: "Deleted. " + size + " freed.",
                                        ko: "삭제했습니다. \(size)의 공간이 확보되었습니다.", zh: "已删除。已释放\(size)。")
    }
}
