import Foundation

/// Copy of «Importar modelo local», in ``AppLanguage/current``.
public enum ModelImportText {
    public static var addButton: String { AppLanguage.current.pick(es: "Importar modelo local", en: "Import Local Model") }
    public static var addHint: String {
        AppLanguage.current.pick(es: "Copia un archivo .gguf desde Archivos a los modelos de este iPhone.",
                                 en: "Copies a .gguf file from Files to this iPhone's models.")
    }
    public static var title: String { AppLanguage.current.pick(es: "Importar modelo", en: "Import Model") }
    public static var nameSection: String { AppLanguage.current.pick(es: "Nombre", en: "Name") }
    public static var namePlaceholder: String { AppLanguage.current.pick(es: "Obligatorio", en: "Required") }
    public static var descriptionSection: String { AppLanguage.current.pick(es: "Descripción", en: "Description") }
    public static var descriptionPlaceholder: String {
        AppLanguage.current.pick(es: "Opcional, una línea en la tarjeta", en: "Optional, one line on the card")
    }
    public static var fileSection: String { AppLanguage.current.pick(es: "Archivo del modelo", en: "Model File") }
    public static var chooseFile: String { AppLanguage.current.pick(es: "Elegir archivo .gguf…", en: "Choose .gguf File…") }
    public static var changeFile: String { AppLanguage.current.pick(es: "Cambiar de archivo…", en: "Change File…") }
    public static var chooseFileHint: String {
        AppLanguage.current.pick(es: "Abre Archivos para elegir un archivo .gguf, o todas sus partes si está dividido.",
                                 en: "Opens Files to choose one .gguf file, or all its parts if it is split.")
    }
    public static var checking: String { AppLanguage.current.pick(es: "Leyendo la cabecera…", en: "Reading the header…") }
    public static var verdictSection: String { AppLanguage.current.pick(es: "En este iPhone", en: "On This iPhone") }
    public static var importAction: String { AppLanguage.current.pick(es: "Importar", en: "Import") }
    public static var cancel: String { AppLanguage.current.pick(es: "Cancelar", en: "Cancel") }
    public static var cancelCopy: String { AppLanguage.current.pick(es: "Cancelar la copia", en: "Cancel the Copy") }
    public static var copying: String { AppLanguage.current.pick(es: "Copiando el modelo…", en: "Copying the model…") }
    public static var cancelled: String {
        AppLanguage.current.pick(es: "Copia cancelada. No se ha guardado nada.", en: "Copy cancelled. Nothing was saved.")
    }
    public static var footer: String {
        AppLanguage.current.pick(
            es: "Se admite un modelo de texto en un archivo .gguf, o en todas sus partes (-00001-of-00002) elegidas a la "
                + "vez. Se copia (no se mueve) a los modelos de Tonamox. No se admiten safetensors ni carpetas. "
                + "Tampoco proyectores de visión (mmproj): la visión con GGUF aún no funciona.",
            en: "A text model in one .gguf file is supported, or in all its parts (-00001-of-00002) chosen together. "
                + "It is copied (not moved) to Tonamox's models. Safetensors and folders are not supported. Nor are "
                + "vision projectors (mmproj): vision with GGUF does not work yet.")
    }

    /// «Importado desde Archivos», or the user's description.
    public static func originLine(summary: String?) -> String {
        summary ?? AppLanguage.current.pick(es: "Importado desde Archivos", en: "Imported from Files")
    }

    /// «Copiando… 42 %».
    public static func progress(copied: Int64, total: Int64) -> String {
        let percent = percent(copied: copied, total: total)
        return AppLanguage.current.pick(es: "Copiando… \(percent) %", en: "Copying… \(percent)%")
    }

    public static func percent(copied: Int64, total: Int64) -> Int {
        guard total > 0 else { return 0 }
        return Int(min(max(Double(copied) / Double(total), 0), 1) * 100)
    }

    /// «2 partes», under the name of part 1.
    public static func parts(_ count: Int) -> String {
        AppLanguage.current.pick(es: "\(count) partes", en: "\(count) parts")
    }

    /// «Qwen3-4B-Q4_K_M.gguf · GGUF · Q4_K_M · 2,5 GB».
    public static func fileLine(fileName: String, weights: LocalWeightsSummary) -> String {
        fileName + " · " + weights.detail
    }

    /// The architecture line under the memory verdict.
    public static func architectureLine(_ architecture: String, known: Bool, build: String) -> String {
        switch (AppLanguage.current, known) {
        case (.es, true): "Arquitectura «\(architecture)», compatible con llama.cpp \(build)."
        case (.es, false): "llama.cpp \(build) no conoce la arquitectura «\(architecture)»: se puede importar, pero "
            + "no cargará hasta que Tonamox actualice llama.cpp."
        case (.en, true): "Architecture “\(architecture)”, compatible with llama.cpp \(build)."
        case (.en, false): "llama.cpp \(build) does not know the “\(architecture)” architecture: it can be imported, "
            + "but it will not load until Tonamox updates llama.cpp."
        }
    }

    public static func imported(name: String) -> String {
        AppLanguage.current.pick(es: "«\(name)» está en Descargados.", en: "“\(name)” is in Downloaded.")
    }
}
