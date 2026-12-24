---
layout: docs
title: Inicio rápido
description: "Pon en marcha Tonamox en tu app de iOS o macOS en menos de 5 minutos."
lang: es
source_rev: 93921333999ab194051b59285c8a2858dc861fb1
source_hash: 5336a388451b1594
source_date: "2026-12-23"
search_exclude: true
---

# Inicio rápido
{: .no_toc id="quick-start" }

Pon en marcha la inferencia de un LLM en el dispositivo, dentro de tu app, en menos de 5 minutos.

## Contenido
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## 1. Añade el paquete
{: id="1-add-the-package" }

{: .warning }
> Esta rama todavía no se puede añadir como paquete: depende de un fork de LocalLLMClient que no está publicado. El paso siguiente funciona con commits que usan el paquete original (upstream), como `dffb18c` en `development`, cuyos modelos y API son más antiguos que los que se muestran aquí. Consulta [Compilar esta rama]({{ '/guide/installation' | relative_url }}#building-this-branch).

Necesitas Xcode 16.3 o posterior (Swift 6.1).

En Xcode: **File → Add Package Dependencies…** → escribe `https://github.com/iOSDevC/Tonamox`, en **Dependency Rule** elige **Commit** y pega el SHA de un commit de `development`. Después, en **Build Settings** del target de tu app, establece **C++ and Objective-C Interoperability** en **C++ / Objective-C++** (`SWIFT_OBJC_INTEROP_MODE = objcxx`). Lo necesita todo target que importe `TonamoxCore` o un módulo basado en él.

En `Package.swift`:
```swift
// swift-tools-version: 6.0
platforms: [.iOS(.v18), .macOS(.v15)],   // Tonamox's minimums (visionOS: .v2)
dependencies: [
    .package(url: "https://github.com/iOSDevC/Tonamox", revision: "<commit SHA from development>"),
],
targets: [
    .target(
        name: "MyTarget",
        dependencies: [.product(name: "TonamoxCore", package: "Tonamox")],
        swiftSettings: [.interoperabilityMode(.Cxx)]  // required
    )
]
```

SwiftPM rechaza un requisito de versión (`from:` o `exact:`) para Tonamox. En su lugar, fija el SHA de un commit de `development`; consulta [Fijar un commit]({{ '/guide/installation' | relative_url }}#pin-a-commit).

---

## 2. Añade los entitlements
{: id="2-add-the-entitlements" }

En Xcode, abre la pestaña **Signing & Capabilities** de tu target y añade **Increased Memory Limit** y **Extended Virtual Addressing**. O añade esto a tu archivo `.entitlements`:

```xml
<key>com.apple.developer.kernel.increased-memory-limit</key>
<true/>
<key>com.apple.developer.kernel.extended-virtual-addressing</key>
<true/>
```

---

## 3. Tu primer chat
{: id="3-your-first-chat" }

```swift
import TonamoxCore

// Simplest possible usage — one line
let reply = try await Tonamox.chat("Hello, what can you do?")
print(reply)
```

La primera llamada descarga `Qwen3.5 2B Slim (Text)` (~1 GB) automáticamente y lo guarda en caché para los inicios siguientes.

{: .note }
> El modelo por defecto es MLX, y MLX necesita una GPU con Metal. En el simulador de iOS, la carga falla con el mensaje *MLX models can't run on the iOS Simulator*. Ejecútalo en un dispositivo o en un Mac; o bien, en el simulador, carga un modelo GGUF con `ModelManager.shared.load(_:)`, que primero lo descarga y ahí lo ejecuta en la CPU.

---

## 4. Instancia reutilizable (recomendada)
{: id="4-reusable-instance-recommended" }

Carga el modelo una vez y reutilízalo en varias llamadas:

```swift
import Combine
import TonamoxCore

@MainActor
class MyViewModel: ObservableObject {
    @Published var response = ""
    private var llm: Tonamox?

    func setup() async throws {
        llm = try await Tonamox.text(.qwen35_2b_slim_text) { progress in
            print(progress)  // "Downloading Qwen3.5 2B Slim (Text): 42%"
        }
    }

    func ask(_ question: String) async throws {
        guard let llm else { return }
        for try await token in llm.stream(question) {
            response += token
        }
    }
}
```

---

## 5. Interfaz de SwiftUI lista para usar
{: id="5-drop-in-swiftui-interface" }

Añade `TonamoxUI` para tener vistas de chat, visión y OCR ya hechas. Combina las vistas públicas de pestaña en tu propio `TabView`:

```swift
import SwiftUI
import TonamoxUI

@main
struct MyApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                TextChatTab()
                    .tabItem { Label("Chat", systemImage: "text.bubble") }
                VisionTab()
                    .tabItem { Label("Vision", systemImage: "eye") }
                OCRTab()
                    .tabItem { Label("OCR", systemImage: "doc.text.viewfinder") }
            }
        }
    }
}
```

Las pestañas no descargan nada por su cuenta: mientras el modelo seleccionado no está en el dispositivo, muestran una vista provisional con su tamaño, el espacio libre y un botón **Descargar**, y continúan cuando termina la descarga. Pasa `autoDownload: true` para que, en cambio, la descarga empiece con el primer envío o la primera ejecución.

`TextChatTab(offersHuggingFaceSearch: true)` pone al principio del menú de modelos **Buscar en Hugging Face…**, que busca, comprueba y descarga modelos para este dispositivo. Para que esas descargas vuelvan a aparecer en la lista después de reiniciar la app, llama a `DownloadRecords.standard.registerDownloaded()` (`import TonamoxCore`) en el `init` de tu `App`, antes de que la primera vista lea las listas de modelos. Consulta [Las apps de ejemplo]({{ '/guide/models' | relative_url }}#the-example-apps).

---

## Próximos pasos
{: id="next-steps" }

- [Detalles de la instalación →]({{ '/guide/installation' | relative_url }})
- [Elegir el modelo adecuado →]({{ '/guide/models' | relative_url }})
- [Entender los backends →]({{ '/guide/backends' | relative_url }})
- [Referencia de la API →]({{ '/api/core' | relative_url }})
