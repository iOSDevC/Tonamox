---
layout: docs
title: 设备端机器学习工具
description: "将Vision、NaturalLanguage、SoundAnalysis、Core ML和Create ML封装为带类型、可检查可用性的工具：在设备端对图像分类、读取条形码、检测人脸、进行OCR、识别语言、查找实体、为情感打分、对声音分类、运行你自己的Core ML模型，以及训练文本分类器。"
lang: zh-Hans
source_rev: 2f5608686b45efe1d9266b229937a1796209fde7
source_hash: 998eeda948c68b36
source_date: "2026-12-23"
search_exclude: true
---

# 设备端机器学习工具
{: .no_toc id="on-device-ml-tools" }

Tonamox不只是LLM。`TonamoxCore`将Apple的机器学习框架封装为**系统工具**：带类型的Swift API，在设备端运行，并且**不增加任何软件包依赖项**。分析工具使用操作系统自带的模型，因此无需下载，可离线工作。例外情况是自定义模型工具和BERT迁移学习。`CoreMLModelTool`、`TextClassifierTool`和`CoreMLTextEmbeddingTool`运行由你随App发布、训练或导入的模型（关于multilingual-e5-small嵌入模型包，请参阅[文档RAG]({{ '/guide/rag' | relative_url }}#the-model-bundle)）。`TextClassifierTrainer`中的BERT迁移学习使用操作系统的嵌入，首次用于某种文字系统（script）时可能需要下载。你可以让本地小模型继续负责推理，由这些工具完成感知工作（读取文本、查找条形码、检测语言），也可以单独使用它们。

## 本页目录
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## 工具
{: id="the-tools" }

| 工具 | id | 框架 | 提供的内容 |
|---|---|---|---|
| `VisionOCRTool` | `system.vision.ocr` | Vision | 文本，或带有框和置信度的文本行 |
| `VisionDocumentTool` | `system.vision.document` | Vision + Data Detection | 文档中的段落、表格，以及金额、日期和联系信息（iOS 26、macOS 26） |
| `VisionImageClassificationTool` | `system.vision.classify` | Vision | 来自约1,300个标签的分类体系的标签（`zebra`、`document`、`beach`……） |
| `VisionBarcodeTool` | `system.vision.barcodes` | Vision | QR、EAN、UPC、Code 128、PDF417、Aztec、Data Matrix……（24种码制） |
| `VisionFaceDetectionTool` | `system.vision.faces` | Vision | 人脸框和头部姿态。仅检测，绝不识别身份 |
| `NLLanguageIdentificationTool` | `system.nl.language` | NaturalLanguage | 主要语言及各语言的概率 |
| `NLEntityRecognitionTool` | `system.nl.entities` | NaturalLanguage | 人名、地名和组织名及其范围 |
| `NLSentimentTool` | `system.nl.sentiment` | NaturalLanguage | -1到1的分数 |
| `NLEmbeddingTool` | `system.nl.embedding` | NaturalLanguage | 句子向量和语义距离 |
| `SoundClassificationTool` | `system.audio.sounds` | SoundAnalysis | 音频文件中的303种日常声音（说话声、音乐、狗叫声、警报声……） |
| `CoreMLModelTool` | `coreml.<file name>` | Core ML | 描述并运行你随App发布或下载的Core ML模型 |
| `TextClassifierTool` | `coreml.text-classifier.<file name>` | NaturalLanguage + Core ML | Create ML文本分类器给出的标签及概率 |
| `CoreMLTextEmbeddingTool` | `coreml.text-embedding.<bundle name>` | Core ML | 由multilingual-e5-small等嵌入模型包生成的句子向量（[文档RAG]({{ '/guide/rag' | relative_url }}#embedding-providers)） |
| `TextClassifierTrainer` | `training.text-classifier` | Create ML | 使用带标签的示例在设备端训练文本分类器 |

每个工具都遵循相同的约定：

- `availability()`从不抛出错误。它返回`.available`或`.unavailable(reason:)`，因此无法在当前环境中运行的工具（模拟器、缺少语言模型、缺少文件）会说明**原因**。执行方法不会替你检查可用性：请先自行调用该方法。
- 输入有误（无法解码的图像、无法读取的音频文件、缺失的模型）时，会抛出该工具自己的`ToolError`。“未找到任何内容”是空结果，而不是错误。
- 结果是`Sendable`值类型。
- 图像工具接受`CGImage`或已编码的`Data`。`Data`重载会遵循EXIF方向，因此相机照片会按正立方向进行分析。唯一的例外是较旧的`VisionOCRTool.recognizeText(inImageData:)`，它读取原始像素画面；对于相机照片，请使用`recognizeLines(inImageData:)`。

---

## 查找可在此设备上运行的工具
{: id="discover-what-runs-on-this-device" }

`SystemToolRegistry.all`按类别分组列出所有无需配置的工具。`CoreMLModelTool`、`TextClassifierTool`和`CoreMLTextEmbeddingTool`不在其中：它们各自封装一个模型文件或模型包，因此需要使用其URL来创建。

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

CLI：`tonamox tools`会打印同样的列表，并附上每个工具的可用性。

### 平台
{: id="platforms" }

该软件包面向iOS 18+、macOS 15+和visionOS 2+，每个工具都能在这三个平台上编译。不同之处在于能否**运行**：

| 工具 | macOS | iOS / visionOS设备 | iOS / visionOS模拟器 |
|---|---|---|---|
| OCR、语言、实体、情感、嵌入 | ✓ | ✓ | ✓ |
| 图像分类、条形码、人脸 | ✓ | ✓ | 报告为不可用 |
| 声音分类 | ✓ | ✓ | ✓ |
| `CoreMLModelTool`、`TextClassifierTool` | ✓ | ✓ | 取决于模型（见下文） |
| `CoreMLTextEmbeddingTool`（e5模型包） | ✓ | 尚未运行 | 尚未运行 |
| `VisionDocumentTool` | macOS 26+（测试套件） | 尚未运行；在iOS 26之前报告为不可用 | 尚未运行 |
| `TextClassifierTrainer` | ✓ | ✓ | 报告为不可用（模拟器SDK中没有Create ML） |

{: .note }
> 每个工具都在macOS 26（M1 Pro）上运行过。在iOS 26.5模拟器上，OCR可以工作，而Vision的分类、条形码和人脸请求无法创建其推理上下文（条形码甚至可能返回空结果而不报错），因此这三个工具在`targetEnvironment(simulator)`下报告`.unavailable`。在iOS 18.6和26.5模拟器中，语言、实体、情感、嵌入和声音都运行过，最大熵和CRF文本分类器以及一个表格回归模型也运行过。依赖Vision特征指纹（feature print）的模型（Create ML图像分类器）或依赖BERT嵌入的模型在那里运行失败：`CoreMLModelTool`会抛出错误，`TextClassifierTool`会抛出`predictionFailed`。没有任何工具在iPhone或Vision Pro上运行过。运行工具之前，请调用`availability()`。

---

## Vision
{: id="vision" }

### 图像分类
{: id="image-classification" }

使用Vision的内置分类器为图像内容添加标签。结果按置信度排序，并按阈值筛选。标签具有层级关系，因此斑马的照片会返回分数相同的`animal`、`mammal`、`ungulates`和`zebra`。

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

### 条形码和二维码
{: id="barcodes-and-qr-codes" }

默认读取所有受支持的码制，也可以只读取你传入的码制。码制为Vision的原始值（`VNBarcodeSymbology.qr.rawValue`为`"VNBarcodeSymbologyQR"`）；传入未知值时会抛出`ToolError.unsupportedSymbology`，而不是在Vision内部失败。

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

### 人脸检测
{: id="face-detection" }

查找人脸并估算头部姿态（翻滚角、偏航角和俯仰角，以弧度为单位；Vision无法估算时为`nil`）。它绝不会识别任何人的身份，也不会认出任何人。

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

### 文本行（OCR）
{: id="text-lines-ocr" }

`recognizeText`返回全部文本。`recognizeLines`为每一行返回一个条目，附带其置信度和框；如需高亮显示文本、舍弃置信度低的行，或将收据的各栏分开，就需要这些信息。不提供`languages`时，Vision会自行检测语言，因此也能读取日语或中文文本；如果知道是哪些语言，请将其传入，因为对于较短的文本，检测可能会猜错。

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

### 文档（iOS 26、macOS 26）
{: id="documents-ios-26-macos-26" }

`VisionDocumentTool`运行Vision的`RecognizeDocumentsRequest`。它返回页面的结构，而不只是各行文本，并将文本交给Data Detection处理，因此收据的总额会以`Decimal`形式给出并附带货币，日期则以`Date`形式给出。返回的`Document`包含以下字段：

- `text`，即Vision的转写文本：段落之间以换行符分隔，同一段落的各行以空格连接。
- `title`和`paragraphs`，每个段落附带其框。
- `lines`，即识别出的各行及其框，类型为`VisionOCRTool`所用的`RecognizedLine`。
- `tables`，包含每个单元格的文本、行范围和列范围以及框。`textRows`只给出表格内容。
- `detections`：金额、日期、电子邮件地址、电话号码、邮寄地址、链接、航班号、快递单号、付款标识符和计量值，每项都附带匹配的文本及其框。`amounts`只保留金额。如果匹配项位于转写文本的末尾（通常是收据的总额），Vision不会给出其文本范围，因此该匹配项的文本是其框内识别出的词语。

在iOS 26 / macOS 26之前，`availability()`会报告该工具不可用，读取方法也不存在，因此请使用`#available`限制调用，并以`VisionOCRTool`作为后备方案。`languages`的用法与`VisionOCRTool`中相同。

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

当Vision抛出其神经网络引擎（Neural Engine）错误（`e5rtError(...)`，域为`TextRecognition.CRImageReaderError`）时，`VisionOCRTool`和`VisionDocumentTool`会在0.5秒后使用新的请求重试一次读取。任何其他错误都会立即抛出，第二次失败会原样抛出，已取消的任务不会重试。在一台Mac上，该错误出现在进程首次编译模型（耗时较长）之后，此后至少40秒内，同一进程中的每次精确（accurate）读取都会失败，因此重试无法从这种情况中恢复；新的进程则可以。

`tonamox ml document <image> [--lang es-ES]...`会先打印标题，然后为每个段落、表格和检测到的值各打印一行及其框。表格的各行以单元格文本的形式列在表格之后，不带框。

Data Detection决定哪些文本片段是金额或日期。它不决定哪个金额是总额，因此App仍需自行选出正确的金额，例如根据同一行上的标签。它只在macOS 26上针对测试套件渲染的图像运行过，尚未在真实收据的照片上或在iOS上运行过。

### 绘制Vision的框
{: id="drawing-vision-boxes" }

所有框都归一化到0…1，原点位于**左下角**（Vision的约定）。在SwiftUI或UIKit中绘制时，请翻转y轴。使用`Data`重载时，框对应的是按显示方向摆正后的图像。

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

## 语言
{: id="language" }

这些工具接受`String`，并且是同步的。语言代码为NaturalLanguage的原始值（`es`、`en`、`zh-Hans`），而不是`en-US`之类的地区标签。

### 语言识别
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

### 命名实体
{: id="named-entities" }

人名、地名和组织名，由多个词组成的名称会合并在一起（“Tim Cook”）。每个实体都带有其UTF-16 `NSRange`，可直接用于`NSAttributedString`或`Range(_:in:)`。名称模型支持en、es、fr、de、it和pt；其他语言会返回空列表。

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

召回率并不完美：在上面的两个句子中，该框架漏掉了“Telefónica”和“Apple Park”。请将实体视为提示，而不是完整的列表。

### 情感
{: id="sentiment" }

从-1（负面）到1（正面）的分数，为各段落的平均值。没有情感模型的语言会返回`nil`，而不是虚假的0（只有en、es、fr、de、it和pt有情感模型）。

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
> 中性文本的分数并不是0，而且偏移量因语言而异。分数以0.2为一级。二十个中性句子（“The train leaves from platform four.”及其译文）的分数，英语为-0.6到-0.4，西班牙语和葡萄牙语为-0.8到-0.2，德语和意大利语为-0.2到0.2，法语为0.2到0.4。明确的赞扬得分为1.0。请只在同一种语言内比较分数，并且只将接近-1或1的值视为明确的负面或正面。

### 句子相似度
{: id="sentence-similarity" }

`NLEmbeddingTool`给出句子向量和余弦距离（0 = 含义相同，最大为2）。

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

## 音频
{: id="audio" }

### 声音分类
{: id="sound-classification" }

对音频文件运行SoundAnalysis的内置分类器（303个标签），窗口长度为3秒，重叠50%。短于3秒的文件会作为一个与其自身等长的窗口进行分析；短于0.5秒（分类器的最小值）时，`classify`会抛出`ToolError.audioTooShort`。`.peak`回答“文件中是否有任何地方出现这种声音？”；`.mean`回答“这种声音在文件中占多大比例？”。取消发起调用的任务会取消分析。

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

## 使用你自己的Core ML模型
{: id="bring-your-own-core-ml-model" }

`CoreMLModelTool`可描述并运行大多数Core ML模型：你使用Create ML训练的、使用`coremltools`转换的，或在运行时下载的模型。它接受`.mlmodel`和`.mlpackage`（只编译一次，并缓存在`Caches/AuraLocal/CompiledModels`下），或已编译的`.mlmodelc`，例如Xcode放入App包中的那个。

输入和输出为`Sendable`枚举`CoreMLModelTool.FeatureValue`：`.string`、`.int`、`.double`、`.doubles`（数量匹配时采用输入的形状）/ `.multiArray`（保留你传入的形状），这两者都会转换为输入的元素类型；此外还有`.image(CGImage)`（缩放到输入的尺寸）、`.dictionary`和`.strings`。也可以使用字符串、数字和`[Double]`字面量。不支持：字符串以外的序列输入（例如`Int64`序列），它们会抛出`incompatibleInput`；以及有状态的模型，因为没有用于传入`MLState`的API。在下面的示例中，`FlatPrice.mlmodel`是一个简单的Create ML线性回归模型，包含`Double`输入`area_m2`、`Int`输入`rooms`和`Double`输出`price`。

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

对于分类器，`classify`会返回排在首位的标签以及每个标签的概率。图像输入接受`CGImage`；如有需要，可以选择计算单元（默认为`.all`）。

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

备注：

- 模型加载、预测和编译缓存的文件操作在一个私有actor内进行，该actor使用自己的串行队列，因此工具实例可以安全地共享，并使阻塞性工作不占用Swift的协作式线程池。
- 工具实例会保留它最先编译的模型。替换文件之后，请创建新的实例；缓存键包含文件的大小和修改日期，因此会重新编译。
- 加载失败后，`availability()`会一直报告该失败，直到模型文件发生变化，之后重新报告`.available`。
- `compiledModelURL()`可将已编译的`.mlmodelc`提供给其他框架，`unload()`则会释放内存，直到下一次调用。
- Create ML文本分类器只提供`label`输出。如需获取其概率，请使用`TextClassifierTool`。

---

## 训练 → 随App发布 → 分类（Create ML）
{: id="train--ship--classify-create-ml" }

`TextClassifierTrainer`使用带标签的示例训练文本分类器，并写入一个`.mlmodel`。`TextClassifierTool`负责运行它。两者都在设备端运行：示例从不离开本机。

### 1. 收集示例
{: id="1-collect-examples" }

可以使用带标题行的CSV，或在代码中构建的`[TextClassifierTrainer.Example]`。至少需要两个标签；文本或标签为空的行会被跳过。在macOS 26.7上，迁移学习（`.staticEmbedding`、`.elmoEmbedding`、`.bertEmbedding`）至少需要10个示例：只有9个或更少时，`train`会抛出`notEnoughData`。`.maxEnt`和`.crf`使用6个示例即可完成训练。

```csv
text,label
"Almuerzo en el restaurante del centro",food
"Taxi al aeropuerto",transport
"Monthly rent payment",housing
```

### 2. 训练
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

`.bertEmbedding`使用操作系统中与文本的文字系统对应的上下文嵌入资源。如果设备上还没有这些资源，`train`会抛出`embeddingAssetsUnavailable`；操作系统会按需下载它们（`NLContextualEmbedding(language:)?.requestAssets()`会请求这些资源），因此首次训练需要网络连接。在测试所用的Mac上，拉丁文、西里尔文和CJK资源已存在；阿拉伯文、天城文和泰文资源则不存在。

选择哪种算法比代码量更重要。每种算法都在macOS 26.7（M1 Pro）上使用一个西班牙语/英语支出数据集的全部30个示例进行训练（每个标签10个，`validation: .disabled`），然后为12个未见过的短语添加标签。每种算法的第二次训练在A组上给出了完全相同的答案。

| 算法 | 训练时间 | A组 | B组 | 总计 |
|---|---|---|---|---|
| `.maxEnt`（默认） | 0.04秒 | 4 / 6 | 2 / 6 | 6 / 12 |
| `.crf` | 0.2秒 | 5 / 6 | 3 / 6 | 8 / 12 |
| `.transferLearning(.staticEmbedding)` | 2.9秒 | 4 / 6 | 5 / 6 | 9 / 12 |
| `.transferLearning(.bertEmbedding)` | 3.8秒 | 6 / 6 | 5 / 6 | 11 / 12 |

- A组：“Pagué el taxi del hotel a la estación”（transport）、“Billete de avión a Lima”（transport）、“Cena de cumpleaños en un restaurante italiano”（food）、“Factura del gas de enero”（housing）、“Bus ticket to the airport”（transport）、“Pizza and drinks with coworkers”（food）。
- B组：“Taxi desde la estación de tren”（transport）、“Vuelo en avión a Madrid”（transport）、“Cena con la familia”（food）、“Factura del gas”（housing）、“Bus ticket downtown”（transport）、“Pizza for lunch”（food）。

这只是一个小型数据集和12个短语，因此只能显示趋势，不能作为排名：示例很少时，最大熵只认识它见过的确切词语，而嵌入能够在不同措辞之间以及西班牙语与英语之间保留含义。`.maxEnt`的训练瞬间即可完成，因此请使用你自己的数据进行衡量。训练一旦开始便无法取消。

```sh
$ tonamox ml train-text expenses.csv --out Expenses.mlmodel --algorithm bert --holdout 0.2 --seed 7
/absolute/path/to/Expenses.mlmodel
— 30 examples, 3 labels (food, housing, transport) in 4.63 s
  training accuracy   100.0 %
  validation accuracy 66.7 %
```

CLI只将模型的绝对路径打印到stdout；摘要和Create ML的训练日志写入stderr。

{: .note }
> 训练可复现：相同的示例，以相同的顺序和相同的种子，会留出相同的行，并得到相同的模型。四次使用`--holdout 0.2 --seed 7`的`.maxEnt`运行都报告16.7%的验证准确率，三次BERT运行都报告66.7%；使用`.maxEnt`时，种子1、2、3和42分别得到16.7%、66.7%、16.7%和50%。六个留出的示例太少，不足以评判模型：仅种子就会使分数变动50个百分点。

### 3. 随App发布
{: id="3-ship" }

- **放入App包**：将`Expenses.mlmodel`添加到你的Xcode App target。Xcode会将其编译为包内的`Expenses.mlmodelc`。
- **下载**：将`.mlmodel`保存在任意位置并传入其URL；工具会编译一次，并缓存结果。
- **在App中训练**：在用户的设备上（macOS、iOS或visionOS设备）调用`TextClassifierTrainer`，以学习用户自己的类别。

### 4. 分类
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

## 让本地LLM以工具输出为依据
{: id="grounding-a-local-llm-with-tool-output" }

这些工具开销低且结果精确；本地小模型则擅长措辞。请让工具提取事实，并且只将这些事实提供给模型。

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

## 试一试
{: id="try-it" }

- **CLI**：`tonamox ml help`会列出所有子命令；请参阅[CLI]({{ '/guide/cli' | relative_url }})。
- **示例App**：`TonamoxExample`中的“**ML**”标签页按类别列出工具及其可用性，分析文本、图像（在图片上绘制框）和音频文件，并在macOS上训练上述支出分类器，对你输入的内容进行分类。

<img src="{{ '/media/screenshots/example-on-device-ml.png' | relative_url }}" alt="TonamoxExample的On-device ML界面，列出Apple Vision工具：OCR和文档读取器可用，图像分类、条形码读取器和人脸检测标为在模拟器中不可用" width="280">

模拟器中的“**ML**”标签页，其中部分Vision工具不可用。
