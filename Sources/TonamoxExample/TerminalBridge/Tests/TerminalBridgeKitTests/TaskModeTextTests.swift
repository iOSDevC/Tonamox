import Foundation
import Testing
@testable import TerminalBridgeKit

private func english<T>(_ body: () throws -> T) rethrows -> T {
    try AppLanguage.$override.withValue(.en, operation: body)
}

private func spanish<T>(_ body: () throws -> T) rethrows -> T {
    try AppLanguage.$override.withValue(.es, operation: body)
}

private func expect(_ text: () -> String, es: String, en: String,
                    sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(spanish(text) == es, sourceLocation: sourceLocation)
    #expect(english(text) == en, sourceLocation: sourceLocation)
}

@Suite struct TaskChipTextTests {
    @Test func engineChipNamesTheEngineItsPlaceAndTheCache() {
        expect({ TaskModeText.engineChip(name: "GGUF", placement: .device) },
               es: "GGUF · iPhone", en: "GGUF · iPhone")
        expect({ TaskModeText.engineChip(name: "Claude", placement: .cloud, fromCache: true) },
               es: "Claude · Nube · de la caché", en: "Claude · Cloud · from cache")
        expect({ TaskModeText.engineAccessibilityLabel(name: "Claude", placement: .cloud, fromCache: true) },
               es: "Paso hecho con Claude, en la nube, respuesta de la caché",
               en: "Step done with Claude, in the cloud, answer from cache")
        expect({ TaskModeText.engineAccessibilityLabel(name: "GGUF", placement: .device) },
               es: "Paso hecho con GGUF, en este iPhone", en: "Step done with GGUF, on this iPhone")
    }

    @Test(arguments: [
        (TaskEntryOrigin.user, "Tú", "You"),
        (.localEngine("MLX"), "Motor local: MLX", "Local engine: MLX"),
        (.remoteEngine(provider: "Claude", model: "m"), "Motor remoto: Claude, m", "Remote engine: Claude, m"),
        (.tool("documents"), "Documentos", "Documents"),
        (.tool("recall"), "Conversaciones guardadas", "Saved conversations"),
        (.tool("webSearch"), "Búsqueda web", "Web search"),
        (.tool("pastedOutput"), "Salida de terminal pegada", "Pasted terminal output"),
        (.tool("other"), "Herramienta: other", "Tool: other"),
        (.web("https://example.test/a?q=b"), "Web: example.test", "Web: example.test"),
        (.web("Fuente"), "Web: Fuente", "Web: Fuente"),
    ])
    func originChip(_ producer: TaskEntryOrigin, es: String, en: String) {
        expect({ TaskModeText.originChip(producer, isUntrusted: false, isPrivate: false) }, es: es, en: en)
    }

    @Test func aLocalOutputCarriesItsLabels() {
        expect({ TaskModeText.originChip(.localEngine("MLX"), isUntrusted: true, isPrivate: false) },
               es: "Motor local: MLX · no fiable", en: "Local engine: MLX · untrusted")
        expect({ TaskModeText.originChip(.localEngine("MLX"), isUntrusted: false, isPrivate: true) },
               es: "Motor local: MLX · privado", en: "Local engine: MLX · private")
    }

    @Test func namesFromOutsideCannotAddLinesFieldsOrDirectionMarks() {
        let hostile = TaskEntryOrigin.tool("a\nb\u{202E}c · nada sustituido")
        #expect(spanish { TaskModeText.originChip(hostile, isUntrusted: true, isPrivate: false) }
            == "Herramienta: a bc nada sustituido · no fiable")
        let long = spanish { TaskModeText.shown(String(repeating: "x", count: 500)) }
        #expect(long.count == OfflineAttachmentText.maxAltScalars + 1)
        expect({ TaskModeText.shown("\u{202E}\n") }, es: "sin nombre", en: "unnamed")
        #expect(spanish { TaskModeText.originName(.web("https://safe.test@evil.test/safe.test")) }
            == "Web: evil.test")
    }

    @Test func aLongHostKeepsItsEnd() {
        let labels = Array(repeating: "login", count: 20).joined(separator: ".")
        let shown = spanish { TaskModeText.originName(.web("https://docs.example.com.\(labels).evil.test/a")) }
        #expect(shown.hasPrefix("Web: …") && shown.hasSuffix(".login.evil.test"))
        #expect(!shown.contains("example.com"))
        #expect(shown.count == "Web: …".count + OfflineAttachmentText.maxAltScalars)
    }
}

