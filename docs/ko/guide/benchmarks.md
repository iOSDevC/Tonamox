---
layout: docs
title: 성능 측정
description: "Tonamox의 성능 측정 결과입니다. iPhone, iPad, Mac에서의 초당 토큰 수, RAM 사용량, 첫 토큰 지연 시간을 다룹니다."
lang: ko
source_rev: 16960993134a473cdde737f64f8f679b6b4186c6
source_hash: 70aad23b1f5c66b1
source_date: "2026-12-25"
search_exclude: true
---

# 성능 측정
{: .no_toc id="benchmarks" }

Apple 기기에서 실행한 온디바이스 LLM 추론의 예시 성능 수치입니다.

{: .note }
> 아래의 기기별 표는 이 문서의 첫 번째 버전(2026-03-31)에서 가져온 것이며 현재 릴리스에서 다시 측정하지 않았으므로 예시 수치로 취급하십시오. 표의 모델은 2026-11-26에 내장 카탈로그에서 제외되었습니다. 이 표는 GGUF에는 Q4_K_M 양자화를, MLX에는 4비트를 가정하며, 결과는 프롬프트의 복잡도와 발열 상태에 따라 달라집니다. 측정한 수치는 [M1 Pro에서 측정한 결과](#measured-on-an-m1-pro) 섹션에 있습니다.

## 목차
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## M1 Pro에서 측정한 결과
{: id="measured-on-an-m1-pro" }

MacBook Pro M1 Pro 한 대(32 GB, 사양상 대역폭 200 GB/s)에서 측정했습니다. 가중치는 Hugging Face에 있는 파일의 크기입니다.

| 모델 | 실행 엔진 | 가중치 | 디코딩 | 출처 |
|---|---|---|---|---|
| Gemma 4 12B(매개변수 11.91 B) Q8_0 | llama.cpp 빌드 9660, `llama-bench` tg64, 1회 반복 | 11.78 GiB | 12.12 tok/s(프리필 pp512: 175.69) | 자체 실행, 2026-07 |
| Qwen3-14B Q4_K_M | llama.cpp 빌드 9660, `llama-bench` tg64 | 8.38 GiB | 13.9 tok/s | [분산 추론]({{ '/guide/distributed' | relative_url }}#measured-results) |
| Qwen3-14B 4비트(`mlx-community`) | mlx-lm 0.31.3, 그리디(greedy) | 7.74 GiB | 다른 작업이 없는 실행에서 19.0–19.8 tok/s | 위와 같음 |
| Qwen3-0.6B 4비트(`mlx-community`) | mlx-lm 0.31.3, GPU 단독 사용 | 0.31 GiB | 218 tok/s | 위와 같음 |

14B MLX의 기준선은 세션마다 달라집니다. 다운로드를 동시에 진행한 실행에서는 16.6–18.5 tok/s로 측정되었고, 12.1이라는 이상값이 하나 있었습니다.

## 속도 추정
{: id="speed-estimate" }

`HardwareAnalyzer` 타입은 다운로드하기 전에 디코딩 속도를 `1 / (weights ÷ (bandwidth × 0.865) + 0.0066 s)` 식으로 예측합니다. 토큰마다 모든 가중치를 한 번씩 읽고, 여기에 대역폭이 늘어도 줄지 않는 토큰당 고정 비용이 더해집니다. 대역폭만 사용하는 공식은 가장 빠른 칩에서 이 고정 비용을 낮은 효율로 해석하며, 그러한 칩의 속도를 실제보다 높게 추정합니다(M2 Ultra, LLaMA 2 7B Q4_0: 예측값 169, 측정값 94).

두 상수는 [llama.cpp discussion #4167](https://github.com/ggml-org/llama.cpp/discussions/4167)의 M1 및 M2 행을 최소제곱법으로 맞춘 값입니다(제3자 측정, LLaMA 2 7B, 빌드 8e672ef). `EstimatorAccuracyTests` 테스트는 상대 오차가 25 %를 초과하면 실패합니다.

| 검사 기준 | 측정점 수 | 오차 |
|---|---|---|
| 자체 측정값(위의 표), 측정점별 | 4개, 그중 2개는 알려진 오차 초과 항목 | 10 % 및 0.4 %. 알려진 오차 초과 항목은 31 % 및 45 % |
| #4167의 M3 및 M4 행, 상수를 맞추는 데 사용하지 않음, 칩 등급별 중앙값 | 등급당 5–12개 | 3–10 % |
| #4167의 M1–M4 행, 칩 등급별 중앙값 | 등급당 14–24개 | 3–7 % |

자체 Mac에서 알려진 오차 초과 항목은 예상된 실패입니다. 세 번째 초과 항목이 생기면 테스트가 실패하며, 두 항목 중 하나가 25 % 이내로 들어와도 실패합니다. Qwen3-0.6B의 예측값은 119 tok/s입니다(측정값 218). 토큰당 고정된 6.6 ms가 모든 추정값의 상한을 1 / 0.0066 ≈ 151 tok/s로 제한하지만, 이 경우 MLX는 토큰당 4.6 ms가 걸렸습니다. Qwen3-14B Q4_K_M의 예측값은 18.2입니다(측정값 13.9). #4167에서 M5와 그 이후 칩의 행은 제외됩니다. `HardwareProfile`에 아직 이러한 칩의 대역폭이 없어 추정값이 `nil`이기 때문입니다. 더 새로운 빌드(c1d0e7a)로 측정한 이 행들은 토큰당 비용이 더 작습니다. 공식은 M5 Max 및 Ultra의 속도를 최대 44 %(중앙값 31 %) 낮게 추정합니다.

이 검사는 모든 측정점의 크기를 `experts` 없이 계산하므로 밀집(dense) 모델의 경로만 다룹니다. `experts` 항목이 있는 전문가 혼합(MoE) 모델은 토큰 하나가 읽는 바이트만 비용으로 계산하며, 그 추정값은 보정되지 않은 범위입니다([모델 › 레이어 유형별 KV 캐시]({{ '/guide/models' | relative_url }}#kv-cache-per-layer-type-and-mixtures-of-experts) 참고).

---

## 텍스트 생성 — 초당 토큰 수
{: id="text-generation--tokenssecond" }

### MLX 백엔드(Apple Silicon GPU)
{: id="mlx-backend-apple-silicon-gpu" }

| 모델 | iPhone 15 | iPhone 15 Pro | M1 iPad Pro | M3 MacBook Air | M3 Pro Mac |
|-------|-----------|---------------|-------------|----------------|------------|
| Qwen3 0.6B | ~40 tok/s | ~50 tok/s | ~55 tok/s | ~70 tok/s | ~90 tok/s |
| Qwen3 1.7B | ~22 tok/s | ~30 tok/s | ~35 tok/s | ~45 tok/s | ~60 tok/s |
| Qwen3 4B | ~10 tok/s | ~14 tok/s | ~18 tok/s | ~25 tok/s | ~38 tok/s |
| Llama 3.2 3B | ~18 tok/s | ~24 tok/s | ~28 tok/s | ~40 tok/s | ~55 tok/s |

### llama.cpp 백엔드 — 전체 로드(macOS)
{: id="llamacpp-backend--full-load-macos" }

| 모델 | M1 Pro 16 GB | M2 Max 32 GB | M3 Pro 36 GB | M2 Ultra 96 GB |
|-------|-------------|-------------|-------------|----------------|
| Llama 3.1 8B | ~12 tok/s | ~18 tok/s | ~22 tok/s | ~35 tok/s |
| Mistral 7B | ~14 tok/s | ~20 tok/s | ~25 tok/s | ~38 tok/s |
| Qwen 2.5 7B | ~13 tok/s | ~19 tok/s | ~23 tok/s | ~36 tok/s |
| Llama 3.1 70B | — | — | ~4 tok/s | ~12 tok/s |

### 레이어 단위 실행 백엔드(iOS)
{: id="layer-streaming-backend-ios" }

| 모델 | iPhone 15(6 GB) | iPhone 15 Pro(8 GB) | iPad Pro M2(8 GB) |
|-------|-----------------|---------------------|-------------------|
| Llama 3.1 8B | ~2–3 tok/s | ~3–4 tok/s | ~4–5 tok/s |
| Mistral 7B | ~3–4 tok/s | ~4–5 tok/s | ~5–6 tok/s |
| Qwen 2.5 7B | ~2–3 tok/s | ~3–4 tok/s | ~4–5 tok/s |

{: .note }
> 레이어 단위 실행은 가중치를 디스크에서 필요할 때마다 페이지 단위로 읽어 오며(mmap), 기기에서는 레이어를 여전히 Metal로 실행합니다. 속도는 전체를 로드한 추론보다 느리지만, 그러지 않으면 기기에 전혀 들어가지 않을 모델을 실행할 수 있습니다. 이제 Tonamox는 이 방식을 Mac에서만 사용합니다. iPhone과 iPad에서는 이러한 모델을 거부하므로, 이 페이지의 iOS 레이어 단위 실행 수치는 예시일 뿐입니다.

---

## 최대 RAM 사용량
{: id="peak-ram-usage" }

### MLX 모델
{: id="mlx-models" }

| 모델 | 최대 RAM |
|-------|---------|
| Qwen3 0.6B | ~350 MB |
| Qwen3 1.7B | ~900 MB |
| Qwen3 4B | ~2.4 GB |
| Llama 3.2 3B | ~1.7 GB |

### GGUF — 전체 로드(macOS)
{: id="gguf--full-load-macos" }

| 모델 | 최대 RAM |
|-------|---------|
| Llama 3.1 8B | ~4.9 GB |
| Mistral 7B | ~4.3 GB |
| Qwen 2.5 7B | ~4.6 GB |

### GGUF — 레이어 단위 실행(iOS)
{: id="gguf--layer-streaming-ios" }

| 모델 | 최대 RAM(모든 기기) |
|-------|----------------------|
| Llama 3.1 8B | ~650–750 MB |
| Mistral 7B | ~600–700 MB |
| Qwen 2.5 7B | ~620–720 MB |

레이어 단위로 실행할 때의 RAM은 모델 크기와 관계없이 거의 일정합니다. OS가 디스크에서 가중치를 필요할 때마다 페이지 단위로 읽어 오기 때문입니다.

---

## 첫 토큰 지연 시간
{: id="first-token-latency" }

프롬프트를 보낸 때부터 첫 번째 토큰을 받을 때까지의 시간입니다.

| 백엔드 | 기기 | 첫 토큰 지연 시간 |
|---------|--------|-------------------|
| MLX | iPhone 15 Pro | 80–150 ms |
| MLX | M3 Mac | 40–80 ms |
| llama.cpp(전체 로드) | M3 Mac | 200–400 ms |
| 레이어 단위 실행(콜드) | iPhone 15 | 800–1500 ms |
| 레이어 단위 실행(웜) | iPhone 15 | 300–600 ms |

‘웜(warm)’은 최근 세션에서 읽은 모델 가중치의 일부가 OS의 페이지 캐시에 있는 상태입니다.

---

## 모델 로드 시간
{: id="model-load-time" }

`ModelManager.shared.load()` 호출부터 첫 추론까지의 시간입니다(다운로드 이후).

| 모델 | 콜드 로드 | 웜(RAM에 캐시됨) |
|-------|-----------|---------------------|
| Qwen3 1.7B(MLX) | ~2 s | ~0 ms |
| Qwen3 4B(MLX) | ~4 s | ~0 ms |
| Llama 3.1 8B(GGUF, 전체 로드) | ~8–12 s | ~0 ms |
| Llama 3.1 8B(GGUF, 레이어 단위) | ~1–2 s | ~0 ms |

GGUF의 레이어 단위 실행은 시작할 때 처음 몇 개의 레이어만 페이지 단위로 읽어 오므로 더 빠르게 로드됩니다.

---

## 재현 방법
{: id="how-to-reproduce" }

```swift
import Foundation
import TonamoxCore

let start = ContinuousClock.now
let llm = try await ModelManager.shared.load(.qwen35_2b_slim_text)
print("Load: \(ContinuousClock.now - start)")

for try await token in llm.stream("Write a haiku about Swift programming.") {
    print(token, terminator: "")
}

if let stats = llm.lastGenerationStats {
    print("\n\(stats.source.label): TTFT \(stats.timeToFirstToken)s, "
        + "\(stats.generatedTokens) tokens at \(stats.decodeTokensPerSecond ?? 0) tok/s")
}
```

`lastGenerationStats` 속성은 MLX의 정확한 토큰 수를 보고하며, 모든 백엔드에서 프리필과 디코딩(첫 토큰부터 마지막 토큰까지) 시간을 측정합니다. llama.cpp에서는 프롬프트 토큰 수가 추정값이고, 도구를 등록하면 생성된 토큰 수도 텍스트 길이로 추정합니다(`source == .estimated`). 같은 MLX 텍스트 모델에서 두 번째 프롬프트는 첫 번째 프롬프트의 KV 캐시를 재사용하고 공유하지 않는 부분만 프리필하므로, 전체 프리필 시간은 새로 로드한 모델에서 측정하십시오. `cachedPromptTokens` 값은 재사용한 토큰 수를 알려 주며, `prefillTokensPerSecond` 값은 나머지만 계산합니다. 시간을 측정한 스트림(`.runtime` 또는 `.measured`)에서 `decodeIntervals` 속성은 토큰 사이 간격의 p50/p95와, 전체 디코딩의 속도(지속 속도)와 비교할 수 있는 가장 빠른 1초 구간의 토큰 수(최고 속도)를 추가합니다. `.estimated`에서는 이 값이 `nil`입니다. [생성 통계]({{ '/api/core' | relative_url }}#generation-stats) 섹션을 참고하십시오.

`tonamox bench` 명령어로 턴 사이의 재사용을 확인하려면 직접 선택해야 실행되는 대화(conversation) 워크로드를 실행하십시오. llama.cpp는 재사용한 프롬프트를 토큰이 아니라 바이트 단위로 보고합니다(`CACHED` 값은 `— (N B)`로 표시됨).

```sh
tonamox bench --gguf ~/models/Qwen3-4B-Q4_K_M.gguf --workload conversation --runs 1 --max-tokens 64
```
