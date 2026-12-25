import Foundation

/// Copy of the model sheet's tabs, «Explorar modelos» and the details sheet, in ``AppLanguage/current``.
public enum ModelBrowserText {
    public static var tabLabel: String {
        AppLanguage.current.pick(es: "Dónde se ejecuta", en: "Where It Runs", ko: "실행 위치", zh: "运行位置")
    }
    public static var downloadedSection: String {
        AppLanguage.current.pick(es: "Descargados", en: "Downloaded", ko: "다운로드됨", zh: "已下载")
    }
    public static var systemSection: String {
        AppLanguage.current.pick(es: "Del sistema", en: "System", ko: "시스템", zh: "系统")
    }
    public static var filesSection: String { AppLanguage.current.pick(es: "Archivos", en: "Files", ko: "파일", zh: "文件") }
    public static let filesSymbol = "folder"

    /// The model sheet's row and the page it pushes; debug engines exist only in DEBUG builds.
    public static func filesPageTitle(hasDebug: Bool) -> String {
        hasDebug ? AppLanguage.current.pick(es: "Archivos y depuración", en: "Files and Debug",
                                            ko: "파일 및 디버그", zh: "文件与调试") : filesSection
    }

    public static func filesPageDetail(hasDebug: Bool) -> String {
        switch (AppLanguage.current, hasDebug) {
        case (.es, true): "Descargas, almacenamiento compartido y motores de depuración"
        case (.es, false): "Descargas y almacenamiento compartido"
        case (.en, true): "Downloads, shared storage and debug engines"
        case (.en, false): "Downloads and shared storage"
        case (.ko, true): "다운로드, 공유 저장 공간 및 디버그 실행 엔진"
        case (.ko, false): "다운로드 및 공유 저장 공간"
        case (.zhHans, true): "下载、共享储存空间和调试引擎"
        case (.zhHans, false): "下载和共享储存空间"
        }
    }

    /// The Files path is named as the Files app shows it in each language; the folder itself stays «Modelos».
    public static var filesFooter: String {
        AppLanguage.current.pick(
            es: "Los modelos GGUF se cargan desde «En mi iPhone › Tonamox Remote › Modelos» (la app Archivos) o "
                + "desde el almacenamiento compartido. Nada se descarga sin que lo pidas en la ficha de un modelo.",
            en: "GGUF models load from “On My iPhone › Tonamox Remote › Modelos” (the Files app) or from shared "
                + "storage. Nothing is downloaded unless you ask for it on a model's card.",
            ko: """
                GGUF 모델은 파일 앱의 ‘나의 iPhone › Tonamox Remote › Modelos’ 폴더 또는 공유 저장 공간에서 로드됩니다. 모델 카드에서 요청하지 않는 한 아무것도 \
                다운로드되지 않습니다.
                """,
            zh: "GGUF模型从“文件”App中的“我的iPhone › Tonamox Remote › Modelos”或共享储存空间加载。除非你在模型卡片上要求下载，否则不会下载任何内容。")
    }
    public static var explore: String {
        AppLanguage.current.pick(es: "Explorar modelos", en: "Explore Models", ko: "모델 탐색", zh: "探索模型")
    }
    public static var exploreDetail: String {
        AppLanguage.current.pick(es: "Recomendados y Hugging Face",
                                 en: "Recommended and Hugging Face",
                                 ko: "추천 모델 및 Hugging Face", zh: "推荐模型与Hugging Face")
    }
    public static var exploreHint: String {
        AppLanguage.current.pick(
            es: "Modelos recomendados para este iPhone y búsqueda en Hugging Face.",
            en: "Models recommended for this iPhone and Hugging Face search.",
            ko: "이 iPhone에 추천하는 모델을 보고 Hugging Face에서 검색합니다.",
            zh: "查看为此iPhone推荐的模型，并搜索Hugging Face。")
    }
    public static let exploreSymbol = "square.grid.2x2"

