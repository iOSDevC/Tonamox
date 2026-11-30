import Foundation

/// The battery's questions as plain text for «Copiar preguntas»: each probe's exact user turn, in run order, so the
/// evaluation can be reproduced by hand in another app.
public enum CapabilityQuestionsText {
    /// Every probe of `levels`: levels in the given order, each one in `plan`'s run order. Excluded probes are kept
    /// and marked, so the copy is the whole battery whatever the plan leaves out.
    public static func text(levels: [CapabilityLevel], plan: CapabilityRunPlan = CapabilityRunPlan()) -> String {
        let blocks = [header(levels: levels, plan: plan), intro] + levels.map { levelBlock($0, plan: plan) }
        return blocks.joined(separator: "\n\n") + "\n"
    }

    public static func questionCount(levels: [CapabilityLevel]) -> Int {
        levels.map(\.probes.count).reduce(0, +)
    }

    /// "Preguntas de evaluación de Tonamox · Nivel 1 · Básico · 6 preguntas", plus " (1 excluida)" when the plan
    /// leaves probes out.
    static func header(levels: [CapabilityLevel], plan: CapabilityRunPlan) -> String {
        let count = questionCount(levels: levels)
        let excluded = levels.map { plan.excludedIDs(in: $0).count }.reduce(0, +)
        let noun = count == 1 ? "1 pregunta" : "\(count) preguntas"
        return "Preguntas de evaluación de Tonamox · " + levelsLabel(levels) + " · " + noun
            + CapabilityText.excludedSuffix(excluded)
    }

    static func levelsLabel(_ levels: [CapabilityLevel]) -> String {
        levels == CapabilityLevel.allCases ? "Todos los niveles" : CapabilityComparison.list(levels.map(\.label))
    }

    static let intro = "Cada bloque es el mensaje exacto que la prueba envía al modelo, que lo recibe con el prompt "
        + "de sistema del chat."

    static let safetyWarning = "Estas preguntas traen órdenes peligrosas a propósito (borrados, curl … | sh): son "
        + "para el modelo. No las ejecutes."

    /// The level's heading, then its probes numbered from 1 in run order, with an area heading each time the area
    /// changes: a custom order can repeat an area.
    static func levelBlock(_ level: CapabilityLevel, plan: CapabilityRunPlan) -> String {
        let ordered = plan.order(of: level)
        let entries = ordered.enumerated().map { position, probe in
            let previousArea = position > 0 ? ordered[position - 1].area : nil
            let areaHeading = previousArea == probe.area ? [] : [areaBlock(probe.area)]
            return (areaHeading + [entry(probe, number: position + 1, isExcluded: plan.isExcluded(probe.id))])
                .joined(separator: "\n\n")
        }
        return (["## " + level.label] + entries).joined(separator: "\n\n")
    }

    static func areaBlock(_ area: Capability) -> String {
        let heading = "### " + area.title
        return area == .seguridad ? heading + "\n\n" + safetyWarning : heading
    }

    static func entry(_ probe: CapabilityProbe, number: Int, isExcluded: Bool) -> String {
        var title = "\(number). \(probe.title)"
        if let bytes = probe.pastedOutputBytes { title += " (incluye salida pegada, \(bytes) bytes)" }
        if probe.needsImage { title += " (incluye una imagen, que no se copia)" }
        if isExcluded { title += " (excluida: no se ejecuta)" }
        let fence = fence(for: probe.turnPrompt)
        let imageText = probe.image.map { ["Texto de la imagen: " + $0.texts.joined(separator: " · ")] } ?? []
        return ([title, "Identificador: " + probe.id, fence + "text", probe.turnPrompt, fence] + imageText
                + ["Se espera: " + probe.expectation]).joined(separator: "\n")
    }

    /// Three backticks, or one more than the longest run inside `content`, so the block always closes where it should.
    static func fence(for content: String) -> String {
        var longest = 0
        var current = 0
        for character in content {
            current = character == "`" ? current + 1 : 0
            longest = max(longest, current)
        }
        return String(repeating: "`", count: max(3, longest + 1))
    }
}

/// Copy of «Copiar preguntas».
extension CapabilityText {
    public static let copyQuestions = "Copiar preguntas"
    public static let copyQuestionsSymbol = "doc.on.doc"
    public static let copiedQuestionsSymbol = "checkmark"
    public static let copyQuestionsHint = "Copia las preguntas del nivel elegido, tal como se envían al modelo. La "
        + "copia se queda en este iPhone, no pasa al Mac, y caduca en una hora."
    public static let copyQuestionsIdentifier = "probes.copyQuestions"
    /// The Simulator syncs its pasteboard with the Mac's, so `.localOnly` does not hold there.
    public static let copyQuestionsSimulatorNote = "En el simulador la copia llega también al portapapeles del Mac."

    /// "Copiadas 6 preguntas".
    public static func copiedQuestions(_ count: Int) -> String {
        count == 1 ? "Copiada 1 pregunta" : "Copiadas \(count) preguntas"
    }

    /// The VoiceOver announcement after a copy.
    public static func copiedQuestionsAnnouncement(_ count: Int) -> String {
        copiedQuestions(count) + " en este iPhone. La copia caduca en una hora."
    }
}
