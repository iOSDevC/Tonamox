import Foundation

// Pure parts of «Importar modelo local»: the form, name and file collisions, free space, the copy into the models
// folder and the record of the user's name and description. The GGUF header check lives in TonamoxCore
// (`GGUFImportCheck`); the app maps its rejections onto ``ModelImportProblem``.

/// Why an import cannot go ahead, with the sheet's Spanish message.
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
        case .missingName: "Escribe un nombre para el modelo."
        case .nameTooLong: "El nombre admite hasta \(ModelImportRules.maxNameLength) caracteres."
        case .descriptionTooLong:
            "La descripción admite hasta \(ModelImportRules.maxDescriptionLength) caracteres."
        case .missingFile: "Elige el archivo .gguf del modelo."
        case .nameTaken(let name): "Ya hay un modelo instalado llamado «\(name)». Elige otro nombre."
        case .fileTaken(let file):
            "Ya hay un modelo con el archivo «\(file)». Para importar otro, cambia el nombre de este archivo en Archivos."
        case .notEnoughSpace(let needed, let available):
            "No hay espacio suficiente: hacen falta \(ModelPickerText.sizeText(needed)) y quedan "
                + "\(ModelPickerText.sizeText(available)) libres."
        case .notGGUFExtension: "El archivo no termina en .gguf."
        case .splitPart(let index, let total):
            AppLanguage.current.pick(
                es: "Por su nombre es la parte \(index) de \(total) de un modelo dividido, pero llama.cpp no reconoce ese "
                    + "nombre.",
                en: "Its name says it is part \(index) of \(total) of a split model, but llama.cpp does not recognise "
                    + "that name.")
        case .notGGUF: "El archivo no es un GGUF: le falta la cabecera «GGUF»."
        case .unsupportedVersion(let version): "Versión de GGUF no admitida (\(version)). Se admiten la 2 y la 3."
        case .unreadable: "No se pudo leer la cabecera del archivo. Puede estar incompleto o dañado."
        case .visionProjector:
            "Es un proyector de visión (mmproj), no un modelo. La visión con GGUF aún no funciona en Tonamox."
        case .importanceMatrix: "Es una matriz de importancia (imatrix) usada al cuantizar, no un modelo."
        case .adapter: "Es un adaptador LoRA: necesita su modelo base y no funciona solo."
        case .draftHead:
            "Es un cabezal de borrador para decodificación especulativa: solo funciona junto a su modelo y no "
                + "responde solo."
        case .missingArchitecture: "La cabecera no declara la arquitectura del modelo, así que llama.cpp no puede cargarlo."
        case .notAChatModel(let architecture):
            "La arquitectura «\(architecture)» no es de chat (por ejemplo, un modelo de embeddings, de voz o de "
                + "difusión)."
        case .copyFailed(let reason): "No se pudo copiar el archivo: \(reason)"
        case .nameNotSaved(let file): "El modelo se copió, pero no se guardó su nombre: aparecerá como «\(file)»."
        case .draftNamed(let file):
            "Tonamox oculta los archivos cuyo nombre parece de un cabezal de borrador, y «\(file)» no se vería. "
                + "Cambia el nombre del archivo en Archivos e inténtalo de nuevo."
        case .draftNamedSplit(let file):
            AppLanguage.current.pick(
                es: "Tonamox oculta los archivos cuyo nombre parece de un cabezal de borrador, y «\(file)» no se vería.",
                en: "Tonamox hides files named like a draft head, so “\(file)” would not be shown.")
        case .splitFileTaken(let file, let isIncomplete):
            AppLanguage.current.pick(
                es: "Ya hay un modelo con el archivo «\(file)». Elimínalo antes de importar este."
                    + (isIncomplete ? " Está incompleto: elimínalo en «Modelos descargados»." : ""),
                en: "There is already a model with the file “\(file)”. Delete it before importing this one."
                    + (isIncomplete ? " It is incomplete: delete it in “Downloaded Models”." : ""))
        case .missingPart(let file, let total):
            AppLanguage.current.pick(
                es: "Falta «\(file)». Elige las \(total) partes del modelo a la vez.",
                en: "“\(file)” is missing. Choose the \(total) parts of the model together.")
        case .mismatchedPart(let file):
            AppLanguage.current.pick(es: "«\(file)» no pertenece a este modelo o está incompleta.",
                                     en: "“\(file)” does not belong to this model or is incomplete.")
        case .renamedPart:
            AppLanguage.current.pick(
                es: "Este archivo es parte de un modelo dividido, pero le han cambiado el nombre. Recupera el nombre "
                    + "original.",
                en: "This file is part of a split model, but it was renamed. Restore its original name.")
        case .unrelatedFiles:
            AppLanguage.current.pick(es: "Elige un solo modelo: un archivo .gguf o todas sus partes.",
                                     en: "Choose a single model: one .gguf file or all its parts.")
        }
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
                                                 en: "the temporary file could not be created."))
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