    public static var searchPrompt: String {
        AppLanguage.current.pick(es: "Nombre, formato o cuantización", en: "Name, format or quantization",
                                 ko: "이름, 포맷 또는 양자화", zh: "名称、格式或量化")
    }
    public static var recommendedSection: String {
        AppLanguage.current.pick(es: "Recomendados para este iPhone", en: "Recommended for This iPhone",
                                 ko: "이 iPhone에 추천하는 모델", zh: "为此iPhone推荐")
    }
    /// Off by default: models under 20 % memory headroom stay hidden until asked for.
    public static var includeTightToggle: String {
        AppLanguage.current.pick(es: "Mostrar también los que van justos", en: "Also Show Tight Fits",
                                 ko: "메모리가 빠듯한 모델도 표시", zh: "也显示内存勉强够用的模型")
    }
    public static let includeTightKey = "modelBrowser.includeTight"
    /// Off by default: catalogue models without safety filters stay hidden until asked for.
    public static var includeUncensoredToggle: String {
        AppLanguage.current.pick(es: "Mostrar también los modelos sin filtros", en: "Also Show Models with No Filters",
                                 ko: "필터 없는 모델도 표시", zh: "也显示无过滤的模型")
    }
    public static let includeUncensoredKey = "modelBrowser.includeUncensored"
    public static var uncensoredFooter: String {
        let mark = ModifiedModelHeuristic.shortLabel
        return AppLanguage.current.pick(
            es: "«" + mark + "»: modelos modificados para quitarles los filtros de seguridad; pueden responder a "
                + "peticiones que otros rechazan.",
            en: "“" + mark + "”: models modified to remove their safety filters; they may answer requests that "
                + "others refuse.",
            ko: "‘\(mark)’: 안전 필터를 제거하도록 수정된 모델입니다. 다른 모델이 거부하는 요청에 답할 수 있습니다.",
            zh: "“\(mark)”：经修改移除了安全过滤器的模型；它们可能会回答其他模型拒绝的请求。")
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
                + "for it on the model's card.",
            ko: """
                Tonamox 카탈로그에서 이 iPhone의 메모리에 맞는 모델만 표시합니다. 메모리가 빠듯한 모델은 ‘\(includeTightToggle)’ 설정을 켜면 표시됩니다. 매개변수가 \
                10억 개 미만인 모델은 Hugging Face에서 검색할 때만 표시되고, 직접 다운로드해야 하는 모델은 표시되지 않습니다. 모델 카드에서 요청하기 전에는 아무것도 다운로드되지 \
                않습니다.
                """,
            zh: """
                来自Tonamox目录，仅显示此iPhone内存能容纳的模型；打开“\(includeTightToggle)”后，会显示内存勉强够用的模型。参数少于10亿的模型只在搜索Hugging Face时显示，\
                需要手动下载的模型不会显示。除非你在模型卡片上要求下载，否则不会下载任何内容。
                """)
    }
    public static let huggingFaceSection = "Hugging Face"
    public static var huggingFaceFooter: String {
        AppLanguage.current.pick(
            es: "Modelos de chat de Hugging Face que pueden funcionar en este iPhone; cada resultado da su veredicto.",
            en: "Hugging Face chat models that can run on this iPhone; each result gives its verdict.",
            ko: "이 iPhone에서 실행할 수 있는 Hugging Face의 대화 모델입니다. 각 결과에 판정이 표시됩니다.",
            zh: "可在此iPhone上运行的Hugging Face对话模型；每个结果都会给出结论。")
    }
    public static var done: String { AppLanguage.current.pick(es: "Listo", en: "Done", ko: "완료", zh: "完成") }
    public static var noResultsTitle: String {
        AppLanguage.current.pick(es: "Sin resultados", en: "No Results", ko: "결과 없음", zh: "无结果")
    }
    public static func noResultsDetail(query: String) -> String {
        AppLanguage.current.pick(es: "Ningún modelo coincide con «\(query)».", en: "No model matches “\(query)”.",
                                 ko: "‘\(query)’ 검색어와 일치하는 모델이 없습니다.", zh: "没有与“\(query)”匹配的模型。")
    }
    public static func noRecommendations(includesTight: Bool) -> String {
        switch (AppLanguage.current, includesTight) {
        case (.es, true): "No hay más modelos del catálogo que quepan en este iPhone."
        case (.es, false): "No hay más modelos del catálogo que quepan con holgura en este iPhone. Activa «"
            + includeTightToggle + "» para ver los que van justos."
        case (.en, true): "There are no more catalogue models that fit on this iPhone."
        case (.en, false): "There are no more catalogue models that fit comfortably on this iPhone. Turn on “"
            + includeTightToggle + "” to see the tight fits."
        case (.ko, true): "이 iPhone에 맞는 카탈로그 모델이 더 이상 없습니다."
        case (.ko, false):
            """
            이 iPhone에 여유 있게 맞는 카탈로그 모델이 더 이상 없습니다. 메모리가 빠듯한 모델을 보려면 \
            ‘\(includeTightToggle)’ 설정을 켜십시오.
            """
        case (.zhHans, true): "目录中没有更多适合此iPhone的模型。"
        case (.zhHans, false): "目录中没有更多能在此iPhone上轻松运行的模型。打开“\(includeTightToggle)”可查看内存勉强够用的模型。"
        }
    }

    public static var use: String { AppLanguage.current.pick(es: "Usar", en: "Use", ko: "사용", zh: "使用") }
    public static var seeAndDownload: String {
        AppLanguage.current.pick(es: "Ver y descargar", en: "View and Download", ko: "보기 및 다운로드", zh: "查看并下载")
    }
    public static var seeDownload: String {
        AppLanguage.current.pick(es: "Ver descarga", en: "View Download", ko: "다운로드 보기", zh: "查看下载")
    }
    public static var catalogueVersionHint: String {
        AppLanguage.current.pick(es: "Abre la ficha del modelo, donde se elige la versión que se descarga.",
                                 en: "Opens the model's card, where you choose the version to download.",
                                 ko: "다운로드할 버전을 선택할 수 있는 모델 카드를 엽니다.", zh: "打开模型卡片，你可以在其中选择要下载的版本。")
    }
    public static var versionMenuHint: String {
        AppLanguage.current.pick(es: "Cambia la versión que muestra la tarjeta y que abre su botón.",
                                 en: "Changes the version that the card shows and its button opens.",
                                 ko: "카드에 표시되고 카드의 버튼으로 열리는 버전을 변경합니다.",
                                 zh: "更改卡片显示并由其按钮打开的版本。")
    }
    public static var detailsHint: String {
        AppLanguage.current.pick(es: "Abre los detalles del modelo.", en: "Opens the model's details.",
                                 ko: "모델의 세부사항을 엽니다.", zh: "打开模型的详细信息。")
    }
    public static var unnamedVersion: String {
        AppLanguage.current.pick(es: "Sin versión indicada", en: "No version stated", ko: "버전 표시 없음", zh: "未注明版本")
    }

    /// «Buscar en Hugging Face», or «Buscar «gemma» en Hugging Face» while the search field has text.
    public static func searchHuggingFace(query: String) -> String {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ModelPickerText.searchHuggingFace }
        return AppLanguage.current.pick(es: "Buscar «\(trimmed)» en Hugging Face",
                                        en: "Search Hugging Face for “\(trimmed)”",
                                        ko: "Hugging Face에서 ‘\(trimmed)’ 검색", zh: "在Hugging Face中搜索“\(trimmed)”")
    }

    // MARK: Details sheet

    public static var detailsTitle: String {
        AppLanguage.current.pick(es: "Detalles del modelo", en: "Model Details", ko: "모델 세부사항", zh: "模型详细信息")
    }
    public static var formatRow: String {
        AppLanguage.current.pick(es: "Formato y motor", en: "Format and Engine", ko: "포맷 및 실행 엔진", zh: "格式与运行引擎")
    }
    public static var versionRow: String {
        AppLanguage.current.pick(es: "Versión y precisión", en: "Version and Precision", ko: "버전 및 정밀도", zh: "版本与精度")
    }
    public static var sizeRow: String {
        AppLanguage.current.pick(es: "Tamaño del archivo", en: "File Size", ko: "파일 크기", zh: "文件大小")
    }
    public static var unknownSize: String {
        AppLanguage.current.pick(es: "Desconocido", en: "Unknown", ko: "알 수 없음", zh: "未知")
    }
    public static var quantizationNote: String {
        AppLanguage.current.pick(
            es: "La versión (cuantización) dice cuántos bits guarda cada peso: con menos bits el archivo ocupa "
                + "menos y cabe en menos memoria, a cambio de algo de precisión.",
            en: "The version (quantization) says how many bits each weight keeps: with fewer bits the file is "
                + "smaller and fits in less memory, at the cost of some precision.",
            ko: "버전(양자화)은 가중치 하나를 몇 비트로 저장하는지 나타냅니다. 비트 수가 적을수록 파일이 작아지고 메모리도 적게 필요하지만, 그 대신 정밀도가 다소 떨어집니다.",
            zh: "版本（量化）表示每个权重用多少位来存储：位数越少，文件越小，所需内存也越少，但会损失一些精度。")
    }
    public static var repoRow: String {
        AppLanguage.current.pick(es: "Repositorio", en: "Repository", ko: "저장소", zh: "仓库")
    }
    public static var openOnHuggingFace: String {
        AppLanguage.current.pick(es: "Abrir en Hugging Face", en: "Open on Hugging Face",
                                 ko: "Hugging Face에서 열기", zh: "在Hugging Face中打开")
    }
    public static var fileRow: String {
        AppLanguage.current.pick(es: "Identificador del archivo", en: "File ID", ko: "파일 식별자", zh: "文件标识符")
    }
    public static var fitRow: String {
        AppLanguage.current.pick(es: "En este iPhone", en: "On This iPhone", ko: "이 iPhone에서", zh: "在此iPhone上")
    }
    public static var licenseRow: String {
        AppLanguage.current.pick(es: "Licencia", en: "Licence", ko: "라이선스", zh: "许可证")
    }
    public static var unknownLicense: String {
        AppLanguage.current.pick(es: "No indicada", en: "Not stated", ko: "표시 없음", zh: "未注明")
    }
    public static var capabilitiesSection: String {
        AppLanguage.current.pick(es: "Capacidades", en: "Capabilities", ko: "기능", zh: "功能")
    }
    public static var noCapabilities: String {
        AppLanguage.current.pick(es: "Ninguna registrada para este modelo.", en: "None recorded for this model.",
                                 ko: "이 모델에 대해 기록된 기능이 없습니다.", zh: "没有此模型的功能记录。")
    }
    public static var capabilitiesFooter: String {
        let reasoning = ModelCardTag.reasoning.title
        return AppLanguage.current.pick(
            es: "Solo se muestra lo que consta en el catálogo o en este iPhone. «\(reasoning)» aparece después de "
                + "usar el modelo una vez.",
            en: "Only what the catalogue or this iPhone records is shown. “\(reasoning)” appears after using the model "
                + "once.",
            ko: "카탈로그나 이 iPhone에 기록된 내용만 표시됩니다. ‘\(reasoning)’ 항목은 모델을 한 번 사용한 후에 표시됩니다.",
            zh: "仅显示目录或此iPhone中有记录的内容。使用过一次该模型后，才会显示“\(reasoning)”。")
    }
}
