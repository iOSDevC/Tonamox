import Foundation

/// Which saved capability results «Resultados guardados» lists: by default not those of a model whose weights are
/// no longer on the device. View filtering only; the stored reports are never touched.
public struct SavedModelVisibility: Equatable, Sendable {
    public static let showsDeletedDefaultsKey = "capabilityTests.showsDeletedModels"

    /// Saved keys to list, in the saved order.
    public let visible: [String]
    /// Saved keys whose model is no longer installed, shown or not.
    public let deleted: Set<String>

    /// `installed` is nil while the catalogue has not been read: then nothing counts as deleted, so a cold start
    /// never hides a row.
    public init(saved: [String], installed: Set<String>?, showsDeleted: Bool) {
        let deleted = installed.map { installed in
            Set(saved.filter { Self.canBeDeleted($0) && !installed.contains($0) })
        } ?? []
        self.deleted = deleted
        visible = showsDeleted ? saved : saved.filter { !deleted.contains($0) }
    }

    /// Saved models left out of ``visible``.
    public var hiddenCount: Int {
        deleted.count - deleted.filter(visible.contains).count
    }

    public func isDeleted(_ modelKey: String) -> Bool {
        deleted.contains(modelKey)
    }

    /// Only weights on disk (the `mlx:` and `gguf:` keys of ``CapabilityModelKey``) can be deleted; Apple
    /// Intelligence keys follow the OS version, and other keys are never matched against the catalogue.
    public static func canBeDeleted(_ modelKey: String) -> Bool {
        modelKey.hasPrefix("mlx:") || modelKey.hasPrefix("gguf:")
    }
}

extension CapabilityText {
    public static var showDeletedModels: String {
        AppLanguage.current.pick(es: "Mostrar modelos eliminados", en: "Show Deleted Models",
                                 ko: "삭제된 모델 표시", zh: "显示已删除的模型")
    }
    public static var deletedModelMark: String {
        AppLanguage.current.pick(es: "Eliminado", en: "Deleted", ko: "삭제됨", zh: "已删除")
    }
    public static var deletedModelMarkLabel: String {
        AppLanguage.current.pick(es: "Modelo eliminado del dispositivo", en: "Model deleted from the device",
                                 ko: "기기에서 삭제된 모델", zh: "已从设备中删除的模型")
    }

    /// Under the toggle: how many saved models are no longer on the device.
    public static func deletedModelsCaption(_ count: Int, shown: Bool) -> String {
        switch (AppLanguage.current, count == 1, shown) {
        case (.es, true, false): "1 modelo eliminado oculto."
        case (.es, false, false): "\(count) modelos eliminados ocultos."
        case (.es, true, true): "Se muestra 1 modelo eliminado."
        case (.es, false, true): "Se muestran \(count) modelos eliminados."
        case (.en, true, false): "1 deleted model hidden."
        case (.en, false, false): "\(count) deleted models hidden."
        case (.en, true, true): "1 deleted model shown."
        case (.en, false, true): "\(count) deleted models shown."
        case (.ko, _, false): "삭제된 모델 \(count)개가 숨겨져 있습니다."
        case (.ko, _, true): "삭제된 모델 \(count)개가 표시됩니다."
        case (.zhHans, _, false): "已隐藏\(count)个已删除的模型。"
        case (.zhHans, _, true): "已显示\(count)个已删除的模型。"
        }
    }

    /// Next to «Borrar resultados» while rows are hidden: it clears them too. Counts models, as the toggle caption
    /// does; one model can hold a report per level.
    public static func clearIncludesHidden(_ count: Int) -> String {
        let language = AppLanguage.current
        let button = language.quoted(clearResults)
        return switch (language, count == 1) {
        case (.es, true): "\(button) borra también los resultados del modelo oculto."
        case (.es, false): "\(button) borra también los resultados de los \(count) modelos ocultos."
        case (.en, true): "\(button) also deletes the results of the hidden model."
        case (.en, false): "\(button) also deletes the results of the \(count) hidden models."
        case (.ko, _): "\(button) 버튼을 누르면 숨겨진 모델 \(count)개의 결과도 삭제됩니다."
        case (.zhHans, _): "\(button)还会删除\(count)个已隐藏模型的结果。"
        }
    }
}
