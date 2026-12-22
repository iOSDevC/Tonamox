import CoreGraphics
import CoreText
import Foundation
import ImageIO
import NaturalLanguage
import UniformTypeIdentifiers
@testable import TonamoxMCP

/// A temporary root under a directory whose name has a space, with helpers to fill it. Removed on deinit.
final class FixtureRoot {
    let parent: URL
    let url: URL

    init() throws {
        parent = FileManager.default.temporaryDirectory
            .appending(path: "tonamox mcp \(UUID().uuidString)", directoryHint: .isDirectory)
        url = parent.appending(path: "root dir", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    var path: String { url.path(percentEncoded: false) }

    func sandbox(limits: BatchLimits = .standard) throws -> FileSandbox {
        try FileSandbox(root: path, homeDirectory: parent.appending(path: "home").path(percentEncoded: false))
    }

    @discardableResult
    func write(_ relative: String, _ bytes: Data) throws -> URL {
        let file = url.appending(path: relative)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: file)
        return file
    }

    func makeDirectory(_ relative: String) throws {
        try FileManager.default.createDirectory(at: url.appending(path: relative), withIntermediateDirectories: true)
    }

    func symlink(_ relative: String, to destination: String) throws {
        try FileManager.default.createSymbolicLink(atPath: url.appending(path: relative).path(percentEncoded: false),
                                                   withDestinationPath: destination)
    }

    func hardLink(_ relative: String, to existing: String) throws {
        try FileManager.default.linkItem(at: url.appending(path: existing), to: url.appending(path: relative))
    }

    /// A FIFO at an absolute path (inside or outside the root).
    static func makeFIFO(at absolute: String) throws {
        guard mkfifo(absolute, 0o600) == 0 else { throw POSIXError(.EEXIST) }
    }

    deinit {
        try? FileManager.default.removeItem(at: parent)
    }
}

/// Images, PDFs and GGUF headers built in the test, so nothing is downloaded.
enum Fixtures {
    static func textImage(_ lines: [String], width: Int = 1_000, height: Int = 300) -> CGImage? {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for (index, line) in lines.enumerated() {
            draw(line, row: index, height: height, in: context)
        }
        return context.makeImage()
    }

    private static func draw(_ text: String, row: Int, height: Int, in context: CGContext) {
        draw(text, baseline: CGFloat(height - 90 - row * 90), in: context)
    }

    private static func draw(_ text: String, baseline: CGFloat, in context: CGContext) {
        let font = CTFontCreateWithName("Helvetica" as CFString, 56, nil)
        let attributes: [CFString: Any] = [kCTFontAttributeName: font,
                                           kCTForegroundColorAttributeName: CGColor(red: 0, green: 0, blue: 0, alpha: 1)]
        guard let attributed = CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary) else { return }
        context.textPosition = CGPoint(x: 30, y: baseline)
        CTLineDraw(CTLineCreateWithAttributedString(attributed), context)
    }

    static func png(_ lines: [String]) -> Data {
        guard let image = textImage(lines) else { return Data() }
        return encode(image, type: .png)
    }

