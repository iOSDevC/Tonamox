---
layout: docs
title: Generación de imágenes
description: "De texto a imagen y de imagen a imagen en iPhone y Mac con Stable Diffusion en Core ML, Image Playground de Apple con consentimiento previo, y FLUX + lora.safetensors en macOS mediante mflux."
lang: es
source_rev: 742c58c181b681fdabe5e8b6bceea04b47ce8b3e
source_hash: 2aee6998c9a79f4e
source_date: "2026-12-25"
search_exclude: true
---

# Generación de imágenes + LoRA
{: id="image-generation--lora" }

`TonamoxImageGen` tiene dos motores y una política:

| Vía | Plataformas | Dónde se ejecuta | Notas |
|------|-----------|---------------|-------|
| `CoreMLDiffusionEngine` | iOS, macOS | Este dispositivo | A partir de un prompt, o de un prompt y una imagen. Stable Diffusion 2.1 base integrado (512×512, descarga única de ~1.07 GB), o una carpeta SD 1.x/2.x de Core ML de Hugging Face que `CoreMLDiffusionInspector` acepte |
| Image Playground de Apple (`ImagePlaygroundPolicy`) | iOS 18.4+, macOS 15.4+, visionOS 2.4+ (la app de ejemplo lo usa solo en iOS) | En el dispositivo antes de OS 27; en los servidores de Apple a partir de OS 27 | La hoja es de Apple; Tonamox solo establece sus estilos y opciones |
| `MFluxEngine` | macOS | Este Mac | FLUX + `lora.safetensors` mediante la CLI de mflux |

## En el dispositivo (iPhone y Mac): Stable Diffusion con Core ML
{: id="on-device-iphone-and-mac-core-ml-stable-diffusion" }

