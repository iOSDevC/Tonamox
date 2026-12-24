import Foundation

// Pure parts of «Importar modelo local»: the form, name and file collisions, free space, the copy into the models
// folder and the record of the user's name and description. The GGUF header check lives in TonamoxCore
// (`GGUFImportCheck`); the app maps its rejections onto ``ModelImportProblem``.

/// Why an import cannot go ahead, with the sheet's message.
public enum ModelImportProblem: Error, Equatable, Sendable {
    case missingName
    case nameTooLong
    case descriptionTooLong
    case missingFile
    case nameTaken(String)
    case fileTaken(String)
    case notEnoughSpace(neededBytes: Int64, availableBytes: Int64)
    case notGGUFExtension
    case splitPart(index: Int, total: Int)
    case notGGUF
    case unsupportedVersion(UInt32)
    case unreadable
    case visionProjector
    case importanceMatrix
    case adapter
    case draftHead
    case missingArchitecture
    case notAChatModel(architecture: String)
    case copyFailed(String)
    case nameNotSaved(fileName: String)
    case draftNamed(String)
    /// ``draftNamed(_:)`` for a split, where renaming one part would break the set.
    case draftNamedSplit(String)
    /// ``fileTaken(_:)`` for a split; `isIncomplete` when what is installed under the name lacks parts.
    case splitFileTaken(String, isIncomplete: Bool)
    case missingPart(String, total: Int)
    case mismatchedPart(String)
    case renamedPart
    case unrelatedFiles

