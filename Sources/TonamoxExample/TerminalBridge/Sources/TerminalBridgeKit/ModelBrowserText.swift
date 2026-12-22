import Foundation

/// Copy of the model sheet's tabs, «Explorar modelos» and the details sheet, in ``AppLanguage/current``.
public enum ModelBrowserText {
    public static var tabLabel: String { AppLanguage.current.pick(es: "Dónde se ejecuta", en: "Where It Runs") }
    public static var downloadedSection: String { AppLanguage.current.pick(es: "Descargados", en: "Downloaded") }
    public static var systemSection: String { AppLanguage.current.pick(es: "Del sistema", en: "System") }
    public static var filesSection: String { AppLanguage.current.pick(es: "Archivos", en: "Files") }
    public static let filesSymbol = "folder"

    /// The model sheet's row and the page it pushes; debug engines exist only in DEBUG builds.
    public static func filesPageTitle(hasDebug: Bool) -> String {
        hasDebug ? AppLanguage.current.pick(es: "Archivos y depuración", en: "Files and Debug") : filesSection
    }

    public static func filesPageDetail(hasDebug: Bool) -> String {
        switch (AppLanguage.current, hasDebug) {
        case (.es, true): "Descargas, almacenamiento compartido y motores de depuración"
        case (.es, false): "Descargas y almacenamiento compartido"
        case (.en, true): "Downloads, shared storage and debug engines"
        case (.en, false): "Downloads and shared storage"
        }
    }

    /// The Files path is named as the Files app shows it in each language; the folder itself stays «Modelos».
    public static var filesFooter: String {
        AppLanguage.current.pick(
            es: "Los modelos GGUF se cargan desde «En mi iPhone › Tonamox Remote › Modelos» (la app Archivos) o "
                + "desde el almacenamiento compartido. Nada se descarga sin que lo pidas en la ficha de un modelo.",
            en: "GGUF models load from “On My iPhone › Tonamox Remote › Modelos” (the Files app) or from shared "
                + "storage. Nothing is downloaded unless you ask for it on a model's card.")
    }
    public static var explore: String { AppLanguage.current.pick(es: "Explorar modelos", en: "Explore Models") }
    public static var exploreDetail: String {
        AppLanguage.current.pick(es: "Instalados, recomendados y Hugging Face",
                                 en: "Installed, recommended and Hugging Face")
    }
    public static var exploreHint: String {
        AppLanguage.current.pick(
            es: "Modelos instalados, recomendados para este iPhone y búsqueda en Hugging Face.",
            en: "Installed models, models recommended for this iPhone and Hugging Face search.")
    }
    public static let exploreSymbol = "square.grid.2x2"

    public static var searchPrompt: String {
        AppLanguage.current.pick(es: "Nombre, formato o cuantización", en: "Name, format or quantization")
    }
    public static var recommendedSection: String {
        AppLanguage.current.pick(es: "Recomendados para este iPhone", en: "Recommended for This iPhone")
    }
    /// Off by default (owner decision 2026-12-01): models under 20 % memory headroom stay hidden until asked for.
    public static var includeTightToggle: String {
        AppLanguage.current.pick(es: "Mostrar también los que van justos", en: "Also Show Tight Fits")
    }
    public static let includeTightKey = "modelBrowser.includeTight"
    /// Off by default (owner decision 2026-12-21): catalogue models without safety filters stay hidden until asked for.
    public static var includeUncensoredToggle: String {
        AppLanguage.current.pick(es: "Mostrar también los modelos sin filtros", en: "Also Show Models with No Filters")
    }
    public static let includeUncensoredKey = "modelBrowser.includeUncensored"
    public static var uncensoredFooter: String {
        let mark = ModifiedModelHeuristic.shortLabel
        return AppLanguage.current.pick(
            es: "«" + mark + "»: modelos modificados para quitarles los filtros de seguridad; pueden responder a "
                + "peticiones que otros rechazan.",
            en: "“" + mark + "”: models modified to remove their safety filters; they may answer requests that "
                + "others refuse.")
    }
    public static var recommendedFooter: String {
        AppLanguage.current.pick(
            es: "Del catálogo de Tonamox, solo los que caben en la memoria de este iPhone; los que van justos "
                + "aparecen con «" + includeTightToggle + "». Los de menos de 1.000 millones de parámetros solo "
                + "aparecen al buscar en Hugging Face, y los que piden una descarga manual no aparecen. Nada se "
                + "descarga hasta que lo pides en la ficha del modelo.",
            en: "From the Tonamox catalogue, only those that fit in this iPhone's memory; tight fits appear with “"
                + includeTightToggle + "”. Models under 1 billion parameters appear only when searching Hugging "
                + "Face, and those that need a manual download do not appear. Nothing is downloaded until you ask "
                + "for it on the model's card.")
    }
    public static let huggingFaceSection = "Hugging Face"
    public static var huggingFaceFooter: String {
        AppLanguage.current.pick(
            es: "Modelos de chat de Hugging Face que pueden funcionar en este iPhone; cada resultado da su veredicto.",
            en: "Hugging Face chat models that can run on this iPhone; each result gives its verdict.")
    }
    public static var done: String { AppLanguage.current.pick(es: "Listo", en: "Done") }
    public static var noResultsTitle: String { AppLanguage.current.pick(es: "Sin resultados", en: "No Results") }
    public static func noResultsDetail(query: String) -> String {
        AppLanguage.current.pick(es: "Ningún modelo coincide con «\(query)».", en: "No model matches “\(query)”.")
    }
    public static func noRecommendations(includesTight: Bool) -> String {
        switch (AppLanguage.current, includesTight) {
        case (.es, true): "No hay más modelos del catálogo que quepan en este iPhone."
        case (.es, false): "No hay más modelos del catálogo que quepan con holgura en este iPhone. Activa «"
            + includeTightToggle + "» para ver los que van justos."
        case (.en, true): "There are no more catalogue models that fit on this iPhone."
        case (.en, false): "There are no more catalogue models that fit comfortably on this iPhone. Turn on “"
            + includeTightToggle + "” to see the tight fits."
        }
    }

