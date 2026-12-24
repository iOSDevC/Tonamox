---
layout: docs
title: Inferencia híbrida
description: "Inferencia que empieza en local, con escalada opcional y sujeta a consentimiento a un modelo mayor, local o en la nube (llama-server/Ollama/Magnitude, Anthropic, OpenAI o Gemini), con compresión para ahorrar tokens y contabilidad de costes."
lang: es
source_rev: c1c12496ad3f778e3518264871a4abf9bd756bce
source_hash: e27f125214aef797
source_date: "2026-12-23"
search_exclude: true
---

# Inferencia híbrida (local + remota)
{: .no_toc id="hybrid-inference-local--remote" }

## Contenido
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## Descripción general
{: id="overview" }

Tonamox funciona **primero en el dispositivo**. La línea híbrida añade una vía *opcional* y **sujeta a consentimiento** para escalar una petición, es decir, enviarla a un modelo más potente (tu propio equipo con `llama-server`/Ollama en la red local, o un proveedor en la nube: Anthropic, OpenAI, Gemini) solo cuando el modelo local no es suficiente.

{: .note }
> La escalada (envío a un modelo mayor) mediante `routeAndEscalate` está **desactivada por defecto** (`EscalationPolicy.off`): nada sale del dispositivo hasta que estableces una política, y los envíos a la nube pasan primero por tu `ConsentGate`. `escalate(to:)` es la llamada de bajo nivel. No comprueba ni la política ni el consentimiento y envía de inmediato, así que contrólala tú. `Tonamox.stream()` usa los backends **locales**; la escalada pasa por `HybridEscalator` y un `InferenceBackend` remoto interno, que comparte el *mismo contrato de streaming*: el pipeline es *mixto*, no en la nube.