    public var message: String {
        switch self {
        case .missingName:
            AppLanguage.current.pick(es: "Escribe un nombre para el modelo.",
                                     en: "Enter a name for the model.",
                                     ko: "모델의 이름을 입력하십시오.", zh: "请输入模型的名称。")
        case .nameTooLong:
            AppLanguage.current.pick(es: "El nombre admite hasta \(ModelImportRules.maxNameLength) caracteres.",
                                     en: "The name can have up to \(ModelImportRules.maxNameLength) characters.",
                                     ko: "이름은 최대 \(ModelImportRules.maxNameLength)자까지 입력할 수 있습니다.",
                                     zh: "名称最多可包含\(ModelImportRules.maxNameLength)个字符。")
        case .descriptionTooLong:
            AppLanguage.current.pick(
                es: "La descripción admite hasta \(ModelImportRules.maxDescriptionLength) caracteres.",
                en: "The description can have up to \(ModelImportRules.maxDescriptionLength) characters.",
                ko: "설명은 최대 \(ModelImportRules.maxDescriptionLength)자까지 입력할 수 있습니다.",
                zh: "描述最多可包含\(ModelImportRules.maxDescriptionLength)个字符。")
        case .missingFile:
            AppLanguage.current.pick(es: "Elige el archivo .gguf del modelo.",
                                     en: "Choose the model's .gguf file.",
                                     ko: "모델의 .gguf 파일을 선택하십시오.", zh: "请选择模型的.gguf文件。")
        case .nameTaken(let name):
            AppLanguage.current.pick(es: "Ya hay un modelo instalado llamado «\(name)». Elige otro nombre.",
                                     en: "There is already an installed model called “\(name)”. Choose another name.",
                                     ko: "‘\(name)’ 모델이 이미 설치되어 있습니다. 다른 이름을 선택하십시오.", zh: "已安装名为“\(name)”的模型。请选择其他名称。")
        case .fileTaken(let file):
            AppLanguage.current.pick(
                es: "Ya hay un modelo con el archivo «\(file)». Para importar otro, cambia el nombre de este archivo "
                    + "en Archivos.",
                en: "There is already a model with the file “\(file)”. To import another one, rename this file in "
                    + "Files.",
                ko: "‘\(file)’ 파일을 사용하는 모델이 이미 있습니다. 다른 모델을 가져오려면 파일 앱에서 이 파일의 이름을 변경하십시오.",
                zh: "已有使用文件“\(file)”的模型。若要导入另一个模型，请在“文件”App中更改此文件的名称。")
        case .notEnoughSpace(let needed, let available):
            AppLanguage.current.pick(
                es: "No hay espacio suficiente: hacen falta \(ModelPickerText.sizeText(needed)) y quedan "
                    + "\(ModelPickerText.sizeText(available)) libres.",
                en: "Not enough space: \(ModelPickerText.sizeText(needed)) is needed and "
                    + "\(ModelPickerText.sizeText(available)) is free.",
                ko: """
                    공간이 부족합니다. 필요한 공간: \(ModelPickerText.sizeText(needed)), 남은 공간: \
                    \(ModelPickerText.sizeText(available)).
                    """,
                zh: "储存空间不足：需要\(ModelPickerText.sizeText(needed))，剩余\(ModelPickerText.sizeText(available))。")
        case .notGGUFExtension:
            AppLanguage.current.pick(es: "El archivo no termina en .gguf.",
                                     en: "The file does not end in .gguf.",
                                     ko: "파일 이름이 .gguf로 끝나지 않습니다.", zh: "文件名不是以.gguf结尾。")
        case .splitPart(let index, let total):
            AppLanguage.current.pick(
                es: "Por su nombre es la parte \(index) de \(total) de un modelo dividido, pero llama.cpp no reconoce ese "
                    + "nombre.",
                en: "Its name says it is part \(index) of \(total) of a split model, but llama.cpp does not recognise "
                    + "that name.",
                ko: "이름으로 보면 파일 \(total)개로 분할된 모델의 \(index)번째 파일이지만, llama.cpp에서 이 이름을 인식하지 못합니다.",
                zh: "从名称看，这是拆分模型的第\(index)部分（共\(total)部分），但llama.cpp无法识别该名称。")
        case .notGGUF:
            AppLanguage.current.pick(es: "El archivo no es un GGUF: le falta la cabecera «GGUF».",
                                     en: "The file is not a GGUF: it lacks the “GGUF” header.",
                                     ko: "GGUF 파일이 아닙니다. ‘GGUF’ 헤더가 없습니다.", zh: "此文件不是GGUF：缺少“GGUF”文件头。")
        case .unsupportedVersion(let version):
            AppLanguage.current.pick(es: "Versión de GGUF no admitida (\(version)). Se admiten la 2 y la 3.",
                                     en: "Unsupported GGUF version (\(version)). Versions 2 and 3 are supported.",
                                     ko: "지원되지 않는 GGUF 버전입니다(\(version)). 버전 2와 3이 지원됩니다.",
                                     zh: "不支持的GGUF版本（\(version)）。支持版本2和3。")
        case .unreadable:
            AppLanguage.current.pick(es: "No se pudo leer la cabecera del archivo. Puede estar incompleto o dañado.",
                                     en: "The file's header could not be read. The file may be incomplete or damaged.",
                                     ko: "파일의 헤더를 읽을 수 없습니다. 파일이 불완전하거나 손상되었을 수 있습니다.", zh: "无法读取文件头。文件可能不完整或已损坏。")
        case .visionProjector:
            AppLanguage.current.pick(
                es: "Es un proyector de visión (mmproj), no un modelo. La visión con GGUF aún no funciona en Tonamox.",
                en: "It is a vision projector (mmproj), not a model. Vision with GGUF does not work in Tonamox yet.",
                ko: "모델이 아니라 비전 프로젝터(mmproj)입니다. GGUF를 사용한 이미지 인식은 Tonamox에서 아직 작동하지 않습니다.",
                zh: "这是视觉投影器（mmproj），不是模型。GGUF的视觉功能在Tonamox中尚不可用。")
        case .importanceMatrix:
            AppLanguage.current.pick(es: "Es una matriz de importancia (imatrix) usada al cuantizar, no un modelo.",
                                     en: "It is an importance matrix (imatrix) used when quantizing, not a model.",
                                     ko: "모델이 아니라 양자화할 때 사용하는 중요도 행렬(imatrix)입니다.", zh: "这是量化时使用的重要性矩阵（imatrix），不是模型。")
        case .adapter:
            AppLanguage.current.pick(es: "Es un adaptador LoRA: necesita su modelo base y no funciona solo.",
                                     en: "It is a LoRA adapter: it needs its base model and does not work on its own.",
                                     ko: "LoRA 어댑터입니다. 기본 모델이 필요하며 단독으로는 작동하지 않습니다.", zh: "这是LoRA适配器：需要其基础模型，无法单独使用。")
        case .draftHead:
            AppLanguage.current.pick(
                es: "Es un cabezal de borrador para decodificación especulativa: solo funciona junto a su modelo y no "
                    + "responde solo.",
                en: "It is a draft head for speculative decoding: it only works alongside its model and does not "
                    + "reply on its own.",
                ko: "추측 디코딩용 초안 헤드입니다. 해당 모델과 함께 사용할 때만 작동하며 단독으로는 답변하지 않습니다.",
                zh: "这是用于推测解码的草稿头：只能与其模型一起使用，无法单独回答。")
        case .missingArchitecture:
            AppLanguage.current.pick(
                es: "La cabecera no declara la arquitectura del modelo, así que llama.cpp no puede cargarlo.",
                en: "The header does not state the model's architecture, so llama.cpp cannot load it.",
                ko: "헤더에 모델의 아키텍처가 명시되어 있지 않아 llama.cpp에서 로드할 수 없습니다.",
                zh: "文件头未声明模型的架构，因此llama.cpp无法加载它。")
        case .notAChatModel(let architecture):
            AppLanguage.current.pick(
                es: "La arquitectura «\(architecture)» no es de chat (por ejemplo, un modelo de embeddings, de voz o "
                    + "de difusión).",
                en: "The “\(architecture)” architecture is not a chat one (for example, an embedding, speech or "
                    + "diffusion model).",
                ko: "‘\(architecture)’ 아키텍처는 대화용이 아닙니다(예: 임베딩, 음성 또는 확산 모델).",
                zh: "“\(architecture)”架构不用于对话（例如嵌入、语音或扩散模型）。")
        case .copyFailed(let reason):
            AppLanguage.current.pick(es: "No se pudo copiar el archivo: \(reason)",
                                     en: "The file could not be copied: \(reason)",
                                     ko: "파일을 복사할 수 없음: \(reason)", zh: "无法拷贝文件：\(reason)")
        case .nameNotSaved(let file):
            AppLanguage.current.pick(
                es: "El modelo se copió, pero no se guardó su nombre: aparecerá como «\(file)».",
                en: "The model was copied, but its name was not saved: it will appear as “\(file)”.",
                ko: "모델은 복사했지만 이름을 저장하지 못했습니다. ‘\(file)’ 이름으로 표시됩니다.",
                zh: "模型已拷贝，但名称未能保存：它将显示为“\(file)”。")
        case .draftNamed(let file):
            AppLanguage.current.pick(
                es: "Tonamox oculta los archivos cuyo nombre parece de un cabezal de borrador, y «\(file)» no se vería."
                    + " Cambia el nombre del archivo en Archivos e inténtalo de nuevo.",
                en: "Tonamox hides files named like a draft head, so “\(file)” would not be shown. Rename the file in "
                    + "Files and try again.",
                ko: "Tonamox에서는 이름이 초안 헤드처럼 보이는 파일을 숨기므로 ‘\(file)’ 파일이 표시되지 않습니다. 파일 앱에서 파일 이름을 변경한 후 다시 시도하십시오.",
                zh: "Tonamox会隐藏名称类似草稿头的文件，因此“\(file)”不会显示。请在“文件”App中更改文件名，然后重试。")
        case .draftNamedSplit(let file):
            AppLanguage.current.pick(
                es: "Tonamox oculta los archivos cuyo nombre parece de un cabezal de borrador, y «\(file)» no se vería.",
                en: "Tonamox hides files named like a draft head, so “\(file)” would not be shown.",
                ko: "Tonamox에서는 이름이 초안 헤드처럼 보이는 파일을 숨기므로 ‘\(file)’ 파일이 표시되지 않습니다.",
                zh: "Tonamox会隐藏名称类似草稿头的文件，因此“\(file)”不会显示。")
        case .splitFileTaken(let file, let isIncomplete):
            AppLanguage.current.sentences([Self.splitTaken(file)] + (isIncomplete ? [Self.incompleteSplit] : []))
        case .missingPart(let file, let total):
            AppLanguage.current.pick(
                es: "Falta «\(file)». Elige las \(total) partes del modelo a la vez.",
                en: "“\(file)” is missing. Choose the \(total) parts of the model together.",
                ko: "‘\(file)’ 파일이 없습니다. 분할된 모델 파일 \(total)개를 함께 선택하십시오.",
                zh: "缺少“\(file)”。请同时选择该模型的全部\(total)个部分。")
        case .mismatchedPart(let file):
            AppLanguage.current.pick(es: "«\(file)» no pertenece a este modelo o está incompleta.",
                                     en: "“\(file)” does not belong to this model or is incomplete.",
                                     ko: "‘\(file)’ 파일이 이 모델에 속하지 않거나 불완전합니다.", zh: "“\(file)”不属于此模型，或文件不完整。")
        case .renamedPart:
            AppLanguage.current.pick(
                es: "Este archivo es parte de un modelo dividido, pero le han cambiado el nombre. Recupera el nombre "
                    + "original.",
                en: "This file is part of a split model, but it was renamed. Restore its original name.",
                ko: "이 파일은 분할된 모델의 일부이지만 이름이 변경되었습니다. 원래 이름으로 되돌리십시오.",
                zh: "此文件是拆分模型的一部分，但名称已被更改。请恢复其原始名称。")
        case .unrelatedFiles:
            AppLanguage.current.pick(es: "Elige un solo modelo: un archivo .gguf o todas sus partes.",
                                     en: "Choose a single model: one .gguf file or all its parts.",
                                     ko: "모델을 하나만 선택하십시오. .gguf 파일 하나 또는 해당 모델의 모든 부분을 선택할 수 있습니다.",
                                     zh: "请只选择一个模型：一个.gguf文件或其所有部分。")
        }
    }

