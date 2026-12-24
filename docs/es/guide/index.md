---
layout: docs
title: Guía
permalink: /es/guide/
lang: es
source_rev: 51df6e1e9275efff4361f9ce1fb4ee1d73be5c62
source_hash: 6331651ea05f22f3
source_date: "2026-12-23"
search_exclude: true
---

# Guía
{: id="guide" }

Documentación paso a paso para integrar Tonamox en tu app.

{: .warning }
> Esta rama depende de un fork de LocalLLMClient que no está publicado, así que un clon nuevo todavía no compila. Consulta [Instalación]({{ '/guide/installation' | relative_url }}#building-this-branch).

## ML en el dispositivo, no solo LLM
{: id="on-device-ml-not-just-llms" }

[Herramientas de ML en el dispositivo]({{ '/guide/ml-tools' | relative_url }}) describe las herramientas de Vision, NaturalLanguage, SoundAnalysis, Core ML y Create ML de `TonamoxCore`: qué hace cada una, dónde se ejecuta, ejemplos en Swift y con `tonamox ml`, un recorrido completo (entrenar → distribuir → clasificar) y cómo ejecutar tu propio modelo Core ML.

## ¿Funcionará este modelo de Hugging Face?
{: id="will-this-hugging-face-model-run" }

[Buscar modelos compatibles]({{ '/guide/models' | relative_url }}#finding-compatible-models) comprueba cualquier repositorio de Hugging Face con los runtimes que Tonamox fija (mlx-swift-lm 3.31.3, llama.cpp b13580) y con el presupuesto de memoria de un dispositivo, sin descargar los pesos: desde Swift (`ModelCompatibilityChecker`), la CLI (`tonamox models`) o la app de ejemplo Model Finder.

## Imágenes en el dispositivo
{: id="images-on-device" }

[Generación de imágenes]({{ '/guide/imagegen' | relative_url }}#on-device-iphone-and-mac-core-ml-stable-diffusion) ejecuta Stable Diffusion 2.1 base con Core ML en iPhone y Mac tras una descarga única de ~1.07 GB, u otro modelo SD 1.x/2.x de Core ML de Hugging Face que `CoreMLDiffusionInspector` acepte. También describe la hoja de Image Playground de Apple (Private Cloud Compute a partir de iOS 27) y FLUX + LoRA en macOS.

## Conversaciones
{: id="conversations" }

[Conversaciones e historial]({{ '/guide/conversations' | relative_url }}) guarda chats de varios turnos en SQLite, con búsqueda de texto completo. Al cancelar la tarea que ejecuta un bucle `stream(_:in:)`, se cancela la generación y se guarda como respuesta el texto generado hasta ese momento, o se elimina el turno del usuario si no se había generado nada. En un modelo GGUF cargado con herramientas cuyo formato de llamada se ejecuta en `LlamaClient` de LocalLLMClient (por ejemplo, el de Llama 3.1 o el de Mistral), llama.cpp sigue decodificando hasta que termina la generación, y el turno siguiente espera a que acabe; con plantillas `<tool_call>` (la de Qwen2.5, la de Qwen4 y las plantillas sin compatibilidad con herramientas), la decodificación se detiene igual que sin herramientas ([Chat de varios turnos]({{ '/guide/conversations' | relative_url }}#multi-turn-chat)).

## Descargar modelos y conservarlos
{: id="download-models-and-keep-them" }

[Descargar sin cargar]({{ '/guide/models' | relative_url }}#downloading-without-loading) describe `ModelDownloads`: descargas reanudables de GGUF (archivos únicos y conjuntos completos de partes) y de MLX, el token de Hugging Face, la comprobación de espacio libre y `DownloadRecords`, que conserva las descargas entre un inicio de la app y el siguiente. El [explorador de Hugging Face]({{ '/api/ui' | relative_url }}#hugging-face-browser) de TonamoxUI incorpora a tu app la búsqueda, los veredictos por dispositivo y las descargas.

## Ciclo de vida y memoria en iOS
{: id="ios-lifecycle-and-memory" }

Cuando una app de iOS pasa a segundo plano, sus generaciones en curso se detienen y lanzan `GenerationInterrupted` con el texto generado hasta ese momento ([Ciclo de vida en segundo plano]({{ '/guide/memory' | relative_url }}#background-lifecycle-ios)). [Condiciones del dispositivo]({{ '/guide/memory' | relative_url }}#device-conditions) es la protección térmica opcional, que hay que activar, y [iOS]({{ '/guide/memory' | relative_url }}#ios) explica el presupuesto según el límite de memoria de la app.

## Muestreo y herramientas
{: id="sampling-and-tools" }

`ModelManager.shared.load` y los métodos de fábrica `Tonamox.text` / `.vision` / `.specialized` aceptan `temperature:` y `topP:`, que quedan fijos durante toda la vida de la instancia; la temperatura 0 equivale a un muestreo greedy en ambos backends ([Muestreo]({{ '/guide/backends' | relative_url }}#sampling-temperature-and-top-p)). La llamada a herramientas necesita un modelo GGUF o un modelo de texto MLX: con un modelo MLX de visión o de documentos, `load` y `TonamoxSession` lanzan `ModelConfigurationError.toolsUnsupported(.mlx)` antes de cargar nada.

## Salida restringida y estructurada
{: id="constrained-and-structured-output" }

[Generación restringida]({{ '/guide/backends' | relative_url }}#constrained-generation-gguf-only) limita una respuesta GGUF a JSON o a una gramática GBNF. `TonamoxSession` hace cumplir el `OutputSchema` de un perfil mediante validación y reparación y, en un modelo GGUF cargado por completo (`LlamaCppBackend`) y sin herramientas, también decodifica con una gramática creada a partir del esquema ([Salida estructurada]({{ '/api/core' | relative_url }}#structured-output)).

## Preguntar a un modelo mayor
{: id="ask-a-bigger-model" }

La [inferencia híbrida]({{ '/guide/hybrid' | relative_url }}) escala la petición, es decir, la envía a un modelo mayor: el de tu propio equipo con llama-server/Ollama, o uno de Anthropic, OpenAI o Gemini con tu propia clave; GitHub Models se retiró. `routeAndEscalate` crea la petición una sola vez, con redacción de datos sensibles según `EscalationPolicy.piiRedaction` (por defecto, para los destinos en la nube) y con compresión; cuando consulta a tu `ConsentGate`, este ve exactamente ese contenido, y al aprobarlo se envía sin cambios ([El consentimiento ve el contenido exacto]({{ '/guide/hybrid' | relative_url }}#consent-sees-the-exact-payload)). [`tonamox ask`]({{ '/guide/cli' | relative_url }}#ask-a-bigger-model-tonamox-ask) usa un servidor local, salvo que indiques un proveedor en la nube o pases un `--base-url` (ahí, un host público cuenta como nube).

## Buscar en la web
{: id="search-the-web" }

[Búsqueda web (Brave)]({{ '/guide/web-search' | relative_url }}) describe `BraveWebSearchSource`, un `WebSearchSource` sobre la API de Brave Search con tu propia clave: qué envía cada petición, al menos dos páginas por búsqueda, la correspondencia de errores, los términos de Brave sobre el almacenamiento de resultados y lo que no se ha verificado.

## Servir un modelo a otras herramientas
{: id="serve-a-model-to-other-tools" }

[Servidor local]({{ '/guide/server' | relative_url }}) describe `TonamoxServer` y `tonamox serve`: una API compatible con OpenAI para un modelo en el dispositivo, en 127.0.0.1 o, desde una app, en una red que tú eliges (sin cifrar), con claves API y una página de chat opcional para el navegador.

## Herramientas para agentes de programación (MCP)
{: id="tools-for-coding-agents-mcp" }

[Servidor MCP]({{ '/guide/mcp' | relative_url }}) describe `tonamox-mcp`, un servidor stdio que da a Claude Code, Codex y OpenCode OCR en el dispositivo, lectura de documentos, similitud de textos y una comprobación de GGUF sin conexión, sobre una sola carpeta `--root` en un Mac. El procesamiento ocurre en el Mac; el texto que devuelven las herramientas va al modelo del agente, que suele ser un servicio en la nube.

## Convertir y ajustar modelos pequeños
{: id="convert-and-fine-tune-small-models" }

[Ajuste fino]({{ '/guide/finetuning' | relative_url }}) describe los scripts que convierten modelos de Hugging Face y adaptadores LoRA a GGUF y MLX, preparan un conjunto de datos y entrenan un LoRA en un Mac. Son una primera versión: todavía no se ha ejecutado ningún paso de principio a fin con un modelo real.

## Investigación: inferencia distribuida por USB
{: id="research-distributed-inference-over-usb" }

[Inferencia distribuida por USB (investigación)]({{ '/guide/distributed' | relative_url }}) documenta la evaluación de un Mac que coordina iPhone conectados por USB para decodificación especulativa y embeddings: resultados medidos, hallazgos sobre el transporte y sobre iOS, y lo que Tonamox necesitaría. No se distribuye ninguna API de malla; la única pieza que sí se incluyó es el proveedor de embeddings multilingual-e5-small.