@Suite struct TaskSpendTextTests {
    @Test func stepUsageShowsTokensAndCost() {
        expect({ TaskModeText.stepUsage(inputTokens: 12_000, outputTokens: 1, cost: .known(Decimal(42) / 10_000)) },
               es: "12.000 tokens de entrada · 1 token de salida · 0,0042 $",
               en: "12,000 tokens in · 1 token out · $0.0042")
    }

    @Test func unreportedFiguresAreNeverZero() {
        expect({ TaskModeText.stepUsage(inputTokens: nil, outputTokens: nil, cost: .unknown) },
               es: "tokens no informados · coste desconocido", en: "tokens not reported · unknown cost")
        expect({ TaskModeText.stepUsage(inputTokens: nil, outputTokens: 5, cost: .onDevice) },
               es: "5 tokens de salida · en el iPhone, sin coste", en: "5 tokens out · on the iPhone, no cost")
        expect({ TaskModeText.stepUsage(inputTokens: 5, outputTokens: nil, cost: .cached) },
               es: "5 tokens de entrada · de la caché, sin coste", en: "5 tokens in · from cache, no cost")
    }

    private func spend(_ calls: Int, cached: Int = 0, unknown: Int = 0, usd: Decimal = 0) -> () -> String {
        { TaskModeText.spend(TaskSpendFigures(callCount: calls, cachedCount: cached, unknownCostCount: unknown,
                                              knownCostUSD: usd)) }
    }

    @Test func spendIsExactOnlyWhenEveryCostIsKnown() {
        let cost = Decimal(5) / 100
        expect(spend(2, usd: cost), es: "2 llamadas remotas · 0,05 $", en: "2 remote calls · $0.05")
        expect(spend(3, unknown: 1, usd: cost),
               es: "3 llamadas remotas · al menos 0,05 $ (1 sin coste conocido)",
               en: "3 remote calls · at least $0.05 (1 with unknown cost)")
        expect(spend(1, unknown: 1), es: "1 llamada remota · coste desconocido", en: "1 remote call · unknown cost")
    }

    @Test func cachedCallsAreShownAsFree() {
        expect(spend(1, cached: 1), es: "1 llamada remota · 1 de la caché, sin coste",
               en: "1 remote call · 1 from cache, no cost")
        expect(spend(3, cached: 1, unknown: 2),
               es: "3 llamadas remotas · coste desconocido · 1 de la caché, sin coste",
               en: "3 remote calls · unknown cost · 1 from cache, no cost")
        expect(spend(0), es: "Sin llamadas remotas contabilizadas", en: "No remote calls counted")
    }
}

@Suite struct TaskApprovalTextTests {
    private let priced = TaskAllowanceFigures(approvedTokens: 10_000, usedTokens: 9_000,
                                              approvedCostUSD: Decimal(5) / 100, usedCostUSD: Decimal(4) / 100)
    private let unpriced = TaskAllowanceFigures(approvedTokens: 10_000, usedTokens: 9_000, approvedCostUSD: nil)

    @Test func approvalStatesTheLimitAndTheReAsk() {
        expect({ TaskModeText.approval(priced, destination: "Claude") },
               es: "Autorizas hasta ≈ 10.000 tokens y 0,05 $ hacia Claude en esta tarea. Al llegar al límite se "
                + "vuelve a preguntar.",
               en: "You allow up to ≈ 10,000 tokens and $0.05 to Claude in this task. It asks again at the limit.")
        expect({ TaskModeText.approval(unpriced, destination: "Claude") },
               es: "Autorizas hasta ≈ 10.000 tokens hacia Claude en esta tarea. Al llegar al límite se vuelve a "
                + "preguntar. El coste no se conoce: solo cuenta el límite de tokens.",
               en: "You allow up to ≈ 10,000 tokens to Claude in this task. It asks again at the limit. The cost is "
                + "unknown: only the token limit counts.")
    }