    private static func splitTaken(_ file: String) -> String {
        AppLanguage.current.pick(
            es: "Ya hay un modelo con el archivo «\(file)». Elimínalo antes de importar este.",
            en: "There is already a model with the file “\(file)”. Delete it before importing this one.",
            ko: "‘\(file)’ 파일을 사용하는 모델이 이미 있습니다. 이 파일을 가져오기 전에 기존 모델을 삭제하십시오.",
            zh: "已有使用文件“\(file)”的模型。请先将其删除，再导入此模型。")
    }

    private static var incompleteSplit: String {
        let page = ModelPickerText.downloadedModels
        return AppLanguage.current.pick(es: "Está incompleto: elimínalo en «\(page)».",
                                        en: "It is incomplete: delete it in “\(page)”.",
                                        ko: "해당 모델은 불완전합니다. ‘\(page)’에서 삭제하십시오.", zh: "已有的那个模型不完整：请在“\(page)”中将其删除。")
    }
}

/// The form's fields once trimmed.
public struct ModelImportForm: Equatable, Sendable {
    public let name: String
    /// nil when left empty.
    public let summary: String?

    public init(name: String, summary: String) {
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmed = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        self.summary = trimmed.isEmpty ? nil : trimmed
    }
}

public enum ModelImportRules {
    public static let maxNameLength = 80
    public static let maxDescriptionLength = 280
    /// Room left on the volume after the copy, so the import cannot fill the device.
    public static let spaceMarginBytes: Int64 = 512 * 1_048_576

