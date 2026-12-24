---
layout: docs
title: "CLI(tonamox)"
description: "tonamox 명령줄 도구입니다. 하이브리드, 네이티브 도구, 온디바이스 ML 기능을 화면 없이 실행하는 통합 하네스이며, Homebrew 패키징도 다룹니다."
lang: ko
source_rev: 387d6e6455eb07c7b8aab614f3c9741dc2c38ec5
source_hash: 8a60635f5e451ce2
source_date: "2026-12-23"
search_exclude: true
---

# CLI — `tonamox`
{: .no_toc id="cli--tonamox" }

## 목차
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## 개요
{: id="overview" }

`tonamox`는 Tonamox의 하이브리드 기능과 네이티브 도구 기능을 화면 없이(headless) 실행하는 작은 **macOS** 명령줄 도구입니다. 통합할 때 참고할 예제로, 그리고 CI 스모크 테스트(smoke test)로 유용합니다.

Xcode 26.4 이상을 사용하여 패키지에서 빌드하십시오(26.4 SDK가 필요한 `TonamoxImageGen` 모듈을 링크하기 때문). 이 브랜치에는 공개되지 않은 LocalLLMClient 포크도 필요하므로, 새로 클론한 저장소는 아직 빌드되지 않습니다. [이 브랜치 빌드]({{ '/guide/installation' | relative_url }}#building-this-branch) 섹션을 참고하십시오.

```sh
swift build -c release --product tonamox
# or
./scripts/build-cli.sh
```

## 명령어
{: id="commands" }

```
tonamox providers                      # detect Ollama / llama-server / Magnitude + models
tonamox tools                          # list on-device ML tools by category, with availability
tonamox ask "<prompt>" [--provider auto|local|openai|anthropic|gemini] [--model <id>]
         [--base-url <url>] [--max-tokens N]  # ask a bigger model; local unless you name a cloud API
tonamox ocr <image>                    # native Vision OCR; ignores EXIF orientation (camera photos: tonamox ml ocr-lines)
tonamox ml <subcommand> …              # run an on-device ML tool (see below)
tonamox models search|check|devices …  # which Hugging Face models Tonamox can run (see below)
tonamox receipt extract|eval …          # receipt fields by rule and by a local model, scored (macOS 26; see below)
tonamox bench [--gguf <path>]... [--mlx <id>]... [--server <kind>[:<model>]]... [--all-servers] …
                                       # which engine runs a model fastest on this Mac (see below)
tonamox imagegen "<prompt>" [--model schnell|dev|<repo>] [--base-model schnell|dev]
              [--width N] [--height N] [--steps N] [--seed N] [--quantize 3|4|5|6|8]
              [--lora <file.safetensors> [--lora-scale S]]... [--low-ram] [--out <dir>]
                                       # FLUX via mflux (macOS; needs uv tool install mflux)
tonamox serve --model <id|path.gguf> [--port N] [--browser]   # serve an on-disk model on 127.0.0.1 (see below)
```

- **`providers`** / **`tools`** / **`ocr`** / **`ml`** / **`models`** 명령어에는 키도 모델 다운로드도 필요하지 않습니다.
- **`ask`** 명령어에는 실행 중인 llama-server / Ollama / Magnitude, 이름을 지정한 클라우드 제공업체와 그 키, 또는 `--base-url` 옵션이 필요합니다. [아래](#ask-a-bigger-model-tonamox-ask)를 참고하십시오.
- **`imagegen`** 명령어는 저장한 PNG의 경로(`<dir>/image-<seed>-<UUID>.png`, 기본값은 임시 폴더)를 stdout으로, 시드를 stderr로 출력합니다. 파일 이름은 실행할 때마다 바뀌므로 stdout에서 읽으십시오. 기본값은 `--model schnell`(접근이 제한된 저장소), `--quantize 4`, 1024×1024이며, `--lora` 옵션은 로컬 파일만 받습니다. `--width` 및 `--height` 옵션은 256부터 2048까지의 16의 배수를 받습니다. 프롬프트는 맨 앞에 쓰십시오.
  - **종료 코드.** 이미지를 저장했을 때와 `--help` 옵션을 사용했을 때는 0입니다. 잘못된 숫자, 빠진 값, 알 수 없는 플래그, 불필요한 단어가 있으면 mflux를 시작하기 전에 2로 끝납니다. mflux가 설치되어 있지 않거나 실행이 실패한 경우와 같은 그 밖의 오류는 1, 사용자가 중단한 경우는 130입니다.
  - **Ctrl-C**(또는 SIGTERM)는 mflux를 중단하고 종료될 때까지 최대 약 5초 동안 기다립니다. 터미널 윈도우를 닫아도 mflux는 중단되지 않습니다. 이 동작은 mflux 대신 테스트용 대체 프로그램을 사용하고 `tonamox` 프로세스에 신호를 보내서 테스트했으며, 키 입력이나 실제 mflux로는 테스트하지 않았습니다.
  - mflux는 프롬프트, 시드, LoRA 경로를 PNG 안에 기록하며, CLI는 이 정보를 지우지 않습니다.

  [이미지 생성]({{ '/guide/imagegen' | relative_url }}) 페이지를 참고하십시오.

## 더 큰 모델에 질문(`tonamox ask`)
{: id="ask-a-bigger-model-tonamox-ask" }

```
tonamox ask "<prompt>" [--provider auto|local|openai|anthropic|gemini] [--model <id>]
         [--base-url <url>] [--max-tokens N]
```

`--provider` 옵션은 프롬프트를 보낼 곳을 선택합니다.

| `--provider` | 대상 | 키 |
|---|---|---|
| `auto`(기본값), `local` | 실행 중인 `llama-server`(`127.0.0.1:8080/v1`), 없으면 Ollama(`localhost:11434`), 그것도 없으면 Magnitude(`127.0.0.1:10100/inference/v1`). 학습된 컨텍스트가 가장 큰 모델을 사용(Ollama는 목록의 첫 번째 모델) | 없음 |
| `openai` | `https://api.openai.com/v1`, 기본 모델 `gpt-4o` | `OPENAI_API_KEY`, 없으면 키체인 계정 `cloud.openai` |
| `anthropic` | Anthropic Messages API, 기본 모델 `claude-sonnet-5-5` | `ANTHROPIC_API_KEY`, 없으면 키체인 계정 `cloud.anthropic` |
| `gemini` | Google의 OpenAI 호환 Gemini 엔드포인트(`https://generativelanguage.googleapis.com/v1beta/openai/`, 베타), 기본 모델 `gemini-3.5-flash-lite` | `GOOGLE_API_KEY`, 없으면 `GEMINI_API_KEY`, 그것도 없으면 키체인 계정 `cloud.gemini` |

- **`auto` 값은 클라우드 API를 절대 선택하지 않습니다.** Ollama 클라우드 모델(`name:cloud`, Ollama가 `ollama.com` 서버로 전달하며 `tonamox providers` 명령어가 이를 표시함)도 건너뜁니다. 이 컴퓨터에서 실행 중인 모델이 없으면 종료 코드 1로 끝나고 선택할 수 있는 방법(llama-server / Ollama / Magnitude 시작, `--provider openai|anthropic|gemini` 또는 `--base-url`)을 나열합니다.
- **`--model <id>`** 옵션은 기본 모델 대신 사용할 모델을 지정합니다. `auto` / `local` 값에서는 그 모델을 제공하는 로컬 서버를 선택하며(`llama3`은 Ollama의 `llama3:latest`와도 일치함), 그런 서버가 없으면 실패합니다.
- **`--base-url <url> --model <id>`** 옵션은 그 밖의 OpenAI 호환 서버로 보냅니다(URL 뒤에 `chat/completions` 경로를 붙임. 예: `http://192.168.1.20:8080/v1`). `--model` 옵션은 필수입니다. llama-server는 어떤 id든 받지만, 다른 서버에는 실제 id가 필요합니다. 선택적으로 사용하는 키는 `AURA_API_KEY` 환경 변수에서 가져옵니다(Bearer 토큰으로 전송). 루프백, 사설 네트워크(`10.*`, `172.16–31.*`, `192.168.*`, IPv6 ULA), 링크 로컬(link-local), `localhost`, `*.local` 또는 `*.home.arpa` 호스트는 사용자 본인의 컴퓨터로 간주하고, 그 밖의 호스트는 모두 클라우드로 간주합니다. 이 검사는 호스트만 확인하므로, 모델을 다른 곳으로 전달하는 로컬 서버(`--model` 옵션으로 지정한 Ollama `:cloud` 모델)도 로컬로 간주됩니다. `--base-url` 옵션은 `--provider openai|anthropic|gemini` 옵션과 함께 사용할 수 없으며, `--provider local --base-url` 조합은 로컬 네트워크 호스트만 받습니다.
- **`--max-tokens N`** 옵션은 답변의 상한을 정합니다(기본값 512). Gemini에서는 생각하기와 답변을 합한 상한일 가능성이 높으며(확인하지 않음), Gemini 3 이상에서는 생각하기를 끌 수 없습니다.
- **`gemini`** 값을 사용하면 `temperature` 값을 보내지 않으며(Google이 2026-07-21에 지원 중단 예정으로 지정함), Tonamox에는 Gemini의 가격 정보가 없습니다(비용 장부(ledger)는 이 호출을 비용을 알 수 없는 호출로 기록함). `GOOGLE_API_KEY`와 `GEMINI_API_KEY`가 모두 설정되어 있으면 Google의 SDK와 마찬가지로 `GOOGLE_API_KEY`가 우선합니다. 무료 등급 키를 사용하면 Google은 프롬프트와 응답을 제품 개선에 사용할 수 있고 사람 검토자가 이를 읽을 수 있습니다. EEA, 영국 또는 스위스에서 제공하는 앱은 유료 키만 사용할 수 있습니다.
- **`--provider copilot`**(또는 `github`)을 지정하면 설명을 표시하고 종료 코드 2로 끝납니다. GitHub Copilot에는 공식 OpenAI 호환 대화 API가 없고(Copilot의 SDK는 에이전트 세션만 실행함), GitHub Models는 2026-07-30에 서비스가 종료되었습니다.

```sh
tonamox ask "Summarize RFC 9110 in one sentence" > answer.txt      # your llama-server / Ollama / Magnitude
tonamox ask "Review this function: …" --provider anthropic          # sends to Anthropic
tonamox ask "Translate to French: …" --provider gemini              # sends to Google's Gemini API
tonamox ask "Hello" --base-url http://192.168.1.20:8080/v1 --model qwen3-32b
```

답변은 stdout으로 출력되므로 파이프로 그대로 연결할 수 있습니다. 클라우드 대상에 프롬프트를 보내기 전에 해당 대상의 데이터 보관 안내(Gemini의 무료 등급 약관과 같은 제공업체의 데이터 사용 약관)를 stderr에 `— <note>` 형식으로 출력합니다. 이어서 사용 내역이 stderr에 `— via <provider> · <model>[ · <in> in / <out> out][ · cached]` 형식으로 출력됩니다. 토큰 수는 서버가 보고할 때 표시됩니다. 응답 캐시는 메모리에 있고 `tonamox ask` 명령어는 실행할 때마다 요청 하나를 보내는 새 프로세스이므로, CLI가 캐시에서 답변하는 일은 없으며 실제로 `· cached` 표시는 나타나지 않습니다. `tonamox ask --help` 명령어는 사용법을 출력합니다.

클라우드 대상의 경우 프롬프트에 있는 명백한 비밀 정보와 개인정보(PII), 즉 이메일, API 키, 토큰을 전송하기 전에 가림 처리합니다(`redactPII: true`). 로컬 네트워크 대상은 프롬프트를 그대로 받습니다. 키체인의 키는 `dev.auralocal.remote` 서비스를 사용합니다(`KeychainStore`). 종료 코드는 0이 성공, 1이 대상 없음 또는 요청 실패, 2가 사용법 오류(프롬프트 누락, 알 수 없는 플래그나 제공업체, 값이 잘못되었거나 `--model` 옵션이 없는 `--base-url`, 서로 충돌하는 옵션)입니다. 대상 선택 자체는 `TonamoxCore` 모듈의 `AskTargetResolver.resolve` 메서드가 담당합니다. [하이브리드 추론]({{ '/guide/hybrid' | relative_url }}) 페이지를 참고하십시오.

{: .note }
> `tonamox ask` 명령어는 GitHub가 2026-07-30에 GitHub Models 서비스를 종료할 때까지 이를 사용했습니다. `AURA_GITHUB_TOKEN`, `GITHUB_TOKEN` 환경 변수와 키체인 계정 `cloud.github-models`는 더 이상 읽지 않습니다.

## 온디바이스 ML(`tonamox ml`)
{: id="on-device-ml-tonamox-ml" }

[온디바이스 ML 도구]({{ '/guide/ml-tools' | relative_url }})마다 하위 명령어가 하나씩 있습니다. 결과는 stdout으로, 안내와 요약, Create ML의 학습 로그는 stderr로 출력됩니다.

```
tonamox ml classify-image <image> [--max N] [--min 0.1]   # label the scene / objects (Vision)
tonamox ml barcodes <image> [--symbology QR]... | --list  # QR codes and barcodes
tonamox ml faces <image>                                  # face boxes and head pose (no identity)
tonamox ml ocr-lines <image> [--lang es-ES]... [--fast]   # text line by line with boxes
tonamox ml document <image> [--lang es-ES]...             # paragraphs, tables, amounts and dates (macOS 26)
tonamox ml language "<text>" [--max N] [--only es,en]     # identify the language
tonamox ml entities "<text>" [--lang es]                  # people, places, organizations
tonamox ml sentiment "<text>" [--lang es]                 # score from -1 to 1
tonamox ml similarity "<a>" "<b>" [--lang en]             # sentence-embedding distance
tonamox ml sounds <audio file> [--max N] [--mean] | --list  # classify everyday sounds
tonamox ml coreml-describe <model>                        # inputs, outputs, labels, metadata
tonamox ml coreml-predict <model> <input>=<value>...      # run one prediction
tonamox ml train-text <csv> --out <Model.mlmodel> [--text-column text] [--label-column label]
                   [--algorithm maxent|crf|static|bert] [--language es]
                   [--holdout 0.2 [--seed 7] | --no-validation]
tonamox ml classify-text <Model.mlmodel> "<text>" [--max N]
```

`language`, `entities`, `sentiment` 하위 명령어는 텍스트가 `-`이면 stdin에서 읽습니다. 이미지의 상자 좌표는 Vision이 보고하는 그대로 왼쪽 아래를 원점으로 하여 0…1 범위로 정규화한 값입니다.

```sh
$ tonamox ml train-text expenses.csv --out Expenses.mlmodel --algorithm bert --holdout 0.2 --seed 7 2>/dev/null
/absolute/path/to/Expenses.mlmodel
$ tonamox ml classify-text Expenses.mlmodel "Pagué el taxi del hotel a la estación"
label  transport
1.00  transport
0.00  housing
0.00  food
```

학습은 재현할 수 있습니다. 같은 CSV와 같은 `--seed` 값을 사용하면 데이터 분할, 정확도, 모델이 같습니다.

## 모델 호환성(`tonamox models`)
{: id="model-compatibility-tonamox-models" }

Hugging Face 저장소를 Tonamox가 고정한 실행 엔진 버전(mlx-swift-lm 3.31.3, llama.cpp b13580) 및 기기의 메모리 예산과 대조하여 검사합니다. [호환되는 모델 찾기]({{ '/guide/models' | relative_url }}#finding-compatible-models) 섹션을 참고하십시오.

```
tonamox models search "<query>" [--format mlx|gguf] [--device <preset>] [--limit N]
tonamox models check <owner/repo | URL> [--device <preset>] [--gguf <file>] [--json] [--entry]
tonamox models devices                     # presets and where each memory budget comes from
```

```sh
$ tonamox models check ukisai/Swift-1.5-Qwen3.8-27B-GGUF --device mac-32gb 2>/dev/null | head -3
ukisai/Swift-1.5-Qwen3.8-27B-GGUF — GGUF · WON'T RUN
Device: Mac, 32 GB (M1 Pro) · budget 20.0 GB (measured)
Model: qwen35 · 65 layers · context 262144 · 22 quants
```

`--entry` 옵션은 실행할 수 있는 모델의 `models.json` 항목만 출력합니다. `--json` 옵션은 보고서 전체를 출력하며, 여기에는 HF의 `gated` 모드와 `architecture` 객체(레이어 수, KV 헤드 수, 헤드 너비, `kvLayers`, `experts`, 학습된 컨텍스트)가 포함됩니다. 이 객체는 차단 요인(blocker) 때문에 항목이 제공되지 않을 때도 채워져 있습니다. `--gguf <file>` 옵션은 저장소 최상위에 있는, 분할되지 않은 가장 작은 양자화 파일 대신 지정한 GGUF의 헤더를 읽습니다. `--device` 옵션의 기본값은 `this-device`이고(`tonamox models devices` 명령어 참고), `--limit` 옵션의 기본값은 15입니다(1–100). `search` 및 `check` 명령어는 huggingface.co에 요청을 보내므로 네트워크 연결이 필요합니다.

llama.cpp b13580이 로드하지 못한 로컬 `.gguf` 파일(`bench --gguf`, `receipt --model`)은 같은 `gguf.architecture` 규칙으로 오프라인에서 검사합니다. 이 규칙이 파일을 차단하면, 오류는 해당 차단 요인(b13580의 목록에 없는 아키텍처)을 알려 주고 원래 메시지인 ‘Failed to load model from file’로 끝납니다. `gguf.architecture` 규칙의 ‘not a chat model’ 차단 요인은 제외됩니다. llama.cpp가 그러한 아키텍처를 로드하기 때문이며, 따라서 이런 파일의 오류는 원래대로 유지됩니다([세부 정보]({{ '/guide/models' | relative_url }}#what-it-checks)).

## 영수증 필드(`tonamox receipt`)
{: id="receipt-fields-tonamox-receipt" }

로컬 모델이 영수증을 얼마나 잘 읽는지 측정하는 하네스(harness)입니다. `VisionDocumentTool` 도구가 이미지를 읽고, 같은 텍스트에서 두 가지 방법으로 필드(판매처, 날짜, 합계, 세금, 통화)를 채웁니다. 통화는 추출하고 보고하지만, 채점하거나 기준 통과 판정에 사용하거나 영수증과 대조하지 않습니다.

- **규칙으로 채우기(기준선):** 합계를 나타내면서 소계나 세금이 아닌 줄 중 마지막 줄의 마지막 금액, 세금을 나타내는 첫 번째 줄, 처음 감지된 날짜를 사용하고, 판매처로는 문서 제목 또는 첫 번째 일반 줄을 사용합니다.
- **모델로 채우기(`--model`):** 온도 0, 답변이 따라야 하는 JSON Schema(전체를 로드한 GGUF 모델에서는 이 스키마로 만든 문법으로 디코딩 중에도 강제함)를 사용하며, 입력은 OCR 텍스트와 Data Detection이 찾은 금액 및 날짜뿐입니다.

그런 다음 통화를 제외한 모델의 각 필드를 영수증과 대조하여, 그 값이 영수증에 인쇄되어 있는지(‘anchored’) 확인합니다. 앱은 영수증에서 확인되지 않은(unanchored) 필드를 그대로 신뢰하는 대신 검토 대상으로 보낼 수 있습니다.

```
tonamox receipt extract <image>... [--model <id | .gguf path | URL>] [--lang es-MX]...
tonamox receipt eval <labels.csv> [--images <dir>] [--model <id | .gguf path | URL>] [--lang es-MX]...
                  [--min-total 0.9] [--min-date 0.9] [--min-merchant 0.8] [--min-tax 0.8] [--report <out.json>]
```

레이블 CSV에는 `file`, `merchant`, `date`(`YYYY-MM-DD`), `total` 열과 선택 사항인 `tax`, `currency` 열의 이름이 적힌 헤더가 있습니다. 금액의 소수점은 점(`1234.50`)으로 표기하며, 빈 셀은 영수증에 그 필드가 표시되어 있지 않다는 뜻입니다.

```
file,merchant,date,total,tax,currency
plaza-0303.jpg,Supermercado La Plaza,2026-03-03,43.50,6.00,MXN
cafe.heic,"Coffee Bar, Inc.",2026-02-14,8.75,,USD
```

`eval` 명령어는 영수증마다 어떤 필드가 맞았는지 출력한 다음, 기준선과 모델의 필드별 정확도를 출력합니다. 실행 전에 정한 `--min-*` 기준값을 지정하면 마지막에 `gate: PASS`를 출력하거나, `gate: FAIL`을 출력하고 종료 상태 1로 끝납니다. 판정 대상은 모델이며, `--model` 옵션이 없으면 기준선입니다. 합계와 세금은 값으로 비교하고 날짜는 정확히 일치하는지 비교합니다. 판매처는 문자와 숫자만으로 비교하며, 어느 한쪽 이름이 다른 쪽 이름을 포함해도 됩니다(‘OXXO’는 ‘OXXO Tienda 123’과 일치함). `--report` 옵션은 모든 영수증의 필드와 결과를 JSON으로 저장합니다.

영수증 하나에서 발생한 모델 오류(스키마에 맞지 않는 답변, 생성 실패)는 그 영수증의 행에 기록되고 모델의 모든 필드에서 오답으로 계산되며, 실행은 계속됩니다. 읽을 수 없는 영수증 이미지는 기준선과 모델의 모든 필드에서 오답으로 계산됩니다. 이 경우에도 실행은 끝까지 진행되지만 종료 상태 2로 끝나며, 이는 아예 실행할 수 없는 경우(잘못된 CSV, 로드되지 않는 모델)와 같습니다. 종료 상태 1은 항상 기준을 통과하지 못했다는 뜻입니다.

`--model` 옵션은 카탈로그 id(`qwen35_2b_slim_text`, `qwen35_4b`), `.gguf` 파일의 `https` URL(Hugging Face 또는 직접 링크) 또는 로컬 `.gguf` 파일을 받습니다. `.gguf`로 끝나면서 `http(s)` 또는 `file` URL이 아닌 인수는 모두 경로로 해석하며, 절대 경로가 아니면 현재 디렉터리를 기준으로 합니다. 모델은 전체 실행 동안 한 번만 로드합니다.

## 실행 엔진 성능 측정(`tonamox bench`)
{: id="engine-benchmark-tonamox-bench" }

지정한 각 실행 엔진에서 같은 프롬프트를 실행하고 이 Mac에서 어느 실행 엔진이 가장 빠른지 보고합니다. 대상은 프로세스 내에서(in-process) 실행되는 Tonamox(GGUF에는 llama.cpp, 그리고 MLX)와 로컬 llama-server, Ollama 또는 Magnitude 서버입니다.

```
tonamox bench [--gguf <path | catalog id | URL>]... [--mlx <catalog id | repo id>]...
              [--server ollama|llama-server|magnitude[:<model>]]... [--all-servers]
              [--workload chat|code|long|conversation|all] [--runs N] [--temperature T]
              [--max-tokens N] [--json]
```

```sh
tonamox bench --gguf ~/models/Qwen3-4B-Q4_K_M.gguf --server llama-server --server ollama:qwen3:4b
tonamox bench --mlx qwen35_4b --all-servers --workload long --json > bench.json
```

- **실행 엔진.** `--gguf` 옵션은 `.gguf` 파일의 경로나 URL 또는 GGUF 카탈로그 id를, `--mlx` 옵션은 카탈로그의 MLX 모델(id 또는 저장소 id. 로컬 폴더는 불가)을 받습니다. 디스크에 없는 카탈로그 모델은 먼저 다운로드합니다. 각 실행의 시간 측정값에는 다운로드가 포함되지 않지만, 로드 시간(`--json` 출력의 `loadSeconds`)과 콜드 스타트(cold start)에는 포함됩니다. `--server` 옵션은 서버의 기본 로컬 주소로 확인 요청을 보내고, `:<model>` 부분이 없으면 이 컴퓨터에서 실행되는 그 서버의 첫 번째 모델을 사용합니다(Ollama 클라우드 태그는 건너뜀). `--all-servers` 옵션은 실행 중인 모든 서버를 같은 방식으로 추가합니다. 요청한 서버가 실행 중이 아니거나 그 모델이 서버의 목록에 없으면, stderr에 안내를 출력하고 건너뜁니다.
- **워크로드.** `chat`(128토큰), `code`(256), `long`이 있습니다. 마지막 워크로드는 반복되는 문장이 없는 약 3,200토큰(UTF-8 바이트 수 ÷ 4) 길이의 생성된 문서를 요약하며, 모델에는 자신의 말로 쓰라고 요청합니다. `conversation`(`all`에 포함되지 않음)은 실행마다 세 턴을 보내며, 프롬프트 캐시의 재사용을 보여 주기 위해 각 턴에 그때까지의 대화를 포함합니다. `--max-tokens` 옵션은 각 워크로드의 예산을 대신합니다(`conversation`에서는 턴마다 적용).
- **실행.** 실행 엔진은 하나씩 차례로 실행되며, 절대 동시에 실행되지 않습니다. 프로세스 내 모델은 자기 차례에 로드되고 다음 실행 엔진이 시작되기 전에 해제됩니다. 각 워크로드는 먼저 예열 실행(warm-up)을 한 번 수행하고(표의 수치에서는 제외하며 `--json` 출력에는 유지함), 그다음 `--runs` 옵션으로 정한 횟수만큼 측정 실행(기본값 3)을 수행합니다. 모든 실행 엔진에 같은 `--temperature` 값(기본값 0)을 사용합니다. 모든 실행의 시스템 프롬프트는 실행 표식(run marker)으로 시작하므로, 프롬프트 캐시가 이전 실행과 공유하는 부분은 최대로 잡아도 채팅 템플릿의 시작 부분뿐입니다.
- **표.** 워크로드마다 하나씩 있으며, 첫 토큰까지의 시간과 디코딩 tok/s의 중앙값(실행마다 다르면 최솟값–최댓값 범위 포함), 프리필 tok/s의 중앙값, 캐시된 프롬프트 토큰 수의 중앙값(`CACHED`), 생성된 토큰 수, 수치의 출처(provenance), 최대 메모리(`FOOTPRINT`, `RESIDENT`), 출력 일치 여부를 표시합니다. `conversation`에는 턴별 표(`TURN`, 첫 토큰까지의 시간, 프리필 tok/s, `CACHED`)가 추가되며, 기본 표의 행은 첫 번째 턴입니다. 그다음에는 가장 빠른 디코딩과 첫 토큰까지의 가장 짧은 시간을 표시하고, 실행 엔진들이 서로 다른 모델이나 양자화를 실행했거나 Tonamox가 서로 일치하는지 확인할 수 없으면 안내를 표시합니다. 표 다음에는 각 실행 엔진의 콜드 스타트와 범례가 나옵니다.
  - **서버의 시간**은 `tonamox`가 측정합니다. 요청부터 비어 있지 않은 첫 번째 델타(delta)까지, 그리고 마지막 델타까지 측정하며, 추론 델타(`reasoning_content` 또는 `reasoning`)도 답변 델타와 똑같이 계산합니다. 토큰 수는 서버가 보고한 사용량에서 가져오거나(`runtime`) 텍스트 길이로 추정합니다(`estimated`). 프로세스 내 실행은 `Tonamox.lastGenerationStats` 값을 보고합니다.
  - **첫 토큰까지의 시간**이 실행 엔진끼리 비교할 때 사용할 수치입니다. 프리필 tok/s는 프롬프트 토큰 수를 프리필 시간으로 나눈 값이며, 프리필 자체의 시간을 측정하는 것은 MLX뿐입니다. `≈` 기호는 프롬프트 토큰 수를 첫 토큰까지의 시간으로 나누어 프리필을 계산하는 나머지 실행 엔진을 표시합니다. 프로세스 내 llama.cpp(프롬프트 토큰 수는 추정값)와 서버(`tonamox`가 측정하며 HTTP 포함)가 해당합니다. 프롬프트 캐시에서 가져온 토큰은 프리필 tok/s에 절대 포함되지 않습니다. 프리필로 순위를 매기는 항목은 없습니다.
  - **캐시된 토큰**은 실행 엔진이 KV 캐시에서 가져온 프롬프트 토큰 수의 중앙값입니다. MLX에서는 정확한 값이며, 서버에서는 `prompt_tokens_details.cached_tokens` 값을 보낼 때만 표시됩니다. 프로세스 내 llama.cpp는 LocalLLMClient를 변경하지 않으면 재사용한 토큰을 셀 수 없습니다. 전체를 프리필한 후에는 `0`을 표시하고, 중앙값에 해당하는 실행이 프롬프트 일부를 재사용했으면 재사용한 프롬프트 바이트 수의 중앙값인 `— (N B)`를 표시합니다. `—`만 있으면 알 수 없다는 뜻입니다. 모든 실행이 고유한 표식으로 시작하므로, 턴이 하나인 워크로드가 재사용하는 부분은 최대로 잡아도 채팅 템플릿의 시작 부분뿐입니다.
  - 프로세스 내 실행 엔진의 **메모리**는 해당 워크로드의 측정 실행 중에 `tonamox` 프로세스가 기록한 `phys_footprint`(`FOOTPRINT`) 및 `resident_size`(`RESIDENT`)의 최댓값이며, 각각 모델을 로드하기 전의 프로세스보다 늘어난 양을 함께 표시합니다(예: `3.21 GB (+2.60)`). 둘 다 가중치 전체를 포함하지는 않습니다. M1 Pro에서 15.2 GB GGUF는 `FOOTPRINT` 값을 0.77 GB, `RESIDENT` 값을 2.96 GB 늘렸으며, 둘 중 어느 것이 MLX의 Metal 버퍼를 포함하는지는 측정하지 않았습니다. 따라서 두 실행 엔진의 메모리는 직접 비교할 수 없습니다. 서버는 자체 프로세스에서 실행되므로 측정하지 않습니다.
  - **콜드 스타트**는 로드 시간에 예열 실행의 첫 토큰까지의 시간을 더한 값, 즉 콜드 스타트부터 첫 토큰까지 기다리는 시간입니다. 서버의 콜드 스타트는 첫 번째 요청의 첫 토큰까지의 시간이며, 서버가 아직 모델을 로드하지 않은 경우에만 모델 로드 시간을 포함합니다.
  - **출력 일치**는 온도 0에서 각 실행 엔진의 첫 번째 측정 출력을 첫 번째 실행 엔진의 첫 번째 측정 출력과 비교합니다(정확히 일치하는지, 또는 공통된 앞부분의 비율(%)). 온도가 0보다 높으면 `n/a`입니다. 서버의 추론은 프로세스 내 실행 엔진이 스트리밍하는 것과 같은 `<think>…</think>` 블록으로 비교하며, 태그 주변의 공백은 무시하고, 빈 블록은 추론이 없는 것으로 간주합니다(llama.cpp의 서버는 이 경우 아무것도 보내지 않음). 다른 실행 엔진보다 훨씬 적은 프롬프트 토큰을 보고한 실행 엔진도 안내로 표시합니다. 이는 대개 서버가 자신의 컨텍스트(Ollama의 `num_ctx`)에 맞추려고 프롬프트를 잘랐다는 뜻입니다.
- **JSON.** `--json` 옵션은 보고서 전체를 출력합니다. 여기에는 워크로드의 프롬프트, 모든 시스템 프롬프트 앞에 붙는 표식과 줄바꿈인 `runMarkerFormat`(`[run {slot} {workload} {nonce}]` 형식이며, `{slot}`은 워크로드의 실행을 예열 실행부터 0에서 시작하여 셈), 각 실행 엔진의 `runMarkerNonce` 값이 포함됩니다. 실행 엔진별 값은 `loadSeconds`, `coldTimeToFirstToken`, `memoryBeforeLoad`, `peakMemory`(`footprintBytes`, `residentBytes`)입니다. 워크로드별 값은 `warmUpRuns` 및 측정 실행인 `runs`(각각의 출력 포함), 측정 실행의 요약, 그리고 `agreement`이며, 예를 들면 `{"kind": "partial", "commonPrefixRatio": 0.82}`와 같습니다(`kind` 값은 `reference`, `exact`, `partial`, `notApplicable`, `unavailable` 중 하나). 각 실행에는 값이 있는 경우 `decodeTokensPerSecond`, 즉 (`generatedTokens` − 1) ÷ `decodeTime`과 `prefillTokensPerSecond`, 즉 (`promptTokens` − `cachedPromptTokens`) ÷ `promptTime`이 있고, 알고 있는 경우 `cachedPromptTokens` 및 `cachedPromptBytes` 값과 `followUps`(`conversation`의 이후 턴)도 있습니다. 워크로드 요약에는 `cachedPromptTokens`, `cachedPromptBytes`, `followUpTurns` 값이 추가됩니다. 보고서의 `formatVersion` 값은 `2`이며, 이 값이 없는 보고서는 캐시 수치가 생기기 전에 작성된 버전 1입니다.
- **종료 상태.** 진행 상황은 stderr로 출력됩니다. 측정 실행을 마친 실행 엔진이 하나라도 있으면 `0`입니다. 측정 실행을 마친 실행 엔진이 없으면(모든 실행 엔진이 로드에 실패했거나 모든 워크로드가 실패한 경우) `1`이며, 실패 내용은 표 아래에 보고됩니다. 사용법 오류이면 `2`이며, 파일이 없는 `--gguf` 경로와 성능을 측정할 실행 엔진이 하나도 남지 않은 실행도 여기에 해당합니다. Ctrl-C를 누르면 `130`이며, 실행을 중단하지만 그때까지의 부분 보고서는 출력합니다(Ctrl-C를 두 번째로 누르면 즉시 종료함).

## 로컬 서버(`tonamox serve`)
{: id="local-server-tonamox-serve" }

```
tonamox serve --model <id|path.gguf> [--port N] [--browser]
tonamox serve --scripted [--port N] [--browser]
```

Ctrl-C 또는 SIGTERM을 받을 때까지 `127.0.0.1`(기본 포트 47830)에서 [TonamoxServer]({{ '/guide/server' | relative_url }})의 OpenAI 호환 API로 모델 하나를 제공합니다.

- **다운로드 없음.** `--model` 옵션은 `tonamox receipt` 명령어처럼 카탈로그 id 또는 `.gguf` 경로를 받으며, 디스크에 없는 모델은 거부합니다. 제공하는 인스턴스는 도구 없이 로드합니다.
- **키는 절대 출력하지 않습니다.** 새 API 키는 `~/Library/Application Support/tonamox/server-key.header` 파일에 curl 헤더 한 줄로 저장됩니다(디렉터리 0700, 파일 0600이며, `O_CREAT|O_EXCL|O_NOFOLLOW` 플래그로 만든 다음 이름을 바꾸어 제자리에 둠). 키는 프로세스가 실행되는 동안에만 유효합니다. 키가 argv에 절대 나타나지 않도록 `curl -H @<file>` 형식으로 사용하십시오.

  ```sh
  curl -sS -H @"$HOME/Library/Application Support/tonamox/server-key.header" http://127.0.0.1:47830/v1/models
  ```

- **`--scripted`** 옵션은 스모크 테스트를 위해 모델 없이 다섯 조각으로 된 고정 답변을 `scripted` 모델로 제공하고, 추론이 따로 제공되는 것을 볼 수 있도록 `<think>` 블록으로 시작하는 더 느린 답변을 `scripted-reasoning` 모델로 제공합니다. 대화 페이지를 시험하기 위한 답변이 여섯 개 더 있습니다. `scripted-channel`(Inkling 표식), `scripted-harmony`(gpt-oss Harmony), `scripted-gemma`(Gemma 채널)는 서버가 나눕니다. `scripted-lone-close`(답변이 시작된 후에 나오는 닫는 태그이며, 스트림은 이미 보낸 내용을 되돌릴 수 없음)와 `scripted-raw-think`(서버가 나누지 않는 `<think>` 태그)는 페이지가 직접 나눕니다. `scripted-code`는 목록과 코드 블록이 있는 Markdown 답변입니다. 이 여섯 답변은 사용량을 보고하므로 페이지에 통계 줄이 표시됩니다.
- **`--browser`** 옵션은 `http://127.0.0.1:<port>/` 주소에서 대화 페이지도 제공하고, 시작할 때 120초 동안 페어링 창을 엽니다. 터미널이 휴대폰의 역할을 합니다. 페어링 요청이 올 때마다 요청한 쪽의 주소, 신뢰할 수 없는 이름, 페이지에 입력할 코드를 출력합니다. 페어링 창을 다시 열려면 Enter를 누르십시오(페어링 창마다 브라우저 하나).
- 종료 상태: Ctrl-C 또는 SIGTERM 후에는 `0`, 포트를 이미 사용 중이거나 모델을 알 수 없거나 모델이 디스크에 없거나 로드에 실패하면 `1`, 플래그 오류이면 `2`입니다.

## MCP 서버(`tonamox-mcp`)
{: id="mcp-server-tonamox-mcp" }

`tonamox`의 하위 명령어가 아니라 별도의 실행 파일입니다. `swift build -c release --product tonamox-mcp` 명령어로 빌드한 다음 `tonamox-mcp --root <directory>` 명령어로 실행하십시오. 온디바이스 도구 네 개를 stdio를 통해 코딩 에이전트에 제공합니다. [MCP 서버]({{ '/guide/mcp' | relative_url }}) 페이지를 참고하십시오.

## Homebrew
{: id="homebrew" }

`tonamox`는 개인 Homebrew 탭(tap)을 위해 미리 빌드한 tarball(바이너리 + `llama.framework`, 같은 위치에 배치)로 패키징할 수 있습니다.

{: .warning }
> Homebrew 탭은 아직 공개되지 않았고(`github.com/iOSDevC/homebrew-tonamox` 주소를 찾을 수 없음), 릴리스된 tarball도 없습니다. v0.1.0은 철회되었습니다. 이 페이지의 명령어를 사용하려면 소스에서 빌드하십시오(위 내용 참고). 릴리스와 탭이 공개된 후에는 다음과 같이 설치합니다.

```sh
brew tap iOSDevC/tonamox
brew install tonamox
tonamox tools
```

릴리스와 탭의 운영 절차는 [`docs/HOMEBREW.md`](https://github.com/iOSDevC/Tonamox/blob/development/docs/HOMEBREW.md) 문서를 참고하십시오(`scripts/package-cli.sh` 스크립트가 tarball을 빌드함).

{: .note }
> 미리 빌드한 tarball을 사용하는 이유는 Homebrew의 설치 샌드박스가 SwiftPM의 의존성 가져오기를 차단하기 때문입니다. macOS arm64용입니다. 바이너리에는 링커의 임시(ad-hoc) 서명만 있으며 공증(notarization)을 받지 않았습니다.
