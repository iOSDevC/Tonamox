---
layout: docs
title: Instalación
description: "Añade Tonamox a tu proyecto de iOS, macOS o visionOS con Swift Package Manager."
lang: es
source_rev: dd886ba5c4baf3f6088554ed05330cfedb8c861d
source_hash: 4ab6c2f19d564867
source_date: "2026-12-25"
search_exclude: true
---

# Instalación
{: .no_toc id="installation" }

## Contenido
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

{: .important }
> Tonamox se distribuye bajo la licencia **AGPL-3.0-or-later** o bajo una licencia comercial del titular de los derechos de autor. Según la AGPL, una app o un paquete que lo enlace y se distribuya debe publicarse bajo términos compatibles con la AGPL-3.0, con su código fuente disponible; y si modificas Tonamox y permites que otras personas lo usen a través de una red, también debes ofrecerles el código fuente de tu versión. Las condiciones de la AGPL entran en conflicto con los términos de la App Store; una app de código cerrado, una publicación en la App Store o un servicio de red cuyo código fuente no publicas necesita la licencia comercial. Los modelos que descargas tienen sus propias licencias. Este párrafo es una traducción: prevalecen el texto en inglés y el archivo LICENSE. Consulta [Licencia]({{ '/license' | relative_url }}).

## Requisitos
{: id="requirements" }

| Requisito | Mínimo |
|-------------|---------|
| iOS | 18.0+ |
| macOS | 15.0+ |
| visionOS | 2.0+ |
| Xcode | 16.3+ (Swift 6.1); Xcode 27 para `TonamoxAppleIntelligence` y `TonamoxAgents`; Xcode 26.4 para `TonamoxImageGen` y la CLI `tonamox` |
| Swift | Toolchain 6.1 (tu manifiesto puede quedarse en tools-version 6.0) |
| Chip, para modelos GGUF en iPhone y iPad | A13 o posterior; en el iPad, también M1 o posterior |

{: .important }
> Tonamox requiere un toolchain de **Swift 6.1**, porque LocalLLMClient 0.5.0 y mlx-swift-lm declaran tools-version 6.1, y el **modo de interoperabilidad con C++**, porque el backend llama.cpp (`LocalLLMClient`) contiene cabeceras de C++. Todo target que importe `TonamoxCore`, o un módulo basado en él, debe activar la interoperabilidad con C++. `TonamoxAppleIntelligence` y `TonamoxAgents` importan FoundationModels, así que solo compilan con el SDK de iOS 27 / macOS 27 (Xcode 27), y sus API requieren iOS 27, macOS 27 o visionOS 27 durante la ejecución. `TonamoxImageGen`, y la CLI `tonamox` basada en él, usan `ImagePlaygroundOptions`, que aparece por primera vez en los SDK 26.4 (Xcode 26.4).

**GGUF y chips más antiguos.** En esta rama, la compilación de llama.cpp para iOS usa la instrucción de producto escalar (dot product) de ARM, que no tienen los chips anteriores al A13, como el A12 del iPhone XS, XS Max y XR y el A10, A12, A12X o A12Z de algunos iPad. En ellos, un modelo GGUF se rechaza antes de descargarlo o cargarlo, con `UnsupportedGGUFChipError`. Los modelos MLX y los modelos remotos no necesitan la instrucción. El rechazo no se ha probado en un dispositivo con uno de esos chips. No afecta a los Mac ni al simulador.

---

## Compilar esta rama
{: id="building-this-branch" }

{: .warning }
> Esta rama todavía no se puede instalar. Su `Package.swift` depende de `../LocalLLMClient-tonamox`, un fork local de LocalLLMClient que no se ha publicado.