Un iPhone conectado al Mac por cable USB también puede actuar como worker que procesa peticiones completas; el asistente paso a paso de la app de ejemplo para Mac se describe en [Inferencia distribuida]({{ '/guide/distributed' | relative_url }}#iphone-workers-the-mac-assistant-example-app).

El objetivo del diseño es **reducir los tokens que se envían al modelo remoto**: quedarse en local por defecto y, cuando sí escalas, comprimir el contexto, aplicar de forma opcional la redacción de datos sensibles para los secretos evidentes y guardar en caché las repeticiones.

## Ahorro de tokens: lo esencial
{: id="token-savings--the-headline" }

| Técnica | Efecto |
|---|---|
| Enrutamiento que empieza en local | La mayoría de los turnos nunca salen del dispositivo: **$0**, ningún token enviado |
| Compresión selectiva del contexto | Recorta el contexto para acercarlo al presupuesto del modelo remoto: **menos tokens, según la entrada** (sin proporción fija; un contexto que ya cabe pasa sin cambios) |
| Caché de respuestas | Una petición repetida (mismo proveedor, modelo, mensajes y `maxTokens`) se responde desde la memoria: **$0** |
| Redacción de datos sensibles (PII) | Quita los secretos evidentes antes de enviar el contenido: en `routeAndEscalate`, según `EscalationPolicy.piiRedaction` (por defecto, para los destinos en la nube); en `escalate(to:)`, solo con `redactPII: true` |
| Registro de costes | Contabilidad de tokens y dólares por escalada; un modelo sin precio cuenta como desconocido, no como $0 |

Cada escalada devuelve lo que necesita un recibo: `HybridEscalator.Result` contiene `providerName`, `usage` (tokens de entrada y salida), `compression` (`originalTokens`, `compressedTokens`, `factor`), `redactedPIICount` y `fromCache`. La biblioteca no imprime nada; la pestaña Hybrid de la app de ejemplo les da este formato: *«via llama-server (local) · &lt;model&gt; · 800 in / 240 out · compressed 6000→1500 (4.0×)»*.

## Detectar proveedores locales
{: id="detect-local-providers" }

Descubre si hay un Ollama (`http://localhost:11434`), un `llama-server` de llama.cpp (`http://127.0.0.1:8080/v1`) o un Magnitude (`http://127.0.0.1:10100/inference/v1`) en ejecución en **este equipo**, y los modelos que expone cada uno. Los sondeos son llamadas a `URLSession` sin dependencias que se ejecutan a la vez, con un tiempo de espera de 2 s, y nunca lanzan errores (que un servidor esté caído es un resultado normal). llama-server y Magnitude se leen de `GET {base}/models`; la longitud del contexto viene de `meta.n_ctx_train` de llama-server o de `context_length` de Magnitude, y ninguno de los dos informa de una versión.

```swift
import TonamoxCore

let providers = await LocalProviderDetector.detectAll()
for p in providers where p.isAvailable {
    print(p.kind, p.baseURL, p.models.map(\.name))
}
```

Nada explora la red: `detectAll()`, `HybridEscalator.bestLocalTarget()` y `routeAndEscalate` sin `targets:` solo encuentran un servidor en el mismo equipo, y en un iPhone esas direcciones son las del propio teléfono. Para un servidor en otro equipo, sondea su dirección, o crea su destino con `AskTargetResolver.resolve` y pásalo en `routeAndEscalate(targets:)`:

```swift
let mac = LocalProviderEndpoint(kind: .llamaServer, baseURL: URL(string: "http://192.168.1.20:8080/v1")!)
let statuses = await LocalProviderDetector.detectAll(endpoints: [mac])

let target = try AskTargetResolver.resolve(
    .local, model: "qwen3-32b", baseURL: "http://192.168.1.20:8080/v1",
    environment: ProcessInfo.processInfo.environment,
    readKey: KeychainStore.read(for:),
    localProviders: [])                           // ignored when baseURL is set
let result = try await HybridEscalator().routeAndEscalate(
    policy: EscalationPolicy(mode: .autoWithConsentMemory),   // a LAN target escalates without asking
    context: longContext, question: "What's the safest fix?",
    localAnswer: draftFromLocalModel,
    targets: [target])
```

Magnitude en otro equipo solo responde después de activar su acceso de red (Network access), y entonces pide su clave como `Authorization: Bearer`; un sondeo no envía ninguna clave, así que crea ese destino directamente:

```swift
let magnitude = OpenAICompatibleProvider(
    id: "lan.magnitude", displayName: "Magnitude (Mac Studio)",
    baseURL: URL(string: "http://192.168.1.30:10100/inference/v1")!,
    apiKey: magnitudeKey)
let target = RemoteTarget(provider: magnitude, modelID: "qwen3.5:4b", origin: .localNetwork(.magnitude))
```

{: .note }
> Magnitude es una app de escritorio independiente, no forma parte de Tonamox. Su comprobación de actualizaciones envía información del hardware, y `magnitude server setup` instala un servicio en segundo plano que se actualiza solo. Tonamox únicamente se comunica con el servidor que tú ejecutas.

Ollama también muestra **modelos en la nube** (`deepseek-v4-pro:cloud`, `gpt-oss:120b-cloud`) que reenvía a `ollama.com`. Llevan `remoteHost` y `runsLocally == false`. `bestLocalTarget()` y `AskTargetResolver.resolve` sin `baseURL` los omiten, así que el destino que eligen nunca reenvía el prompt a la nube de Ollama. Un `baseURL` se clasifica solo por su host: una URL local que sirve un modelo `:cloud` indicado con `model:` sigue contando como `.localNetwork`.

{: .note }
> En iOS, conectarse a un servidor de modelos en otro equipo de tu red necesita el permiso de red local (Local Network) del usuario. Añade `NSLocalNetworkUsageDescription` al Info.plist de la app con el motivo. La app de ejemplo usa «Connects to a model server on your local network, such as Ollama or llama-server on your Mac.»

## Escalar una petición
{: id="escalate-a-request" }

`HybridEscalator` comprime el contexto para acercarlo al presupuesto del modelo remoto, consulta la caché de respuestas, transmite la respuesta en streaming y registra el coste. `routeAndEscalate` (y, por tanto, `AgentCrew`) aplica la redacción a los secretos y la PII evidentes según `EscalationPolicy.piiRedaction`: por defecto, para los destinos en la nube (`.cloudOnly`); para todos los destinos con `.allTargets`; para ninguno con `.never`. `escalate(to:)` solo la aplica con `redactPII: true`.

```swift
import TonamoxCore

let escalator = HybridEscalator()

// Route by policy: stays local, or escalates / asks consent per the router's rules.
let result = try await escalator.routeAndEscalate(
    policy: EscalationPolicy(mode: .askEachTime, allowCloud: true),
    context: longContext,
    question: "What's the safest fix?",
    localAnswer: draftFromLocalModel,   // enables the low-confidence trigger
    consent: myConsentGate              // presents the payload + projected cost
) { partial in
    // cumulative tokens — same contract as Tonamox.stream()
}

if let result {
    print(result.answer)
    print(result.usage as Any, result.compression.factor, result.fromCache)
} // nil → the router kept it local; a declined offer (by default, any over the cap) throws TonamoxError.escalationDeclined
```

El enrutador (`EscalationRouter`) es una función de decisión pura (reglas R1–R7): se queda en local salvo que haya un exceso de tamaño o una respuesta local de baja confianza (un dominio sensible solo hace más estricto el criterio para esta última).

- Sin `localAnswer`, solo puede activarse el exceso de tamaño: el prompt estimado supera el 90 % de `localContextWindow` (8192 por defecto).
- Con una respuesta local, el tamaño no se comprueba. La respuesta cuenta como de baja confianza cuando tiene menos de 40 caracteres, cuando contiene una frase de rechazo (en inglés, como «I can't» o «as an AI»; en español, como «no sé», «no puedo» o «como modelo de lenguaje»; «no se», sin tilde, no cuenta) o cuando, en los dominios `.security` / `.medicine`, tiene menos de 120 caracteres.
- Los destinos en la nube siempre se ofrecen a tu `ConsentGate`, nunca se escala a ellos en silencio; solo un destino de la red local con `.autoWithConsentMemory` escala sin preguntar.
- `costCapUSDPerSession` se compara con lo que la sesión ya ha gastado (`CostLedger.sessionCostUSD`) más el coste previsto de la petición actual: los tokens estimados del contenido que envía (las instrucciones del sistema más el mensaje del usuario, comprimido y con la redacción aplicada) y `maxTokens`, al precio del registro de costes. El exceso de tamaño sigue midiéndose con el prompt sin comprimir. Por encima del límite, el enrutador hace la oferta con el motivo `.costCapped`, la implementación por defecto de `ConsentGate.requestConsent(target:preview:offer:)` la rechaza y `routeAndEscalate` lanza `TonamoxError.escalationDeclined` sin enviar nada. Implementa ese método para mostrar el presupuesto y dejar que el usuario lo supere. Una previsión de $0, como la de cualquier destino de la red local, nunca activa el límite.
- Cuando el destino en la nube no tiene precio en el registro de costes, el enrutador hace la oferta con el motivo `.costUnknown` y el `projectedCostUSD` de la oferta es `nil`. Una petición con precio y por debajo del límite recibe el mismo motivo mientras la sesión contenga llamadas sin precio (`unpricedRecordCount > 0`), porque entonces no se sabe cuánto ha gastado la sesión.
- Solo se prueba el primer candidato: un llama-server, Ollama o Magnitude en este equipo si hay alguno en ejecución; si no, la primera clave de nube que se encuentre (Anthropic, después OpenAI, después Gemini); o el primero de los `targets:` que pases. Un error suyo, como HTTP 429, se lanza a quien hizo la llamada; no se pasa al siguiente destino.

### El consentimiento ve el contenido exacto
{: id="consent-sees-the-exact-payload" }

`routeAndEscalate` crea la petición una sola vez: aplica la redacción según `policy.piiRedaction`, comprime el contexto a la ventana de contexto del destino multiplicada por `policy.keepRatio`, menos `maxTokens` (256 tokens como mínimo), y pasa ese `EscalationPayload` a tu control de consentimiento como `offer.payload`, con `offer.projectedCostUSD` calculado a partir de él (`payload.estimatedInputTokens` más `maxTokens`). Al aprobarlo se envían exactamente sus mensajes y `maxTokens`, sin una segunda compresión; cuando el mismo proveedor y modelo ya respondieron a un contenido idéntico en esta sesión de la app, esa respuesta sale de `ResponseCache` y no se envía nada. Para pedir el consentimiento en tu propio flujo, haz lo mismo en dos pasos:

```swift
let escalator = HybridEscalator()
let payload = escalator.preparePayload(
    for: target, systemPrompt: system, context: longContext, question: prompt,
    keepRatio: policy.keepRatio, redactPII: policy.redactsPII(for: target))
// Show payload.messages and payload.redactedPIICount; on approval:
let result = try await escalator.escalate(payload, to: target)
```

`escalate(to:context:question:…)` es `preparePayload` con un `keepRatio` fijo de 0.5 seguido de `escalate(_:to:)`; no comprueba la política, el consentimiento ni el límite de gasto.

### Un envío que pidió el usuario
{: id="a-send-the-user-asked-for" }

`routeAndEscalate` elige su propio destino y se queda en local salvo que se active un disparador, así que no sirve para un botón como «Ask a bigger model» ni para un motor que eligió el usuario. Decide esos casos con `EscalationRouter.decideUserRequested`, con el precio calculado a partir del contenido que vas a enviar:

```swift
let ledger = CostLedger.shared
let payload = HybridEscalator(ledger: ledger).preparePayload(
    for: target, systemPrompt: system, context: "", question: prompt,
    keepRatio: policy.keepRatio, redactPII: policy.redactsPII(for: target))
let decision = EscalationRouter.decideUserRequested(RoutingInput(
    policy: policy, hasCandidateTarget: true, candidateIsCloud: !target.isLocalNetwork,
    online: NetworkMonitor.shared.isOnline,
    projectedCostUSD: ledger.projectedCost(
        target: target, inputTokens: payload.estimatedInputTokens, maxOutput: payload.maxTokens),
    sessionSpentUSD: ledger.sessionCostUSD, unpricedRecordCount: ledger.unpricedRecordCount))
// .refuse(_): send nothing. .ask(reason:): show the payload and ask. .send: escalate(payload, to: target).
```

En este orden: con el modo «Desactivado» se rechaza; un destino en la nube se rechaza sin `allowCloud` (un destino que elegiste tú nunca pasó por el filtro de `candidateTargets`) o sin red; una petición con precio que superaría `costCapUSDPerSession` se rechaza (justo en el límite se permite; una petición de $0 a la red local nunca se limita); para un destino en la nube sin precio, o en una sesión con entradas sin precio, se pregunta con `.costUnknown`; en los demás casos, con «Preguntar cada vez» se pregunta, y con «Automático en la red local; preguntar en la nube» se pregunta para la nube y se envía a la red local. Las apps de ejemplo reúnen esto, la hoja de consentimiento y el envío en `RemoteEscalation` (`Sources/TonamoxExample/CommonUI`).

## Destinos en la nube (BYOK)
{: id="cloud-targets-byok" }

`HybridEscalator.cloudTargets(allowCloud:)` crea destinos en la nube a partir de las claves del llavero (BYOK, es decir, con tu propia clave): `cloud.anthropic` (`AnthropicProvider`, modelo por defecto `RemoteTarget.defaultAnthropicModel`, `claude-sonnet-5-5`), `cloud.openai` (OpenAI, `RemoteTarget.defaultOpenAIModel`, `gpt-4o`) y `cloud.gemini` (`RemoteTarget.gemini(apiKey:model:)`, `RemoteTarget.defaultGeminiModel`, `gemini-3.5-flash-lite`; pasa `geminiModel:` para usar otro), en ese orden, cada uno solo cuando su clave está guardada. Las claves se guardan en el llavero, nunca en el código fuente, en archivos ni en registros (logs). Guarda una clave una vez (por ejemplo, desde una pantalla de ajustes): `try KeychainStore.save(key, for: "cloud.openai")`. Funciona desde iOS, macOS y visionOS.

**Gemini** pasa por el endpoint de Google compatible con OpenAI (`https://generativelanguage.googleapis.com/v1beta/openai/`, todavía en beta), con la clave como token Bearer. No envía `temperature` (Google lo declaró obsoleto el 2026-07-21), la longitud de su contexto se deja como desconocida (el compresor calcula entonces un presupuesto de 8192 tokens) y no tiene un precio integrado, así que el enrutador lo ofrece con `.costUnknown`. Su `retentionNote` indica los términos del nivel gratuito: Google puede usar los prompts y las respuestas para mejorar sus productos, y revisores humanos pueden leerlos; y las apps que se ofrecen en el EEE, el Reino Unido o Suiza solo pueden usar claves de pago. Cuando Gemini informa del uso en cada fragmento del streaming, cuenta el último informe completo, nunca una suma. Un evento de error en el stream (`data: {"error":{"code","message"}}`, como los que envía Gemini por los límites de cuota y de frecuencia) hace fallar la llamada con `TonamoxError.remoteFailed`, así que una respuesta parcial nunca se guarda en caché. GitHub Copilot no es un proveedor: no tiene una API de chat oficial compatible con OpenAI (su SDK solo ejecuta sesiones de agente).

**Compartir claves entre tus apps.** En iOS (y visionOS), una vez que `TonamoxSharedStorage.configure(appGroup:)` ha aplicado un App Group (consulta [Compartir almacenamiento entre apps]({{ '/guide/models' | relative_url }}#sharing-storage-between-apps-app-group)), `KeychainStore` trabaja en el grupo de acceso al llavero del App Group, así que todas las apps del grupo leen las mismas claves de nube y el mismo token de Hugging Face:

- `save` escribe en el grupo.
- En `configure`, los elementos existentes de la app (servicio `dev.auralocal.remote`) se copian una vez al grupo, y las copias privadas se quedan para las compilaciones anteriores. En un dispositivo bloqueado, la copia espera, y en iOS se vuelve a intentar cuando la app regresa al primer plano. La copia no se ejecuta nunca más una vez terminada (un indicador en `UserDefaults.standard`), así que una clave que borró otra app no se vuelve a copiar.
- `read` y `hasKey` miran solo en el grupo una vez terminada esa copia; hasta entonces recurren a cualquier grupo de acceso que tenga la app. Por eso, una clave borrada en una app desaparece en todas, aunque todavía exista la copia privada de otra app.
- `delete` elimina todas las copias a las que puede llegar la app: la del grupo y las privadas propias, no la copia privada de otra app.
- `hasKey` lee solo los atributos del elemento, nunca su secreto.

En macOS no cambia nada. Los elementos se quedan en el llavero de inicio de sesión, que no tiene grupos de acceso, así que, si otra app o la CLI `tonamox` lee un elemento que creó una app, macOS puede pedir permiso.

{: .note }
> GitHub retiró GitHub Models el 2026-07-30. `OpenAICompatibleProvider.gitHubModels(apiKey:)` y la sobrecarga de `cloudTargets` que acepta `gitHubModelsModel:` están marcadas como `unavailable` (un error de compilación que nombra las alternativas), y `cloudTargets` ya no lee la cuenta `cloud.github-models` del llavero. Una clave ya guardada ahí se queda hasta que la borres con `KeychainStore.delete(for: "cloud.github-models")` (los ajustes de Hybrid de la app de ejemplo ofrecen un botón).

## Elegir un solo destino (`AskTargetResolver`)
{: id="pick-one-target-asktargetresolver" }

Para una pregunta única, `AskTargetResolver.resolve` convierte la elección de un proveedor en un solo `RemoteTarget`. Es lo que usa `tonamox ask`, y es una función pura: le pasas el entorno, un lector del llavero y los proveedores locales detectados, así que no hace ninguna E/S por su cuenta.

```swift
import TonamoxCore

let target = try AskTargetResolver.resolve(
    .auto,                                        // .auto / .local / .openAI / .anthropic / .gemini
    environment: ProcessInfo.processInfo.environment,
    readKey: KeychainStore.read(for:),            // read only for .openAI / .anthropic / .gemini
    localProviders: await LocalProviderDetector.detectAll())
let result = try await HybridEscalator().escalate(
    to: target, context: "", question: prompt, redactPII: !target.isLocalNetwork)
```

Sin `baseURL:`, `.auto` y `.local` devuelven tu llama-server; si no, Ollama; si no, Magnitude; y nunca un destino en la nube. Lanzan `AskTargetResolver.Failure.noLocalProvider` cuando no hay ninguno en ejecución. `.openAI` / `.anthropic` toman la clave de `OPENAI_API_KEY` / `ANTHROPIC_API_KEY` y, si no está, del llavero; `.gemini`, de `GOOGLE_API_KEY`; si no, de `GEMINI_API_KEY`; si no, de `cloud.gemini` en el llavero. Sin clave, cada uno lanza `.missingAPIKey`. `baseURL:` (con `model:`) apunta a cualquier servidor compatible con OpenAI; un host de loopback o de una red privada recibe el origen `.localNetwork(.llamaServer)`, y cualquier otro host, `.cloud`. Cada `Failure` tiene un `errorDescription` que dice qué hacer a continuación.

## Escalada por pasos (orquestación de agentes)
{: id="per-step-escalation-agent-orchestration" }

La escalada no es solo para la respuesta de nivel superior. En `AgentCrew`, el borrador local del paso Architect pasa por `routeAndEscalate(localAnswer:)` y solo escala cuando parece débil; los pasos Extractor, Reviewer y Reporter siempre se quedan en local. Reutiliza los mismos mecanismos de consentimiento y de costes, y aplica la redacción de datos sensibles para todos los destinos, incluida la red local, diga lo que diga el `piiRedaction` de la política (`EscalationPolicy.forTaskEgress`). Falla de forma segura (fail-closed): cualquier error, una decisión de *quedarse en local* o una respuesta que queda vacía sin su razonamiento conservan el borrador local; el razonamiento nunca forma parte del informe. Los destinos vienen de la detección por defecto, así que solo escala a un llama-server, Ollama o Magnitude en el mismo equipo, o a una clave de nube.

Las notas del Reviewer van como contexto, enmarcadas como datos no fiables y ajustadas al presupuesto del destino. Lo que leyó la ejecución limita la escalada:

- En cuanto una herramienta ha devuelto pasajes de documentos, turnos recuperados o texto de la web (o el mensaje de una búsqueda fallida), la ejecución queda contaminada (tainted): se ofrece, nunca se envía por sí sola, ni siquiera a un servidor de la red local con `.autoWithConsentMemory`. Al Extractor se le indica que llame a `queryDocuments` y `recallPastTasks` en cada ejecución, así que, si hay documentos o ejecuciones anteriores que coincidan, ese modo pregunta cada vez, y el `DenyingConsentGate` por defecto conserva entonces el borrador local.
- Una ejecución que leyó tanto texto de la web como documentos o turnos recuperados nunca escala, y no se pregunta a nadie: el consentimiento no cuenta como barrera.

El pipeline reutilizable está en el módulo **`TonamoxAgents`** (requiere iOS 27 / macOS 27 / visionOS 27 y el SDK de Xcode 27):

```swift
import TonamoxAgents

let crew = AgentCrew(store: .shared, library: .shared)
// Inject the escalation policy + consent gate; the Architect step escalates when weak.
await crew.run(topic: "Q3 security posture", policy: policy, consent: myConsentGate)
```

Los agentes llaman a tres herramientas de FoundationModels de solo lectura: `queryDocuments` (el Extractor y el Reviewer), `readAgentMemory` (las salidas anteriores de esta ejecución) y `recallPastTasks` (turnos de ejecuciones anteriores de `AgentCrew:`). `queryDocuments` usa `DocumentLibrary.search(_:topK:)`, así que necesita la biblioteca abierta y configurada con un proveedor de embeddings, pero ningún modelo GGUF o MLX cargado: Apple Intelligence es el único modelo en memoria. Una herramienta pide de 1 a 4 resultados, y la cantidad se ajusta a ese intervalo. El contenido de una herramienta se limita a 1,200 escalares Unicode (unos 1,500 con el marco): cada resultado de la lista, con el título de su documento o el tema de su tarea cortado a 60, recibe una parte igual para que se muestren todos, y lo que siga siendo más largo se corta por el medio. El contenido se enmarca como datos no fiables (sin secuencias de escape, caracteres invisibles ni selectores de variación, y con líneas delimitadoras aleatorias). Cada paso del equipo de agentes recibe un conjunto fijo de herramientas (`CrewToolbox`).

La búsqueda web está desactivada salvo que la app anfitriona pase `run(..., webSearch: WebSearchConfiguration(source:approver:))`. Entonces el Extractor y el Reviewer reciben también `searchWeb`, que solo acepta una consulta. La ejecución crea una sola `WebSearchSession`, así que al `WebSearchApprover` de la app anfitriona se le pregunta una vez, en la primera búsqueda, y otra vez solo cuando se agota el cupo autorizado; una negativa vale para toda la ejecución. Cada búsqueda pide al menos dos páginas de resultados (una fuente puede tener solo una), que cuentan como una sola búsqueda, y devuelve texto no fiable enmarcado. Cada búsqueda se escribe en la memoria de la ejecución como `WebSearchLog` y se publica en `crew.webSearchLog`. Tonamox incluye una fuente real, `BraveWebSearchSource`, que necesita tu propia clave ([Búsqueda web (Brave)]({{ '/guide/web-search' | relative_url }})), y `ScriptedWebSearchSource` para pruebas; consulta [Búsqueda web]({{ '/api/core' | relative_url }}#web-search).

La app de ejemplo Tonamox Remote (TonamoxTerminal) tiene un interruptor **Búsqueda web** en **Añadir al chat** › **Configuración**, desactivado por defecto. Solo se muestra cuando la app tiene una fuente de búsqueda web, algo que se decide en cada lectura: con una clave API de Brave Search guardada en **Proveedores**, `BraveWebSearchSource` ([Búsqueda web (Brave)]({{ '/guide/web-search' | relative_url }})); sin ella, las compilaciones de publicación (release) no tienen ninguna y las compilaciones DEBUG usan un `ScriptedWebSearchSource` llamado «Simulada (DEBUG)» que genera resultados de ejemplo en el dispositivo. Con el interruptor activado, cada mensaje escrito abre primero «¿Buscar en la web?», que muestra la fuente, la consulta exacta que saldría del dispositivo (`WebSearchApprovalRequest.query`), las páginas por búsqueda, cuántas búsquedas cubre la aprobación y la nota de la fuente sobre la salida de datos. Con **Buscar**, el turno ejecuta `WebSearchTurn.run` con `WebSearchLimits.chatTurn` (una búsqueda, dos páginas de resultados); los resultados no fiables, ya formateados, van en el mensaje del usuario antes de la pregunta, nunca en las instrucciones del sistema, y la transcripción muestra qué se envió, a qué fuente, cuántas páginas se obtuvieron, y cuántos resultados y qué hosts recibió el modelo (`WebSearchDigest.shownResults`, seis como máximo, en la forma «6 de 20 resultados» cuando la fuente devolvió más). Un turno detenido después de la búsqueda dice que los resultados no se usaron. **No buscar**, un fallo o una consulta vacía llevan a una respuesta sin resultados web, y se indica. Con el interruptor desactivado, no se pregunta nada y nunca se llama a la fuente. Las preguntas del Modo Test, los turnos de **Pegar salida del ordenador**, los turnos con imágenes y la batería de pruebas de capacidades nunca buscan.

Los resultados web pueden contener instrucciones dirigidas al modelo, así que el chat añade protecciones deterministas:

- **Marca web.** Una respuesta cuyo prompt contenía resultados guarda un `WebTurnMark` en su `TerminalEntry` (`webOrigin`), que se establece a partir de `WebSearchTurnResult.searched(.results, _)`, nunca del texto de la respuesta. Un turno de **Pegar salida del ordenador** rastreado por su ticket de red toma la marca de esa línea; para cualquier otro pegado se aplica el criterio más seguro (fail-closed, `PasteWebInheritance.webOrigin(command:replies:)`): la respuesta marcada más reciente que propuso el comando indicado o, si no la hay, la respuesta marcada más reciente de la sesión, porque un pegado desde el portapapeles o una captura antigua no demuestra nada sobre el origen de la salida. La respuesta de ese turno también se marca, así que la marca se encadena. Las líneas de captura que crea la app nunca se marcan. Una respuesta marcada muestra «Respuesta con resultados web», y su texto y su razonamiento no se pueden seleccionar.
- **Confirmación en cada envío.** Cada línea de una respuesta marcada muestra «De resultados web» y pregunta en cada toque de **Escribir por USB**, del teclado Bluetooth y de **Copiar para pegar**, incluido el primero. `WebTurnMark.matches(command:)` solo añade «Coincide con el resultado [n] (host)» cuando un host, una URL o un paquete de la línea aparece en un resultado y no en la pregunta. Las líneas que suben datos, copian a otro host, abren `nc`/`ncat`/`socat`, ejecutan `ssh host command`, instalan paquetes (pip, uv, pipx, uvx, npm, npx, yarn, pnpm, pnpx, bun, bunx, brew, gem, cargo, go), leen el llavero o quitan el indicador de cuarentena (`RiskyCommandRules.egress(_:)`, `EgressRule`) preguntan de la misma forma en todos los turnos. Ambos casos son un `LineCaution` en `OutgoingLine`, calculado solo a partir de la línea original, así que el sufijo `| curl --data-binary @-` de la propia app nunca lo activa. No son identificadores de `RiskyRule` del protocolo: el ayudante del Mac nunca los ve, así que el teléfono vuelve a comprobar antes de enviar, y `KeyboardTypingPlan.make` y `ClipboardCopyPlan.make` rechazan una línea cuya advertencia no se confirmó en su diálogo. Las líneas de comandos no se pueden seleccionar, así que Copiar y Compartir del menú de edición no pueden saltarse el diálogo ni la caducidad del portapapeles.
- **Markdown sin conexión.** Todas las respuestas se dibujan con `OfflineStructuredText`, cuyos cargadores de imágenes y emojis de Textual nunca acceden a la red ni al disco: `![x](https://…)` muestra «[Imagen no cargada: x]» y no descarga nada. Los enlaces se siguen descartando. Una prueba del Kit (`StructuredTextWrapperLintTests`) falla si alguna vista usa `StructuredText` directamente.
- **Modelos sin filtros de seguridad.** Con una opción marcada como «Modificado: sin filtros de seguridad» (o un identificador de modelo remoto que `ModifiedModelHeuristic` señala), el turno nunca busca; se conserva el estado guardado del interruptor y la fila dice por qué. Los resultados solo van al modelo con el que empezó la búsqueda (`WebSearchChatPolicy.mayAnswerWithResults`): cambiar de modelo mientras se ejecuta descarta el turno con un aviso.

Límites conocidos: el texto de las respuestas sin marcar se puede seleccionar; los comandos fuera de un bloque de shell delimitado no son líneas (en una respuesta marcada solo reciben el aviso); pegar una respuesta en otra app de Markdown puede cargar imágenes allí; el contenido de **Pegar salida del ordenador** solo recibe el escape de los tokens de control en GGUF; ninguna medida determinista detiene la persuasión en lenguaje natural.

## Orquestación (versión preliminar)
{: id="orchestration-preview" }

TonamoxCore tiene las piezas básicas para una tarea cuyos pasos se ejecutan en un motor local y, cuando hace falta, pasan a uno remoto. La app de ejemplo Tonamox Remote las usa en su [modo de tarea](#task-mode-in-tonamox-remote). Se han ejecutado con componentes simulados (fakes) y, en el simulador, con un remoto con respuestas predefinidas; todavía no con un modelo local real ni con un proveedor real.

- **`TaskContextStore`** (actor) guarda los valores `TaskEntry` de la tarea. Cada uno tiene una `Provenance` (`.user`, `.local`, `.remote`, `.tool`, `.web`) y unas `EntryLabels` (`Trust`, `Sensitivity`). Una entrada `.web`, o la de una herramienta que no es una `ToolClass`, es no fiable, indique lo que indique quien hace la llamada; `.documents` y `.recall` son privadas. La salida de un paso (`addOutput`) lleva la combinación (join) de las etiquetas de todo lo que leyó: las etiquetas solo suben, y el resumen de una entrada privada sigue siendo privado.
- **`TrifectaGuard`** rechaza un paso que lee entradas no fiables y privadas y que tiene un `EgressChannel` (motor remoto, búsqueda web, canal de escritura). Se ejecuta al planificar (`OrchestrationPlan.validate(sources:)`, que propaga las etiquetas por los pasos) y otra vez antes de cada paso. No se puede anular: una hoja de consentimiento no cuenta como barrera.
- **`EgressPlanBuilder.build`** convierte las entradas que envía un paso en un `EgressPlan`: rechaza las no fiables junto con las privadas, aplica la redacción antes de calcular el tamaño, reparte el `EngineBudget` (`contextWindow × keepRatio − answerTokens`, al menos 256 tokens) entre las entradas, acorta las fiables, y ajusta y enmarca cada una de las no fiables por separado, así que la compresión nunca elimina una línea delimitadora. Una entrada acortada en coreano o chino usa menos que su parte del presupuesto, porque cada uno de sus caracteres se cuenta como un token entero. `payload` es la petición exacta; `manifest` dice, por cada entrada, si fue entera, acortada u omitida, enmarcada o no, y cuántos datos sustituyó la redacción.
- **`CircuitBreakerRegistry`** mantiene en memoria un `CircuitBreaker` (cortacircuitos) por proveedor y modelo: 3 fallos de red (sin conexión, tiempo de espera agotado, host inaccesible, 429, 5xx) en 60 s lo abren durante 120 s, y un sondeo fallido duplica ese tiempo hasta un máximo de 600 s. La cancelación, un consentimiento rechazado y 401/402/403 no se cuentan. Los umbrales se tomaron de otro proyecto y aquí no se han medido.
- **`TaskOrchestrator`** ejecuta un `OrchestrationPlan` (`PlanStep`: rol, `EngineChoice`, los `InputSelector`, las `ToolClass` permitidas, `allowsEgress`). Los pasos locales pasan por tu `StepExecutor`; `RoutingRuleTable.standard` (gana la primera coincidencia) mantiene en local los pasos con imágenes y los `.local`, solo ofrece un paso contaminado cuyo disparador se activó o uno demasiado grande, y pasa un borrador local débil, o uno para el que se activó un `EscalationTrigger`, a `routeAndEscalate` con el contexto del `EgressPlan`, nunca con todo el historial. `TaskTally` enumera las llamadas remotas de la tarea, con un acierto de caché a coste cero. Una llamada de `offerStep` que falla o se detiene antes de cualquier salida no tiene entrada en el registro de costes: aun así aparece en la lista, con coste desconocido.
- Las filas de **`EscalationTrigger`**, las últimas de la tabla estándar, tratan como débil un borrador de alta confianza cuando el código ve un problema: el texto dice que falló («no pude», «failed to»…, `.suspiciousDone`), el mismo texto apareció por tercera vez (`.repeatedState(3)`), cuatro pasos seguidos no añadieron texto nuevo (`.noProgress(4)`) o pasaron diez pasos (`.reviewEvery(10)`). La política sigue decidiendo: con `.autoWithConsentMemory`, un paso no contaminado va al servidor de la red local sin preguntar. Un recuento que se alcanza en un paso que se salta la comprobación (`.local`, imagen, exceso de tamaño) se aplica en el siguiente paso que se comprueba. Los recuentos son valores iniciales, sin medir. `RoutingVerdict.firedTrigger` indica cuál se activó.
- **`offerStep`** (`TaskOrchestrator`) es para un paso planificado como remoto: sin borrador local ni tabla de enrutamiento, pero la protección, la política, el límite de gasto y el cortacircuitos se siguen aplicando, y se consulta al control de consentimiento en cada llamada que estos dejan pasar, también para la red local con `.autoWithConsentMemory`. Nunca ejecuta nada en el dispositivo: `RemoteStepResult` dice si el paso fue `.sent`, `.kept` (con el motivo) o `.stopped`, y qué se facturó.
- **`TaskConsentGate`** ve antes de la llamada todo el `EgressPlan`, incluido su manifiesto, y si el paso está contaminado, y puede responder que no se preguntó a nadie. `AllowanceConsentGate` envuelve el tuyo: la primera llamada no contaminada pide un cupo de tokens y de coste, las siguientes al mismo destino que caben en él pasan sin preguntar, y una que no cabe vuelve a preguntar. Para una llamada contaminada siempre se pregunta por separado. Usa un control por tarea.
- **`TaskRun`** ejecuta una `TaskTemplate` (un plan, más lo que hay que hacer cuando un paso remoto no recibe respuesta) y devuelve un `TaskRunResult`: cómo terminó, la última salida completada, un `TaskStepRecord` por paso, el recuento de llamadas y la traza. `.draftAndReview` redacta un borrador en el dispositivo y lo envía a corregir en remoto; si no se envía, el borrador es la respuesta. `.diagnoseOutput` saca un extracto de la salida pegada en el dispositivo y lo envía a un modelo remoto para que lo explique; si no se envía, ese paso también se ejecuta en el dispositivo. Detener la tarea nunca inicia una alternativa.
- **`RunTrace`** registra en memoria el objetivo, los pasos, las llamadas al motor (identificador de la llamada, instrucciones del sistema, uso solo cuando se informa), los manifiestos de salida de datos y los veredictos del usuario; `RunTraceExporter.export(_:to:)` escribe `steps.jsonl` y `review.json`, con un enmascaramiento en la medida de lo posible (secuencias de escape y caracteres invisibles, patrones de `PIIRedactor`, IPv4). Las rutas, los nombres de usuario, los nombres de host y los tokens en formatos desconocidos no se enmascaran.

Una petición contaminada nunca se envía sin preguntar: `routeAndEscalate(tainted: true)` y `RoutingInput.isTainted` convierten el `.escalate` a la red local de `.autoWithConsentMemory` en `.offer`, y su `.send` en `.ask`. Ambos son `false` por defecto.

Valores por defecto: la salida de datos de una tarea aplica la redacción para todos los destinos, incluido el equipo de la red local (`EscalationPolicy.forTaskEgress`); las entradas derivadas de la web solo llegan a un motor remoto en un paso sin ninguna entrada privada, y nunca automáticamente; la traza se queda en memoria y solo se escribe al exportar; el estado de la tarea está solo en memoria.

Todavía no se han creado: el planificador remoto y la valoración de los pasos de una tarea (`RunTrace` acepta veredictos; ninguna app los registra).

### Modo de tarea en Tonamox Remote
{: id="task-mode-in-tonamox-remote" }

El chip **Tarea** del campo de mensaje convierte un mensaje en una tarea de dos pasos en lugar de una sola respuesta. El texto escrito ejecuta `.draftAndReview`; **Pegar salida del ordenador** ejecuta `.diagnoseOutput`. El primer paso siempre se ejecuta en el modelo seleccionado, que debe ser uno del iPhone; con un modelo remoto seleccionado, no se puede iniciar una tarea.

- **Adónde va el segundo paso** se elige en el menú del chip: **Solo este iPhone** (la opción por defecto hasta que elijas otra), el servidor de tu red local, Claude o Venice. No se ofrece un servidor configurado cuya dirección no esté en la red local. Con **Solo este iPhone**, un borrador no se revisa, y una salida pegada se diagnostica en el iPhone. La elección se recuerda. Si la opción elegida está bloqueada (sin clave, envíos a la nube desactivados), la tarea se queda en el iPhone y dice por qué; nunca cambia a otro remoto.
- **Consentimiento.** El paso remoto siempre pregunta. La hoja muestra tu petición, las instrucciones del paso, lo que va con ellas y cuántos secretos se sustituyeron. Después de una salida pegada, la aprobación vale solo para esa llamada.
- **Qué sale.** Tu petición, las instrucciones del paso y la salida del primer paso. La salida pegada en sí no se envía, pero el extracto puede citar líneas de ella: lee el texto exacto en la hoja.
- **Si no se envía** (rechazado, denegado, fallido o con respuesta vacía), un borrador se muestra con «Sin revisar» y un diagnóstico se termina en el iPhone. Si lo detienes, se conserva el último paso terminado. Un extracto que se muestra por sí solo es texto sin formato: copia la salida pegada, así que ninguna de sus líneas recibe botones de comandos.
- **Límites.** Los pasos locales se dimensionan para la ventana que elegiste en **Contexto** o, si no elegiste ninguna, para la que se midió la última vez que se ejecutó el modelo, entre 2,048 y 4,096 tokens (2,048 cuando no se conoce ninguna de las dos). Un texto pegado largo conserva su final. Si el modelo se carga con menos espacio que ese, el paso se crea una vez más para 2,048 tokens y se marca como acortado. La petición en sí debe caber en 2,048 tokens, sea cual sea la ventana; una más larga no se puede enviar como tarea. Los pasos del iPhone se ejecutan sin pensamiento y con respuestas cortas, diga lo que diga el chip **Pensamiento**. Una tarea no busca en la web, no admite imágenes y no envía comandos al equipo. Cada plantilla hace como máximo una llamada remota, así que las llamadas posteriores del cupo y la pregunta por su límite todavía no se presentan; tampoco las filas de `EscalationTrigger`, que actúan en los pasos ejecutados mediante `runStep`.
- **Qué se guarda.** Solo la petición, la respuesta final y un aviso, más los avisos que puede añadir cualquier turno; con un texto pegado, también el texto que recibió el modelo, como en un turno de pegado normal. Los pasos se quedan en memoria y desaparecen con la conversación. Una conversación temporal no guarda nada, y no lee `ResponseCache` ni guarda nada en ella.
- **Exportación.** **Pasos de la tarea** › **Exportar** muestra lo que el enmascaramiento no cubre, y después escribe una carpeta con `steps.jsonl` y `review.json` (su lista `verdicts` está vacía) y abre la hoja para compartir. La copia temporal se borra cuando se cierra la hoja para compartir. Una conversación temporal no tiene exportación.

También en un chat normal, un comando que viene después de otro cuya salida conviene ver primero lleva una nota para que se envíe antes el anterior; sus botones no cambian. Si las dos últimas salidas que pegaste para un comando son iguales, **Escribir por USB** pregunta antes de volver a escribirlo; el teclado Bluetooth y la copia no lo hacen.

## Privacidad y coste
{: id="privacy--cost" }

- **Las claves propias (BYOK)** solo están en el llavero (`WhenUnlockedThisDeviceOnly`) y nunca se sincronizan con iCloud. Con un App Group configurado en iOS, las apps del grupo las comparten (consulta [Destinos en la nube](#cloud-targets-byok)).
- Se llama a tu **`ConsentGate`** antes de una escalada ofrecida, con el `target` (incluido `target.provider.retentionNote`), la `preview` (`CompressionResult`) y una `EscalationOffer`: el `reason` del enrutador, `projectedCostUSD` (`nil` cuando el modelo no tiene precio), `sessionSpentUSD`, `unpricedRecordCount`, `costCapUSD` y `payload`, la petición exacta: `systemPrompt`, `userMessage`, `maxTokens`, `redactionEnabled` y `redactedPIICount`. `preview` es `payload.compression`, cuyo `keptText` es el contexto tal como se envía. Un control debe implementar `requestConsent(target:preview:projectedCostUSD:)`. `routeAndEscalate` llama a `requestConsent(target:preview:offer:)`, cuya implementación por defecto rechaza `.costCapped` y pasa cualquier otra oferta al primer método; solo un control que implementa el método de la oferta ve la pregunta y las instrucciones del sistema. Tonamox no incluye ninguna interfaz de consentimiento; el `UIConsentGate` de la app de ejemplo (ajustes de Hybrid) implementa ambos y muestra el contenido exacto con su número de datos sustituidos, «Cost unknown» cuando es `nil`, el gasto de la sesión frente al límite y una advertencia cuando el envío lo supera.
- **`PIIRedactor`** quita los secretos y la PII evidentes del contexto y de la pregunta antes de la compresión, así que la división en frases no puede partir una dirección de correo. Las claves también se encuentran junto a texto en coreano o chino y a puntuación de ancho completo, sin espacio entre ellos. Sus patrones exigen formatos distintivos, así que el código fuente queda casi siempre como está, pero un literal largo asignado a un `…_KEY`, `…_TOKEN`, `…_SECRET` o `…_PASSWORD` en mayúsculas también se enmascara ahí ([qué sustituye]({{ '/api/core' | relative_url }})). Es solo una ayuda: cero sustituciones significa que no se encontró ningún patrón conocido, no que no haya ningún secreto. `routeAndEscalate` lo ejecuta según `policy.piiRedaction`; `escalate(to:)`, con `redactPII: true`. A las instrucciones del sistema nunca se les aplica la redacción.
- **Las estimaciones de tokens** antes de una llamada cuentan 4 caracteres por token, 4 tokens por cada 5 sílabas coreanas y 2 por cada 3 caracteres chinos ([detalles]({{ '/api/core' | relative_url }}#token-estimates)). No son el recuento de un tokenizador.
- **`CostLedger`** registra el uso de tokens y el coste de cada escalada. Los destinos de la red local cuestan exactamente $0. Un coste que el proveedor comunica en la respuesta (el `cost {usd, diem}` de Venice, leído en `TokenUsage.providerCost`; una parte negativa lo descarta) pasa a ser el `costUSD` de la entrada y prevalece sobre la tabla; `Record.costOrigin` dice cuál contiene una entrada (`.reported`, `.priceTable`, `.estimate`, `.localNetwork`, `.unknown`). Los precios integrados cubren solo los modelos de nube por defecto, `claude-sonnet-5-5` en `cloud.anthropic` ($2 de entrada / $10 de salida por 1M de tokens) y `gpt-4o` en `cloud.openai` ($2.50 / $10), como precios de lista aproximados. Cualquier otro modelo de nube (otro modelo de Anthropic u OpenAI, todos los modelos de Gemini, cualquier `OpenAICompatibleProvider` personalizado, una URL base pública de `AskTargetResolver`, cuyo identificador de proveedor es `custom.<host>` o `custom.<host>:<port>`) no tiene precio: su entrada tiene `costUSD == nil`, igual que cualquier llamada a la nube cuyo proveedor no informa del uso, o informa solo de uno de los dos recuentos de tokens. Una llamada que lanza un error después de haber transmitido texto o razonamiento (una cancelación, un stream interrumpido) también se registra, con el uso que el proveedor comunicó antes de fallar; si no lo hay, se registra con una estimación conservadora (`estimatedUsage`: la entrada estimada del contenido más `maxTokens`, `isEstimated == true`), con precio cuando el destino lo tiene, así que el límite de gasto la cuenta; el enrutador la sigue tratando como una entrada sin precio (el siguiente envío a la nube pregunta con `.costUnknown`). Una llamada que falla antes de cualquier salida no se registra. `sessionCostUSD` suma las entradas con precio desde que empezó la sesión, `unpricedRecordCount` cuenta las demás y `sessionRecordCount` cuenta ambas; `startNewSession()` los reinicia y conserva `records`. Los ajustes de Hybrid de la app de ejemplo muestran estos totales y un botón **Start new session**.
- **`ResponseCache`** evita pagar dos veces por una petición repetida. `HybridEscalator` usa como clave el `cacheIdentity` del proveedor (para `OpenAICompatibleProvider` y `AnthropicProvider`, el identificador más el esquema, el host, el puerto y la ruta de la URL base, nunca la clave API; y además, los `extraBodyFields`, `reasoningDialect` y `defaultReasoning` de un `OpenAICompatibleProvider` cuando están definidos), el identificador del modelo, el contenido completo: las instrucciones del sistema, el mensaje del usuario (contexto + pregunta) y `maxTokens`, una `temperature` distinta de la predeterminada, y el `reasoning` cuando el proveedor envía un campo para él. Pasa `temperature:` a `escalate` o `routeAndEscalate` para muestrear con un valor distinto de 0.7, y `reasoning:` (`RemoteReasoning`) para activar o desactivar el pensamiento o fijar un esfuerzo; suma antes su `outputAllowance` a `maxTokens` para que el límite de gasto lo incluya en el precio. Se guarda en memoria (64 entradas, FIFO, se vacía al reiniciar la app). Una respuesta que queda vacía al quitarle el razonamiento, como la de un modelo que gastó `maxTokens` pensando, no se guarda en caché, así que la misma petición se vuelve a enviar. `escalate(_:to:…usesResponseCache: false…)` no lee la caché ni guarda en ella, para una conversación que no debe dejar ninguna copia (la conversación temporal de Tonamox Remote).

Establece los precios en el registro de costes que usa tu `HybridEscalator` (`HybridEscalator(ledger:)`, `.shared` por defecto), en USD por 1M de tokens. Un precio específico de un modelo prevalece sobre uno de todo el proveedor:

```swift
import TonamoxCore

let ledger = CostLedger.shared
ledger.setPrice(TokenPrice(inputUSDPerMillion: 1, outputUSDPerMillion: 4),
                provider: "cloud.openai", model: "my-openai-model")
ledger.setPrice(TokenPrice(inputUSDPerMillion: 0.5, outputUSDPerMillion: 1.5),
                provider: "my-gateway")                  // every model of that provider
ledger.setPrice(nil, provider: "my-gateway")             // back to unpriced

let price = ledger.price(provider: "cloud.openai", model: "my-openai-model")
let escalator = HybridEscalator(ledger: ledger)
```

## Qué incluye
{: id="whats-included" }

| Área | Tipo(s) |
|---|---|
| Detección | `LocalProviderDetector`, `LocalProviderStatus` |
| Proveedores | `RemoteLLMProvider`, `OpenAICompatibleProvider` (llama-server / Ollama / Magnitude / OpenAI / Gemini), `AnthropicProvider` |
| Transporte | interno (`RemoteBackend` adapta un `RemoteLLMProvider` a `InferenceBackend`; no es API pública) |
| Enrutamiento | `EscalationRouter` (R1–R7), `EscalationPolicy`, `RoutingDecision`, `HybridEscalator`, `AskTargetResolver` |
| Compresión | `ContextCompressor` + `SelfInfoScorer` intercambiable |
| Privacidad y coste | `ConsentGate`, `KeychainStore`, `PIIRedactor`, `CostLedger`, `ResponseCache`, `NetworkMonitor` |
| Orquestación (versión preliminar) | `TaskContextStore`, `TrifectaGuard`, `EgressPlanBuilder`, `CircuitBreakerRegistry`, `OrchestrationPlan`, `RoutingRuleTable`, `TaskOrchestrator`, `TaskRun`, `TaskTemplate`, `TaskConsentGate`, `AllowanceConsentGate`, `RunTrace` |

Consulta también la [CLI]({{ '/guide/cli' | relative_url }}): `tonamox ask` resuelve su destino con `AskTargetResolver` y lo envía mediante `HybridEscalator.escalate(to:)`.
