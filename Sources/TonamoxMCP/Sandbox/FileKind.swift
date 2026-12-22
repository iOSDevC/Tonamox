import Foundation

/// File types the tools accept, decided by magic bytes only; names and extensions are never trusted.
enum FileKind: String, Sendable, Equatable {
    case png, jpeg, heif, tiff, pdf, gguf

    var isImage: Bool { self != .pdf && self != .gguf }

    private static let pngMagic: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    private static let heifBrands: Set<String> = ["heic", "heix", "hevc", "hevx", "heim", "heis", "hevm", "hevs",
                                                   "mif1", "msf1"]

    static func sniff(_ bytes: Data) -> FileKind? {
        let head = [UInt8](bytes.prefix(16))
        if head.starts(with: pngMagic) { return .png }
        if head.starts(with: [0xFF, 0xD8, 0xFF]) { return .jpeg }
        if head.starts(with: [0x49, 0x49, 0x2A, 0x00]) || head.starts(with: [0x4D, 0x4D, 0x00, 0x2A]) { return .tiff }
        if head.starts(with: Array("%PDF-".utf8)) { return .pdf }
        if head.starts(with: Array("GGUF".utf8)) { return .gguf }
        if head.count >= 12, head[4..<8].elementsEqual("ftyp".utf8),
           let brand = String(bytes: head[8..<12], encoding: .ascii), heifBrands.contains(brand) {
            return .heif
        }
        return nil
    }

    /// Valid UTF-8 with no NUL byte: the only "text" `text_similarity` reads.
    static func plainText(_ bytes: Data) -> String? {
        guard !bytes.contains(0) else { return nil }
        return String(validating: bytes, as: UTF8.self)
    }

    /// PEM or OpenSSH private key armour: `-----BEGIN [RSA |EC |OPENSSH |ENCRYPTED ]PRIVATE KEY-----`.
    static func holdsPrivateKey(_ text: String) -> Bool {
        text.contains("PRIVATE KEY-----")
    }
}
