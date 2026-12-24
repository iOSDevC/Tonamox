---
layout: docs
title: Herramientas de ML en el dispositivo
description: "Vision, NaturalLanguage, SoundAnalysis, Core ML y Create ML como herramientas con tipos y con comprobación de disponibilidad: clasificar imágenes, leer códigos de barras, detectar rostros, OCR, identificar idiomas, encontrar entidades, puntuar el sentimiento, clasificar sonidos, ejecutar tus propios modelos Core ML y entrenar clasificadores de texto en el dispositivo."
lang: es
source_rev: 2f5608686b45efe1d9266b229937a1796209fde7
source_hash: 998eeda948c68b36
source_date: "2026-12-23"
search_exclude: true
---

# Herramientas de ML en el dispositivo
{: .no_toc id="on-device-ml-tools" }

Tonamox no es solo LLM. `TonamoxCore` envuelve los frameworks de aprendizaje automático de Apple como **herramientas del sistema**: API de Swift con tipos que se ejecutan en el dispositivo y **no añaden ninguna dependencia de paquetes**. Las herramientas de análisis usan modelos incluidos en el sistema operativo, así que no necesitan ninguna descarga y funcionan sin conexión. Las excepciones son las herramientas de modelos propios y la transferencia de aprendizaje (transfer learning) con BERT. `CoreMLModelTool`, `TextClassifierTool` y `CoreMLTextEmbeddingTool` ejecutan un modelo que tú distribuyes, entrenas o importas (para el paquete de embeddings multilingual-e5-small, consulta [RAG de documentos]({{ '/guide/rag' | relative_url }}#the-model-bundle)). La transferencia de aprendizaje con BERT en `TextClassifierTrainer` usa embeddings del sistema operativo que quizá haya que descargar la primera vez para un sistema de escritura determinado. Un modelo local pequeño puede seguir encargándose del razonamiento mientras estas herramientas hacen el trabajo de percepción (leer el texto, encontrar el código de barras, detectar el idioma), o puedes usarlas por sí solas.

## Contenido
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## Las herramientas
{: id="the-tools" }

| Herramienta | id | Framework | Qué te da |
|---|---|---|---|
| `VisionOCRTool` | `system.vision.ocr` | Vision | Texto, o líneas de texto con recuadros y confianza |
| `VisionDocumentTool` | `system.vision.document` | Vision + Data Detection | Párrafos, tablas y los importes, fechas y contactos de un documento (iOS 26, macOS 26) |
| `VisionImageClassificationTool` | `system.vision.classify` | Vision | Etiquetas de una taxonomía de ~1,300 (`zebra`, `document`, `beach`…) |
| `VisionBarcodeTool` | `system.vision.barcodes` | Vision | QR, EAN, UPC, Code 128, PDF417, Aztec, Data Matrix… (24 simbologías) |
| `VisionFaceDetectionTool` | `system.vision.faces` | Vision | Recuadros de rostros y postura de la cabeza. Solo detección, nunca identidad |
| `NLLanguageIdentificationTool` | `system.nl.language` | NaturalLanguage | Idioma dominante y probabilidades |
| `NLEntityRecognitionTool` | `system.nl.entities` | NaturalLanguage | Personas, lugares y organizaciones con sus rangos |
| `NLSentimentTool` | `system.nl.sentiment` | NaturalLanguage | Una puntuación de -1 a 1 |
| `NLEmbeddingTool` | `system.nl.embedding` | NaturalLanguage | Vectores de frases y distancia semántica |
| `SoundClassificationTool` | `system.audio.sounds` | SoundAnalysis | 303 sonidos cotidianos (voz, música, ladrido, sirena…) en un archivo de audio |
| `CoreMLModelTool` | `coreml.<file name>` | Core ML | Describe y ejecuta un modelo Core ML que distribuyes o descargas |
| `TextClassifierTool` | `coreml.text-classifier.<file name>` | NaturalLanguage + Core ML | Etiqueta y probabilidades de un clasificador de texto de Create ML |
| `CoreMLTextEmbeddingTool` | `coreml.text-embedding.<bundle name>` | Core ML | Vectores de frases de un paquete de embeddings como multilingual-e5-small ([RAG de documentos]({{ '/guide/rag' | relative_url }}#embedding-providers)) |
| `TextClassifierTrainer` | `training.text-classifier` | Create ML | Entrena un clasificador de texto en el dispositivo a partir de ejemplos etiquetados |

Todas las herramientas cumplen el mismo contrato:

- `availability()` nunca lanza errores. Devuelve `.available` o `.unavailable(reason:)`, así que una herramienta que no se puede ejecutar aquí (simulador, falta un modelo de idioma, falta un archivo) dice **por qué**. Los métodos de ejecución no lo comprueban por ti: llámalo antes.
- Una entrada incorrecta (una imagen que no se puede decodificar, un archivo de audio ilegible, un modelo que falta) lanza el `ToolError` propio de la herramienta. «No se encontró nada» es un resultado vacío, no un error.
- Los resultados son tipos de valor `Sendable`.
- Las herramientas de imagen aceptan un `CGImage` o un `Data` codificado. Las sobrecargas de `Data` respetan la orientación EXIF, así que una foto de la cámara se analiza con la orientación correcta. La única excepción es `VisionOCRTool.recognizeText(inImageData:)`, un método anterior que lee los píxeles tal como están guardados; usa `recognizeLines(inImageData:)` para las fotos de la cámara.

---

## Descubrir qué funciona en este dispositivo
{: id="discover-what-runs-on-this-device" }

`SystemToolRegistry.all` devuelve todas las herramientas que no necesitan configuración, agrupadas por categoría. `CoreMLModelTool`, `TextClassifierTool` y `CoreMLTextEmbeddingTool` no están ahí: cada una envuelve un archivo o un paquete de modelo, así que las creas con su URL.

```swift
import Foundation
import TonamoxCore

let tools = await SystemToolRegistry.discover()
for category in SystemToolCategory.allCases {
    let members = tools.filter { $0.category == category }
    guard !members.isEmpty else { continue }
    print(category.displayName)
    for tool in members {
        print(tool.isAvailable ? "  ✓ \(tool.displayName)" : "  ✗ \(tool.displayName): \(tool.availability.reason ?? "")")
    }
}

// Or look one up by id:
let barcodes = SystemToolRegistry.tool(id: "system.vision.barcodes")
```

CLI: `tonamox tools` imprime la misma lista con la disponibilidad de cada herramienta.

### Plataformas
{: id="platforms" }

El paquete es para iOS 18+, macOS 15+ y visionOS 2+, y todas las herramientas compilan en los tres. Lo que cambia es si se pueden **ejecutar**:

| Herramienta | macOS | Dispositivo iOS / visionOS | Simulador de iOS / visionOS |
|---|---|---|---|
| OCR, idioma, entidades, sentimiento, embeddings | ✓ | ✓ | ✓ |
| Clasificación de imágenes, códigos de barras, rostros | ✓ | ✓ | se indica como no disponible |
| Clasificación de sonidos | ✓ | ✓ | ✓ |
| `CoreMLModelTool`, `TextClassifierTool` | ✓ | ✓ | depende del modelo (ver más abajo) |
| `CoreMLTextEmbeddingTool` (paquete e5) | ✓ | todavía no se ha ejecutado | todavía no se ha ejecutado |
| `VisionDocumentTool` | macOS 26+ (suite de pruebas) | todavía no se ha ejecutado; se indica como no disponible antes de iOS 26 | todavía no se ha ejecutado |
| `TextClassifierTrainer` | ✓ | ✓ | se indica como no disponible (los SDK del simulador no tienen Create ML) |

{: .note }
> Todas las herramientas se ejecutaron en macOS 26 (M1 Pro). En el simulador de iOS 26.5, el OCR funciona, mientras que las peticiones de clasificación, códigos de barras y rostros de Vision no consiguen crear su contexto de inferencia (los códigos de barras pueden incluso devolver un resultado vacío sin ningún error), así que esas tres herramientas devuelven `.unavailable` con `targetEnvironment(simulator)`. En los simuladores de iOS 18.6 y 26.5 se ejecutaron idioma, entidades, sentimiento, embeddings y sonidos, y también clasificadores de texto de máxima entropía y CRF y un regresor tabular. Los modelos que dependen de las huellas de imagen (feature prints) de Vision (los clasificadores de imágenes de Create ML) o de embeddings de BERT fallaron ahí: `CoreMLModelTool` lanza un error, y `TextClassifierTool` lanza `predictionFailed`. No se ejecutó nada en un iPhone ni en un Vision Pro. Llama a `availability()` antes de ejecutar una herramienta.

---

## Vision
{: id="vision" }

### Clasificación de imágenes
{: id="image-classification" }

Etiqueta lo que muestra una imagen con el clasificador integrado de Vision. Los resultados se ordenan por confianza y se filtran con un umbral. Las etiquetas forman una jerarquía, así que una foto de una cebra devuelve `animal`, `mammal`, `ungulates` y `zebra` con la misma puntuación.

```swift
import Foundation
import TonamoxCore

let classifier = VisionImageClassificationTool()
guard await classifier.availability().isAvailable else { return }   // false in the Simulator

let photo = try Data(contentsOf: URL(fileURLWithPath: "/path/to/photo.heic"))
let labels = try classifier.classify(inImageData: photo, maxResults: 3, minimumConfidence: 0.2)
for label in labels {
    print(label.identifier, label.confidence)   // animal 0.98, mammal 0.98, ungulates 0.98
}
```

```sh
$ tonamox ml classify-image "/Library/User Pictures/Animals/Zebra.heic"
0.98  animal
0.98  mammal
0.98  ungulates
0.98  zebra
0.12  outdoor
```

### Códigos de barras y códigos QR
{: id="barcodes-and-qr-codes" }

Lee por defecto todas las simbologías compatibles, o solo las que pases. Las simbologías son los valores en bruto (raw values) de Vision (`VNBarcodeSymbology.qr.rawValue` es `"VNBarcodeSymbologyQR"`); un valor desconocido lanza `ToolError.unsupportedSymbology` en lugar de fallar dentro de Vision.

```swift
import Foundation
import TonamoxCore
import Vision

let reader = VisionBarcodeTool()
let scan = try Data(contentsOf: URL(fileURLWithPath: "/path/to/ticket.png"))
let codes = try reader.detectBarcodes(inImageData: scan, symbologies: [VNBarcodeSymbology.qr.rawValue])
for code in codes {
    print(code.payload ?? "(binary payload)", code.symbology, code.boundingBox)
}
print(reader.supportedSymbologies().count)   // 24 on macOS 26
```

```sh
$ tonamox ml barcodes qr.png
QR  "https://github.com/iOSDevC/Tonamox"  box x 0.15 y 0.15 w 0.71 h 0.71
$ tonamox ml barcodes qr.png --symbology EAN13
(no barcode found)
$ tonamox ml barcodes --list        # the 24 symbologies this OS supports
```

### Detección de rostros
{: id="face-detection" }

Encuentra rostros y estima la postura de la cabeza (roll, yaw y pitch en radianes, `nil` cuando Vision no puede estimarlos). Nunca identifica ni reconoce a nadie.

```swift
import Foundation
import TonamoxCore

let faces = try VisionFaceDetectionTool().detectFaces(
    inImageData: try Data(contentsOf: URL(fileURLWithPath: "/path/to/group.jpg")))
print("\(faces.count) faces")
for face in faces where face.confidence > 0.5 {
    let turned = abs(face.yaw ?? 0) > 0.5   // about 30°
    print(face.boundingBox, turned ? "looking away" : "facing the camera")
}
```

```sh
$ tonamox ml faces photo.png
face 1  confidence 0.62  box x 0.12 y 0.15 w 0.17 h 0.35  roll 8°  yaw -4°  pitch -8°
```

### Líneas de texto (OCR)
{: id="text-lines-ocr" }

`recognizeText` devuelve el texto completo. `recognizeLines` devuelve una entrada por línea con su confianza y su recuadro, que es lo que necesitas para resaltar texto, descartar líneas de baja confianza o mantener separadas las columnas de un recibo. Sin `languages`, Vision detecta el idioma por sí mismo, así que también se lee texto en japonés o en chino; pasa los idiomas cuando los conozcas, porque la detección puede equivocarse con textos cortos.

```swift
import Foundation
import TonamoxCore

let receipt = try Data(contentsOf: URL(fileURLWithPath: "/path/to/receipt.jpg"))
let lines = try VisionOCRTool().recognizeLines(inImageData: receipt, languages: ["es-ES", "en-US"])
let confident = lines.filter { $0.confidence > 0.5 }.map(\.text)
print(confident.joined(separator: "\n"))
```

```sh
$ tonamox ml ocr-lines receipt.png
1.00  box x 0.04 y 0.77 w 0.66 h 0.11  SUPERMERCADO LA PLAZA
1.00  box x 0.05 y 0.55 w 0.29 h 0.08  Leche entera 1L
1.00  box x 0.37 y 0.54 w 0.19 h 0.10  1.25 EUR
…
```

### Documentos (iOS 26, macOS 26)
{: id="documents-ios-26-macos-26" }

`VisionDocumentTool` ejecuta `RecognizeDocumentsRequest` de Vision. Devuelve la estructura de la página, no solo sus líneas, y pasa el texto por Data Detection, así que el total de un recibo llega como un `Decimal` con su moneda, y su fecha, como un `Date`. El `Document` que devuelve tiene estos campos:

- `text`, la transcripción de Vision: los párrafos separados por saltos de línea, y las líneas de un párrafo unidas con espacios.
- `title` y `paragraphs`, cada párrafo con su recuadro.
- `lines`, las líneas reconocidas con sus recuadros, con el tipo `RecognizedLine` que usa `VisionOCRTool`.
- `tables`, con el texto de cada celda, sus rangos de filas y columnas y su recuadro. `textRows` da solo la cuadrícula.
- `detections`: importes de dinero, fechas, direcciones de correo electrónico, números de teléfono, direcciones postales, enlaces, números de vuelo, números de seguimiento, identificadores de pago y medidas, cada uno con el texto encontrado y su recuadro. `amounts` conserva solo el dinero. Vision no da un rango de texto para una coincidencia que termina la transcripción (a menudo el total de un recibo), así que el texto de esa coincidencia son las palabras reconocidas dentro de su recuadro.

Antes de iOS 26 / macOS 26, `availability()` indica que la herramienta no está disponible y los métodos de lectura no existen, así que protege la llamada con `#available` y recurre a `VisionOCRTool` como alternativa. `languages` funciona como en `VisionOCRTool`.

```swift
import Foundation
import TonamoxCore

let receipt = try Data(contentsOf: URL(fileURLWithPath: "/path/to/receipt.jpg"))
if #available(iOS 26, macOS 26, visionOS 26, *) {
    let documents = try await VisionDocumentTool().readDocuments(inImageData: receipt, languages: ["es-MX"])
    for document in documents {
        for amount in document.amounts {
            print(amount.text, amount.amount ?? 0, amount.currency ?? "?")   // "$12.75" 12.75 USD
        }
        for table in document.tables {
            print(table.textRows.map { $0.joined(separator: " | ") }.joined(separator: "\n"))
        }
    }
}
```

`VisionOCRTool` y `VisionDocumentTool` reintentan una lectura una vez, después de 0.5 s y con una petición nueva, cuando Vision lanza su error del Neural Engine (`e5rtError(...)`, dominio `TextRecognition.CRImageReaderError`). Cualquier otro error se lanza de inmediato, un segundo fallo se lanza tal cual y una tarea cancelada no reintenta. En un Mac donde ese error aparece después de la primera compilación del modelo de un proceso, que es lenta, todas las lecturas precisas (accurate) posteriores del mismo proceso fallaron durante al menos 40 s, así que el reintento no resuelve ese caso; un proceso nuevo, sí.

`tonamox ml document <image> [--lang es-ES]...` imprime el título y después una línea, con su recuadro, por cada párrafo, tabla y valor detectado. Las filas de una tabla van a continuación de ella como texto de celdas, sin recuadros.

Data Detection decide qué fragmentos son importes o fechas. No decide qué importe es el total, así que una app todavía tiene que elegir el correcto, por ejemplo por la etiqueta de la misma línea. Solo se ha ejecutado con las imágenes generadas de la suite de pruebas en macOS 26; todavía no con fotos de recibos reales ni en iOS.

### Dibujar los recuadros de Vision
{: id="drawing-vision-boxes" }

Todos los recuadros están normalizados a 0…1 con el origen en la esquina **inferior izquierda** (la convención de Vision). Invierte el eje y para dibujarlos en SwiftUI o UIKit. Con las sobrecargas de `Data`, el recuadro se refiere a la imagen con la orientación correcta, tal como se muestra.

```swift
import Foundation
import TonamoxCore
import CoreGraphics

func viewRect(for box: CGRect, in size: CGSize) -> CGRect {
    CGRect(x: box.minX * size.width,
           y: (1 - box.maxY) * size.height,
           width: box.width * size.width,
           height: box.height * size.height)
}
let lines = try VisionOCRTool().recognizeLines(
    inImageData: try Data(contentsOf: URL(fileURLWithPath: "/path/to/page.png")))
let highlights = lines.map { viewRect(for: $0.boundingBox, in: CGSize(width: 390, height: 520)) }
```

---

## Lenguaje
{: id="language" }

Estas herramientas aceptan un `String` y son síncronas. Los códigos de idioma son los valores en bruto de NaturalLanguage (`es`, `en`, `zh-Hans`), no etiquetas regionales como `en-US`.

### Identificación del idioma
{: id="language-identification" }

```swift
import Foundation
import TonamoxCore

let identifier = NLLanguageIdentificationTool()
let result = identifier.identify("El modelo se ejecuta en el dispositivo sin conexión a internet.")
print(result.dominantLanguage ?? "undetermined")   // es
for hypothesis in result.hypotheses {
    print(hypothesis.language, hypothesis.probability)
}

// Restrict the answer to the languages your app supports, e.g. to pick a prompt or a voice:
let replyLanguage = identifier.identify("Ciao, come stai?", constraints: ["es", "it", "pt"]).dominantLanguage   // it
```

```sh
$ tonamox ml language "Ciao, come stai?" --only es,it,pt --max 2
dominant  it
0.99  it
0.01  pt
```

### Entidades con nombre
{: id="named-entities" }

Personas, lugares y organizaciones, con los nombres de varias palabras unidos («Tim Cook»). Cada entidad lleva su `NSRange` en UTF-16, listo para `NSAttributedString` o `Range(_:in:)`. Existen modelos de nombres para en, es, fr, de, it y pt; los demás idiomas devuelven una lista vacía.

```swift
import Foundation
import TonamoxCore

let finder = NLEntityRecognitionTool()
let text = "Pedro Sánchez se reunió con directivos de Telefónica en Madrid."
for entity in finder.entities(in: text, language: "es") {
    print(entity.kind, entity.text)   // person Pedro Sánchez, place Madrid
}
print(finder.supports(language: "ja"))   // false
```

```sh
$ tonamox ml entities "Tim Cook presented the new iPhone at Apple Park in Cupertino." --lang en
person        Tim Cook  [utf16 0+8]
place         Cupertino  [utf16 51+9]
```

No las encuentra todas: en las dos frases anteriores, al framework se le escaparon «Telefónica» y «Apple Park». Trata las entidades como pistas, no como una lista completa.

### Sentimiento
{: id="sentiment" }

Una puntuación de -1 (negativo) a 1 (positivo), promediada entre los párrafos. Los idiomas sin un modelo de sentimiento (solo en, es, fr, de, it y pt tienen uno) devuelven `nil` en lugar de un 0 falso.

```swift
import Foundation
import TonamoxCore

let sentiment = NLSentimentTool()
if let score = sentiment.score("Me encanta esta aplicación, funciona de maravilla.") {
    print(score)   // 1.0
}
print(sentiment.score("今日はいい天気です") as Any)   // nil: no Japanese sentiment model
```

{: .warning }
> Un texto neutro no da 0, y la desviación depende del idioma. Las puntuaciones avanzan en pasos de 0.2. Veinte frases neutras («The train leaves from platform four.» y sus traducciones) dieron de -0.6 a -0.4 en inglés, de -0.8 a -0.2 en español y portugués, de -0.2 a 0.2 en alemán e italiano, y de 0.2 a 0.4 en francés. Un elogio claro dio 1.0. Compara puntuaciones dentro de un mismo idioma, y considera claramente negativos o positivos solo los valores cercanos a -1 o a 1.

### Similitud entre frases
{: id="sentence-similarity" }

`NLEmbeddingTool` da un vector de la frase y una distancia de coseno (0 = mismo significado, hasta 2).

```swift
import Foundation
import TonamoxCore
import NaturalLanguage

let embeddings = NLEmbeddingTool()
let near = embeddings.distance("the cat sat on the mat", "a cat is sitting on a mat")        // 0.40
let far = embeddings.distance("the cat sat on the mat", "quarterly revenue grew by ten percent")   // 1.36
let spanish = embeddings.distance("el gato duerme en el sofá", "un gato está durmiendo en el sillón",
                                  language: .spanish)   // 0.48
let vector = embeddings.embed("offline semantic search")   // [Float]? for your own index
```

```sh
$ tonamox ml similarity "the cat sat on the mat" "a cat is sitting on a mat"
0.40
```

---

## Audio
{: id="audio" }

### Clasificación de sonidos
{: id="sound-classification" }

Ejecuta el clasificador integrado de SoundAnalysis (303 etiquetas) sobre un archivo de audio, en ventanas de 3 s con un 50 % de solapamiento. Un archivo de menos de 3 s se analiza como una sola ventana de su propia duración; por debajo de 0.5 s, el mínimo del clasificador, `classify` lanza `ToolError.audioTooShort`. `.peak` responde a «¿aparece este sonido en algún momento?»; `.mean` responde a «¿qué parte del archivo es este sonido?». Al cancelar la tarea que hace la llamada, se cancela el análisis.

```swift
import Foundation
import TonamoxCore

let recording = URL(fileURLWithPath: "/path/to/voice-note.m4a")
let sounds = try await SoundClassificationTool().classify(audioFileAt: recording, maxResults: 3)
for sound in sounds {
    print(sound.identifier, sound.confidence)   // speech 0.93, …
}
let mostly = try await SoundClassificationTool().classify(audioFileAt: recording, maxResults: 1, aggregation: .mean)
let isVoiceNote = mostly.first?.identifier == "speech"
```

```sh
$ tonamox ml sounds speech.wav
0.93  speech
0.29  insect
0.16  mosquito_buzz
…
$ tonamox ml sounds tone-440hz.wav --max 3
0.68  music
0.54  beep
0.50  tuning_fork
$ tonamox ml sounds hello.aiff     # a 0.6 s spoken "hello there"
0.88  speech
0.51  zipper
…
$ tonamox ml sounds --list     # all 303 labels
```

---

## Usar tu propio modelo Core ML
{: id="bring-your-own-core-ml-model" }

`CoreMLModelTool` describe y ejecuta la mayoría de los modelos Core ML: uno que entrenaste con Create ML, convertiste con `coremltools` o descargaste durante la ejecución. Acepta `.mlmodel` y `.mlpackage` (se compilan una vez y se guardan en caché en `Caches/AuraLocal/CompiledModels`) o un `.mlmodelc` ya compilado, como el que Xcode pone en el bundle de tu app.

Las entradas y las salidas son el enum `Sendable` `CoreMLModelTool.FeatureValue`: `.string`, `.int`, `.double`, `.doubles` (toma la forma de la entrada cuando la cantidad coincide) / `.multiArray` (conserva la forma que pasas), ambos convertidos al tipo de elemento de la entrada, `.image(CGImage)` (ajustada al tamaño de la entrada), `.dictionary`, `.strings`. También funcionan los literales de cadena, de número y `[Double]`. No son compatibles las entradas de secuencia que no sean de cadenas (por ejemplo, secuencias de `Int64`), que lanzan `incompatibleInput`, ni los modelos con estado, porque no hay una API para pasar `MLState`. En el ejemplo siguiente, `FlatPrice.mlmodel` es un regresor lineal de juguete de Create ML con una entrada `Double`, `area_m2`, una entrada `Int`, `rooms`, y una salida `Double`, `price`.

```swift
import Foundation
import TonamoxCore

let modelURL = URL(fileURLWithPath: "/path/to/FlatPrice.mlmodel")
let model = CoreMLModelTool(modelAt: modelURL)
guard await model.availability().isAvailable else { return }   // reports a missing file or a bad extension

let info = try await model.describe()
for input in info.inputs {
    print(input.name, input.kind, input.shape)   // area_m2 double [], rooms int64 []
}

let outputs = try await model.predict(["area_m2": 100.0, "rooms": 3])
if case .double(let price)? = outputs["price"] {
    print(price)
}
```

```sh
$ tonamox ml coreml-describe FlatPrice.mlmodel
id           coreml.FlatPrice
author       Tonamox CLI test
description  Toy flat-price regressor
version      1
inputs
  area_m2  double
  rooms  int64
outputs
  price  double
$ tonamox ml coreml-predict FlatPrice.mlmodel area_m2=100 rooms=3
price  197966.8679
```

En los clasificadores, `classify` devuelve la etiqueta principal y las probabilidades de cada etiqueta. Las entradas de imagen aceptan un `CGImage`; elige las unidades de cómputo si lo necesitas (por defecto, `.all`).

```swift
import Foundation
import TonamoxCore
import CoreML
import ImageIO

let photoURL = URL(fileURLWithPath: "/path/to/leaf.jpg")
guard let source = CGImageSourceCreateWithURL(photoURL as CFURL, nil),
      let photo = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return }

let plants = CoreMLModelTool(modelAt: URL(fileURLWithPath: "/path/to/PlantDisease.mlpackage"),
                             computeUnits: .cpuAndNeuralEngine)
let inputName = try await plants.describe().inputs.first { $0.kind == .image }?.name ?? "image"
let result = try await plants.classify([inputName: .image(photo)])
print(result.label, result.ranked(limit: 3))
```

Notas:

- La carga del modelo, la predicción y el trabajo con archivos de la caché de compilación se ejecutan dentro de un actor privado en su propia cola serie, así que una instancia de la herramienta se puede compartir de forma segura y mantiene el trabajo que bloquea fuera del grupo de hilos cooperativo de Swift.
- Una instancia de la herramienta conserva el modelo que compiló primero. Después de reemplazar el archivo, crea una instancia nueva; la clave de la caché incluye el tamaño y la fecha de modificación del archivo, así que se vuelve a compilar.
- Después de una carga fallida, `availability()` informa del fallo hasta que cambia el archivo del modelo, y entonces vuelve a devolver `.available`.
- `compiledModelURL()` entrega el `.mlmodelc` compilado a otros frameworks, y `unload()` libera memoria hasta la llamada siguiente.
- Los clasificadores de texto de Create ML solo exponen una salida `label`. Usa `TextClassifierTool` para obtener sus probabilidades.

---

## Entrenar → distribuir → clasificar (Create ML)
{: id="train--ship--classify-create-ml" }

`TextClassifierTrainer` entrena un clasificador de texto a partir de ejemplos etiquetados y escribe un `.mlmodel`. `TextClassifierTool` lo ejecuta. Ambos funcionan en el dispositivo: los ejemplos nunca salen del equipo.

### 1. Reunir ejemplos
{: id="1-collect-examples" }

Un CSV con una fila de cabecera, o un `[TextClassifierTrainer.Example]` creado en el código. Al menos dos etiquetas; las filas con el texto o la etiqueta en blanco se omiten. La transferencia de aprendizaje (`.staticEmbedding`, `.elmoEmbedding`, `.bertEmbedding`) necesitó al menos 10 ejemplos en macOS 26.7: con 9 o menos, `train` lanza `notEnoughData`. `.maxEnt` y `.crf` se entrenaron con 6.

```csv
text,label
"Almuerzo en el restaurante del centro",food
"Taxi al aeropuerto",transport
"Monthly rent payment",housing
```

### 2. Entrenar
{: id="2-train" }

```swift
import Foundation
import TonamoxCore

let trainer = TextClassifierTrainer()
guard await trainer.availability().isAvailable else { return }   // false in the iOS / visionOS Simulator

let examples = [
    TextClassifierTrainer.Example(text: "Almuerzo en el restaurante del centro", label: "food"),
    TextClassifierTrainer.Example(text: "Lunch at the sushi place", label: "food"),
    TextClassifierTrainer.Example(text: "Taxi al aeropuerto", label: "transport"),
    TextClassifierTrainer.Example(text: "Monthly bus pass", label: "transport"),
    TextClassifierTrainer.Example(text: "Factura de la luz", label: "housing"),
    TextClassifierTrainer.Example(text: "Monthly rent payment", label: "housing"),
]
let modelURL = URL.documentsDirectory.appending(path: "Expenses.mlmodel")
let report = try await trainer.train(examples: examples, writingModelTo: modelURL, validation: .disabled)
print(report.classLabels, report.trainingAccuracy ?? 0)   // maxEnt, the default: 6 examples are enough

// Or straight from a CSV file (30 rows), with BERT and 20 % held out to measure accuracy:
let fromCSV = try await trainer.train(
    csvAt: URL(fileURLWithPath: "/path/to/expenses.csv"),
    writingModelTo: modelURL,
    algorithm: .transferLearning(.bertEmbedding),
    validation: .holdOut(fraction: 0.2, seed: 7))
print(fromCSV.validationAccuracy ?? 0)
```

`.bertEmbedding` usa los recursos de embeddings contextuales del sistema operativo para el sistema de escritura del texto. Si todavía no están en el dispositivo, `train` lanza `embeddingAssetsUnavailable`; el sistema operativo los descarga bajo demanda (`NLContextualEmbedding(language:)?.requestAssets()` los solicita), así que ese primer entrenamiento necesita conexión de red. En el Mac en el que se probó, estaban los recursos para los alfabetos latino y cirílico y para CJK; los de árabe, devanagari y tailandés, no.

Elegir el algoritmo importa más que la cantidad de código. Cada algoritmo se entrenó con los 30 ejemplos de un conjunto de datos de gastos en español e inglés (10 por etiqueta, `validation: .disabled`) en macOS 26.7 (M1 Pro), y después se le pidió etiquetar 12 frases que no había visto. Un segundo entrenamiento de cada uno dio respuestas idénticas en el conjunto A.

| Algoritmo | Tiempo de entrenamiento | Conjunto A | Conjunto B | Total |
|---|---|---|---|---|
| `.maxEnt` (por defecto) | 0.04 s | 4 / 6 | 2 / 6 | 6 / 12 |
| `.crf` | 0.2 s | 5 / 6 | 3 / 6 | 8 / 12 |
| `.transferLearning(.staticEmbedding)` | 2.9 s | 4 / 6 | 5 / 6 | 9 / 12 |
| `.transferLearning(.bertEmbedding)` | 3.8 s | 6 / 6 | 5 / 6 | 11 / 12 |

- Conjunto A: «Pagué el taxi del hotel a la estación» (transport), «Billete de avión a Lima» (transport), «Cena de cumpleaños en un restaurante italiano» (food), «Factura del gas de enero» (housing), «Bus ticket to the airport» (transport), «Pizza and drinks with coworkers» (food).
- Conjunto B: «Taxi desde la estación de tren» (transport), «Vuelo en avión a Madrid» (transport), «Cena con la familia» (food), «Factura del gas» (housing), «Bus ticket downtown» (transport), «Pizza for lunch» (food).

Es un solo conjunto de datos pequeño y 12 frases, así que muestra una tendencia, no un ranking: con pocos ejemplos, la máxima entropía solo conoce las palabras exactas que vio, mientras que los embeddings mantienen el significado entre formulaciones distintas y entre el español y el inglés. `.maxEnt` se entrena al instante, así que mide con tus propios datos. El entrenamiento no se puede cancelar una vez iniciado.

```sh
$ tonamox ml train-text expenses.csv --out Expenses.mlmodel --algorithm bert --holdout 0.2 --seed 7
/absolute/path/to/Expenses.mlmodel
— 30 examples, 3 labels (food, housing, transport) in 4.63 s
  training accuracy   100.0 %
  validation accuracy 66.7 %
```

La CLI imprime en la salida estándar (stdout) solo la ruta absoluta del modelo; el resumen y el registro de entrenamiento de Create ML van a la salida de error (stderr).

{: .note }
> El entrenamiento es reproducible: los mismos ejemplos, en el mismo orden y con la misma semilla, reservan las mismas filas y dan el mismo modelo. Cuatro ejecuciones de `.maxEnt` con `--holdout 0.2 --seed 7` dieron todas una exactitud de validación del 16.7 %, y tres ejecuciones de BERT dieron todas un 66.7 %; las semillas 1, 2, 3 y 42 dieron 16.7 %, 66.7 %, 16.7 % y 50 % con `.maxEnt`. Seis ejemplos reservados son muy pocos para juzgar un modelo: la semilla por sí sola mueve la puntuación 50 puntos.

### 3. Distribuir
{: id="3-ship" }

- **Inclúyelo en el bundle:** añade `Expenses.mlmodel` al target de tu app en Xcode. Xcode lo compila como `Expenses.mlmodelc` dentro del bundle.
- **Descárgalo:** guarda el `.mlmodel` en cualquier lugar y pasa su URL; la herramienta lo compila una vez y guarda el resultado en caché.
- **Entrena en la app:** llama a `TextClassifierTrainer` en el dispositivo del usuario (un dispositivo macOS, iOS o visionOS) para aprender sus propias categorías.

### 4. Clasificar
{: id="4-classify" }

```swift
import Foundation
import TonamoxCore

guard let bundled = Bundle.main.url(forResource: "Expenses", withExtension: "mlmodelc") else { return }
let expenses = TextClassifierTool(modelAt: bundled)
let result = try await expenses.classify("Pagué el taxi del hotel a la estación", maxHypotheses: 3)
print(result.label ?? "none")   // transport
for hypothesis in result.ranked() {
    print(hypothesis.label, hypothesis.probability)
}
print(try await expenses.labels())   // ["food", "housing", "transport"]
```

```sh
$ tonamox ml classify-text Expenses.mlmodel "Pagué el taxi del hotel a la estación"
label  transport
1.00  transport
0.00  housing
0.00  food
$ tonamox ml coreml-predict Expenses.mlmodel "text=Billete de avión a Lima"
label  "transport"
```

---

## Fundamentar un LLM local con la salida de las herramientas
{: id="grounding-a-local-llm-with-tool-output" }

Las herramientas son baratas y exactas; un modelo local pequeño es bueno redactando. Deja que las herramientas extraigan los datos y dale al modelo solo esos.

```swift
import Foundation
import TonamoxCore

let receiptData = try Data(contentsOf: URL(fileURLWithPath: "/path/to/receipt.jpg"))
let lines = try VisionOCRTool().recognizeLines(inImageData: receiptData)
let receiptText = lines.filter { $0.confidence > 0.5 }.map(\.text).joined(separator: "\n")

let expenses = TextClassifierTool(modelAt: URL(fileURLWithPath: "/path/to/Expenses.mlmodel"))
let category = try await expenses.classify(receiptText).label ?? "unknown"
let language = NLLanguageIdentificationTool().identify(receiptText).dominantLanguage ?? "en"

let llm = try await Tonamox.text()   // downloads the default model on first use
let answer = try await llm.chat(
    "Receipt (category: \(category)):\n\(receiptText)\n\nWhat was the merchant and the total?",
    systemPrompt: "Answer only from the receipt text, in the language with code \(language).")
print(answer)
```

---

## Pruébalo
{: id="try-it" }

- **CLI:** `tonamox ml help` muestra todos los subcomandos; consulta [CLI]({{ '/guide/cli' | relative_url }}).
- **App de ejemplo:** la pestaña **ML** de `TonamoxExample` muestra las herramientas por categoría con su disponibilidad, analiza texto, imágenes (con los recuadros dibujados sobre la imagen) y archivos de audio, y en macOS entrena el clasificador de gastos anterior y clasifica lo que escribes.

<img src="{{ '/media/screenshots/example-on-device-ml.png' | relative_url }}" alt="Pantalla On-device ML de TonamoxExample con la lista de herramientas de Apple Vision: el OCR y el lector de documentos están disponibles; la clasificación de imágenes, el lector de códigos de barras y la detección de rostros aparecen como no disponibles en el simulador" width="280">

La pestaña **ML** en el simulador, donde algunas herramientas de Vision no están disponibles.
