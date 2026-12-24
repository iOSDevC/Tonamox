---
layout: docs
title: 온디바이스 ML 도구
description: "Vision, NaturalLanguage, SoundAnalysis, Core ML, Create ML을 타입이 지정되고 사용 가능 여부를 확인하는 도구로 제공합니다. 이미지 분류, 바코드 읽기, 얼굴 감지, OCR, 언어 식별, 개체명 찾기, 감정 점수 계산, 소리 분류, 직접 준비한 Core ML 모델 실행, 기기에서의 텍스트 분류기 학습을 다룹니다."
lang: ko
source_rev: 2f5608686b45efe1d9266b229937a1796209fde7
source_hash: 998eeda948c68b36
source_date: "2026-12-23"
search_exclude: true
---

# 온디바이스 ML 도구
{: .no_toc id="on-device-ml-tools" }

Tonamox는 LLM만을 위한 것이 아닙니다. `TonamoxCore` 모듈은 Apple의 머신러닝 프레임워크를 **시스템 도구**로 감쌉니다. 기기에서 실행되고 **패키지 의존성을 추가하지 않는**, 타입이 지정된 Swift API입니다. 분석 도구는 OS에 포함된 모델을 사용하므로 다운로드가 필요 없고 오프라인에서 작동합니다. 예외는 직접 준비한 모델을 사용하는 도구와 BERT 전이 학습입니다. `CoreMLModelTool`, `TextClassifierTool`, `CoreMLTextEmbeddingTool`은 앱에 포함하거나 학습시키거나 가져온 모델을 실행합니다(multilingual-e5-small 임베딩 번들은 [문서 RAG]({{ '/guide/rag' | relative_url }}#the-model-bundle) 페이지 참고). `TextClassifierTrainer`의 BERT 전이 학습은 OS의 임베딩을 사용하며, 특정 문자 체계를 처음 사용할 때 임베딩을 다운로드해야 할 수 있습니다. 소형 로컬 모델이 추론(reasoning)을 맡고 이 도구들이 인식 작업(텍스트 읽기, 바코드 찾기, 언어 감지)을 맡게 할 수도 있고, 도구만 따로 사용할 수도 있습니다.

## 목차
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## 도구
{: id="the-tools" }

| 도구 | id | 프레임워크 | 제공하는 내용 |
|---|---|---|---|
| `VisionOCRTool` | `system.vision.ocr` | Vision | 텍스트, 또는 상자와 신뢰도가 있는 텍스트 줄 |
| `VisionDocumentTool` | `system.vision.document` | Vision + Data Detection | 문서의 문단, 표, 그리고 금액, 날짜, 연락처(iOS 26, macOS 26) |
| `VisionImageClassificationTool` | `system.vision.classify` | Vision | 레이블이 ~1,300개인 분류 체계의 레이블(`zebra`, `document`, `beach`…) |
| `VisionBarcodeTool` | `system.vision.barcodes` | Vision | QR, EAN, UPC, Code 128, PDF417, Aztec, Data Matrix…(심볼로지(symbology) 24개) |
| `VisionFaceDetectionTool` | `system.vision.faces` | Vision | 얼굴 상자와 머리 자세. 감지만 하며 신원은 절대 식별하지 않음 |
| `NLLanguageIdentificationTool` | `system.nl.language` | NaturalLanguage | 주요 언어와 확률 |
| `NLEntityRecognitionTool` | `system.nl.entities` | NaturalLanguage | 사람, 장소, 조직과 각각의 범위 |
| `NLSentimentTool` | `system.nl.sentiment` | NaturalLanguage | -1부터 1까지의 점수 |
| `NLEmbeddingTool` | `system.nl.embedding` | NaturalLanguage | 문장 벡터와 의미상의 거리 |
| `SoundClassificationTool` | `system.audio.sounds` | SoundAnalysis | 오디오 파일에 있는 일상적인 소리 303가지(말소리, 음악, 개 짖는 소리, 사이렌…) |
| `CoreMLModelTool` | `coreml.<file name>` | Core ML | 앱에 포함하거나 다운로드한 Core ML 모델의 정보 확인 및 실행 |
| `TextClassifierTool` | `coreml.text-classifier.<file name>` | NaturalLanguage + Core ML | Create ML 텍스트 분류기의 레이블과 확률 |
| `CoreMLTextEmbeddingTool` | `coreml.text-embedding.<bundle name>` | Core ML | multilingual-e5-small 같은 임베딩 번들의 문장 벡터([문서 RAG]({{ '/guide/rag' | relative_url }}#embedding-providers)) |
| `TextClassifierTrainer` | `training.text-classifier` | Create ML | 레이블이 지정된 예시로 기기에서 텍스트 분류기 학습 |

모든 도구는 같은 규약을 따릅니다.

- `availability()` 메서드는 절대 오류를 발생시키지 않습니다. `.available` 또는 `.unavailable(reason:)` 값을 반환하므로, 이 환경에서 실행할 수 없는 도구(시뮬레이터, 언어 모델 없음, 파일 없음)는 **이유**를 알려 줍니다. 실행 메서드가 사용 가능 여부를 대신 확인해 주지 않으므로, 이 메서드를 먼저 호출하십시오.
- 잘못된 입력(디코딩할 수 없는 이미지, 읽을 수 없는 오디오 파일, 없는 모델)이 있으면 도구 자체의 `ToolError` 오류를 발생시킵니다. ‘아무것도 찾지 못함’은 오류가 아니라 빈 결과입니다.
- 결과는 `Sendable` 값 타입입니다.
- 이미지 도구는 `CGImage` 또는 인코딩된 `Data` 값을 받습니다. `Data` 오버로드는 EXIF 방향을 따르므로 카메라 사진은 똑바로 세워진 상태로 분석됩니다. 유일한 예외는 이전부터 있던 `VisionOCRTool.recognizeText(inImageData:)` 메서드이며, 이 메서드는 원본 픽셀 프레임을 읽습니다. 카메라 사진에는 `recognizeLines(inImageData:)` 메서드를 사용하십시오.

---

## 이 기기에서 실행할 수 있는 도구 찾기
{: id="discover-what-runs-on-this-device" }

`SystemToolRegistry.all` 속성은 설정이 필요 없는 모든 도구를 카테고리별로 묶어 나열합니다. `CoreMLModelTool`, `TextClassifierTool`, `CoreMLTextEmbeddingTool`은 여기에 없습니다. 각각 모델 파일이나 번들 하나를 감싸는 도구이므로 해당 URL로 직접 만듭니다.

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

CLI: `tonamox tools` 명령어는 각 도구의 사용 가능 여부와 함께 같은 목록을 출력합니다.

### 플랫폼
{: id="platforms" }

이 패키지는 iOS 18+, macOS 15+, visionOS 2+를 지원하며, 모든 도구는 세 플랫폼에서 모두 컴파일됩니다. 다른 점은 **실행**할 수 있는지입니다.

| 도구 | macOS | iOS / visionOS 기기 | iOS / visionOS 시뮬레이터 |
|---|---|---|---|
| OCR, 언어, 개체명, 감정, 임베딩 | ✓ | ✓ | ✓ |
| 이미지 분류, 바코드, 얼굴 | ✓ | ✓ | 사용할 수 없음으로 보고 |
| 소리 분류 | ✓ | ✓ | ✓ |
| `CoreMLModelTool`, `TextClassifierTool` | ✓ | ✓ | 모델에 따라 다름(아래 참고) |
| `CoreMLTextEmbeddingTool`(e5 번들) | ✓ | 아직 실행하지 않음 | 아직 실행하지 않음 |
| `VisionDocumentTool` | macOS 26+(테스트 스위트) | 아직 실행하지 않음. iOS 26 이전에는 사용할 수 없음으로 보고 | 아직 실행하지 않음 |
| `TextClassifierTrainer` | ✓ | ✓ | 사용할 수 없음으로 보고(시뮬레이터 SDK에 Create ML 없음) |

{: .note }
> 모든 도구를 macOS 26(M1 Pro)에서 실행했습니다. iOS 26.5 시뮬레이터에서는 OCR이 작동하지만 Vision의 분류, 바코드, 얼굴 요청은 추론 컨텍스트를 만들지 못합니다(바코드는 오류 없이 빈 결과가 반환되기도 함). 그래서 이 세 도구는 `targetEnvironment(simulator)` 조건에서 `.unavailable` 값을 보고합니다. iOS 18.6 및 26.5 시뮬레이터에서는 언어, 개체명, 감정, 임베딩, 소리 도구가 실행되었고, 최대 엔트로피 및 CRF 텍스트 분류기와 표 형식 데이터 회귀 모델(tabular regressor)도 실행되었습니다. Vision의 feature print를 사용하는 모델(Create ML 이미지 분류기)이나 BERT 임베딩을 사용하는 모델은 시뮬레이터에서 실패했습니다. `CoreMLModelTool`은 오류를 발생시키고, `TextClassifierTool`은 `predictionFailed` 오류를 발생시킵니다. iPhone이나 Vision Pro에서는 아무것도 실행하지 않았습니다. 도구를 실행하기 전에 `availability()` 메서드를 호출하십시오.

---

## Vision
{: id="vision" }

### 이미지 분류
{: id="image-classification" }

Vision의 내장 분류기를 사용하여 이미지에 무엇이 있는지 레이블로 표시합니다. 결과는 신뢰도 순으로 정렬되고 기준값에 따라 걸러집니다. 레이블은 계층 구조를 이루므로, 얼룩말 사진은 `animal`, `mammal`, `ungulates`, `zebra`를 같은 점수로 반환합니다.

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

### 바코드 및 QR 코드
{: id="barcodes-and-qr-codes" }

기본적으로 지원되는 모든 심볼로지를 읽으며, 심볼로지를 전달하면 그것만 읽습니다. 심볼로지는 Vision의 원시 값이며(`VNBarcodeSymbology.qr.rawValue` 값은 `"VNBarcodeSymbologyQR"`), 알 수 없는 값을 전달하면 Vision 내부에서 실패하는 대신 `ToolError.unsupportedSymbology` 오류를 발생시킵니다.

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

### 얼굴 감지
{: id="face-detection" }

얼굴을 찾고 머리 자세(roll, yaw, pitch, 라디안 단위이며 Vision이 추정할 수 없으면 `nil`)를 추정합니다. 누구인지 식별하거나 인식하는 일은 절대 없습니다.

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

### 텍스트 줄(OCR)
{: id="text-lines-ocr" }

`recognizeText` 메서드는 전체 텍스트를 반환합니다. `recognizeLines` 메서드는 줄마다 신뢰도와 상자가 있는 항목을 하나씩 반환하며, 텍스트를 강조 표시하거나 신뢰도가 낮은 줄을 제외하거나 영수증의 열을 구분하려면 이 메서드가 필요합니다. `languages` 인수가 없으면 Vision이 언어를 스스로 감지하므로 일본어나 중국어 텍스트도 읽습니다. 짧은 텍스트에서는 잘못 감지할 수 있으므로, 언어를 알고 있으면 전달하십시오.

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

### 문서(iOS 26, macOS 26)
{: id="documents-ios-26-macos-26" }

`VisionDocumentTool`은 Vision의 `RecognizeDocumentsRequest` 요청을 실행합니다. 페이지의 줄뿐만 아니라 구조를 반환하고 텍스트를 Data Detection으로 처리하므로, 영수증의 합계는 통화가 있는 `Decimal` 값으로, 날짜는 `Date` 값으로 반환됩니다. 반환되는 `Document` 값에는 다음 필드가 있습니다.

- `text`: Vision이 읽은 전체 텍스트입니다. 문단은 줄바꿈으로 구분하고, 한 문단의 줄은 공백으로 연결합니다.
- `title` 및 `paragraphs`: 각 문단에는 상자가 있습니다.
- `lines`: 인식한 줄과 그 상자이며, `VisionOCRTool`이 사용하는 `RecognizedLine` 타입입니다.
- `tables`: 각 셀의 텍스트, 행 및 열 범위, 상자가 있습니다. `textRows` 속성은 격자만 제공합니다.
- `detections`: 금액, 날짜, 이메일 주소, 전화번호, 우편 주소, 링크, 항공편 번호, 운송장 번호, 결제 식별자, 단위가 있는 측정값이며, 각각 일치한 텍스트와 상자가 있습니다. `amounts` 속성은 금액만 남깁니다. Vision은 전체 텍스트의 끝에 있는 일치 항목(대개 영수증의 합계)에는 텍스트 범위를 제공하지 않으므로, 그러한 항목의 텍스트는 상자 안에서 인식한 단어들입니다.

iOS 26 / macOS 26 이전에는 `availability()` 메서드가 이 도구를 사용할 수 없다고 보고하고 읽기 메서드가 존재하지 않습니다. 따라서 `#available` 조건으로 호출을 감싸고, 그 외의 경우에는 `VisionOCRTool`로 대체하십시오. `languages` 인수는 `VisionOCRTool`에서와 같은 방식으로 작동합니다.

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

`VisionOCRTool`과 `VisionDocumentTool`은 Vision이 Neural Engine 오류(`e5rtError(...)`, 도메인 `TextRecognition.CRImageReaderError`)를 발생시키면 0.5초 후에 새 요청으로 읽기를 한 번 재시도합니다. 그 밖의 오류는 즉시 발생시키고, 두 번째 실패는 그대로 발생시키며, 취소된 작업은 재시도하지 않습니다. 한 Mac에서는 프로세스의 느린 첫 모델 컴파일 다음에 이 오류가 발생했는데, 같은 프로세스에서 그 이후에 수행한 모든 정확 모드(accurate) 읽기가 적어도 40초 동안 실패했습니다. 따라서 재시도로는 이 경우를 복구할 수 없으며, 새 프로세스에서는 복구됩니다.

`tonamox ml document <image> [--lang es-ES]...` 명령어는 제목을 출력한 다음, 문단, 표, 감지한 값마다 상자가 있는 줄을 하나씩 출력합니다. 표 다음에는 표의 행이 상자 없이 셀 텍스트로 이어집니다.

Data Detection은 어느 부분이 금액이나 날짜인지 결정합니다. 어느 금액이 합계인지는 결정하지 않으므로, 예를 들어 같은 줄에 있는 레이블을 보고 올바른 금액을 고르는 일은 여전히 앱이 해야 합니다. 지금까지는 macOS 26에서 테스트 스위트의 렌더링된 이미지로만 실행했으며, 실제 영수증 사진이나 iOS에서는 아직 실행하지 않았습니다.

### Vision 상자 그리기
{: id="drawing-vision-boxes" }

모든 상자는 원점이 **왼쪽 아래**인 0…1 범위로 정규화되어 있습니다(Vision의 규칙). SwiftUI나 UIKit에서 그리려면 y축을 뒤집으십시오. `Data` 오버로드를 사용하면 상자는 화면에 표시되는 똑바로 세워진 이미지를 기준으로 합니다.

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

## 언어
{: id="language" }

이 도구들은 `String` 값을 받으며 동기 방식으로 작동합니다. 언어 코드는 NaturalLanguage의 원시 값(`es`, `en`, `zh-Hans`)이며, `en-US` 같은 지역 태그가 아닙니다.

### 언어 식별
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

### 개체명
{: id="named-entities" }

사람, 장소, 조직을 찾으며, 여러 단어로 된 이름은 하나로 합칩니다(‘Tim Cook’). 각 개체명에는 `NSAttributedString` 또는 `Range(_:in:)`에 바로 사용할 수 있는 UTF-16 `NSRange` 값이 있습니다. 이름 모델은 en, es, fr, de, it, pt에 있으며, 다른 언어에서는 빈 목록을 반환합니다.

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

모든 개체명을 찾아내지는 못합니다. 위의 두 문장에서 프레임워크는 ‘Telefónica’와 ‘Apple Park’를 놓쳤습니다. 개체명은 완전한 목록이 아니라 단서로 취급하십시오.

### 감정
{: id="sentiment" }

-1(부정)부터 1(긍정)까지의 점수이며, 문단별 점수의 평균입니다. 감정 모델이 없는 언어(모델은 en, es, fr, de, it, pt에만 있음)에서는 가짜 0이 아니라 `nil` 값을 반환합니다.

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
> 중립적인 텍스트의 점수는 0이 아니며, 그 차이는 언어에 따라 다릅니다. 점수는 0.2 간격입니다. 중립적인 문장 20개(‘The train leaves from platform four.’ 및 그 번역문)의 점수는 영어에서는 -0.6부터 -0.4까지, 스페인어와 포르투갈어에서는 -0.8부터 -0.2까지, 독일어와 이탈리아어에서는 -0.2부터 0.2까지, 프랑스어에서는 0.2부터 0.4까지였습니다. 명확한 칭찬의 점수는 1.0이었습니다. 점수는 같은 언어 안에서만 비교하고, -1이나 1에 가까운 값만 명확한 부정이나 긍정으로 취급하십시오.

### 문장 유사도
{: id="sentence-similarity" }

`NLEmbeddingTool`은 문장 벡터와 코사인 거리(0 = 같은 의미, 최대 2)를 제공합니다.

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

## 오디오
{: id="audio" }

### 소리 분류
{: id="sound-classification" }

SoundAnalysis의 내장 분류기(레이블 303개)를 오디오 파일에 실행하며, 50 % 겹치는 3초 창 단위로 분석합니다. 3초보다 짧은 파일은 파일 자체의 길이와 같은 창 하나로 분석합니다. 분류기의 최소 길이인 0.5초보다 짧으면 `classify` 메서드는 `ToolError.audioTooShort` 오류를 발생시킵니다. `.peak` 값은 ‘이 소리가 어디에서든 나는가?’라는 질문에, `.mean` 값은 ‘파일에서 이 소리가 차지하는 비중은 얼마인가?’라는 질문에 답합니다. 호출하는 쪽의 작업을 취소하면 분석도 취소됩니다.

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

## 직접 준비한 Core ML 모델 사용
{: id="bring-your-own-core-ml-model" }

`CoreMLModelTool`은 대부분의 Core ML 모델의 정보를 알려 주고 그 모델을 실행합니다. Create ML로 학습시킨 모델, `coremltools`로 변환한 모델, 실행 중에 다운로드한 모델이 해당합니다. `.mlmodel` 및 `.mlpackage`(한 번 컴파일하여 `Caches/AuraLocal/CompiledModels` 아래에 캐시), 또는 Xcode가 앱 번들에 넣는 것처럼 이미 컴파일된 `.mlmodelc`를 받습니다.

입력과 출력은 `Sendable` 열거형인 `CoreMLModelTool.FeatureValue`입니다. `.string`, `.int`, `.double`, 둘 다 입력의 요소 타입으로 변환되는 `.doubles`(개수가 일치하면 입력의 형태를 따름) / `.multiArray`(전달한 형태를 유지함), `.image(CGImage)`(입력의 크기에 맞춰 조정됨), `.dictionary`, `.strings`가 있습니다. 문자열, 숫자, `[Double]` 리터럴도 사용할 수 있습니다. 지원하지 않는 것은 문자열이 아닌 시퀀스 입력(예: `Int64` 시퀀스)과 상태를 저장하는(stateful) 모델입니다. 전자는 `incompatibleInput` 오류를 발생시키며, 후자는 `MLState`를 전달하는 API가 없기 때문입니다. 아래 예제의 `FlatPrice.mlmodel`은 `Double` 입력 `area_m2`, `Int` 입력 `rooms`, `Double` 출력 `price`가 있는 연습용 Create ML 선형 회귀 모델입니다.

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

분류기의 경우 `classify` 메서드는 가장 확률이 높은 레이블과 레이블별 확률을 반환합니다. 이미지 입력은 `CGImage` 값을 받습니다. 필요하면 연산 장치(compute unit)를 선택하십시오(기본값은 `.all`).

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

참고 사항:

- 모델 로드, 예측, 컴파일 캐시의 파일 작업은 자체 직렬 큐에서 작동하는 비공개 액터(actor) 안에서 실행됩니다. 따라서 도구 인스턴스는 안전하게 공유할 수 있으며, 스레드를 막는 작업이 Swift의 협력적 스레드 풀(cooperative thread pool)에서 실행되지 않습니다.
- 도구 인스턴스는 처음 컴파일한 모델을 유지합니다. 파일을 교체한 후에는 새 인스턴스를 만드십시오. 캐시 키에 파일의 크기와 수정 날짜가 포함되므로 다시 컴파일됩니다.
- 로드에 실패한 후 `availability()` 메서드는 모델 파일이 변경될 때까지 실패를 보고하며, 변경된 후에는 다시 `.available` 값을 보고합니다.
- `compiledModelURL()` 메서드는 컴파일된 `.mlmodelc`를 다른 프레임워크에 전달하고, `unload()` 메서드는 다음 호출까지 메모리를 해제합니다.
- Create ML 텍스트 분류기는 `label` 출력만 제공합니다. 확률을 얻으려면 `TextClassifierTool`을 사용하십시오.

---

## 학습 → 배포 → 분류(Create ML)
{: id="train--ship--classify-create-ml" }

`TextClassifierTrainer`는 레이블이 지정된 예시로 텍스트 분류기를 학습시키고 `.mlmodel` 파일을 씁니다. `TextClassifierTool`은 이 모델을 실행합니다. 둘 다 온디바이스로 작동하며, 예시는 절대 컴퓨터를 벗어나지 않습니다.

### 1. 예시 수집
{: id="1-collect-examples" }

헤더 행이 있는 CSV 또는 코드로 만든 `[TextClassifierTrainer.Example]` 배열입니다. 레이블은 두 개 이상이어야 하며, 텍스트나 레이블이 비어 있는 행은 건너뜁니다. macOS 26.7에서 전이 학습(`.staticEmbedding`, `.elmoEmbedding`, `.bertEmbedding`)에는 예시가 10개 이상 필요했으며, 9개 이하이면 `train` 메서드가 `notEnoughData` 오류를 발생시킵니다. `.maxEnt` 및 `.crf`는 6개로 학습되었습니다.

```csv
text,label
"Almuerzo en el restaurante del centro",food
"Taxi al aeropuerto",transport
"Monthly rent payment",housing
```

### 2. 학습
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

`.bertEmbedding`은 텍스트의 문자 체계에 맞는 OS의 문맥 임베딩(contextual embedding) 에셋을 사용합니다. 에셋이 아직 기기에 없으면 `train` 메서드는 `embeddingAssetsUnavailable` 오류를 발생시킵니다. OS는 요청이 있을 때 에셋을 다운로드하므로(`NLContextualEmbedding(language:)?.requestAssets()` 호출로 요청) 첫 학습에는 네트워크 연결이 필요합니다. 테스트한 Mac에는 라틴 문자, 키릴 문자, CJK 에셋이 있었고 아랍 문자, 데바나가리 문자, 태국 문자 에셋은 없었습니다.

코드의 양보다 알고리즘 선택이 더 중요합니다. macOS 26.7(M1 Pro)에서 스페인어/영어 지출 데이터셋의 예시 30개 전체(레이블당 10개, `validation: .disabled`)로 각 알고리즘을 학습시킨 다음, 처음 보는 구절 12개에 레이블을 지정하게 했습니다. 각 알고리즘을 한 번 더 학습시켰을 때 세트 A의 답은 동일했습니다.

| 알고리즘 | 학습 시간 | 세트 A | 세트 B | 합계 |
|---|---|---|---|---|
| `.maxEnt`(기본값) | 0.04 s | 4 / 6 | 2 / 6 | 6 / 12 |
| `.crf` | 0.2 s | 5 / 6 | 3 / 6 | 8 / 12 |
| `.transferLearning(.staticEmbedding)` | 2.9 s | 4 / 6 | 5 / 6 | 9 / 12 |
| `.transferLearning(.bertEmbedding)` | 3.8 s | 6 / 6 | 5 / 6 | 11 / 12 |

- 세트 A: ‘Pagué el taxi del hotel a la estación’(transport), ‘Billete de avión a Lima’(transport), ‘Cena de cumpleaños en un restaurante italiano’(food), ‘Factura del gas de enero’(housing), ‘Bus ticket to the airport’(transport), ‘Pizza and drinks with coworkers’(food).
- 세트 B: ‘Taxi desde la estación de tren’(transport), ‘Vuelo en avión a Madrid’(transport), ‘Cena con la familia’(food), ‘Factura del gas’(housing), ‘Bus ticket downtown’(transport), ‘Pizza for lunch’(food).

작은 데이터셋 하나와 구절 12개로 얻은 결과이므로 순위가 아니라 경향을 보여 줍니다. 예시가 적으면 최대 엔트로피는 학습할 때 본 것과 정확히 같은 단어만 알지만, 임베딩은 표현이 달라도, 그리고 스페인어와 영어 사이에서도 의미를 전달합니다. `.maxEnt`는 즉시 학습되므로 직접 준비한 데이터로 측정하십시오. 시작한 학습은 취소할 수 없습니다.

```sh
$ tonamox ml train-text expenses.csv --out Expenses.mlmodel --algorithm bert --holdout 0.2 --seed 7
/absolute/path/to/Expenses.mlmodel
— 30 examples, 3 labels (food, housing, transport) in 4.63 s
  training accuracy   100.0 %
  validation accuracy 66.7 %
```

CLI는 stdout에 모델의 절대 경로만 출력합니다. 요약과 Create ML의 학습 로그는 stderr로 출력됩니다.

{: .note }
> 학습은 재현할 수 있습니다. 같은 예시를 같은 순서와 같은 시드로 학습시키면 같은 행을 검증용으로 떼어 두고 같은 모델을 만듭니다. `--holdout 0.2 --seed 7` 옵션을 사용한 `.maxEnt` 실행 4회는 모두 검증 정확도 16.7 %를 보고했고, BERT 실행 3회는 모두 66.7 %를 보고했습니다. 시드 1, 2, 3, 42는 `.maxEnt`에서 16.7 %, 66.7 %, 16.7 %, 50 %였습니다. 검증용으로 떼어 둔 예시 6개는 모델을 판단하기에 너무 적습니다. 시드만 바꿔도 점수가 50포인트 달라집니다.

### 3. 배포
{: id="3-ship" }

- **번들에 포함:** `Expenses.mlmodel` 파일을 Xcode의 앱 타깃에 추가하십시오. Xcode가 이 파일을 번들 안의 `Expenses.mlmodelc`로 컴파일합니다.
- **다운로드:** `.mlmodel` 파일을 원하는 위치에 저장하고 URL을 전달하십시오. 도구가 한 번 컴파일하고 결과를 캐시합니다.
- **앱에서 학습:** 사용자의 기기(macOS, iOS 또는 visionOS 기기)에서 `TextClassifierTrainer`를 호출하여 사용자 자신의 카테고리를 학습시키십시오.

### 4. 분류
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

## 도구의 출력을 로컬 LLM의 근거로 사용
{: id="grounding-a-local-llm-with-tool-output" }

도구는 비용이 적게 들고 정확하며, 소형 로컬 모델은 문장을 잘 표현합니다. 도구가 사실을 추출하게 하고, 모델에는 그 사실만 제공하십시오.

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

## 사용해 보기
{: id="try-it" }

- **CLI:** `tonamox ml help` 명령어는 모든 하위 명령어를 나열합니다. [CLI]({{ '/guide/cli' | relative_url }}) 페이지를 참고하십시오.
- **예제 앱:** `TonamoxExample`의 **ML** 탭은 도구를 카테고리별로 사용 가능 여부와 함께 나열하고, 텍스트, 이미지(사진 위에 상자를 그림), 오디오 파일을 분석합니다. macOS에서는 위의 지출 분류기를 학습시키고 입력한 내용을 분류합니다.

<img src="{{ '/media/screenshots/example-on-device-ml.png' | relative_url }}" alt="Apple Vision 도구를 나열한 TonamoxExample의 On-device ML 화면. OCR과 문서 읽기 도구는 사용할 수 있고, 이미지 분류, 바코드 읽기, 얼굴 감지는 시뮬레이터에서 사용할 수 없음으로 표시되어 있음" width="280">

시뮬레이터에서 실행한 **ML** 탭입니다. 일부 Vision 도구를 사용할 수 없습니다.