    @Test func limitReachedShowsUsedAndApproved() {
        expect({ TaskModeText.limitReached(priced, destination: "Claude") },
               es: "La siguiente llamada a Claude no cabe en lo que autorizaste: usado ≈ 9000 tokens y 0,04 $, "
                + "autorizado ≈ 10.000 tokens y 0,05 $. No se envía nada más si no lo autorizas de nuevo.",
               en: "The next call to Claude does not fit in what you allowed: used ≈ 9,000 tokens and $0.04, allowed "
                + "≈ 10,000 tokens and $0.05. Nothing else is sent unless you allow it again.")
        #expect(spanish { TaskModeText.limitReached(unpriced, destination: "Claude") }
            .contains("usado ≈ 9000 tokens, autorizado ≈ 10.000 tokens."))
    }

    @Test func titlesAndButtons() {
        expect({ TaskModeText.approvalTitle },
               es: "¿Autorizar envíos en esta tarea?", en: "Allow Sending in This Task?")
        expect({ TaskModeText.approveTask }, es: "Autorizar en esta tarea", en: "Allow for This Task")
        expect({ TaskModeText.approveCall }, es: "Autorizar solo esta llamada", en: "Allow This Call Only")
        expect({ TaskModeText.decline }, es: "No enviar", en: "Don't Send")
        expect({ TaskModeText.limitTitle }, es: "Límite de la tarea alcanzado", en: "Task Limit Reached")
    }

    @Test func aTaintedTaskAsksForEveryCall() {
        expect({ TaskModeText.taintedNeedsApproval },
               es: "Esta tarea ha leído contenido no fiable (web o salida pegada): cada llamada remota pide permiso, "
                + "aunque ya hayas autorizado otras.",
               en: "This task has read untrusted content (web or pasted output): every remote call asks for "
                + "permission, even if you already allowed others.")
    }
}