    public static var use: String { AppLanguage.current.pick(es: "Usar", en: "Use") }
    public static var seeAndDownload: String { AppLanguage.current.pick(es: "Ver y descargar", en: "View and Download") }
    public static var seeDownload: String { AppLanguage.current.pick(es: "Ver descarga", en: "View Download") }
    public static var catalogueVersionHint: String {
        AppLanguage.current.pick(es: "Abre la ficha del modelo, donde se elige la versión que se descarga.",
                                 en: "Opens the model's card, where you choose the version to download.")
    }
    public static var detailsHint: String {
        AppLanguage.current.pick(es: "Abre los detalles del modelo.", en: "Opens the model's details.")
    }
    public static var unnamedVersion: String {
        AppLanguage.current.pick(es: "Sin versión indicada", en: "No version stated")
    }

    /// «Buscar en Hugging Face», or «Buscar «gemma» en Hugging Face» while the search field has text.
    public static func searchHuggingFace(query: String) -> String {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ModelPickerText.searchHuggingFace }
        return AppLanguage.current.pick(es: "Buscar «\(trimmed)» en Hugging Face",
                                        en: "Search Hugging Face for “\(trimmed)”")
    }

    // MARK: Details sheet

    public static var detailsTitle: String { AppLanguage.current.pick(es: "Detalles del modelo", en: "Model Details") }
    public static var formatRow: String { AppLanguage.current.pick(es: "Formato y motor", en: "Format and Engine") }
    public static var versionRow: String {
        AppLanguage.current.pick(es: "Versión y precisión", en: "Version and Precision")
    }
    public static var sizeRow: String { AppLanguage.current.pick(es: "Tamaño del archivo", en: "File Size") }
    public static var unknownSize: String { AppLanguage.current.pick(es: "Desconocido", en: "Unknown") }
    public static var quantizationNote: String {
        AppLanguage.current.pick(
            es: "La versión (cuantización) dice cuántos bits guarda cada peso: con menos bits el archivo ocupa "
                + "menos y cabe en menos memoria, a cambio de algo de precisión.",
            en: "The version (quantization) says how many bits each weight keeps: with fewer bits the file is "
                + "smaller and fits in less memory, at the cost of some precision.")
    }
    public static var repoRow: String { AppLanguage.current.pick(es: "Repositorio", en: "Repository") }
    public static var openOnHuggingFace: String {
        AppLanguage.current.pick(es: "Abrir en Hugging Face", en: "Open on Hugging Face")
    }
    public static var fileRow: String { AppLanguage.current.pick(es: "Identificador del archivo", en: "File ID") }
    public static var fitRow: String { AppLanguage.current.pick(es: "En este iPhone", en: "On This iPhone") }
    public static var licenseRow: String { AppLanguage.current.pick(es: "Licencia", en: "Licence") }
    public static var unknownLicense: String { AppLanguage.current.pick(es: "No indicada", en: "Not stated") }
    public static var capabilitiesSection: String { AppLanguage.current.pick(es: "Capacidades", en: "Capabilities") }
    public static var noCapabilities: String {
        AppLanguage.current.pick(es: "Ninguna registrada para este modelo.", en: "None recorded for this model.")
    }
    public static var capabilitiesFooter: String {
        AppLanguage.current.pick(
            es: "Solo se muestra lo que consta en el catálogo o en este iPhone. «Razonamiento» aparece después de "
                + "usar el modelo una vez.",
            en: "Only what the catalogue or this iPhone records is shown. “Reasoning” appears after using the model "
                + "once.")
    }
}
