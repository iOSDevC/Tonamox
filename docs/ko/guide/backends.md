---
layout: docs
title: 백엔드
description: "Tonamox의 이중 백엔드 아키텍처가 모델과 기기마다 MLX와 llama.cpp/GGUF 중 하나를 선택하는 방식입니다."
lang: ko
source_rev: 3f5f9cee78578e9f5aff1c717ea565ff9c7c6bb7
source_hash: ae4f82043477dc5e
source_date: "2026-12-25"
search_exclude: true
---

# 백엔드
{: .no_toc id="backends" }

## 목차
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## 개요
{: id="overview" }

Tonamox는 내부적으로 실행 엔진 두 개를 사용하며, `BackendRouter` 타입이 자동으로 선택합니다.

| 백엔드 | 실행 엔진 | 포맷 | 플랫폼 | 최대 RAM(추정값) |
|---------|--------|---------|-----------|---------|
| `MLXBackend` | mlx-swift | `.mlx` | iOS 기기 + macOS(시뮬레이터 제외) | ~1 – 20 GB |
| `LlamaCppBackend` | llama.cpp | `.gguf` | iOS + macOS, 모델이 메모리에 맞을 때 | ~1 – 40 GB |
| `LayerStreamingBackend` | llama.cpp + mmap | `.gguf` | macOS, 모델이 메모리에 맞지 않을 때. iPhone, iPad, Vision Pro에서는 모델을 거부함 | 7B–8B에 ~1 GB |

