---
layout: docs
title: Generación de imágenes
description: "De texto a imagen en iPhone y Mac con Stable Diffusion en Core ML, Image Playground de Apple con consentimiento previo, y FLUX + lora.safetensors en macOS mediante mflux."
lang: es
source_rev: 86e782602e155b25ea1414c235a8d0ad7f1f930f
source_hash: c1fa690c95b65402
source_date: "2026-12-23"
search_exclude: true
---

# Generación de imágenes + LoRA
{: id="image-generation--lora" }

`TonamoxImageGen` tiene dos motores y una política:

| Vía | Plataformas | Dónde se ejecuta | Notas |
|------|-----------|---------------|-------|
| `CoreMLDiffusionEngine` | iOS, macOS | Este dispositivo | Stable Diffusion 2.1 base integrado (512×512, descarga única de ~1.07 GB), o una carpeta SD 1.x/2.x de Core ML de Hugging Face que `CoreMLDiffusionInspector` acepte |
| Image Playground de Apple (`ImagePlaygroundPolicy`) | iOS 18.4+, macOS 15.4+, visionOS 2.4+ (la app de ejemplo lo usa solo en iOS) | En el dispositivo antes de OS 27; en los servidores de Apple a partir de OS 27 | La hoja es de Apple; Tonamox solo establece sus estilos y opciones |
| `MFluxEngine` | macOS | Este Mac | FLUX + `lora.safetensors` mediante la CLI de mflux |

## En el dispositivo (iPhone y Mac): Stable Diffusion con Core ML
{: id="on-device-iphone-and-mac-core-ml-stable-diffusion" }

