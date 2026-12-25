<!-- source_rev: f77285e970f1cf77078ad85d3b4ea6ef338bcf47 source_hash: d2e7a7c73b96fe45 source_date: 2026-12-25 -->

[English](README.md) · [Español](README.es.md) · [한국어](README.ko.md) · [简体中文](README.zh-Hans.md)

> 원어민의 검토를 받지 않은 기계 번역입니다.

<p align="center">
  <img src="docs/media/logo.png" alt="TONAMOX" width="260">
</p>

<a id="tonamox"></a>
# TONAMOX

> TONAMOX는 2026년 10월까지 AuraLocal이라는 이름으로 공개되었습니다. 이전 빌드에서 다운로드한 모델, 대화, 캐시를 계속 읽을 수 있도록 디스크의 폴더는 `AuraLocal` 이름을 유지합니다(`<Application Support>/AuraLocal/…`, `Caches/AuraLocal/…`).

iOS/macOS/visionOS용 경량 온디바이스 LLM 및 VLM Swift 패키지입니다. Qwen3.5, Gemma 4, LFM3, Granite 4.2, MiniCPM5 등의 모델을 기본적으로 로컬에서 비공개로 실행합니다(클라우드 에스컬레이션, 즉 클라우드의 더 큰 모델로 보내는 기능을 직접 켜지 않는 한 API 키가 필요 없습니다). MLX(Apple Silicon GPU)와 llama.cpp/GGUF(최대 70B, 메모리에 맞지 않는 모델을 Mac에서 레이어 단위로 실행하는 기능 포함)를 모두 지원합니다.

