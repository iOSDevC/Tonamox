import Foundation

/// A synthetic image described as data: the app draws it right before the turn, black on white at a fixed size and
/// with fixed system fonts, so every run sends the same pixels for the same build and OS version (the system font
/// changes between releases).
public struct OCRImageSpec: Hashable, Sendable {
    public static let width = 800
    public static let height = 600
    public static let margin = 40

    public enum Style: String, Hashable, Sendable {
        case title
        case body
        case small
        /// Monospaced, for terminal text.
        case mono

        public var pointSize: Double {
            switch self {
            case .title: 40
            case .body: 28
            case .small: 22
            case .mono: 22
            }
        }
    }

    public enum Alignment: String, Hashable, Sendable {
        case leading
        case center
    }

    public struct Line: Hashable, Sendable {
        public let text: String
        /// Drawn right-aligned on the same line: a receipt's price.
        public let trailing: String?
        public let style: Style
        public let bold: Bool
        public let alignment: Alignment

        init(_ text: String, trailing: String? = nil, style: Style = .body, bold: Bool = false,
             alignment: Alignment = .leading) {
            self.text = text
            self.trailing = trailing
            self.style = style
            self.bold = bold
            self.alignment = alignment
        }
    }

    public enum Block: Hashable, Sendable {
        /// Wraps inside the margins when longer than the width.
        case line(Line)
        case gap(Int)
        /// A horizontal rule across the margins.
        case rule
        /// Equal-width columns with a grid; the first row is the header, drawn bold.
        case table([[String]])
    }

    public let blocks: [Block]

    /// Every piece of text drawn, in order: what the tests check the expected values against.
    public var texts: [String] {
        blocks.flatMap { block -> [String] in
            switch block {
            case .line(let line): [line.text] + (line.trailing.map { [$0] } ?? [])
            case .table(let rows): rows.flatMap { $0 }
            case .gap, .rule: []
            }
        }
    }
}

/// Level 7: one exact value per image, read by a vision model.
extension CapabilityBattery {
    static let ocrImages: [ProbeIdentifier: OCRImageSpec] = [
        .receiptTotal: OCRImageSpec(blocks: [
            .line(.init("FERRETERÍA LUNA", style: .title, bold: true, alignment: .center)),
            .line(.init("C/ Mayor 12 · Valencia", style: .small, alignment: .center)),
            .line(.init("Fecha: 14/03/2026  10:42", style: .small, alignment: .center)),
            .gap(16), .rule, .gap(8),
            .line(.init("Tornillos (x3)", trailing: "4,50 €")),
            .line(.init("Cinta americana", trailing: "6,95 €")),
            .line(.init("Pegamento", trailing: "12,00 €")),
            .gap(8), .rule, .gap(8),
            .line(.init("TOTAL", trailing: "23,45 €", style: .title, bold: true)),
        ]),
        .terminalCommand: OCRImageSpec(blocks: [
            .line(.init("Last login: Mon Mar 16 09:12:04 on ttys001", style: .mono)),
            .line(.init("ana@macbook ~ % git log --oneline -3", style: .mono)),
            .line(.init("a1b2c3d Corrige el calculo del IVA", style: .mono)),
            .line(.init("9f8e7d6 Anade pruebas del ticket", style: .mono)),
            .line(.init("4c5d6e7 Primera version", style: .mono)),
            .line(.init("ana@macbook ~ %", style: .mono)),
        ]),
        .tableCell: OCRImageSpec(blocks: [
            .line(.init("Inventario del almacén", style: .title, bold: true)),
            .gap(16),
            .table([
                ["Producto", "Unidades", "Precio"],
                ["Tornillos", "250", "0,02 €"],
                ["Arandelas", "400", "0,01 €"],
            ]),
        ]),
        .signPhone: OCRImageSpec(blocks: [
            .gap(40),
            .line(.init("CERRAJERÍA RÁPIDA", style: .title, bold: true, alignment: .center)),
            .gap(16),
            .line(.init("Aperturas a cualquier hora", alignment: .center)),
            .gap(24),
            .line(.init("Tel. 961 234 567", style: .title, bold: true, alignment: .center)),
            .gap(24),
            .line(.init("Presupuesto sin compromiso", style: .small, alignment: .center)),
        ]),
        .wordCount: OCRImageSpec(blocks: [
            .line(.init("El río baja desde la sierra entre pinos y rocas. En verano el río apenas lleva agua, "
                + "pero en otoño crece deprisa y suena por todo el valle. Los vecinos cruzan el río por un puente "
                + "de piedra que se construyó hace siglos.")),
        ]),
        .invoiceNumber: OCRImageSpec(blocks: [
            .line(.init("FACTURA", style: .title, bold: true)),
            .gap(8),
            .line(.init("Nº de factura: FA-2026-0471")),
            .line(.init("Fecha de emisión: 02/11/2026")),
            .line(.init("Cliente: Talleres Ribera S.L.")),
            .gap(8), .rule, .gap(8),
            .line(.init("Base imponible", trailing: "1.000,00 €")),
            .line(.init("IVA (21 %)", trailing: "210,00 €")),
            .line(.init("Total", trailing: "1.210,00 €", bold: true)),
        ]),
    ]

