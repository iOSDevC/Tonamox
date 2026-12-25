---
layout: docs
title: 메모리 관리
description: "iOS와 macOS에서 Tonamox가 RAM을 관리하는 방식입니다. LRU 캐시, 메모리 압력, 메모리 부족 방지를 다룹니다."
lang: ko
source_rev: 1699133ff6f64cc45d4ee68eeb62b9ac90353b53
source_hash: 416758d39509eac9
source_date: "2026-12-25"
search_exclude: true
---

# 메모리 관리
{: .no_toc id="memory-management" }

## 목차
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## 개요
{: id="overview" }

온디바이스 LLM은 RAM을 많이 사용할 수 있습니다. Tonamox에는 메모리 부족으로 인한 비정상 종료(iOS의 jetsam)를 막는 여러 단계의 보호 장치가 있습니다.

1. **`HardwareAnalyzer`** — 메모리에 맞지 않는 모델을 표시합니다(분석만 수행). 실제로 막는 곳은 `ModelManager.load` 메서드입니다. 이 메서드는 `.tooLarge` 모델을 다운로드하거나 로드 도중 jetsam으로 종료될 위험이 생기기 **전에** `TonamoxError.modelTooLarge` 오류를 발생시켜 먼저 거부합니다. iPhone과 iPad에서는 레이어 단위로만 실행할 수 있는 GGUF도 같은 방식으로 거부하고, A13 이전의 칩에서는 모든 GGUF를 `UnsupportedGGUFChipError` 오류로 거부합니다([요구 사항]({{ '/guide/installation' | relative_url }}#requirements) 참고).
2. **`ModelManager` LRU 캐시** — RAM이 필요할 때 가장 오래전에 사용한 모델을 메모리에서 제거합니다.
3. **`MemoryBudgetManager`**(레이어 단위 실행 백엔드만 해당) — 생성하는 동안 32토큰마다 사용 가능한 메모리를 확인하고, RAM이 위험한 수준이 되면 일찍 중단합니다. OS가 *알 수 없음*으로 보고하면 ‘여유가 충분함’이 아니라 항상 **메모리 압력** 상태로 처리합니다. iOS에서는 프로세스가 jetsam 한도에 도달했거나 한도를 넘었을 때 바로 이렇게 보고합니다. 전체 로드 방식의 llama.cpp와 MLX는 생성 도중에 메모리를 확인하지 않습니다.
4. **`BackgroundLifecycle`** — iOS 앱이 백그라운드로 전환되면 실행 중인 모든 로컬 생성(텍스트 및 Core ML 이미지)을 취소하고, 앱이 돌아올 때까지 새 생성을 거부합니다. 모델이 로드될 때 설치됩니다. [백그라운드 수명 주기](#background-lifecycle-ios) 섹션을 참고하십시오.
5. **메모리 압력 리스너** — `DispatchSource.makeMemoryPressureSource` 및 `UIApplication.didReceiveMemoryWarningNotification` 신호를 받으면 사용 중이 아닌 모델을 즉시 메모리에서 제거합니다. 앱에서 마지막 모델까지 제거하도록 설정할 수도 있습니다. [메모리 압력 대응](#memory-pressure-response) 섹션을 참고하십시오.
6. **`DeviceConditions`**(직접 켜야 작동) — 발열이 위험한 수준이면 생성을 중단하고, 선택에 따라 저전력 모드이거나 배터리가 부족할 때도 중단합니다. [기기 상태](#device-conditions) 섹션을 참고하십시오.

---

## LRU 모델 캐시
{: id="lru-model-cache" }

`ModelManager.shared` 인스턴스는 가장 오래전에 사용한 항목부터 제거하는 캐시에 최대 `memoryBudget`개(공개, 읽기 전용)의 로드된 모델을 유지합니다. GGUF는 전문가의 위치, 선택한 컨텍스트 창, 전문가 캐시의 조합마다 항목 하나를 차지하며, 온도나 top-p 설정이 다른 인스턴스는 컨텍스트 및 KV 캐시와 함께 그 항목을 공유합니다. MLX 모델은 샘플링 설정마다 항목 하나를 차지하며, 각각 모델을 따로 로드합니다([샘플링]({{ '/guide/backends' | relative_url }}#sampling-temperature-and-top-p) 참고). 예산은 `ModelManager.shared`를 처음 사용할 때, 기기의 전체 RAM이 아니라 그 시점에 프로세스가 할당할 수 있는 메모리로 한 번만 계산합니다. 계산식은 `min(4, max(1, (available − 2 GB) / 1.5 GB))`이며, OS가 ‘알 수 없음’으로 보고하면 1입니다.

| 처음 사용할 때 사용 가능한 메모리 | 캐시 크기 |
|-----------|------------|
| ~4.9 GB 미만 또는 알 수 없음 | 모델 1개(모델을 전환할 때마다 메모리에서 제거) |
| ~4.9–6.4 GB | 모델 2개 |
| ~6.4–7.9 GB | 모델 3개 |
| ~7.9 GB 이상 | 모델 4개(상한) |

예산을 초과하게 되는 모델을 로드하면, 새 모델을 로드하기 전에 가장 오래전에 사용한 모델에 `unload()` 메서드가 자동으로 호출됩니다. iOS에서는 더 많은 모델이 제거될 수 있습니다. 새 모델이 기존 모델과 함께 앱의 메모리 한도에 들어가지 않는 동안에도 모델을 메모리에서 제거합니다([iOS](#ios) 참고).

이 자동 제거는 메모리가 해제될 때까지 기다리지 않습니다. 제거된 모델에서 아직 실행 중인 디코딩(예: 취소된 스트림이 남긴 디코딩)이 있으면, 그 디코딩이 끝날 때까지 모델이 메모리에 상주합니다. 큰 모델을 로드하기 전에 이전 모델이 확실히 사라지게 하려면 직접 제거하고 기다리십시오.

```swift
let release = await ModelManager.shared.evictAllAndWait(timeout: .seconds(10))
guard release == .released else { return }   // .timedOut or .cancelled: the old weights are still in memory
let llm = try await ModelManager.shared.load(.qwen35_2b_slim_text)
```

---

## 메모리 압력 대응
{: id="memory-pressure-response" }

iOS가 메모리 경고를 보내면 `ModelManager` 타입은 **가장 최근에 사용한 모델을 제외한** 모든 모델을 즉시 메모리에서 제거합니다.

```swift
// This happens automatically — you don't need to call it
// But you can manually evict:
ModelManager.shared.evict(.qwen35_2b_slim_text)
ModelManager.shared.evictAll()
```

이 마지막 모델은 기본적으로 위험 수준에서도 로드된 상태로 유지됩니다. `load` 메서드가 반환한 `Tonamox` 인스턴스를 앱에서 계속 가지고 있을 수 있기 때문입니다. 모델을 다시 로드할 수 있는 앱은 마지막 모델도 해제하도록 설정할 수 있습니다.

```swift
ModelManager.shared.memoryPressurePolicy = .releaseLastModel   // default: .keepMostRecent
ModelManager.shared.memoryPressureHost = host                  // optional; held weakly
```

| 수준 | `.releaseLastModel` 정책에서 추가되는 동작 |
|-------|-------------------------------|
| 위험 | 실행 중인 생성을 중단하고, 진행 중인 로드를 취소하고, 모든 모델을 해제합니다 |
| 경고 | 전문가 캐시가 있는 모델은 답변이 끝난 뒤 해제합니다. 캐시가 없으면 추가 동작이 없습니다 |

- 중단된 생성은 `reason == .memoryPressure` 값과 그때까지 생성된 텍스트를 담은 `GenerationInterrupted` 오류를 발생시킵니다.
- 해제 전부터 가지고 있던 인스턴스는 `TonamoxError.modelNotLoaded` 오류를 발생시킵니다. `load` 메서드를 다시 호출하십시오.
- `tools`와 함께 로드한 모델은 관리자의 캐시에 저장되지 않으며, 그 인스턴스는 앱이 소유합니다. 위험 신호는 해당 생성을 중단하지만 모델을 해제하지는 않으므로 앱에서 직접 해제하십시오. 예를 들어 `MemoryPressureHost` 객체에서 해제할 수 있습니다.
- 첫 신호 후 30초 이내에 온 신호는 하나의 `MemoryPressureEvent` 이벤트로 묶입니다. 경고 뒤에 온 위험 신호에는 그대로 대응하며, 그사이 전문가 캐시가 로드되었다면 다시 온 경고에도 대응합니다.
- `MemoryPressureHost` 프로토콜을 구현한 객체는 무언가를 중단하기 전에 모든 이벤트를 전달받고, 해제될 때마다 알림을 받습니다. 경고 뒤의 해제를 언제 실행할지는 `afterReplies(_:)` 메서드에서 정합니다.
- `respondToMemoryPressure(_:)` 메서드는 같은 코드를 직접 실행하며, `SystemMemoryReading.current()` 메서드는 앱과 기기 전체의 메모리를 읽습니다.

iOS가 앱을 종료하기 전에 위험 신호를 얼마나 자주 보내는지, 메모리가 제때 해제되는지는 아직 iPhone에서 확인하지 않았습니다. llama.cpp가 처리 중인 프롬프트는 중단할 수 없으므로 해당 모델은 나중에 해제됩니다.

Tonamox Remote는 `.releaseLastModel` 정책을 사용합니다. [모델]({{ '/guide/models' | relative_url }}#memory-warnings-in-tonamox-remote) 가이드를 참고하십시오.

---

## 생성별 예산(MemoryBudgetManager)
{: id="per-generation-budget-memorybudgetmanager" }

**레이어 단위 실행** 추론(`LayerStreamingBackend`만 해당. 전체 로드 방식의 llama.cpp와 MLX는 확인하지 않음) 중에 `MemoryBudgetManager` 타입은 32토큰마다 RAM을 확인합니다. 이 타입은 TonamoxCore의 **내부용** 타입입니다. 호출할 수 있는 공개 싱글턴이 없으며 `availableMemoryGB` 속성도 없습니다. 직접 작성한 코드에서 사용 가능한 RAM을 읽으려면 공개 타입인 `HardwareProfile`을 사용하십시오.

```swift
// One source of truth. Asks the OS — os_proc_available_memory() on iOS, kernel VM
// stats on macOS — and returns nil when it genuinely cannot tell.
if let bytes = HardwareProfile.availableMemoryBytes() {
    print("\(Double(bytes) / 1_073_741_824) GB available")
} else {
    // iOS reports this exactly when the process is AT or OVER its jetsam limit.
    // Layer-streaming treats it as pressure: context 512, replies capped at 256 tokens.
    // Do not substitute a fraction-of-RAM guess here — that is the bug this replaced.
}

// For display and fit estimates (on iOS: the app's memory limit, see Platform Memory
// Budgets), the convenience property falls back to a rough number so the UI always
// has something to show:
let budgetGB = HardwareProfile.current().availableMemoryGB
```

생성 도중에 메모리가 위험한 수준이 되면(32토큰마다 확인) 레이어 단위 실행 백엔드는 일찍 중단하고 그때까지 생성된 텍스트를 반환합니다. 오류는 발생시키지 않습니다.

---

## 플랫폼별 메모리 예산
{: id="platform-memory-budgets" }

### iOS
{: id="ios" }

실행 중인 iPhone이나 iPad에서 예산은 앱의 메모리 한도이며, `HardwareProfile.memoryLimitBytes()` 메서드로 읽습니다. 이 값은 `os_proc_available_memory()` 값에 앱의 `phys_footprint`(`task_vm_info`) 값을 더한 것이며, 상한은 물리적 RAM의 74 %입니다. `<os/proc.h>` 헤더는 `os_proc_available_memory()` 값을 한도에서 `phys_footprint` 값을 뺀 것으로 정의하므로, 두 값의 합이 바로 한도입니다. 상한을 둔 이유는 8 GB iPad 한 대가 8142 MiB를 사용할 수 있다고 보고했기 때문입니다.

- iOS에서 `HardwareProfile.current().availableMemoryGB` 속성은 이 수치를 담고 있습니다. 따라서 `DevicePreset.thisDevice()`(Model Finder, `tonamox models check`), `HardwareAnalyzer.assess` 메서드, `ModelManager.load` 메서드의 거부 판단이 서로 일치하며, 모델이 로드되어 있어도 판정이 낮아지지 않습니다.
- 한도가 줄어들지 않으므로 `ModelManager.load` 메서드는 캐시에 유지하는 모델의 추정 메모리를 한도에서 뺍니다. 새 모델이 기존 모델과 함께 있으면 ‘너무 큼’(Too Large) 등급이 되거나 레이어 단위로만 실행할 수 있게 되는 경우 가장 오래전에 사용한 모델부터 먼저 제거하고, 새 모델이 단독으로도 메모리에 맞지 않을 때만 로드를 거부합니다.
- 지금 남아 있는 메모리인 `HardwareProfile.availableMemoryBytes()` 값은 여전히 안전 확인의 기준입니다. 레이어 단위 실행의 메모리 압력 확인, `ModelManager` 캐시 크기, Core ML 이미지 메모리 확인, 컨텍스트 창이 이 값을 사용합니다(KV 캐시는 앱이 이미 사용 중인 메모리에 더해 할당됨).
- iOS가 ‘알 수 없음’으로 보고하면(jetsam 한도에 도달했거나 앱이 아닌 경우) `memoryLimitBytes()` 메서드는 `nil`을 반환하고, `current()` 메서드는 화면 표시용으로 RAM의 60 %를 보여 주며, `thisDevice()` 메서드는 이를 추정값으로 표시합니다. 안전 확인은 이때도 ‘알 수 없음’을 메모리 압력 상태로 처리합니다.
- 한도에는 앱이 다른 모든 용도로 이미 사용 중인 메모리가 포함되므로, 이 한도를 기준으로 ‘빠듯함’(Marginal) 등급을 받은 모델은 그만큼 한도를 초과할 수 있습니다.
- Metal 및 Neural Engine 메모리: `<mach/task_info.h>` 헤더는 graphics 및 neural 태그가 붙은 메모리를 footprint 장부(ledger)와 no-footprint 장부로 나눕니다. 따라서 태그가 붙은 GPU 및 ANE 할당은 할당한 쪽에서 no-footprint로 표시하지 않는 한 `phys_footprint` 값에 포함됩니다. 어떤 Metal 및 ANE 할당이 어느 장부에 들어가는지는 문서화되어 있지 않으며 기기에서 측정하지 않았습니다.

실제로 어떤 모델이 맞는지는 기기보다 **권한**(entitlement)에 훨씬 더 크게 좌우됩니다. 권한이 앱의 예산을 정하기 때문입니다. 가운데 두 열의 모델은 iPhone과 iPad에서 모두 거부됩니다. 레이어 단위 실행은 Mac 전용입니다. GGUF는 RAM이 가중치의 3분의 1을 캐시할 수 있을 때만 ‘레이어 단위’(Streaming) 등급을 받습니다. 그보다 적으면 llama.cpp가 토큰마다 저장 공간에서 가중치를 다시 읽으므로 디코딩 속도가 급격히 떨어집니다.

| 앱 예산 | ‘레이어 단위’ 등급 | ‘너무 큼’ 등급 | 참고 |
|-----------|---------|---------|-------|
| ~1.5 GB(권한 없음) | 가중치 ~4.5 GB까지(Qwen3.5 9B, Q3_K_M) | **Granite 4.2 8B, Gemma 4 E4B 및 그보다 큰 모델** | 가중치가 ~1 GB 이하인 GGUF는 전체를 로드함. 두 권한을 모두 추가해야 하는 가장 강력한 이유 |
| ~3 GB(6 GB 기기, 권한 있음) | 가중치 ~9 GB까지(8B, 9B, E4B, Muse Glimmer 1.5 30B IQ2_XXS) | 카탈로그의 GGUF 중에는 없음. 32B Q4 이상 | 가중치가 ~2.5 GB 이하인 GGUF는 전체를 로드함. Inkling 2 Mini는 전문가를 CPU에 두고 로드함 |
| ~4.5 GB(8 GB 기기, 권한 있음) | ~13.5 GB까지(같은 모델) | 카탈로그의 GGUF 중에는 없음. 32B Q4 이상 | Qwen3.5 4B와 Gemma 4 E2B도 전체를 로드함 |

현재 제공되는 카탈로그와 현재의 적합도 규칙(레이어 단위 실행에는 가중치의 3분의 1에 해당하는 RAM이 필요함)으로 계산한 값입니다. 카탈로그에서 가장 큰 GGUF의 가중치는 7.4 GB입니다. 32B Q4(가중치 18 GB, 카탈로그에 없음)는 ~6 GB 예산까지 ‘너무 큼’ 등급을, `iphone-17-pro`의 추정값인 ~6.4 GB에서는 ‘레이어 단위’ 등급을 받습니다. 이 추정값에서는 카탈로그의 GGUF 중 가중치가 ~5.3 GB 이하인 모델의 전체를 로드합니다.

### macOS
{: id="macos" }

| Mac 프리셋 | 전체를 로드하는 카탈로그의 가장 큰 GGUF | GPU 레이어 |
|-----------|----------------------|-----------|
| 16 GB | Muse Glimmer 1.5 30B(IQ2_XXS, 7.4 GB) | 전체 |
| 32 GB | 같음 | 전체 |
| 64 GB | 같음 | 전체 |

각 [기기 프리셋]({{ '/guide/models' | relative_url }}#device-presets)에서 `HardwareAnalyzer.assess` 메서드가 전체 로드로 평가하는 가장 큰 모델입니다. Metal 예산은 36 GB까지는 RAM의 ≈2/3, 그보다 크면 ≈3/4으로 추정하며, 32 GB 행은 측정값인 20 GB를 사용합니다. 이 모델은 카탈로그에서 가장 큰 GGUF입니다. 같은 규칙에 따르면 32B Q4(~18 GB)는 16 GB에서 레이어 단위로 실행되고, 32 GB에서는 ‘빠듯함’ 등급으로 전체를 로드합니다. 70B Q4(~39 GB)는 32 GB에서 레이어 단위로 실행되고, 64 GB에서는 ‘빠듯함’ 등급으로 전체를 로드합니다.

실행 중인 Mac에서 `HardwareProfile.current()` 메서드는 Metal 예산이 아니라 커널이 지금 내줄 수 있는 메모리(free + inactive + purgeable 페이지)를 보고합니다. 따라서 `HardwareAnalyzer.assess` 메서드, `BackendRouter` 타입, `ModelManager.load` 메서드의 거부 판단은 그 시점의 여유 메모리를 기준으로 모델을 평가하며, 다른 앱이 메모리를 차지하고 있는 동안에는 모델의 등급을 낮추거나 레이어 단위로 실행할 수 있습니다. `DevicePreset.thisDevice()` 메서드(Model Finder, `tonamox models check`)는 대신 Metal의 `recommendedMaxWorkingSetSize` 값을 사용하므로, Mac에서는 두 판정이 다를 수 있습니다. iOS에서는 둘 다 앱의 메모리 한도를 사용합니다.

컨텍스트 창은 `HardwareAnalyzer.recommendedContextWindow(for:)` 메서드가 모델의 KV 비용과 가중치를 로드한 후 남는 메모리로 모델마다 계산합니다(macOS에서 1024–32768토큰, iOS에서 최대 8192토큰). 메모리가 충분히 남으면 상한에 도달하고, 가중치를 로드한 후 남는 메모리가 적으면 하한인 1024까지 줄어듭니다. 항목에 KV 메타데이터가 없는 GGUF(`.localFile` 또는 사용자가 제공한 다른 모델)는 llama.cpp 백엔드를 만들 때 헤더에서 메타데이터를 얻습니다. `Model.withLocalHeaderMetadata()` 메서드가 가중치를 로드하지 않고 헤더 앞부분 8 MB(전문가 혼합(MoE) 모델은 텐서 테이블도 포함)를 읽어 파일 크기, 레이어 수, KV 형태, `context_length` 값을 확인합니다. KV 메타데이터, 크기, 상한이 이미 있는 항목은 읽지 않습니다. 읽은 후에도 KV 메타데이터가 없거나 헤더를 파싱할 수 없는 항목에는 대체 등급의 값을 적용합니다. `Model.loadedInPlace(from:)` 메서드는 대신 원래 위치에서 사용하는 파일에 해당 카탈로그 항목의 수치를 적용하고 파일의 ID는 유지합니다. `HardwareAnalyzer.automaticContextWindow(for:)` 메서드는 파일을 전혀 읽지 않고 llama.cpp 백엔드가 선택할 창을 반환합니다(전문가를 CPU에 두고 실행하는 모델이면 전문가를 저장 공간에 두는 방식(expert offload)의 창).

GGUF는 호출하는 쪽에서 선택한 창으로 로드할 수도 있습니다. `model.withContextWindow(4096)` 호출은 `Model.contextWindowOverride` 값을 설정하며, llama.cpp 백엔드는 계산한 창 대신 이 값을 사용합니다. 이 값은 `HardwareAnalyzer.chosenContextWindow(_:for:)` 메서드가 최소 512토큰, 최대 `contextWindowCeiling(for:)` 값(iOS에서 8192, macOS에서 32768, `maxContextLength` 값을 절대 넘지 않음) 범위로 제한합니다. 백엔드는 메모리를 확인하지 않지만 `ModelManager` 타입은 확인합니다. 로드를 허용할지 판단할 때 선택한 창의 캐시를 계산에 포함하고(`estimatedRuntimeMemoryGB` 및 전문가를 저장 공간에 두는 계획의 `residentGB`), 사용자가 제공한 파일의 크기는 헤더에서 계산하며, 창 때문에 모델이 맞지 않게 되면 `TonamoxError.modelTooLarge` 오류를 발생시킵니다(`HardwareAnalyzer.chosenContextWindowFits(_:profile:)`). 계산용 버퍼의 크기는 어림값이므로, 한도에 가까운 창에서는 여전히 앱이 종료될 수 있습니다. `ModelManager` 타입은 선택한 창을 각각 자동 창과 별도로 캐시합니다. 새 창으로 일반 로드를 하기 전에는 같은 모델의 다른 창으로 캐시된 인스턴스를 제거하고 아직 진행 중인 로드를 취소하므로, 파일 하나가 두 번 로드되는 일은 없습니다. MLX는 이 설정을 무시합니다. 전문가를 저장 공간에 두는 방식 자체의 자동 창은 계속 1024–4096토큰이며, 직접 선택한 경우에만 이를 넘습니다.

전문가 캐시(`model.withExpertCache(_:)`, [적합도 등급]({{ '/guide/models' | relative_url }}#fit-levels) 참고)도 같은 방식으로 작동합니다. 크기와 읽기 모드의 조합마다 별도의 인스턴스이고, 다른 조합으로 로드하면 로드된 사본을 대체하며, 로드를 허용할지 판단할 때 캐시의 바이트를 계산에 포함합니다. 들어갈 수 없는 캐시는 로드된 사본을 메모리에서 제거하기 전에 `ExpertCacheError.tooLarge` 오류를 발생시킵니다. 그 사본이 사라진 후 여유 메모리를 다시 확인하며, 이때 로드가 거부되면 로드된 모델이 하나도 남지 않습니다.

### MLX KV 창
{: id="mlx-kv-window" }

MLX는 같은 창을 KV 캐시 크기(`maxKVSize`)로 사용하며, 이 크기는 백엔드를 만들 때 고정됩니다. 창을 넘으면 MLX는 처음 4토큰을 유지하고 나머지 중 가장 오래된 토큰부터 오류 없이 덮어씁니다. 이런 생성이 끝난 후 `Tonamox.lastContextOverflow` 속성은 더 이상 들어가지 못한 토큰 수를 알려 줍니다. KV 메타데이터가 없는 항목(`kvHeads == 0`)에는 대체 창을 사용합니다. Mac에서는 8192 또는 4096, iOS에서는 2048 또는 1024입니다. Qwen 3.5 텍스트 모델, Gemma 3 및 4, LFM2처럼 자체 캐시를 만드는 아키텍처는 이 창을 무시합니다. 이러한 모델의 캐시는 계속 대화와 함께 커지며 `lastContextOverflow` 속성은 `nil`로 유지됩니다. 텍스트 모델은 호출과 호출 사이에 마지막 생성의 KV 캐시를 유지하므로, 다음 프롬프트에서는 새로운 부분만 프리필합니다([프롬프트 캐시]({{ '/guide/backends' | relative_url }}#prompt-cache-and-tool-rounds-mlx) 참고). 이 메모리는 `unload()` 메서드를 호출하거나 모델이 메모리에서 제거될 때까지 계속 사용됩니다.

---

## 백그라운드 수명 주기(iOS)
{: id="background-lifecycle-ios" }

앱이 백그라운드로 전환되면 `BackgroundLifecycle.shared` 인스턴스는 다음을 수행합니다.

- `Tonamox`(MLX, llama.cpp, 레이어 단위 실행) 또는 `CoreMLDiffusionEngine` 타입을 통해 실행 중인 모든 생성을 취소합니다. 각 호출은 `reason == .appBackgrounded`인 `GenerationInterrupted` 오류를 발생시킵니다. `partialText` 속성에는 그때까지 생성된 텍스트가 들어 있습니다(스트림은 이미 이 텍스트를 전달했으며, 그다음 이 오류로 종료됨).
- `isPaused` 값을 설정합니다. 앱이 포그라운드로 돌아올 때까지 새 생성은 시작되지 않고 같은 오류를 발생시킵니다.
- `aggressiveMemorySaving` 설정이 켜져 있으면 가장 최근에 사용한 모델을 제외한 모든 모델을 메모리에서 제거합니다.

관찰자(observer)는 모델이 로드되거나 이미지 생성이 시작될 때 설치되므로 따로 설정할 것이 없습니다. 이미 백그라운드에 있는 상태에서 첫 번째 모델을 로드하는 앱은 포그라운드로 돌아올 때까지 포그라운드에 있는 것으로 인식됩니다.

```swift
do {
    reply = try await llm.chat(prompt)
} catch let stop as GenerationInterrupted {
    reply = stop.partialText   // truncated
}

// Optional: free RAM on backgrounding; evicted models reload lazily on next use.
BackgroundLifecycle.shared.aggressiveMemorySaving = true
```

대신 모든 모델을 해제하려면 UIKit 백그라운드 작업 안에서 `ModelManager.shared.cancelLoadsAndEvictAllAndWait(timeout:)` 메서드를 호출하십시오. 이 메서드는 진행 중인 로드도 취소하고, 메모리가 해제될 때까지 제한 시간 안에서 기다립니다. Tonamox Remote는 백그라운드로 전환될 때마다 이 작업을 수행합니다. iPhone에서는 아직 확인하지 않았습니다.

각 엔진이 실제로 중단되는 시점은 다음과 같습니다.

- **MLX:** 다음 토큰에서 중단됩니다.
- **llama.cpp**(전체 로드 및 레이어 단위 실행, 제약이 있는 JSON / GBNF 호출 포함): 호출이 즉시 반환됩니다. LocalLLMClient가 `willResignActive` 알림에서 이미 디코딩을 일시 정지했고 취소된 디코딩은 거기서 중단되므로, 모델을 메모리에서 제거하면 앱이 백그라운드에 있는 동안 메모리가 해제됩니다. LocalLLMClient의 `LlamaClient` 타입에서 도구를 사용할 때는 앱이 활성화될 때까지 디코딩이 일시 정지된 상태로 남고, 그 후 생성이 끝날 때까지 실행됩니다. 해당 모델의 다음 대화 턴은 이 디코딩이 끝나기를 기다립니다. 프리필 중인 프롬프트는 중단할 수 없습니다.
- **Core ML Stable Diffusion:** 다음 노이즈 제거 단계에서 중단됩니다. 모델 로드와 마지막 디코딩은 중단할 수 없습니다.

`BackgroundLifecycle` 타입은 iOS에서만 UIKit의 백그라운드 알림을 관찰합니다. macOS와 visionOS에서는 아무것도 취소되지 않습니다.

---

## 기기 상태
{: id="device-conditions" }

`DeviceConditions` 타입은 기기가 뜨겁거나 배터리가 거의 없을 때 긴 생성을 보호하는 기능이며, 직접 켜야 작동합니다. 생성을 시작하기 전과, 스트리밍된 토큰 또는 노이즈 제거 단계가 `checkInterval` 값(기본값 8)만큼 진행될 때마다 상태를 평가합니다.

| 측정 항목 | 기본값 | 설정 |
|---------|---------|-----------|
| `ProcessInfo.thermalState` | `.serious`에서 경고, `.critical`에서 차단 | `warnAtThermalState`, `blockAtThermalState`(`nil`로 설정하면 해당 항목이 꺼짐) |
| 저전력 모드 | 경고 | `lowPowerMode: .normal / .warn / .block` |
| 배터리 잔량, 전원에 연결되지 않은 상태 | 무시 | `warnBelowBatteryLevel`, `blockBelowBatteryLevel`(0...1) |

**경고** 상태에서는 생성이 계속되며, 경고 상태로 바뀔 때마다 `onWarning` 클로저가 한 번 호출됩니다. **차단** 상태에서는 생성이 취소되고, 호출은 그때까지 생성된 텍스트를 담아 `reason == .deviceConditions(assessment)`인 `GenerationInterrupted` 오류를 발생시킵니다. 이미 차단 상태인 기기에서는 시작을 거부합니다.

```swift
llm.deviceGuard = DeviceConditions(onWarning: { assessment in
    print("Device is \(assessment.causes)")  // e.g. [.thermal(.serious)]
})

let images = CoreMLDiffusionEngine(deviceGuard: DeviceConditions())
```

배터리는 앱이 `UIDevice.current.isBatteryMonitoringEnabled` 설정을 켰을 때만 읽습니다. 이 설정은 프로세스 전체에 적용되므로 Tonamox는 절대 이를 켜지 않습니다. 이 설정이 꺼져 있거나 Mac이면 배터리 기준값은 무시됩니다. 이미지 생성은 실행을 시작할 때 배터리를 한 번 읽고, 발열 상태와 저전력 모드는 확인할 때마다 읽습니다. `deviceGuard` 속성은 `Tonamox` 인스턴스마다 설정하며, `ModelManager`에서 얻은 인스턴스는 공유됩니다.

---

## 권한(entitlement)
{: id="entitlement" }

중요한 권한은 두 가지이며, Tonamox에는 **둘 다** 필요합니다.

- **Increased Memory Limit** — jetsam이 앱을 종료하기 전까지 허용되는 상주 메모리(물리적 RAM) 한도를 높입니다.
- **Extended Virtual Addressing** — *주소 공간* 한도를 높입니다. llama.cpp는 `use_mmap = true` 설정으로 GGUF 가중치를 로드하며, 레이어 단위 실행은 RAM보다 훨씬 큰 파일을 매핑하는 것을 전제로 합니다. 이 권한이 없으면 iOS가 주소 공간을 제한하고, 큰 매핑이 그 한도에 도달하면 **앱을 종료**하므로, mmap의 효과가 본래보다 훨씬 작아집니다.

**Tonamox를 사용하는 앱에는 항상 둘 다 추가하십시오.**

```xml
<key>com.apple.developer.kernel.increased-memory-limit</key>
<true/>
<key>com.apple.developer.kernel.extended-virtual-addressing</key>
<true/>
```

두 권한이 모두 있으면 한도는 6 GB 기기에서 ~3 GB로 높아지고, 더 큰 기기에서는 그에 비례하여 더 높아집니다.

> **알아 둘 만한 장단점:** 상주 메모리 한도를 높이면 앱은 jetsam의 *더 큰* 표적이 되기도 합니다. iOS는 메모리를 많이 사용하는 앱이 백그라운드로 전환되면 그런 앱을 우선적으로 종료합니다. `BackgroundLifecycle.shared.aggressiveMemorySaving = true` 설정을 함께 사용하여, 백그라운드로 전환될 때 가장 최근에 사용한 모델을 제외한 모든 모델이 메모리에서 제거되게 하십시오.
