import Foundation

/// Copy of «Importar modelo local», in ``AppLanguage/current``.
public enum ModelImportText {
    public static var addButton: String {
        AppLanguage.current.pick(es: "Importar modelo local", en: "Import Local Model", ko: "로컬 모델 가져오기", zh: "导入本地模型")
    }
    public static var addHint: String {
        AppLanguage.current.pick(es: "Copia un archivo .gguf desde Archivos a los modelos de este iPhone.",
                                 en: "Copies a .gguf file from Files to this iPhone's models.",
                                 ko: "파일 앱의 .gguf 파일을 이 iPhone의 모델로 복사합니다.", zh: "将“文件”App中的.gguf文件拷贝到此iPhone的模型中。")
    }
    public static var title: String {
        AppLanguage.current.pick(es: "Importar modelo", en: "Import Model", ko: "모델 가져오기", zh: "导入模型")
    }
    public static var nameSection: String { AppLanguage.current.pick(es: "Nombre", en: "Name", ko: "이름", zh: "名称") }
    public static var namePlaceholder: String {
        AppLanguage.current.pick(es: "Obligatorio", en: "Required", ko: "필수", zh: "必填")
    }
    public static var descriptionSection: String {
        AppLanguage.current.pick(es: "Descripción", en: "Description", ko: "설명", zh: "描述")
    }
    public static var descriptionPlaceholder: String {
        AppLanguage.current.pick(es: "Opcional, una línea en la tarjeta", en: "Optional, one line on the card",
                                 ko: "선택 사항, 카드에 한 줄로 표시", zh: "选填，在卡片上显示为一行")
    }
    public static var fileSection: String {
        AppLanguage.current.pick(es: "Archivo del modelo", en: "Model File", ko: "모델 파일", zh: "模型文件")
    }
    public static var chooseFile: String {
        AppLanguage.current.pick(es: "Elegir archivo .gguf…", en: "Choose .gguf File…",
                                 ko: ".gguf 파일 선택…", zh: "选择.gguf文件…")
    }
    public static var changeFile: String {
        AppLanguage.current.pick(es: "Cambiar de archivo…", en: "Change File…", ko: "파일 변경…", zh: "更换文件…")
    }
    public static var chooseFileHint: String {
        AppLanguage.current.pick(es: "Abre Archivos para elegir un archivo .gguf, o todas sus partes si está dividido.",
                                 en: "Opens Files to choose one .gguf file, or all its parts if it is split.",
                                 ko: "파일 앱을 열어 .gguf 파일 하나를 선택하거나, 파일이 분할되어 있으면 모든 부분을 선택합니다.",
                                 zh: "打开“文件”App，选择一个.gguf文件；如果文件已拆分，则选择其所有部分。")
    }
    public static var checking: String {
        AppLanguage.current.pick(es: "Leyendo la cabecera…", en: "Reading the header…", ko: "헤더 읽는 중…", zh: "正在读取文件头…")
    }
    public static var verdictSection: String {
        AppLanguage.current.pick(es: "En este iPhone", en: "On This iPhone", ko: "이 iPhone에서", zh: "在此iPhone上")
    }
    public static var importAction: String {
        AppLanguage.current.pick(es: "Importar", en: "Import", ko: "가져오기", zh: "导入")
    }
    public static var cancel: String { AppLanguage.current.pick(es: "Cancelar", en: "Cancel", ko: "취소", zh: "取消") }
    public static var cancelCopy: String {
        AppLanguage.current.pick(es: "Cancelar la copia", en: "Cancel the Copy", ko: "복사 취소", zh: "取消拷贝")
    }
    public static var copying: String {
        AppLanguage.current.pick(es: "Copiando el modelo…", en: "Copying the model…", ko: "모델 복사 중…", zh: "正在拷贝模型…")
    }
    public static var cancelled: String {
        AppLanguage.current.pick(es: "Copia cancelada. No se ha guardado nada.",
                                 en: "Copy cancelled. Nothing was saved.",
                                 ko: "복사를 취소했습니다. 아무것도 저장되지 않았습니다.", zh: "已取消拷贝。未保存任何内容。")
    }
    public static var footer: String {
        AppLanguage.current.pick(
            es: "Se admite un modelo de texto en un archivo .gguf, o en todas sus partes (-00001-of-00002) elegidas a la "
                + "vez. Se copia (no se mueve) a los modelos de Tonamox. No se admiten safetensors ni carpetas. "
                + "Tampoco proyectores de visión (mmproj): la visión con GGUF aún no funciona.",
            en: "A text model in one .gguf file is supported, or in all its parts (-00001-of-00002) chosen together. "
                + "It is copied (not moved) to Tonamox's models. Safetensors and folders are not supported. Nor are "
                + "vision projectors (mmproj): vision with GGUF does not work yet.",
            ko: """
                텍스트 모델을 .gguf 파일 하나로 가져오거나, 분할된 모델이면 모든 부분(-00001-of-00002)을 함께 선택하여 가져올 수 있습니다. 파일은 Tonamox의 모델로 \
                이동되지 않고 복사됩니다. safetensors와 폴더는 지원하지 않습니다. 비전 프로젝터(mmproj)도 지원하지 않습니다. GGUF를 사용한 이미지 인식은 아직 작동하지 않습니다.
                """,
            zh: """
                支持文本模型：可以是单个.gguf文件，也可以是同时选择的所有部分（-00001-of-00002）。文件会被拷贝（而不是移动）到Tonamox的模型中。不支持safetensors和文件夹。\
                也不支持视觉投影器（mmproj）：GGUF的视觉功能尚不可用。
                """)
    }