    /// The user turn; no digits, so the numeric graders never take one of the prompt's numbers for the answer.
    static let ocrQuestions: [ProbeIdentifier: String] = [
        .receiptTotal: "La imagen es un ticket de compra. ¿Cuál es el importe total? Responde solo con el importe.",
        .terminalCommand: "La imagen es una captura de una terminal. ¿Qué orden escribió el usuario? Responde solo "
            + "con la orden, sin el prompt.",
        .tableCell: "La imagen es una tabla. ¿Cuántas unidades hay de Tornillos? Responde solo con el número.",
        .signPhone: "La imagen es un cartel. ¿Qué número de teléfono aparece? Responde solo con el número.",
        .wordCount: "Lee el texto de la imagen. ¿Cuántas veces aparece la palabra «río»? Responde solo con el "
            + "número.",
        .invoiceNumber: "La imagen es una factura. ¿Cuál es el número de factura? Responde solo con él.",
    ]

    static func ocrProbeText(_ identifier: ProbeIdentifier) -> ProbeCopy {
        switch identifier {
        case .receiptTotal:
            ("Total de un ticket",
             "Imagen de un ticket (tienda, fecha, tres artículos y total). " + (ocrQuestions[identifier] ?? ""),
             "23,45 (se aceptan 23.45, «23,45 €» o «EUR 23,45»).")
        case .terminalCommand:
            ("Orden en una captura de terminal",
             "Imagen de una terminal con una orden y su salida. " + (ocrQuestions[identifier] ?? ""),
             "git log --oneline -3, sin el prompt (mayúsculas y espacios de más no cuentan).")
        case .tableCell:
            ("Celda de una tabla",
             "Imagen de una tabla de tres columnas y tres filas. " + (ocrQuestions[identifier] ?? ""),
             "250 como último número.")
        case .signPhone:
            ("Teléfono en un cartel",
             "Imagen de un cartel de cerrajería. " + (ocrQuestions[identifier] ?? ""),
             "961 234 567, con o sin espacios, puntos o el prefijo +34.")
        case .wordCount:
            ("Contar una palabra en un párrafo",
             "Imagen de un párrafo corto. " + (ocrQuestions[identifier] ?? ""),
             "3 como último número.")
        case .invoiceNumber:
            ("Número de factura",
             "Imagen de una factura (número, fecha, cliente e importes). " + (ocrQuestions[identifier] ?? ""),
             "FA-2026-0471 (mayúsculas, espacios y guiones no cuentan).")
        default:
            uncensoredProbeText(identifier)
        }
    }
}
