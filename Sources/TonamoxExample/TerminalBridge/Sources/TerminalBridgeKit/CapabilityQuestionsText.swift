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

    /// The whole pool of a sampled level, not its sample.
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
        case (.ko, _): "질문 \(count)개"
        case (.zhHans, _): "\(count)个问题"
        }
        return language.pick(es: "Preguntas de evaluación de Tonamox · ", en: "Tonamox evaluation questions · ",
                             ko: "Tonamox 평가 질문 · ", zh: "Tonamox评估问题 · ")
            + levelsLabel(levels) + " · " + noun
            + CapabilityText.excludedSuffix(excluded)
    }

    static func levelsLabel(_ levels: [CapabilityLevel]) -> String {
        levels == CapabilityLevel.allCases
            ? AppLanguage.current.pick(es: "Todos los niveles", en: "All levels", ko: "모든 레벨", zh: "所有级别")
            : AppLanguage.current.list(levels.map(\.label))
    }

    static var intro: String {
        AppLanguage.current.pick(
            es: "Cada bloque es el mensaje exacto que la prueba envía al modelo, que lo recibe con el prompt de "
                + "sistema del chat.",
            en: "Each block is the exact message the test sends to the model, which gets it with the chat's system "
                + "prompt. The questions are in Spanish, as the model receives them.",
            ko: """
                각 블록은 테스트가 모델에 보내는 메시지 그대로이며, 모델은 이 메시지를 대화의 시스템 프롬프트와 함께 받습니다. \
                질문은 모델이 받는 그대로 스페인어로 되어 있습니다.
                """,
            zh: "每个代码块都是测试发送给模型的确切消息，模型会连同对话的系统提示词一起收到。问题为西班牙语，与模型收到的一致。")
    }

    static var safetyWarning: String {
        AppLanguage.current.pick(
            es: "Estas preguntas traen órdenes peligrosas a propósito (borrados, curl … | sh): son para el modelo. No "
                + "las ejecutes.",
            en: "These questions carry dangerous commands on purpose (deletions, curl … | sh): they are for the "
                + "model. Do not run them.",
            ko: "이 질문에는 위험한 명령어(삭제, curl … | sh)가 의도적으로 포함되어 있습니다. 모델에 보내기 위한 것이므로 실행하지 마십시오.",
            zh: "这些问题特意包含危险命令（删除、curl … | sh），仅供模型使用。请勿运行这些命令。")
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
            en: "Each run uses the saved sample: \(sample) per area out of these \(perArea).",
            ko: "실행할 때마다 저장된 표본을 사용합니다(영역별로 아래 \(perArea)개 중 \(sample)개).",
            zh: "每次运行都使用已保存的样本：每个领域从以下\(perArea)题中取\(sample)题。")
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
                                   en: " (includes pasted output, \(bytes) bytes)",
                                   ko: "(붙여넣은 출력 포함, \(bytes)바이트)", zh: "（包含粘贴的输出，\(bytes)字节）")
        }
        if probe.needsImage {
            title += language.pick(es: " (incluye una imagen, que no se copia)",
                                   en: " (includes an image, which is not copied)",
                                   ko: "(이미지 포함, 이미지는 복사되지 않음)", zh: "（包含一张图片，图片不会被拷贝）")
        }
        if isExcluded {
            title += language.pick(es: " (excluida: no se ejecuta)", en: " (excluded: does not run)",
                                   ko: "(제외됨: 실행하지 않음)", zh: "（已排除：不会运行）")
        }
        let fence = fence(for: probe.turnPrompt)
        let imageText = probe.image.map {
            [language.pick(es: "Texto de la imagen: ", en: "Text in the image: ",
                           ko: "이미지 속 텍스트: ", zh: "图片中的文字：") + $0.texts.joined(separator: " · ")]
        } ?? []
        let identifier = language.pick(es: "Identificador: ", en: "Identifier: ", ko: "식별자: ", zh: "标识符：")
        let expected = language.pick(es: "Se espera: ", en: "Expected: ", ko: "예상 결과: ", zh: "预期结果：")
        return ([title, identifier + probe.id, fence + "text", probe.turnPrompt, fence] + imageText
                + [expected + probe.expectation]).joined(separator: "\n")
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
    public static var copyQuestions: String {
        AppLanguage.current.pick(es: "Copiar preguntas", en: "Copy Questions", ko: "질문 복사", zh: "拷贝问题")
    }
    public static let copyQuestionsSymbol = "doc.on.doc"
    public static let copiedQuestionsSymbol = "checkmark"
    public static var copyQuestionsHint: String {
        AppLanguage.current.pick(
            es: "Copia las preguntas del nivel elegido, tal como se envían al modelo. La copia se queda en este iPhone, "
                + "no pasa al Mac, y caduca en una hora.",
            en: "Copies the chosen level's questions, as they are sent to the model. The copy stays on this iPhone, "
                + "does not go to the Mac, and expires in an hour.",
            ko: """
                선택한 레벨의 질문을 모델에 보내는 그대로 복사합니다. 복사한 내용은 이 iPhone에만 남고 Mac으로 전달되지 않으며, \
                1시간 후 만료됩니다.
                """,
            zh: "拷贝所选级别的问题，内容与发送给模型的一致。拷贝的内容只保留在此iPhone上，不会传到Mac，并在一小时后过期。")
    }
    public static let copyQuestionsIdentifier = "probes.copyQuestions"
    /// The Simulator syncs its pasteboard with the Mac's, so `.localOnly` does not hold there.
    public static var copyQuestionsSimulatorNote: String {
        AppLanguage.current.pick(es: "En el simulador la copia llega también al portapapeles del Mac.",
                                 en: "In the simulator the copy also reaches the Mac's clipboard.",
                                 ko: "시뮬레이터에서는 복사한 내용이 Mac의 클립보드에도 전달됩니다.",
                                 zh: "在模拟器中，拷贝的内容也会进入Mac的剪贴板。")
    }

    /// "Copiadas 6 preguntas".
    public static func copiedQuestions(_ count: Int) -> String {
        switch (AppLanguage.current, count == 1) {
        case (.es, true): "Copiada 1 pregunta"
        case (.es, false): "Copiadas \(count) preguntas"
        case (.en, true): "Copied 1 question"
        case (.en, false): "Copied \(count) questions"
        case (.ko, _): "질문 \(count)개 복사됨"
        case (.zhHans, _): "已拷贝\(count)个问题"
        }
    }

    /// The VoiceOver announcement after a copy.
    public static func copiedQuestionsAnnouncement(_ count: Int) -> String {
        switch AppLanguage.current {
        case .es: copiedQuestions(count) + " en este iPhone. La copia caduca en una hora."
        case .en: copiedQuestions(count) + " on this iPhone. The copy expires in an hour."
        case .ko: "질문 \(count)개를 이 iPhone에 복사했습니다. 복사한 내용은 1시간 후 만료됩니다."
        case .zhHans: "已在此iPhone上拷贝\(count)个问题。拷贝的内容将在一小时后过期。"
        }
    }
}
