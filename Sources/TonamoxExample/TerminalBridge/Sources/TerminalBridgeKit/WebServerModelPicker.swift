import Foundation

// Pure parts of the «Modelo servido» row on TonamoxTerminal's "Servidor web" screen and the list it opens. The row
// changes the app's one selection, which the chat uses too: two selections would keep two models resident.

extension ModelEngineSource {
    /// Runs on this iPhone, so the web server may serve it: the SDK has no consent step for a served request.
    /// Apple's model must also be available; ``WebServerModelPicker/servable(_:source:appleIsServable:)`` checks that.
    public var isServableByWebServer: Bool {
        switch self {
        case .mlx, .gguf, .apple: true
        case .cloudPreset, .compatibleServer, .echo: false
        }
    }
}

/// Where the «Modelo servido» row stands.
public enum ServedModelRowState: Hashable, Sendable {
    /// Stopped: the choice is what «Iniciar» will serve.
    case beforeStart
    /// A load for a start or a switch is running; the row cannot change until it ends.
    case loading
    case serving
    /// Running but serving nothing: the selection cannot be served, or its load failed.
    case notServed

    /// `isRunning`: the server exists and «Iniciar» is not offered (also true while it starts).
    public init(isRunning: Bool, isLoading: Bool, servedID: String?, selectedID: String?) {
        if isLoading {
            self = .loading
        } else if !isRunning {
            self = .beforeStart
        } else if let servedID, servedID == selectedID {
            self = .serving
        } else {
            self = .notServed
        }
    }
}

public enum WebServerModelPicker {
    public static let pageTitle = "Modelo servido"
    public static let noSelectionValue = "Ninguno"
    public static let sharedSelectionFooter = "El chat usa el mismo modelo: cambiarlo aquí también lo cambia en el chat."
    public static let listFooter = "Solo los modelos que funcionan en este iPhone; los motores remotos no se sirven. "
        + sharedSelectionFooter
    public static let emptyList = "No hay en este iPhone ningún modelo que se pueda servir. Descarga uno desde "
        + ModelPickerText.chipReference + "."
    public static let defaultLoadingText = "Cargando el modelo…"

    /// The choices the list offers, in input order: on-device engines only, and Apple's model only when
    /// `appleIsServable`.
    public static func servable<Item>(
        _ items: [Item], source: (Item) -> ModelEngineSource, appleIsServable: Bool
    ) -> [Item] {
        items.filter { item in
            let kind = source(item)
            return kind.isServableByWebServer && (kind != .apple || appleIsServable)
        }
    }

    public static func rowTitle(_ state: ServedModelRowState) -> String {
        state == .beforeStart ? "Modelo que se servirá" : "Modelo servido"
    }

    /// The line under the model's name; nil when the name says it all.
    public static func statusLine(_ state: ServedModelRowState, progress: String) -> String? {
        switch state {
        case .loading: progress.isEmpty ? defaultLoadingText : progress
        case .notServed: "Ahora no se sirve ningún modelo."
        case .beforeStart, .serving: nil
        }
    }

    public static func accessibilityLabel(
        state: ServedModelRowState, modelTitle: String?, safetyFiltersRemoved: Bool, progress: String
    ) -> String {
        var parts = [rowTitle(state), modelTitle ?? noSelectionValue]
        if safetyFiltersRemoved { parts.append(ModifiedModelHeuristic.label) }
        if let line = statusLine(state, progress: progress) { parts.append(line) }
        return parts.joined(separator: ", ")
    }

    /// `isRunningCapabilityTests` wins: the battery keeps its engine until it ends.
    public static func accessibilityHint(_ state: ServedModelRowState, isRunningCapabilityTests: Bool) -> String {
        if isRunningCapabilityTests { return ModelPickerText.runningTestsFooter }
        switch state {
        case .loading:
            return "Podrás cambiarlo cuando termine de cargar."
        case .beforeStart:
            return "Abre los modelos de este iPhone. El elegido es el que servirá el servidor y el que usa el chat."
        case .serving, .notServed:
            return "Abre los modelos de este iPhone. Al cambiarlo, las peticiones en curso terminan con un error y "
                + "el chat pasa a usar el mismo modelo."
        }
    }
}
