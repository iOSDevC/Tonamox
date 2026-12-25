---
layout: docs
title: Conversaciones e historial
description: "Historial de chat persistente de varios turnos con ConversationStore, gestión de la ventana de contexto, título automático y resúmenes."
lang: es
source_rev: 31cd94a7f1555ec36230c40cecda0d9edb50c621
source_hash: a68d8093d04b9344
source_date: "2026-12-25"
search_exclude: true
---

# Conversaciones e historial
{: .no_toc id="conversations--history" }

## Contenido
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## ConversationStore
{: id="conversationstore" }

`ConversationStore` es un almacén SQLite basado en un actor (sin dependencias externas). Todas las lecturas y escrituras se serializan automáticamente: se puede llamar de forma segura desde cualquier tarea.

```swift
import TonamoxCore

let store = ConversationStore.shared

// Create a conversation
let conv = try await store.createConversation(
    model: .qwen35_2b_slim_text,
    title: "Finance assistant"
)

// List all conversations
let conversations = try await store.allConversations()

// Full-text search: turns containing any of the words, best match first
let results = try await store.search("VAT Mexico")

// Delete
try await store.deleteConversation(id: conv.id)
```

### Dónde se guarda el historial
{: id="where-the-history-is-stored" }

`ConversationStore.shared`, como cualquier `ConversationStore(directory: nil)`, guarda su base de datos en `<Application Support>/AuraLocal/conversations.sqlite`. `ConversationStore(directory:)` acepta otra carpeta. Cada llamada abre la base de datos cuando hace falta, así que `open()` es opcional.