`CoreMLDiffusionEngine` ejecuta dentro del proceso el pipeline de [Core ML Stable Diffusion](https://github.com/apple/ml-stable-diffusion) de Apple. El único tráfico de red es la descarga del modelo, que se hace una sola vez; los prompts y las imágenes se quedan en el dispositivo.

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

La pestaña **Image** de la app de ejemplo ejecuta este motor. En iOS, sus segmentos son **On device** y **Apple** (Image Playground); en macOS, **FLUX (mflux)** y **Stable Diffusion (Core ML)**. Un selector **Model** muestra el modelo integrado y todos los modelos adoptados de Hugging Face, con «Ready» o «Not downloaded» en cada fila; **Find on Hugging Face…** abre una búsqueda con un veredicto por repositorio y por carpeta (consulta [Otros modelos de Hugging Face](#other-models-from-hugging-face)). Al elegir un modelo se aplican sus pasos, su guía (guidance) y su unidad de cómputo. La pestaña pregunta antes de descargar y muestra el tamaño y la licencia, ofrece las unidades de cómputo y el modo de memoria en **Advanced** (de 1 a 50 pasos, para admitir también los modelos de pocos pasos: 4 para los nombres de tipo turbo, 8 para LCM) y comparte cada imagen con **Share**. La opción **Guardar imagen** (Save Image) de la hoja para compartir añade la imagen a Fotos solo cuando la app declara `NSPhotoLibraryAddUsageDescription`, como hace la app de ejemplo. **Delete** (o **Remove**, cuando un modelo de Hugging Face no está descargado por completo) quita un modelo adoptado junto con sus archivos y selecciona el integrado. En un dispositivo donde el motor puede ejecutarse, **Use this model** (y después **Use**, en una alerta con el tamaño y la licencia) añade y selecciona el modelo e inicia su descarga; en el simulador solo lo añade y lo selecciona, no se descarga nada, y los veredictos de encaje usan ahí la memoria del Mac.

<img src="{{ '/media/screenshots/image-start.png' | relative_url }}" alt="Pantalla de TonamoxImage con los segmentos On device y Apple y un modelo Stable Diffusion que no está descargado; un aviso dice que no puede producir imágenes en el simulador" width="280">

La pestaña Image de TonamoxImage en el simulador, donde este motor no puede producir imágenes.

### El modelo
{: id="the-model" }

`CoreMLDiffusionModel.stableDiffusion21Base` es la conversión de Apple de Stable Diffusion 2.1 base, paletizada (palettized) a 6 bits (`apple/coreml-stable-diffusion-2-1-base-palettized`, `split_einsum_v2/compiled`), fijada a la revisión `dca5f2fda9c5143c71aded72bbb4ce39f3c2cc9c` para que una nueva subida en el proyecto original (upstream) no pueda cambiar lo que se ejecuta.

- **Descarga.** 17 archivos, 1,072,887,285 bytes: el codificador de texto, el Unet y el decodificador VAE (`.mlmodelc`), más `vocab.json` y `merges.txt`. Se omite el codificador VAE, que solo hace falta para pasar de imagen a imagen. El repositorio no es de acceso restringido y no se envía ningún token de Hugging Face.
- **Almacenamiento.** `ModelDownloads.downloadFolder(repoID:revision:folder:include:auth:progress:)` escribe en `<root>/huggingface/hub/models--apple--coreml-stable-diffusion-2-1-base-palettized/snapshots/main/split_einsum_v2/compiled`, dentro de `ModelStorage.rootDirectory` (Application Support, excluido de las copias de seguridad; consulta [Dónde se guardan los modelos]({{ '/guide/models' | relative_url }}#where-models-are-stored)), reanuda los archivos `.partial` y comprueba el SHA-256 de cada archivo LFS. Una carpeta que una versión anterior descargó en Caches se usa desde ahí hasta que se migra (`resourcesDirectory`). Los archivos se pueden borrar entre una ejecución y otra, así que `generate` vuelve a comprobar `isDownloaded` en cada llamada. La carpeta registra la revisión de la que vienen sus archivos, e `isDownloaded` exige la fijada. Los archivos de cualquier otra revisión, completos o parciales, se borran antes de la descarga siguiente. La lista «Descargas» de TonamoxUI muestra cada modelo de imagen como una copia instantánea (snapshot) MLX en pausa de su repositorio. Ahí, «Reanudar» está desactivado; «Eliminar» quita todas las carpetas de ese repositorio y no descarga de la memoria un motor de imágenes en ejecución. `CoreMLDiffusionModel.delete()` borra solo la carpeta propia del modelo (`ModelDownloads.deleteFolder(repoID:folder:)`).
- **Salida.** Solo 512×512: la forma de entrada del Unet es fija. Sin LoRA.
- **Sin comprobador de seguridad.** El repositorio no incluye ningún `SafetyChecker.mlmodelc`, así que nada filtra las imágenes. Una app que distribuya esto tiene que tomar su propia decisión sobre moderación.
- **Licencia.** CreativeML Open RAIL++-M, que restringe algunos usos y exige trasladar esas restricciones a tus usuarios. Léela en la [ficha del modelo](https://huggingface.co/apple/coreml-stable-diffusion-2-1-base-palettized).
- **Calidad.** Claramente por debajo de FLUX, SDXL o Image Playground; las manos y el texto en las imágenes salen mal.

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

- **Búsqueda.** `search(_:limit:)` hace tres consultas: por la etiqueta `coreml`, por la etiqueta `core-ml` y por nombre con «coreml» añadido, así que aparecen los repositorios que tienen cualquiera de las dos etiquetas o ninguna. Una palabra sola no serviría: sus primeros resultados son todos repositorios de diffusers. Si se pega la URL de un repositorio, se busca su id. Solo conserva los repositorios cuyos nombres de archivo muestran una carpeta que se puede cargar, o un motivo propio de Core ML por el que no son compatibles. Una consulta vacía muestra los más descargados. `inspect(_:on:)` acepta cualquier `owner/repo` o URL de repositorio, aparezca o no en la búsqueda; el buscador de la app de ejemplo ofrece **Inspect** para uno pegado.
- **Estructura (solo nombres de archivo).** Una carpeta necesita `TextEncoder.mlmodelc`, `Unet.mlmodelc` o los dos `UnetChunk1/2.mlmodelc`, `VAEDecoder.mlmodelc`, `vocab.json` y `merges.txt`, y cada directorio de modelo debe contener `coremldata.bin`, `model.mil` y `weights/weight.bin`. Cuando una carpeta tiene tanto el Unet entero como sus partes, solo se descargan las partes, porque son las que usa el pipeline. Los modelos `VAEEncoder`, `SafetyChecker` y ControlNet no se descargan nunca. De esto se encarga `CoreMLDiffusionLayout`.
- **Reglas (a partir de `metadata.json`).** `CoreMLDiffusionRules` bloquea un Unet convertido sin classifier-free guidance (guía sin clasificador; lote de 1), los Unet de inpainting y de instruct-pix2pix, SDXL, los Unet con estado, las entradas adicionales como los residuos de ControlNet, un sistema operativo más reciente que el del dispositivo, una salida no cuadrada, un Unet fp16 de 1 GiB o más sin dividir en partes en el Neural Engine del iPhone, los modelos v-prediction, las carpetas en la raíz del repositorio y los repositorios de acceso restringido. La atención ORIGINAL es una salvedad: se ejecuta en la GPU. Los nombres LCM son una salvedad (el runtime no tiene un scheduler LCM); los nombres turbo, lightning, Hyper-SD, DMD y TCD establecen 4 pasos y una guía de 1.0; LCM, 8 y 1.0 (estimaciones). Una licencia que falta o que es `other`, o una marcada como no comercial (`nc`) o `community`, es una salvedad. Cuando la consulta de metadatos se omitió o falló, el veredicto es **Unknown**, nunca **Runs**; en los repositorios de acceso restringido esa consulta no se hace, y su veredicto es **Won't run**. Cada hallazgo es un `CompatibilityFinding` cuyo `rule` es su id (`R1`…`R19`, `FIT`).
- **Memoria.** El veredicto usa la estimación del motor, 2.2× los bytes exactos que indica la lista para la carpeta, pero la compara con el presupuesto del dispositivo (`HardwareAnalyzer.fitLevel(forWeightsBytes:kind: .diffusion, profile:)`): en el iPhone, todo el límite de memoria de la app; en un Mac, el límite del conjunto de trabajo (working set) de Metal. El motor la compara con la memoria libre en el momento de cargar (`HardwareProfile.availableMemoryBytes()`, que no incluye lo que la app ya ocupa), así que una carpeta calificada como **Fits** o **Tight** todavía se puede rechazar con `.insufficientMemory`. El factor 2.2 se midió con FLUX, no con Core ML, así que aquí es una estimación. Las carpetas SD 2.x en fp16 (unos 2.5 GB) resultan **Tight** frente al presupuesto de `DevicePreset.iPhone17Pro` (6.4 GB, una cifra de terceros); solo una ejecución en el dispositivo muestra el pico real.
- **Persistencia.** `CoreMLDiffusionModelStore` guarda los modelos adoptados en `UserDefaults`. Una vez que `TonamoxSharedStorage.configure(appGroup:)` ha aplicado un ámbito, los guarda en cambio en `AuraLocal/image-model-records.json`, que leen todas las apps del grupo; el primer acceso compartido copia ahí una sola vez los registros propios de la app (consulta [Compartir almacenamiento entre apps]({{ '/guide/models' | relative_url }}#sharing-storage-between-apps-app-group)). `all` devuelve primero el modelo integrado y después los registros por nombre visible, y el modelo integrado no se guarda nunca. Llama a `remember(_:)` cuando empiece una descarga, para que una descarga parcial aparezca en la lista después de reiniciar la app; `forget(_:)` quita un registro y deja los archivos (`delete()` los borra). El id del modelo no incluye la revisión, así que adoptar un commit más reciente de la misma carpeta reemplaza el registro. Adoptar la propia carpeta del modelo integrado da `stableDiffusion21Base` en su revisión fijada, porque ambos compartirían una misma carpeta en el disco. Los archivos en el disco siguen siendo la fuente de verdad (`isDownloaded`).
- **Borrado.** `CoreMLDiffusionModel.delete()` borra los archivos descargados y parciales de la carpeta, en la raíz de almacenamiento, en la raíz privada de la app cuando el almacenamiento es compartido, y en Caches. Mientras una descarga del repositorio mantiene su bloqueo, en esta app o en otra, lanza `ModelFilesInUseError` y no borra nada. Core ML guarda su copia compilada de un modelo en una caché que administra el sistema y que esto no toca. En una prueba en un Mac, un modelo para GPU con una descarga de 0.89 GB dejó ahí unos 1.9 GB.
- **Qué sale del dispositivo.** El texto de búsqueda y los id de los repositorios, que se envían a huggingface.co, y después la descarga. Las peticiones del inspector no llevan ningún token de Hugging Face, cookie ni cabecera `Authorization`, y la descarga no envía ningún token, así que los repositorios de acceso restringido se señalan, pero no se abren. Los prompts y las imágenes se quedan en el dispositivo.
- **Todavía no compatible.** SDXL (hacen falta un ejecutor aparte y una estimación de memoria medida en el teléfono), las carpetas en la raíz del repositorio, los repositorios que solo distribuyen archivos `.zip` o `.mlpackage` sin compilar, y los `.aimodel` de Core AI. El `SafetyChecker` del repositorio no se descarga, así que las imágenes no se filtran. No se garantiza la calidad de LCM y turbo con el DPM-Solver++ del runtime.
- **Sin verificar en iPhone.** Con este código solo se ejecutó de principio a fin la carpeta de SD 1.5 de 6 bits de Apple, en un Mac. Para todos los demás modelos no se han medido en iPhone la primera compilación para el Neural Engine, la latencia, la memoria máxima ni los cierres por falta de memoria (jetsam).

Los errores son `CoreMLDiffusionModelError`: `.invalidRepoID`, `.searchFailed`, `.repositoryUnavailable` (una lista con un código que no es 2xx, como 401, 403 o 404, o una lista que no se puede leer o que no tiene un sha de commit completo), `.network` y `.notRunnable`. Hugging Face responde 401 a las peticiones anónimas por un repositorio que no existe, así que un id mal escrito aparece como «not found, or private»; un repositorio de acceso restringido se lista sin problema y recibe en cambio el hallazgo R17.

### Peticiones, memoria y cancelación
{: id="requests-memory-and-cancellation" }

- **Validación.** `DiffusionRequest` acepta `steps` de 1 a 50, `guidanceScale` de 1 a 20 e `imageCount` de 1 a 4. Un prompt vacío o un valor fuera del intervalo lanza `OnDeviceImageGenError.invalidRequest(field:reason:)`; ningún valor se ajusta al límite. Una semilla `nil` elige una al azar, que se devuelve en `DiffusionOutput.seed`. Las imágenes de una misma ejecución comparten esa semilla.
- **Control de memoria.** Antes de cargar, el motor estima el pico como el tamaño de la descarga × 2.2 (`HardwareAnalyzer.peakMemoryGB(forWeightsBytes:kind: .diffusion)`, unos 2.36 GB) y lanza `.insufficientMemory` cuando `HardwareProfile.availableMemoryBytes()` indica menos. En iPhone y iPad, una memoria desconocida también bloquea (`.insufficientMemory` con 0 disponibles): iOS responde que el dato es desconocido cuando la app ya está en su límite de jetsam. En un Mac, desconocido solo significa que falló la consulta al kernel, y no bloquea.
- **Modo de memoria.** `.automatic` mantiene los modelos cargados entre una ejecución y otra (`.resident`) cuando está libre al menos el doble del pico estimado y, si no, carga cada etapa bajo demanda (`.lowMemory`, más lento). Pasa `.resident` o `.lowMemory` para elegir. En `.lowMemory`, una ejecución cancelada o fallida descarga de la memoria la etapa que dejó cargada.
- **Unidades de cómputo.** `.neuralEngine` (por defecto) o `.gpu`. No hay una opción de solo CPU: en la CPU, los latentes de este modelo son NaN desde el primer paso, así que todas las imágenes salen negras (medido en macOS). El motor comprueba los latentes después de cada paso; un NaN o un infinito detiene la ejecución con `.generationFailed`.
- **No funciona en el simulador.** No tiene Neural Engine, y la vía de la CPU solo da imágenes negras, así que `generate` lanza `.simulatorUnsupported` antes de cargar nada. `engine.unavailability` lo indica de antemano, y `.unsupportedPlatform` en visionOS, para que una interfaz pueda decirlo antes de ofrecer la descarga. Haz las pruebas en un dispositivo.
- **De una en una.** Un segundo `generate` simultáneo en el mismo motor lanza `.busy`.
- **Cancelación.** Al cancelar la tarea que hace la llamada, la ejecución se detiene en el siguiente paso de eliminación de ruido (denoising) y lanza `CancellationError`. La carga del modelo y la decodificación final no se pueden interrumpir.
- **Segundo plano y condiciones del dispositivo.** Pasar la app a segundo plano detiene la ejecución de la misma manera y lanza `GenerationInterrupted` (`.appBackgrounded`); mientras la app está en segundo plano, `generate` lo lanza antes de cargar. `CoreMLDiffusionEngine(deviceGuard: DeviceConditions())` activa la protección opcional por calor, modo de bajo consumo y batería, que se comprueba antes de la ejecución y cada `checkInterval` pasos; cuando corresponde bloquear, lanza `GenerationInterrupted` (`.deviceConditions`). Con los valores por defecto solo bloquea el calor crítico: el modo de bajo consumo únicamente avisa y la batería se ignora. Consulta [Memoria]({{ '/guide/memory' | relative_url }}#device-conditions).

Los errores son `OnDeviceImageGenError`: `.unsupportedPlatform` (visionOS), `.simulatorUnsupported`, `.modelNotDownloaded`, `.insufficientMemory`, `.invalidRequest`, `.busy`, `.modelLoadFailed`, `.generationFailed`, `.filteredBySafetyChecker`, `.imagePlaygroundUnavailable` y `.consentDeclined`. Cada uno tiene un `errorDescription` y una `recoverySuggestion`.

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
```

Los errores tienen tipo (`ImageGenError`): `.engineNotFound(installHint:)`, `.loraNotFound`, `.unsupportedPlatform`, `.generationFailed`, `.outputMissing`.

### CLI
{: id="cli" }

```bash
tonamox imagegen "a red fox in snow" \
  --model dhairyashil/FLUX.1-schnell-mflux-4bit --base-model schnell \
  --lora /path/to/style.safetensors --lora-scale 0.9 \
  --steps 4 --seed 42
```

Opciones de `tonamox imagegen`: `--model`, `--base-model`, `--steps`, `--seed`, `--quantize` y `--low-ram` pasan directamente a mflux. `--lora <file>` se puede repetir, y `--lora-scale S` establece la escala del `--lora` anterior; se convierten en los `--lora-paths`/`--lora-scales` de mflux. `--out <dir>` elige la carpeta de `image.png` (por defecto, una carpeta temporal), y la CLI imprime la ruta del PNG. El ancho y el alto son fijos en la CLI, de 1024×1024; en Swift, establece `ImageGenRequest(width:height:)`.

### Rendimiento (medido)
{: id="performance-measured" }

M1 Pro (32 GB), schnell de 4 bits, 1024×1024, 4 pasos:

| Métrica | Valor |
|--------|-------|
| Memoria máxima del proceso (footprint) | **≈ 20 GB** (pico durante la ejecución, no los ~9 GB que ocupa en el disco) |
| Velocidad | **≈ 25 s/paso → ~100 s** de difusión; ~2–3 min/imagen con la carga del modelo |
| Descarga de la primera ejecución | ~9 GB (ya cuantizado), según la velocidad de la red |

Cabe en un Mac de 32 GB, pero funciona mejor **en exclusiva**: el pico de ~20 GB se acerca mucho al límite de memoria fija (wired) de Metal, de ~21.5 GB, así que no cargues un LLM al mismo tiempo. Una resolución menor (512×512) es bastante más rápida.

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