    /// «Importado desde Archivos», or the user's description.
    public static func originLine(summary: String?) -> String {
        summary ?? AppLanguage.current.pick(es: "Importado desde Archivos", en: "Imported from Files",
                                            ko: "파일 앱에서 가져옴", zh: "从“文件”App导入")
    }

    /// «Copiando… 42 %».
    public static func progress(copied: Int64, total: Int64) -> String {
        let percent = percent(copied: copied, total: total)
        return AppLanguage.current.pick(es: "Copiando… \(percent) %", en: "Copying… \(percent)%",
                                        ko: "복사 중… \(percent)%", zh: "正在拷贝… \(percent)%")
    }

    public static func percent(copied: Int64, total: Int64) -> Int {
        guard total > 0 else { return 0 }
        return Int(min(max(Double(copied) / Double(total), 0), 1) * 100)
    }

    /// «2 partes», under the name of part 1.
    public static func parts(_ count: Int) -> String {
        AppLanguage.current.pick(es: "\(count) partes", en: "\(count) parts", ko: "분할 파일 \(count)개", zh: "\(count)个部分")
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
        case (.ko, true): "아키텍처 ‘\(architecture)’: llama.cpp \(build)에서 지원됩니다."
        case (.ko, false):
            """
            llama.cpp \(build)에서 ‘\(architecture)’ 아키텍처를 인식하지 못합니다. 가져올 수는 있지만 Tonamox에서 llama.cpp를 \
            업데이트할 때까지 로드되지 않습니다.
            """
        case (.zhHans, true): "架构“\(architecture)”与llama.cpp \(build)兼容。"
        case (.zhHans, false):
            "llama.cpp \(build)不识别“\(architecture)”架构：可以导入，但在Tonamox更新llama.cpp之前无法加载。"
        }
    }

    public static func imported(name: String) -> String {
        let section = ModelBrowserText.downloadedSection
        return AppLanguage.current.pick(es: "«\(name)» está en \(section).", en: "“\(name)” is in \(section).",
                                        ko: "‘\(name)’ 모델이 ‘\(section)’ 섹션에 있습니다.", zh: "“\(name)”已在“\(section)”中。")
    }
}