    /// The first problem with the form itself, before any file is read.
    public static func formProblem(_ form: ModelImportForm, hasFile: Bool) -> ModelImportProblem? {
        if form.name.isEmpty { return .missingName }
        if form.name.count > maxNameLength { return .nameTooLong }
        if (form.summary?.count ?? 0) > maxDescriptionLength { return .descriptionTooLong }
        return hasFile ? nil : .missingFile
    }

    /// A name that would read as, or group with, an installed model; or a file name already in use. File names are
    /// compared without case: the loader keys a local model by its file name, and APFS ignores case by default.
    public static func collision(
        name: String, fileName: String, installedTitles: [String], installedFileNames: [String]
    ) -> ModelImportProblem? {
        collision(name: name, fileNames: [fileName], installedTitles: installedTitles,
                  installedFileNames: installedFileNames)
    }

    /// The same for every file of the import, all the parts of a split. `incompleteFileNames` are the installed ones
    /// that belong to a split with parts missing.
    public static func collision(
        name: String, fileNames: [String], installedTitles: [String], installedFileNames: [String],
        incompleteFileNames: [String] = []
    ) -> ModelImportProblem? {
        let installed = Set(installedFileNames.map { $0.lowercased() })
        if let taken = fileNames.first(where: { installed.contains($0.lowercased()) }) {
            guard fileNames.count > 1 else { return .fileTaken(taken) }
            let isIncomplete = incompleteFileNames.contains { $0.lowercased() == taken.lowercased() }
            return .splitFileTaken(taken, isIncomplete: isIncomplete)
        }
        let nameKey = ModelFamilyGrouping.key(title: name, format: .gguf)
        let plainName = ModelSearchFilter.folded(name)
        if let taken = installedTitles.first(where: { title in
            ModelSearchFilter.folded(title) == plainName || ModelFamilyGrouping.key(title: title, format: .gguf) == nameKey
        }) {
            return .nameTaken(ModelCardText.familyName(taken))
        }
        return nil
    }

