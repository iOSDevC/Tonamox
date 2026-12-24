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
    public static var pageTitle: String {
        AppLanguage.current.pick(es: "Modelo servido", en: "Served Model", ko: "제공 중인 모델", zh: "服务器所用模型")
    }
    public static var noSelectionValue: String {
        AppLanguage.current.pick(es: "Ninguno", en: "None", ko: "없음", zh: "无")
    }
    public static var sharedSelectionFooter: String {
        AppLanguage.current.pick(es: "El chat usa el mismo modelo: cambiarlo aquí también lo cambia en el chat.",
                                 en: "The chat uses the same model: changing it here also changes it in the chat.",
                                 ko: "대화에서도 같은 모델을 사용합니다. 여기에서 변경하면 대화에서도 변경됩니다.",
                                 zh: "对话使用同一模型：在此处更改后，对话中的模型也会更改。")
    }
    public static var listFooter: String {
        let scope = AppLanguage.current.pick(
            es: "Solo los modelos que funcionan en este iPhone; los motores remotos no se sirven.",
            en: "Only the models that run on this iPhone; remote engines are not served.",
            ko: "이 iPhone에서 실행되는 모델만 표시됩니다. 원격 실행 엔진은 제공되지 않습니다.",
            zh: "仅限在此iPhone上运行的模型；不提供远程引擎。")
        return AppLanguage.current.sentences([scope, sharedSelectionFooter])
    }
    public static var emptyList: String {
        let chip = ModelPickerText.chipReference
        return AppLanguage.current.pick(
            es: "No hay en este iPhone ningún modelo que se pueda servir. Descarga uno desde \(chip).",
            en: "There is no model on this iPhone that can be served. Download one from \(chip).",
            ko: "이 iPhone에는 제공할 수 있는 모델이 없습니다. \(chip)에서 모델을 다운로드하십시오.",
            zh: "此iPhone上没有可供服务器使用的模型。请通过\(chip)下载一个。")
    }
    public static var defaultLoadingText: String {
        AppLanguage.current.pick(es: "Cargando el modelo…", en: "Loading the model…", ko: "모델을 로드하는 중…",
                                 zh: "正在加载模型…")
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
            ? AppLanguage.current.pick(es: "Modelo que se servirá", en: "Model to Serve", ko: "제공할 모델", zh: "服务器将提供的模型")
            : pageTitle
    }

    /// The line under the model's name; nil when the name says it all.
    public static func statusLine(_ state: ServedModelRowState, progress: String) -> String? {
        switch state {
        case .loading: progress.isEmpty ? defaultLoadingText : progress
        case .notServed: AppLanguage.current.pick(es: "Ahora no se sirve ningún modelo.",
                                                  en: "No model is being served now.",
                                                  ko: "지금은 제공 중인 모델이 없습니다.", zh: "服务器目前未提供任何模型。")
        case .beforeStart, .serving: nil
        }
    }

    public static func accessibilityLabel(
        state: ServedModelRowState, modelTitle: String?, safetyFiltersRemoved: Bool, progress: String
    ) -> String {
        var parts = [rowTitle(state), modelTitle ?? noSelectionValue]
        if safetyFiltersRemoved { parts.append(ModifiedModelHeuristic.label) }
        if let line = statusLine(state, progress: progress) { parts.append(line) }
        return parts.joined(separator: AppLanguage.current.clauseComma)
    }

    /// `isRunningCapabilityTests` wins: the battery keeps its engine until it ends.
    public static func accessibilityHint(_ state: ServedModelRowState, isRunningCapabilityTests: Bool) -> String {
        if isRunningCapabilityTests { return ModelPickerText.runningTestsFooter }
        return switch (state, AppLanguage.current) {
        case (.loading, .es): "Podrás cambiarlo cuando termine de cargar."
        case (.loading, .en): "You can change it when it finishes loading."
        case (.loading, .ko): "로드가 끝나면 변경할 수 있습니다."
        case (.loading, .zhHans): "加载完成后即可更改。"
        case (.beforeStart, .es):
            "Abre los modelos de este iPhone. El elegido es el que servirá el servidor y el que usa el chat."
        case (.beforeStart, .en):
            "Opens this iPhone's models. The chosen one is the one the server will serve and the chat uses."
        case (.beforeStart, .ko):
            "이 iPhone의 모델을 엽니다. 선택한 모델은 서버가 제공하고 대화에서도 사용됩니다."
        case (.beforeStart, .zhHans):
            "打开此iPhone上的模型。所选模型将由服务器提供，并用于对话。"
        case (.serving, .es), (.notServed, .es):
            "Abre los modelos de este iPhone. Al cambiarlo, las peticiones en curso terminan con un error y el chat "
                + "pasa a usar el mismo modelo."
        case (.serving, .en), (.notServed, .en):
            "Opens this iPhone's models. Changing it ends the requests in progress with an error and the chat "
                + "switches to the same model."
        case (.serving, .ko), (.notServed, .ko):
            "이 iPhone의 모델을 엽니다. 모델을 변경하면 진행 중인 요청이 오류와 함께 종료되고 대화도 같은 모델로 전환됩니다."
        case (.serving, .zhHans), (.notServed, .zhHans):
            "打开此iPhone上的模型。更改模型后，正在处理的请求会中断并返回错误，对话也会改用同一模型。"
        }
    }
}
