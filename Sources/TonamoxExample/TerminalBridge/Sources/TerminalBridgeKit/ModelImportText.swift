import Foundation

/// Spanish copy of «Importar modelo local».
public enum ModelImportText {
    public static let addButton = "Importar modelo local"
    public static let addHint = "Copia un archivo .gguf desde Archivos a los modelos de este iPhone."
    public static let title = "Importar modelo"
    public static let nameSection = "Nombre"
    public static let namePlaceholder = "Obligatorio"
    public static let descriptionSection = "Descripción"
    public static let descriptionPlaceholder = "Opcional, una línea en la tarjeta"
    public static let fileSection = "Archivo del modelo"
    public static let chooseFile = "Elegir archivo .gguf…"
    public static let changeFile = "Cambiar de archivo…"
    public static let chooseFileHint = "Abre Archivos para elegir un único archivo .gguf."
    public static let checking = "Leyendo la cabecera…"
    public static let verdictSection = "En este iPhone"
    public static let importAction = "Importar"
    public static let cancel = "Cancelar"
    public static let cancelCopy = "Cancelar la copia"
    public static let copying = "Copiando el modelo…"
    public static let cancelled = "Copia cancelada. No se ha guardado nada."
    public static let footer = "Se admite un único archivo .gguf con un modelo de texto, que se copia (no se mueve) "
        + "a los modelos de Tonamox. No se admiten safetensors, carpetas ni modelos divididos en partes "
        + "(-00001-of-00003). Tampoco proyectores de visión (mmproj): la visión con GGUF aún no funciona."

    /// «Importado desde Archivos», or the user's description.
    public static func originLine(summary: String?) -> String {
        summary ?? "Importado desde Archivos"
    }

    /// «Copiando… 42 %».
    public static func progress(copied: Int64, total: Int64) -> String {
        "Copiando… \(percent(copied: copied, total: total)) %"
    }

    public static func percent(copied: Int64, total: Int64) -> Int {
        guard total > 0 else { return 0 }
        return Int(min(max(Double(copied) / Double(total), 0), 1) * 100)
    }

    /// «Qwen3-4B-Q4_K_M.gguf · GGUF · Q4_K_M · 2,5 GB».
    public static func fileLine(fileName: String, weights: LocalWeightsSummary) -> String {
        fileName + " · " + weights.detail
    }

    /// The architecture line under the memory verdict.
    public static func architectureLine(_ architecture: String, known: Bool, build: String) -> String {
        known ? "Arquitectura «\(architecture)», compatible con llama.cpp \(build)."
            : "llama.cpp \(build) no conoce la arquitectura «\(architecture)»: se puede importar, pero no cargará "
                + "hasta que Tonamox actualice llama.cpp."
    }

    public static func imported(name: String) -> String {
        "«\(name)» está en Instalados."
    }
}