`CoreMLDiffusionEngine` ejecuta dentro del proceso el pipeline de [Core ML Stable Diffusion](https://github.com/apple/ml-stable-diffusion) de Apple. El único tráfico de red es la descarga del modelo y, si quieres partir de una imagen, la de su codificador de imágenes; los prompts y las imágenes se quedan en el dispositivo.

```swift
import TonamoxImageGen

let model = CoreMLDiffusionModel.stableDiffusion21Base
if !model.isDownloaded {
    try await model.download { done, total in print(done, "of", total) }   // ~1.07 GB, no account
}

let engine = CoreMLDiffusionEngine()            // .neuralEngine, .automatic memory mode
let output = try await engine.generate(DiffusionRequest(prompt: "a lighthouse at dusk", steps: 20)) { event in
    print(event)                                // .preparingModel, .step(n, of: total), .decoding
}
output.images.first?.image                       // PlatformImage
output.images.first?.fileURL                     // PNG on disk
output.seed                                      // the seed used (random when the request had none)
await engine.unload()                            // free the pipeline; the next run reloads it
```

La pestaña **Image** de las apps de ejemplo (TonamoxExample y TonamoxImage) ejecuta este motor. En iOS, sus segmentos son **On device** y **Apple** (Image Playground); en macOS, **FLUX (mflux)** y **Stable Diffusion (Core ML)**. Un selector **Model** muestra el modelo integrado y todos los modelos adoptados de Hugging Face, con «Ready» o «Not downloaded» en cada fila; **Find on Hugging Face…** abre una búsqueda con un veredicto por repositorio y por carpeta (consulta [Otros modelos de Hugging Face](#other-models-from-hugging-face)). Comprueba todos los resultados y muestra primero los repositorios que funcionan sin problemas y después los que funcionan con salvedades; **Compatible only**, activado al principio, oculta los que no funcionarían e indica cuántos son. Al elegir un modelo se aplican sus pasos, su guía (guidance) y su unidad de cómputo. La pestaña pregunta antes de descargar y muestra el tamaño y la licencia, y ofrece en **Advanced** el prompt negativo, los pasos, la guía, la semilla, las imágenes por ejecución, las unidades de cómputo y el modo de memoria (de 1 a 50 pasos, para admitir también los modelos de pocos pasos: 4 para los nombres de tipo turbo, 8 para LCM). Toca una imagen para ver sus ajustes y **Share**. La opción **Guardar imagen** (Save Image) de la hoja para compartir añade la imagen a Fotos solo cuando la app declara `NSPhotoLibraryAddUsageDescription`, como hacen las apps de ejemplo. **Delete** (o **Remove**, cuando un modelo de Hugging Face no está descargado por completo) quita un modelo adoptado junto con sus archivos y selecciona el integrado. En un dispositivo donde el motor puede ejecutarse, **Use this model** (y después **Use**, en una alerta con el tamaño y la licencia) añade y selecciona el modelo, y lo descarga si esa versión no está todavía en el dispositivo; en el simulador solo lo añade y lo selecciona, no se descarga nada, y los veredictos de encaje usan ahí la memoria del Mac. La imagen de partida, las ayudas para el prompt y el historial se describen en [La pestaña Image de las apps de ejemplo](#the-image-tab-in-the-example-apps).

Mientras el campo de búsqueda está vacío, aparece primero una sección **Suggested** (`ImageModelSuggestion.runnable`): cinco repositorios de Core ML para uso general, fotografías, pocos pasos, una descarga más pequeña e ilustraciones de cuentos. Se eligieron el 2026-12-25 a partir de sus listas de archivos, sus metadatos y sus fichas de modelo; según las reglas del inspector, funcionan en un iPhone 17 Pro Max con un presupuesto de 6.0 GB, dos de ellos con salvedades. No se ha ejecutado ninguno, y ninguno puede escribir texto legible en una imagen. Las sugerencias en sí no piden nada a Hugging Face; la búsqueda que empieza al abrir la pantalla sí, y sus resultados omiten los repositorios sugeridos mientras se muestra la sección. Al abrir una fila se inspecciona ese repositorio como cualquier otro, y ese veredicto decide si **Use this model** está disponible. **Can't run here yet** (`ImageModelSuggestion.awaitingEngine`) muestra cuatro modelos de imagen más recientes que necesitan otro motor, así que todavía no se pueden usar. Según sus fichas, ERNIE-Image-Turbo escribe texto legible y FLUX.2 klein edita imágenes; los otros dos no afirman ninguna de las dos cosas. Aquí no tienen descarga, solo el motivo y un enlace a la ficha del modelo, y empiezan plegados bajo su recuento mientras **Compatible only** está activado.

<img src="{{ '/media/screenshots/image-start.png' | relative_url }}" alt="Pantalla de TonamoxImage con los segmentos On device y Apple y un modelo Stable Diffusion que no está descargado; un aviso dice que no puede producir imágenes en el simulador" width="280">

La pestaña Image de TonamoxImage en el simulador, donde este motor no puede producir imágenes.

### El modelo
{: id="the-model" }

`CoreMLDiffusionModel.stableDiffusion21Base` es la conversión de Apple de Stable Diffusion 2.1 base, paletizada (palettized) a 6 bits (`apple/coreml-stable-diffusion-2-1-base-palettized`, `split_einsum_v2/compiled`), fijada a la revisión `dca5f2fda9c5143c71aded72bbb4ce39f3c2cc9c` para que una nueva subida en el proyecto original (upstream) no pueda cambiar lo que se ejecuta.

- **Descarga.** 17 archivos, 1,072,887,285 bytes: el codificador de texto, el Unet y el decodificador VAE (`.mlmodelc`), más `vocab.json` y `merges.txt`. El codificador VAE es una descarga aparte y opcional, que solo hace falta para [partir de una imagen](#starting-from-a-picture). El repositorio no es de acceso restringido y no se envía ningún token de Hugging Face.
- **Almacenamiento.** `ModelDownloads.downloadFolder(repoID:revision:folder:include:auth:progress:)` escribe en `<root>/huggingface/hub/models--apple--coreml-stable-diffusion-2-1-base-palettized/snapshots/main/split_einsum_v2/compiled`, dentro de `ModelStorage.rootDirectory` (Application Support, excluido de las copias de seguridad; consulta [Dónde se guardan los modelos]({{ '/guide/models' | relative_url }}#where-models-are-stored)), reanuda los archivos `.partial` y comprueba el SHA-256 de cada archivo LFS. Una carpeta que una versión anterior descargó en Caches se usa desde ahí hasta que se migra (`resourcesDirectory`). Los archivos se pueden borrar entre una ejecución y otra, así que `generate` vuelve a comprobar `isDownloaded` en cada llamada. La carpeta registra la revisión de la que vienen sus archivos, e `isDownloaded` exige la fijada. Los archivos de cualquier otra revisión, completos o parciales, se borran antes de la descarga siguiente. La lista «Descargas» de TonamoxUI muestra cada modelo de imagen como una copia instantánea (snapshot) MLX en pausa de su repositorio. Ahí, «Reanudar» está desactivado; «Eliminar» quita todas las carpetas de ese repositorio y no descarga de la memoria un motor de imágenes en ejecución. `CoreMLDiffusionModel.delete()` borra solo la carpeta propia del modelo, junto con el codificador de imágenes si está ahí (`ModelDownloads.deleteFolder(repoID:folder:)`).
- **Salida.** Solo 512×512: la forma de entrada del Unet es fija. Sin LoRA.
- **Sin comprobador de seguridad.** El repositorio no incluye ningún `SafetyChecker.mlmodelc`, así que nada filtra las imágenes. Una app que distribuya esto tiene que tomar su propia decisión sobre moderación.
- **Licencia.** CreativeML Open RAIL++-M, que restringe algunos usos y exige trasladar esas restricciones a tus usuarios. Léela en la [ficha del modelo](https://huggingface.co/apple/coreml-stable-diffusion-2-1-base-palettized).
- **Calidad.** Claramente por debajo de FLUX, SDXL o Image Playground; las manos y el texto en las imágenes salen mal.

### Partir de una imagen
{: id="starting-from-a-picture" }

Una petición puede llevar una imagen de partida (de imagen a imagen). Necesita el codificador de imágenes del modelo, una segunda descarga de unos 68 MB para el modelo integrado.

```swift
if model.supportsStartImage, !model.isImageEncoderDownloaded {
    try await model.downloadImageEncoder { done, total in print(done, "of", total) }   // the model must be downloaded
}

let photo = try DiffusionStartImage(contentsOf: photoURL)   // or (data:); decodes, so not on the main actor
let request = DiffusionRequest(prompt: "a watercolor painting of a harbor", steps: 20,
                               startImage: photo, strength: 0.6)
request.effectiveSteps                                      // 12
let output = try await engine.generate(request)
```

- **Intensidad.** `strength` (0.6 por defecto) debe ser mayor que 0 y menor que 1. Un valor más alto cambia más la imagen. Los pasos que se ejecutan son `steps` × `strength`, redondeados hacia abajo: con 20 pasos a 0.6 se ejecutan 12. Una combinación que da menos de un paso, como 4 pasos a 0.2, lanza `.invalidRequest`. El progreso cuenta los pasos que se ejecutan, mientras que `DiffusionOutput.steps` es el número solicitado. Sin imagen de partida, `strength` se ignora.
- **La imagen.** `DiffusionStartImage` lee cualquier formato que ImageIO decodifique. Aplica la orientación EXIF, descarta los metadatos, sustituye la transparencia por un fondo blanco y reduce la imagen a un máximo de 1536 px en su lado más largo. La ejecución usa solo el cuadrado central, escalado al tamaño del modelo. `pngData()` devuelve la imagen sin metadatos, antes de ese recorte.
- **Codificador de imágenes.** Viene de la revisión fijada del modelo, su descarga se puede reanudar y se comprueba como el resto del modelo. El modelo se puede seguir usando durante la descarga y después de una cancelación o un fallo. Un motor que ya había cargado su pipeline sin el codificador vuelve a cargar el pipeline con la primera imagen de partida. Para quitar el codificador, borra el modelo.
- **Qué modelos.** `supportsStartImage` es `false` cuando la carpeta no tiene un `VAEEncoder.mlmodelc` completo, y en los modelos adoptados antes de esta versión, cuyo registro no tiene `imageEncoderBytes`. Vuelve a inspeccionar y a adoptar la carpeta para completarlo; los pesos solo se descargan de nuevo si el repositorio tiene un commit más reciente. Un registro al que se le añadió el tamaño no es igual al anterior, así que compara los modelos por `id`.
- **Errores.** `.startImageUnsupported`, `.imageEncoderNotDownloaded(sizeBytes:)` y `.startImageUnreadable`.
- **Sin verificar.** Todavía no se ha comprobado el resultado de partir de una foto con un modelo real: las pruebas llegan solo hasta la llamada al pipeline.

### Otros modelos de Hugging Face
{: id="other-models-from-hugging-face" }

`CoreMLDiffusionInspector` encuentra repositorios de Stable Diffusion para Core ML en Hugging Face y evalúa cada carpeta para un dispositivo sin descargar los pesos. Lee la lista de archivos del repositorio en su commit actual y después el `metadata.json` del Unet de cada carpeta candidata (unos 4 KB), fijado a ese commit. `CoreMLDiffusionModel(variant:)` convierte una carpeta calificada como **Runs** o **Runs, with caveats** en un modelo fijado al mismo commit.

```swift
import TonamoxCore
import TonamoxImageGen

let inspector = CoreMLDiffusionInspector()
let hits = try await inspector.search("dreamshaper")       // sends the text to huggingface.co
let report = try await inspector.inspect(hits[0].id)        // listing + up to 4 metadata.json probes
guard let best = report.recommended, best.verdict.isRunnable else { return }
let model = try CoreMLDiffusionModel(variant: best)        // throws unless the folder runs
CoreMLDiffusionModelStore.standard.remember(model)         // listed again after a relaunch
try await model.download { done, total in print(done, "of", total) }
let engine = CoreMLDiffusionEngine(model: model, computeUnits: model.preferredComputeUnits)
let output = try await engine.generate(DiffusionRequest(prompt: "a lighthouse at dusk",
                                                        steps: model.recommendedSteps,
                                                        guidanceScale: model.recommendedGuidance))
```

- **Búsqueda.** `search(_:limit:)` hace tres consultas: por la etiqueta `coreml`, por la etiqueta `core-ml` y por nombre con «coreml» añadido, así que aparecen los repositorios que tienen cualquiera de las dos etiquetas o ninguna. Una palabra sola no serviría: sus primeros resultados son todos repositorios de diffusers. Si se pega la URL de un repositorio, se busca su id. Solo conserva los repositorios cuyos nombres de archivo muestran una carpeta que se puede cargar, o un motivo propio de Core ML por el que no son compatibles. Una consulta vacía muestra los más descargados. `hit.verdict(report:inspectionFailed:)` es el veredicto de la mejor carpeta, o `nil` antes de inspeccionar el repositorio; `CompatibilityVerdict.sections(of:verdict:)` agrupa los resultados según ese veredicto, empezando por el mejor. `inspect(_:on:)` acepta cualquier `owner/repo` o URL de repositorio, aparezca o no en la búsqueda; el buscador de la app de ejemplo ofrece **Inspect** para uno pegado.
- **Sugerencias.** `ImageModelSuggestion` son datos estáticos, leídos en la fecha de `checkedOn`: el `id` del repositorio, `displayName`, `purpose`, `licenseSummary` (`licenseName` y `licenseNote`) y `cardURL`. Su `availability`, de tipo `ImageModelSuggestion.EngineSupport`, es `.coreML(downloadBytes:acceptsPicture:)` o `.missing(reason:filesBytes:statedMemoryGB:)`. Una sugerencia no es un veredicto: pasa su `inspectableRepoID`, que es `nil` cuando ningún motor puede ejecutar el modelo, a `inspect(_:on:)`. `memoryProblem(budgetGB:)` indica cuándo la memoria que declara la ficha supera un presupuesto, y `removingSuggested(from:)` quita los repositorios de `runnable` de los resultados de la búsqueda.
- **Estructura (solo nombres de archivo).** Una carpeta necesita `TextEncoder.mlmodelc`, `Unet.mlmodelc` o los dos `UnetChunk1/2.mlmodelc`, `VAEDecoder.mlmodelc`, `vocab.json` y `merges.txt`, y cada directorio de modelo debe contener `coremldata.bin`, `model.mil` y `weights/weight.bin`. Cuando una carpeta tiene tanto el Unet entero como sus partes, solo se descargan las partes, porque son las que usa el pipeline. Los modelos `SafetyChecker` y ControlNet no se descargan nunca, y un `VAEEncoder.mlmodelc` completo, solo cuando lo pides (su tamaño está en `imageEncoderBytes`). De esto se encarga `CoreMLDiffusionLayout`.
- **Reglas (a partir de `metadata.json`).** `CoreMLDiffusionRules` bloquea un Unet convertido sin classifier-free guidance (guía sin clasificador; lote de 1), los Unet de inpainting y de instruct-pix2pix, SDXL, los Unet con estado, las entradas adicionales como los residuos de ControlNet, un sistema operativo más reciente que el del dispositivo, una salida no cuadrada, un Unet fp16 de 1 GiB o más sin dividir en partes en el Neural Engine del iPhone, los modelos v-prediction, las carpetas en la raíz del repositorio y los repositorios de acceso restringido. La atención ORIGINAL es una salvedad: se ejecuta en la GPU. Los nombres LCM son una salvedad (el runtime no tiene un scheduler LCM); los nombres turbo, lightning, Hyper-SD, DMD y TCD establecen 4 pasos y una guía de 1.0; LCM, 8 y 1.0 (estimaciones). Una licencia que falta o que es `other`, o una marcada como no comercial (`nc`) o `community`, es una salvedad. Cuando la consulta de metadatos se omitió o falló, el veredicto es **Unknown**, nunca **Runs**; en los repositorios de acceso restringido esa consulta no se hace, y su veredicto es **Won't run**. Cada hallazgo es un `CompatibilityFinding` cuyo `rule` es su id (`R1`…`R19`, `FIT`).
- **Memoria.** El veredicto usa la estimación del motor, 2.2× los bytes exactos que indica la lista para la carpeta, pero la compara con el presupuesto del dispositivo (`HardwareAnalyzer.fitLevel(forWeightsBytes:kind: .diffusion, profile:)`): en el iPhone, todo el límite de memoria de la app; en un Mac, el límite del conjunto de trabajo (working set) de Metal. El motor la compara con la memoria libre en el momento de cargar (`HardwareProfile.availableMemoryBytes()`, que no incluye lo que la app ya ocupa), así que una carpeta calificada como **Fits** o **Tight** todavía se puede rechazar con `.insufficientMemory`. El factor 2.2 se midió con FLUX, no con Core ML, así que aquí es una estimación. Las carpetas SD 2.x en fp16 (unos 2.5 GB) resultan **Tight** frente al presupuesto de `DevicePreset.iPhone17Pro` (6.4 GB, una cifra de terceros); solo una ejecución en el dispositivo muestra el pico real.
- **Persistencia.** `CoreMLDiffusionModelStore` guarda los modelos adoptados en `UserDefaults`. Una vez que `TonamoxSharedStorage.configure(appGroup:)` ha aplicado un ámbito, los guarda en cambio en `AuraLocal/image-model-records.json`, que leen todas las apps del grupo; el primer acceso compartido copia ahí una sola vez los registros propios de la app (consulta [Compartir almacenamiento entre apps]({{ '/guide/models' | relative_url }}#sharing-storage-between-apps-app-group)). `all` devuelve primero el modelo integrado y después los registros por nombre visible, y el modelo integrado no se guarda nunca. Llama a `remember(_:)` cuando empiece una descarga, para que una descarga parcial aparezca en la lista después de reiniciar la app; `forget(_:)` quita un registro y deja los archivos (`delete()` los borra). El id del modelo no incluye la revisión, así que adoptar un commit más reciente de la misma carpeta reemplaza el registro. Adoptar la propia carpeta del modelo integrado da `stableDiffusion21Base` en su revisión fijada, porque ambos compartirían una misma carpeta en el disco. Los archivos en el disco siguen siendo la fuente de verdad (`isDownloaded`).
- **Borrado.** `CoreMLDiffusionModel.delete()` borra los archivos descargados y parciales de la carpeta, en la raíz de almacenamiento, en la raíz privada de la app cuando el almacenamiento es compartido, y en Caches. Mientras una descarga del repositorio mantiene su bloqueo, en esta app o en otra, lanza `ModelFilesInUseError` y no borra nada. Core ML guarda su copia compilada de un modelo en una caché que administra el sistema y que esto no toca. En una prueba en un Mac, un modelo para GPU con una descarga de 0.89 GB dejó ahí unos 1.9 GB.
- **Qué sale del dispositivo.** El texto de búsqueda y los id de los repositorios, que se envían a huggingface.co, y después la descarga. Las peticiones del inspector no llevan ningún token de Hugging Face, cookie ni cabecera `Authorization`, y la descarga no envía ningún token, así que los repositorios de acceso restringido se señalan, pero no se abren. Los prompts y las imágenes se quedan en el dispositivo.
- **Todavía no compatible.** SDXL (hacen falta un ejecutor aparte y una estimación de memoria medida en el teléfono), las carpetas en la raíz del repositorio, los repositorios que solo distribuyen archivos `.zip` o `.mlpackage` sin compilar, y los `.aimodel` de Core AI. El `SafetyChecker` del repositorio no se descarga, así que las imágenes no se filtran. No se garantiza la calidad de LCM y turbo con el DPM-Solver++ del runtime.
- **Sin verificar en iPhone.** Solo se ejecutó de principio a fin la carpeta de SD 1.5 de 6 bits de Apple, en un Mac y con la versión anterior a las imágenes de partida. Para todos los demás modelos no se han medido en iPhone la primera compilación para el Neural Engine, la latencia, la memoria máxima ni los cierres por falta de memoria (jetsam).

Los errores son `CoreMLDiffusionModelError`: `.invalidRepoID`, `.searchFailed`, `.repositoryUnavailable` (una lista con un código que no es 2xx, como 401, 403 o 404, o una lista que no se puede leer o que no tiene un sha de commit completo), `.rateLimited` (HTTP 429, con los segundos de espera cuando Hugging Face los envía; la pestaña Image reintenta entonces una vez por sí sola), `.network` y `.notRunnable`. Hugging Face responde 401 a las peticiones anónimas por un repositorio que no existe, así que un id mal escrito aparece como «not found, or private»; un repositorio de acceso restringido se lista sin problema y recibe en cambio el hallazgo R17.

### Peticiones, memoria y cancelación
{: id="requests-memory-and-cancellation" }

- **Validación.** `DiffusionRequest` acepta `steps` de 1 a 50, `guidanceScale` de 1 a 20 e `imageCount` de 1 a 4. Un prompt vacío o un valor fuera del intervalo lanza `OnDeviceImageGenError.invalidRequest(field:reason:)`; ningún valor se ajusta al límite.
- **Longitud del prompt.** El modelo lee 77 tokens, incluidos los de inicio y fin, es decir, 75 de tu prompt, e ignora el resto. `model.promptLength(of:)` devuelve un `DiffusionPromptLength` (`tokens`, `limit`, `isTruncated`) contado con el vocabulario del propio modelo, o `nil` mientras ese vocabulario no está en el disco y en visionOS. La primera llamada analiza el vocabulario, así que hazla fuera del actor principal.
- **Semilla.** Una semilla `nil` elige una al azar, que se devuelve en `DiffusionOutput.seed` y en cada `ImageGenResult.seed`. Las imágenes de una misma ejecución la comparten, así que para volver a obtener la imagen 2 de 4 hay que ejecutar otra vez las 4 con los mismos ajustes.
- **Archivos.** Cada imagen se escribe como `image-<index>.png`, desde 0, en `outputDirectory` (por defecto, una carpeta temporal nueva). Una ejecución posterior en la misma carpeta escribe `image-<index>-2.png`, después `-3`, y nunca reemplaza un archivo. Usa el `fileURL` de cada resultado.
- **Control de memoria.** Antes de cargar, el motor estima el pico como el tamaño de la descarga × 2.2 (`HardwareAnalyzer.peakMemoryGB(forWeightsBytes:kind: .diffusion)`, unos 2.36 GB) y lanza `.insufficientMemory` cuando `HardwareProfile.availableMemoryBytes()` indica menos. En iPhone y iPad, una memoria desconocida también bloquea (`.insufficientMemory` con 0 disponibles): iOS responde que el dato es desconocido cuando la app ya está en su límite de jetsam. En un Mac, desconocido solo significa que falló la consulta al kernel, y no bloquea. Un codificador de imágenes descargado suma su tamaño × 2.2 a la estimación (unos 151 MB para el modelo integrado) en las ejecuciones con una imagen de partida y siempre que los modelos se quedan cargados. Por eso, la primera imagen de partida puede lanzar `.insufficientMemory` en un motor que ya ha generado a partir de texto.
- **Modo de memoria.** `.automatic` mantiene los modelos cargados entre una ejecución y otra (`.resident`) cuando está libre al menos el doble del pico estimado y, si no, carga cada etapa bajo demanda (`.lowMemory`, más lento). Pasa `.resident` o `.lowMemory` para elegir. En `.lowMemory`, una ejecución cancelada o fallida descarga de la memoria la etapa que dejó cargada.
- **Unidades de cómputo.** `.neuralEngine` (por defecto) o `.gpu`. No hay una opción de solo CPU: en la CPU, los latentes de este modelo son NaN desde el primer paso, así que todas las imágenes salen negras (medido en macOS). El motor comprueba los latentes después de cada paso; un NaN o un infinito detiene la ejecución con `.generationFailed`.
- **No funciona en el simulador.** No tiene Neural Engine, y la vía de la CPU solo da imágenes negras, así que `generate` lanza `.simulatorUnsupported` antes de cargar nada. `engine.unavailability` lo indica de antemano, y `.unsupportedPlatform` en visionOS, para que una interfaz pueda decirlo antes de ofrecer la descarga. Haz las pruebas en un dispositivo.
- **De una en una.** Un segundo `generate` simultáneo en el mismo motor lanza `.busy`.
- **Cancelación.** Al cancelar la tarea que hace la llamada, la ejecución se detiene en el siguiente paso de eliminación de ruido (denoising) y lanza `CancellationError`. La carga del modelo y la decodificación final no se pueden interrumpir.
- **Segundo plano y condiciones del dispositivo.** En iPhone y iPad, pasar la app a segundo plano detiene la ejecución de la misma manera y lanza `GenerationInterrupted` (`.appBackgrounded`); mientras la app está en segundo plano, `generate` lo lanza antes de cargar. En un Mac, el segundo plano no detiene una ejecución. `CoreMLDiffusionEngine(deviceGuard: DeviceConditions())` activa la protección opcional por calor, modo de bajo consumo y batería, que se comprueba antes de la ejecución y cada `checkInterval` pasos; cuando corresponde bloquear, lanza `GenerationInterrupted` (`.deviceConditions`). Con los valores por defecto solo bloquea el calor crítico: el modo de bajo consumo únicamente avisa y la batería se ignora. Consulta [Memoria]({{ '/guide/memory' | relative_url }}#device-conditions).

Los errores son `OnDeviceImageGenError`: `.unsupportedPlatform` (visionOS), `.simulatorUnsupported`, `.modelNotDownloaded`, `.insufficientMemory`, `.invalidRequest`, `.startImageUnsupported`, `.imageEncoderNotDownloaded`, `.startImageUnreadable`, `.busy`, `.modelLoadFailed`, `.generationFailed`, `.filteredBySafetyChecker`, `.imagePlaygroundUnavailable` y `.consentDeclined`. Cada uno tiene un `errorDescription` y una `recoverySuggestion`.

### Rendimiento (estimado, no medido en un A19)
{: id="performance-estimated-not-measured-on-a19" }

| | Estimación | Base |
|--|----------|-------|
| Ejecución en caliente, 512×512, 20 pasos, iPhone 17 Pro / Pro Max | ~5–10 s | Apple midió 7.9 s en un iPhone 14 Pro Max (pesos de 6 bits, activaciones fp16, `SPLIT_EINSUM_V2`, Neural Engine); Apple dice que el modo de poca memoria añadió hasta 2 s |
| Primera ejecución en un dispositivo | hasta unos minutos | Core ML prepara el modelo para el Neural Engine una vez y guarda el resultado en caché |
| Memoria máxima | ~1.5–2.5 GB | la heurística de 2.2×; una cifra de terceros sitúa el límite de una app en un iPhone de 12 GB en unos 6.4 GB con los dos entitlements de aumento de memoria |
| Simulador de iOS | ninguna imagen | no hay Neural Engine y, en la CPU, los latentes son NaN; el motor lanza `.simulatorUnsupported` |

### Dependencia
{: id="dependency" }

`TonamoxImageGen` enlaza `StableDiffusion` de `apple/ml-stable-diffusion`, fijado con `exact: "1.1.1"` en iOS, macOS y Mac Catalyst (la 1.1.1 no declara visionOS, donde el motor lanza `.unsupportedPlatform`). Es exacta porque el `main` del proyecto original fija `swift-transformers` 0.1.8, que entra en conflicto con el mínimo 1.3 de Tonamox. Añade una sola versión fijada a la resolución de un proyecto que use Tonamox: `ml-stable-diffusion`. El `swift-argument-parser` que usa el target de su CLI ya está en el grafo a través de LocalLLMClient. El lockfile del propio Tonamox incorporó ambos. Apple presenta Core AI como el sucesor de Core ML, así que cuenta con una migración más adelante.

## Image Playground de Apple
{: id="apple-image-playground" }

`ImagePlaygroundPolicy` contiene los ajustes para presentar el `imagePlaygroundSheet` de Apple. Tonamox no genera mediante Image Playground; la interfaz y el pipeline de la hoja son de Apple.

```swift
import ImagePlayground
import TonamoxImageGen

content
    .imagePlaygroundSheet(isPresented: $presenting, concept: prompt) { url in /* move the file */ }
    // Always pass the list: the default `in:` is `.all`, which includes the ChatGPT style.
    .imagePlaygroundGenerationStyle(ImagePlaygroundPolicy.defaultStyle, in: ImagePlaygroundPolicy.allowedStyles)
```

- **Estilos.** `allowedStyles` es animación, ilustración y boceto. `.externalProvider` (ChatGPT) no se ofrece nunca.
- **Dónde se ejecuta.** `ImagePlaygroundPolicy.processing` sigue lo que declara Apple: en el dispositivo antes de OS 27 (para todos los estilos excepto el proveedor externo), en Private Cloud Compute a partir de OS 27, con límites diarios. Lee la versión principal del sistema operativo, así que se aplica la misma regla en iOS, macOS y visionOS. Ninguna API informa de ello en cada petición. Cuando `processing.leavesDevice` es true, pregunta al usuario antes de cada presentación; la app de ejemplo lo hace, y al rechazar no se envía nada y se muestra `.consentDeclined`.
- **Opciones.** En iOS, macOS y visionOS 26.4+, `.imagePlaygroundOptions(ImagePlaygroundPolicy.options)` desactiva la personalización.
- **Disponibilidad.** `supportsImagePlayground` es un único Bool, así que no se puede distinguir el motivo por el que es false (Apple Intelligence desactivado, región, idioma, dispositivo, simulador).
- **No se usa: `ImageCreator`.** Está obsoleto (deprecated) en iOS 27, su inicializador lanza ahí `notSupported`, y Apple dice que no compilará en la versión pública, lo que rompería la compilación de todos los que integran Tonamox.

## FLUX mediante mflux (macOS)
{: id="flux-via-mflux-macos" }

`MFluxEngine` añade la generación de texto a imagen con **FLUX** y una carga sencilla de `lora.safetensors`. Ejecuta [mflux](https://github.com/filipstrand/mflux) (FLUX sobre MLX de Apple) como un **subproceso**.

### Por qué FLUX se queda en macOS
{: id="why-flux-stays-on-macos" }

FLUX es un modelo de difusión de ~12B parámetros. Un paquete de Swift no puede incorporar el runtime de Python que mflux necesita, así que `TonamoxImageGen` localiza y ejecuta un `mflux-generate` ya instalado. Las consecuencias, dichas con claridad:

- **Solo macOS.** Fuera de macOS la API existe, pero `MFluxEngine.isAvailable == false` y `generate` lanza `.unsupportedPlatform`. Solo los pesos cuantizados ocupan 6.8–9.2 GB, y el pico es aproximadamente el doble, muy por encima del límite de memoria de una app de iPhone; usa ahí `CoreMLDiffusionEngine`.
- **Solo sin sandbox.** El App Sandbox de macOS bloquea la ejecución de una CLI externa, así que esto sirve para la CLI `tonamox` y para las apps sin sandbox (la app de ejemplo tiene `ENABLE_APP_SANDBOX = NO`), no para las apps con sandbox de la App Store. **No** hay disponible un motor en Swift que se ejecute dentro del proceso y sea compatible con el sandbox (`flux.swift`): fija `swift-transformers 0.1.x`, mientras que Tonamox usa `1.3.x`, un conflicto de dependencias que no se puede resolver.

### Requisitos previos
{: id="prerequisites" }

**1. Instala mflux** (una sola vez). La app de ejemplo tiene un botón **Install mflux** que ejecuta esto:

```bash
uv tool install mflux
```

**2. Elige un modelo que se pueda descargar.** Los alias `schnell` / `dev` a secas apuntan a los repositorios de HuggingFace de black-forest-labs, que son **de acceso restringido**: devuelven `401` sin una sesión iniciada y una licencia aceptada. Lo más fácil es un repositorio **ya cuantizado y sin acceso restringido**, que se descarga sin autenticación:

- `dhairyashil/FLUX.1-schnell-mflux-4bit` (4 bits, ~9 GB)
- `dhairyashil/FLUX.1-schnell-mflux-8bit` (8 bits)

> Usar un alias con `--quantize` descarga el modelo **completo** (decenas de GB) y lo cuantiza al cargarlo; un repositorio ya cuantizado descarga solo los pesos cuantizados. Lo primero es lo que hacen los valores por defecto: `ImageGenRequest(prompt:)` y `tonamox imagegen "…"` usan `model: "schnell"` con `quantize: 4`, así que pasa siempre un repositorio sin acceso restringido en `model` (`--model`), además de `baseModel` (`--base-model`).

### Swift
{: id="swift" }

```swift
import TonamoxImageGen

let engine = MFluxEngine()
guard engine.isAvailable else { /* macOS + mflux required */ return }

let result = try await engine.generate(ImageGenRequest(
    prompt: "a red fox in snow, cinematic lighting",
    model: "dhairyashil/FLUX.1-schnell-mflux-4bit",
    baseModel: "schnell",          // required for custom repos; omit for the bare aliases
    steps: 4,
    seed: 42,
    lowRAM: false,                 // true trades speed for a smaller peak
    loras: [LoRA(url: loraURL, scale: 0.9)]
))
result.image     // PlatformImage
result.fileURL   // PNG on disk
result.seed      // the seed used, also when the request had none
```

- **Tamaño.** `width` y `height` son 1024 por defecto. Los lados de FLUX son múltiplos de 16; mflux 0.18.0 redondea hacia abajo los demás valores.
- **Archivos.** Cada ejecución escribe `image-<seed>-<UUID>.png` en `outputDirectory` (por defecto, una carpeta temporal nueva), así que las ejecuciones en una misma carpeta nunca chocan.
- **Cancelación.** Al cancelar la tarea se pide a mflux que se detenga y, si no lo ha hecho a los 5 segundos, se fuerza su cierre. La llamada lanza `CancellationError` cuando el proceso ya ha terminado. Una ejecución cancelada o fallida no deja ningún PNG.
- **Metadatos.** mflux 0.18.0 escribe dentro de cada PNG el prompt, la semilla y las rutas completas de los archivos LoRA. `MFluxEngine(removesMetadata: true)` reescribe el archivo solo con los píxeles; el valor por defecto es `false`.

Los errores tienen tipo (`ImageGenError`): `.engineNotFound(installHint:)`, `.loraNotFound`, `.unsupportedPlatform`, `.generationFailed`, `.outputMissing`.

La cancelación, los nombres de archivo y los metadatos se probaron con sustitutos de mflux; el mflux real no se ha ejecutado con esta versión.

### CLI
{: id="cli" }

```bash
tonamox imagegen "a red fox in snow" \
  --model dhairyashil/FLUX.1-schnell-mflux-4bit --base-model schnell \
  --lora /path/to/style.safetensors --lora-scale 0.9 \
  --width 768 --height 1024 --steps 4 --seed 42
```

Opciones de `tonamox imagegen`: `--model`, `--base-model`, `--width`, `--height`, `--steps`, `--seed`, `--quantize` y `--low-ram` se comprueban y se pasan a mflux. `--width` y `--height` aceptan un múltiplo de 16 entre 256 y 2048 (1024 por defecto). `--lora <file>` se puede repetir, y `--lora-scale S` establece la escala del `--lora` anterior; se convierten en los `--lora-paths`/`--lora-scales` de mflux. `--out <dir>` elige la carpeta (por defecto, una temporal). La CLI imprime la ruta del PNG en la salida estándar (stdout) y la semilla en la salida de error (stderr), y conserva los metadatos de mflux, así que el archivo que compartes muestra tu prompt y las rutas de los LoRA. Los códigos de salida y Ctrl-C se explican en la [guía de la CLI]({{ '/guide/cli' | relative_url }}#commands).

### Rendimiento (medido)
{: id="performance-measured" }

M1 Pro (32 GB), schnell de 4 bits, 1024×1024, 4 pasos:

| Métrica | Valor |
|--------|-------|
| Memoria máxima del proceso (footprint) | **≈ 20 GB** (pico durante la ejecución, no los ~9 GB que ocupa en el disco) |
| Velocidad | **≈ 25 s/paso → ~100 s** de difusión; ~2–3 min/imagen con la carga del modelo |
| Descarga de la primera ejecución | ~9 GB (ya cuantizado), según la velocidad de la red |

Cabe en un Mac de 32 GB, pero funciona mejor **en exclusiva**: el pico de ~20 GB se acerca mucho al límite de memoria fija (wired) de Metal, de ~21.5 GB, así que no cargues un LLM al mismo tiempo. Una resolución menor (512×512) es bastante más rápida.

## Historial de imágenes
{: id="image-history" }

`ImageHistoryStore` guarda en el dispositivo las imágenes generadas, con lo necesario para repetirlas. Funciona con cualquiera de los motores. No se guarda nada si no lo llamas. Este código guarda la ejecución de [Partir de una imagen](#starting-from-a-picture):

```swift
let store = ImageHistoryStore.standard
let finishedAt = Date()                              // one date per run keeps its images in order
for (index, result) in output.images.enumerated() {
    let record = ImageHistoryRecord(
        createdAt: finishedAt, engine: .coreML, modelID: model.id, modelName: model.displayName,
        modelRevision: model.revision, prompt: request.prompt, finalPrompt: request.prompt,
        steps: request.steps, guidance: Double(request.guidanceScale), seed: result.seed,
        imageIndex: index, imageCount: request.imageCount,
        width: model.imageSide, height: model.imageSide, strength: request.strength)
    try await store.save(record, imageAt: result.fileURL, startImagePNG: photo.pngData())
}

let records = await store.records()                  // newest first
if let newest = records.first {
    let picture = store.imageURL(for: newest)        // only builds a path: no await
    try await store.delete(id: newest.id)
}
let bytes = await store.totalBytes()
try await store.deleteAll()
```

- **Dónde.** `.standard` usa la carpeta `Application Support/<bundle id>/ImageHistory` de la propia app, nunca el App Group. `ImageHistoryStore(directory:)` acepta otra carpeta. La carpeta se excluye de las copias de seguridad.
- **Qué.** Una carpeta por imagen: el PNG, la imagen de partida si la había, y `record.json` con el prompt tal como se escribió y tal como se envió, el modelo, la revisión, la semilla y los ajustes. Un PNG se copia tal cual, metadatos incluidos; los demás formatos se convierten a PNG. En una ejecución sin imagen de partida, pasa `nil` como `startImagePNG` y omite `strength`.
- **Sin borrado automático.** No hay límite en el número de imágenes. Muestra `totalBytes()` y ofrece la opción de borrar.
- **Dispositivo bloqueado.** Los archivos piden a iOS la clase de protección «complete unless open», así que no se pueden leer mientras el dispositivo está bloqueado. `records()` omite lo que no puede leer: llámalo de nuevo cuando la app pase a estar activa. No se ha comprobado en un iPhone.
- **Texto en la imagen.** Stable Diffusion 1.x y 2.x no pueden escribir letras legibles, así que dibújalas sobre la imagen terminada: `try PictureCaption("Madrid, 2026")?.pngData(over: file)` devuelve una copia con una línea muy pequeña en la esquina inferior derecha, con contorno para que se lea sobre partes oscuras y claras. La copia es un PNG con la orientación ya aplicada y con los metadatos del archivo. Decodifica la imagen completa, así que llámalo fuera del actor principal; `drawn(on:)` hace lo mismo con un `CGImage`. Con un texto en blanco el resultado es `nil`, y en `PictureCaption.text` los saltos de línea son espacios. Una línea más ancha que la mitad de la imagen se dibuja hasta un 15 % más pequeña y, si aun así no cabe, su final pasa a ser «…»; `isTruncated(width:height:)` lo indica antes de dibujar. El PNG guardado queda limpio y `ImageHistoryRecord.caption` conserva el texto; `setCaption(_:of:)` lo cambia después, o lo quita con `nil`. Las versiones de la app sin este campo siguen mostrando la imagen y omiten el texto.
- **Motor.** `ImageHistoryRecord.Engine` es `.coreML`, `.flux`, `.imagePlayground` o `.unknown(String)`, para los registros que escribió una versión más reciente.

## La pestaña Image de las apps de ejemplo
{: id="the-image-tab-in-the-example-apps" }

- **Imagen de partida (solo Core ML).** Elígela de Fotos (iOS) o de un archivo; solo se usa su cuadrado central. **How much to change** va del 5 al 95 % y muestra cuántos pasos se ejecutarán. La sección ofrece el codificador de imágenes, con su tamaño, y pregunta antes de descargarlo. Con una imagen elegida, **Generate** está desactivado, con el motivo debajo, si falta el codificador, si el modelo no puede partir de una imagen o si con los ajustes no se ejecutaría ningún paso. Un modelo añadido con una versión anterior indica que no puede partir de una imagen; añádelo de nuevo desde **Find on Hugging Face…**.
- **Ayudas para el prompt (solo Core ML).** El estilo predefinido y las opciones de **Light, framing, lens, mood** solo añaden palabras al prompt, y **Text sent to the model** muestra el resultado. Aparece un aviso cuando es más largo de lo que lee el modelo. Las palabras añadidas van al final, así que son las primeras que se ignoran.
- **Texto en la imagen (Text on the picture).** Opcional: una línea corta que la app, no el modelo, escribe muy pequeña en la esquina inferior derecha. Escríbela antes de generar con Core ML, o añádela, cámbiala y quítala después en los detalles de cualquier imagen de la lista. La imagen grande y lo que compartes llevan el texto; las miniaturas y el archivo guardado no, y ese archivo es también el que muestra **Reveal in Finder** en el Mac. **Use these settings** lo recupera en las imágenes de Core ML; los paneles de FLUX y de Apple indican que no lo conservan. No uses una copia compartida como imagen de partida: el modelo convertiría sus letras en símbolos.
- **Historial.** Las imágenes de todos los motores comparten una sola lista. **Save to history** está activado por defecto. Si se desactiva, las imágenes nuevas se marcan como **Not saved**: salen de la lista cuando se cierra la app, y sus archivos se borran, como muy tarde, cuando se vuelve a abrir. **Use these settings** rellena el formulario e indica lo que no pudo restaurar. **Generate again** repite la ejecución con su semilla, incluidas todas sus imágenes. **Delete all saved images…** no toca las que no están guardadas.
- **Image Playground.** El historial guarda solo el prompt y el estilo enviados a la hoja de Apple, que no informa de ninguna semilla, así que **Generate again** está desactivado para esas imágenes.
- **Salir de la app.** En iPhone y iPad, salir de la app o bloquear la pantalla detiene una ejecución en el dispositivo. Un aviso, **The image was not finished**, ofrece entonces **Generate again**, que empieza de nuevo desde el primer paso con los mismos ajustes y la misma semilla. Esa opción se pierde si iOS cierra la app. La pantalla se mantiene encendida durante una ejecución. En el Mac, una ejecución continúa en segundo plano y después de cerrar su ventana.
- **Panel de FLUX (Mac).** Tiene **Cancel**, ancho y alto de 256 a 2048 en incrementos de 64, y muestra la semilla de cada ejecución. Sus imágenes van al mismo historial, sin los metadatos de mflux. Los archivos LoRA no se guardan ahí: añádelos de nuevo para repetir una imagen. Al salir de la app se pide a mflux que se detenga.

En un iPhone, estas pantallas cargaron el modelo integrado en alrededor de un minuto la primera vez; la imagen resultante no se ha comprobado. No se ha probado cerrar la ventana durante una ejecución en un Mac.

## Encontrar un modelo que quepa (filtro de compatibilidad)
{: id="finding-a-model-that-fits-compatibility-filter" }

`HuggingFaceSearch` busca en HF, y `ModelCompatibilityChecker` dice si un resultado se ejecuta en **este** equipo; en un pipeline de difusión, suma el tamaño de todos los `.safetensors` y aplica el multiplicador de pico que se indica más abajo (consulta [Buscar modelos compatibles]({{ '/guide/models' | relative_url }}#finding-compatible-models)). La pestaña Image de la app de ejemplo (FLUX, macOS) tiene **Search HuggingFace…**, con un interruptor **Only what runs**, distintivos de acceso restringido y de tipo, y un botón **Use** que rellena el modelo.

```swift
let checker = ModelCompatibilityChecker()
let hits = try await HuggingFaceSearch.search("flux schnell mflux", sort: .downloads)
for hit in hits {
    let report = await checker.check(hit.id, on: .thisDevice())
    print(hit.id, hit.gated ? "(gated)" : "", report.status.label, report.bestFit?.summary ?? "")
}
```

**Por qué importa `kind`.** Juzgar una descarga por lo que ocupa en el disco es engañoso con los modelos de imagen:

| Tipo | RAM máxima frente a los pesos | Admite la carga por capas |
|------|--------------------|------------------|
| `.llm` | ~1.15× (pesos + sobrecarga + KV) | sí |
| `.diffusion` | **~2.2×** (codificador de texto + VAE + activaciones, todo en memoria a la vez) | no |

El 2.2× está medido, no supuesto: FLUX schnell de 4 bits ocupa 9.2 GB en el disco y llega a un pico de ~20 GB. Validado con el repositorio real: 8.9 GB de `.safetensors` → pico estimado de 19.7 GB, frente a los ~20 GB medidos. Así, un FLUX de 6.8 GB aparece correctamente como **demasiado grande** (too large) en un Mac con un presupuesto de 13 GB (el límite de su conjunto de trabajo de Metal, no su memoria libre), como **bien** (good) con ~20 GB y como **excelente** (excellent) solo a partir de ~25 GB, mientras que un cálculo ingenuo basado en el tamaño lo habría llamado «excelente» siempre.

`hit.gated` señala los repositorios que necesitan iniciar sesión en HuggingFace (los de FLUX de black-forest-labs son de acceso restringido), para que puedas elegir en su lugar una réplica sin acceso restringido.

## Notas sobre LoRA
{: id="lora-notes" }

`TonamoxImageGen` acepta **solo archivos `.safetensors` locales** (una ruta que no existe lanza `ImageGenError.loraNotFound`); un LoRA de Hugging Face hay que descargarlo antes. Se pueden usar varios LoRA, cada uno con su escala. mflux incluye además estilos seleccionados (`--lora-style`) y un toolchain `mflux-lora-library` / `mflux-train` para crear los tuyos, algo que queda fuera del alcance de `TonamoxImageGen`, que es cargar, no entrenar.