@Suite struct TaskOfferTextTests {
    /// In the machine's zone, as the copy shows it, so the test holds in any zone.
    private func date(hour: Int, minute: Int) throws -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return try #require(calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: hour,
                                                               minute: minute)))
    }

    @Test func breakerSaysUntilWhen() throws {
        let until = try date(hour: 14, minute: 32)
        let now = until.addingTimeInterval(-120)
        expect({ TaskModeText.breakerOpen(destination: "Claude", until: until, now: now) },
               es: "Claude falló varias veces seguidas. No se le envía nada hasta las 14:32.",
               en: "Claude failed several times in a row. Nothing is sent to it until 2:32 PM.")
        let one = try date(hour: 1, minute: 5)
        let earlier = now.addingTimeInterval(-86_400)
        let text = spanish { TaskModeText.breakerOpen(destination: "x", until: one, now: earlier) }
        #expect(text.contains("hasta la 1:05."))
    }

    @Test func breakerWithoutATimeOrWithAPastOne() throws {
        let now = try date(hour: 14, minute: 32)
        expect({ TaskModeText.breakerOpen(destination: "Claude", until: nil, now: now) },
               es: "Claude falló varias veces seguidas. Hay una llamada de prueba en curso.",
               en: "Claude failed several times in a row. A test call is in progress.")
        expect({ TaskModeText.breakerOpen(destination: "Claude", until: now, now: now) },
               es: "Claude falló varias veces seguidas. Ya se puede volver a probar.",
               en: "Claude failed several times in a row. It can be tried again now.")
    }

    @Test(arguments: [
        (TaskOfferReason.noProgress(steps: 4), "4 pasos seguidos sin nada nuevo.",
         "4 steps in a row added nothing new."),
        (.noProgress(steps: 1), "el último paso no aportó nada nuevo.", "the last step added nothing new."),
        (.reviewEvery(steps: 10), "revisión cada 10 pasos.", "review every 10 steps."),
        (.reviewEvery(steps: 1), "revisión después de cada paso.", "review after every step."),
        (.repeatedState(times: 3), "el mismo resultado ha salido 3 veces.", "the same result came up 3 times."),
        (.repeatedState(times: 1), "se repite un resultado.", "a result repeats."),
        (.suspiciousDone, "un paso se dio por hecho, pero su texto dice que no se pudo.",
         "a step was marked done, but its text says it could not be done."),
        (.sizeOverflow, "el paso no cabe en el modelo del iPhone.", "the step does not fit in the iPhone's model."),
        (.lowConfidence, "la respuesta del iPhone parece incompleta o poco segura.",
         "the iPhone's answer looks incomplete or unsure."),
    ])
    func offerNamesItsCause(_ cause: TaskOfferReason, es: String, en: String) {
        expect({ TaskModeText.offer(cause) }, es: "Se ofrece el motor remoto: " + es,
               en: "The remote engine is offered: " + en)
    }

    @Test func guardRefusalOffersNoOverride() {
        expect({ TaskModeText.guardRefusal },
               es: "Paso no permitido: juntaría contenido no fiable, datos privados y un envío fuera del iPhone. No "
                + "se puede autorizar; quita uno de los tres.",
               en: "Step not allowed: it would combine untrusted content, private data and sending outside the "
                + "iPhone. It cannot be allowed; remove one of the three.")
    }

    @Test func exportNoteSaysWhatMaskingMisses() {
        expect({ TaskModeText.exportTitle }, es: "Exportar", en: "Export")
        expect({ TaskModeText.exportNote },
               es: "El enmascarado es solo una ayuda: sustituye correos, claves y contraseñas con formatos conocidos "
                + "y direcciones IPv4. No quita nombres de usuario, rutas, nombres de equipo, direcciones IPv6 ni "
                + "claves o contraseñas en otros formatos. "
                + "Revisa los archivos antes de compartirlos.",
               en: "Masking is best effort: it replaces email addresses, keys and passwords in known formats and "
                + "IPv4 addresses. It does not remove usernames, paths, host names, IPv6 addresses, or keys or "
                + "passwords in other formats. Check "
                + "the files before you share them.")
    }
}

@Suite struct TaskConsentTextTests {
    private func item(_ producer: TaskEntryOrigin, untrusted: Bool = false, isPrivate: Bool = false,
                      original: Int = 300, sent: Int = 300, redacted: Int = 0,
                      _ disposition: TaskConsentItem.Inclusion = .whole) -> TaskConsentItem {
        TaskConsentItem(producer: producer, isUntrusted: untrusted, isPrivate: isPrivate, isFramed: untrusted,
                        originalTokens: original, sentTokens: sent, redactedCount: redacted, disposition: disposition)
    }

    private func summary(_ items: [TaskConsentItem], local: Bool = false, redacts: Bool = true,
                         system: Int? = 40) -> TaskConsentSummary {
        TaskConsentSummary(destination: "Claude", modelID: "m-1", isLocalNetwork: local, redactionEnabled: redacts,
                           questionTokens: 12, questionRedactedCount: 1, systemPromptTokens: system, items: items,
                           totalTokens: 652)
    }

