---
layout: docs
title: 문서 RAG
description: "TonamoxDocs를 사용하여 PDF, Word 문서, 이미지를 로컬에서 색인하고 자연어로 질문하는 방법입니다."
lang: ko
source_rev: 30a61ba9b5a6aecdbfe5722d366e34dc0b05b5a2
source_hash: 896f3563cd6266d5
source_date: "2026-12-23"
search_exclude: true
---

# 문서 RAG
{: .no_toc id="document-rag" }

`TonamoxDocs` 모듈은 완전히 로컬에서 작동하는 검색 증강 생성(RAG, Retrieval-Augmented Generation) 파이프라인을 제공합니다. PDF, DOCX, 이미지 문서를 한 번 색인한 다음 자연어로 질문하십시오. API 키, 클라우드 서비스, 외부 벡터 데이터베이스가 필요하지 않습니다.

## 목차
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## 검색 파이프라인
{: id="retrieval-pipeline" }

```
query
  → embedding: TF-IDF (default, no download) or multilingual-e5-small (opt-in, Core ML)
    → FTS5 keyword pre-filter (top 20 candidates)
      → Accelerate cosine re-rank (top 5)
        → LLM with retrieved context
```

두 단계로 이루어진 하이브리드 검색입니다. FTS5는 키워드로 후보를 빠르게 찾고, 코사인 유사도는 의미를 기준으로 정밀도를 높입니다. 모든 벡터는 하나의 SQLite 데이터베이스에 BLOB으로 저장됩니다. TF-IDF든 e5든, 벡터는 질문과 단어를 하나 이상 공유하는 최대 20개 청크의 순위를 다시 매기는 데만 사용됩니다. 모든 청크를 코사인 유사도만으로 채점하는 것은 FTS5가 키워드 일치 항목을 전혀 찾지 못했을 때뿐입니다. 따라서 언어가 서로 다른 검색의 결과는 겹치는 키워드가 있는지에 좌우됩니다([한계 및 비용](#limits-and-costs) 참고). 벡터를 선택하는 방법은 [임베딩 제공자](#embedding-providers) 섹션을 참고하십시오.

---

## 빠른 시작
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
> 파일을 다시 추가하면 이번 실행에서든 이후 실행에서든 기존 항목을 반환합니다. 문서의 ID는 파일 위치(홈 디렉터리 안에 있으면 홈 디렉터리 기준 상대 위치)로 만든 UUID 버전 5이므로, 같은 경로를 `./`, `..` 또는 심볼릭 링크(symlink)로 다르게 표기해도 같은 ID가 됩니다. 실행할 때마다 ID가 바뀌던 이전 버전에서 색인한 항목은 대신 `url` 값으로 대조하며, `open()` 메서드는 이전 버전이 파일 하나에 대해 남긴 중복 항목을 제거하고 청크가 있는 가장 최신 항목을 유지합니다. 또한 `open()` 메서드는 이전 버전이 설치한 전체 텍스트 검색 트리거를 교체하고(이 트리거의 삭제는 FTS5 색인에 전혀 반영되지 않아 키워드 일치 항목이 제거된 청크를 가리킬 수 있었음), 저장된 청크로 색인을 한 번 다시 만듭니다. 청크가 없는 항목(이전 버전이 색인 도중에 중단된 경우)은 삭제하고 파일을 다시 색인합니다. 이동하거나 이름을 변경한 파일은 새 문서로 간주합니다.

---

## 임베딩 제공자
{: id="embedding-providers" }

| 제공자 | 벡터 | 필요한 항목 | 장점 |
|---|---|---|---|
| `AutoEmbeddingProvider()` — **기본값** | TF-IDF, 4096차원 해시 희소 벡터 | 없음 | 정확히 같은 단어. 다운로드 없이 어디에서나 작동 |
| `AutoEmbeddingProvider(embeddingModelAt:)` — **선택 사항** | multilingual-e5-small, 384차원 밀집 벡터 | ~225 MB 모델 번들 | 표현과 언어가 달라도 의미로 검색(스페인어와 영어를 포함한 ≈100개 언어) |
| `CoreMLEmbeddingProvider(bundleAt:)` | 같은 모델, 대체 동작 없음 | 번들 | TF-IDF로 대체하는 대신 오류를 받으려는 경우 |
| 직접 구현한 `EmbeddingProvider` | 무엇이든 가능 | — | 원격 API, 다른 모델 |

### multilingual-e5-small(선택 사항)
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

`AutoEmbeddingProvider(embeddingModelAt:)` 이니셜라이저는 아무것도 로드하지 않고 디스크에 있는 번들(매니페스트, 모델 파일, 토크나이저 파일)을 확인하며, 번들을 사용할 수 없으면 TF-IDF로 대체합니다. 그 이유는 `denseModelProblem` 속성이 알려 줍니다. `AutoEmbeddingProvider()` 이니셜라이저는 변경되지 않았으며 모델을 절대 사용하지 않습니다.

e5는 비대칭 모델입니다. `DocumentLibrary` 타입은 청크를 `embedDocuments` 메서드(접두사 `passage: `)로, 질문을 `embedQuery` 메서드(접두사 `query: `)로 임베딩하며, 이는 모델이 학습된 방식과 같습니다.

사용자에게 라이브러리가 준비되었다고 알리기 전에 `warmUp()` 메서드를 호출하십시오. 이 메서드는 모델을 컴파일하고 로드한 다음 모든 시퀀스 길이를 한 번씩 실행합니다. **처음 로드할 때는 Neural Engine용으로 모델을 컴파일하며, M1 Pro에서 ~35초가 걸렸습니다.** 컴파일된 캐시에서 다시 로드하고 모든 길이를 실행하는 데는 ~0.17초가 걸렸습니다. `warmUp()` 메서드에서 오류가 발생하면 이 환경에서 모델을 실행할 수 없다는 뜻입니다. 이 경우 `DocsTab` 타입처럼 `AutoEmbeddingProvider()`로 대체하십시오.

### 한계 및 비용
{: id="limits-and-costs" }

- **청크당 512토큰**이며 `<s>` 및 `</s>` 토큰을 포함합니다. 더 긴 텍스트는 처음 510토큰과 닫는 `</s>` 토큰만 유지하고 나머지는 임베딩하지 않습니다. `DocumentLibrary` 타입의 기본 청크(~2,000자)는 스페인어 산문에서 ~380토큰으로 측정되었지만, 중국어 2,000자는 1,181토큰, 숫자와 날짜는 937토큰, Swift 코드는 891토큰이었습니다. 이런 청크는 텍스트의 절반가량을 잃습니다. `add` 메서드는 잘린 청크를 `"'Contract' indexed ✓ (87 chunks, 3 cut at the model's token limit)"` 형식으로 알려 줍니다. 토큰 밀도가 높은 텍스트에서는 `DocumentLibrary(chunkTargetTokens:)` 값을 낮추십시오(예: 200).
- **속도**(M1 Pro, Neural Engine, 릴리스 빌드, 호출당 텍스트 하나, 토큰화 포함): 26토큰에서 ~2.4 ms, 114토큰에서 ~4 ms, 246토큰에서 ~8 ms, 512토큰에서 ~20 ms이며, 이 중 20–45%가 토큰화입니다. 380토큰 청크 하나에는 20 ms가 걸리지 않으므로, 청크 1,000개는 약 20초에 색인됩니다.
- **메모리**: 토크나이저(항목 250,000개의 어휘, 0.6초)를 로드하면 프로세스의 메모리 사용량이 ~95 MB 늘었습니다. fp16 가중치는 파일에 매핑되므로 디스크에 있는 225 MB가 아니라 ~5 MB만 늘었습니다. 컴파일된 모델은 `Caches/AuraLocal/CompiledModels`에 캐시되며(225 MB가 더 필요함), 시스템이 이를 삭제하면 다음에 로드할 때 다시 컴파일합니다.
- 기본적으로 `.cpuAndNeuralEngine`에서 실행됩니다. `.all`은 측정 결과 더 느렸습니다. Core ML이 임베딩 조회를 GPU로 옮기며, GPU에서는 LLM과도 경쟁하기 때문입니다.
- macOS에서만 측정했습니다. iPhone, iPad, Vision Pro에서는 아직 실행하지 않았습니다.
- 검색은 여전히 하이브리드 방식입니다. e5는 FTS5 키워드 후보의 순위를 다시 매기며, 키워드가 하나도 일치하지 않을 때만 모든 청크를 채점합니다. 따라서 언어가 서로 다른 검색은 불안정합니다. 스페인어 문서와 영어 문서를 대상으로 ‘¿Cuántas proteínas debe comer una mujer al día?’라고 질문했을 때, 흔한 단어 하나가 스페인어 청크와 일치하여 단백질에 관한 영어 구절은 아예 채점되지 않았습니다. 코사인 유사도만 사용한 검색에서는 이 구절이 1위였습니다(0.865).
- 토큰화는 Swift(swift-transformers)에서 실행되며, 스페인어와 영어 텍스트에서 Python 토크나이저와 결과가 일치했습니다. 일부 드문 문자(기본 문자 없이 단독으로 쓰인 결합 문자, 전각 문자, 합자)에서는 Python 정규화기를 근사하므로 토큰화 결과가 약간 다를 수 있습니다.

### 모델 번들
{: id="the-model-bundle" }

번들은 폴더입니다. 폴더 이름은 도구의 `id` 값(`coreml.text-embedding.<folder name>`)이 되지만, 색인의 식별 정보는 매니페스트(`model_id@revision`)에서 가져옵니다.

```
multilingual-e5-small/
  embedding-model.json            manifest
  MultilingualE5Small.mlpackage   the encoder (or a compiled .mlmodelc)
  tokenizer.json                  Hugging Face tokenizer
  tokenizer_config.json
  special_tokens_map.json
```

`embedding-model.json`(스키마 `tonamox.text-embedding/1`, 알 수 없는 키는 무시됨):

| 키 | e5 값 | 의미 |
|---|---|---|
| `schema` | `"tonamox.text-embedding/1"` | 형식 버전 |
| `model_id`, `revision` | `"intfloat/multilingual-e5-small"`, `"614241f6…"` | 둘을 합친 값이 제공자의 `identifier` |
| `model_file` | `"MultilingualE5Small.mlpackage"` | 번들 안의 파일 이름 |
| `input_name`, `output_name` | `"input_ids"`, `"last_hidden_state"` | Core ML 특성(feature) 이름 |
| `buckets` | `[64, 128, 256, 512]` | 모델이 받아들이는 시퀀스 길이, 오름차순 |
| `pad_token_id` | `1` | 오른쪽 패딩에 사용하는 ID. 패딩된 위치는 평균에서 제외됨 |
| `pooling`, `normalize` | `"mean"`, `true` | 패딩이 아닌 토큰의 평균을 구한 다음 L2 정규화 |
| `dimensions` | `384` | 벡터 길이 |
| `query_prefix`, `passage_prefix` | `"query: "`, `"passage: "` | 역할별로 앞에 붙이는 접두사 |
| `max_tokens` | `512` | 최대 입력 길이, `<s>`/`</s>` 포함 |
| `license` | `"MIT"` | 모델의 라이선스 |

매니페스트, 모델 파일 또는 토크나이저 파일이 없거나 잘못되면 제공자를 사용할 수 없으며, `Invalid embedding-model.json: missing “pad_token_id”.`처럼 해당 항목을 명시한 이유가 제공됩니다.

변환 스크립트로 **번들을 빌드하십시오**(macOS, [uv](https://docs.astral.sh/uv/) 필요).

```sh
uv run scripts/embeddings/convert_e5_coreml.py --out /path/to/multilingual-e5-small
```

이 스크립트는 고정된 리비전의 모델을 다운로드하여 Neural Engine용으로 변환하고, Core ML의 결과가 sentence-transformers와 일치하지 않으면(일치 기준은 `CPU_ONLY` 및 `CPU_AND_NE`에서 코사인 유사도 ≥ 0.999) 번들 쓰기를 거부하며, 다운로드한 파일을 정리합니다. 자세한 내용은 [`scripts/embeddings/README.md`](https://github.com/iOSDevC/Tonamox/blob/development/scripts/embeddings/README.md) 문서를 참고하십시오.

**설치하려면** 폴더를 `AutoEmbeddingProvider.defaultModelBundleURL` 위치(`Application Support/AuraLocal/embeddings/multilingual-e5-small`. `TonamoxSharedStorage.configure(appGroup:)` 메서드가 App Group을 적용한 후에는 해당 그룹의 컨테이너 안)로 복사하거나, `DocsTab`의 **Import embedding model…** 항목을 사용하십시오.

### TonamoxDocs 없이 모델 사용
{: id="using-the-model-without-tonamoxdocs" }

`CoreMLTextEmbeddingTool` 타입(`TonamoxCore`에 있으며, 다른 [온디바이스 ML 도구]({{ '/guide/ml-tools' | relative_url }})와 함께 나열됨)은 내부에서 사용되는 도구이며, 의미 검색, 중복 제거, 클러스터링에 사용할 수 있습니다.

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

### 제공자 전환 시 색인 재임베딩
{: id="switching-providers-re-embeds-the-index" }

벡터 저장소는 어떤 제공자가 벡터를 만들었는지 기록합니다(`identifier` + `dimensions`. 기존 데이터베이스를 열 때 추가되는 `metadata` 테이블에 저장). `add`, `ask` 또는 `search`를 실행하기 전에 `DocumentLibrary` 타입은 이 기록을 설정된 제공자와 비교합니다.

- 제공자가 같으면 → 아무 작업도 하지 않습니다.
- 제공자가 다르면 → 저장된 모든 청크를 저장된 텍스트로 50개씩 묶어 다시 임베딩합니다. 문서를 다시 파싱하지는 않습니다.
- 이 기록이 도입되기 전의 데이터베이스이면 → 설정된 제공자가 TF-IDF(당시 유일한 내장 제공자)이고 벡터 길이가 일치할 때만 그대로 사용하므로, TF-IDF 색인은 `AutoEmbeddingProvider()`에서 계속 작동합니다. 다른 제공자를 사용하면 한 번 다시 임베딩합니다. 차원이 같은 다른 모델을 구별할 수 없기 때문입니다.

중단된 재임베딩은 다음에 사용할 때 다시 수행합니다. `add` 또는 `ask`가 임베딩하는 동안 `configure`가 제공자를 전환하면, 그 호출은 서로 다른 벡터 공간을 섞지 않고 새 제공자로 다시 임베딩합니다. `ask`는 알리지 않고 다시 임베딩하므로, 진행률을 표시하려면 미리 수행하십시오.

```swift
if try await library.indexNeedsReembedding() {
    try await library.reembedAll { message in
        print(message)   // "Re-embedding 50/400 chunks: 12%"
    }
}
```

사용자 정의 제공자에는 `embedQuery` / `embedDocuments` 메서드(기본 구현은 `embed` / `embedBatch`)와 `identifier` 속성(기본값은 모듈 이름을 포함한 타입 이름에 `dimensions`를 더한 값이며, `private` 타입이라도 앱을 다시 실행해도 바뀌지 않음)이 제공됩니다. 직접 만든 제공자에는 `model@revision`과 같은 명시적인 `identifier` 값을 지정하고, 벡터가 달라질 때마다(다른 모델, 다른 버전) 이 값을 변경하십시오.

라이브러리 하나를 공유하는 두 화면이 모두 `configure`를 호출해서는 안 됩니다. 두 번째 호출이 첫 번째 화면이 사용 중인 벡터 공간을 바꾸기 때문입니다. `configureIfNeeded(embeddingProvider:llm:visionLLM:)` 메서드는 이미 설정된 제공자를 유지합니다.

---

## 라이브러리가 저장되는 위치
{: id="where-the-library-is-stored" }

`DocumentLibrary.shared`는 모든 `DocumentLibrary(directory: nil)` 인스턴스와 마찬가지로 색인을 `<Application Support>/Tonamox/docs/vectors.sqlite`에 보관합니다. `DocumentLibrary(directory:)` 이니셜라이저에는 다른 폴더를 지정할 수 있습니다.

### 앱 간 라이브러리 공유
{: id="sharing-the-library-between-apps" }

`TonamoxSharedStorage.configure(appGroup:)` 메서드를 사용하면([앱 간 저장 공간 공유]({{ '/guide/models' | relative_url }}#sharing-storage-between-apps-app-group) 참고) iOS에서, 그리고 그룹에 대한 권한(entitlement)이 있는 샌드박스 Mac 앱에서 기본 색인과 e5 번들이 App Group의 컨테이너에 저장됩니다. 그러면 그룹의 모든 앱이 하나의 라이브러리를 검색합니다. App Sandbox를 사용하지 않는 Mac에서는 `~/Library/Application Support`에 그대로 있으며, 이 위치는 이미 사용자 단위로 공유됩니다.

- **기존 색인은 이동하지 않고 복사합니다.** 프로세스에서 공유 색인을 처음 열기 전에 앱 전용 색인의 스냅샷을 읽기 전용으로 만듭니다. 확인하는 앱 전용 색인은 두 개입니다. `Tonamox/docs/vectors.sqlite`와, Tonamox로 이름을 바꾸기 전의 기본 위치이며 다른 방식으로는 아무것도 읽지 않는 `AuraLocal/docs/vectors.sqlite`입니다. 그룹에 아직 색인이 없으면 첫 번째 스냅샷이 그룹의 색인이 됩니다. 그렇지 않으면 앱 전용 문서와 그 청크를 `INSERT OR IGNORE`로 추가합니다. 공유 색인에 이미 있는 문서는 공유 색인의 청크를 유지합니다. 그런 다음 앱 전용 파일 옆에 만드는 `vectors.sqlite.merged-into-group` 표시 파일이 이후의 병합을 막습니다. 앱 전용 파일은 절대 변경하지 않습니다.
- **일치하는 벡터만 병합합니다.** 청크가 있는 앱 전용 색인은 공유 색인과 같은 임베딩 모델(`identifier` 및 `dimensions`)로 만들었거나 공유 색인에 청크가 없을 때만 병합합니다. 후자의 경우 공유 색인은 앱 전용 색인의 식별 정보를 이어받습니다. 그렇지 않으면 앱 전용 색인은 앱 전용으로 남습니다. 이 사실은 로그에 기록되며, 다음에 앱을 실행할 때 다시 확인합니다. 예를 들어 한 앱에서 TF-IDF로 만든 색인은 다른 앱에서 만든 e5 색인에 병합되지 않습니다.
- **e5 번들**(`AuraLocal/embeddings/multilingual-e5-small`)은 그룹에 번들이 아직 없으면 전체가 그룹으로 이동합니다. 이미 있으면, 파일과 크기가 같은 앱 전용 번들은 제거되고, 다른 번들은 그대로 남지만 읽지 않습니다. 컴파일된 모델은 앱마다 캐시되므로(`Caches/AuraLocal/CompiledModels`), 각 앱은 `.mlpackage` 번들을 자체적으로 한 번 컴파일합니다.
- **변경 신호.** `add`(새 문서), `removeDocument`, 재임베딩은 `.documents` 값으로 `TonamoxSharedStorage.didChangeNotification` 알림을 게시합니다. `DocsTab` 타입은 이 알림을 받으면 목록을 다시 로드하고, **Import embedding model…** 작업 후에는 `.models` 값을 게시합니다.
- **백그라운드에서**(iOS 및 iPadOS). 앱이 백그라운드로 전환되면 공유 색인은 유휴 연결을 닫습니다. 앱이 돌아올 때까지 각 호출은 데이터베이스를 열고, 자체 백그라운드 작업 안에서 실행한 다음, 데이터베이스를 닫습니다. 그동안 다른 앱이 색인을 다시 임베딩했을 수 있으므로, 라이브러리는 마지막으로 일치를 확인한 임베딩 식별 정보도 잊습니다. 다음 `add` 또는 `ask`에서 다시 확인합니다.

한계는 다음과 같습니다. 두 앱이 모두 포그라운드에 있는 동안에는, 한 앱은 백그라운드에 한 번 다녀올 때까지 다른 앱의 재임베딩을 알아차리지 못합니다. 문서의 `url` 값은 색인할 때 사용한 파일이며, 다른 앱은 이 파일을 열지 못할 수 있습니다. 답변은 저장된 청크를 바탕으로 합니다. `configure`를 호출하지 않으면 이전 빌드가 `AuraLocal/docs`에 남긴 색인은 여전히 읽지 않습니다.

---

## 지원 포맷
{: id="supported-formats" }

| 포맷 | 파싱 방법 |
|--------|----------------|
| PDF | PDFKit으로 페이지별 텍스트 추출 |
| DOCX | ZIP + XML(외부 라이브러리 없음) |
| TXT, MD, Markdown, RTF | 일반 텍스트(RTF는 마크업을 포함한 원시 텍스트로 읽음) |
| 소스 및 설정 파일(Swift, Obj-C, C/C++, Rust, Go, Python, Ruby, JS/TS, shell, PHP, Lua, Java, Kotlin, Gradle, C#, JSON, YAML, TOML, XML, plist, SQL, HTML, CSS/SCSS) | 일반 텍스트. 제목에 확장자를 유지함 |
| PNG, JPG, JPEG, HEIC, TIFF, BMP | `configure()` 메서드에 전달한 `visionLLM:` 모델로 OCR 수행. 이 모델이 없으면 `add(url:)` 메서드에서 `DocumentError.unsupportedFormat` 오류가 발생함 |

---

## 문서 대화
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
> `DocumentChat` 타입은 대화 내용(`messages`)을 유지하지만 각 질문에 독립적으로 답변합니다. 따라서 후속 질문은 완전한 문장으로 작성하십시오(‘그럼 위약금은?’이 아니라 ‘대금 연체 위약금은 얼마입니까?’).

---

## 고급 옵션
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

## 바로 사용할 수 있는 탭
{: id="drop-in-tab" }

```swift
import TonamoxDocs

TabView {
    DocsTab()
        .tabItem { Label("Docs", systemImage: "doc.text.magnifyingglass") }
}
```

<img src="{{ '/media/screenshots/library-start.png' | relative_url }}" alt="다운로드할 모델 두 개를 나열한 TonamoxLibrary의 Documents 화면. 하나는 질문에 답변하는 모델이고 다른 하나는 이미지의 텍스트를 읽는 모델이며, MLX 모델은 시뮬레이터에서 실행할 수 없다는 안내가 표시됨" width="280">

모델을 다운로드하기 전의 TonamoxLibrary 앱에 있는 `DocsTab`입니다. 시뮬레이터에서는 **Download** 버튼 대신 안내가 표시됩니다.

`DocsTab`에는 다음이 포함됩니다.
- 텍스트 모델이나 OCR 모델이 이 기기에 없는 동안 표시되는 다운로드 안내 화면: 모델의 용도와 크기, 여유 공간, 진행률을 표시하는 **Download** 버튼, **Cancel download** 및 **Retry download** 버튼이 있습니다. 사용자가 버튼을 탭하기 전에는 아무것도 다운로드하지 않습니다. `DocsTab(autoDownload: true)`를 사용하면 대신 처음 표시될 때 모델을 다운로드합니다.
- 여러 파일을 선택할 수 있는 파일 선택기
- 문서별 색인 진행률(백분율 표시)
- 쓸어넘겨 삭제
- 펼칠 수 있는 출처 인용이 있는 전체 대화 시트
- `AutoEmbeddingProvider.defaultModelBundleURL`(`Application Support/AuraLocal/embeddings/multilingual-e5-small`)에 번들이 설치되어 있으면 multilingual-e5-small(탭이 준비되었다고 알리기 전에 예열함), 없으면 TF-IDF. 사용 중인 백엔드는 목록 아래에 표시됨
- **Import embedding model…**(도구 막대): 번들 폴더를 선택하면 올바른 위치로 복사되고, 색인이 진행률 표시와 함께 다시 임베딩됨

---

## 진행 단계
{: id="progress-stages" }

| 단계 | 메시지 예시 | 진행률 |
|-------|----------------|---------|
| 파싱 | `"Parsing Contract.pdf…"` | 5% |
| 청크로 나누기 | `"Chunking Contract…"` | 15% |
| 재임베딩(제공자를 변경한 후에만) | `"Re-embedding 50/400 chunks: 12%"` | 청크로 나눈 후, 임베딩하기 전(`DocsTab`은 파일을 추가하기 전에 수행함) |
| 임베딩 | `"Embedding Contract: 67%"` | 15–100% |
| 완료 | `"'Contract' indexed ✓ (87 chunks)"`. e5가 청크를 자른 경우 `", 3 cut at the model's token limit"` 추가 | 100% |