    static func encode(_ image: CGImage, type: UTType) -> Data {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil) else {
            return Data()
        }
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
        return output as Data
    }

    /// One page per entry, US Letter, text drawn with CoreText.
    static func pdf(_ pages: [String]) -> Data {
        let output = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let consumer = CGDataConsumer(data: output),
              let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return Data() }
        for text in pages {
            drawPage(text, in: context, box: box)
        }
        context.closePDF()
        return output as Data
    }

    private static func drawPage(_ text: String, in context: CGContext, box: CGRect) {
        context.beginPDFPage(nil)
        draw(text, baseline: box.height - 120, in: context)
        context.endPDFPage()
    }

    /// A hand-written one-page PDF with an arbitrary MediaBox and a valid xref table.
    static func pdf(mediaBoxSide side: Int) -> Data {
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 \(side) \(side)] /Contents 4 0 R >>",
            "<< /Length 0 >>\nstream\n\nendstream",
        ]
        return handWrittenPDF(objects)
    }

    /// A one-page 200 x 100 pt PDF with `/Rotate rotation` and a black 20 pt square in the content's top-left corner.
    static func rotatedPDF(rotation: Int) -> Data {
        let content = "0 g 0 80 20 20 re f"
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 100] /Rotate \(rotation) /Contents 4 0 R >>",
            "<< /Length \(content.utf8.count) >>\nstream\n\(content)\nendstream",
        ]
        return handWrittenPDF(objects)
    }

    private static func handWrittenPDF(_ objects: [String]) -> Data {
        var body = "%PDF-1.4\n"
        var offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(body.utf8.count)
            body += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }
        let xref = body.utf8.count
        body += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        body += offsets.map { String(format: "%010d 00000 n \n", $0) }.joined()
        body += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        return Data(body.utf8)
    }

    /// One blank page, encrypted with `userPassword` (empty: opens without one) and an owner password.
    static func encryptedPDF(userPassword: String) -> Data {
        let output = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 200, height: 200)
        let info: [CFString: Any] = [kCGPDFContextUserPassword: userPassword, kCGPDFContextOwnerPassword: "owner pw"]
        guard let consumer = CGDataConsumer(data: output),
              let context = CGContext(consumer: consumer, mediaBox: &box, info as CFDictionary) else { return Data() }
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()
        return output as Data
    }

    /// An all-black RGB PNG of `side` x `side` pixels whose zlib stream is hand-encoded with fixed-Huffman
    /// matches (length 258, distance 1), so a 20,000-pixel side costs about 7.5 MB and no compression run.
    /// ImageIO reports the size of such a file only when the stream holds every row.
    static func blackPNG(side: Int) -> Data {
        let rawCount = (1 + 3 * side) * side
        var header = Data()
        header.append(bigEndian: UInt32(side))
        header.append(bigEndian: UInt32(side))
        header.append(contentsOf: [8, 2, 0, 0, 0])
        var bytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        bytes.append(chunk: "IHDR", header)
        bytes.append(chunk: "IDAT", ZerosDeflate.zlibStream(count: rawCount))
        bytes.append(chunk: "IEND", Data())
        return bytes
    }

    /// GGUF v3 with string metadata only and no tensors.
    static func gguf(metadata: [(String, String)]) -> Data {
        var bytes = Data("GGUF".utf8)
        bytes.append(littleEndian: UInt32(3))
        bytes.append(littleEndian: UInt64(0))
        bytes.append(littleEndian: UInt64(metadata.count))
        for (key, value) in metadata {
            bytes.append(ggufStringEntry: key, value)
        }
        return bytes
    }

    /// One part of a split as llama.cpp writes it: a tokenizer-sized key first, then uint16 `split.no`, uint16
    /// `split.count`, int32 `split.tensors.count` and one-float tensors, padded with zeros to `size`.
    static func ggufPart(_ index: Int, of count: Int, tensors names: [String], total: Int,
                         architecture: String = "qwen4exp", vocabularyBytes: Int = 0, size: Int = 0) -> Data {
        var bytes = Data("GGUF".utf8)
        bytes.append(littleEndian: UInt32(3))
        bytes.append(littleEndian: UInt64(names.count))
        bytes.append(littleEndian: UInt64(index == 0 ? 5 : 3))
        if index == 0 {
            bytes.append(ggufStringEntry: "general.architecture", architecture)
            bytes.append(ggufStringEntry: "tokenizer.filler", String(repeating: "x", count: vocabularyBytes))
        }
        bytes.append(ggufString: "split.no")
        bytes.append(littleEndian: UInt32(2))
        bytes.append(littleEndian: UInt16(index))
        bytes.append(ggufString: "split.count")
        bytes.append(littleEndian: UInt32(2))
        bytes.append(littleEndian: UInt16(count))
        bytes.append(ggufString: "split.tensors.count")
        bytes.append(littleEndian: UInt32(5))
        bytes.append(littleEndian: Int32(total))
        var offset: UInt64 = 0
        for name in names {
            bytes.append(ggufTensor: name, offset: offset)
            offset += 32
        }
        bytes.append(Data(count: max(0, size - bytes.count)))
        return bytes
    }
}

extension Data {
    mutating func append<Value: FixedWidthInteger>(bigEndian value: Value) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }

    mutating func append<Value: FixedWidthInteger>(littleEndian value: Value) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }

    /// Key, type 8 (string), value.
    mutating func append(ggufStringEntry key: String, _ value: String) {
        append(ggufString: key)
        append(littleEndian: UInt32(8))
        append(ggufString: value)
    }

    /// One float: name, one dimension of one element, type 0 (F32), offset.
    mutating func append(ggufTensor name: String, offset: UInt64) {
        append(ggufString: name)
        append(littleEndian: UInt32(1))
        append(littleEndian: UInt64(1))
        append(littleEndian: UInt32(0))
        append(littleEndian: offset)
    }

    mutating func append(ggufString text: String) {
        append(littleEndian: UInt64(text.utf8.count))
        append(contentsOf: Array(text.utf8))
    }

    mutating func append(chunk type: String, _ payload: Data) {
        append(bigEndian: UInt32(payload.count))
        let typed = Data(type.utf8) + payload
        append(typed)
        append(bigEndian: CRC32.checksum(typed))
    }
}

