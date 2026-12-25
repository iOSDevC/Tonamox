<!-- source_rev: f77285e970f1cf77078ad85d3b4ea6ef338bcf47 source_hash: d2e7a7c73b96fe45 source_date: 2026-12-25 -->

[English](README.md) · [Español](README.es.md) · [한국어](README.ko.md) · [简体中文](README.zh-Hans.md)

<p align="center">
  <img src="docs/media/logo.png" alt="TONAMOX" width="260">
</p>

<a id="tonamox"></a>
# TONAMOX

> TONAMOX se publicó con el nombre AuraLocal hasta octubre de 2026. Las carpetas en disco conservan el nombre `AuraLocal` (`<Application Support>/AuraLocal/…`, `Caches/AuraLocal/…`) para que los modelos, las conversaciones y las cachés que descargaron las compilaciones anteriores se puedan seguir leyendo.

Paquete de Swift ligero para LLM y VLM en el dispositivo, para iOS/macOS/visionOS. Ejecuta Qwen3.5, Gemma 4, LFM3, Granite 4.2, MiniCPM5 y más, de forma local y privada por defecto (sin claves API, salvo que actives la escalada a la nube, es decir, el envío a un modelo mayor). Admite MLX (GPU de Apple Silicon) y llama.cpp/GGUF (hasta 70B, incluida la carga por capas (layer streaming) en un Mac para los modelos que no caben en la memoria).

