---
layout: docs
title: Backends
description: "Cómo la arquitectura de dos backends de Tonamox elige entre MLX y llama.cpp/GGUF para cada modelo y dispositivo."
lang: es
source_rev: 3f5f9cee78578e9f5aff1c717ea565ff9c7c6bb7
source_hash: ae4f82043477dc5e
source_date: "2026-12-25"
search_exclude: true
---

# Backends
{: .no_toc id="backends" }

## Contenido
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## Descripción general
{: id="overview" }

Tonamox usa internamente dos motores de inferencia, que `BackendRouter` selecciona de forma automática:

| Backend | Motor | Formatos | Plataformas | RAM máxima (estimación) |
|---------|--------|---------|-----------|---------|
| `MLXBackend` | mlx-swift | `.mlx` | Dispositivos iOS + macOS (no el simulador) | ~1 – 20 GB |
| `LlamaCppBackend` | llama.cpp | `.gguf` | iOS + macOS, cuando el modelo cabe en la memoria | ~1 – 40 GB |
| `LayerStreamingBackend` | llama.cpp + mmap | `.gguf` | macOS, cuando no cabe; iPhone, iPad y Vision Pro rechazan el modelo | ~1 GB para un 7B–8B |

Los tres implementan el mismo protocolo `InferenceBackend`: tu código es idéntico sea cual sea el backend que se ejecuta. Después de cada generación, `Tonamox.lastGenerationStats` informa de los recuentos de tokens y los tiempos: MLX transmite los contadores de su runtime; los backends de llama.cpp cronometran el stream y estiman el prompt a partir de su texto renderizado y, con herramientas, también la salida (consulta [Estadísticas de generación]({{ '/api/core' | relative_url }}#generation-stats)).

{: .warning }
> La API es idéntica; el comportamiento, no. Las **herramientas** (`ModelManager.shared.load(_:tools:temperature:topP:experts:onProgress:)`, `TonamoxProfile.tools`) funcionan en los backends GGUF y en los modelos de texto MLX; con un modelo MLX de visión o de documentos, `ModelManager.load` y `TonamoxSession` lanzan `ModelConfigurationError.toolsUnsupported(.mlx)` antes de cargar nada. Los backends de llama.cpp son solo de texto (un argumento `image:` se ignora). Ambas familias pasan un historial de varios turnos con sus roles; los backends de llama.cpp lo renderizan con la plantilla de chat del propio GGUF (consulta [Conversaciones de varios turnos](#multi-turn-conversations-gguf)). Solo `LlamaCppBackend` hace cumplir un `constraint:` en `chat`/`stream`; MLX, la carga por capas (layer streaming) y el backend remoto lanzan `GenerationConstraintError.unsupportedBackend` (consulta [Generación restringida](#constrained-generation-gguf-only)). `TonamoxSession` hace cumplir `TonamoxProfile.outputSchema` en todos los backends: valida cada respuesta y vuelve a pedirla al modelo; en `LlamaCppBackend`, para un perfil sin herramientas, también decodifica cada respuesta con una gramática creada a partir del esquema (consulta [Gramáticas de esquema](#schema-grammars)); las demás API lo ignoran (consulta [Salida estructurada]({{ '/api/core' | relative_url }}#structured-output)). `TonamoxSession` carga el modelo con los valores `temperature` y `topP` de `TonamoxProfile.sampling` y usa su `maxTokens` en cada turno; `topK` y `contextOverride` no se aplican (consulta [Muestreo](#sampling-temperature-and-top-p)).

`BackendKind` también declara `.remote` y `.hybrid`, pero ninguna API de TonamoxCore los devuelve; la inferencia remota pasa por `HybridEscalator` (consulta [Inferencia híbrida]({{ '/guide/hybrid' | relative_url }})).

---

## Selección automática
{: id="automatic-selection" }

`BackendRouter` selecciona un backend cuando se inicializa `TonamoxEngine`:

```swift
// Internal to TonamoxCore, shown for illustration: TonamoxEngine calls it on init.
// From app code, call BackendRouter.recommendedBackend(for:) instead.
let backend = BackendRouter.selectBackend(for: model, sampling: sampling, tools: tools)
```

La lógica de enrutamiento:

```
model.format == .mlx
    → MLXBackend  (device or Mac; with tools, text models only)
    → UnavailableBackend for a vision or document model with tools
      (load throws ModelConfigurationError.toolsUnsupported(.mlx); the public paths throw it first)
    → UnavailableBackend on the iOS Simulator
      (load throws "MLX models can't run on the iOS Simulator")

model.format == .gguf
    iPhone or iPad with a chip before the A13
        → UnavailableBackend  (load throws UnsupportedGGUFChipError; ModelManager.load throws it before the download)
    mixture of experts that fits only with its experts on the CPU
        → LlamaCppBackend  (fitLevel is .marginal; the rest of the weights go to Metal)
    an expert cache is set and the model does not fit even with its experts on the CPU
        → UnavailableBackend  (load throws ExpertCacheError.tooLarge)
    fitLevel == .excellent / .good / .marginal
        → LlamaCppBackend  (full model loaded; Metal on device, CPU in the Simulator)
    fitLevel == .streamingRequired, on macOS
        → LayerStreamingBackend  (mmap; Metal)
    fitLevel == .streamingRequired, on iOS, iPadOS or visionOS
        → UnavailableBackend  (load throws TonamoxError.modelTooLarge; ModelManager.load throws it before the download)
    fitLevel == .tooLarge
        → LlamaCppBackend  (ModelManager.load refuses it first with TonamoxError.modelTooLarge)
```

Dos detalles del rechazo por carga por capas. Una mezcla de expertos que cabe con sus expertos en la CPU nunca se rechaza por ese motivo, ni tampoco una carga con `experts: .cpu` o `.cpuFirstLayers(n)`, que nunca carga por capas. Y en iPhone y iPad, un GGUF cuya entrada no tiene tamaño, como un `.localFile`, se juzga por el tamaño que se lee de su cabecera.

Para comprobar qué backend usará un modelo en el dispositivo actual:

```swift
import TonamoxCore

let kind = BackendRouter.recommendedBackend(for: .qwen35_4b_gguf)
// → .llamaCpp        when the whole file fits the device budget
// → .layerStreaming  when only streaming fits (macOS only)
```

`recommendedBackend` solo responde *qué motor*, no *si cabe*: un GGUF `.tooLarge` sigue dando `.llamaCpp`, y también uno que en un iPhone o iPad solo funcionaría cargando por capas. Comprueba antes `HardwareAnalyzer.assess(model).fitLevel.on(.current).isRunnable`.

---

## Muestreo (temperatura y top-p)
{: id="sampling-temperature-and-top-p" }

`ModelManager.shared.load(_:tools:temperature:topP:experts:onProgress:)` y los métodos de fábrica (`Tonamox.text(_:temperature:topP:onProgress:)`, `.vision`, `.specialized`) aceptan una temperatura y un top-p. Se mantienen durante toda la vida de la instancia; no hay un ajuste por llamada.

```swift
// Repeatable extraction: temperature 0 is greedy on both backends.
let llm = try await ModelManager.shared.load(.qwen35_4b_gguf, temperature: 0)
let total = try await llm.chat("Coffee 3.50, bagel 2.25. Reply with the total only.", maxTokens: 16)
```

| | `nil` (por defecto) | Temperatura 0 |
|---|---|---|
| GGUF (`LlamaCppBackend`, `LayerStreamingBackend`) | temperatura 0.7, top-p 0.95 | el muestreador de temperatura de llama.cpp conserva solo el token más probable |
| MLX | temperatura 0.7 (texto), 0.1 (visión), 0 (OCR / documentos); top-p desactivado (1) | `GenerateParameters.sampler()` devuelve `ArgMaxSampler` |

- **Por qué es por instancia:** una instancia conserva un solo ajuste, para que una instancia compartida nunca cambie mientras la usa otro código. Las instancias GGUF de un modelo comparten un contexto cargado, y cada turno pone en él sus propios valores antes de su primer token. Un modelo MLX se carga una vez por ajuste.
- **Caché:** `ModelManager` guarda en caché una instancia por modelo y ajuste, después de completar los valores por defecto: `load(model)` y `load(model, temperature: 0.7, topP: 0.95)` devuelven la misma instancia GGUF. Otro ajuste de un GGUF cargado es una instancia nueva sobre la misma carga: el modelo no se vuelve a leer y cuenta una sola vez para `memoryBudget`. Otro ajuste de un modelo MLX lo vuelve a cargar y cuenta dos veces. `evict(_:)`, `isLoaded(_:)` y `cancelLoad(_:)` actúan sobre todos los ajustes del modelo.
- **Las instancias que comparten un GGUF** también comparten su caché KV y se turnan: una espera a que termine la respuesta de la otra. Un turno con un ajuste distinto del anterior hace el prefill de su prompt entero. `release(_:)` sobre una deja el modelo cargado mientras otra lo use. Para tener un contexto aparte, usa `Tonamox.text(_:temperature:topP:onProgress:)`: es una segunda carga, fuera del presupuesto de memoria.
- **Validación:** una temperatura menor que 0, infinita o NaN lanza `ModelConfigurationError.invalidTemperature`; un top-p fuera de `0 < topP <= 1` lanza `.invalidTopP`. Ambos se lanzan antes de descargar o cargar nada.
- Las **llamadas restringidas** se ejecutan en un cliente dedicado con la temperatura y el top-p de la instancia.
- **A temperatura 0** en GGUF, la penalización por repetición (1.1 sobre los últimos 64 tokens) no tiene efecto, porque LocalLLMClient la aplica después del muestreador de temperatura. La decodificación greedy puede repetirse; ajusta `maxTokens` teniéndolo en cuenta.
- `TonamoxSession` carga su modelo con `TonamoxProfile.sampling.temperature` y `.topP` (`SamplingParams.default` es 0.7 / 0.95; `.precise`, 0.2 / 0.95). En MLX eso activa el top-p, a diferencia de un `load` sin más.

---

## Backend MLX
{: id="mlx-backend" }

Se usa para todos los modelos en formato `.mlx`: en el catálogo, desde Qwen3.5 0.8B Vision (Fast) (~0.6 GB) hasta Gemma 4 E2B (UD 4-bit) (~4.2 GB). Si uno cabe en un dispositivo concreto lo decide `HardwareAnalyzer.assess(_:)`.

**Características:**
- Se ejecuta por completo en la GPU de Apple Silicon mediante Metal
- Los pesos del modelo se cargan en la memoria unificada como arrays de MLX
- Admite generación de texto y modelos de visión (multimodales)
- Caché de la GPU proporcional al tamaño de los pesos del modelo (~1/12 de los pesos), limitada al intervalo 128 MB – 512 MB
- Caché KV limitada por `HardwareAnalyzer.recommendedContextWindow(for:)` (`maxKVSize`). Más allá de ese límite, MLX sobrescribe los tokens más antiguos sin ningún error, algo que indica `Tonamox.lastContextOverflow`. Arquitecturas como los modelos de texto Qwen 3.5, Gemma 3 y 4, y LFM2 crean sus propias cachés e ignoran el límite (consulta [Memoria]({{ '/guide/memory' | relative_url }}#mlx-kv-window))
- 20–45 tokens/segundo con modelos de ≤4B en iPhone 15 Pro / Mac de la serie M
- Los modelos de texto ejecutan las llamadas a herramientas con el mismo bucle que los backends GGUF; los modelos de visión y de documentos con herramientas lanzan `ModelConfigurationError.toolsUnsupported(.mlx)` desde `ModelManager.load` y `TonamoxSession` (consulta [Caché del prompt y rondas de herramientas](#prompt-cache-and-tool-rounds-mlx))
- Un modelo de texto conserva la caché KV de su última generación y hace el prefill solo de la parte del prompt siguiente que esa caché no contiene (consulta [Caché del prompt y rondas de herramientas](#prompt-cache-and-tool-rounds-mlx))

**Cuándo se usa:** con cualquier entrada del catálogo cuyo `format` sea `.mlx`: Qwen3.5 (texto, visión, OCR, código, Heretic), MiniCPM5, Granite 4.2, Gemma 4 E2B, Nemotron 3 Nano, MedGemma 1.5.

### Caché del prompt y rondas de herramientas (MLX)
{: id="prompt-cache-and-tool-rounds-mlx" }

- **Caché del prompt:** la generación de un modelo de texto conserva su caché KV y los tokens exactos que esta contiene: el prompt y todos los tokens muestreados, incluido el token de parada. El prompt siguiente se compara con ellos token a token; la caché se recorta al prefijo más largo que comparten, dejando al menos un token del prompt, y solo se hace el prefill del resto. Un prompt que no comparte nada, una caché que alguna capa no puede recortar (las capas recurrentes de Qwen 3.5, o una capa de ventana deslizante de Gemma 3 cuando la conversación ya no cabe en su ventana) y un prompt que alcanza o supera `maxKVSize` reciben una caché nueva y un prefill completo. Los modelos de visión y de documentos, y una llamada con una imagen, siempre hacen el prefill completo. No hay un interruptor público.
- **Qué ahorra:** en una conversación greedy de 8 turnos con Qwen3 0.6B de 4 bits en un M1 Pro (cuatro ejecuciones de `swift test`), 7 prompts reutilizaron la caché, no se repitió el prefill del 86 % de los tokens de los prompts y el prefill tardó 0.46–0.61 s en total, frente a 1.44–1.80 s sin la caché (el turno 8, 494 tokens: 53 ms frente a 321 ms en la primera ejecución). Una plantilla que reescribe los turnos anteriores del asistente detiene la reutilización en el punto donde los reescribe: Qwen3 quita el bloque `<think>` de las respuestas anteriores, así que cada turno vuelve a hacer el prefill de la respuesta anterior y del turno nuevo del usuario.
- **Los mismos tokens, no siempre el mismo texto:** cuando todos los tokens reutilizados pasaron por un prefill (como entre turnos de Qwen3, cuya plantilla quita el bloque de razonamiento de la respuesta anterior), un acierto deja la caché igual que un prefill completo dividido en ese mismo token, y la respuesta coincide con la de ese prefill bit a bit. Los tokens de respuesta reutilizados (en las rondas de herramientas, o con plantillas que conservan la respuesta literal) mantienen los K/V que escribieron sus pasos de decodificación. Los resultados en fp16 también dependen de cómo se divide un prompt en lotes, así que una respuesta greedy puede apartarse de la de un prefill completo sin dividir después de unas decenas de tokens: en esa conversación difirieron 4 de 8 respuestas, tantas como al cambiar solo el tamaño de los fragmentos del prefill, sin reutilización.
- **Memoria y estadísticas:** la caché sigue reservada entre generaciones y ocupa tanto como el KV de la conversación; `unload()`, y por tanto una expulsión, la libera. En un acierto, `lastGenerationStats.promptTime` abarca solo los tokens del prefill, `promptTokens` cuenta el prompt entero y `cachedPromptTokens`, la parte reutilizada; `prefillTokensPerSecond` divide solo los tokens del prefill (`evaluatedPromptTokens`) entre `promptTime`. Para medir un prefill completo, expulsa el modelo (`ModelManager.shared.evict(_:)`) y vuelve a cargarlo.
- **Con herramientas:** un modelo de texto cargado con herramientas ejecuta el bucle que se describe más abajo para GGUF y en [Llamada a herramientas]({{ '/api/core' | relative_url }}#tool-calling-gguf-and-mlx): rondas de `toolLoop` (1 por defecto), `ToolEvent`, `lastToolTurn`, resultados `{"error": …}`, salida JSON con las claves ordenadas y un solo `maxTokens` para todas las respuestas del turno, en el que cuentan todos los tokens generados, incluido el texto de las llamadas.
  - **Análisis de las llamadas:** se usa el analizador de mlx-swift-lm para el formato que deduce del `config.json` del modelo (`model_type`), o JSON en etiquetas `<tool_call>` cuando no deduce ninguno. Un modelo que escribe otro formato no obtiene llamadas, y el texto de su llamada se transmite como texto. Con los formatos con etiquetas (JSON en `<tool_call>`, xmlFunction, gemma…), una llamada cuyo texto no se puede analizar se descarta: ni se ejecuta ni se muestra. Con el formato sin etiquetas de Llama 3 (Llama 3.2 1B y 3B, que ya no están en el catálogo), un `{…}` que no se puede analizar se transmite como texto, y el texto que sigue a un `{` que nunca se cierra se pierde al final de la respuesta. Se ejecutan todas las llamadas de una respuesta, incluidas dos a la misma herramienta.
  - **Qué ve el modelo:** las herramientas llegan a la plantilla de chat como `tools`, sin instrucciones propias de Tonamox, así que un modelo cuya plantilla ignora `tools` nunca sabe que existen. Una ronda se devuelve como un turno del asistente con `tool_calls` y un turno `tool` por resultado (con `tool_call_id` y `name`); cuando la plantilla lanza un error con eso, todas las rondas del turno van como un solo turno del asistente con texto `<tool_call>` y `<tool_response>`. Cada respuesta renderiza la conversación entera, y la caché del prompt hace el prefill solo de lo que no contiene: en la prueba con un modelo real, la respuesta posterior a una ronda reutilizó 149 de los 200 tokens de su prompt. Comprobado solo con Qwen3 0.6B de 4 bits.
  - **Cancelar** mientras se ejecuta una herramienta cancela su tarea y lanza `CancellationError`; cancelar durante una respuesta la corta, y el turno devuelve el texto generado hasta ese momento. Si se cancela antes de que empiece una respuesta, también mientras espera a otra generación con los mismos pesos, el turno lanza `CancellationError` sin decodificar esa respuesta. Después, nada sigue decodificando.
- **Pesos compartidos:** cuando hay en caché una instancia del mismo modelo, `ModelManager.load(_:tools:)` ejecuta la instancia con herramientas sobre los pesos de aquella, en lugar de cargar una segunda copia. Las dos generan de una en una, y los pesos permanecen en memoria hasta que se liberan ambas.
- **Cancelación:** una llamada cancelada antes de empezar, o mientras espera a otra generación con los mismos pesos, lanza `CancellationError` sin hacer el prefill ni tocar la caché del prompt, con herramientas o sin ellas. Si se cancela durante una respuesta, corta la respuesta y devuelve el texto generado hasta ese momento.

---

## Backend LlamaCpp
{: id="llamacpp-backend" }

Se usa para los modelos `.gguf` cuando el archivo completo cabe en la RAM disponible.

**Características:**
- Usa `LocalLLMClient` → llama.cpp internamente
- Todas las capas en la GPU con Metal (el valor por defecto de llama.cpp) en un Mac o un dispositivo iOS; solo CPU en el simulador
- Ventana de contexto: `HardwareAnalyzer.recommendedContextWindow(for:)` la calcula a partir del coste KV con GQA del modelo (por tipo de capa cuando la entrada tiene `kvLayers`) y de la memoria que queda después de los pesos (con una reserva de 0.4 GB): el mayor múltiplo de 512 que cabe, nunca por debajo de 1024 ni por encima de 32768 en macOS / 8192 en iOS, y con el `maxContextLength` de la entrada como tope. Las entradas sin metadatos KV (`kvHeads == 0`) recurren a 8192 (Mac con ≥32 GB), 4096 (Mac con menos memoria), 2048 (iOS con ≥8 GB) o 1024.
- Hasta 8 hilos en macOS, hasta 4 en iOS
- 8–20 tokens/segundo en Mac de la serie M, según el tamaño del modelo

**Cuándo se usa:** con los modelos GGUF que caben en el presupuesto de memoria de la app: todos los GGUF del catálogo con los ~10.7 GB estimados para un Mac de 16 GB, y los que tienen hasta ~2.5 GB de pesos con los ~3 GB de un iPhone de 6 GB con el entitlement.

```swift
// On a Mac, Qwen3.5 4B (GGUF, ~2.8 GB) loads in full with this backend
let llm = try await ModelManager.shared.load(.qwen35_4b_gguf)
```

### Conversaciones de varios turnos (GGUF)
{: id="multi-turn-conversations-gguf" }

Ambos backends de llama.cpp tratan cada llamada (`chat`, `stream`, `chat(_:in:)`, `stream(_:in:)`, `generate(messages:)`) como un turno sobre la conversación entera, y el modelo permanece cargado. Un turno cuyo prompt renderizado empieza exactamente con el texto que la caché KV contiene del turno anterior decodifica solo el resto; uno que comparte solo una parte de ese texto puede conservar la caché hasta un token especial marcado (consulta **Reanudar un prompt modificado** más abajo); cualquier otro turno empieza con la caché KV y el lote de decodificación vacíos (consulta **Reutilizar la caché KV** más abajo). La versión fijada de LocalLLMClient (0.5.0) nunca vaciaba la caché cuando un prompt nuevo no extendía el que estaba en ella, así que la caché crecía en cada turno hasta que el contexto se desbordaba (hacia el turno 8 con 1024 tokens) y los turnos posteriores fallaban o abortaban; la corrección que necesita el proyecto original (upstream) está preparada como `contrib/localllmclient/0004`. Tonamox compara el texto por sí mismo y vacía la caché cuando no puede conservar nada de ella.

- **Roles:** el historial se renderiza con el `tokenizer.chat_template` del GGUF y sus tokens especiales (`bos_token`, `eos_token`, …), leídos del archivo tal como los resuelve llama.cpp, con el mismo motor Jinja y las mismas estructuras de mensaje que usa la entrada `.chat` de LocalLLMClient. Una sola llamada a `chat(_:systemPrompt:)` envía las instrucciones del sistema como un turno del sistema, no como texto dentro del turno del usuario. Un GGUF sin plantilla recibe una transcripción con `System:` / `User:` / `Assistant:`. Se quita un salto de línea al final de la plantilla, como hace Jinja de Python (los renderizadores de Hugging Face y de llama.cpp) y no hace swift-jinja: el prompt de Qwen2.5 termina en `<|im_start|>assistant\n`, donde antes terminaba con un segundo salto de línea.
- **Lo que acepta cualquier plantilla:** todos los turnos del sistema (incluido un resumen de `summarizeAndPrune`) se fusionan, en orden, en un solo turno del sistema al principio; los turnos del asistente anteriores al primer turno del usuario se unen al texto del sistema; los turnos consecutivos del usuario o del asistente se fusionan; los turnos vacíos del asistente se descartan. Una plantilla que rechaza el rol del sistema (Gemma 2) o que deja vacía una parte de la conversación al renderizarla recibe el contenido como cadenas simples; si eso también falla, el texto del sistema va al principio del primer turno del usuario.
- **Desbordamiento:** cuando el historial renderizado no cabe en el contexto, se descartan sus intercambios más antiguos hasta que quepa; el turno del sistema y el turno más reciente del usuario siempre se conservan. LocalLLMClient no expone ningún tokenizador, así que el primer desbordamiento cuesta un prefill rechazado; con él, el backend aprende una proporción de tokens por byte y, a partir de entonces, recorta antes del prefill y deja espacio para la respuesta (`maxTokens`, como máximo una cuarta parte del contexto). Cada carga del modelo empieza sin esa proporción, incluidas una expulsión y una nueva carga en iOS, así que, hasta su primer desbordamiento, un historial que cabe pero deja menos espacio que `maxTokens` recibe una respuesta cortada al final del contexto, sin ningún error. El caso habitual es reanudar una conversación guardada: `chat(_:in:)` envía hasta `maxContextTokens` (3072 por defecto), más que los 1024 o 2048 tokens a los que recurre iOS cuando ni la entrada ni la cabecera del archivo dan metadatos KV, y más que los 1024–4096 tokens que recibe una mezcla de expertos con sus expertos en la CPU. Con un contexto pequeño, pasa un `maxContextTokens` que deje espacio para `maxTokens`, con un margen, porque es una estimación (unos 4 caracteres por token, menos en coreano y chino). El recorte no se indica en `lastContextOverflow`. Un turno del sistema y un turno más reciente del usuario que por sí solos superan el contexto lanzan `LLMError.failedToDecode` (`context size exceeded`).
- **Reutilizar la caché KV:** después de una respuesta que terminó por sí sola (fin de la generación, o un contexto lleno), la caché contiene el prompt de ese turno y la respuesta. El turno siguiente la conserva cuando su prompt renderizado empieza exactamente con ese texto, byte a byte, y continúa con uno de los tokens especiales del modelo (`<|im_end|>` en las plantillas ChatML, leído de los tipos de token del GGUF): solo se decodifica el resto. El tokenizador de llama.cpp divide primero por los tokens especiales, así que el resto se tokeniza igual que al final del prompt entero (comprobado con el tokenizador del propio modelo en Qwen2.5 y SmolLM2).
- **Reanudar un prompt modificado:** un prompt que no extiende exactamente la caché la conserva hasta el último token especial marcado que comparten ambos textos, descarta el resto y decodifica solo desde ahí (una respuesta regenerada, un último mensaje editado). Las marcas se registran donde empieza la parte nueva de un turno que reutiliza la caché, en los últimos 8 tokens especiales de cada parte decodificada y en los fragmentos muestreados que son exactamente el texto de un token especial, así que una parte conservada puede contener tokens que el modelo muestreó en respuestas anteriores. Un turno sin nada residente (el primer turno, el turno posterior a una respuesta cortada, o con `reusesPromptCache` desactivado) hace el prefill en una sola decodificación sin marcas, como antes, porque los resultados de llama.cpp dependen de cómo se divide un prompt en lotes; por eso, regenerar la primera respuesta repite el prefill. Los modelos con estado recurrente (Mamba, RWKV e híbridos como Qwen 3.5, Qwen4 y LFM2) no pueden descartar parte de su caché: la conservan solo cuando el prompt la extiende exactamente y, si no, repiten el prefill completo, y cada prompt, o la parte nueva de uno, se decodifica sin marcas y sin dividirlo en los tokens especiales (uno largo sigue yendo en lotes). Se reconocen por la arquitectura de la cabecera del GGUF. En una arquitectura que no está en la lista, las marcas terminan en el primer corte que rechaza su memoria, salvo que el archivo tenga una ventana deslizante. Comprobado solo con una caché simulada; todavía no se ha ejecutado con un modelo real. En cualquier otro caso se repite el prefill del prompt entero con la caché vacía, como antes:
  - una respuesta cortada por `maxTokens`, `shouldStop`, una cancelación o el paso a segundo plano, o un turno que falló;
  - un historial que no lleva la respuesta exactamente como se devolvió (los métodos de historial de Tonamox la guardan tal como se devolvió), salvo que haya un token especial marcado en la parte que comparten ambos prompts;
  - un historial cuyo inicio cambió: un turno en el que el recorte por desbordamiento descarta más del historial antiguo que el turno anterior repite el prefill, salvo que haya un token especial marcado en la parte que comparten ambos prompts. La ventana `maxContextTokens` de `chat(_:in:)` alinea su turno conservado más antiguo a intervalos (stride) de hasta 4 turnos, así que su inicio no se mueve entre un desplazamiento y otro, y solo pierden la caché los turnos en los que se desplaza;
  - plantillas que reescriben los turnos anteriores del asistente (Qwen3 quita sus bloques `<think>`), con la misma excepción;
  - un GGUF sin tipos de token especial, y cualquier error al decodificar el resto (incluido un contexto que se desborda).

  Las llamadas restringidas se ejecutan en un cliente propio y dejan la caché como estaba. Un turno que reutiliza la caché conserva los tokens de la respuesta tal como se muestrearon y como llama.cpp los calculó, uno a uno; un prefill completo vuelve a tokenizar el texto de la respuesta (normalmente, no siempre, en los mismos tokens) y lo calcula en un solo lote, así que, a temperatura 0, un turno que reutiliza la caché puede elegir de vez en cuando un token distinto del que elegiría un prefill completo. Medido a temperatura 0: en Qwen2.5-0.5B Q4_K_M, respuestas idénticas en dos conversaciones de 10 turnos y 1 respuesta distinta en los 17 turnos con reutilización de una conversación de 22 turnos con un contexto de 1024, cuyo prompt tenía los mismos tokens en ambos casos (así que ahí la diferencia se debió al cálculo); en SmolLM2-360M, respuestas idénticas en las tres (`GGUFPromptReuseLiveTests`).
- **Coste:** un prefill completo crece de forma lineal con el historial: 1.28 s para un historial de 3038 tokens con Qwen2.5-0.5B Q4_K_M en un M1 Pro (unos 0.42 ms por token, medido con otras compilaciones en marcha); los modelos más grandes cuestan proporcionalmente más. Un turno que reutiliza la caché decodifica solo su parte nueva: después de unas instrucciones del sistema de unos 2,400 tokens, el tiempo hasta el primer fragmento se mantuvo en 48–81 ms durante 10 turnos, en lugar de 759–887 ms, y los 10 turnos tardaron 8.5 s en lugar de 15.2 s (mismo modelo y mismo equipo, 16–20 tokens nuevos por turno en lugar de 2,487–2,842; `GGUFPromptReuseLiveTests`).
- **Respuestas cortadas:** una respuesta terminada por `maxTokens`, una cancelación o el paso a segundo plano no afecta al turno siguiente. La decodificación se ejecuta en una tarea propia, así que la llamada retorna de inmediato; el turno siguiente espera hasta que esa decodificación se haya detenido (como máximo un token, o la parte del prompt que ya se entregó a la GPU; con una caché de expertos, el fragmento actual del prompt) y vacía del lote el token que dejó en cola.
- **Con herramientas**, un turno se ejecuta en **rondas**. Una ronda son todas las llamadas que pide una respuesta: las llamadas se ejecutan en el orden en que las escribió el modelo, y después el modelo vuelve a responder con sus resultados. El turno termina con una respuesta que no pide herramientas, con una respuesta cortada, o con una respuesta que pide herramientas después de `toolLoop.maxToolRounds` rondas (1 por defecto, tantas rondas como antes); esas últimas llamadas no se ejecutan y se comunican como `ToolEvent.roundLimitReached` y en `lastToolTurn.skipped`. Todas las rondas comparten el `maxTokens` del turno (consulta [Llamada a herramientas]({{ '/api/core' | relative_url }}#tool-calling-gguf-and-mlx)). Qué código lee las llamadas depende de cómo se pide al modelo que las escriba:
  - **Etiquetas `<tool_call>`**, alrededor de JSON (`<tool_call>{"name": …, "arguments": {…}}</tool_call>`) o alrededor de `<function=name><parameter=key>value</parameter></function>`: las plantillas sin compatibilidad con herramientas, que reciben la forma JSON de las instrucciones de herramientas inyectadas, y las plantillas que escriben una llamada de una de las dos formas, como la de Qwen2.5 (JSON) y la de Qwen4 (`<function=…>`; las de Qwen3.5 y LFM3 escriben la misma forma, sin probar), algo que se comprueba al cargar renderizando una llamada de muestra. Una plantilla `<function=…>` sin `<think>`, como la de Qwen3-Coder, se deja al analizador de LocalLLMClient (punto siguiente), porque sus modelos pueden omitir la etiqueta `<tool_call>`. El turno se ejecuta en el propio contexto de Tonamox, como un turno sin herramientas, y el analizador de Tonamox lee las llamadas: se ejecutan todas las llamadas de una respuesta, incluidas dos a la misma herramienta; un bloque `<tool_call>` que no es una sola llamada completa se queda en el texto visible con todo lo que lo sigue, y nada de ese texto se ejecuta, porque puede ser una llamada citada en un argumento; los argumentos llegan a la herramienta como JSON con las claves ordenadas. En la forma `<function=…>`, un parámetro que la herramienta declara como cadena conserva su texto exacto, y cualquier otro valor se lee como JSON (también `True`, `False` y `None`), o se pasa como cadena cuando no lo es. La forma `<function=…>` no se ha ejecutado con un modelo real por esta vía. La ronda se une a la conversación como la respuesta exactamente como la escribió el modelo, incluido su texto `<tool_call>`, seguida de un turno de herramienta por resultado. En una plantilla que renderiza los turnos de herramienta de forma nativa (la de Qwen2.5), el prompt de la respuesta siguiente continúa entonces desde la respuesta en un token especial y extiende la caché KV (consulta **Reutilizar la caché KV**). Eso se cumple mientras pueda ejecutarse otra ronda: la respuesta posterior a la última ronda permitida (con el valor por defecto de 1, la respuesta posterior a la primera ronda) se pide sin las instrucciones de herramientas y repite el prefill. En una plantilla sin compatibilidad con herramientas (las de SmolLM2 y Gemma 3), los resultados de cada ronda se unen al turno del asistente de la respuesta después de un salto de línea, no de un token especial, así que ninguna ronda extiende la caché, y tampoco lo hace Qwen4 después de una respuesta con razonamiento, porque su plantilla coloca ese razonamiento de otra manera. Un turno con rondas no deja nada que el turno siguiente pueda extender, porque la conversación conserva solo su respuesta. Esos prompts repiten el prefill salvo que haya un token especial marcado en la parte que comparten con la caché (consulta **Reanudar un prompt modificado**). `maxTokens` cuenta todos los tokens que escribe el modelo, incluidas sus llamadas. Una respuesta cortada detiene su decodificación, igual que sin herramientas.
  - **Otros formatos** (por ejemplo, los de Llama 3.1, Mistral y Gemma 4, y las plantillas que escriben los argumentos como XML fuera de `<tool_call>`) se ejecutan en un `LlamaClient` de LocalLLMClient y con su analizador, con el mismo renderizado y un inicio limpio en cada ronda: cada ronda vuelve a hacer el prefill de la conversación entera. LocalLLMClient conserva solo la primera llamada por nombre de herramienta en una misma respuesta (`LlamaClient.swift:119-124` en 0.5.0), y `maxTokens` cuenta solo el texto visible. El cliente decodifica en una tarea que nadie puede cancelar, así que una respuesta interrumpida retorna de inmediato, pero el turno **siguiente** espera hasta que esa decodificación llega al fin de la generación o llena el contexto (segundos en un modelo de 0.5B). Después de `unload()` (también tras una expulsión), el modelo permanece en memoria hasta que termina esa decodificación, así que volver a cargarlo mientras tanto mantiene dos copias, y un proceso que sale antes de que termine aborta en `ggml_metal_device_free`.
  - **Errores:** una herramienta que lanza un error, unos argumentos que no se pueden decodificar y un nombre de herramienta desconocido llegan al modelo como `{"error": "…"}`, y el turno continúa. `ToolLoopOptions(toolErrors: .failTurn)` hace que el turno lance un error en su lugar: el de la propia herramienta, el `ToolError.argumentDecodingFailed` de LocalLLMClient o `LLMError.invalidParameter`. Cancelar el turno mientras se ejecuta una herramienta cancela la tarea de la herramienta y lanza `CancellationError`.
  - **Qué ve el modelo:** la salida de una herramienta como JSON con las claves ordenadas (pares `key: value` ordenados por clave cuando la salida contiene un valor que JSON no admite, como un `Date`). Con una plantilla de chat que menciona `tools` (la de Qwen2.5, por ejemplo), cada resultado es un turno `tool` en el formato propio de la plantilla; por la vía de LocalLLMClient, las llamadas de la respuesta son un turno del asistente con `tool_calls`. Las demás plantillas, y cualquiera cuyo renderizado nativo lance un error, reciben cada ronda como un solo turno del asistente: las llamadas de la respuesta como texto `<tool_call>` y, después, cada resultado dentro de `<tool_response>` (la envoltura que LocalLLMClient da a un resultado), para que lo acepten las plantillas que exigen alternar turnos del usuario y del asistente, como la de Gemma 3. La reanudación propia de LocalLLMClient envía solo los resultados. Después de un resultado, las instrucciones de herramientas (el formato de llamada y las herramientas, con las claves ordenadas) se vuelven a enviar solo mientras pueda ejecutarse otra ronda; en una plantilla que no menciona `tools` son su única lista de las herramientas, así que una cadena puede pasar a otra herramienta en una ronda posterior.
  - **Límites:** el prompt de cada ronda se recorta como el primero, pero el turno más reciente del usuario y las rondas posteriores a él siempre se conservan, así que una salida de herramienta demasiado grande para el contexto hace fallar el turno con `LLMError.failedToDecode`.

---

## Generación restringida (solo GGUF)
{: id="constrained-generation-gguf-only" }

`chat` y `stream` aceptan un `constraint:` opcional que el muestreador de llama.cpp hace cumplir token a token:

```swift
let llm = try await ModelManager.shared.load(.qwen35_4b_gguf)

let json = try await llm.chat(
    "Return a JSON object with name and age for: Ana, 31.",
    maxTokens: 128,
    constraint: .json                                    // a JSON object at the root
)
let verdict = try await llm.chat(
    "Is 4 even? Answer yes or no.",
    maxTokens: 8,
    constraint: .grammar(gbnf: #"root ::= "yes" | "no""#)  // root defaults to "root"
)
```

| Backend | `constraint:` |
|---------|---------------|
| `LlamaCppBackend` | Lo hace cumplir |
| `MLXBackend` | Lanza `GenerationConstraintError.unsupportedBackend(.mlx)` |
| `LayerStreamingBackend` | Lanza `.unsupportedBackend(.layerStreaming)` |
| `RemoteBackend` | Lanza `.unsupportedBackend(.remote)` |

`.json` usa la gramática `json.gbnf` incluida en LocalLLMClient, cuya raíz es un objeto. Una `.grammar` en blanco, o que llama.cpp rechaza (error de sintaxis, regla sin definir, ninguna regla llamada `root`, recursión por la izquierda), lanza `GenerationConstraintError.invalidGrammar(root:)`.

### Por qué cada llamada tiene su propio cliente
{: id="why-each-call-gets-its-own-client" }

llama.cpp fija la gramática al crear un contexto, así que el contexto del modelo cargado no puede imponer ninguna. `LlamaCppBackend` ejecuta cada llamada restringida en un cliente dedicado y de corta duración, creado sobre el mismo archivo GGUF:

- **Contexto:** los bytes UTF-8 del prompt renderizado + `maxTokens` + 256, redondeado hacia arriba a un múltiplo de 256 (llama.cpp rellena hasta ahí de todos modos) y con un tope: `HardwareAnalyzer.recommendedContextWindow(for:)`, o la ventana que elegiste, o la de los expertos en el almacenamiento (expert offload) cuando el modelo la usa. Un token nunca abarca menos de un byte, así que, por debajo del tope, el prompt siempre cabe; el precio es reservar de más, porque el texto en inglés tiene en promedio varios bytes por token. Cuando se aplica el tope, la ventana puede llenarse antes de que termine la respuesta, y entonces la generación se detiene sin ningún error y corta la salida como lo hace `maxTokens`.
- **Muestreo:** la temperatura y el top-p de la instancia, y el número de hilos del modelo cargado. Sin herramientas.
- **Planificación:** las llamadas a un mismo backend, restringidas o no, se turnan en orden de llegada; el cliente dedicado se libera antes de que la llamada retorne, y el contexto del modelo cargado nunca se toca. Una llamada cancelada antes de su turno lanza `CancellationError` sin decodificar. Un turno de chat interrumpido puede estar terminando todavía su último token (con herramientas, decodificando hasta el fin de la generación) cuando empieza una llamada restringida; la llamada restringida se solapa con él en su propio contexto.

Medido en un M1 Pro (32 GB, macOS 26.7.1) con Qwen2.5-0.5B-Instruct Q4_K_M (491 MB), un prompt de ~150 bytes, `maxTokens: 128` y ~26 tokens generados (contexto dedicado de 768 tokens; la sesión principal se ejecutó con 8192). Otras compilaciones cargaban el equipo (carga media de 1 minuto de 146 al principio y 182 al final de la última ejecución; no se registró en las demás), así que las latencias deben leerse como límites superiores.

| | Medido |
|---|---|
| Crear el cliente dedicado, con la caché de páginas caliente y la sesión principal cargada | mediana 238 ms (220–281, n=7); 450 ms con más carga |
| Primera creación en un proceso nuevo, con el GGUF fuera de la caché de páginas | 549–1133 ms (n=3) |
| Primera creación en un proceso nuevo, con el GGUF en la caché de páginas | 260–499 ms (n=3) |
| `chat(constraint: .json)` de principio a fin | mediana 1.56 s (2.78 s con más carga), frente a 0.25 s (0.31 s) del mismo `chat` sin restricción |
| Solo el muestreo con la gramática | ~66–74 ms por token generado, además de la decodificación sin restricción |
| Cliente dedicado después de crearlo (sin generación) | +10 MB con la ventana de 768 tokens; de +94 a +97 MB si hubiera usado la ventana principal de 8192 tokens |
| Máximo por llamada restringida, por encima de la sesión cargada | primera llamada, de +145 a +157 MB; llamadas posteriores, de +82 a +152 MB |
| Memoria del proceso (footprint) después de 20 llamadas restringidas | de +94 a +141 MB por encima de la sesión cargada; deja de crecer después de ~13 llamadas (en ambas ejecuciones) |

La mayor parte de una llamada restringida es el muestreo con la gramática, no la creación del cliente: el cliente fijado pasa la gramática por todo el vocabulario (152k tokens en este caso) dos veces por token, y un cliente reutilizado paga lo mismo en la única llamada que le funciona. La memoria que permanece después de las llamadas es memoria liberada que el asignador conserva para reutilizarla (`vmmap` la muestra como regiones `MALLOC_LARGE`/`MALLOC_SMALL` vacías; `malloc_zone_pressure_relief` no devolvió nada de ella). Deja de crecer, pero en iOS cuenta para el límite de jetsam, igual que el máximo de cada llamada.

### Límites
{: id="limits" }

- `maxTokens` sigue cortando la salida, y un objeto JSON cortado no se puede analizar. Calcula el valor para el objeto entero. Alcanzar el tope del contexto lo corta de la misma manera, también sin ningún error.
- Una llamada restringida cancelada lanza `CancellationError`; nunca devuelve la salida parcial.
- El prompt se renderiza con la plantilla de chat del modelo, como en una llamada sin restricción, con las instrucciones del sistema en su propio turno, pero sin instrucciones de herramientas.
- Solo `chat(_:systemPrompt:maxTokens:constraint:)` y `stream(_:systemPrompt:maxTokens:constraint:)` aceptan una restricción; las vías con historial y con visión, no. `TonamoxSession` usa una internamente para el `outputSchema` de un perfil (más abajo).

### Gramáticas de esquema
{: id="schema-grammars" }

Para un perfil con un `outputSchema` y sin herramientas, `TonamoxSession` ejecuta todas las generaciones, incluidas las reparaciones, por la vía restringida descrita arriba, con una gramática GBNF que Tonamox crea a partir del esquema compilado. La validación y la reparación se siguen aplicando a todas las respuestas. MLX y la carga por capas mantienen solo la validación, igual que `TonamoxSession.usesSchemaGrammar = false`. Lo que hace cumplir la gramática se enumera en [la referencia de la API]({{ '/api/core' | relative_url }}#schema-grammars).

Medido con `GGUFSchemaGrammarLiveTests` en el mismo M1 Pro (32 GB, macOS 26.7.1): temperatura 0, el esquema de persona (`name`, `age` con `minimum: 0`), cuatro prompts de una frase, `maxRepairAttempts = 0`, dos ejecuciones por modelo. Los tiempos son el tiempo real transcurrido (wall clock) por llamada a `stream`. Otras compilaciones cargaban el equipo (carga media de 1 minuto de 5.5 después de la primera ejecución de Qwen y de 27–29 después de las segundas ejecuciones, cuyos tiempos están entre paréntesis), así que deben leerse como límites superiores:

| Modelo | Con la gramática | Solo validación |
|---|---|---|
| Qwen2.5-0.5B-Instruct Q4_K_M (vocabulario de 152k tokens) | 1.00–1.35 s (1.11–2.93 s); 4 de 4 respuestas cumplen el esquema; 12–18 tokens | 0.41–0.60 s (0.45–0.69 s); 4 de 4 lo cumplen; las mismas respuestas |
| SmolLM2-360M-Instruct Q4_K_M (vocabulario de 49k tokens) | 0.54–0.60 s (1.08–1.66 s); 4 de 4 lo cumplen; 18–20 tokens | 0.82–0.92 s (1.54–2.32 s); 0 de 4 lo cumplen: cada respuesta, de 58–61 tokens, repitió el esquema |

No se midió la memoria con las gramáticas de esquema; el máximo por llamada indicado arriba se midió solo con `.json`.

- La gramática fija el orden de los miembros (las propiedades obligatorias, en el orden de `required`), así que una respuesta puede empezar de forma distinta a como la escribiría el modelo por sí solo. Con `required: ["age", "name"]`, ambos modelos escribieron `age` primero.
- `maxTokens` sigue cortando una respuesta, y una cadena, un número o un objeto de forma libre pueden alargarse hasta que eso ocurra: con un prompt abierto y el esquema `{}`, Qwen2.5-0.5B repitió miembros hasta `maxTokens` (200). Una respuesta cortada no supera la validación y se repara.
- Los límites que la gramática no puede expresar (`maximum`, longitudes por encima de 64) siguen costando reparaciones.

---

## Backend de carga por capas
{: id="layer-streaming-backend" }

Se usa para los modelos `.gguf` que son demasiado grandes para cargarse de una sola vez pero pasan el control de la carga por capas (`.streamingRequired`). Solo se usa en un Mac: en iPhone, iPad y Vision Pro, el comprobador de compatibilidad y las sugerencias de modelos indican que un modelo así no funciona, y `ModelManager.load` lo rechaza antes de la descarga (consulta [Niveles de encaje]({{ '/guide/models' | relative_url }}#fit-levels)). Las cifras de iPhone que siguen describen el backend en sí; Tonamox no lo usa ahí.

**Cómo funciona:**

La carga tradicional de un LLM lee el modelo entero en la RAM antes de la inferencia. Con un archivo de Llama 3.1 8B de 4.7 GB en un iPhone de 6 GB (~3 GB para la app con el entitlement increased-memory-limit; ~1.5 GB sin él, y ahí 8B se rechaza), la carga completa es imposible sin que la app se cierre de forma inesperada.

La carga por capas usa **mmap**: el sistema operativo mapea el archivo en el espacio de direcciones virtuales, pero solo carga las páginas a las que realmente se accede. La inferencia procesa las capas del transformer de una en una:

```
Disk (GGUF file)
  → OS page cache (mmap, demand-paged)
    → Current layer weights (~130 MB)
    → Next layer prefetch (~130 MB)
    → Embedding table (~130 MB)
    → KV cache (~128 MB at 1024 ctx, ~256 MB at the 2048 default, GQA)
    → Activations + overhead (~80 MB)
─────────────────────────────────────
Total peak footprint: small and roughly constant, whatever the model's size
```

**Características:**
- Todas las capas en la GPU con Metal en un dispositivo (el valor por defecto de llama.cpp); solo CPU en el simulador. Los pesos se mapean con mmap (`use_mmap = true`), así que la memoria residente se mantiene baja.
- Ventana de contexto: 2048 tokens en iOS (4096 en macOS), que se elige al cargar y se reduce a 1024 cuando quedan libres 512 MB o menos por encima de un margen de 250 MB, y a 512 cuando quedan libres 256 MB o menos o el sistema operativo no informa del dato. Con presión de memoria (menos de 250 MB libres, o dato desconocido), las respuestas también se limitan a 256 tokens.
- Unos 2–6 tokens/segundo en los iPhone y el iPad de [Rendimiento]({{ '/guide/benchmarks' | relative_url }}) (cifra ilustrativa; no se ha medido en un Mac)
- `MemoryBudgetManager` comprueba la memoria disponible (`os_proc_available_memory()` en iOS, estadísticas de memoria virtual del kernel en macOS) cada 32 tokens y se detiene antes de tiempo si la memoria llega a un nivel crítico

**Cuándo se usa:** en un Mac, con los modelos GGUF que `HardwareAnalyzer` califica como `.streamingRequired`, cuando se llama a `ModelManager.load` con ellos.

### Presupuesto de memoria (7B Q4_K_M en un iPhone de 6 GB)
{: id="memory-budget-7b-q4_k_m-on-6-gb-iphone" }

| Componente | Uso de RAM |
|-----------|-----------|
| Sistema iOS | ~2.5 GB |
| Presupuesto disponible para la app | ~1.5 GB |
| Capa actual (Q4) | ~130 MB |
| Precarga de la capa siguiente | ~130 MB |
| Tabla de embeddings | ~130 MB |
| Caché KV (contexto de 1024–2048, GQA; 8 cabezas KV) | ~128–256 MB |
| Activaciones + sobrecarga | ~80 MB |
| Margen de seguridad | ~250 MB |
| **Máximo total de la app** | **~0.85 GB con un contexto de 1024, ~1 GB con 2048 (incluido el margen de 250 MB)** |

### Caché KV que tiene en cuenta GQA
{: id="gqa-aware-kv-cache" }

Los modelos modernos usan Grouped-Query Attention (GQA, atención con consultas agrupadas), que reduce drásticamente el tamaño de la caché KV en comparación con las estimaciones simples que suponen atención completa:

| Modelo | Capas | Cabezas KV | Dimensión por cabeza | Caché KV (contexto de 2048, FP16) |
|-------|--------|----------|----------|--------------------------|
| Qwen3.5 4B (GGUF) | 33 (8 con caché KV) | 4 | 256 | ~114 MB (50 MB son un estado fijo) |
| Granite 4.2 3B (GGUF) | 40 | 8 | 64 | ~160 MB |
| MiniCPM5 2B | 42 | 2 | 128 | ~84 MB |
| Security SLM 1.5B | 28 | 2 | 128 | ~56 MB |

`model.estimatedKVCacheGB(contextLength:)` aplica esta fórmula (`4 × layers × KV heads × head dim × context` bytes) a los metadatos del catálogo y devuelve las cifras de arriba; una entrada con `kvLayers` se suma por tipo de capa (consulta [Modelos › Caché KV por tipo de capa]({{ '/guide/models' | relative_url }}#kv-cache-per-layer-type-and-mixtures-of-experts)).

---

## Diferencias entre macOS e iOS
{: id="macos-vs-ios-differences" }

| | macOS | iOS |
|---|---|---|
| Backend GGUF | Según el encaje: `LlamaCppBackend` si cabe; si no, `LayerStreamingBackend` | `LlamaCppBackend` si cabe; si no, la carga se rechaza. Con ~3 GB (iPhone de 6 GB, con el entitlement), los GGUF del catálogo de hasta ~2.5 GB de pesos se cargan completos y los más grandes se rechazan (Inkling 2 Mini se carga con sus expertos en la CPU) |
| Capas en la GPU | Todas (valor por defecto de llama.cpp) | Todas en un dispositivo; 0 en el simulador |
| Ventana de contexto | Carga completa: según la memoria, 1024–32768; por capas: 4096, reducida a 1024/512 con presión de memoria | Según la memoria, 1024–8192 |
| Hilos | ≤8 (completa) / ≤6 (por capas) | ≤4 |
| Modelo máximo viable | 70B (carga completa con el presupuesto estimado de ~48 GB de un Mac de 64 GB) | Los GGUF del catálogo de hasta ~5.3 GB de pesos (carga completa, con la estimación de ~6.4 GB de `iphone-17-pro`); con ~3 GB, hasta ~2.5 GB. Una mezcla de expertos puede ser más grande, con sus expertos en la CPU |
| Inferencia en segundo plano | Continúa | Se cancela al pasar a segundo plano; la llamada lanza `GenerationInterrupted` con el texto generado hasta ese momento |

---

## Ciclo de vida en segundo plano (iOS)
{: id="background-lifecycle-ios" }

`BackgroundLifecycle.shared` empieza a observar cuando se carga un modelo. Al recibir `didEnterBackground`, cancela todas las generaciones en curso y, hasta `willEnterForeground`, rechaza las nuevas; en ambos casos se lanza `GenerationInterrupted` (`reason == .appBackgrounded`, `partialText` = el texto generado hasta ese momento).

- **MLX:** se detiene en el token siguiente.
- **GGUF** (carga completa y por capas): la llamada retorna de inmediato. LocalLLMClient pausa llama.cpp entre un token y otro desde `willResignActive`; una respuesta cancelada se detiene ahí, sin volver a decodificar. La excepción es el `LlamaClient` de LocalLLMClient con herramientas: su decodificación en pausa continúa después de `didBecomeActive`, y el turno siguiente en ese modelo la espera; una llamada restringida, en su propio contexto, puede solaparse con ella.

Para liberar también memoria al pasar a segundo plano:

```swift
// Evicts every model except the most recently used (ModelManager.shared.evictAllButMostRecent()).
BackgroundLifecycle.shared.aggressiveMemorySaving = true
```

En macOS y visionOS no se cancela nada. Los detalles y la protección opcional `DeviceConditions`, que hay que activar (calor, modo de bajo consumo, batería): [Memoria]({{ '/guide/memory' | relative_url }}#background-lifecycle-ios).