/// zlib stream of `count` zero bytes: one literal, then 258-byte matches at distance 1.
enum ZerosDeflate {
    private static let literalZero = (code: UInt32(0x30), length: 8)
    private static let length258 = (code: UInt32(0xC5), length: 8)
    private static let distanceOne = (code: UInt32(0), length: 5)
    private static let endOfBlock = (code: UInt32(0), length: 7)

    static func zlibStream(count: Int) -> Data {
        var head = BitWriter()
        head.bits(1, 1)
        head.bits(1, 2)
        head.huffman(literalZero)
        head.huffman(length258)
        head.huffman(distanceOne)
        // 3 + 8 + 13 bits end on a byte boundary, and 8 matches are exactly 13 bytes, so one unit repeats.
        var unit = BitWriter()
        (0..<8).forEach { _ in
            unit.huffman(length258)
            unit.huffman(distanceOne)
        }
        var remaining = count - 1 - 258
        let units = remaining / (258 * 8)
        remaining -= units * 258 * 8
        var tail = BitWriter()
        while remaining >= 258 {
            tail.huffman(length258)
            tail.huffman(distanceOne)
            remaining -= 258
        }
        (0..<remaining).forEach { _ in tail.huffman(literalZero) }
        tail.huffman(endOfBlock)
        tail.flush()
        var stream = Data([0x78, 0x01])
        stream.append(head.output)
        stream.append(contentsOf: repeatElement(unit.output, count: units).joined())
        stream.append(tail.output)
        stream.append(bigEndian: UInt32(count % 65_521) << 16 | 1)
        return stream
    }

    private struct BitWriter {
        var output = Data()
        private var accumulator: UInt32 = 0
        private var pending = 0

        mutating func bits(_ value: UInt32, _ count: Int) {
            accumulator |= value << UInt32(pending)
            pending += count
            while pending >= 8 {
                output.append(lowByte)
                accumulator >>= 8
                pending -= 8
            }
        }

        private var lowByte: UInt8 { UInt8(truncatingIfNeeded: accumulator) }

        /// Huffman codes are packed most significant bit first.
        mutating func huffman(_ symbol: (code: UInt32, length: Int)) {
            let reversed = (0..<symbol.length).reduce(UInt32(0)) { ($0 << 1) | ((symbol.code >> UInt32($1)) & 1) }
            bits(reversed, symbol.length)
        }

        mutating func flush() {
            if pending > 0 { output.append(lowByte) }
            accumulator = 0
            pending = 0
        }
    }
}

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { index in
        (0..<8).reduce(UInt32(index)) { crc, _ in crc & 1 == 1 ? 0xEDB8_8320 ^ (crc >> 1) : crc >> 1 }
    }

    static func checksum(_ bytes: Data) -> UInt32 {
        let lookup = table
        return ~bytes.withUnsafeBytes { raw in
            raw.reduce(UInt32.max) { crc, byte in lookup[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
        }
    }
}

/// Returns fixed text after an optional delay; can ignore cancellation by blocking the thread.
struct ScriptedReader: PageReader {
    var text = "scripted text"
    var delay: Duration = .zero
    var blocksThread = false

    func read(_ image: CGImage, options: PageReadOptions) async throws -> PageText {
        if blocksThread {
            usleep(UInt32(delay.components.seconds * 1_000_000 + delay.components.attoseconds / 1_000_000_000_000))
        } else if delay > .zero {
            try? await Task.sleep(for: delay)
        }
        return PageText(text: text, mode: "scripted")
    }
}

/// Distance = 1 - shared lowercase words / query words; deterministic stand-in for the OS embedding.
struct WordOverlapDistance: SentenceDistance {
    var available = true

    func isAvailable(_ language: NLLanguage) -> Bool { available }

    func distance(_ query: String, _ candidate: String, language: NLLanguage) -> Double? {
        let wanted = Set(query.lowercased().split(separator: " "))
        let present = Set(candidate.lowercased().split(separator: " "))
        guard !wanted.isEmpty else { return 1 }
        return 1 - Double(wanted.intersection(present).count) / Double(wanted.count)
    }
}

extension ToolCallResult {
    /// The status line's JSON object.
    var status: JSONValue? {
        guard let line = text.split(separator: "\n").last(where: { $0.hasPrefix("Status: ") }) else { return nil }
        return try? JSONWire.decode(Data(line.dropFirst("Status: ".count).utf8))
    }
}
