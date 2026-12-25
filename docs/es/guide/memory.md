---
layout: docs
title: Gestión de la memoria
description: "Cómo gestiona Tonamox la RAM en iOS y macOS: caché LRU, presión de memoria y prevención de cierres por falta de memoria."
lang: es
source_rev: 1699133ff6f64cc45d4ee68eeb62b9ac90353b53
source_hash: 416758d39509eac9
source_date: "2026-12-25"
search_exclude: true
---

# Gestión de la memoria
{: .no_toc id="memory-management" }

## Contenido
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## Descripción general
{: id="overview" }

Los LLM en el dispositivo pueden consumir mucha RAM. Tonamox tiene varias capas de protección contra los cierres por falta de memoria (jetsam en iOS):

1. **`HardwareAnalyzer`**: señala los modelos que no caben (solo análisis). Quien lo hace cumplir es `ModelManager.load`, que rechaza de entrada un modelo `.tooLarge` lanzando `TonamoxError.modelTooLarge` **antes** de descargarlo o de arriesgarse a que jetsam cierre la app a mitad de la carga. En iPhone y iPad rechaza de la misma forma un GGUF que solo funcionaría cargando por capas y, con `UnsupportedGGUFChipError`, cualquier GGUF en un chip anterior al A13 (consulta [Requisitos]({{ '/guide/installation' | relative_url }}#requirements)).
2. **Caché LRU de `ModelManager`**: expulsa el modelo que lleva más tiempo sin usarse cuando hace falta RAM.
3. **`MemoryBudgetManager`** (solo en el backend de carga por capas): comprueba la memoria disponible cada 32 tokens durante la generación y se detiene antes si la RAM llega a un nivel crítico. Cuando el sistema operativo responde que el dato es *desconocido*, que en iOS es exactamente lo que ocurre cuando el proceso está en su límite de jetsam o lo supera, se trata como **presión**, nunca como «hay de sobra». llama.cpp con carga completa y MLX no comprueban la memoria durante la generación.
4. **`BackgroundLifecycle`**: cuando una app de iOS pasa a segundo plano, cancela todas las generaciones locales en curso (texto e imágenes con Core ML) y rechaza las nuevas hasta que la app regresa. Se instala cuando se carga un modelo. Consulta [Ciclo de vida en segundo plano](#background-lifecycle-ios).
5. **Listener de presión de memoria**: `DispatchSource.makeMemoryPressureSource` y `UIApplication.didReceiveMemoryWarningNotification` provocan la expulsión inmediata de los modelos que no están activos; una app también puede permitir que se expulse el último. Consulta [Respuesta a la presión de memoria](#memory-pressure-response).
6. **`DeviceConditions`** (opcional, hay que activarlo): detiene una generación cuando el calor es crítico y, si lo configuras, también en modo de bajo consumo o con poca batería. Consulta [Condiciones del dispositivo](#device-conditions).

---

## Caché LRU de modelos
{: id="lru-model-cache" }

`ModelManager.shared` mantiene una caché de tipo LRU (se expulsa lo que lleva más tiempo sin usarse) con un máximo de `memoryBudget` modelos cargados (propiedad pública, de solo lectura). Un GGUF ocupa una entrada por ubicación de los expertos, ventana de contexto elegida y caché de expertos: sus instancias con distintos ajustes de temperatura o top-p comparten esa entrada, con su contexto y su caché KV. Un modelo MLX ocupa una entrada por ajuste de muestreo, y cada una es una carga aparte del modelo (consulta [Muestreo]({{ '/guide/backends' | relative_url }}#sampling-temperature-and-top-p)). El presupuesto se calcula una sola vez, cuando se usa `ModelManager.shared` por primera vez, a partir de la memoria que el proceso podía reservar en ese momento (no de la RAM total del dispositivo): `min(4, max(1, (available − 2 GB) / 1.5 GB))`, o 1 cuando el sistema operativo responde que el dato es desconocido.

| Memoria disponible en el primer uso | Tamaño de la caché |
|-----------|------------|
| menos de ~4.9 GB, o desconocida | 1 modelo (expulsa en cada cambio de modelo) |
| ~4.9–6.4 GB | 2 modelos |
| ~6.4–7.9 GB | 3 modelos |
| ~7.9 GB o más | 4 modelos (el tope) |

Cuando cargas un modelo que superaría el presupuesto, se llama automáticamente a `unload()` en el modelo que lleva más tiempo sin usarse antes de cargar el nuevo. En iOS se pueden expulsar más: también salen modelos mientras el nuevo no quepa junto a ellos en el límite de memoria de la app (consulta [iOS](#ios)).

Esa expulsión automática no espera a que se libere la memoria: una decodificación que sigue en marcha en el modelo expulsado (por ejemplo, la que dejó un stream cancelado) lo mantiene residente hasta que termina. Para asegurarte de que el modelo saliente ya no está antes de cargar uno grande, expúlsalo tú y espera:

```swift
let release = await ModelManager.shared.evictAllAndWait(timeout: .seconds(10))
guard release == .released else { return }   // .timedOut or .cancelled: the old weights are still in memory
let llm = try await ModelManager.shared.load(.qwen35_2b_slim_text)
```

---

## Respuesta a la presión de memoria
{: id="memory-pressure-response" }

Cuando iOS envía un aviso de memoria, `ModelManager` expulsa de inmediato todos los modelos **excepto el usado más recientemente**:

```swift
// This happens automatically — you don't need to call it
// But you can manually evict:
ModelManager.shared.evict(.qwen35_2b_slim_text)
ModelManager.shared.evictAll()
```

Ese último modelo sigue cargado de forma predeterminada, incluso en el nivel crítico, porque tu app puede conservar el `Tonamox` que devolvió `load`. Una app que pueda volver a cargar su modelo puede permitir que también se descargue:

```swift
ModelManager.shared.memoryPressurePolicy = .releaseLastModel   // default: .keepMostRecent
ModelManager.shared.memoryPressureHost = host                  // optional; held weakly
```

| Nivel | Qué añade `.releaseLastModel` |
|-------|-------------------------------|
| Crítico | Detiene las generaciones en curso, cancela las cargas en marcha y descarga de la memoria todos los modelos |
| Aviso | Descarga de la memoria un modelo que tenga caché de expertos cuando terminan sus respuestas; sin ella, nada |

- Una generación detenida lanza `GenerationInterrupted` con `reason == .memoryPressure` y el texto producido hasta ese momento.
- Una instancia conservada de antes de la descarga lanza `TonamoxError.modelNotLoaded`: vuelve a llamar a `load`.
- Un modelo cargado con `tools` nunca está en la caché del gestor: su instancia pertenece a tu app. Una señal crítica detiene su generación, pero no lo descarga, así que libéralo tú, por ejemplo desde tu `MemoryPressureHost`.
- Las señales que llegan en los 30 segundos siguientes a la primera forman un solo `MemoryPressureEvent`. Una señal crítica después de un aviso sí actúa, y también un aviso que encuentra una caché de expertos cargada después.
- Un `MemoryPressureHost` recibe cada evento antes de que se detenga nada, y también cada descarga. Su `afterReplies(_:)` decide cuándo se ejecuta la descarga que sigue a un aviso.
- `respondToMemoryPressure(_:)` ejecuta a mano el mismo código, y `SystemMemoryReading.current()` lee la memoria de la app y la de todo el dispositivo.

Aún no se ha comprobado en un iPhone con qué frecuencia envía iOS una señal crítica antes de cerrar una app ni si la memoria se libera a tiempo. Un prompt que llama.cpp está procesando no se puede interrumpir, así que su modelo se libera más tarde.

Tonamox Remote usa `.releaseLastModel`; consulta [Modelos]({{ '/guide/models' | relative_url }}#memory-warnings-in-tonamox-remote).

---

## Presupuesto por generación (MemoryBudgetManager)
{: id="per-generation-budget-memorybudgetmanager" }

Durante la inferencia con **carga por capas** (solo `LayerStreamingBackend`; llama.cpp con carga completa y MLX no hacen esta comprobación), `MemoryBudgetManager` vigila la RAM cada 32 tokens. Es **interno** de TonamoxCore: no hay un singleton público al que llamar ni tiene una propiedad `availableMemoryGB`. Para leer la RAM disponible desde tu propio código, usa el tipo público `HardwareProfile`:

```swift
// One source of truth. Asks the OS — os_proc_available_memory() on iOS, kernel VM
// stats on macOS — and returns nil when it genuinely cannot tell.
if let bytes = HardwareProfile.availableMemoryBytes() {
    print("\(Double(bytes) / 1_073_741_824) GB available")
} else {
    // iOS reports this exactly when the process is AT or OVER its jetsam limit.
    // Layer-streaming treats it as pressure: context 512, replies capped at 256 tokens.
    // Do not substitute a fraction-of-RAM guess here — that is the bug this replaced.
}

// For display and fit estimates (on iOS: the app's memory limit, see Platform Memory
// Budgets), the convenience property falls back to a rough number so the UI always
// has something to show:
let budgetGB = HardwareProfile.current().availableMemoryGB
```

Si la memoria llega a un nivel crítico durante la generación (se comprueba cada 32 tokens), el backend de carga por capas se detiene antes y devuelve el texto parcial generado hasta ese momento; no lanza ningún error.

---

## Presupuestos de memoria por plataforma
{: id="platform-memory-budgets" }

### iOS
{: id="ios" }

En el iPhone o iPad en el que se ejecuta la app, el presupuesto es el límite de memoria de la app, que lee `HardwareProfile.memoryLimitBytes()`: `os_proc_available_memory()` más el `phys_footprint` de la app (`task_vm_info`), con un tope del 74 % de la RAM física. `<os/proc.h>` define `os_proc_available_memory()` como el límite menos `phys_footprint`, así que la suma es el propio límite. El tope existe porque un iPad de 8 GB informó de 8142 MiB disponibles.

- `HardwareProfile.current().availableMemoryGB` contiene esta cifra en iOS, así que `DevicePreset.thisDevice()` (Model Finder, `tonamox models check`), `HardwareAnalyzer.assess` y el rechazo de `ModelManager.load` coinciden, y un veredicto no empeora mientras hay un modelo cargado.
- Como el límite no se reduce, `ModelManager.load` le resta la memoria estimada de los modelos que mantiene en caché: cuando el modelo nuevo sería «Demasiado grande» (Too Large) junto a ellos, o solo funcionaría cargando por capas, primero se expulsan los que llevan más tiempo sin usarse, y la carga solo se rechaza cuando el modelo no cabe por sí solo.
- Lo que queda en este momento, `HardwareProfile.availableMemoryBytes()`, sigue siendo la base de las comprobaciones de seguridad: la comprobación de presión de la carga por capas, el tamaño de la caché de `ModelManager`, el control de memoria de las imágenes con Core ML y la ventana de contexto (la caché KV se reserva además de lo que la app ya ocupa).
- Cuando iOS responde que el dato es desconocido (en el límite de jetsam, o si no es una app), `memoryLimitBytes()` devuelve `nil`, `current()` muestra el 60 % de la RAM a título informativo y `thisDevice()` lo etiqueta como estimación. Las comprobaciones de seguridad siguen tratando el dato desconocido como presión.
- El límite incluye lo que la app ya usa para todo lo demás, así que un modelo calificado como «Justo» (Marginal) respecto al límite puede superarlo en esa cantidad.
- Memoria de Metal y del Neural Engine: `<mach/task_info.h>` separa la memoria etiquetada como gráfica y neuronal en registros que cuentan para el footprint y registros que no, así que las reservas etiquetadas de la GPU y del ANE cuentan para `phys_footprint` salvo que quien las reserva las marque como excluidas (no-footprint). Qué reservas de Metal y del ANE van a cada registro no está documentado y no se midió en un dispositivo.

Lo que cabe en la práctica depende mucho más de los **entitlements** que del dispositivo, porque son los que fijan el presupuesto de la app. Las dos columnas centrales se rechazan en iPhone y iPad: la carga por capas es solo para Mac. Un GGUF solo se califica como «Por capas» (Streaming) mientras en la RAM todavía quepa en caché un tercio de los pesos; por debajo de eso, llama.cpp los vuelve a leer del almacenamiento en cada token y la velocidad de decodificación se desploma.

| Presupuesto de la app | Calificados «Por capas» | Calificados «Demasiado grande» | Notas |
|-----------|---------|---------|-------|
| ~1.5 GB (sin entitlement) | hasta ~4.5 GB de pesos (Qwen3.5 9B en Q3_K_M) | **Granite 4.2 8B, Gemma 4 E4B y mayores** | los GGUF de hasta ~1 GB de pesos se cargan completos; el argumento más fuerte para añadir ambos entitlements |
| ~3 GB (dispositivo de 6 GB, con entitlements) | hasta ~9 GB de pesos (8B, 9B, E4B, Muse Glimmer 1.5 30B en IQ2_XXS) | ningún GGUF del catálogo; 32B Q4+ | los GGUF de hasta ~2.5 GB de pesos se cargan completos; Inkling 2 Mini se carga con sus expertos en la CPU |
| ~4.5 GB (dispositivo de 8 GB, con entitlements) | hasta ~13.5 GB (el mismo grupo) | ningún GGUF del catálogo; 32B Q4+ | Qwen3.5 4B y Gemma 4 E2B también se cargan completos |

Calculado a partir del catálogo que se distribuye, con las reglas de encaje actuales (la carga por capas necesita RAM para un tercio de los pesos); su GGUF más grande tiene 7.4 GB de pesos. Un 32B Q4 (18 GB de pesos, no está en el catálogo) se califica como «Demasiado grande» hasta un presupuesto de ~6 GB y como «Por capas» con la estimación de ~6.4 GB de `iphone-17-pro`, con la que los GGUF del catálogo de hasta ~5.3 GB de pesos se cargan completos.

### macOS
{: id="macos" }

| Preset de Mac | GGUF más grande del catálogo que se carga completo | Capas en la GPU |
|-----------|----------------------|-----------|
| 16 GB | Muse Glimmer 1.5 30B (IQ2_XXS, 7.4 GB) | Todas |
| 32 GB | el mismo | Todas |
| 64 GB | el mismo | Todas |

Es el modelo más grande que `HardwareAnalyzer.assess` califica como carga completa en cada [preset de dispositivo]({{ '/guide/models' | relative_url }}#device-presets): el presupuesto de Metal se estima en ≈2/3 de la RAM hasta 36 GB y en ≈3/4 por encima, y la fila de 32 GB usa 20 GB medidos. Ese es el GGUF más grande del catálogo. Con las mismas reglas, un 32B Q4 (~18 GB) se carga por capas en 16 GB y completo, calificado como «Justo», en 32 GB; un 70B Q4 (~39 GB) se carga por capas en 32 GB y completo, calificado como «Justo», en 64 GB.

En el Mac en el que se ejecuta, `HardwareProfile.current()` informa de la memoria que el kernel puede entregar ahora (páginas libres, inactivas y purgables), no del presupuesto de Metal. Por eso, `HardwareAnalyzer.assess`, `BackendRouter` y el rechazo de `ModelManager.load` juzgan un modelo según lo que está libre en ese momento, y pueden darle una calificación más baja, o cargarlo por capas, mientras otras apps ocupan memoria. `DevicePreset.thisDevice()` (Model Finder, `tonamox models check`) usa en cambio `recommendedMaxWorkingSetSize` de Metal, así que en un Mac los dos veredictos pueden diferir. En iOS ambos usan el límite de memoria de la app.

`HardwareAnalyzer.recommendedContextWindow(for:)` calcula la ventana de contexto de cada modelo a partir de su coste de KV y de la memoria que queda después de los pesos (1024–32768 tokens en macOS, hasta 8192 en iOS). Llega al máximo cuando queda memoria suficiente y baja al mínimo de 1024 cuando queda poca después de los pesos. Un GGUF cuya entrada no tiene metadatos de KV (un `.localFile` u otro modelo que aporta el usuario) los toma de su cabecera cuando se crea el backend de llama.cpp: `Model.withLocalHeaderMetadata()` lee los primeros 8 MB del archivo, donde está la cabecera (más la tabla de tensores de una mezcla de expertos) para obtener el tamaño del archivo, el número de capas, la forma del KV y `context_length`, sin cargar los pesos. Una entrada que ya tiene metadatos de KV, tamaño y un máximo no se lee; una que sigue sin metadatos de KV después de la lectura, o cuya cabecera no se puede analizar, recibe el valor alternativo por niveles. `Model.loadedInPlace(from:)` da, en cambio, a un archivo usado en su ubicación las cifras de su entrada del catálogo y conserva el id del archivo; `HardwareAnalyzer.automaticContextWindow(for:)` devuelve, sin leer ningún archivo, la ventana que elegiría el backend de llama.cpp: la de los expertos en el almacenamiento (expert offload) cuando el modelo se ejecuta con sus expertos en la CPU.

Un GGUF también se puede cargar con una ventana que elige quien hace la llamada: `model.withContextWindow(4096)` establece `Model.contextWindowOverride`, que el backend de llama.cpp usa en lugar de la ventana calculada, ajustada por `HardwareAnalyzer.chosenContextWindow(_:for:)` a un mínimo de 512 tokens y un máximo de `contextWindowCeiling(for:)` (8192 en iOS, 32768 en macOS, nunca más que `maxContextLength`). El backend no comprueba la memoria, pero `ModelManager` sí: su admisión cuenta la caché de la ventana elegida (`estimatedRuntimeMemoryGB`, y el `residentGB` del plan de expertos en el almacenamiento), calcula el tamaño de un archivo aportado por el usuario a partir de su cabecera y lanza `TonamoxError.modelTooLarge` cuando la ventana es lo que hace que el modelo no quepa (`HardwareAnalyzer.chosenContextWindowFits(_:profile:)`). Los búferes de cálculo son una suposición, así que una ventana cercana al límite todavía puede hacer que el sistema cierre la app. `ModelManager` guarda en caché cada ventana elegida aparte de la automática y, antes de una carga normal con una ventana nueva, expulsa las instancias en caché del mismo modelo con otra ventana y cancela una carga de una de ellas que siga en curso, así que un archivo nunca se carga dos veces. MLX ignora este valor. La ventana automática propia de los expertos en el almacenamiento sigue siendo de 1024–4096 tokens; solo una elección explícita la supera.

Una caché de expertos (`model.withExpertCache(_:)`, consulta [Niveles de encaje]({{ '/guide/models' | relative_url }}#fit-levels)) funciona de la misma manera: cada tamaño y modo de lectura es una instancia propia, una carga con otra caché reemplaza la copia cargada y la admisión cuenta sus bytes. Una que no puede caber lanza `ExpertCacheError.tooLarge` antes de que se expulse la copia cargada; la memoria libre se comprueba otra vez cuando esa copia ya no está, y una carga que se rechaza entonces no deja nada cargado.

### Ventana KV de MLX
{: id="mlx-kv-window" }

MLX usa la misma ventana como tamaño de su caché KV (`maxKVSize`), que queda fijo cuando se crea el backend. Una vez superada, MLX conserva los 4 primeros tokens y sobrescribe los más antiguos del resto sin dar ningún error; después de una generación así, `Tonamox.lastContextOverflow` dice cuántos tokens ya no cupieron. Las entradas sin metadatos de KV (`kvHeads == 0`) reciben la ventana alternativa: 8192 o 4096 en un Mac, 2048 o 1024 en iOS. Las arquitecturas que crean sus propias cachés, como los modelos de texto Qwen 3.5, Gemma 3 y 4, y LFM2, ignoran la ventana: su caché sigue creciendo con la conversación y `lastContextOverflow` se queda en `nil`. Un modelo de texto conserva entre llamadas la caché KV de su última generación, así que el prompt siguiente hace el prefill solo de lo nuevo (consulta [Caché del prompt]({{ '/guide/backends' | relative_url }}#prompt-cache-and-tool-rounds-mlx)): esa memoria sigue en uso hasta `unload()` o una expulsión.

---

## Ciclo de vida en segundo plano (iOS)
{: id="background-lifecycle-ios" }

Cuando la app pasa a segundo plano, `BackgroundLifecycle.shared`:

- cancela todas las generaciones que se ejecutan con `Tonamox` (MLX, llama.cpp, carga por capas) o `CoreMLDiffusionEngine`. Cada llamada lanza `GenerationInterrupted` con `reason == .appBackgrounded`; `partialText` contiene el texto generado hasta ese momento (un stream ya lo ha entregado y termina entonces con el error);
- activa `isPaused`. Hasta que la app regresa al primer plano, las generaciones nuevas lanzan el mismo error sin empezar;
- con `aggressiveMemorySaving`, expulsa todos los modelos excepto el usado más recientemente.

Sus observadores se instalan cuando se carga un modelo o empieza una generación de imágenes, así que no hay nada que configurar. Una app que ya está en segundo plano cuando carga su primer modelo consta como en primer plano hasta que regresa.

```swift
do {
    reply = try await llm.chat(prompt)
} catch let stop as GenerationInterrupted {
    reply = stop.partialText   // truncated
}

// Optional: free RAM on backgrounding; evicted models reload lazily on next use.
BackgroundLifecycle.shared.aggressiveMemorySaving = true
```

Para liberar, en cambio, todos los modelos, llama a `ModelManager.shared.cancelLoadsAndEvictAllAndWait(timeout:)` dentro de una tarea en segundo plano de UIKit: también cancela las cargas en curso y espera a que se libere la memoria, hasta que se agota el tiempo de espera. Tonamox Remote lo hace cada vez que pasa a segundo plano. Todavía no se ha comprobado en un iPhone.

Cuándo se detiene realmente cada motor:

- **MLX:** en el token siguiente.
- **llama.cpp** (carga completa y por capas, incluidas las llamadas restringidas a JSON o GBNF): la llamada retorna de inmediato. LocalLLMClient ya ha pausado la decodificación en `willResignActive`, y la decodificación cancelada se detiene ahí, así que expulsar el modelo lo libera mientras la app está en segundo plano. Con herramientas en el `LlamaClient` de LocalLLMClient, la decodificación sigue en pausa hasta que la app está activa y entonces continúa hasta el final de la generación; el turno de chat siguiente en ese modelo la espera. No se puede interrumpir el prefill de un prompt.
- **Stable Diffusion con Core ML:** en el paso de eliminación de ruido siguiente. La carga del modelo y la decodificación final no se pueden interrumpir.

`BackgroundLifecycle` observa las notificaciones de paso a segundo plano de UIKit solo en iOS. En macOS y visionOS no se cancela nada.

---

## Condiciones del dispositivo
{: id="device-conditions" }

`DeviceConditions` es una protección opcional, que hay que activar, para generaciones largas en un dispositivo caliente o casi sin batería. Se evalúa antes de que empiece una generación y cada `checkInterval` tokens del streaming o pasos de eliminación de ruido (8 por defecto):

| Lectura | Por defecto | Cómo se configura |
|---------|---------|-----------|
| `ProcessInfo.thermalState` | avisa en `.serious`, bloquea en `.critical` | `warnAtThermalState`, `blockAtThermalState` (`nil` desactiva cualquiera de los dos) |
| Modo de bajo consumo | avisa | `lowPowerMode: .normal / .warn / .block` |
| Nivel de batería, sin conexión a la corriente | se ignora | `warnBelowBatteryLevel`, `blockBelowBatteryLevel` (0...1) |

En el nivel de **aviso**, la generación continúa y se llama a `onWarning` una vez por cada transición a ese nivel. En el nivel de **bloqueo**, se cancela y la llamada lanza `GenerationInterrupted` con `reason == .deviceConditions(assessment)` y el texto generado hasta ese momento. Un dispositivo que ya está en el nivel de bloqueo se niega a empezar.

```swift
llm.deviceGuard = DeviceConditions(onWarning: { assessment in
    print("Device is \(assessment.causes)")  // e.g. [.thermal(.serious)]
})

let images = CoreMLDiffusionEngine(deviceGuard: DeviceConditions())
```

La batería solo se lee cuando tu app ha activado `UIDevice.current.isBatteryMonitoringEnabled`. Ese interruptor afecta a todo el proceso, así que Tonamox nunca lo activa; sin él, o en un Mac, los umbrales de batería se ignoran. La generación de imágenes lee la batería una vez, cuando empieza la ejecución, y el estado térmico y el modo de bajo consumo en cada comprobación. `deviceGuard` se establece en cada instancia de `Tonamox`, y las instancias de `ModelManager` son compartidas.

---

## Entitlement
{: id="entitlement" }

Importan dos entitlements, y Tonamox necesita **ambos**:

- **Increased Memory Limit**: sube el límite de memoria residente (RAM física) a partir del cual jetsam cierra la app.
- **Extended Virtual Addressing**: sube el límite del *espacio de direcciones*. llama.cpp carga los pesos GGUF con `use_mmap = true`, y toda la idea de la carga por capas es mapear un archivo mucho mayor que la RAM. Sin este entitlement, iOS limita el espacio de direcciones y **cierra la app** cuando un mapeo grande llega a ese límite, así que mmap aporta mucho menos de lo que debería.

**Añade siempre los dos en las apps que usan Tonamox:**

```xml
<key>com.apple.developer.kernel.increased-memory-limit</key>
<true/>
<key>com.apple.developer.kernel.extended-virtual-addressing</key>
<true/>
```

Con los dos entitlements, el límite sube a ~3 GB en los dispositivos de 6 GB y, en proporción, a más en los dispositivos más grandes.

> **Una contrapartida que conviene conocer:** subir el límite de memoria residente también hace de la app un objetivo *mayor* para jetsam, porque iOS cierra con preferencia las apps que usan mucha memoria una vez que están en segundo plano. Combínalo con `BackgroundLifecycle.shared.aggressiveMemorySaving = true` para que, al pasar a segundo plano, se expulsen todos los modelos excepto el usado más recientemente.
