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

@Suite struct TaskDestinationChoiceTests {
    @Test func onlyThisIPhoneUntilAnotherOneIsStored() {
        #expect(TaskDestinationChoice.stored(nil) == .device)
        #expect(TaskDestinationChoice.stored("otro") == .device)
        for choice in TaskDestinationChoice.allCases {
            #expect(TaskDestinationChoice.stored(choice.rawValue) == choice)
        }
        #expect(TaskDestinationChoice.allCases.map(\.rawValue) == ["device", "localNetwork", "claude", "venice"])
    }
}

@Suite struct TaskChatTextTests {
    @Test func theChipNamesTheDestinationOnlyWhileOn() {
        expect({ TaskChatText.chipLabel(isOn: false, destination: .claude) }, es: "Tarea", en: "Task")
        expect({ TaskChatText.chipLabel(isOn: true, destination: .claude) }, es: "Tarea · Claude", en: "Task · Claude")
        expect({ TaskChatText.chipLabel(isOn: true, destination: .device) }, es: "Tarea · iPhone", en: "Task · iPhone")
        expect({ TaskChatText.chipAccessibilityLabel(isOn: false, destination: .venice) },
               es: "Tarea, desactivada", en: "Task, off")
        expect({ TaskChatText.chipAccessibilityLabel(isOn: true, destination: .venice) },
               es: "Tarea, activada, segundo paso: Venice", en: "Task, on, second step: Venice")
        expect({ TaskChatText.chipAccessibilityLabel(isOn: true, destination: .device) },
               es: "Tarea, activada, solo en este iPhone. El borrador no se revisa; una salida pegada se diagnostica "
                + "aquí.",
               en: "Task, on, this iPhone only. The draft is not reviewed; pasted output is diagnosed here.")
    }

    @Test(arguments: [
        (TaskDestinationChoice.device, "Solo este iPhone", "This iPhone Only"),
        (.localNetwork, "Servidor de tu red local", "Server on Your Local Network"),
        (.claude, "Claude", "Claude"),
        (.venice, "Venice", "Venice"),
    ])
    func destinations(_ choice: TaskDestinationChoice, es: String, en: String) {
        expect({ TaskChatText.name(of: choice) }, es: es, en: en)
    }

    @Test func templatesAndSteps() {
        expect({ TaskChatText.name(of: TaskChatText.Template.draftAndReview) },
               es: "Borrador y revisión", en: "Draft and Review")
        expect({ TaskChatText.name(of: TaskChatText.Template.diagnoseOutput) },
               es: "Diagnosticar salida", en: "Diagnose Output")
        expect({ TaskStepPrompt.Step.allCases.map { TaskChatText.name(of: $0) }.joined(separator: ", ") },
               es: "Borrador, Revisión, Extracto, Respuesta", en: "Draft, Review, Extract, Answer")
    }

    @Test func progressNamesThePositionTheStepAndItsState() {
        expect({ TaskChatText.progress(.draft, number: 1, of: 2, state: .loadingModel) },
               es: "Paso 1 de 2 · Borrador · cargando el modelo", en: "Step 1 of 2 · Draft · loading the model")
        expect({ TaskChatText.stepAccessibilityLabel(.review, number: 2, of: 2, state: .awaitingApproval) },
               es: "Paso 2 de 2, Revisión, esperando tu permiso",
               en: "Step 2 of 2, Review, waiting for your permission")
    }

    @Test func noticesOfARemoteStepThatDidNotHappen() {
        expect({ TaskChatText.noRemoteChosen }, es: "Solo en este iPhone: no hay motor remoto elegido.",
               en: "On this iPhone only: no remote engine is chosen.")
        expect({ TaskChatText.declined }, es: "No se envió: lo rechazaste.", en: "Not sent: you declined it.")
        expect({ TaskChatText.localModelNeeded }, es: "Elige un modelo de este iPhone para los pasos locales.",
               en: "Choose a model on this iPhone for the local steps.")
        expect({ TaskChatText.notReviewed }, es: "Sin revisar", en: "Not Reviewed")
        expect({ TaskChatText.remoteLocked(.missingKey, destination: .claude) },
               es: "Solo en este iPhone: no se puede usar «Claude». Falta la clave API. Añádela en «Claves API y envío "
                + "remoto» › «Proveedores».",
               en: "On this iPhone only: cannot use “Claude”. The API key is missing. Add it in “API Keys and Remote "
                + "Sending” › “Providers”.")
    }

    @Test func theSavedNoticeCountsStepsAndSends() {
        expect({ TaskChatText.summary(.finished, finishedSteps: 2, sendCount: 1, destination: "Claude") },
               es: "Tarea: 2 pasos, 1 envío a Claude", en: "Task: 2 steps, 1 send to Claude")
        expect({ TaskChatText.summary(.stopped, finishedSteps: 1, sendCount: 0, destination: "Claude") },
               es: "Tarea detenida: 1 paso, sin envíos", en: "Task stopped: 1 step, nothing sent")
        expect({ TaskChatText.summary(.failed, finishedSteps: 0, sendCount: 2, destination: "Venice") },
               es: "Tarea con error: ningún paso terminado, 2 envíos a Venice",
               en: "Task failed: no steps finished, 2 sends to Venice")
    }