> **Esta rama todavía no compila desde un clon nuevo**: necesita un fork de LocalLLMClient que no está publicado. Consulta [Instalación](#installation).

**Documentación**: [documentación de TONAMOX](https://iosdevc.github.io/Tonamox/es/): instalación, inferencia híbrida, RAG, la CLI y las demás guías. Notas de investigación, no una función publicada: [Inferencia distribuida](https://iosdevc.github.io/Tonamox/guide/distributed).

---

<a id="requirements"></a>
## Requisitos

- **iOS 18+** / **macOS 15+** / **visionOS 2+**
- **Xcode 16.3+** (Swift 6.1: LocalLLMClient 0.5.0 y mlx-swift-lm 3.31.3 declaran tools-version 6.1); **Xcode 27** (SDK de iOS 27 / macOS 27) para compilar `TonamoxAppleIntelligence` y `TonamoxAgents`, que importan FoundationModels y requieren iOS 27 / macOS 27 / visionOS 27 durante la ejecución; **Xcode 26.4+** (SDK 26.4) para compilar `TonamoxImageGen` y la CLI `tonamox`, que usan `ImagePlaygroundOptions`
- **Swift 6.1+** (con el modo de interoperabilidad con C++ activado, que llama.cpp requiere)
- **Modelos GGUF en iPhone y iPad: chip A13 o posterior, o M1 o posterior en el iPad.** El iPhone XS, el XS Max y el XR (A12) y los iPad con un A10, A12, A12X o A12Z no tienen la instrucción de producto escalar (dot product) de ARM que usa la compilación de llama.cpp para iOS de esta rama, así que ahí un GGUF se rechaza antes de descargarlo (no se ha probado en un dispositivo así). Los modelos MLX, los modelos remotos y, donde el sistema la ofrezca, Apple Intelligence no necesitan la instrucción
- Los entitlements `Increased Memory Limit` **y** `Extended Virtual Addressing` (ambos son obligatorios para modelos > 500 MB; el segundo es el que permite a iOS mapear en memoria un archivo de modelo grande)

> **Nota**: el requisito de interoperabilidad con C++ significa que todos los targets que importan `TonamoxCore`, o un módulo basado en él, deben activar `.interoperabilityMode(.Cxx)` en los `swiftSettings` de su `Package.swift`. En el target de una app de Xcode, establece el ajuste de compilación `SWIFT_OBJC_INTEROP_MODE = objcxx` (como hace `Examples/ModelFinder/project.yml`).

---

<a id="installation"></a>
## Instalación

> **Esta rama todavía no se puede instalar.** Su `Package.swift` depende de `../LocalLLMClient-tonamox`, un fork local de LocalLLMClient que no se ha publicado. Esto tiene dos consecuencias:
>
> - **Un clon nuevo no compila.** `swift build`, `swift test` y las apps de ejemplo necesitan esa carpeta junto a la copia de trabajo. Es LocalLLMClient 0.5.0 (`edc39ef`) recompilado sobre llama.cpp b13580 con un xcframework compilado localmente. Este repositorio no contiene su código fuente; los parches de [contrib/localllmclient](contrib/localllmclient/README.md) son propuestas independientes para el proyecto original (upstream) y no lo sustituyen.
> - **No puede ser una dependencia de paquete.** SwiftPM rechaza un paquete obtenido por URL que depende de un paquete local, tanto con una regla de commit como con una regla de rama.
>
> `development` en `dffb18c` todavía declara el LocalLLMClient 0.5.0 original (llama.cpp b8851), así que los pasos siguientes son para ese commit, o para uno posterior cuando se publique el fork. Su catálogo de modelos y sus API son más antiguos que los que se describen aquí. El puente de terminal (`Sources/TonamoxExample/TerminalBridge`) es un paquete aparte sin dependencias, y compila sin el fork.

Añádelo con Swift Package Manager (en el diálogo **Add Package** de Xcode, elige una regla de commit, no una regla de versión):

```
https://github.com/iOSDevC/Tonamox
```

O en `Package.swift`, fijado a un commit de `development`:

```swift
// swift-tools-version: 6.0
.package(url: "https://github.com/iOSDevC/Tonamox", revision: "<commit SHA from development>")
```

> Un requisito de versión (`from:` / `exact:`) no se puede resolver. Ese commit depende de LocalLLMClient mediante `revision:` (sus `unsafeFlags` impiden fijar una versión), y SwiftPM rechaza un paquete fijado por versión cuyas dependencias están fijadas por revisión o por rama. `branch: "development"` cambia sin que hagas nada, y deja de resolverse si el manifiesto de esta rama llega allí antes de que se publique el fork.

Si tu paquete importa `TonamoxCore`, añade el ajuste de interoperabilidad con C++:

```swift
.target(
    name: "MyTarget",
    dependencies: [.product(name: "TonamoxCore", package: "Tonamox")],
    swiftSettings: [.interoperabilityMode(.Cxx)]
)
```

<a id="dependencies"></a>
### Dependencias

| Dependencia | Función |
|-----------|---------|
| [mlx-swift-lm](https://github.com/ml-explore/mlx-swift-lm) | Inferencia en GPU con MLX para modelos `.mlx` |
| [mlx-swift](https://github.com/ml-explore/mlx-swift) | Arrays de MLX y kernels de Metal en los que se apoya mlx-swift-lm (`0.31.3..<0.31.5`: 0.31.5 no compila para iOS, y 0.31.6 aparece en un informe abierto de una app que se queda colgada antes de `main()` en iOS 27) |
| [LocalLLMClient](https://github.com/tattn/LocalLLMClient) | Wrapper de Swift para llama.cpp: inferencia GGUF + kernels de Metal. Esta rama usa un fork no publicado de 0.5.0 sobre llama.cpp b13580 ([Instalación](#installation)) |
| [swift-transformers](https://github.com/huggingface/swift-transformers) | `Tokenizers`: tokenización para modelos MLX |
| [swift-jinja](https://github.com/huggingface/swift-jinja) | `Jinja`: aplica la plantilla de chat de cada GGUF para que los turnos lleven roles reales (desde 2.3.5; LocalLLMClient ya resuelve este paquete) |
| [ml-stable-diffusion](https://github.com/apple/ml-stable-diffusion) | `StableDiffusion`: de texto a imagen con Core ML para `TonamoxImageGen` (fijado con `exact: "1.1.1"`: `main` del proyecto original requiere swift-transformers 0.1.8; no se enlaza en visionOS) |

`TonamoxCore` y `TonamoxImageGen` incluyen manifiestos `PrivacyInfo.xcprivacy` (sin seguimiento, sin datos recopilados y con las API de motivo obligatorio (required-reason) que usan); consulta en [Manifiestos de privacidad](https://iosdevc.github.io/Tonamox/es/guide/installation#privacy-manifests) lo que tu app todavía debe declarar.

<a id="modules"></a>
### Módulos

| Módulo | Contenido |
|--------|----------|
| `TonamoxCore` | Núcleo de inferencia, motor de dos backends, modelos, persistencia de conversaciones, escalada híbrida, herramientas de ML en el dispositivo, comprobador de compatibilidad de modelos de Hugging Face, descargas de modelos, salida estructurada (`TonamoxSession`) |
| `TonamoxUI` | Vistas de SwiftUI y ViewModels para una interfaz lista para usar |
| `TonamoxVoice` | Voz por turnos (STT + TTS en el dispositivo), 100% local |
| `TonamoxDocs` | Biblioteca de documentos RAG: PDF, DOCX, texto, imágenes · embeddings TF-IDF o multilingual-e5-small |
| `TonamoxAppleIntelligence` | Agentes, herramientas y salida estructurada con FoundationModels de Apple (iOS 27 / macOS 27 / visionOS 27) |
| `TonamoxAgents` | Orquestación multiagente reutilizable (`AgentCrew`) con escalada híbrida de su paso Architect |
| `TonamoxImageGen` | De texto a imagen: Stable Diffusion con Core ML en el dispositivo (iOS + macOS), integrado, o inspeccionado y adoptado de Hugging Face; FLUX + LoRA con mflux (macOS) |
| `TonamoxServer` | Servidor HTTP local compatible con OpenAI para un modelo en el dispositivo, con una página de chat opcional para el navegador |

---

<a id="license"></a>
## Licencia

Tonamox tiene doble licencia: bajo la GNU Affero General Public License o bajo una licencia comercial del titular de los derechos de autor. Esta sección es una traducción: prevalecen el texto en inglés y el archivo LICENSE.

**AGPL-3.0-or-later.** Tonamox es software libre: puedes redistribuirlo y/o modificarlo bajo los términos de la [GNU Affero General Public License](LICENSE) publicada por la Free Software Foundation, ya sea la versión 3 de la licencia o (a tu elección) cualquier versión posterior.

Copyright (C) 2026 iOSDevC

Tonamox se distribuye con la esperanza de que sea útil, pero SIN NINGUNA GARANTÍA; ni siquiera la garantía implícita de COMERCIABILIDAD o de IDONEIDAD PARA UN PROPÓSITO PARTICULAR. Consulta la GNU Affero General Public License para más detalles.

**Licencia comercial.** Para usar Tonamox donde los términos de la AGPL no encajan, como en una app de código cerrado, una publicación en la App Store o un servicio de red cuyo código fuente no publicas, obtén una licencia comercial del titular de los derechos de autor: contacta a [iOSDevC](https://github.com/iOSDevC).

- **Qué implica la AGPL para tu app**: una app o un paquete que enlace Tonamox y se distribuya debe publicarse bajo términos compatibles con la AGPL-3.0, con su código fuente disponible. Si modificas Tonamox y permites que otras personas lo usen a través de una red, también debes ofrecerles el código fuente de tu versión. Las condiciones de la AGPL entran en conflicto con los términos de la App Store.
- **Versiones anteriores**: los commits publicados antes del cambio de licencia (hasta `1647874`, incluida la etiqueta `v0.1.0`) siguen disponibles bajo la licencia MIT con la que se publicaron.
- **Las contribuciones** se aceptan bajo los términos de [CONTRIBUTING.md](CONTRIBUTING.md), que mantienen posible la licencia comercial.
- **Las dependencias** conservan sus propias licencias (MIT, Apache-2.0, BSD); todas son compatibles con la AGPL-3.0 y con la licencia comercial. Consulta [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- **Los modelos** que se descargan durante la ejecución no forman parte de Tonamox y tienen sus propias licencias; revisa la ficha de cada modelo antes de usarlo o redistribuirlo.

---

Esta página es una traducción parcial. El README completo está en inglés: [README.md](README.md).
