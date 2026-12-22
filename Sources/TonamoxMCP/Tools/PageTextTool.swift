import CoreGraphics
import Foundation

/// `ocr` and `document_text`: images and PDF pages under the root, one file or a directory batch.
struct PageTextTool: MCPTool {
    enum Kind: Sendable {
        case ocr
        case document
    }

    private enum Stop: String {
        case deadline, fileCap = "file_cap", pageCap = "page_cap", outputCap = "output_cap", cancelled
    }

    private enum ItemOutcome {
        case finished
        case stopped(Stop, page: Int?)
    }

    private struct Request {
        let path: String
        let recursive: Bool
        let offset: Int
        let pageOffset: Int
        let options: PageReadOptions
    }

    /// What one call may still spend.
    private struct Allowance {
        var files: Int
        var pages: Int
    }

    let variant: Kind
    let files: FileSandbox
    let limits: BatchLimits
    let reader: any PageReader
    let abandoned: AbandonedWork

    init(kind: Kind, files: FileSandbox, limits: BatchLimits = .standard, reader: (any PageReader)? = nil,
         abandoned: AbandonedWork = .shared) {
        self.variant = kind
        self.files = files
        self.limits = limits
        self.reader = reader ?? (kind == .ocr ? OCRPageReader() : DocumentPageReader())
        self.abandoned = abandoned
    }

    var descriptor: ToolDescriptor {
        switch variant {
        case .ocr:
            ToolDescriptor(
                name: "ocr", title: "On-device OCR",
                summary: "Recognize text in images (PNG, JPEG, HEIC, TIFF) and PDF pages under the server's root, "
                    + "with Apple Vision on this Mac. Pass one file or a directory. Long batches stop early and "
                    + "return next_offset (and next_page_offset) to continue.",
                inputSchema: Self.schema(extra: ["accurate": .object(["type": .string("boolean")])]))
        case .document:
            ToolDescriptor(
                name: "document_text", title: "On-device document reading",
                summary: "Read structured text and tables from images and PDF pages under the server's root, with "
                    + "Apple Vision document reading (macOS 26; plain OCR below it). Pass one file or a directory. "
                    + "Long batches stop early and return next_offset (and next_page_offset) to continue.",
                inputSchema: Self.schema(extra: ["include_tables": .object(["type": .string("boolean")])]))
        }
    }

    private static func schema(extra: [String: JSONValue]) -> JSONValue {
        var properties: [String: JSONValue] = [
            "path": .object(["type": .string("string"), "minLength": .int(1), "maxLength": .int(1_024),
                             "description": .string("File or directory, relative to the root or absolute inside it.")]),
            "recursive": .object(["type": .string("boolean")]),
            "offset": .object(["type": .string("integer"), "minimum": .int(0),
                               "maximum": .int(Int64(FileSandbox.maxWalkEntries))]),
            "page_offset": .object(["type": .string("integer"), "minimum": .int(0), "maximum": .int(199)]),
            "languages": .object(["type": .string("array"), "maxItems": .int(8),
                                  "items": .object(["type": .string("string"), "minLength": .int(1),
                                                    "maxLength": .int(16)])]),
        ]
        properties.merge(extra) { first, _ in first }
        return .object(["type": .string("object"), "properties": .object(properties),
                        "required": .array([.string("path")]), "additionalProperties": .bool(false)])
    }

    func call(arguments: [String: JSONValue]) async -> ToolCallResult {
        guard !abandoned.isFull else { return AbandonedWork.busyResult }
        let request = Self.request(from: arguments)
        var output = BatchOutput(tool: descriptor.name, characterCap: limits.characterCap)
        let items: [SandboxPath]
        do throws(PathRefusal) {
            switch try files.resolve(request.path) {
            case .file(let file):
                items = [file]
            case .directory(let directory):
                let listing = try files.list(directory, recursive: request.recursive, maxDepth: limits.maxDepth,
                                             maxEntries: limits.maxWalkEntries)
                items = listing.files
                listing.skipped.forEach { output.skip($0) }
                output.status["hidden_skipped"] = .int(Int64(listing.hiddenCount))
                if listing.truncated { output.status["walk_truncated"] = .bool(true) }
            }
        } catch {
            return .failure("Refused: \(error.message).")
        }
        guard request.offset <= items.count else { return .failure("offset is past the last file.") }
        output.status["files_total"] = .int(Int64(items.count))
        let progress = BatchProgress(output)
        let text = await DeadlineRace.run(
            limit: limits.hardDeadline, abandoned: abandoned,
            work: { await self.runBatch(items, request: request, progress: progress) },
            onTimeout: { progress.sealForHardDeadline() })
        return ToolCallResult(text: text)
    }

    private static func request(from arguments: [String: JSONValue]) -> Request {
        var options = PageReadOptions()
        if case .array(let languages)? = arguments["languages"] { options.languages = languages.compactMap(\.stringValue) }
        if case .bool(let accurate)? = arguments["accurate"] { options.accurate = accurate }
        if case .bool(let tables)? = arguments["include_tables"] { options.includeTables = tables }
        return Request(path: arguments["path"]?.stringValue ?? "",
                       recursive: arguments["recursive"] == .bool(true),
                       offset: integer(arguments["offset"]), pageOffset: integer(arguments["page_offset"]),
                       options: options)
    }

    private static func integer(_ value: JSONValue?) -> Int {
        switch value {
        case .int(let number)?: Int(number)
        case .double(let number)?: Int(number)
        default: 0
        }
    }

    // MARK: - Batch