- **Un clon nuevo no compila.** `swift build`, `swift test` y las apps de ejemplo necesitan esa carpeta junto a la copia de trabajo. Es LocalLLMClient 0.5.0 (`edc39ef`) recompilado sobre llama.cpp b13580 con un xcframework compilado localmente. Este repositorio no contiene su código fuente. Los parches de [`contrib/localllmclient`](https://github.com/iOSDevC/Tonamox/tree/development/contrib/localllmclient) son propuestas independientes para el proyecto original (upstream) y no lo sustituyen.
- **No puede ser una dependencia de paquete.** SwiftPM rechaza un paquete obtenido por URL que depende de un paquete local (`is required using a revision-based requirement and it depends on local package`), tanto con una regla de commit como con una regla de rama.
- **Lo que puedes usar hoy.** `development` en `dffb18c` todavía declara el LocalLLMClient 0.5.0 original (llama.cpp b8851). Los pasos de [Swift Package Manager](#swift-package-manager) son para ese commit, o para uno posterior cuando se publique el fork. Su catálogo de modelos y sus API son más antiguos que los que describe esta guía.
- **Apps de ejemplo.** `TonamoxExample.xcodeproj` hace referencia a este paquete como `../../../AuraLocal`, así que la carpeta de la copia de trabajo debe llamarse `AuraLocal`.
- **Sin el fork**, lo único que compila desde esta rama es el puente de terminal, porque ese paquete no tiene dependencias: `swift build --package-path Sources/TonamoxExample/TerminalBridge`.

---

## Swift Package Manager
{: id="swift-package-manager" }

{: .important }
> Estos pasos no funcionan con los commits de esta misma rama. Consulta [Compilar esta rama](#building-this-branch).

### Xcode (recomendado)
{: id="xcode-recommended" }

1. Abre tu proyecto en Xcode
2. **File → Add Package Dependencies…**
3. Escribe la URL del repositorio:
   ```
   https://github.com/iOSDevC/Tonamox
   ```
4. En **Dependency Rule**, elige **Commit** y pega el SHA de un commit de `development`. Las reglas de versión no se resuelven; consulta [Fijar un commit](#pin-a-commit).
5. Añade a tu target los módulos que necesites
6. En **Build Settings** del target de tu app, establece **C++ and Objective-C Interoperability** en **C++ / Objective-C++** (`SWIFT_OBJC_INTEROP_MODE = objcxx`). Lo necesita todo target que importe `TonamoxCore` o un módulo basado en él.

### Package.swift
{: id="packageswift" }

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MyApp",
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
    ],
    dependencies: [
        .package(url: "https://github.com/iOSDevC/Tonamox", revision: "<commit SHA from development>"),
    ],
    targets: [
        .target(
            name: "MyApp",
            dependencies: [
                .product(name: "TonamoxCore", package: "Tonamox"),
                .product(name: "TonamoxUI",   package: "Tonamox"),   // optional
                .product(name: "TonamoxVoice", package: "Tonamox"),  // optional
                .product(name: "TonamoxDocs", package: "Tonamox"),   // optional
            ],
            swiftSettings: [
                // Required — LocalLLMClient (llama.cpp) contains C++ headers
                .interoperabilityMode(.Cxx),
            ]
        ),
    ]
)
```

{: .warning }
> El ajuste `.interoperabilityMode(.Cxx)` es **obligatorio**. Sin él, la compilación falla con `module 'TonamoxCore' was built with C++ interoperability enabled, but current compilation does not enable C++ interoperability` (el mensaje nombra el módulo de Tonamox que importas).

### Fijar un commit
{: id="pin-a-commit" }

`development` en `dffb18c` depende de LocalLLMClient por revisión, así que SwiftPM rechaza un requisito de versión (`from:` o `exact:`) para Tonamox. Pon el SHA de un commit de `development` en `revision:`. `branch: "development"` cambia con cada push, y deja de resolverse si el manifiesto de esta rama llega allí antes de que se publique el fork.

---

## Dependencias
{: id="dependencies" }

Tonamox tiene seis dependencias directas. No tienes que añadirlas a tu propio manifiesto, pero en esta rama hay que proporcionar la primera a mano (consulta [Compilar esta rama](#building-this-branch)):

| Paquete | Función |
|---------|---------|
| [LocalLLMClient](https://github.com/tattn/LocalLLMClient) 0.5.0 | Wrapper de Swift para llama.cpp: inferencia GGUF. La versión 0.5.0 original incluye la compilación b8851; esta rama compila con un fork local y no publicado sobre b13580 (`../LocalLLMClient-tonamox`) |
| [mlx-swift-lm](https://github.com/ml-explore/mlx-swift-lm) 3.31.3 o posterior | Inferencia en GPU con MLX para modelos `.mlx` |
| [mlx-swift](https://github.com/ml-explore/mlx-swift) desde 0.31.3 hasta 0.31.5, sin incluir esta última | Los arrays de MLX y los kernels de Metal en los que se apoya mlx-swift-lm. 0.31.5 no compila para iOS (mlx-swift #436) y 0.31.6 es la versión de un informe abierto sobre una app que se queda colgada antes de `main()` en iOS 27 (#485); una resolución sin el lockfile de Tonamox obtiene 0.31.4 |
| [swift-transformers](https://github.com/huggingface/swift-transformers) 1.3.0 o posterior | Tokenizadores para los modelos MLX y para la herramienta de embeddings de texto con Core ML (multilingual-e5) |
| [swift-jinja](https://github.com/huggingface/swift-jinja) 2.3.5 o posterior | Aplica la plantilla de chat de cada modelo GGUF, para que los turnos de llama.cpp tengan roles reales y Tonamox decida por sí mismo cuándo se puede conservar la caché KV |
| [ml-stable-diffusion](https://github.com/apple/ml-stable-diffusion) 1.1.1 (exacta) | Stable Diffusion con Core ML para `TonamoxImageGen` en iOS y macOS (no se enlaza en visionOS) |

---

## Entitlements
{: id="entitlements" }

Añade lo siguiente a tu archivo `.entitlements`. Sin ello, el sistema operativo terminará tu app al cargar modelos de más de ~500 MB.

```xml
<key>com.apple.developer.kernel.increased-memory-limit</key>
<true/>
<key>com.apple.developer.kernel.extended-virtual-addressing</key>
<true/>
```

Para apps de macOS que usan modelos GGUF guardados fuera del sandbox:

```xml
<key>com.apple.security.files.user-selected.read-write</key>
<true/>
```

---

## App Groups (compartir almacenamiento entre apps)
{: id="app-groups-sharing-storage-between-apps" }

Opcional. Varias apps tuyas pueden compartir los modelos, los registros, las conversaciones, el índice de documentos y (en iOS) las claves de Tonamox mediante un solo App Group. Lo que se comparte, lo que se mueve y lo que se copia se describe en [Compartir almacenamiento entre apps]({{ '/guide/models' | relative_url }}#sharing-storage-between-apps-app-group).

1. **Entitlement.** Añade el grupo a los entitlements de iOS de cada app:

   ```xml
   <key>com.apple.security.application-groups</key>
   <array>
       <string>group.com.example.apps</string>
   </array>
   ```

   En un dispositivo, el grupo debe estar registrado para tu equipo de desarrollo e incluido en el perfil de aprovisionamiento de cada app. La firma automática lo hace cuando la capacidad está activada. Las compilaciones para el simulador no necesitan perfil, porque el simulador lee los entitlements incrustados en el binario. Los elementos del llavero no necesitan una entrada `keychain-access-groups`: en iOS, el identificador de un App Group también es un grupo de acceso al llavero.
2. **Configura primero.** En cada app, llama a `TonamoxSharedStorage.configure(appGroup:)` en `App.init`, antes de cualquier otra llamada a Tonamox. El primer acceso al almacenamiento fija la configuración, y un `configure` posterior se ignora:

   ```swift
   init() {
       let result = TonamoxSharedStorage.configure(appGroup: "group.com.example.apps")
       // .applied(.appGroup(identifier:container:)) on iOS with the entitlement
       // .unavailable(appGroup:) without it: storage stays private, nothing moves
       // .ignored(current:firstUse:) if storage was already used
       DownloadRecords.standard.registerDownloaded()
   }
   ```

3. **Actualiza.** Observa `TonamoxSharedStorage.didChangeNotification` para volver a cargar lo que cambió otra app, y vuelve a cargar también cuando la escena pase a estar activa, porque una app suspendida no recibe estos avisos. `ModelDownloadCenter` de TonamoxUI y `DocsTab` de TonamoxDocs ya lo observan.

En macOS:

- **App sin App Sandbox**: no hace falta ningún entitlement. `configure` devuelve `.applied(.userWide(identifier:))`. Los archivos se quedan en `~/Library/Application Support`, que ya comparten todos los procesos del usuario. Solo cambian de lugar los registros de descargas y de modelos de imagen: cada app copia los suyos a un archivo compartido en esa ubicación. Las compilaciones de TonamoxExample para Mac funcionan así y no llevan ningún App Group.
- **App con sandbox**: el grupo debe estar en `com.apple.security.application-groups`. Tonamox lo lee de la firma de código y, si no está, `configure` devuelve `.unavailable`. En macOS, un identificador con el prefijo `group.` necesita un perfil de aprovisionamiento que lo incluya. Los elementos del llavero no se comparten: el llavero de inicio de sesión no tiene grupos de acceso.

La CLI `tonamox` y `swift test` nunca llaman a `configure`, así que conservan las rutas que siempre han usado.

---

## Permisos (voz)
{: id="permissions-voice" }

Si usas `TonamoxVoice`, añade estas claves a `Info.plist`:

```xml
<key>NSSpeechRecognitionUsageDescription</key>
<string>Used for voice input to the local AI assistant.</string>
<key>NSMicrophoneUsageDescription</key>
<string>Used to capture your voice for the AI assistant.</string>
```

---

## Permisos (red local)
{: id="permissions-local-network" }

En iOS, al conectar con un servidor de modelos en otro equipo (un `LocalProviderEndpoint` cuyo `baseURL` apunta, por ejemplo, a Ollama o a `llama-server` en tu Mac), aparece la solicitud de permiso de red local (Local Network) con este texto. TonamoxExample lo declara:

```xml
<key>NSLocalNetworkUsageDescription</key>
<string>Connects to a model server on your local network, such as Ollama or llama-server on your Mac.</string>
```

Los endpoints por defecto (`localhost:11434`, `127.0.0.1:8080`, `127.0.0.1:10100`) son de loopback y no lo necesitan.

---

## Manifiestos de privacidad
{: id="privacy-manifests" }

`TonamoxCore` y `TonamoxImageGen` incluyen cada uno un `PrivacyInfo.xcprivacy` en su bundle de recursos (`Tonamox_TonamoxCore.bundle`, `Tonamox_TonamoxImageGen.bundle`), que Xcode incorpora al informe de privacidad de tu app. Ambos declaran que no hay seguimiento, ni dominios de seguimiento, ni datos recopilados. Las API de motivo obligatorio (required-reason) que declaran son:

| Módulo | Categoría | Motivos | Dónde se usa |
|--------|----------|---------|---------|
| `TonamoxCore` | Marca de tiempo de archivos (file timestamp) | `C617.1`, `3B52.1` | la antigüedad del catálogo remoto guardado en Caches; la huella del modelo que compila `CoreMLModelTool`, que puede ser un archivo elegido por el usuario |
| `TonamoxCore` | Espacio en disco (disk space) | `E174.1`, `85F4.1` | la comprobación de espacio libre antes de descargar un modelo; el espacio libre que devuelve `ModelDownloads.availableDiskBytes()` para mostrarlo (las vistas de descarga de TonamoxUI) |
| `TonamoxCore` | Valores por defecto del usuario (user defaults) | `CA92.1` | `DownloadRecords` |
| `TonamoxImageGen` | Valores por defecto del usuario (user defaults) | `CA92.1` | `CoreMLDiffusionModelStore` |

Los demás módulos no usan ninguna de estas API y no incluyen manifiesto. Con un App Group configurado, `DownloadRecords` y `CoreMLDiffusionModelStore` siguen leyendo `UserDefaults.standard`, solo para copiar una vez los registros de la propia app al archivo compartido. Ese archivo es JSON simple, no una suite de `UserDefaults` de un App Group, así que no se aplica ningún motivo `1C8F.1`.

**Lo que declara tu app.** Tonamox no envía nada a su desarrollador. La escalada híbrida (envío a un modelo mayor) transmite texto (instrucciones del sistema, pregunta y contexto comprimido) al endpoint que configura tu app, después de que tu `ConsentGate` lo apruebe; las descargas de modelos piden archivos a Hugging Face, con tu token en el caso de los repositorios de acceso restringido; la búsqueda web, si tu app la incorpora, envía la consulta al servicio de búsqueda cuando quien debe aprobarla dice que sí. Que esos sean datos que tu app recopila depende de quién opera el endpoint y de cuánto tiempo conserva las peticiones, así que decláralo en el manifiesto de tu propia app y en los detalles de privacidad de la App Store cuando corresponda, por ejemplo `NSPrivacyCollectedDataTypeOtherUserContent` para App Functionality.

Los manifiestos de Tonamox cubren solo su propio código. De los paquetes de su `Package.resolved`, solo swift-nio y swift-crypto incluyen manifiestos; los demás, incluidos LocalLLMClient con su `llama.framework`, mlx-swift y mlx-swift-lm, no incluyen ninguno en las versiones fijadas, así que revisa qué API usan para el manifiesto de tu app.

---

## Verificar la instalación
{: id="verify-the-install" }

```swift
import TonamoxCore

// Should print the display name and size of a model
print(Model.qwen35_2b_slim_text.displayName)       // "Qwen3.5 2B Slim (Text)"
print(Model.qwen35_2b_slim_text.approximateSizeMB) // 1010

// Check hardware compatibility
let fit = HardwareAnalyzer.assess(.qwen35_4b_gguf)
print(fit.fitLevel.label) // "Excellent", "Good", "Marginal", "Streaming" or "Too Large",
                          // from the device and the memory free now
```

---

## Referencia de módulos
{: id="modules-reference" }

Importa solo lo que necesitas:

```swift
import TonamoxCore   // needed by every module except TonamoxAppleIntelligence

import TonamoxUI     // prebuilt SwiftUI tabs
import TonamoxVoice  // voice pipeline
import TonamoxDocs   // RAG document library

import TonamoxAgents             // AgentCrew multi-agent pipeline (iOS 27 / macOS 27 / visionOS 27)
import TonamoxAppleIntelligence  // FoundationModels agents; no TonamoxCore dependency (iOS 27 / macOS 27 / visionOS 27)
import TonamoxImageGen           // text-to-image: Core ML Stable Diffusion on device; FLUX via mflux on macOS
import TonamoxServer             // OpenAI-compatible local server for an on-device model
```

La herramienta de línea de comandos `tonamox` y el servidor `tonamox-mcp` son productos ejecutables independientes (macOS). Consulta [CLI]({{ '/guide/cli' | relative_url }}) y [Servidor MCP]({{ '/guide/mcp' | relative_url }}).
