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
    public static var pageTitle: String { AppLanguage.current.pick(es: "Modelo servido", en: "Served Model") }
    public static var noSelectionValue: String { AppLanguage.current.pick(es: "Ninguno", en: "None") }
    public static var sharedSelectionFooter: String {
        AppLanguage.current.pick(es: "El chat usa el mismo modelo: cambiarlo aquí también lo cambia en el chat.",
                                 en: "The chat uses the same model: changing it here also changes it in the chat.")
    }
    public static var listFooter: String {
        AppLanguage.current.pick(es: "Solo los modelos que funcionan en este iPhone; los motores remotos no se sirven. ",
                                 en: "Only the models that run on this iPhone; remote engines are not served. ")
            + sharedSelectionFooter
    }
    public static var emptyList: String {
        AppLanguage.current.pick(es: "No hay en este iPhone ningún modelo que se pueda servir. Descarga uno desde ",
                                 en: "There is no model on this iPhone that can be served. Download one from ")
            + ModelPickerText.chipReference + "."
    }
    public static var defaultLoadingText: String {
        AppLanguage.current.pick(es: "Cargando el modelo…", en: "Loading the model…")
    }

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
        state == .beforeStart
            ? AppLanguage.current.pick(es: "Modelo que se servirá", en: "Model to Serve")
            : pageTitle
    }

    /// The line under the model's name; nil when the name says it all.
    public static func statusLine(_ state: ServedModelRowState, progress: String) -> String? {
        switch state {
        case .loading: progress.isEmpty ? defaultLoadingText : progress
        case .notServed: AppLanguage.current.pick(es: "Ahora no se sirve ningún modelo.",
                                                  en: "No model is being served now.")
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
        return switch (state, AppLanguage.current) {
        case (.loading, .es): "Podrás cambiarlo cuando termine de cargar."
        case (.loading, .en): "You can change it when it finishes loading."
        case (.beforeStart, .es):
            "Abre los modelos de este iPhone. El elegido es el que servirá el servidor y el que usa el chat."
        case (.beforeStart, .en):
            "Opens this iPhone's models. The chosen one is the one the server will serve and the chat uses."
        case (.serving, .es), (.notServed, .es):
            "Abre los modelos de este iPhone. Al cambiarlo, las peticiones en curso terminan con un error y el chat "
                + "pasa a usar el mismo modelo."
        case (.serving, .en), (.notServed, .en):
            "Opens this iPhone's models. Changing it ends the requests in progress with an error and the chat "
                + "switches to the same model."
        }
    }
}