Con `TonamoxSharedStorage.configure(appGroup:)` (consulta [Compartir almacenamiento entre apps]({{ '/guide/models' | relative_url }}#sharing-storage-between-apps-app-group)), el almacén por defecto está en el contenedor del App Group en iOS (y en una app de Mac con sandbox que tenga el entitlement del grupo), y todas las apps del grupo ven un solo historial:

- **El historial existente se copia, no se mueve.** Antes de que un proceso abra por primera vez el archivo compartido, se hace una copia instantánea, en modo de solo lectura, del `conversations.sqlite` privado de la app, incluido el WAL. Si el grupo todavía no tiene almacén, esa copia pasa a serlo. En caso contrario, sus conversaciones y turnos se añaden con `INSERT OR IGNORE`: las filas que el grupo ya tiene se quedan como están, y los turnos añadidos se pueden buscar. Un marcador `conversations.sqlite.merged-into-group` junto al archivo privado impide cualquier fusión posterior, así que una conversación borrada del almacén compartido no vuelve a aparecer. El archivo privado nunca se modifica, y una compilación anterior de la app lo sigue leyendo.
- **Dos apps a la vez.** Cada conexión espera hasta 3 s (`busy_timeout`) a que otra app libere el bloqueo de escritura, en lugar de fallar con `SQLITE_BUSY`. Esto se aplica a todos los almacenes, compartidos o no.
- **En segundo plano** (iOS y iPadOS). Cuando la app pasa a segundo plano, el almacén por defecto cierra su conexión inactiva dentro de una tarea en segundo plano, porque iOS termina una app suspendida que todavía mantiene un bloqueo de SQLite en un contenedor compartido. Hasta que la app vuelve al primer plano, cada llamada a un `ConversationStore` abre la base de datos, se ejecuta dentro de su propia tarea en segundo plano y la vuelve a cerrar. Una escritura hecha en segundo plano no se rechaza; por ejemplo, la respuesta parcial que guarda una generación detenida por el paso a segundo plano.
- **Aviso de cambios.** Cada escritura (`createConversation`, `updateTitle`, `deleteConversation`, `appendTurn`, `deleteTurn`, `pruneAndSummarize`) publica `TonamoxSharedStorage.didChangeNotification` con `.conversations`. Con un grupo, el aviso llega también a las demás apps del grupo que estén en ejecución. Nada en el SDK vuelve a cargar datos al recibirlo: obsérvalo, y vuelve a cargar cuando la escena pase a estar activa, para mantener al día una lista de conversaciones.

En un Mac sin App Sandbox, el almacén se queda en `~/Library/Application Support/AuraLocal/conversations.sqlite`, que ya comparten la CLI `tonamox` y todos los demás procesos del usuario sin sandbox.

---

## Chat de varios turnos
{: id="multi-turn-chat" }

Pasa un `conversationID` a cualquier llamada a `chat` o `stream`; el contexto se carga automáticamente:

```swift
let llm = try await Tonamox.text(.qwen35_2b_slim_text)

let reply1 = try await llm.chat("What is 2+2?", in: conv.id)
let reply2 = try await llm.chat("Why?", in: conv.id)  // has full context

// Streaming with history
for try await token in llm.stream("Tell me more", in: conv.id) {
    print(token, terminator: "")
}
```

Antes de cada llamada, Tonamox carga los turnos más recientes que caben en `maxContextTokens` (3072 por defecto; se estiman ~4 caracteres por token, y más tokens por carácter en coreano y chino; los turnos guardados por una versión anterior conservan la estimación con la que se almacenaron). Cuando hay que descartar turnos antiguos, el turno conservado más antiguo se alinea a intervalos (stride) de hasta 4 turnos, lo que puede descartar hasta 3 turnos antiguos más. Entre un desplazamiento y otro, el inicio de la ventana se mantiene idéntico byte a byte, así que los backends GGUF pueden conservar su caché KV y decodificar solo los turnos nuevos; un turno en el que el inicio se desplaza hace el prefill de toda la ventana ([Reutilizar la caché KV]({{ '/guide/backends' | relative_url }}#multi-turn-conversations-gguf)).

El turno del usuario se guarda antes de que se ejecute el modelo. Si la llamada lanza un error, la conversación conserva una respuesta por prompt: un `GenerationInterrupted` que lleva texto (la app pasó a segundo plano, o la protección del dispositivo detuvo la generación) guarda ese texto como turno del asistente; cualquier otro error elimina el turno del usuario que se había guardado.

Al cancelar la tarea que ejecuta un bucle `stream(_:in:)` (un botón para detener), o al salir del bucle antes de tiempo, se cancela la generación y la conversación queda resuelta de la misma manera: el texto generado hasta ese momento se guarda como respuesta, o se elimina el turno del usuario si no se había generado nada. Salir del bucle solo cancela cuando ya nada más retiene el stream; si lo guardas en una variable o propiedad, detenlo cancelando la tarea. Esas escrituras terminan después de que acabe tu bucle, así que el siguiente `chat(_:in:)` o `stream(_:in:)` en el mismo `Tonamox` las espera antes de guardar su prompt.

En un modelo GGUF cargado con herramientas cuyo formato de llamada se ejecuta en `LlamaClient` de LocalLLMClient (por ejemplo, el de Llama 3.1 o el de Mistral), la respuesta se corta y se guarda de inmediato, pero llama.cpp sigue decodificando hasta que termina la generación o se llena la ventana de contexto, y el turno siguiente en esa instancia espera a que acabe. Con plantillas `<tool_call>` (la de Qwen2.5, la de Qwen4 y las plantillas sin compatibilidad con herramientas), la decodificación se detiene igual que sin herramientas: después de un token más como máximo, o cuando termina un prefill en curso. Consulta [Conversaciones de varios turnos]({{ '/guide/backends' | relative_url }}#multi-turn-conversations-gguf).

Para guardar tú la conversación en lugar de usar un `ConversationStore`, pasa los intercambios anteriores junto con el prompt, del más antiguo al más reciente. El razonamiento al principio de una respuesta se quita, no se guarda nada y se omite un intercambio que tenga un lado vacío:

```swift
let earlier = [ChatExchange(question: "What is 2+2?", answer: "4")]
try await llm.generate("Why?", history: earlier) { print($0, terminator: "") }
print(llm.lastHistoryKept ?? 0)   // exchanges the model really read
```

`Model.historySupport(profile:)` indica lo que cuesta: `.reusesPrompt` (se conserva la mayor parte de lo leído), `.rereadsPrompt` (toda la conversación se vuelve a leer con cada mensaje) o `.tooSlow` (se vuelve a leer con los expertos en el almacenamiento, lo que puede tardar minutos).

{: .note }
> Los modelos MLX y GGUF reciben los turnos con sus roles. En GGUF, todos los turnos del sistema, incluido un resumen de `summarizeAndPrune`, se fusionan en un solo turno del sistema al principio, así que el resumen se añade a tus instrucciones del sistema en lugar de reemplazarlas. Si la ventana sigue superando el contexto del modelo, los backends GGUF descartan los intercambios más antiguos hasta que quepa, y conservan el turno del sistema y tu mensaje nuevo. Consulta [Conversaciones de varios turnos]({{ '/guide/backends' | relative_url }}#multi-turn-conversations-gguf). MLX también descarta los intercambios más antiguos mientras el prompt y el espacio para la respuesta superen su ventana KV (`maxKVSize`). Si lo que queda sigue superando la ventana, sobrescribe los tokens más antiguos sin ningún error, y `llm.lastContextOverflow` indica después cuántos ya no cabían. Los modelos de texto Qwen 3.5, Gemma 3 y 4, y LFM2 ignoran la ventana y dejan ese valor en `nil` (consulta [Memoria › Ventana KV de MLX]({{ '/guide/memory' | relative_url }}#mlx-kv-window)).

---

## Título automático
{: id="auto-title" }

Genera automáticamente un título a partir del primer mensaje:

```swift
try await llm.autoTitle(conversationID: conv.id)
// Updates the conversation title in ConversationStore
```

---

## Gestión de la ventana de contexto
{: id="context-window-management" }

Cuando una conversación se alarga, `summarizeAndPrune` reemplaza los turnos más antiguos por un resumen compacto generado por el LLM, que preserva la continuidad semántica sin truncar:

```swift
try await llm.summarizeAndPrune(
    conversationID: conv.id,
    keepLastN: 10,           // always keep 10 most recent turns
    maxContextTokens: 4096   // prune when conversation exceeds this
)
```

Nada lo llama por ti: `chat(_:in:)`, `stream(_:in:)` y `ModelManager` nunca recortan el historial. Llámalo tú después de una respuesta (`TextChatTab` de TonamoxUI lo hace después de cada turno) o antes de cambiar de modelo.

---

## Una sola línea con conversación automática
{: id="one-liner-with-auto-conversation" }

```swift
// Creates a new conversation automatically, returns the ID
let (reply, conversationID) = try await Tonamox.chat(
    "Hello",
    model: .qwen35_2b_slim_text
)
```

---

## Integración con SwiftUI
{: id="swiftui-integration" }

```swift
import SwiftUI
import TonamoxCore

struct ChatView: View {
    @State private var messages: [Turn] = []
    @State private var llm: Tonamox?
    let conversationID: UUID

    var body: some View {
        List(messages) { turn in
            Text(turn.content)
        }
        .task {
            llm = try? await Tonamox.text(.qwen35_2b_slim_text)
            messages = (try? await ConversationStore.shared.turns(for: conversationID)) ?? []
        }
    }

    func send(_ text: String) async {
        guard let llm else { return }
        _ = try? await llm.chat(text, in: conversationID)
        messages = (try? await ConversationStore.shared.turns(for: conversationID)) ?? []
    }
}
```
