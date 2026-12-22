import Foundation
import Synchronization
import Testing
@testable import TerminalBridgeKit

@Suite("Importar modelo local: form, collisions, space, copy and records")
struct ModelImportTests {

    // MARK: Form

    @Test func formTrimsAndDropsAnEmptyDescription() {
        let form = ModelImportForm(name: "  Mi Qwen  ", summary: " \n ")
        #expect(form.name == "Mi Qwen")
        #expect(form.summary == nil)
        #expect(ModelImportRules.formProblem(form, hasFile: true) == nil)
    }

    @Test func formProblemsComeInTheSheetsOrder() {
        #expect(ModelImportRules.formProblem(ModelImportForm(name: " ", summary: ""), hasFile: false) == .missingName)
        let long = String(repeating: "a", count: ModelImportRules.maxNameLength + 1)
        #expect(ModelImportRules.formProblem(ModelImportForm(name: long, summary: ""), hasFile: true) == .nameTooLong)
        let essay = String(repeating: "b", count: ModelImportRules.maxDescriptionLength + 1)
        #expect(ModelImportRules.formProblem(ModelImportForm(name: "x", summary: essay), hasFile: true)
                    == .descriptionTooLong)
        #expect(ModelImportRules.formProblem(ModelImportForm(name: "x", summary: ""), hasFile: false) == .missingFile)
    }

    // MARK: Collisions

    @Test func fileNameTakenIgnoresCase() {
        let problem = ModelImportRules.collision(name: "Nuevo", fileName: "Qwen3-4B-Q4_K_M.gguf",
                                                 installedTitles: [], installedFileNames: ["qwen3-4b-q4_k_m.GGUF"])
        #expect(problem == .fileTaken("Qwen3-4B-Q4_K_M.gguf"))
    }

    @Test(arguments: ["gemma-4-E2B-it", "GEMMA-4-E2B-IT Q8_0", "gemma 4 e2b it"])
    func nameThatWouldJoinAnInstalledCardIsTaken(name: String) {
        let problem = ModelImportRules.collision(name: name, fileName: "other.gguf",
                                                 installedTitles: ["gemma-4-E2B-it-Q4_K_M.gguf"], installedFileNames: [])
        #expect(problem == .nameTaken("gemma-4-E2B-it"))
    }

    @Test func diacriticsDoNotMakeANameNew() {
        let problem = ModelImportRules.collision(name: "Modelo pequeno", fileName: "b.gguf",
                                                 installedTitles: ["Modelo pequeño"], installedFileNames: ["a.gguf"])
        #expect(problem == .nameTaken("Modelo pequeño"))
    }

    @Test func distinctNameAndFileAreFree() {
        #expect(ModelImportRules.collision(name: "Mi asistente", fileName: "phi-4-mini-Q4_K_M.gguf",
                                           installedTitles: ["gemma-4-E2B-it-Q4_K_M.gguf"],
                                           installedFileNames: ["gemma-4-E2B-it-Q4_K_M.gguf"]) == nil)
    }

    // MARK: Space

    @Test func spaceKeepsAMarginAndUnknownSpaceDoesNotBlock() {
        let file: Int64 = 2_000_000_000
        #expect(ModelImportRules.spaceProblem(fileBytes: file, availableBytes: nil) == nil)
        #expect(ModelImportRules.spaceProblem(fileBytes: file, availableBytes: file + ModelImportRules.spaceMarginBytes) == nil)
        #expect(ModelImportRules.spaceProblem(fileBytes: file, availableBytes: file)
                    == .notEnoughSpace(neededBytes: file + ModelImportRules.spaceMarginBytes, availableBytes: file))
        #expect(ModelImportProblem.notEnoughSpace(neededBytes: 2_536_870_912, availableBytes: 2_000_000_000).message
                    == "No hay espacio suficiente: hacen falta 2,5 GB y quedan 2,0 GB libres.")
    }

    // MARK: Copy

    @Test func copyMakesAnIdenticalFileAndReportsEveryChunk() async throws {
        let folder = try Self.makeFolder()
        defer { Self.remove(folder) }
        let source = folder.appending(path: "Origen con espacio/tiny-Q4_0.gguf")
        let bytes = Self.syntheticGGUF(padding: ModelFileCopy.chunkBytes + 1_000)
        try FileManager.default.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: source)
        let destination = folder.appending(path: "models/tiny-Q4_0.gguf")
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let reports = Mutex<[Int]>([])

        try await ModelFileCopy.copy(from: source, to: destination) { copied in reports.withLock { $0.append(copied) } }

        #expect(try Data(contentsOf: destination) == bytes)
        #expect(reports.withLock { $0 } == [ModelFileCopy.chunkBytes, bytes.count])
        #expect(!FileManager.default.fileExists(atPath: ModelFileCopy.temporaryURL(for: destination).path(percentEncoded: false)))
        #expect(try Data(contentsOf: source) == bytes)
    }

    @Test func cancelledCopyLeavesNoFileBehind() async throws {
        let folder = try Self.makeFolder()
        defer { Self.remove(folder) }
        let source = folder.appending(path: "big-Q8_0.gguf")
        try Self.syntheticGGUF(padding: ModelFileCopy.chunkBytes * 2).write(to: source)
        let destination = folder.appending(path: "dest/big-Q8_0.gguf")
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)

        // Its own task, so the cancel from the first progress report does not cancel the test.
        let copy = Task {
            try await ModelFileCopy.copy(from: source, to: destination) { _ in
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        await #expect(throws: CancellationError.self) { try await copy.value }
        let left = try FileManager.default.contentsOfDirectory(atPath: destination.deletingLastPathComponent()
            .path(percentEncoded: false))
        #expect(left.isEmpty)
    }

    @Test func copyRefusesAnExistingDestinationAndKeepsIt() async throws {
        let folder = try Self.makeFolder()
        defer { Self.remove(folder) }
        let source = folder.appending(path: "a.gguf")
        let destination = folder.appending(path: "b.gguf")
        try Self.syntheticGGUF(padding: 10).write(to: source)
        try Data("keep".utf8).write(to: destination)

        await #expect(throws: ModelImportProblem.fileTaken("b.gguf")) {
            try await ModelFileCopy.copy(from: source, to: destination) { _ in }
        }
        #expect(try Data(contentsOf: destination) == Data("keep".utf8))
    }

    @Test func failedReadRemovesTheTemporaryFile() async throws {
        let folder = try Self.makeFolder()
        defer { Self.remove(folder) }
        let destination = folder.appending(path: "x.gguf")

        await #expect(throws: (any Error).self) {
            try await ModelFileCopy.copy(from: folder.appending(path: "missing.gguf"), to: destination) { _ in }
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)).isEmpty)
    }

    @Test func temporaryFileIsHiddenAndNotAModelOrPartial() {
        let temporary = ModelFileCopy.temporaryURL(for: URL(filePath: "/m/Mis Modelos/x-Q4_0.gguf"))
        #expect(temporary.lastPathComponent == ".x-Q4_0.gguf.importing")
        #expect(temporary.deletingLastPathComponent().path(percentEncoded: false) == "/m/Mis Modelos/")
        #expect(!LocalGGUFFiles.isModelFile(temporary))
    }

    // MARK: Splits

    private static let parts = ["m-00001-of-00002.gguf", "m-00002-of-00002.gguf"]

    /// Two sources of 20 and 30 bytes in one folder and an empty destination folder.
    private static func makeSplit(in folder: URL) throws -> [(source: URL, destination: URL)] {
        let models = folder.appending(path: "Mis Modelos", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: models, withIntermediateDirectories: true)
        return try zip(parts, [20, 30]).map { name, size in
            let source = folder.appending(path: name)
            try Data(repeating: UInt8(size), count: size).write(to: source)
            return (source, models.appending(path: name))
        }
    }

    private static func names(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)).sorted()
    }

    /// Fails the move of one name and records the order of the others.
    private final class MoveLog: FileManager {
        let moved = Mutex<[String]>([])
        let failing: String?

        init(failing: String? = nil) {
            self.failing = failing
            super.init()
        }

        override func moveItem(at source: URL, to destination: URL) throws {
            if destination.lastPathComponent == failing { throw CocoaError(.fileWriteUnknown) }
            try super.moveItem(at: source, to: destination)
            moved.withLock { $0.append(destination.lastPathComponent) }
        }
    }

    @Test func copySetRenamesPartOneLast() async throws {
        let folder = try Self.makeFolder()
        defer { Self.remove(folder) }
        let files = try Self.makeSplit(in: folder)
        let manager = MoveLog()
        let reports = Mutex<[Int]>([])

        try await ModelFileCopy.copySet(files, fileManager: manager) { copied in reports.withLock { $0.append(copied) } }

        #expect(manager.moved.withLock { $0 } == Self.parts.reversed())
        #expect(reports.withLock { $0 } == [20, 50])
        #expect(try Self.names(in: files[0].destination.deletingLastPathComponent()) == Self.parts)
        #expect(try files.allSatisfy { try Data(contentsOf: $0.destination) == Data(contentsOf: $0.source) })
    }

    @Test func cancelledCopySetLeavesNothing() async throws {
        let folder = try Self.makeFolder()
        defer { Self.remove(folder) }
        let files = try Self.makeSplit(in: folder)
        let copy = Task {
            // From the second part's report, when the first one is already copied.
            try await ModelFileCopy.copySet(files) { copied in
                if copied == 50 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        await #expect(throws: CancellationError.self) { try await copy.value }
        #expect(try Self.names(in: files[0].destination.deletingLastPathComponent()).isEmpty)
    }

    @Test func aFailedRenameUndoesTheSetAndKeepsWhatWasThere() async throws {
        let folder = try Self.makeFolder()
        defer { Self.remove(folder) }
        let files = try Self.makeSplit(in: folder)
        let models = files[0].destination.deletingLastPathComponent()
        try Data("keep".utf8).write(to: models.appending(path: "other.gguf"))
        await #expect(throws: (any Error).self) {
            try await ModelFileCopy.copySet(files, fileManager: MoveLog(failing: Self.parts[0])) { _ in }
        }
        #expect(try Self.names(in: models) == ["other.gguf"])

        try Data("mine".utf8).write(to: files[1].destination)
        await #expect(throws: ModelImportProblem.splitFileTaken(Self.parts[1], isIncomplete: false)) {
            try await ModelFileCopy.copySet(files) { _ in }
        }
        #expect(try Self.names(in: models) == [Self.parts[1], "other.gguf"])
    }

    @Test func collisionChecksEveryPart() {
        func problem(installed: [String], incomplete: [String] = []) -> ModelImportProblem? {
            ModelImportRules.collision(name: "Nuevo", fileNames: Self.parts, installedTitles: [],
                                       installedFileNames: installed, incompleteFileNames: incomplete)
        }
        #expect(problem(installed: ["x.gguf"]) == nil)
        #expect(problem(installed: ["M-00002-of-00002.gguf"]) == .splitFileTaken(Self.parts[1], isIncomplete: false))
        #expect(problem(installed: [Self.parts[1]], incomplete: Self.parts)
                    == .splitFileTaken(Self.parts[1], isIncomplete: true))
    }

    @Test func splitMessagesNeverSuggestRenaming() {
        let problems: [ModelImportProblem] = [
            .draftNamedSplit("m"), .splitFileTaken("m", isIncomplete: true), .splitFileTaken("m", isIncomplete: false),
        ]
        #expect(problems.allSatisfy { !$0.message.contains("ambia el nombre") })
        #expect(problems[1].message.contains("«Modelos descargados»"))
        #expect(!problems[2].message.contains("incompleto"))
        #expect(ModelImportProblem.missingPart("b.gguf", total: 2).message
                    == "Falta «b.gguf». Elige las 2 partes del modelo a la vez.")
    }

    // MARK: Records

    @Test func storeSavesAndReplacesByFileName() throws {
        let folder = try Self.makeFolder()
        defer { Self.remove(folder) }
        let store = ImportedModelStore(fileURL: folder.appending(path: "Application Support/imported-models.json"))
        #expect(store.records().isEmpty)
        let date = Date(timeIntervalSince1970: 1_800_000_000)

        try store.save(ImportedModelRecord(fileName: "a.gguf", name: "A", summary: nil, importedAt: date))
        try store.save(ImportedModelRecord(fileName: "b.gguf", name: "B", summary: "Para código", importedAt: date))
        try store.save(ImportedModelRecord(fileName: "a.gguf", name: "A2", summary: "Nuevo", importedAt: date))

        #expect(store.records().map(\.name) == ["B", "A2"])
        #expect(store.record(forFileName: "b.gguf")?.originLine == "Para código")
        #expect(store.record(forFileName: "a.gguf")?.importedAt == date)
    }

    @Test func corruptStoreReadsAsEmpty() throws {
        let folder = try Self.makeFolder()
        defer { Self.remove(folder) }
        let file = folder.appending(path: "imported-models.json")
        try Data("{not json".utf8).write(to: file)
        #expect(ImportedModelStore(fileURL: file).records().isEmpty)
    }

    // MARK: Copy text

    @Test func textCoversProgressOriginAndArchitecture() {
        #expect(ModelImportText.progress(copied: 50, total: 200) == "Copiando… 25 %")
        #expect(ModelImportText.percent(copied: 10, total: 0) == 0)
        #expect(ModelImportText.originLine(summary: nil) == "Importado desde Archivos")
        #expect(ModelImportText.architectureLine("futurearch", known: false, build: "b12655").contains("no conoce"))
        #expect(ModelImportProblem.splitPart(index: 1, total: 3).message.contains("parte 1 de 3"))
        #expect(ModelImportText.footer.contains("mmproj"))
    }

    // MARK: Helpers

    /// A GGUF v3 header with no tensors and one key, then `padding` zero bytes.
    static func syntheticGGUF(padding: Int) -> Data {
        var data = Data("GGUF".utf8)
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let key = Array("general.architecture".utf8), value = Array("llama".utf8)
        append(UInt32(3))
        append(UInt64(0))
        append(UInt64(1))
        append(UInt64(key.count))
        data.append(contentsOf: key)
        append(UInt32(8))
        append(UInt64(value.count))
        data.append(contentsOf: value)
        data.append(Data(count: padding))
        return data
    }

    static func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "tonamox import \(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func remove(_ folder: URL) {
        try? FileManager.default.removeItem(at: folder)
    }
}