    @Test func everyPartThatLeavesHasItsLine() {
        let pasted = item(.tool("pastedOutput"), untrusted: true, redacted: 2)
        let sheet = summary([pasted, item(.user)])
        #expect(spanish { TaskConsentText.lines(sheet) } == [
            "Sale de tu red hacia Claude (m-1), un servidor de internet.",
            "Tu petición · ≈ 12 tokens · 1 dato sustituido",
            "Instrucciones del sistema · ≈ 40 tokens · sin redactar",
            "Salida de terminal pegada · no fiable · ≈ 300 tokens · entre delimitadores · 2 datos sustituidos",
            "Tú · ≈ 300 tokens · nada sustituido",
            "Incluye salida de terminal pegada.",
            "En total: ≈ 652 tokens.",
            "La redacción automática es solo una ayuda: pueden quedar rutas, nombres de usuario o secretos.",
        ])
        #expect(english { TaskConsentText.lines(sheet) } == [
            "Leaves your network for Claude (m-1), an internet server.",
            "Your request · ≈ 12 tokens · 1 item replaced",
            "System prompt · ≈ 40 tokens · not redacted",
            "Pasted terminal output · untrusted · ≈ 300 tokens · between delimiters · 2 items replaced",
            "You · ≈ 300 tokens · nothing replaced",
            "Includes pasted terminal output.",
            "In total: ≈ 652 tokens.",
            "Automatic redaction is best effort: paths, usernames or secrets may remain.",
        ])
    }

    @Test func aLocalServerWithoutSystemPromptOrRedaction() {
        let sheet = summary([], local: true, redacts: false, system: nil)
        #expect(spanish { TaskConsentText.lines(sheet) } == [
            "Va a Claude (m-1), un servidor de tu red local; no se comprobó que sea tuyo.",
            "Tu petición · ≈ 12 tokens · sin redactar",
            "En total: ≈ 652 tokens.",
            "La redacción automática está desactivada: el texto sale tal cual.",
        ])
        #expect(english { TaskConsentText.lines(sheet) } == [
            "Goes to Claude (m-1), a server on your local network; it was not checked to be yours.",
            "Your request · ≈ 12 tokens · not redacted",
            "In total: ≈ 652 tokens.",
            "Automatic redaction is off: the text leaves as it is.",
        ])
    }

    @Test func aShortenedEntryShowsBothSizes() {
        let cut = item(.tool("documents"), isPrivate: true, original: 12_000, sent: 500, .shortened)
        expect({ TaskConsentText.line(cut, redactionEnabled: true) },
               es: "Documentos · privado · ≈ 500 tokens, recortada (original: ≈ 12.000) · nada sustituido",
               en: "Documents · private · ≈ 500 tokens, shortened (original: ≈ 12,000) · nothing replaced")
    }

    @Test func anOmittedEntryIsNotCountedAsSent() {
        let left = item(.web("https://a.test"), untrusted: true, isPrivate: true, sent: 0, redacted: 3, .omitted)
        expect({ TaskConsentText.line(left, redactionEnabled: true) },
               es: "Web: a.test · no fiable · privado · no se envía: no cabía",
               en: "Web: a.test · untrusted · private · not sent: it did not fit")
        #expect(TaskConsentText.inclusionLines([left]) == [])
    }

    @Test func inclusionLinesNameEachKindOnce() {
        let items = [item(.web("https://a.test"), untrusted: true), item(.tool("webSearch"), untrusted: true),
                     item(.localEngine("MLX"), untrusted: true), item(.localEngine("MLX"), isPrivate: true)]
        #expect(spanish { TaskConsentText.inclusionLines(items) } == [
            "Incluye resultados web.", "Incluye texto obtenido a partir de contenido no fiable.",
            "Incluye datos privados o texto obtenido de ellos.",
        ])
        #expect(english { TaskConsentText.inclusionLines(items) } == [
            "Includes web results.", "Includes text derived from untrusted content.",
            "Includes private data or text derived from it.",
        ])
    }

    @Test func aHostileDestinationStaysOnOneLine() {
        let sheet = TaskConsentSummary(destination: "a\nb\u{202E}", modelID: "m\n· x", isLocalNetwork: false,
                                       redactionEnabled: true, questionTokens: 1, questionRedactedCount: 0,
                                       systemPromptTokens: nil, items: [], totalTokens: 1)
        #expect(spanish { TaskConsentText.lines(sheet) }.first
            == "Sale de tu red hacia a b (m x), un servidor de internet.")
    }
}