세 백엔드 모두 동일한 `InferenceBackend` 프로토콜을 구현하므로, 어떤 백엔드가 실행 중이든 코드는 똑같습니다. 생성이 끝날 때마다 `Tonamox.lastGenerationStats` 속성이 토큰 수와 소요 시간을 알려 줍니다. MLX는 런타임의 카운터를 그대로 전달합니다. llama.cpp 백엔드는 스트림의 시간을 측정하고 프롬프트의 토큰 수를 렌더링된 텍스트로 추정하며, 도구를 사용할 때는 출력의 토큰 수도 추정합니다([생성 통계]({{ '/api/core' | relative_url }}#generation-stats) 참고).

{: .warning }
> API는 동일하지만 동작은 동일하지 않습니다. **도구**(`ModelManager.shared.load(_:tools:temperature:topP:experts:onProgress:)`, `TonamoxProfile.tools`)는 GGUF 백엔드와 MLX 텍스트 모델에서 작동합니다. MLX 비전 모델이나 문서 모델을 사용하면 `ModelManager.load` 메서드와 `TonamoxSession` 타입은 아무것도 로드하기 전에 `ModelConfigurationError.toolsUnsupported(.mlx)` 오류를 발생시킵니다. llama.cpp 백엔드는 텍스트 전용입니다(`image:` 인수는 무시됨). 두 계열 모두 여러 턴의 대화 기록을 역할과 함께 전달하며, llama.cpp 백엔드는 GGUF 자체의 채팅 템플릿으로 기록을 렌더링합니다([여러 턴 대화](#multi-turn-conversations-gguf) 참고). `chat`/`stream` 메서드의 `constraint:` 인수는 `LlamaCppBackend`에서만 적용됩니다. MLX, 레이어 단위 실행, 원격 백엔드는 `GenerationConstraintError.unsupportedBackend` 오류를 발생시킵니다([제약 생성](#constrained-generation-gguf-only) 참고). `TonamoxSession` 타입은 각 답변을 검증하고 다시 요청하는 방식으로 모든 백엔드에서 `TonamoxProfile.outputSchema` 스키마를 적용합니다. `LlamaCppBackend`에서 도구가 없는 프로필을 사용할 때는 스키마로 만든 문법에 따라 각 답변을 디코딩하는 작업도 함께 수행합니다([스키마 문법](#schema-grammars) 참고). 다른 API는 이 스키마를 무시합니다([구조화된 출력]({{ '/api/core' | relative_url }}#structured-output) 참고). `TonamoxSession` 타입은 `TonamoxProfile.sampling`의 `temperature` 및 `topP` 값으로 모델을 로드하고 턴마다 그 `maxTokens` 값을 사용합니다. `topK` 및 `contextOverride` 값은 적용되지 않습니다([샘플링](#sampling-temperature-and-top-p) 참고).

`BackendKind` 타입에는 `.remote` 및 `.hybrid` 값도 선언되어 있지만, 이 값을 반환하는 TonamoxCore API는 없습니다. 원격 추론(inference)은 `HybridEscalator` 타입을 통해 실행됩니다([하이브리드 추론]({{ '/guide/hybrid' | relative_url }}) 참고).

---

## 자동 선택
{: id="automatic-selection" }

`BackendRouter` 타입은 `TonamoxEngine` 인스턴스가 초기화될 때 백엔드를 선택합니다.

```swift
// Internal to TonamoxCore, shown for illustration: TonamoxEngine calls it on init.
// From app code, call BackendRouter.recommendedBackend(for:) instead.
let backend = BackendRouter.selectBackend(for: model, sampling: sampling, tools: tools)
```

라우팅 로직은 다음과 같습니다.

```
model.format == .mlx
    → MLXBackend  (device or Mac; with tools, text models only)
    → UnavailableBackend for a vision or document model with tools
      (load throws ModelConfigurationError.toolsUnsupported(.mlx); the public paths throw it first)
    → UnavailableBackend on the iOS Simulator
      (load throws "MLX models can't run on the iOS Simulator")

model.format == .gguf
    iPhone or iPad with a chip before the A13
        → UnavailableBackend  (load throws UnsupportedGGUFChipError; ModelManager.load throws it before the download)
    mixture of experts that fits only with its experts on the CPU
        → LlamaCppBackend  (fitLevel is .marginal; the rest of the weights go to Metal)
    an expert cache is set and the model does not fit even with its experts on the CPU
        → UnavailableBackend  (load throws ExpertCacheError.tooLarge)
    fitLevel == .excellent / .good / .marginal
        → LlamaCppBackend  (full model loaded; Metal on device, CPU in the Simulator)
    fitLevel == .streamingRequired, on macOS
        → LayerStreamingBackend  (mmap; Metal)
    fitLevel == .streamingRequired, on iOS, iPadOS or visionOS
        → UnavailableBackend  (load throws TonamoxError.modelTooLarge; ModelManager.load throws it before the download)
    fitLevel == .tooLarge
        → LlamaCppBackend  (ModelManager.load refuses it first with TonamoxError.modelTooLarge)
```

레이어 단위 실행에 따른 거부에는 두 가지 세부 사항이 있습니다. 전문가를 CPU에 두면 메모리에 맞는 전문가 혼합 모델은 이 이유로 거부되지 않으며, 레이어 단위로 실행되지 않는 `experts: .cpu` 또는 `.cpuFirstLayers(n)` 로드도 마찬가지입니다. 또한 iPhone과 iPad에서 `.localFile`처럼 항목에 크기가 없는 GGUF는 헤더에서 읽은 크기로 판단합니다.

현재 기기에서 모델이 사용할 백엔드를 확인하려면 다음과 같이 하십시오.

```swift
import TonamoxCore

let kind = BackendRouter.recommendedBackend(for: .qwen35_4b_gguf)
// → .llamaCpp        when the whole file fits the device budget
// → .layerStreaming  when only streaming fits (macOS only)
```

`recommendedBackend` 메서드는 *어떤 실행 엔진인지*만 알려 주고 *메모리에 맞는지*는 알려 주지 않습니다. `.tooLarge` 등급인 GGUF에도 여전히 `.llamaCpp` 값을 반환하며, iPhone이나 iPad에서 레이어 단위로만 실행할 수 있는 GGUF에도 마찬가지입니다. 먼저 `HardwareAnalyzer.assess(model).fitLevel.on(.current).isRunnable` 값을 확인하십시오.

---

## 샘플링(온도 및 top-p)
{: id="sampling-temperature-and-top-p" }

`ModelManager.shared.load(_:tools:temperature:topP:experts:onProgress:)` 메서드와 팩토리 메서드(`Tonamox.text(_:temperature:topP:onProgress:)`, `.vision`, `.specialized`)는 온도와 top-p 값을 받습니다. 이 값은 인스턴스가 존재하는 동안 유지되며, 호출별 설정은 없습니다.

```swift
// Repeatable extraction: temperature 0 is greedy on both backends.
let llm = try await ModelManager.shared.load(.qwen35_4b_gguf, temperature: 0)
let total = try await llm.chat("Coffee 3.50, bagel 2.25. Reply with the total only.", maxTokens: 16)
```

| | `nil`(기본값) | 온도 0 |
|---|---|---|
| GGUF(`LlamaCppBackend`, `LayerStreamingBackend`) | 온도 0.7, top-p 0.95 | llama.cpp의 온도 샘플러가 가능성이 가장 높은 토큰만 남김 |
| MLX | 온도 0.7(텍스트), 0.1(비전), 0(OCR / 문서). top-p 끔(1) | `GenerateParameters.sampler()` 메서드가 `ArgMaxSampler` 타입을 반환함 |

- **인스턴스별로 설정하는 이유:** 다른 코드에서 사용 중인 공유 인스턴스가 바뀌는 일이 없도록 인스턴스는 설정 하나를 유지합니다. 한 모델의 GGUF 인스턴스는 로드된 컨텍스트 하나를 공유하며, 각 턴은 첫 토큰 전에 자체 값을 그 컨텍스트에 설정합니다. MLX 모델은 설정마다 한 번씩 로드됩니다.
- **캐시:** `ModelManager` 타입은 기본값을 채운 다음 모델과 설정의 조합마다 인스턴스 하나를 캐시합니다. `load(model)` 호출과 `load(model, temperature: 0.7, topP: 0.95)` 호출은 같은 GGUF 인스턴스를 반환합니다. 로드된 GGUF의 다른 설정은 같은 로드를 사용하는 새 인스턴스입니다. 모델을 다시 읽지 않으며 `memoryBudget` 예산에 한 번만 포함됩니다. MLX 모델의 다른 설정은 모델을 다시 로드하고 두 번 포함됩니다. `evict(_:)`, `isLoaded(_:)`, `cancelLoad(_:)` 메서드는 해당 모델의 모든 설정에 적용됩니다.
- **GGUF를 공유하는 인스턴스**는 KV 캐시도 공유하며 차례대로 실행됩니다. 한 인스턴스는 다른 인스턴스의 응답이 끝날 때까지 기다립니다. 직전 턴과 다른 설정을 사용하는 턴은 프롬프트 전체를 프리필합니다. 한 인스턴스에 `release(_:)` 메서드를 호출해도 다른 인스턴스가 모델을 사용하는 동안에는 모델이 로드된 상태로 유지됩니다. 별도의 컨텍스트가 필요하면 `Tonamox.text(_:temperature:topP:onProgress:)` 메서드를 사용하십시오. 이 경우 메모리 예산에 포함되지 않는 두 번째 로드가 됩니다.
- **검증:** 온도가 0보다 작거나 무한대이거나 NaN이면 `ModelConfigurationError.invalidTemperature` 오류가 발생하고, top-p 값이 `0 < topP <= 1` 범위를 벗어나면 `.invalidTopP` 오류가 발생합니다. 두 오류 모두 다운로드나 로드를 시작하기 전에 발생합니다.
- **제약이 있는 호출**은 인스턴스의 온도와 top-p 값을 사용하는 전용 클라이언트에서 실행됩니다.
- GGUF에서 **온도가 0이면** 반복 페널티(최근 64개 토큰에 1.1)는 효과가 없습니다. LocalLLMClient가 온도 샘플러 다음에 이를 적용하기 때문입니다. 그리디(greedy) 디코딩은 같은 내용을 반복할 수 있으므로, 이를 고려하여 `maxTokens` 값을 정하십시오.
- `TonamoxSession` 타입은 `TonamoxProfile.sampling.temperature` 및 `.topP` 값으로 모델을 로드합니다(`SamplingParams.default`는 0.7 / 0.95, `.precise`는 0.2 / 0.95). 일반 `load` 호출과 달리, MLX에서는 이 때문에 top-p가 켜집니다.

---

## MLX 백엔드
{: id="mlx-backend" }

모든 `.mlx` 포맷 모델에 사용됩니다. 카탈로그에서는 Qwen3.5 0.8B Vision (Fast)(~0.6 GB)부터 Gemma 4 E2B (UD 4-bit)(~4.2 GB)까지입니다. 특정 기기에 모델이 맞는지는 `HardwareAnalyzer.assess(_:)` 메서드가 판단합니다.

**특징:**
- 전적으로 Apple Silicon GPU에서 Metal을 통해 실행됨
- 모델 가중치를 MLX 배열로 통합 메모리에 로드함
- 텍스트 생성 및 비전(멀티모달) 모델을 지원함
- GPU 캐시는 모델 가중치 크기에 비례하며(가중치의 ~1/12), 128 MB – 512 MB 범위로 제한됨
- KV 캐시의 상한은 `HardwareAnalyzer.recommendedContextWindow(for:)` 메서드가 정합니다(`maxKVSize`). 이 상한을 넘으면 MLX는 오류 없이 가장 오래된 토큰을 덮어쓰며, `Tonamox.lastContextOverflow` 속성이 이를 알려 줍니다. Qwen 3.5 텍스트 모델, Gemma 3 및 4, LFM2 같은 아키텍처는 자체 캐시를 만들며 이 상한을 무시합니다([메모리 관리]({{ '/guide/memory' | relative_url }}#mlx-kv-window) 참고).
- iPhone 15 Pro / M 시리즈 Mac에서 4B 이하 모델은 초당 20–45토큰
- 텍스트 모델은 GGUF 백엔드와 같은 루프로 도구 호출을 실행합니다. 도구와 함께 비전 모델이나 문서 모델을 사용하면 `ModelManager.load` 메서드와 `TonamoxSession` 타입이 `ModelConfigurationError.toolsUnsupported(.mlx)` 오류를 발생시킵니다([프롬프트 캐시 및 도구 라운드](#prompt-cache-and-tool-rounds-mlx) 참고).
- 텍스트 모델은 마지막 생성의 KV 캐시를 유지하며, 다음 프롬프트에서 캐시에 없는 부분만 프리필합니다([프롬프트 캐시 및 도구 라운드](#prompt-cache-and-tool-rounds-mlx) 참고).

**사용되는 경우:** 카탈로그에서 `format` 값이 `.mlx`인 모든 항목입니다. Qwen3.5(텍스트, 비전, OCR, 코더, Heretic), MiniCPM5, Granite 4.2, Gemma 4 E2B, Nemotron 3 Nano, MedGemma 1.5가 해당합니다.

### 프롬프트 캐시 및 도구 라운드(MLX)
{: id="prompt-cache-and-tool-rounds-mlx" }

- **프롬프트 캐시:** 텍스트 모델은 생성이 끝난 후 KV 캐시와 그 캐시에 담긴 정확한 토큰을 유지합니다. 즉, 프롬프트와 샘플링된 모든 토큰이며 정지 토큰도 포함합니다. 다음 프롬프트는 이 토큰과 하나씩 비교합니다. 캐시는 둘이 공유하는 가장 긴 앞부분(prefix)까지 잘라내되 프리필할 프롬프트 토큰을 하나 이상 남겨 두고, 나머지만 프리필합니다. 공유하는 부분이 없는 프롬프트, 레이어가 잘라낼 수 없는 캐시(Qwen 3.5의 순환(recurrent) 레이어, 대화가 창보다 길어진 후 Gemma 3의 슬라이딩 윈도 레이어), `maxKVSize` 값 이상인 프롬프트에는 새 캐시를 만들고 전체를 프리필합니다. 비전 모델과 문서 모델, 그리고 이미지가 있는 호출은 항상 전체를 프리필합니다. 이 기능을 켜고 끄는 공개 설정은 없습니다.
- **절약 효과:** M1 Pro에서 Qwen3 0.6B 4-bit로 8턴의 그리디(greedy) 대화를 실행했을 때(`swift test` 4회 실행), 프롬프트 7개가 캐시를 재사용했고, 프롬프트 토큰의 86%는 다시 프리필하지 않았습니다. 프리필에는 모두 합쳐 0.46–0.61초가 걸렸고, 캐시가 없을 때는 1.44–1.80초가 걸렸습니다(494토큰인 8번째 턴은 첫 번째 실행에서 53 ms, 캐시가 없을 때 321 ms). 이전 어시스턴트 턴을 다시 쓰는 템플릿에서는 다시 쓰는 지점에서 재사용이 멈춥니다. Qwen3는 이전 답변의 `<think>` 블록을 제거하므로, 턴마다 바로 앞의 답변과 새 사용자 턴을 다시 프리필합니다.
- **토큰은 같아도 텍스트가 항상 같지는 않음:** 재사용한 토큰이 모두 프리필된 토큰이면(템플릿이 이전 답변의 think 블록을 제거하는 Qwen3의 턴 사이처럼), 캐시가 적중했을 때의 캐시 상태는 같은 토큰에서 나누어 전체를 프리필했을 때와 같고, 답변도 그 경우와 비트 단위로 일치합니다. 재사용한 답변 토큰(도구 라운드, 또는 답변을 그대로 유지하는 템플릿)은 디코딩 단계에서 기록한 K/V를 유지합니다. 또한 fp16 결과는 프롬프트를 배치로 나누는 방식에 따라서도 달라지므로, 그리디 답변은 수십 토큰이 지나면 나누지 않은 전체 프리필의 답변과 달라질 수 있습니다. 위 대화에서는 답변 8개 중 4개가 달랐으며, 이는 재사용 없이 프리필 청크 크기만 변경했을 때 달라진 개수와 같습니다.
- **메모리 및 통계:** 캐시는 생성과 생성 사이에도 할당된 상태로 남으며, 크기는 대화의 KV만큼입니다. `unload()` 메서드를 호출하면 캐시가 해제되므로, 메모리에서 제거될 때도 해제됩니다. 캐시가 적중하면 `lastGenerationStats.promptTime` 값은 프리필한 토큰의 시간만 나타내고, `promptTokens` 값은 프롬프트 전체를, `cachedPromptTokens` 값은 재사용한 부분을 셉니다. `prefillTokensPerSecond` 값은 프리필한 토큰(`evaluatedPromptTokens`)만 `promptTime` 값으로 나눈 것입니다. 전체 프리필 시간을 측정하려면 모델을 메모리에서 제거하고(`ModelManager.shared.evict(_:)`) 다시 로드하십시오.
- **도구 사용 시:** 도구와 함께 로드한 텍스트 모델은 아래의 GGUF 설명과 [도구 호출]({{ '/api/core' | relative_url }}#tool-calling-gguf-and-mlx) 섹션에서 설명하는 루프를 실행합니다. `toolLoop` 라운드(기본값 1), `ToolEvent`, `lastToolTurn`, `{"error": …}` 결과, 키를 정렬한 JSON 출력을 사용하며, 턴의 모든 답변에 하나의 `maxTokens` 값을 적용합니다. 이 값에는 호출 텍스트를 포함하여 생성된 모든 토큰이 포함됩니다.
  - **파싱:** mlx-swift-lm이 모델의 `config.json` 파일(`model_type`)을 보고 판별한 형식의 파서를 사용하고, 판별한 형식이 없으면 `<tool_call>` 태그 안의 JSON을 파싱합니다. 다른 형식으로 쓰는 모델에서는 호출이 인식되지 않으며, 호출 텍스트가 일반 텍스트로 스트리밍됩니다. 태그를 사용하는 형식(`<tool_call>` 안의 JSON, xmlFunction, gemma…)에서는 텍스트를 파싱할 수 없는 호출이 버려지며, 실행되지도 표시되지도 않습니다. 태그가 없는 Llama 3의 형식(Llama 3.2 1B 및 3B, 더 이상 카탈로그에 없음)에서는 파싱할 수 없는 `{…}` 부분이 텍스트로 스트리밍되고, 끝내 닫히지 않는 `{` 뒤의 텍스트는 답변이 끝날 때 사라집니다. 답변에 있는 모든 호출이 실행되며, 같은 도구를 두 번 호출해도 마찬가지입니다.
  - **모델에 전달되는 내용:** 도구는 Tonamox의 지시 없이 `tools` 값으로 채팅 템플릿에 전달되므로, 템플릿이 `tools` 값을 무시하는 모델은 도구가 있다는 것을 알 수 없습니다. 라운드는 `tool_calls`가 있는 어시스턴트 턴 하나와 결과마다 하나씩의 `tool` 턴(`tool_call_id` 및 `name` 포함)으로 모델에 다시 전달됩니다. 템플릿이 여기서 오류를 발생시키면 턴의 모든 라운드가 `<tool_call>` 및 `<tool_response>` 텍스트로 된 어시스턴트 턴 하나로 전달됩니다. 답변마다 대화 전체를 렌더링하고, 프롬프트 캐시 덕분에 캐시에 없는 부분만 프리필합니다. 실제 모델 테스트에서 라운드 다음의 답변은 프롬프트 토큰 200개 중 149개를 재사용했습니다. Qwen3 0.6B 4-bit에서만 확인했습니다.
  - 도구가 실행되는 동안 **취소**하면 도구의 작업이 취소되고 `CancellationError` 오류가 발생합니다. 답변 중에 취소하면 답변이 잘리고, 턴은 그때까지의 텍스트를 반환합니다. 답변이 시작되기 전에 취소하면, 같은 가중치를 사용하는 다른 생성을 기다리는 동안이라도, 턴은 그 답변을 디코딩하지 않고 `CancellationError` 오류를 발생시킵니다. 그 후에 계속 디코딩하는 것은 없습니다.
- **공유 가중치:** 같은 모델의 인스턴스가 캐시되어 있으면 `ModelManager.load(_:tools:)` 메서드는 두 번째 사본을 로드하지 않고 그 가중치로 도구 인스턴스를 실행합니다. 두 인스턴스는 한 번에 하나씩 생성하며, 둘 다 해제될 때까지 가중치가 메모리에 남습니다.
- **취소:** 시작되기 전에, 또는 같은 가중치를 사용하는 다른 생성을 기다리는 동안 취소된 호출은 도구가 있든 없든 프리필하거나 프롬프트 캐시를 건드리지 않고 `CancellationError` 오류를 발생시킵니다. 답변 중에 취소하면 답변을 자르고 그때까지의 텍스트를 반환합니다.

---

## LlamaCpp 백엔드
{: id="llamacpp-backend" }

파일 전체가 사용 가능한 RAM에 들어가는 `.gguf` 모델에 사용됩니다.

**특징:**
- 내부적으로 `LocalLLMClient` → llama.cpp를 사용함
- Mac 또는 iOS 기기에서는 모든 레이어를 Metal GPU로 실행하고(llama.cpp의 기본값), 시뮬레이터에서는 CPU만 사용함
- 컨텍스트 창: `HardwareAnalyzer.recommendedContextWindow(for:)` 메서드가 모델의 GQA KV 비용(항목에 `kvLayers` 값이 있으면 레이어 유형별로 계산)과 가중치를 로드한 후 남는 메모리(0.4 GB는 예비로 남김)로 계산합니다. 메모리에 들어가는 가장 큰 512의 배수이며, 1024보다 작아지거나 macOS에서 32768 / iOS에서 8192보다 커지는 일은 절대 없으며, 항목의 `maxContextLength` 값을 넘지 않습니다. KV 메타데이터가 없는 항목(`kvHeads == 0`)에는 대신 8192(32 GB 이상인 Mac), 4096(그보다 작은 Mac), 2048(8 GB 이상인 iOS 기기) 또는 1024를 사용합니다.
- macOS에서 최대 8개, iOS에서 최대 4개 스레드
- M 시리즈 Mac에서 모델 크기에 따라 초당 8–20토큰

**사용되는 경우:** 앱의 메모리 예산에 맞는 GGUF 모델입니다. 16 GB Mac의 추정값인 ~10.7 GB에서는 카탈로그의 모든 GGUF가 해당하고, 권한(entitlement)이 있는 6 GB iPhone의 ~3 GB에서는 가중치가 ~2.5 GB 이하인 GGUF가 해당합니다.

```swift
// On a Mac, Qwen3.5 4B (GGUF, ~2.8 GB) loads in full with this backend
let llm = try await ModelManager.shared.load(.qwen35_4b_gguf)
```

### 여러 턴 대화(GGUF)
{: id="multi-turn-conversations-gguf" }

두 llama.cpp 백엔드는 모든 호출(`chat`, `stream`, `chat(_:in:)`, `stream(_:in:)`, `generate(messages:)`)을 대화 전체에 대한 턴 하나로 처리하며, 모델은 로드된 상태로 유지됩니다. 렌더링된 프롬프트가 이전 턴부터 KV 캐시에 담겨 있는 텍스트와 정확히 같은 내용으로 시작하는 턴은 나머지만 디코딩합니다. 그 텍스트의 일부만 공유하는 턴은 표시해 둔 특수 토큰까지 캐시를 유지할 수 있습니다(아래 **변경된 프롬프트 이어서 처리** 참고). 그 밖의 턴은 빈 KV 캐시와 빈 디코딩 배치에서 시작합니다(아래 **KV 캐시 재사용** 참고). 고정된 버전의 LocalLLMClient(0.5.0)는 새 프롬프트가 캐시된 프롬프트에 이어지지 않을 때 캐시를 비운 적이 없습니다. 그래서 캐시는 컨텍스트가 넘칠 때까지(1024토큰에서는 8번째 턴 무렵) 턴마다 커졌고, 그 후의 턴은 실패하거나 비정상 종료되었습니다. 업스트림에 필요한 수정 사항은 `contrib/localllmclient/0004`에 준비되어 있습니다. Tonamox는 텍스트를 직접 비교하고, 캐시에서 유지할 수 있는 부분이 없으면 캐시를 비웁니다.

- **역할:** 대화 기록은 GGUF의 `tokenizer.chat_template` 템플릿과 특수 토큰(`bos_token`, `eos_token`, …)으로 렌더링합니다. 특수 토큰은 llama.cpp가 해석하는 방식대로 파일에서 읽으며, LocalLLMClient의 `.chat` 입력과 같은 Jinja 엔진 및 메시지 형태를 사용합니다. 단일 `chat(_:systemPrompt:)` 호출은 시스템 프롬프트를 사용자 턴 안의 텍스트가 아니라 시스템 턴으로 보냅니다. 템플릿이 없는 GGUF에는 `System:` / `User:` / `Assistant:` 형식의 대화 내용이 전달됩니다. 템플릿 끝에 있는 줄바꿈 하나는 제거합니다. Python Jinja(Hugging Face와 llama.cpp의 렌더러)는 이를 제거하지만 swift-jinja는 제거하지 않기 때문입니다. Qwen2.5의 프롬프트는 이제 `<|im_start|>assistant\n`으로 끝나며, 이전에는 그 뒤에 줄바꿈이 하나 더 있었습니다.
- **모든 템플릿이 받아들이는 형식:** 모든 시스템 턴(`summarizeAndPrune` 메서드의 요약 포함)은 순서대로 맨 앞의 시스템 턴 하나로 합쳐집니다. 첫 번째 사용자 턴보다 앞에 있는 어시스턴트 턴은 시스템 텍스트에 추가됩니다. 연속된 사용자 턴이나 어시스턴트 턴은 하나로 합쳐지고, 빈 어시스턴트 턴은 제외됩니다. 시스템 역할을 거부하거나(Gemma 2) 대화의 일부를 빈 내용으로 렌더링하는 템플릿에는 내용을 일반 문자열로 전달하고, 그래도 실패하면 시스템 텍스트를 첫 번째 사용자 턴의 맨 앞에 넣어 전달합니다.
- **컨텍스트 초과:** 렌더링된 대화 기록이 컨텍스트에 들어가지 않으면, 들어갈 때까지 가장 오래된 질문과 답변부터 제외합니다. 시스템 턴과 최신 사용자 턴은 항상 유지됩니다. LocalLLMClient는 토크나이저를 공개하지 않으므로 첫 번째 초과에서는 거부되는 프리필 한 번의 비용이 듭니다. 백엔드는 여기서 바이트당 토큰 비율을 알아내고, 그때부터는 프리필하기 전에 기록을 잘라 답변을 위한 공간을 남깁니다(`maxTokens` 값만큼, 단 컨텍스트의 4분의 1을 넘지 않음). iOS에서 메모리에서 제거된 후 다시 로드하는 경우를 포함하여 모델을 로드할 때마다 이 비율이 없는 상태로 시작합니다. 따라서 첫 번째 초과가 발생하기 전까지는, 기록이 컨텍스트에 들어가지만 남는 공간이 `maxTokens` 값보다 작으면 답변이 컨텍스트의 끝에서 오류 없이 잘립니다. 저장된 대화를 이어 가는 경우가 대표적입니다. `chat(_:in:)` 메서드는 최대 `maxContextTokens`(기본값 3072)만큼 보내는데, 이는 항목과 파일 헤더 어디에도 KV 메타데이터가 없을 때 iOS에서 대신 사용하는 1024 또는 2048토큰보다 많고, 전문가를 CPU에 둔 전문가 혼합(MoE) 모델에 할당되는 1024–4096토큰보다도 많습니다. 컨텍스트가 작으면 `maxTokens` 값만큼의 공간이 남는 `maxContextTokens` 값을 전달하십시오. 이 값은 추정값(토큰당 약 4자, 한국어와 중국어에서는 더 적음)이므로 여유를 두십시오. 기록을 잘라낸 사실은 `lastContextOverflow` 속성에 나타나지 않습니다. 시스템 턴과 최신 사용자 턴만으로도 컨텍스트를 초과하면 `LLMError.failedToDecode` 오류(`context size exceeded`)가 발생합니다.
- **KV 캐시 재사용:** 답변이 스스로 끝나면(생성 종료 또는 가득 찬 컨텍스트) 캐시에는 그 턴의 프롬프트와 답변이 담겨 있습니다. 다음 턴의 렌더링된 프롬프트가 바이트 단위로 정확히 그 텍스트로 시작하고 모델의 특수 토큰 중 하나(ChatML 템플릿에서는 `<|im_end|>`, GGUF의 토큰 유형에서 읽음)로 이어지면, 그 턴은 캐시를 유지하고 나머지만 디코딩합니다. llama.cpp의 토크나이저는 특수 토큰을 기준으로 먼저 나누므로, 나머지 부분은 프롬프트 전체의 끝에 있을 때와 똑같이 토큰화됩니다(Qwen2.5와 SmolLM2에서 모델 자체의 토크나이저와 비교하여 확인함).
- **변경된 프롬프트 이어서 처리:** 캐시에 정확히 이어지지 않는 프롬프트는 두 텍스트가 공유하는 부분에서 표시해 둔 마지막 특수 토큰까지 캐시를 유지하고, 나머지를 버리고, 그 지점부터만 디코딩합니다(다시 생성한 답변, 편집한 마지막 메시지). 표시는 재사용한 턴의 새 부분이 시작되는 곳, 디코딩한 각 부분의 마지막 특수 토큰 8개, 그리고 샘플링된 조각이 특수 토큰의 텍스트와 정확히 같은 곳에 기록되므로, 유지되는 부분에는 이전 답변에서 모델이 샘플링한 토큰이 포함될 수 있습니다. 메모리에 남아 있는 것이 없는 턴(첫 번째 턴, 잘린 답변 다음의 턴, 또는 `reusesPromptCache` 설정이 꺼진 경우)은 이전과 같이 표시 없이 한 번의 디코딩으로 프리필합니다. llama.cpp의 결과는 프롬프트를 배치로 나누는 방식에 따라 달라지기 때문입니다. 따라서 첫 번째 답변을 다시 생성하면 다시 프리필합니다. 순환 상태가 있는 모델(Mamba, RWKV, 그리고 Qwen 3.5, Qwen4, LFM2 같은 하이브리드 모델)은 캐시의 일부를 버릴 수 없습니다. 이러한 모델은 프롬프트가 캐시에 정확히 이어질 때만 캐시를 유지하고, 그렇지 않으면 전체를 다시 프리필합니다. 또한 모든 프롬프트 또는 프롬프트의 새 부분을 표시 없이, 특수 토큰에서 나누지 않고 디코딩합니다(긴 프롬프트는 여전히 배치로 나뉩니다). 이러한 모델은 GGUF 헤더의 아키텍처로 구분합니다. 목록에 없는 아키텍처에서는 메모리가 자르기를 처음 거부하면 그때부터 표시하지 않습니다. 단, 파일에 슬라이딩 윈도가 있으면 예외입니다. 스크립트로 만든 캐시로만 확인했으며, 실제 모델로는 아직 실행하지 않았습니다. 다음과 같은 그 밖의 경우에는 이전과 같이 캐시를 비운 후 프롬프트 전체를 다시 프리필합니다.
  - `maxTokens`, `shouldStop`, 취소 또는 백그라운드 전환으로 답변이 잘렸거나 턴이 실패한 경우
  - 대화 기록에 답변이 반환된 그대로 들어 있지 않은 경우(Tonamox의 기록 관련 메서드는 반환된 그대로 저장함). 단, 두 프롬프트가 공유하는 부분에 표시해 둔 특수 토큰이 있으면 예외입니다.
  - 대화 기록의 시작 부분이 바뀐 경우. 컨텍스트 초과로 이전 턴보다 더 많은 오래된 기록을 잘라내는 턴은, 두 프롬프트가 공유하는 부분에 표시해 둔 특수 토큰이 없으면 다시 프리필합니다. `chat(_:in:)` 메서드의 `maxContextTokens` 창은 남겨 둘 가장 오래된 턴의 위치를 최대 4턴 간격에 맞추므로, 위치가 이동하기 전까지는 시작 부분이 그대로 유지되고 위치가 이동하는 턴에서만 캐시를 재사용하지 못합니다.
  - 이전 어시스턴트 턴을 다시 쓰는 템플릿(Qwen3는 `<think>` 블록을 제거함). 예외는 위와 같습니다.
  - 특수 토큰 유형이 없는 GGUF, 그리고 나머지를 디코딩하는 동안 발생한 모든 오류(컨텍스트 초과 포함)

  제약이 있는 호출은 자체 클라이언트에서 실행되며 캐시를 그대로 둡니다. 재사용한 턴은 답변의 토큰을 샘플링된 그대로, llama.cpp가 하나씩 계산한 그대로 유지합니다. 전체 프리필은 답변 텍스트를 다시 토큰화하고(항상은 아니지만 대개 같은 토큰이 됨) 한 배치로 계산합니다. 따라서 온도 0에서도 재사용한 턴은 전체 프리필과 다른 토큰을 가끔 선택할 수 있습니다. 온도 0에서 측정한 결과는 다음과 같습니다. Qwen2.5-0.5B Q4_K_M에서는 10턴 대화 두 개의 답변이 동일했고, 컨텍스트 1024에서 실행한 22턴 대화에서는 재사용한 17개 턴 중 답변 1개가 달랐습니다. 이 답변의 프롬프트는 어느 쪽이든 토큰이 같았으므로, 이 경우에는 계산 방식이 차이를 만들었습니다. SmolLM2-360M에서는 세 대화 모두 답변이 동일했습니다(`GGUFPromptReuseLiveTests`).
- **비용:** 전체 프리필 시간은 대화 기록의 길이에 비례하여 늘어납니다. M1 Pro에서 Qwen2.5-0.5B Q4_K_M을 사용했을 때 3038토큰의 기록에 1.28초가 걸렸습니다(토큰당 약 0.42 ms, 다른 빌드가 실행 중일 때 측정). 더 큰 모델은 그에 비례하여 더 오래 걸립니다. 재사용한 턴은 새 부분만 디코딩합니다. 약 2,400토큰의 시스템 프롬프트 다음에 첫 번째 조각이 나올 때까지의 시간은 10턴 동안 759–887 ms가 아니라 48–81 ms로 유지되었고, 10턴에 걸린 시간은 15.2초가 아니라 8.5초였습니다(같은 모델과 컴퓨터, 턴마다 새 토큰이 2,487–2,842개가 아니라 16–20개, `GGUFPromptReuseLiveTests`).
- **잘린 답변:** `maxTokens`, 취소 또는 백그라운드 전환으로 끝난 답변은 다음 턴에 영향을 주지 않습니다. 디코딩은 자체 작업에서 실행되므로 호출은 즉시 반환됩니다. 다음 턴은 그 디코딩이 멈출 때까지(길어야 토큰 하나, 또는 프롬프트에서 이미 GPU에 넘긴 부분까지. 전문가 캐시를 사용하면 프롬프트의 현재 청크까지) 기다린 다음, 대기열에 남은 토큰을 비웁니다.
- **도구를 사용하면** 턴은 **라운드** 단위로 실행됩니다. 라운드 하나는 답변 하나가 요청하는 모든 호출입니다. 호출은 모델이 쓴 순서대로 실행되고, 모델은 그 결과를 받아 다시 답변합니다. 턴은 도구를 요청하지 않는 답변, 잘린 답변, 또는 `toolLoop.maxToolRounds` 라운드(기본값 1, 이전과 같은 라운드 수) 후에 도구를 요청하는 답변에서 끝납니다. 이 마지막 호출은 실행되지 않으며, `ToolEvent.roundLimitReached` 이벤트와 `lastToolTurn.skipped` 속성으로 보고됩니다. 모든 라운드는 턴의 `maxTokens` 값을 공유합니다([도구 호출]({{ '/api/core' | relative_url }}#tool-calling-gguf-and-mlx) 참고). 어떤 코드가 호출을 읽는지는 모델에 호출을 어떤 형식으로 쓰도록 요청하는지에 따라 다릅니다.
  - **`<tool_call>` 태그**로 JSON(`<tool_call>{"name": …, "arguments": {…}}</tool_call>`) 또는 `<function=name><parameter=key>value</parameter></function>` 텍스트를 감싸는 형식입니다. 도구를 지원하지 않는 템플릿(추가된 도구 지시에 따라 JSON 형식을 사용)과, 두 방식 중 하나로 호출을 쓰는 템플릿이 해당합니다. 후자의 예는 Qwen2.5(JSON)와 Qwen4(`<function=…>`)의 템플릿이며(Qwen3.5와 LFM3의 템플릿도 같은 형식으로 쓰지만 테스트하지 않음), 로드할 때 예시 호출을 렌더링하여 확인합니다. Qwen3-Coder의 템플릿처럼 `<think>`가 없는 `<function=…>` 템플릿은 모델이 `<tool_call>` 태그를 생략할 수 있으므로 LocalLLMClient의 파서에 맡깁니다(다음 항목). 턴은 도구가 없는 턴과 마찬가지로 Tonamox의 자체 컨텍스트에서 실행되며, Tonamox의 파서가 호출을 읽습니다. 답변에 있는 모든 호출이 실행되며, 같은 도구를 두 번 호출해도 마찬가지입니다. 온전한 호출 하나가 아닌 `<tool_call>` 블록은 그 뒤의 모든 내용과 함께 표시되는 텍스트에 남고, 인수가 인용한 호출일 수 있으므로 그 텍스트 안의 어떤 것도 실행되지 않습니다. 인수는 키를 정렬한 JSON으로 도구에 전달됩니다. `<function=…>` 형식에서는 도구가 문자열로 선언한 매개변수는 텍스트를 그대로 유지하고, 그 밖의 값은 JSON으로 읽으며(`True`, `False`, `None`도 포함) JSON이 아니면 문자열로 전달합니다. 이 경로에서 `<function=…>` 형식을 실제 모델로 실행한 적은 없습니다. 라운드는 `<tool_call>` 텍스트를 포함하여 모델이 쓴 그대로의 답변과, 그 뒤에 이어지는 결과별 도구 턴 하나씩으로 대화에 추가됩니다. 도구 턴을 자체 형식으로 렌더링하는 템플릿(Qwen2.5의 템플릿)에서는 다음 답변의 프롬프트가 답변 뒤에서 특수 토큰으로 이어지므로 KV 캐시를 확장합니다(**KV 캐시 재사용** 참고). 이는 다음 라운드가 실행될 수 있는 동안에만 해당합니다. 허용된 마지막 라운드 다음의 답변(기본값 1에서는 첫 번째 라운드 다음의 답변)은 도구 지시 없이 전송되며 다시 프리필합니다. 도구를 지원하지 않는 템플릿(SmolLM2와 Gemma 3의 템플릿)에서는 각 라운드의 결과가 특수 토큰이 아니라 줄바꿈 다음에 답변의 어시스턴트 턴에 추가되므로, 어떤 라운드도 캐시를 확장하지 않습니다. Qwen4도 추론(reasoning)을 포함한 답변 다음에는 캐시를 확장하지 않습니다. 템플릿이 그 추론을 다르게 배치하기 때문입니다. 대화에는 턴의 답변만 유지되므로, 라운드가 있는 턴은 다음 턴이 확장할 수 있는 것을 남기지 않습니다. 이러한 프롬프트는 캐시와 공유하는 부분에 표시해 둔 특수 토큰이 없으면 다시 프리필합니다(**변경된 프롬프트 이어서 처리** 참고). `maxTokens` 값에는 호출을 포함하여 모델이 쓰는 모든 토큰이 포함됩니다. 답변이 잘리면 도구가 없을 때와 마찬가지로 디코딩이 중단됩니다.
  - **다른 형식**(예: Llama 3.1, Mistral, Gemma 4의 형식과, `<tool_call>` 밖에서 인수를 XML로 쓰는 템플릿)은 LocalLLMClient의 `LlamaClient` 타입과 그 파서에서 실행되며, 렌더링 방식은 같고 라운드마다 빈 상태에서 시작합니다. 즉, 라운드마다 대화 전체를 다시 프리필합니다. LocalLLMClient는 답변 하나에서 도구 이름마다 첫 번째 호출만 유지하며(0.5.0의 `LlamaClient.swift:119-124`), `maxTokens` 값에는 표시되는 텍스트만 포함됩니다. 이 클라이언트는 아무도 취소할 수 없는 작업에서 디코딩합니다. 따라서 도중에 잘린 답변은 즉시 반환되지만, **다음** 턴은 그 디코딩이 생성을 끝내거나 컨텍스트를 가득 채울 때까지 기다립니다(0.5B 모델에서 몇 초). `unload()` 메서드를 호출한 후에도(메모리에서 제거되는 경우 포함) 모델은 그 디코딩이 끝날 때까지 메모리에 남습니다. 따라서 그 사이에 다시 로드하면 사본 두 개가 메모리에 있게 되며, 디코딩이 끝나기 전에 종료되는 프로세스는 `ggml_metal_device_free` 함수에서 비정상 종료됩니다.
  - **오류:** 도구에서 발생한 오류, 디코딩할 수 없는 인수, 알 수 없는 도구 이름은 `{"error": "…"}` 형식으로 모델에 전달되고 턴은 계속됩니다. `ToolLoopOptions(toolErrors: .failTurn)` 옵션을 사용하면 턴에서 대신 오류가 발생합니다. 이때의 오류는 도구 자체의 오류, LocalLLMClient의 `ToolError.argumentDecodingFailed` 또는 `LLMError.invalidParameter`입니다. 도구가 실행되는 동안 턴을 취소하면 도구의 작업이 취소되고 `CancellationError` 오류가 발생합니다.
  - **모델에 전달되는 내용:** 도구의 출력은 키를 정렬한 JSON으로 전달됩니다(출력에 `Date`처럼 JSON으로 나타낼 수 없는 값이 있으면 키로 정렬한 `key: value` 쌍). `tools`를 언급하는 채팅 템플릿(예: Qwen2.5의 템플릿)에서는 각 결과가 템플릿 자체 형식의 `tool` 턴이 되고, LocalLLMClient 경로에서는 답변의 호출이 `tool_calls`가 있는 어시스턴트 턴이 됩니다. 다른 템플릿과, 자체 형식으로 렌더링할 때 오류가 발생하는 템플릿에는 각 라운드가 어시스턴트 턴 하나로 전달됩니다. 답변의 호출을 `<tool_call>` 텍스트로 넣고, 이어서 각 결과를 `<tool_response>` 태그로 감싸 넣습니다(LocalLLMClient가 결과를 감싸는 방식). 따라서 Gemma 3의 템플릿처럼 사용자 턴과 어시스턴트 턴이 번갈아 나와야 하는 템플릿도 이를 받아들입니다. LocalLLMClient 자체의 재개 기능은 결과만 보냅니다. 결과 다음에는 다른 라운드가 실행될 수 있는 동안에만 도구 지시(호출 형식과 도구 목록, 키를 정렬함)를 다시 보냅니다. `tools`를 언급하지 않는 템플릿에서는 이 지시가 유일한 도구 목록이므로, 이를 통해 이후 라운드에서 다른 도구로 넘어갈 수 있습니다.
  - **제한:** 모든 라운드의 프롬프트는 첫 번째 라운드와 같은 방식으로 잘라내지만, 최신 사용자 턴과 그 이후의 라운드는 항상 유지됩니다. 따라서 도구 출력이 컨텍스트에 비해 너무 크면 턴이 `LLMError.failedToDecode` 오류로 실패합니다.

---

## 제약 생성(GGUF 전용)
{: id="constrained-generation-gguf-only" }

`chat` 및 `stream` 메서드는 선택 사항인 `constraint:` 인수를 받으며, llama.cpp의 샘플러가 토큰마다 이 제약을 적용합니다.

```swift
let llm = try await ModelManager.shared.load(.qwen35_4b_gguf)

let json = try await llm.chat(
    "Return a JSON object with name and age for: Ana, 31.",
    maxTokens: 128,
    constraint: .json                                    // a JSON object at the root
)
let verdict = try await llm.chat(
    "Is 4 even? Answer yes or no.",
    maxTokens: 8,
    constraint: .grammar(gbnf: #"root ::= "yes" | "no""#)  // root defaults to "root"
)
```

| 백엔드 | `constraint:` |
|---------|---------------|
| `LlamaCppBackend` | 적용됨 |
| `MLXBackend` | `GenerationConstraintError.unsupportedBackend(.mlx)` 오류 발생 |
| `LayerStreamingBackend` | `.unsupportedBackend(.layerStreaming)` 오류 발생 |
| `RemoteBackend` | `.unsupportedBackend(.remote)` 오류 발생 |

`.json` 값은 LocalLLMClient에 포함된 `json.gbnf` 문법을 사용하며, 이 문법의 루트는 객체입니다. 비어 있거나 llama.cpp가 거부하는(구문 오류, 정의되지 않은 규칙, `root`라는 이름의 규칙 없음, 왼쪽 재귀) `.grammar` 값은 `GenerationConstraintError.invalidGrammar(root:)` 오류를 발생시킵니다.

### 호출마다 자체 클라이언트를 사용하는 이유
{: id="why-each-call-gets-its-own-client" }

llama.cpp는 컨텍스트를 만들 때 문법을 고정하므로, 로드된 모델의 컨텍스트에는 문법을 적용할 수 없습니다. `LlamaCppBackend`는 제약이 있는 각 호출을 같은 GGUF 파일로 만든 짧게 유지되는 전용 클라이언트에서 실행합니다.

- **컨텍스트:** 렌더링된 프롬프트의 UTF-8 바이트 수 + `maxTokens` + 256을 256의 배수로 올림한 값입니다(llama.cpp도 어차피 이 배수로 맞춤). 상한은 `HardwareAnalyzer.recommendedContextWindow(for:)` 메서드의 값이며, 창을 직접 선택했거나 모델이 전문가를 저장 공간에 두는 방식(expert offload)을 사용하면 해당 창입니다. 토큰 하나는 절대 1바이트 미만을 나타내지 않으므로, 상한보다 작을 때는 프롬프트가 항상 들어갑니다. 그 대신 필요한 것보다 많이 예약하게 됩니다. 영어 텍스트는 토큰당 평균 몇 바이트이기 때문입니다. 상한이 적용되면 답변이 끝나기 전에 창이 가득 찰 수 있으며, 이때 생성은 오류 없이 중단되어 `maxTokens` 값에 도달했을 때처럼 출력이 잘립니다.
- **샘플링:** 인스턴스의 온도와 top-p, 로드된 모델의 스레드 수를 사용합니다. 도구는 사용하지 않습니다.
- **실행 순서:** 한 백엔드에 대한 호출은 제약이 있든 없든 도착한 순서대로 차례를 기다립니다. 전용 클라이언트는 호출이 반환되기 전에 해제되며, 로드된 모델의 컨텍스트는 절대 건드리지 않습니다. 차례가 오기 전에 취소된 호출은 디코딩하지 않고 `CancellationError` 오류를 발생시킵니다. 제약이 있는 호출이 시작될 때 중간에 잘린 대화 턴이 아직 마지막 토큰을 처리하고 있을 수 있습니다(도구를 사용하면 생성이 끝날 때까지 디코딩). 이때 제약이 있는 호출은 자체 컨텍스트에서 그 턴과 겹쳐 실행됩니다.

M1 Pro(32 GB, macOS 26.7.1)에서 Qwen2.5-0.5B-Instruct Q4_K_M(491 MB), ~150바이트 프롬프트, `maxTokens: 128`, 생성된 토큰 ~26개로 측정했습니다(전용 컨텍스트는 768토큰, 기본 세션은 8192로 실행). 다른 빌드가 컴퓨터에 부하를 주고 있었으므로(최종 실행의 1분 부하 평균(load average)은 시작 시 146, 종료 시 182. 다른 실행에서는 기록하지 않음), 지연 시간은 상한값으로 보십시오.

| | 측정값 |
|---|---|
| 전용 클라이언트 만들기, 파일이 페이지 캐시에 있고 기본 세션이 로드된 상태 | 중앙값 238 ms(220–281, n=7). 부하가 더 클 때 450 ms |
| 새 프로세스에서 처음 만들기, GGUF가 페이지 캐시에 없음 | 549–1133 ms(n=3) |
| 새 프로세스에서 처음 만들기, GGUF가 페이지 캐시에 있음 | 260–499 ms(n=3) |
| `chat(constraint: .json)` 처음부터 끝까지 | 중앙값 1.56초(부하가 더 클 때 2.78초). 제약이 없는 같은 `chat` 호출은 0.25초(0.31초) |
| 문법 샘플링만 | 제약이 없는 디코딩에 더해 생성된 토큰당 ~66–74 ms |
| 만든 직후의 전용 클라이언트(생성 전) | 768토큰 창에서 +10 MB. 기본 세션의 8192토큰 창을 사용했다면 +94 – +97 MB |
| 제약이 있는 호출당 최대 메모리, 로드된 세션 대비 | 첫 번째 호출 +145 – +157 MB. 이후 호출 +82 – +152 MB |
| 제약이 있는 호출 20회 후 프로세스의 메모리 사용량 | 로드된 세션 대비 +94 – +141 MB. ~13회 호출 후 더 늘지 않음(두 번의 실행 모두) |

제약이 있는 호출에서 대부분의 시간은 클라이언트를 만드는 데가 아니라 문법 샘플링에 쓰입니다. 고정된 버전의 클라이언트는 토큰마다 전체 어휘(여기서는 152k 토큰)에 문법을 두 번 적용하며, 클라이언트를 재사용하더라도 정상적으로 작동하는 한 번의 호출에서 같은 비용이 듭니다. 호출이 끝난 후 남는 메모리 사용량은 할당자가 재사용을 위해 보관하는 해제된 메모리입니다(`vmmap`은 이를 비어 있는 `MALLOC_LARGE`/`MALLOC_SMALL` 영역으로 표시하며, `malloc_zone_pressure_relief` 함수는 이를 전혀 반환하지 않음). 이 사용량은 더 늘지 않지만, iOS에서는 jetsam 한도에 포함되며 호출당 최대 메모리도 마찬가지입니다.

### 제한
{: id="limits" }

- `maxTokens` 값에 도달하면 여전히 출력이 잘리며, 잘린 JSON 객체는 파싱할 수 없습니다. 객체 전체에 필요한 만큼 값을 정하십시오. 컨텍스트 상한에 도달해도 마찬가지로 오류 없이 잘립니다.
- 제약이 있는 호출을 취소하면 `CancellationError` 오류가 발생하며, 일부만 생성된 출력은 절대 반환되지 않습니다.
- 프롬프트는 제약이 없는 호출과 마찬가지로 모델의 채팅 템플릿으로 렌더링되며 시스템 프롬프트는 자체 턴에 들어가지만, 도구 지시는 포함되지 않습니다.
- `chat(_:systemPrompt:maxTokens:constraint:)` 및 `stream(_:systemPrompt:maxTokens:constraint:)` 메서드만 제약을 받으며, 대화 기록 및 비전 경로는 받지 않습니다. `TonamoxSession` 타입은 프로필의 `outputSchema` 스키마를 위해 내부적으로 제약을 사용합니다(아래 참고).

### 스키마 문법
{: id="schema-grammars" }

`outputSchema` 스키마가 있고 도구가 없는 프로필에서 `TonamoxSession` 타입은 복구를 포함한 모든 생성을 위의 제약 생성 경로로 실행하며, 컴파일된 스키마로 Tonamox가 만든 GBNF 문법을 사용합니다. 검증과 복구는 여전히 모든 답변에 적용됩니다. MLX와 레이어 단위 실행에서는 검증만 수행하며, `TonamoxSession.usesSchemaGrammar = false`로 설정한 경우도 마찬가지입니다. 문법이 강제하는 항목은 [API 레퍼런스]({{ '/api/core' | relative_url }}#schema-grammars)에 나와 있습니다.

같은 M1 Pro(32 GB, macOS 26.7.1)에서 `GGUFSchemaGrammarLiveTests` 테스트로 측정했습니다. 온도 0, 사람 스키마(`name`, 그리고 `minimum: 0` 조건이 있는 `age`), 한 문장으로 된 프롬프트 4개, `maxRepairAttempts = 0`, 모델마다 2회 실행 조건입니다. 시간은 `stream` 호출당 실제 경과 시간입니다. 다른 빌드가 컴퓨터에 부하를 주고 있었으므로(1분 부하 평균은 첫 번째 Qwen 실행 후 5.5, 두 번째 실행들 후 27–29이며, 두 번째 실행의 시간은 괄호 안에 표시), 상한값으로 보십시오.

| 모델 | 문법 사용 | 검증만 |
|---|---|---|
| Qwen2.5-0.5B-Instruct Q4_K_M(어휘 152k 토큰) | 1.00–1.35초(1.11–2.93초). 답변 4개 중 4개가 스키마를 따름. 12–18토큰 | 0.41–0.60초(0.45–0.69초). 4개 중 4개가 스키마를 따름. 답변 동일 |
| SmolLM2-360M-Instruct Q4_K_M(어휘 49k 토큰) | 0.54–0.60초(1.08–1.66초). 4개 중 4개가 스키마를 따름. 18–20토큰 | 0.82–0.92초(1.54–2.32초). 4개 중 0개가 스키마를 따름. 각 답변(58–61토큰)이 스키마를 되풀이함 |

스키마 문법의 메모리는 측정하지 않았습니다. 위의 호출당 최대 메모리는 `.json`에서만 측정한 것입니다.

- 문법은 멤버의 순서를 고정하므로(필수 속성은 `required` 순서), 답변의 시작이 모델이 제약 없이 쓰는 내용과 다를 수 있습니다. `required: ["age", "name"]`에서는 두 모델 모두 `age`를 먼저 썼습니다.
- `maxTokens` 값에 도달하면 여전히 답변이 잘리며, 문자열, 숫자, 자유 형식 객체는 그때까지 계속될 수 있습니다. 스키마 `{}`로 개방형 프롬프트를 실행했을 때 Qwen2.5-0.5B는 `maxTokens` 값(200)에 도달할 때까지 멤버를 반복했습니다. 잘린 답변은 검증에 실패하며 복구됩니다.
- 문법으로 표현할 수 없는 제한(`maximum`, 64를 초과하는 길이)에는 여전히 복구 비용이 듭니다.

---

## 레이어 단위 실행 백엔드
{: id="layer-streaming-backend" }

전체를 한 번에 로드하기에는 너무 크지만 레이어 단위 실행 조건(`.streamingRequired`)을 통과하는 `.gguf` 모델에 사용됩니다. Mac에서만 사용합니다. iPhone, iPad, Vision Pro에서는 호환성 검사와 모델 추천이 이러한 모델을 실행할 수 없는 것으로 표시하며, `ModelManager.load` 메서드가 다운로드 전에 거부합니다([적합도 등급]({{ '/guide/models' | relative_url }}#fit-levels) 참고). 아래의 iPhone 수치는 백엔드 자체를 설명하는 것이며, Tonamox는 iPhone에서 이 백엔드를 사용하지 않습니다.

**작동 방식:**

일반적인 LLM 로드 방식은 추론을 시작하기 전에 모델 전체를 RAM으로 읽습니다. 6 GB iPhone(메모리 한도를 늘리는 권한(increased-memory-limit)이 있으면 앱에 ~3 GB, 없으면 ~1.5 GB이며 후자에서는 8B가 거부됨)에서 4.7 GB인 Llama 3.1 8B 파일은 비정상 종료 없이 전체를 로드할 수 없습니다.

레이어 단위 실행은 **mmap**을 사용합니다. OS는 파일을 가상 주소 공간에 매핑하지만 실제로 접근한 페이지만 로드합니다. 추론은 한 번에 트랜스포머 레이어 하나씩 처리합니다.

```
Disk (GGUF file)
  → OS page cache (mmap, demand-paged)
    → Current layer weights (~130 MB)
    → Next layer prefetch (~130 MB)
    → Embedding table (~130 MB)
    → KV cache (~128 MB at 1024 ctx, ~256 MB at the 2048 default, GQA)
    → Activations + overhead (~80 MB)
─────────────────────────────────────
Total peak footprint: small and roughly constant, whatever the model's size
```

**특징:**
- 기기에서는 모든 레이어를 Metal GPU로 실행하고(llama.cpp의 기본값), 시뮬레이터에서는 CPU만 사용합니다. 가중치를 mmap으로 매핑하므로(`use_mmap = true`) 상주 메모리가 적게 유지됩니다.
- 컨텍스트 창: iOS에서 2048토큰(macOS에서 4096)이며, 로드할 때 정해집니다. 250 MB의 여유분을 제외한 여유 메모리가 512 MB 이하이면 1024로, 256 MB 이하이거나 OS가 알 수 없음으로 보고하면 512로 줄입니다. 메모리가 부족하면(여유 메모리가 250 MB 미만이거나 알 수 없음) 답변도 256토큰으로 제한됩니다.
- [성능 측정]({{ '/guide/benchmarks' | relative_url }}) 페이지의 iPhone과 iPad에서 초당 약 2–6토큰(예시 수치이며, Mac에서는 측정하지 않음)
- `MemoryBudgetManager` 타입은 32토큰마다 사용 가능한 메모리(iOS에서는 `os_proc_available_memory()`, macOS에서는 커널 VM 통계)를 확인하고, 메모리가 위험한 수준이 되면 일찍 중단합니다.

**사용되는 경우:** Mac에서 `HardwareAnalyzer` 타입이 `.streamingRequired` 등급으로 평가한 GGUF 모델에 `ModelManager.load` 메서드를 호출할 때입니다.

### 메모리 예산(6 GB iPhone에서 7B Q4_K_M)
{: id="memory-budget-7b-q4_k_m-on-6-gb-iphone" }

| 구성 요소 | RAM 사용량 |
|-----------|-----------|
| iOS 시스템 | ~2.5 GB |
| 앱이 사용할 수 있는 예산 | ~1.5 GB |
| 현재 레이어(Q4) | ~130 MB |
| 다음 레이어 미리 가져오기 | ~130 MB |
| 임베딩 테이블 | ~130 MB |
| KV 캐시(컨텍스트 1024–2048, GQA, KV 헤드 8개) | ~128–256 MB |
| 활성화 값 + 오버헤드 | ~80 MB |
| 안전 여유분 | ~250 MB |
| **앱 전체 최대 메모리** | **컨텍스트 1024에서 ~0.85 GB, 2048에서 ~1 GB(250 MB 여유분 포함)** |

### GQA를 고려한 KV 캐시
{: id="gqa-aware-kv-cache" }

최신 모델은 GQA(Grouped-Query Attention)를 사용합니다. 전체 어텐션을 가정한 단순한 추정값에 비해 KV 캐시 크기가 크게 줄어듭니다.

| 모델 | 레이어 | KV 헤드 | 헤드 차원 | KV 캐시(컨텍스트 2048, FP16) |
|-------|--------|----------|----------|--------------------------|
| Qwen3.5 4B (GGUF) | 33(이 중 8개만 KV 캐시 사용) | 4 | 256 | ~114 MB(그중 50 MB는 고정 상태) |
| Granite 4.2 3B (GGUF) | 40 | 8 | 64 | ~160 MB |
| MiniCPM5 2B | 42 | 2 | 128 | ~84 MB |
| Security SLM 1.5B | 28 | 2 | 128 | ~56 MB |

`model.estimatedKVCacheGB(contextLength:)` 메서드는 이 공식(`4 × layers × KV heads × head dim × context`바이트)을 카탈로그의 메타데이터에 적용하여 위의 수치를 반환합니다. `kvLayers` 값이 있는 항목은 레이어 유형별로 합산합니다([모델 › 레이어 유형별 KV 캐시]({{ '/guide/models' | relative_url }}#kv-cache-per-layer-type-and-mixtures-of-experts) 참고).

---

## macOS와 iOS의 차이점
{: id="macos-vs-ios-differences" }

| | macOS | iOS |
|---|---|---|
| GGUF 백엔드 | 적합도에 따라 결정: 메모리에 맞으면 `LlamaCppBackend`, 아니면 `LayerStreamingBackend` | 메모리에 맞으면 `LlamaCppBackend`, 아니면 로드를 거부함. ~3 GB(권한이 있는 6 GB iPhone)에서 카탈로그의 GGUF 중 가중치가 ~2.5 GB 이하인 모델은 전체를 로드하고 더 큰 모델은 거부함(Inkling 2 Mini는 전문가를 CPU에 두고 로드함) |
| GPU 레이어 | 모두(llama.cpp의 기본값) | 기기에서는 모두, 시뮬레이터에서는 0 |
| 컨텍스트 창 | 전체 로드: 메모리로 계산, 1024–32768. 레이어 단위 실행: 4096, 메모리가 부족하면 1024/512로 줄임 | 메모리로 계산, 1024–8192 |
| 스레드 | ≤8(전체 로드) / ≤6(레이어 단위 실행) | ≤4 |
| 실행 가능한 최대 모델 | 70B(64 GB Mac의 예산 추정값 ~48 GB에서 전체 로드) | 가중치가 ~5.3 GB 이하인 카탈로그의 GGUF(`iphone-17-pro` 추정값 ~6.4 GB에서 전체 로드). ~3 GB에서는 ~2.5 GB 이하. 전문가 혼합 모델은 전문가를 CPU에 두면 더 클 수 있음 |
| 백그라운드 추론 | 계속됨 | 백그라운드로 전환되면 취소됨. 호출은 그때까지의 텍스트를 담은 `GenerationInterrupted` 오류를 발생시킴 |

---

## 백그라운드 수명 주기(iOS)
{: id="background-lifecycle-ios" }

`BackgroundLifecycle.shared` 인스턴스는 모델이 로드될 때 관찰을 시작합니다. `didEnterBackground` 알림을 받으면 실행 중인 모든 생성을 취소하고, `willEnterForeground` 알림을 받을 때까지 새 생성을 거부합니다. 두 경우 모두 `GenerationInterrupted` 오류가 발생합니다(`reason == .appBackgrounded`, `partialText` = 그때까지의 텍스트).

- **MLX:** 다음 토큰에서 중단됩니다.
- **GGUF**(전체 로드 및 레이어 단위 실행): 호출이 즉시 반환됩니다. LocalLLMClient는 `willResignActive` 알림부터 토큰과 토큰 사이에서 llama.cpp를 일시 정지합니다. 취소된 답변은 다시 디코딩하지 않고 거기서 중단됩니다. 도구를 사용하는 LocalLLMClient의 `LlamaClient` 타입은 예외입니다. 일시 정지된 디코딩이 `didBecomeActive` 알림 후에 계속되고, 해당 모델의 다음 턴은 그 디코딩이 끝나기를 기다립니다. 자체 컨텍스트에서 실행되는 제약이 있는 호출은 그 디코딩과 겹쳐 실행될 수 있습니다.

백그라운드로 전환될 때 메모리도 해제하려면 다음과 같이 하십시오.

```swift
// Evicts every model except the most recently used (ModelManager.shared.evictAllButMostRecent()).
BackgroundLifecycle.shared.aggressiveMemorySaving = true
```

macOS나 visionOS에서는 아무것도 취소되지 않습니다. 자세한 내용과 직접 켜야 작동하는 `DeviceConditions` 보호 기능(발열, 저전력 모드, 배터리)은 [메모리 관리]({{ '/guide/memory' | relative_url }}#background-lifecycle-ios) 페이지를 참고하십시오.