    private func runBatch(_ items: [SandboxPath], request: Request, progress: BatchProgress) async -> String {
        let clock = BatchClock(softDeadline: limits.softDeadline)
        var allowance = Allowance(files: limits.maxFilesPerCall, pages: limits.maxPDFPagesPerCall)
        var index = request.offset
        var startPage = request.pageOffset
        var stop: (reason: Stop, page: Int?)?
        while index < items.count {
            if let reason = stopReason(clock: clock, filesLeft: allowance.files) {
                stop = (reason, startPage > 0 ? startPage : nil)
                break
            }
            allowance.files -= 1
            progress.mark(offset: index, page: startPage > 0 ? startPage : nil)
            let outcome = await process(items[index], at: index, startPage: startPage, options: request.options,
                                        clock: clock, allowance: &allowance, progress: progress)
            if case .stopped(let reason, let page) = outcome {
                stop = (reason, page)
                break
            }
            index += 1
            startPage = 0
        }
        let filesDone = index - request.offset
        progress.update { output in
            output.status["files_done"] = .int(Int64(filesDone))
            if let stop {
                output.status["stopped"] = .string(stop.reason.rawValue)
                output.status["next_offset"] = .int(Int64(index))
                if let page = stop.page { output.status["next_page_offset"] = .int(Int64(page)) }
            }
        }
        return progress.render()
    }

    private func stopReason(clock: BatchClock, filesLeft: Int) -> Stop? {
        if Task.isCancelled { return .cancelled }
        if clock.pastSoftDeadline { return .deadline }
        if filesLeft <= 0 { return .fileCap }
        return nil
    }

    private func process(_ item: SandboxPath, at index: Int, startPage: Int, options: PageReadOptions,
                         clock: BatchClock, allowance: inout Allowance, progress: BatchProgress) async -> ItemOutcome {
        let bytes: Data
        do throws(PathRefusal) {
            bytes = try files.read(item, cap: limits.maxFileBytes)
        } catch {
            skip(item, error.message, progress)
            return .finished
        }
        switch FileKind.sniff(bytes) {
        case .pdf:
            return await processPDF(bytes, item: item, at: index, startPage: startPage, options: options,
                                    clock: clock, allowance: &allowance, progress: progress)
        case let kind? where kind.isImage:
            return await processImage(bytes, item: item, options: options, progress: progress)
        default:
            skip(item, "unsupported type", progress)
            return .finished
        }
    }

    private func processImage(_ bytes: Data, item: SandboxPath, options: PageReadOptions,
                              progress: BatchProgress) async -> ItemOutcome {
        let image: CGImage
        do throws(ImageDecoding.Failure) {
            image = try ImageDecoding.decode(bytes, maxPixels: limits.maxPixels)
        } catch {
            skip(item, error == .tooManyPixels ? "over the pixel cap" : "not a decodable image", progress)
            return .finished
        }
        guard let page = try? await reader.read(image, options: options) else {
            skip(item, "text recognition failed", progress)
            return .finished
        }
        return append(page, item: item, pageNumber: nil, progress: progress)
    }

    private func processPDF(_ bytes: Data, item: SandboxPath, at index: Int, startPage: Int,
                            options: PageReadOptions, clock: BatchClock, allowance: inout Allowance,
                            progress: BatchProgress) async -> ItemOutcome {
        guard let document = PDFPages.open(bytes) else {
            skip(item, "not a readable PDF (damaged or password-protected)", progress)
            return .finished
        }
        let readable = min(document.numberOfPages, limits.maxPDFPagesRead)
        if startPage == 0, document.numberOfPages > limits.maxPDFPagesRead {
            skip(item, "pages after \(limits.maxPDFPagesRead) not read", progress)
        }
        var page = startPage
        while page < readable {
            if let reason = stopReason(clock: clock, filesLeft: 1) { return .stopped(reason, page: page) }
            if allowance.pages <= 0 { return .stopped(.pageCap, page: page) }
            allowance.pages -= 1
            progress.mark(offset: index, page: page)
            if case .stopped(let reason, let at)? = await processPage(page, of: document, item: item,
                                                                      options: options, progress: progress) {
                return .stopped(reason, page: at)
            }
            page += 1
        }
        return .finished
    }

    /// Nil when the page is done (read or skipped); a stop when its text did not fit.
    private func processPage(_ page: Int, of document: CGPDFDocument, item: SandboxPath, options: PageReadOptions,
                             progress: BatchProgress) async -> ItemOutcome? {
        guard let image = PDFPages.render(document, page: page + 1, maxPixels: limits.maxPixels) else {
            skip(item, "page \(page + 1) could not be rendered", progress)
            return nil
        }
        guard let text = try? await reader.read(image, options: options) else {
            skip(item, "text recognition failed on page \(page + 1)", progress)
            return nil
        }
        if case .stopped(let reason, _) = append(text, item: item, pageNumber: page + 1, progress: progress) {
            return .stopped(reason, page: page)
        }
        return nil
    }

    private func append(_ page: PageText, item: SandboxPath, pageNumber: Int?, progress: BatchProgress) -> ItemOutcome {
        var result = BatchOutput.Append.added
        progress.update { output in
            let extra = pageNumber.map { [(name: "page", value: String($0))] } ?? []
            result = output.append(page.text, path: item.display, extra: extra)
            output.status["mode"] = .string(page.mode)
        }
        return result == .full ? .stopped(.outputCap, page: pageNumber.map { $0 - 1 }) : .finished
    }

    private func skip(_ item: SandboxPath, _ reason: String, _ progress: BatchProgress) {
        progress.update { $0.skip(SkippedEntry(path: item, reason: reason)) }
    }
}