    /// nil when the copy fits with ``spaceMarginBytes`` to spare, or when the free space is unknown.
    public static func spaceProblem(fileBytes: Int64, availableBytes: Int64?) -> ModelImportProblem? {
        guard let availableBytes else { return nil }
        let needed = fileBytes.addingReportingOverflow(spaceMarginBytes)
        guard !needed.overflow else { return .notEnoughSpace(neededBytes: .max, availableBytes: availableBytes) }
        return needed.partialValue > availableBytes
            ? .notEnoughSpace(neededBytes: needed.partialValue, availableBytes: availableBytes) : nil
    }
}

// MARK: - Copy

/// Copies a model file in chunks with progress and cancellation. The bytes go to a hidden file next to the
/// destination, which is renamed only once complete, so a cancelled or failed copy never shows up as a model.
public enum ModelFileCopy {
    public static let chunkBytes = 8 * 1_048_576

    /// `.<name>.importing` in the destination's folder: hidden, and not a `.gguf` or `.partial` the scans list.
    public static func temporaryURL(for destination: URL) -> URL {
        destination.deletingLastPathComponent().appending(path: "." + destination.lastPathComponent + ".importing")
    }

    /// `progress` gets the bytes copied so far after each chunk. Throws `CancellationError` when the task is
    /// cancelled, ``ModelImportProblem/fileTaken(_:)`` when the destination exists, else the file system's error.
    /// The temporary file is removed on every failure.
    public static func copy(
        from source: URL, to destination: URL, fileManager: FileManager = .default,
        progress: @Sendable (Int) -> Void
    ) async throws {
        guard !fileManager.fileExists(atPath: destination.path(percentEncoded: false)) else {
            throw ModelImportProblem.fileTaken(destination.lastPathComponent)
        }
        try await copySet([(source, destination)], fileManager: fileManager, progress: progress)
    }

