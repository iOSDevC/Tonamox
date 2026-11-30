import Foundation

/// Spanish copy of the model sheet's tabs, «Explorar modelos» and the details sheet.
public enum ModelBrowserText {
    public static let tabLabel = "Dónde se ejecuta"
    public static let downloadedSection = "Descargados"
    public static let systemSection = "Del sistema"
    public static let filesSection = "Archivos"
    public static let filesSymbol = "folder"

    /// The model sheet's row and the page it pushes; debug engines exist only in DEBUG builds.
    public static func filesPageTitle(hasDebug: Bool) -> String {
        hasDebug ? "Archivos y depuración" : filesSection
    }

    public static func filesPageDetail(hasDebug: Bool) -> String {
        hasDebug ? "Descargas, almacenamiento compartido y motores de depuración"
            : "Descargas y almacenamiento compartido"
    }

    public static let filesFooter = "Los modelos GGUF se cargan desde «En mi iPhone › Tonamox Remote › Modelos» (la app Archivos) o desde el "
        + "almacenamiento compartido. Nada se descarga sin que lo pidas en la ficha de un modelo."
    public static let explore = "Explorar modelos"
    public static let exploreDetail = "Instalados, recomendados y Hugging Face"
    public static let exploreHint = "Modelos instalados, recomendados para este iPhone y búsqueda en Hugging Face."
    public static let exploreSymbol = "square.grid.2x2"

    public static let searchPrompt = "Nombre, formato o cuantización"
    public static let installedSection = "Instalados"
    public static let recommendedSection = "Recomendados para este iPhone"
    public static let recommendedFooter = "Del catálogo de Tonamox, filtrados por la memoria de este iPhone. Los de "
        + "menos de 1.000 millones de parámetros solo aparecen al buscar en Hugging Face. Nada se descarga hasta que "
        + "lo pides en la ficha del modelo."
    public static let huggingFaceSection = "Hugging Face"
    public static let huggingFaceFooter = "Modelos de chat de Hugging Face que pueden funcionar en este iPhone; "
        + "cada resultado da su veredicto."
    public static let installedFooter = "El servidor web sirve el mismo modelo: cambiarlo aquí también cambia el que sirve."
    public static let done = "Listo"
    public static let noResultsTitle = "Sin resultados"
    public static func noResultsDetail(query: String) -> String { "Ningún modelo coincide con «\(query)»." }
    public static let noRecommendations = "No hay más modelos del catálogo que quepan en este iPhone."

    public static let use = "Usar"
    public static let inUse = "En uso"
    public static let seeAndDownload = "Ver y descargar"
    public static let seeDownload = "Ver descarga"
    public static let otherVersion = "Otra versión en Hugging Face…"
    public static let versionHint = "Cambia la versión (cuantización) que se usará."
    public static let catalogueVersionHint = "Abre la ficha del modelo, donde se elige la versión que se descarga."
    public static let detailsHint = "Abre los detalles del modelo."
    public static let unnamedVersion = "Sin versión indicada"

    /// «Buscar en Hugging Face», or «Buscar «gemma» en Hugging Face» while the search field has text.
    public static func searchHuggingFace(query: String) -> String {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? ModelPickerText.searchHuggingFace : "Buscar «\(trimmed)» en Hugging Face"
    }

    // MARK: Details sheet

    public static let detailsTitle = "Detalles del modelo"
    public static let formatRow = "Formato y motor"
    public static let versionRow = "Versión y precisión"
    public static let sizeRow = "Tamaño del archivo"
    public static let unknownSize = "Desconocido"
    public static let quantizationNote = "La versión (cuantización) dice cuántos bits guarda cada peso: con menos "
        + "bits el archivo ocupa menos y cabe en menos memoria, a cambio de algo de precisión."
    public static let repoRow = "Repositorio"
    public static let openOnHuggingFace = "Abrir en Hugging Face"
    public static let fileRow = "Identificador del archivo"
    public static let fitRow = "En este iPhone"
    public static let licenseRow = "Licencia"
    public static let unknownLicense = "No indicada"
    public static let capabilitiesSection = "Capacidades"
    public static let noCapabilities = "Ninguna registrada para este modelo."
    public static let capabilitiesFooter = "Solo se muestra lo que consta en el catálogo o en este iPhone. "
        + "«Razonamiento» aparece después de usar el modelo una vez."
}