> **새로 클론한 저장소에서는 이 브랜치가 아직 빌드되지 않습니다.** 공개되지 않은 LocalLLMClient 포크가 필요합니다. [설치](#installation) 섹션을 참고하십시오.

**문서:** [TONAMOX 문서](https://iosdevc.github.io/Tonamox/ko/) — 설치, 하이브리드 추론, RAG, CLI 및 기타 가이드. 제공되는 기능이 아닌 연구 기록: [분산 추론](https://iosdevc.github.io/Tonamox/guide/distributed).

---

<a id="requirements"></a>
## 요구 사항

- **iOS 18+** / **macOS 15+** / **visionOS 2+**
- **Xcode 16.3+**(Swift 6.1: LocalLLMClient 0.5.0과 mlx-swift-lm 3.31.3 패키지가 tools-version 6.1을 선언함). `TonamoxAppleIntelligence` 및 `TonamoxAgents` 모듈을 빌드하려면 **Xcode 27**(iOS 27 / macOS 27 SDK)이 필요합니다. 이 두 모듈은 FoundationModels를 가져오며, 실행하려면 iOS 27 / macOS 27 / visionOS 27이 필요합니다. `ImagePlaygroundOptions` 타입을 사용하는 `TonamoxImageGen` 모듈과 `tonamox` CLI를 빌드하려면 **Xcode 26.4+**(26.4 SDK)가 필요합니다.
- **Swift 6.1+**(C++ 상호운용성 모드 켬: llama.cpp에 필요함)
- **iPhone과 iPad의 GGUF 모델: A13 이상의 칩, iPad에서는 M1 이상도 가능.** 이 브랜치의 iOS용 llama.cpp 빌드는 ARM 내적(dot product) 명령어를 사용하는데 iPhone XS, XS Max, XR(A12)과 A10, A12, A12X, A12Z를 탑재한 iPad에는 이 명령어가 없으므로, 그런 기기에서는 GGUF를 다운로드하기 전에 거부합니다(해당 기기에서 시험하지는 않음). MLX 모델, 원격 모델, 그리고 시스템이 제공하는 경우 Apple Intelligence에는 이 명령어가 필요하지 않습니다.
- `Increased Memory Limit` **및** `Extended Virtual Addressing` 권한(entitlement). 500 MB를 초과하는 모델에는 둘 다 필요하며, iOS가 큰 모델 파일을 메모리에 매핑할 수 있게 하는 것은 두 번째 권한입니다.

> **참고:** C++ 상호운용성 요구 사항에 따라, `TonamoxCore` 모듈이나 이를 기반으로 만든 모듈을 가져오는 모든 타깃은 `Package.swift` 파일의 `swiftSettings` 항목에서 `.interoperabilityMode(.Cxx)` 설정을 켜야 합니다. Xcode 앱 타깃에서는 `Examples/ModelFinder/project.yml` 파일처럼 빌드 설정 `SWIFT_OBJC_INTEROP_MODE = objcxx` 값을 지정하십시오.

---

<a id="installation"></a>
## 설치

> **이 브랜치는 아직 설치할 수 없습니다.** `Package.swift` 파일이 `../LocalLLMClient-tonamox` 경로에 의존하는데, 이는 공개되지 않은 LocalLLMClient의 로컬 포크입니다. 그 결과는 다음 두 가지입니다.
>
> - **새로 클론한 저장소는 빌드되지 않습니다.** `swift build`, `swift test` 명령어와 예제 앱에는 체크아웃 폴더 옆에 포크 폴더가 있어야 합니다. 이 포크는 로컬에서 빌드한 xcframework를 사용하여 llama.cpp b13580 기반으로 다시 빌드한 LocalLLMClient 0.5.0(`edc39ef`)입니다. 이 저장소에는 포크의 소스가 없습니다. [contrib/localllmclient](contrib/localllmclient/README.md) 폴더의 패치는 업스트림에 보내는 별도의 제안이며 포크를 대신하지 않습니다.
> - **패키지 의존성으로 사용할 수 없습니다.** SwiftPM은 URL로 가져온 패키지가 로컬 패키지에 의존하면 이를 거부합니다. 커밋 규칙과 브랜치 규칙 모두 마찬가지입니다.
>
> `development` 브랜치의 `dffb18c` 커밋은 여전히 업스트림 LocalLLMClient 0.5.0(llama.cpp b8851)을 선언합니다. 따라서 아래 단계는 이 커밋에 해당하며, 포크가 공개된 후에는 그 이후의 커밋에도 해당합니다. 이 커밋의 모델 카탈로그와 API는 여기에서 설명하는 것보다 오래되었습니다. 터미널 브리지(`Sources/TonamoxExample/TerminalBridge`)는 의존성이 없는 별도의 패키지이며, 포크 없이도 빌드됩니다.

Swift Package Manager로 추가하십시오(Xcode의 **Add Package** 대화상자에서 버전 규칙이 아닌 커밋 규칙을 선택하십시오).

```
https://github.com/iOSDevC/Tonamox
```

또는 `Package.swift` 파일에서 `development` 브랜치의 커밋으로 고정하십시오.

```swift
// swift-tools-version: 6.0
.package(url: "https://github.com/iOSDevC/Tonamox", revision: "<commit SHA from development>")
```

> 버전 요구 사항(`from:` / `exact:`)으로는 의존성을 해석할 수 없습니다. 이 커밋은 LocalLLMClient를 `revision:` 값으로 지정하여 의존하며(`unsafeFlags` 설정 때문에 버전으로 고정할 수 없음), SwiftPM은 의존성이 리비전이나 브랜치로 고정된 패키지를 버전으로 고정하는 것을 거부합니다. `branch: "development"` 설정은 사용하는 동안 가리키는 커밋이 바뀌며, 포크가 공개되기 전에 이 브랜치의 매니페스트가 그 브랜치에 반영되면 더 이상 의존성을 해석할 수 없습니다.

패키지에서 `TonamoxCore` 모듈을 가져오는 경우 C++ 상호운용성 설정을 추가하십시오.

```swift
.target(
    name: "MyTarget",
    dependencies: [.product(name: "TonamoxCore", package: "Tonamox")],
    swiftSettings: [.interoperabilityMode(.Cxx)]
)
```

<a id="dependencies"></a>
### 의존성

| 의존성 | 용도 |
|-----------|---------|
| [mlx-swift-lm](https://github.com/ml-explore/mlx-swift-lm) | `.mlx` 모델의 MLX GPU 추론 |
| [mlx-swift](https://github.com/ml-explore/mlx-swift) | mlx-swift-lm의 기반이 되는 MLX 배열 및 Metal 커널(`0.31.3..<0.31.5`: 0.31.5는 iOS용으로 빌드되지 않으며, 0.31.6은 iOS 27에서 `main()` 이전에 멈춘다는 미해결 보고에 나온 버전임) |
| [LocalLLMClient](https://github.com/tattn/LocalLLMClient) | llama.cpp용 Swift 래퍼 — GGUF 추론 + Metal 커널. 이 브랜치는 llama.cpp b13580 기반의 공개되지 않은 0.5.0 포크를 사용함([설치](#installation)) |
| [swift-transformers](https://github.com/huggingface/swift-transformers) | `Tokenizers` — MLX 모델의 토큰화 |
| [swift-jinja](https://github.com/huggingface/swift-jinja) | `Jinja` — 각 GGUF의 채팅 템플릿을 렌더링하여 턴에 실제 역할을 지정함(2.3.5부터. LocalLLMClient에서 이미 이 의존성을 해석함) |
| [ml-stable-diffusion](https://github.com/apple/ml-stable-diffusion) | `StableDiffusion` — `TonamoxImageGen` 모듈을 위한 Core ML 텍스트 기반 이미지 생성(`exact: "1.1.1"` 버전으로 고정: 업스트림 `main` 브랜치에는 swift-transformers 0.1.8이 필요함. visionOS에서는 링크되지 않음) |

`TonamoxCore` 및 `TonamoxImageGen` 모듈은 `PrivacyInfo.xcprivacy` 매니페스트를 포함합니다(추적 없음, 수집하는 데이터 없음, 사용 이유를 밝혀야 하는 API 중 사용하는 항목 명시). 앱에서 추가로 선언해야 하는 내용은 [개인정보 보호 매니페스트](https://iosdevc.github.io/Tonamox/ko/guide/installation#privacy-manifests) 섹션을 참고하십시오.

<a id="modules"></a>
### 모듈

| 모듈 | 내용 |
|--------|----------|
| `TonamoxCore` | 핵심 추론, 이중 백엔드 실행 엔진, 모델, 대화 저장, 하이브리드 에스컬레이션, 온디바이스 ML 도구, Hugging Face 호환성 검사기, 모델 다운로드, 구조화된 출력(`TonamoxSession`) |
| `TonamoxUI` | 바로 사용할 수 있는 UI를 위한 SwiftUI 뷰 및 ViewModel |
| `TonamoxVoice` | 번갈아 말하는 방식의 음성 대화(온디바이스 STT + TTS), 100% 로컬 |
| `TonamoxDocs` | RAG 문서 라이브러리 — PDF, DOCX, 텍스트, 이미지 · TF-IDF 또는 multilingual-e5-small 임베딩 |
| `TonamoxAppleIntelligence` | Apple FoundationModels 에이전트, 도구 및 구조화된 출력(iOS 27 / macOS 27 / visionOS 27) |
| `TonamoxAgents` | 재사용할 수 있는 다중 에이전트 오케스트레이션(`AgentCrew`), Architect 단계의 하이브리드 에스컬레이션 포함 |
| `TonamoxImageGen` | 텍스트 기반 이미지 생성: 기기에서 실행되는 Core ML Stable Diffusion(iOS + macOS), 내장 모델 또는 Hugging Face에서 검사 후 추가한 모델. mflux를 통한 FLUX + LoRA(macOS) |
| `TonamoxServer` | 온디바이스 모델을 위한 OpenAI 호환 로컬 HTTP 서버, 브라우저 대화 페이지는 선택 사항 |

---

<a id="license"></a>
## 라이선스

Tonamox는 이중 라이선스로 제공됩니다. GNU Affero General Public License 또는 저작권자가 제공하는 상업용 라이선스를 따릅니다. 번역과 다를 경우 영어 원문과 LICENSE 파일이 우선합니다.

**AGPL-3.0-or-later.** Tonamox는 자유 소프트웨어입니다. 자유 소프트웨어 재단(Free Software Foundation)이 공표한 [GNU Affero General Public License](LICENSE) 버전 3 또는 (선택에 따라) 그 이후 버전의 조건에 따라 재배포 및/또는 수정할 수 있습니다.

Copyright (C) 2026 iOSDevC

Tonamox는 유용하게 쓰이기를 바라는 마음으로 배포되지만, **어떠한 보증도 제공하지 않습니다**. **상품성**이나 **특정 목적에의 적합성**에 대한 묵시적 보증조차 제공하지 않습니다. 자세한 내용은 GNU Affero General Public License를 참고하십시오.

**상업용 라이선스.** 비공개 소스 앱, App Store 출시, 소스 코드를 공개하지 않는 네트워크 서비스처럼 AGPL의 조건이 맞지 않는 곳에 Tonamox를 사용하려면 저작권자에게서 상업용 라이선스를 받으십시오. 문의처: [iOSDevC](https://github.com/iOSDevC).

- **AGPL이 앱에 의미하는 것:** Tonamox를 링크하는 앱이나 패키지를 배포하는 경우, AGPL-3.0과 호환되는 조건으로 공개하고 소스 코드를 이용할 수 있게 해야 합니다. Tonamox를 수정하고 다른 사람이 네트워크를 통해 사용하게 하는 경우, 수정한 버전의 소스 코드도 그 사용자에게 제공해야 합니다. AGPL의 조건은 App Store의 약관과 충돌합니다.
- **이전 버전:** 라이선스 변경 전에 공개된 커밋(`1647874`까지, `v0.1.0` 태그 포함)은 공개 당시의 MIT License에 따라 계속 사용할 수 있습니다.
- **기여**는 [CONTRIBUTING.md](CONTRIBUTING.md) 파일의 조건에 따라 받으며, 이 조건은 상업용 라이선스를 계속 제공할 수 있게 합니다.
- **의존성**에는 각자의 라이선스(MIT, Apache-2.0, BSD)가 그대로 적용되며, 모두 AGPL-3.0 및 상업용 라이선스와 호환됩니다. [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 파일을 참고하십시오.
- 실행 중에 다운로드하는 **모델**은 Tonamox의 일부가 아니며 각자의 라이선스가 적용됩니다. 모델을 사용하거나 재배포하기 전에 해당 모델 카드를 확인하십시오.

---

전체 README는 영어로 된 [README.md](README.md) 파일에 있습니다.
