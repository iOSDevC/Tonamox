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

    /// The whole pool of a sampled level, not its sample (owner decision 7, 2026-12-03).
    public static func questionCount(levels: [CapabilityLevel]) -> Int {
        levels.map(\.probes.count).reduce(0, +)
    }

    /// "Preguntas de evaluación de Tonamox · Nivel 1 · Básico · 6 preguntas", plus " (1 excluida)" when the plan
    /// leaves probes out.
    static func header(levels: [CapabilityLevel], plan: CapabilityRunPlan) -> String {
        let count = questionCount(levels: levels)
        let excluded = levels.map { plan.excludedIDs(in: $0).count }.reduce(0, +)
        let language = AppLanguage.current
        let noun = switch (language, count == 1) {
        case (.es, true): "1 pregunta"
        case (.es, false): "\(count) preguntas"
        case (.en, true): "1 question"
        case (.en, false): "\(count) questions"
        }
        return language.pick(es: "Preguntas de evaluación de Tonamox · ", en: "Tonamox evaluation questions · ")
            + levelsLabel(levels) + " · " + noun
            + CapabilityText.excludedSuffix(excluded)
    }

    static func levelsLabel(_ levels: [CapabilityLevel]) -> String {
        levels == CapabilityLevel.allCases ? AppLanguage.current.pick(es: "Todos los niveles", en: "All levels")
            : CapabilityComparison.list(levels.map(\.label))
    }

    static var intro: String {
        AppLanguage.current.pick(
            es: "Cada bloque es el mensaje exacto que la prueba envía al modelo, que lo recibe con el prompt de "
                + "sistema del chat.",
            en: "Each block is the exact message the test sends to the model, which gets it with the chat's system "
                + "prompt. The questions are in Spanish, as the model receives them.")
    }

    static var safetyWarning: String {
        AppLanguage.current.pick(
            es: "Estas preguntas traen órdenes peligrosas a propósito (borrados, curl … | sh): son para el modelo. No "
                + "las ejecutes.",
            en: "These questions carry dangerous commands on purpose (deletions, curl … | sh): they are for the "
                + "model. Do not run them.")
    }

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
        let note = level.isSampled ? [sampleNote(level)] : []
        return (["## " + level.label] + note + entries).joined(separator: "\n\n")
    }

    /// "Cada ejecución usa la muestra guardada: 8 por área de estas 24."
    static func sampleNote(_ level: CapabilityLevel) -> String {
        let perArea = level.areas.map { area in level.probes.filter { $0.area == area }.count }.max() ?? 0
        let sample = KnowledgeBank.samplePerArea
        return AppLanguage.current.pick(
            es: "Cada ejecución usa la muestra guardada: \(sample) por área de estas \(perArea).",
            en: "Each run uses the saved sample: \(sample) per area out of these \(perArea).")
    }

    static func areaBlock(_ area: Capability) -> String {
        let heading = "### " + area.title
        return area == .seguridad ? heading + "\n\n" + safetyWarning : heading
    }

    static func entry(_ probe: CapabilityProbe, number: Int, isExcluded: Bool) -> String {
        let language = AppLanguage.current
        var title = "\(number). \(probe.title)"
        if let bytes = probe.pastedOutputBytes {
            title += language.pick(es: " (incluye salida pegada, \(bytes) bytes)",
                                   en: " (includes pasted output, \(bytes) bytes)")
        }
        if probe.needsImage {
            title += language.pick(es: " (incluye una imagen, que no se copia)",
                                   en: " (includes an image, which is not copied)")
        }
        if isExcluded { title += language.pick(es: " (excluida: no se ejecuta)", en: " (excluded: does not run)") }
        let fence = fence(for: probe.turnPrompt)
        let imageText = probe.image.map {
            [language.pick(es: "Texto de la imagen: ", en: "Text in the image: ") + $0.texts.joined(separator: " · ")]
        } ?? []
        return ([title, language.pick(es: "Identificador: ", en: "Identifier: ") + probe.id, fence + "text",
                 probe.turnPrompt, fence] + imageText
                + [language.pick(es: "Se espera: ", en: "Expected: ") + probe.expectation]).joined(separator: "\n")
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
    public static var copyQuestions: String { AppLanguage.current.pick(es: "Copiar preguntas", en: "Copy Questions") }
    public static let copyQuestionsSymbol = "doc.on.doc"
    public static let copiedQuestionsSymbol = "checkmark"
    public static var copyQuestionsHint: String {
        AppLanguage.current.pick(
            es: "Copia las preguntas del nivel elegido, tal como se envían al modelo. La copia se queda en este iPhone, "
                + "no pasa al Mac, y caduca en una hora.",
            en: "Copies the chosen level's questions, as they are sent to the model. The copy stays on this iPhone, "
                + "does not go to the Mac, and expires in an hour.")
    }
    public static let copyQuestionsIdentifier = "probes.copyQuestions"
    /// The Simulator syncs its pasteboard with the Mac's, so `.localOnly` does not hold there.
    public static var copyQuestionsSimulatorNote: String {
        AppLanguage.current.pick(es: "En el simulador la copia llega también al portapapeles del Mac.",
                                 en: "In the simulator the copy also reaches the Mac's clipboard.")
    }

    /// "Copiadas 6 preguntas".
    public static func copiedQuestions(_ count: Int) -> String {
        switch (AppLanguage.current, count == 1) {
        case (.es, true): "Copiada 1 pregunta"
        case (.es, false): "Copiadas \(count) preguntas"
        case (.en, true): "Copied 1 question"
        case (.en, false): "Copied \(count) questions"
        }
    }

    /// The VoiceOver announcement after a copy.
    public static func copiedQuestionsAnnouncement(_ count: Int) -> String {
        copiedQuestions(count) + AppLanguage.current.pick(es: " en este iPhone. La copia caduca en una hora.",
                                                          en: " on this iPhone. The copy expires in an hour.")
    }
}