    @Test func aDestinationNameCannotAddLinesOrDirectionMarks() {
        #expect(spanish {
            TaskChatText.summary(.finished, finishedSteps: 2, sendCount: 1, destination: "a\nb\u{202E}c · sin envíos")
        } == "Tarea: 2 pasos, 1 envío a a bc sin envíos")
    }

    @Test(arguments: [
        (TaskChatText.StepState.waiting, "pendiente", "waiting"),
        (.waitingForModel, "esperando el modelo", "waiting for the model"),
        (.loadingModel, "cargando el modelo", "loading the model"),
        (.running, "en curso", "in progress"),
        (.awaitingApproval, "esperando tu permiso", "waiting for your permission"),
        (.sending, "esperando la respuesta remota", "waiting for the remote answer"),
        (.finished, "terminado", "finished"),
        (.stopped, "detenido", "stopped"),
        (.failed, "con error", "failed"),
        (.skipped, "sin hacer", "not done"),
    ])
    func stepStates(_ state: TaskChatText.StepState, es: String, en: String) {
        expect({ TaskChatText.name(of: state) }, es: es, en: en)
    }

    @Test(arguments: [
        (TaskChatText.ChipBlock.attachedImage, "Las tareas no admiten imágenes. Quita la imagen para usar una.",
         "Tasks do not accept images. Remove the image to use one."),
        (.testMode, "Las tareas no están disponibles en el Modo Test.", "Tasks are not available in Test Mode."),
        (.capabilityRun, "Espera a que terminen las pruebas del modelo para usar una tarea.",
         "Wait for the model's tests to finish before using a task."),
    ])
    func whyTheChipIsBlocked(_ cause: TaskChatText.ChipBlock, es: String, en: String) {
        expect({ TaskChatText.chipBlocked(cause) }, es: es, en: en)
    }

    @Test func theFallbackSaysWhatTheTaskDidInstead() {
        expect({ TaskChatText.fallback(.draftAndReview) }, es: "Se muestra el borrador, sin revisar.",
               en: "The draft is shown, not reviewed.")
        expect({ TaskChatText.fallback(.diagnoseOutput) }, es: "El segundo paso se hace en el iPhone.",
               en: "The second step runs on the iPhone.")
        expect({ TaskChatText.extractOnly }, es: "Solo se completó el extracto; es lo que se muestra.",
               en: "Only the extract was completed; it is what is shown.")
        expect({ TaskChatText.emptyLocalAnswer }, es: "El modelo del iPhone no escribió ninguna respuesta.",
               en: "The iPhone's model wrote no answer.")
        expect({ TaskChatText.emptyRemoteAnswer }, es: "La respuesta remota llegó vacía.",
               en: "The remote answer came back empty.")
    }

    @Test func menuAndComposerTexts() {
        expect({ TaskChatText.chipHint },
               es: "Dos pasos: el primero en el iPhone y el segundo donde elijas.",
               en: "Two steps: the first on the iPhone and the second where you choose.")
        expect({ TaskChatText.destinationTitle }, es: "Segundo paso", en: "Second Step")
        expect({ TaskChatText.limitsNotes.joined(separator: " ") },
               es: "No busca en la web, aunque esté activada. No envía órdenes al ordenador. En el iPhone: sin "
                + "pensamiento y respuestas cortas.",
               en: "No web search, even when it is on. Sends no commands to the computer. On the iPhone: no thinking, "
                + "short answers.")
        expect({ TaskChatText.requestTooLong },
               es: "La petición es demasiado larga para una tarea. Acórtala o desactiva «Tarea».",
               en: "The request is too long for a task. Shorten it or turn off “Task”.")
    }

    @Test func pastePreviewTexts() {
        expect({ TaskChatText.pastePlan(.device) },
               es: "Se hará como tarea, con los dos pasos en este iPhone: un extracto y la respuesta.",
               en: "It runs as a task, with both steps on this iPhone: an extract and the answer.")
        expect({ TaskChatText.pastePlan(.claude) },
               es: "Se hará como tarea: un extracto en este iPhone y la respuesta en «Claude», que pide permiso antes "
                + "de enviar.",
               en: "It runs as a task: an extract on this iPhone and the answer on “Claude”, which asks before sending.")
        #expect(!spanish { TaskChatText.pasteLimit(window: 2048) }.contains("4096"))
    }

    @Test func thePasteLimitNamesTheWindowTheTaskUses() {
        let ending = "sin secuencias de escape ni caracteres de control salvo salto de línea y tabulador."
        #expect(spanish { TaskChatText.pasteLimit(window: 2048) } == "El primer paso lee el final de la salida que "
            + "quepa, con la pregunta y su respuesta, en \(spanish { MoneyText.count(2048) }) tokens; " + ending)
        #expect(spanish { TaskChatText.pasteLimit(window: 4096) } == "El primer paso lee el final de la salida que "
            + "quepa, con la pregunta y su respuesta, en \(spanish { MoneyText.count(4096) }) tokens; " + ending
            + " Si el modelo carga con menos contexto, el texto se acorta más y el paso lo indica.")
        #expect(english { TaskChatText.pasteLimit(window: 4096) }
            .hasSuffix(" If the model loads with less context, the text is cut further and the step says so."))
    }

    @Test func stepRowTexts() {
        expect({ TaskChatText.stepsTitle }, es: "Pasos de la tarea", en: "Task Steps")
        expect({ TaskChatText.stepHint }, es: "Muestra el texto, el uso y lo que se envió en este paso.",
               en: "Shows this step's text, usage and what was sent.")
        expect({ TaskChatText.stepTextTitle }, es: "Texto", en: "Text")
        expect({ TaskChatText.sentTitle }, es: "Qué se envió", en: "What Was Sent")
        expect({ TaskChatText.keptTitle(wasCalled: false) }, es: "Por qué se quedó en el iPhone",
               en: "Why It Stayed on the iPhone")
        expect({ TaskChatText.keptTitle(wasCalled: true) }, es: "Por qué no se usó la respuesta remota",
               en: "Why the Remote Answer Was Not Used")
        expect({ TaskChatText.inputCut }, es: "El texto de entrada no cabía entero y se recortó.",
               en: "The input text did not fit whole and was shortened.")
        expect({ TaskChatText.answerCut }, es: "El texto se cortó al llegar al límite de respuesta.",
               en: "The text was cut at the reply limit.")
    }

    /// Every text except the brand names, which are the same in both languages.
    private static let everyText: @Sendable () -> [String] = {
        let plain = [
            TaskChatText.chipTitle, TaskChatText.chipHint, TaskChatText.destinationTitle,
            TaskChatText.stepsTitle, TaskChatText.stepHint, TaskChatText.stepTextTitle, TaskChatText.sentTitle,
            TaskChatText.keptTitle(wasCalled: false), TaskChatText.keptTitle(wasCalled: true),
            TaskChatText.deviceNote, TaskChatText.localStepsNote, TaskChatText.pasteCut, TaskChatText.pasteLimit(window: 4096),
            TaskChatText.inputCut, TaskChatText.answerCut, TaskChatText.localModelNeeded,
            TaskChatText.requestTooLong, TaskChatText.noRemoteChosen, TaskChatText.declined,
            TaskChatText.emptyRemoteAnswer, TaskChatText.emptyLocalAnswer, TaskChatText.notReviewed, TaskChatText.extractOnly,
            TaskChatText.name(of: TaskDestinationChoice.device), TaskChatText.name(of: .localNetwork),
        ]
        let chips = [true, false].flatMap { isOn in
            TaskDestinationChoice.allCases.flatMap {
                [TaskChatText.chipLabel(isOn: isOn, destination: $0),
                 TaskChatText.chipAccessibilityLabel(isOn: isOn, destination: $0),
                 TaskChatText.remoteLocked(.cloudNotAllowed, destination: $0)]
            }
        }
        let steps = TaskStepPrompt.Step.allCases.map { TaskChatText.name(of: $0) }
        let states = TaskChatText.StepState.allCases.flatMap {
            [TaskChatText.name(of: $0), TaskChatText.progress(.draft, number: 1, of: 2, state: $0),
             TaskChatText.stepAccessibilityLabel(.draft, number: 1, of: 2, state: $0)]
        }
        let templates = TaskChatText.Template.allCases.flatMap {
            [TaskChatText.name(of: $0), TaskChatText.fallback($0)]
        }
        let endings = TaskChatText.Ending.allCases.flatMap { ending in
            (0...2).map { TaskChatText.summary(ending, finishedSteps: $0, sendCount: $0, destination: "Claude") }
        }
        let pastes = TaskDestinationChoice.allCases.map(TaskChatText.pastePlan)
        return plain + TaskChatText.limitsNotes + chips + pastes + steps + states + templates + endings
            + TaskChatText.ChipBlock.allCases.map(TaskChatText.chipBlocked)
    }

    @Test func noSpanishIsLeftInEnglish() {
        let es = spanish(Self.everyText)
        let en = english(Self.everyText)
        #expect(es.count == en.count)
        for (spanishText, englishText) in zip(es, en) {
            #expect(spanishText != englishText)
            #expect(!englishText.contains(/[áéíóúñ¿¡«»]/), "\(englishText)")
            #expect(!englishText.contains(/\b(?:el|la|los|de|en|un|una|se|no hay|paso|tarea|iPhone solo)\b/),
                    "\(englishText)")
        }
    }
}