    /// ``copy(from:to:fileManager:progress:)`` for the parts of a split, part 1 first. Every part is copied before any
    /// is renamed, and part 1 is renamed last, so a copy cut short never looks like a whole model. `progress` gets the
    /// bytes of all the parts. A failure or cancel removes what this call wrote and nothing else.
    public static func copySet(
        _ files: [(source: URL, destination: URL)], fileManager: FileManager = .default,
        progress: @Sendable (Int) -> Void
    ) async throws {
        if let taken = files.map(\.destination).first(where: {
            fileManager.fileExists(atPath: $0.path(percentEncoded: false))
        }) {
            throw ModelImportProblem.splitFileTaken(taken.lastPathComponent, isIncomplete: false)
        }
        var written: [URL] = []
        do {
            var finishedBytes = 0
            for file in files {
                let temporary = temporaryURL(for: file.destination)
                try? fileManager.removeItem(at: temporary)
                guard fileManager.createFile(atPath: temporary.path(percentEncoded: false), contents: nil) else {
                    throw ModelImportProblem.copyFailed(
                        AppLanguage.current.pick(es: "no se pudo crear el archivo temporal.",
                                                 en: "the temporary file could not be created.",
                                                 ko: "임시 파일을 생성할 수 없습니다.", zh: "无法创建临时文件。"))
                }
                written.append(temporary)
                let base = finishedBytes
                finishedBytes += try await write(from: file.source, to: temporary) { progress(base + $0) }
            }
            try Task.checkCancellation()
            for file in files.reversed() {
                try fileManager.moveItem(at: temporaryURL(for: file.destination), to: file.destination)
                written.append(file.destination)
            }
        } catch {
            for file in written {
                try? fileManager.removeItem(at: file)
            }
            throw error
        }
    }

    private static func write(from source: URL, to temporary: URL,
                              progress: @Sendable (Int) -> Void) async throws -> Int {
        let reader = try FileHandle(forReadingFrom: source)
        defer { try? reader.close() }
        let writer = try FileHandle(forWritingTo: temporary)
        defer { try? writer.close() }
        var copied = 0
        while true {
            try Task.checkCancellation()
            guard let chunk = try reader.read(upToCount: chunkBytes), !chunk.isEmpty else { break }
            try writer.write(contentsOf: chunk)
            copied += chunk.count
            progress(copied)
            await Task.yield()
        }
        try writer.synchronize()
        return copied
    }
}

// MARK: - Records

/// The name and description the user gave an imported file.
public struct ImportedModelRecord: Codable, Equatable, Sendable {
    /// The file name in the models folder, part 1's for a split; the key, since the loader keys a local model by it.
    public let fileName: String
    public let name: String
    public let summary: String?
    public let importedAt: Date

    public init(fileName: String, name: String, summary: String?, importedAt: Date) {
        self.fileName = fileName
        self.name = name
        self.summary = summary
        self.importedAt = importedAt
    }

    /// The card's description line.
    public var originLine: String {
        ModelImportText.originLine(summary: summary)
    }
}

/// A JSON file of ``ImportedModelRecord``s. A missing or unreadable file reads as empty.
public struct ImportedModelStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func records() -> [ImportedModelRecord] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? JSONDecoder().decode([ImportedModelRecord].self, from: data)) ?? []
    }

    public func record(forFileName fileName: String) -> ImportedModelRecord? {
        records().first { $0.fileName == fileName }
    }

    /// Replaces any record for the same file.
    public func save(_ record: ImportedModelRecord, fileManager: FileManager = .default) throws {
        let kept = records().filter { $0.fileName != record.fileName } + [record]
        try write(kept, fileManager: fileManager)
    }

    private func write(_ list: [ImportedModelRecord], fileManager: FileManager) throws {
        try fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(list).write(to: fileURL, options: .atomic)
    }
}
