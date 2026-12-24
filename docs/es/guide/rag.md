---
layout: docs
title: RAG de documentos
description: "Indexa PDF, documentos de Word e imágenes en local con TonamoxDocs y haz preguntas en lenguaje natural."
lang: es
source_rev: 30a61ba9b5a6aecdbfe5722d366e34dc0b05b5a2
source_hash: 896f3563cd6266d5
source_date: "2026-12-23"
search_exclude: true
---

# RAG de documentos
{: .no_toc id="document-rag" }

`TonamoxDocs` ofrece un pipeline de RAG (Retrieval-Augmented Generation, generación aumentada por recuperación) totalmente local. Indexa los documentos una vez (PDF, DOCX, imágenes) y haz preguntas en lenguaje natural. Sin claves API, sin servicios en la nube, sin bases de datos vectoriales externas.

## Contenido
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## Pipeline de recuperación
{: id="retrieval-pipeline" }

```
query
  → embedding: TF-IDF (default, no download) or multilingual-e5-small (opt-in, Core ML)
    → FTS5 keyword pre-filter (top 20 candidates)
      → Accelerate cosine re-rank (top 5)
        → LLM with retrieved context
```

Búsqueda híbrida en dos etapas: FTS5 para una recuperación rápida por palabras clave y similitud de coseno para la precisión semántica. Todos los vectores se almacenan como BLOB en una sola base de datos SQLite. Los vectores, TF-IDF o e5, solo reordenan los fragmentos (20 como máximo) que comparten al menos una palabra con la pregunta; solo cuando FTS5 no encuentra ninguna coincidencia de palabras clave se puntúan todos los fragmentos, únicamente por coseno. Por eso, la recuperación entre idiomas depende de que coincidan palabras clave (consulta [Límites y costes](#limits-and-costs)). Para elegir los vectores, consulta [Proveedores de embeddings](#embedding-providers).

---

## Inicio rápido
{: id="quick-start" }

```swift
import TonamoxCore
import TonamoxDocs

// 1. Setup
let llm      = try await Tonamox.text(.qwen35_2b_slim_text)
let vlm      = try await Tonamox.vision(.qwen35_2b)  // optional: pass to enable image OCR
let embedder = AutoEmbeddingProvider()
let library  = DocumentLibrary.shared

await library.configure(embeddingProvider: embedder, llm: llm, visionLLM: vlm)
try await library.open()

// 2. Index documents
try await library.add(url: pdfURL) { progress in   // @discardableResult -> IndexedDocument
    print(progress)  // "Embedding Contract: 67%"
}
try await library.add(url: imageURL)  // needs the visionLLM passed to configure(); without one it throws DocumentError.unsupportedFormat

// TF-IDF only: updates the in-memory IDF weights used for later queries and new chunks.
// Stored vectors keep theirs (reembedAll() re-applies them), and each call counts the whole
// corpus again, so repeated calls skew the weights.
await library.refreshCorpus()

// 3. Ask
let answer = try await library.ask("What is the total contract value?")
print(answer.text)
for source in answer.sources {
    print("[\(source.documentTitle) p.\(source.pageNumber)] \(source.excerpt)")
}

// Or retrieve the same passages without generating an answer (the LLM is never called or loaded)
let passages = try await library.search("total contract value", topK: 3)
```

{: .note }
> Volver a añadir un archivo devuelve su entrada existente, en este inicio de la app o en cualquiera posterior. El ID de un documento es un UUID de versión 5 de la ubicación del archivo (relativa a la carpeta de inicio cuando está dentro de ella), así que las formas de la misma ruta con `./`, `..` o enlaces simbólicos corresponden a él. Las entradas que indexaron versiones anteriores, cuyos ID cambiaban en cada inicio, se buscan en cambio por `url`, y `open()` elimina los duplicados que esas versiones dejaron de un mismo archivo y conserva el más reciente que tenga fragmentos. `open()` también reemplaza los disparadores (triggers) de texto completo que instalaron esas versiones, cuyos borrados nunca llegaban al índice FTS5 (las coincidencias de palabras clave podían apuntar a fragmentos eliminados), y reconstruye ese índice una vez a partir de los fragmentos almacenados. Una entrada a la que le faltan los fragmentos (una versión anterior se interrumpió mientras indexaba) se borra y el archivo se vuelve a indexar. Un archivo movido o renombrado cuenta como un documento nuevo.

---

## Proveedores de embeddings
{: id="embedding-providers" }

| Proveedor | Vectores | Necesita | Destaca en |
|---|---|---|---|
| `AutoEmbeddingProvider()`: **por defecto** | TF-IDF, dispersos con hashing, 4096 dimensiones | nada | palabras exactas; funciona en todas partes sin descargas |
| `AutoEmbeddingProvider(embeddingModelAt:)`: **opcional, hay que activarlo** | multilingual-e5-small, densos, 384 dimensiones | un paquete de modelo de ~225 MB | el significado entre distintas redacciones e idiomas (≈100 idiomas, incluidos el español y el inglés) |
| `CoreMLEmbeddingProvider(bundleAt:)` | el mismo modelo, sin alternativa | el paquete | cuando quieres un error en lugar de TF-IDF |
| tu propio `EmbeddingProvider` | cualquiera | — | API remotas, otros modelos |

### multilingual-e5-small (opcional)
{: id="multilingual-e5-small-opt-in" }

```swift
import Foundation
import TonamoxCore
import TonamoxDocs

let bundleURL = AutoEmbeddingProvider.defaultModelBundleURL   // or wherever you installed it
let embedder = AutoEmbeddingProvider(embeddingModelAt: bundleURL)
if let problem = embedder.denseModelProblem {
    print("Using TF-IDF: \(problem)")   // bundle missing or invalid
}
try await embedder.warmUp()            // compile + load before you report "ready"
print(await embedder.backendName())     // "multilingual-e5-small (Core ML, on-device)"

let library = DocumentLibrary.shared
await library.configure(embeddingProvider: embedder, llm: llm)
try await library.open()
```

`AutoEmbeddingProvider(embeddingModelAt:)` comprueba el paquete en el disco (manifiesto, archivo del modelo, archivos del tokenizador) sin cargar nada, y recurre a TF-IDF cuando no se puede usar; `denseModelProblem` dice por qué. `AutoEmbeddingProvider()` no cambia y nunca usa un modelo.

e5 es asimétrico: `DocumentLibrary` genera los embeddings de los fragmentos con `embedDocuments` (prefijo `passage: `) y los de las preguntas con `embedQuery` (prefijo `query: `), que es como se entrenó el modelo.

Llama a `warmUp()` antes de decirle al usuario que la biblioteca está lista. Compila el modelo, lo carga y ejecuta una vez cada longitud de secuencia. **La primera carga compila el modelo para el Neural Engine, lo que tardó ~35 s en un M1 Pro**; volver a cargarlo desde la caché compilada y ejecutar todas las longitudes tardó ~0.17 s. Un `warmUp()` que lanza un error significa que el modelo no se puede ejecutar ahí: recurre a `AutoEmbeddingProvider()`, que es lo que hace `DocsTab`.

### Límites y costes
{: id="limits-and-costs" }

- **512 tokens por fragmento**, contando `<s>` y `</s>`. Un texto más largo conserva sus primeros 510 tokens y su `</s>` de cierre; el resto no entra en el embedding. Los fragmentos por defecto de `DocumentLibrary` (~2,000 caracteres) midieron ~380 tokens en prosa en español, pero 2,000 caracteres de chino dieron 1,181 tokens; de números y fechas, 937; de código Swift, 891: esos fragmentos pierden alrededor de la mitad de su texto. `add` informa de los cortes: `"'Contract' indexed ✓ (87 chunks, 3 cut at the model's token limit)"`. Para texto denso, baja `DocumentLibrary(chunkTargetTokens:)` (por ejemplo, a 200).
- **Velocidad** (M1 Pro, Neural Engine, compilación de publicación (release), un texto por llamada, tokenización incluida): ~2.4 ms con 26 tokens, ~4 ms con 114, ~8 ms con 246, ~20 ms con 512; la tokenización es el 20–45 % de ese tiempo. Un fragmento de 380 tokens cuesta menos de 20 ms, así que 1,000 fragmentos se indexan en unos 20 s.
- **Memoria**: cargar el tokenizador (un vocabulario de 250,000 entradas, 0.6 s) aumentó la memoria del proceso (footprint) en ~95 MB; los pesos fp16 están respaldados por el archivo y añadieron solo ~5 MB, no los 225 MB que ocupan en el disco. El modelo compilado se guarda en caché en `Caches/AuraLocal/CompiledModels` (otros 225 MB); si el sistema lo purga, la carga siguiente vuelve a compilar.
- Se ejecuta en `.cpuAndNeuralEngine` por defecto. `.all` resultó más lento en las mediciones: Core ML mueve la búsqueda en la tabla de embeddings a la GPU, donde además compite con el LLM.
- Medido solo en macOS. Todavía no se ha ejecutado en un iPhone, un iPad ni un Vision Pro.
- La recuperación sigue siendo híbrida: e5 reordena los candidatos por palabras clave de FTS5 y puntúa todos los fragmentos solo cuando no coincide ninguna palabra clave. Por eso, las coincidencias entre idiomas son frágiles: al preguntar «¿Cuántas proteínas debe comer una mujer al día?» sobre un documento en español y otro en inglés, una palabra común coincidió con un fragmento en español y el pasaje en inglés sobre las proteínas nunca se puntuó, aunque una búsqueda solo por coseno lo ponía en primer lugar (0.865).
- La tokenización se ejecuta en Swift (swift-transformers) y coincidió con el tokenizador de Python en textos en español e inglés. Se aproxima al normalizador de Python en algunos caracteres poco frecuentes (marcas combinantes huérfanas, formas de ancho completo, ligaduras), así que esos pueden tokenizarse de forma algo distinta.

### El paquete del modelo
{: id="the-model-bundle" }

Un paquete es una carpeta. Su nombre pasa a ser el `id` de la herramienta (`coreml.text-embedding.<folder name>`), pero la identidad del índice viene del manifiesto (`model_id@revision`):

```
multilingual-e5-small/
  embedding-model.json            manifest
  MultilingualE5Small.mlpackage   the encoder (or a compiled .mlmodelc)
  tokenizer.json                  Hugging Face tokenizer
  tokenizer_config.json
  special_tokens_map.json
```

`embedding-model.json` (esquema `tonamox.text-embedding/1`; las claves desconocidas se ignoran):

| Clave | Valor de e5 | Significado |
|---|---|---|
| `schema` | `"tonamox.text-embedding/1"` | versión del formato |
| `model_id`, `revision` | `"intfloat/multilingual-e5-small"`, `"614241f6…"` | juntos son el `identifier` del proveedor |
| `model_file` | `"MultilingualE5Small.mlpackage"` | nombre del archivo dentro del paquete |
| `input_name`, `output_name` | `"input_ids"`, `"last_hidden_state"` | nombres de las features de Core ML |
| `buckets` | `[64, 128, 256, 512]` | longitudes de secuencia que acepta el modelo, en orden ascendente |
| `pad_token_id` | `1` | id de relleno a la derecha; las posiciones rellenadas quedan fuera de la media |
| `pooling`, `normalize` | `"mean"`, `true` | media de los tokens que no son de relleno y después L2 |
| `dimensions` | `384` | longitud del vector |
| `query_prefix`, `passage_prefix` | `"query: "`, `"passage: "` | se anteponen según el papel del texto |
| `max_tokens` | `512` | entrada más larga, con `<s>`/`</s>` incluidos |
| `license` | `"MIT"` | la licencia del modelo |

Si falta o no es válido el manifiesto, el archivo del modelo o un archivo del tokenizador, el proveedor no se puede usar y da un motivo que lo nombra, por ejemplo, `Invalid embedding-model.json: missing “pad_token_id”.`

**Crea el paquete** con el script de conversión (macOS, [uv](https://docs.astral.sh/uv/)):

```sh
uv run scripts/embeddings/convert_e5_coreml.py --out /path/to/multilingual-e5-small
```

Descarga la revisión fijada del modelo, la convierte para el Neural Engine, se niega a escribir el paquete si Core ML no coincide con sentence-transformers (coseno ≥ 0.999 en `CPU_ONLY` y `CPU_AND_NE`) y limpia sus descargas. Detalles: [`scripts/embeddings/README.md`](https://github.com/iOSDevC/Tonamox/blob/development/scripts/embeddings/README.md).

**Instálalo** copiando la carpeta en `AutoEmbeddingProvider.defaultModelBundleURL` (`Application Support/AuraLocal/embeddings/multilingual-e5-small`, en el contenedor del App Group una vez que `TonamoxSharedStorage.configure(appGroup:)` ha aplicado uno), o con **Import embedding model…** en `DocsTab`.

### Usar el modelo sin TonamoxDocs
{: id="using-the-model-without-tonamoxdocs" }

`CoreMLTextEmbeddingTool` (en `TonamoxCore`, descrita junto a las demás [herramientas de ML en el dispositivo]({{ '/guide/ml-tools' | relative_url }})) es la herramienta que hay debajo, y sirve para búsqueda semántica, eliminación de duplicados o agrupamiento (clustering):

```swift
import Foundation
import TonamoxCore

let e5 = CoreMLTextEmbeddingTool(bundleAt: bundleURL)   // id "coreml.text-embedding.multilingual-e5-small"
guard await e5.availability().isAvailable else { return }
try await e5.warmUp()

let question = try await e5.embed("¿Cuánta proteína necesita una mujer al día?", role: .query)
let passages = try await e5.embed(["Las mujeres adultas necesitan unos 46 g de proteína al día.",
                                    "El contrato vence el 3 de marzo."], role: .passage)
let scores = passages.map { passage in zip(question.vector, passage.vector).reduce(0) { $0 + $1.0 * $1.1 } }
print(scores, passages.map(\.isTruncated))   // vectors are unit length: dot product = cosine
```

### Al cambiar de proveedor se recalculan los embeddings del índice
{: id="switching-providers-re-embeds-the-index" }

El almacén de vectores registra qué proveedor produjo sus vectores (`identifier` + `dimensions`, en una tabla `metadata` que se añade a las bases de datos existentes al abrirlas). Antes de `add`, `ask` o `search`, `DocumentLibrary` lo compara con el proveedor configurado:

- el mismo proveedor → no hay nada que hacer;
- otro proveedor → se recalcula el embedding de todos los fragmentos almacenados a partir de su texto guardado, en lotes de 50; los documentos no se vuelven a analizar;
- una base de datos anterior a este registro → se adopta tal cual solo cuando el proveedor configurado es TF-IDF (el único proveedor integrado de entonces) y las longitudes de los vectores coinciden, así que los índices TF-IDF siguen funcionando con `AutoEmbeddingProvider()`; con cualquier otro proveedor se recalculan sus embeddings una vez, porque no se puede distinguir otro modelo con el mismo número de dimensiones.

Un recálculo interrumpido se repite en el uso siguiente. Si `configure` cambia de proveedor mientras un `add` o un `ask` está generando embeddings, esa llamada los genera otra vez con el proveedor nuevo en lugar de mezclar espacios vectoriales. `ask` los recalcula sin avisar, así que, para mostrar el progreso, hazlo de antemano:

```swift
if try await library.indexNeedsReembedding() {
    try await library.reembedAll { message in
        print(message)   // "Re-embedding 50/400 chunks: 12%"
    }
}
```

Los proveedores propios reciben `embedQuery` / `embedDocuments` (que por defecto usan `embed` / `embedBatch`) y un `identifier` (por defecto, el nombre del tipo calificado con el módulo más `dimensions`, estable entre inicios de la app incluso para un tipo `private`). Dale al tuyo un `identifier` explícito, como `model@revision`, y cámbialo siempre que cambien sus vectores (otro modelo, otra versión).

Dos pantallas que comparten una biblioteca no deberían llamar ambas a `configure`: la segunda llamada cambia el espacio vectorial que usa la primera. `configureIfNeeded(embeddingProvider:llm:visionLLM:)` conserva un proveedor que ya está establecido.

---

## Dónde se guarda la biblioteca
{: id="where-the-library-is-stored" }

`DocumentLibrary.shared`, como cualquier `DocumentLibrary(directory: nil)`, guarda su índice en `<Application Support>/Tonamox/docs/vectors.sqlite`. `DocumentLibrary(directory:)` acepta otra carpeta.

### Compartir la biblioteca entre apps
{: id="sharing-the-library-between-apps" }

Con `TonamoxSharedStorage.configure(appGroup:)` (consulta [Compartir almacenamiento entre apps]({{ '/guide/models' | relative_url }}#sharing-storage-between-apps-app-group)), el índice por defecto y el paquete de e5 están en el contenedor del App Group en iOS, y también en una app de Mac con sandbox que tenga el entitlement del grupo. Todas las apps del grupo buscan entonces en una sola biblioteca. En un Mac sin App Sandbox se quedan en `~/Library/Application Support`, que ya comparten todas las apps del usuario.

- **Los índices existentes se copian, no se mueven.** Antes de abrir por primera vez el índice compartido en un proceso, se hace una copia instantánea de solo lectura del índice privado de la app. Se comprueban dos índices privados: `Tonamox/docs/vectors.sqlite` y `AuraLocal/docs/vectors.sqlite`, que era el índice por defecto antes del cambio de nombre a Tonamox y que nada más lee. Si el grupo todavía no tiene un índice, la primera copia pasa a serlo. Si ya lo tiene, los documentos privados y sus fragmentos se añaden con `INSERT OR IGNORE`. Un documento que el índice compartido ya tiene conserva los fragmentos compartidos. Un marcador `vectors.sqlite.merged-into-group` junto al archivo privado impide después cualquier otra fusión. El archivo privado nunca se modifica.
- **Solo se fusionan los vectores que coinciden.** Un índice privado con fragmentos se fusiona solo cuando se creó con el mismo modelo de embeddings que el compartido (`identifier` y `dimensions`), o cuando el índice compartido no tiene fragmentos; en ese caso, el índice compartido adopta la identidad del privado. De lo contrario, el índice privado sigue siendo privado. El registro (log) lo indica, y la comprobación se repite en el inicio siguiente. Por ejemplo, un índice creado con TF-IDF en una app no se fusiona con un índice e5 creado por otra.
- **El paquete de e5** (`AuraLocal/embeddings/multilingual-e5-small`) se mueve entero al grupo, salvo que el grupo ya tenga uno; en ese caso, un paquete privado con los mismos archivos y tamaños se elimina, y uno distinto se queda y no se lee. El modelo compilado se guarda en caché por app (`Caches/AuraLocal/CompiledModels`), así que cada app compila una vez para sí misma un paquete `.mlpackage`.
- **Señal de cambio.** `add` (un documento nuevo), `removeDocument` y un recálculo de embeddings publican `TonamoxSharedStorage.didChangeNotification` con `.documents`. `DocsTab` recarga su lista al recibirla, y publica `.models` después de **Import embedding model…**.
- **En segundo plano** (iOS y iPadOS). El índice compartido cierra su conexión inactiva cuando la app pasa a segundo plano. Hasta que la app regresa, cada llamada abre la base de datos, se ejecuta dentro de su propia tarea en segundo plano y la cierra. La biblioteca también olvida con qué identidad de embeddings coincidió por última vez, porque otra app puede haber recalculado mientras tanto los embeddings del índice. Lo comprueba de nuevo en el siguiente `add` o `ask`.

Límites: mientras dos apps están en primer plano, una no advierte que la otra recalculó los embeddings hasta que ha estado en segundo plano. El `url` de un documento es el archivo a partir del cual se indexó, que quizá otra app no pueda abrir; esa app responde a partir de los fragmentos almacenados. Sin `configure`, un índice que una compilación anterior dejó en `AuraLocal/docs` sigue sin leerse.

---

## Formatos compatibles
{: id="supported-formats" }

| Formato | Cómo se analiza |
|--------|----------------|
| PDF | Extracción de texto por página con PDFKit |
| DOCX | ZIP + XML (sin bibliotecas externas) |
| TXT, MD, Markdown, RTF | Texto plano (RTF se lee como texto sin procesar, con su marcado incluido) |
| Archivos de código fuente y de configuración (Swift, Obj-C, C/C++, Rust, Go, Python, Ruby, JS/TS, shell, PHP, Lua, Java, Kotlin, Gradle, C#, JSON, YAML, TOML, XML, plist, SQL, HTML, CSS/SCSS) | Texto plano; el título conserva la extensión |
| PNG, JPG, JPEG, HEIC, TIFF, BMP | OCR con el `visionLLM:` que se pasa a `configure()`; sin él, `add(url:)` lanza `DocumentError.unsupportedFormat` |

---

## Chat con documentos
{: id="document-chat" }

```swift
import TonamoxDocs

let chat = DocumentChat(library: library, llm: llm)

let r1 = try await chat.send("What is the payment schedule?")   // send(_:topK:) -> DocumentAnswer
let r2 = try await chat.send("What are the late payment penalties?")
// r2 is answered from the documents alone: each send retrieves independently; earlier turns
// are saved to ConversationStore but not given to the model

for msg in chat.messages {
    print("[\(msg.role)] \(msg.text)")
    msg.sources.forEach { print("  Source: \($0.documentTitle)") }
}
```

{: .note }
> `DocumentChat` conserva la transcripción (`messages`), pero responde a cada pregunta de forma independiente, así que escribe las preguntas de seguimiento como preguntas completas («¿Cuáles son las penalizaciones por pago tardío?», no «¿Y las penalizaciones?»).

---

## Opciones avanzadas
{: id="advanced-options" }

```swift
// Custom chunking
let library = DocumentLibrary(
    chunkTargetTokens: 512,       // tokens per chunk
    chunkOverlapFraction: 0.10    // 10% overlap between chunks
)

// Ask with more context
let answer = try await library.ask(
    "Summarize the indemnification clause",
    topK: 8,
    maxContextTokens: 4096,
    systemPrompt: "You are a legal assistant. Cite specific clauses."
)

// Manage documents
let docs = try await library.allDocuments()
try await library.removeDocument(id: doc.id)
```

---

## Pestaña lista para usar
{: id="drop-in-tab" }

```swift
import TonamoxDocs

TabView {
    DocsTab()
        .tabItem { Label("Docs", systemImage: "doc.text.magnifyingglass") }
}
```

<img src="{{ '/media/screenshots/library-start.png' | relative_url }}" alt="Pantalla Documents de TonamoxLibrary con los dos modelos que hay que descargar, uno para responder preguntas y otro para leer texto en imágenes; un aviso dice que los modelos MLX no se pueden ejecutar en el simulador" width="280">

`DocsTab` en TonamoxLibrary antes de descargar sus modelos. En el simulador muestra un aviso en lugar de **Download**.

`DocsTab` incluye:
- Una vista provisional de descarga mientras su modelo de texto o de OCR no está en este dispositivo: para qué sirven y cuánto ocupan, el espacio libre y **Download** con progreso, **Cancel download** y **Retry download**. No se descarga nada hasta que el usuario lo toca; `DocsTab(autoDownload: true)`, en cambio, los descarga la primera vez que aparece
- Selector de varios archivos
- Progreso de indexación por documento, con porcentaje
- Deslizar para borrar
- Hoja de chat completa con citas de las fuentes que se pueden desplegar
- multilingual-e5-small cuando su paquete está instalado en `AutoEmbeddingProvider.defaultModelBundleURL` (`Application Support/AuraLocal/embeddings/multilingual-e5-small`; se carga y se prepara antes de que la pestaña indique que está lista), y TF-IDF en caso contrario; el backend en uso se muestra debajo de la lista
- **Import embedding model…** (barra de herramientas): eliges la carpeta de un paquete, se copia en su sitio y se recalculan los embeddings del índice, con progreso

---

## Etapas del progreso
{: id="progress-stages" }

| Etapa | Mensaje de ejemplo | Progreso |
|-------|----------------|---------|
| Análisis | `"Parsing Contract.pdf…"` | 5 % |
| División en fragmentos | `"Chunking Contract…"` | 15 % |
| Recálculo de embeddings (solo después de cambiar de proveedor) | `"Re-embedding 50/400 chunks: 12%"` | después de la división en fragmentos y antes de generar los embeddings (`DocsTab` lo hace antes de añadir ningún archivo) |
| Generación de embeddings | `"Embedding Contract: 67%"` | 15–100 % |
| Completado | `"'Contract' indexed ✓ (87 chunks)"`, más `", 3 cut at the model's token limit"` cuando e5 recortó fragmentos | 100 % |
