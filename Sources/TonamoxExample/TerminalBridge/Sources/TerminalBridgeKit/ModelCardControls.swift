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
    public static let pause = "Pausar"
    public static let resume = "Reanudar"
    public static let retry = "Reintentar"
    public static let cancel = "Cancelar"
    public static let pauseSymbol = "pause.fill"
    public static let resumeSymbol = "play.fill"
    public static let retrySymbol = "arrow.clockwise"
    public static let cancelSymbol = "xmark"
    public static let cancelRefusalTitle = "No se puede cancelar"
    public static let resumeBlockedHint = "Otra descarga está en curso; reanuda esta cuando termine."
    public static let retryBlockedHint = "Otra descarga está en curso; reinténtalo cuando termine."
    /// The file is downloading, but from another screen of the app that owns its controls.
    public static let downloadingElsewhere = "Se está descargando desde otra pantalla de la app."

    /// «42 %» with a no-break space, rounded down so a nearly finished download never reads «100 %».
    public static func percent(_ fraction: Double) -> String {
        "\(Int((min(max(fraction, 0), 1) * 100).rounded(.down)))\u{00A0}%"
    }

    /// «Descargando · 42 %», «En pausa · 42 %», «Descargando…» before the size is known.
    public static func statusLine(_ state: CardDownloadState) -> String {
        switch state {
        case .downloading(let fraction):
            fraction.map { "Descargando · " + percent($0) } ?? "Descargando…"
        case .paused(let fraction):
            fraction.map { "En pausa · " + percent($0) } ?? "En pausa"
        case .failed(let message, _):
            "La descarga falló: " + message
        }
    }

    /// The progress bar's value for VoiceOver.
    public static func spokenProgress(_ state: CardDownloadState) -> String {
        state.fraction.map { percent($0) + " descargado" } ?? statusLine(state)
    }

    /// The status without the percentage, so VoiceOver does not read it twice next to the progress value.
    public static func statusWord(_ state: CardDownloadState) -> String {
        if case .paused = state { return "En pausa" }
        return "Descargando"
    }

    public static let cancelConfirmTitle = "¿Cancelar la descarga?"
    public static let cancelConfirmMessage = "Se descarta lo ya descargado y la próxima vez empieza de cero. "
        + "Para seguir después, usa «Pausar»."
    public static let cancelConfirm = "Descartar descarga"

    public static func pauseLabel(name: String) -> String { "Pausar la descarga de " + name }
    public static func resumeLabel(name: String) -> String { "Reanudar la descarga de " + name }
    public static func retryLabel(name: String) -> String { "Reintentar la descarga de " + name }
    public static func cancelLabel(name: String) -> String { "Cancelar la descarga de " + name }
}

public enum ModelCardDeleteText {
    public static let symbol = "trash"
    public static let confirm = "Borrar"
    public static let refusalTitle = "No se puede borrar"
    public static let ok = "Aceptar"

    /// «Gemma 4 E2B Q4_K_M».
    private static func fullName(_ name: String, weights: LocalWeightsSummary) -> String {
        ([name] + [weights.quantization].compactMap { $0 }).joined(separator: " ")
    }

    public static func buttonLabel(name: String, weights: LocalWeightsSummary) -> String {
        "Borrar " + fullName(name, weights: weights)
    }

    public static func confirmTitle(name: String, weights: LocalWeightsSummary) -> String {
        "¿Borrar " + fullName(name, weights: weights) + "?"
    }

    /// Names the space it frees; an unknown size is not guessed.
    public static func confirmMessage(weights: LocalWeightsSummary) -> String {
        let freed = weights.sizeText.map { "Se liberarán " + $0 + ". " } ?? ""
        return freed + "Para volver a usarlo tendrás que descargarlo o importarlo de nuevo."
    }

    /// The chat's model is loaded or about to be.
    public static func selectedRefusal(name: String) -> String {
        name + " es el modelo elegido para el chat (y lo sirve el servidor web si está activo). Elige otro modelo antes de borrarlo."
    }

    public static let runningTestsRefusal = "Las pruebas de capacidades usan los modelos. Bórralo cuando terminen."

    /// «Borrado. Se liberaron 3,2 GB.»; a symlink frees nothing on disk.
    public static func deleted(freedBytes: Int64) -> String {
        freedBytes > 0 ? "Borrado. Se liberaron " + ModelPickerText.sizeText(freedBytes) + "." : "Borrado."
    }
}
