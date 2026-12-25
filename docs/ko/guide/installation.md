---
layout: docs
title: 설치
description: "Swift Package Manager로 iOS, macOS 또는 visionOS 프로젝트에 Tonamox를 추가하는 방법입니다."
lang: ko
source_rev: dd886ba5c4baf3f6088554ed05330cfedb8c861d
source_hash: 4ab6c2f19d564867
source_date: "2026-12-25"
search_exclude: true
---

# 설치
{: .no_toc id="installation" }

## 목차
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

{: .important }
> Tonamox는 **AGPL-3.0-or-later** 또는 저작권자가 제공하는 상업용 라이선스로 제공됩니다. AGPL에 따라, Tonamox를 링크하는 앱이나 패키지를 배포하는 경우 AGPL-3.0과 호환되는 조건으로 공개하고 소스 코드를 이용할 수 있게 해야 합니다. Tonamox를 수정하고 다른 사람이 네트워크를 통해 사용하게 하는 경우, 수정한 버전의 소스 코드도 그 사용자에게 제공해야 합니다. AGPL의 조건은 App Store의 약관과 충돌합니다. 비공개 소스 앱, App Store 출시, 소스 코드를 공개하지 않는 네트워크 서비스에는 상업용 라이선스가 필요합니다. 다운로드하는 모델에는 각자의 라이선스가 적용됩니다. [라이선스]({{ '/license' | relative_url }}) 페이지를 참고하십시오. 번역과 다를 경우 영어 원문과 LICENSE 파일이 우선합니다.

## 요구 사항
{: id="requirements" }

| 요구 사항 | 최소 버전 |
|-------------|---------|
| iOS | 18.0+ |
| macOS | 15.0+ |
| visionOS | 2.0+ |
| Xcode | 16.3+(Swift 6.1). `TonamoxAppleIntelligence` 및 `TonamoxAgents` 모듈에는 Xcode 27, `TonamoxImageGen` 모듈과 `tonamox` CLI에는 Xcode 26.4 |
| Swift | 6.1 툴체인(매니페스트는 tools-version 6.0을 유지할 수 있음) |
| 칩(iPhone과 iPad에서 GGUF 모델을 사용할 때) | A13 이상. iPad에서는 M1 이상도 가능 |

{: .important }
> Tonamox에는 LocalLLMClient 0.5.0과 mlx-swift-lm 패키지가 tools-version 6.1을 선언하므로 **Swift 6.1** 툴체인이 필요하고, llama.cpp 백엔드(`LocalLLMClient`)에 C++ 헤더가 포함되어 있으므로 **C++ 상호운용성 모드**가 필요합니다. `TonamoxCore` 모듈이나 이를 기반으로 만든 모듈을 가져오는 모든 타깃에서 C++ 상호운용성을 켜야 합니다. `TonamoxAppleIntelligence` 및 `TonamoxAgents` 모듈은 FoundationModels를 가져오므로 iOS 27 / macOS 27 SDK(Xcode 27)에서만 빌드되며, 이 모듈의 API를 실행하려면 iOS 27, macOS 27 또는 visionOS 27이 필요합니다. `TonamoxImageGen` 모듈과 이를 기반으로 만든 `tonamox` CLI는 26.4 SDK(Xcode 26.4)에서 처음 도입된 `ImagePlaygroundOptions` 타입을 사용합니다.

**GGUF와 이전 칩.** 이 브랜치에서 iOS용 llama.cpp 빌드는 ARM 내적(dot product) 명령어를 사용합니다. iPhone XS, XS Max, XR의 A12나 일부 iPad의 A10, A12, A12X, A12Z처럼 A13 이전의 칩에는 이 명령어가 없습니다. 이러한 기기에서는 GGUF 모델을 다운로드하거나 로드하기 전에 `UnsupportedGGUFChipError` 오류로 거부합니다. MLX 모델과 원격 모델에는 이 명령어가 필요하지 않습니다. 이러한 칩이 있는 기기에서 거부 동작을 시험하지는 않았습니다. Mac과 시뮬레이터에는 영향이 없습니다.

---

## 이 브랜치 빌드
{: id="building-this-branch" }

{: .warning }
> 이 브랜치는 아직 설치할 수 없습니다. `Package.swift` 파일이 `../LocalLLMClient-tonamox` 경로에 의존하는데, 이는 공개되지 않은 LocalLLMClient의 로컬 포크입니다.

- **새로 클론한 저장소는 빌드되지 않습니다.** `swift build`, `swift test` 명령어와 예제 앱에는 체크아웃 폴더 옆에 포크 폴더가 있어야 합니다. 이 포크는 로컬에서 빌드한 xcframework를 사용하여 llama.cpp b13580 기반으로 다시 빌드한 LocalLLMClient 0.5.0(`edc39ef`)입니다. 이 저장소에는 포크의 소스가 없습니다. [`contrib/localllmclient`](https://github.com/iOSDevC/Tonamox/tree/development/contrib/localllmclient) 폴더의 패치는 업스트림에 보내는 별도의 제안이며 포크를 대신하지 않습니다.
- **패키지 의존성으로 사용할 수 없습니다.** SwiftPM은 URL로 가져온 패키지가 로컬 패키지에 의존하면 이를 거부합니다(`is required using a revision-based requirement and it depends on local package`). 커밋 규칙과 브랜치 규칙 모두 마찬가지입니다.
- **지금 사용할 수 있는 것.** `development` 브랜치의 `dffb18c` 커밋은 여전히 업스트림 LocalLLMClient 0.5.0(llama.cpp b8851)을 선언합니다. [Swift Package Manager](#swift-package-manager) 섹션의 단계는 이 커밋에 해당하며, 포크가 공개된 후에는 그 이후의 커밋에도 해당합니다. 이 커밋의 모델 카탈로그와 API는 이 가이드에서 설명하는 것보다 오래되었습니다.
- **예제 앱.** `TonamoxExample.xcodeproj` 프로젝트는 이 패키지를 `../../../AuraLocal` 경로로 참조하므로, 체크아웃 폴더의 이름이 `AuraLocal`이어야 합니다.
- **포크가 없으면** 이 브랜치에서는 의존성이 없는 패키지인 터미널 브리지만 빌드됩니다(`swift build --package-path Sources/TonamoxExample/TerminalBridge`).

---

## Swift Package Manager
{: id="swift-package-manager" }

{: .important }
> 이 단계는 이 브랜치의 커밋에서는 작동하지 않습니다. [이 브랜치 빌드](#building-this-branch) 섹션을 참고하십시오.

### Xcode(권장)
{: id="xcode-recommended" }

1. Xcode에서 프로젝트를 여십시오.
2. **File → Add Package Dependencies…** 메뉴를 선택하십시오.
3. 저장소 URL을 입력하십시오.
   ```
   https://github.com/iOSDevC/Tonamox
   ```
4. **Dependency Rule** 항목에서 **Commit** 값을 선택하고 `development` 브랜치의 커밋 SHA를 붙여넣으십시오. 버전 규칙으로는 의존성을 해석할 수 없습니다. [커밋 고정](#pin-a-commit) 섹션을 참고하십시오.
5. 필요한 모듈을 타깃에 추가하십시오.
6. 앱 타깃의 **Build Settings** 탭에서 **C++ and Objective-C Interoperability** 항목을 **C++ / Objective-C++** 값(`SWIFT_OBJC_INTEROP_MODE = objcxx`)으로 설정하십시오. `TonamoxCore` 모듈이나 이를 기반으로 만든 모듈을 가져오는 모든 타깃에 이 설정이 필요합니다.

### Package.swift
{: id="packageswift" }

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MyApp",
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
    ],
    dependencies: [
        .package(url: "https://github.com/iOSDevC/Tonamox", revision: "<commit SHA from development>"),
    ],
    targets: [
        .target(
            name: "MyApp",
            dependencies: [
                .product(name: "TonamoxCore", package: "Tonamox"),
                .product(name: "TonamoxUI",   package: "Tonamox"),   // optional
                .product(name: "TonamoxVoice", package: "Tonamox"),  // optional
                .product(name: "TonamoxDocs", package: "Tonamox"),   // optional
            ],
            swiftSettings: [
                // Required — LocalLLMClient (llama.cpp) contains C++ headers
                .interoperabilityMode(.Cxx),
            ]
        ),
    ]
)
```

{: .warning }
> `.interoperabilityMode(.Cxx)` 설정은 **필수**입니다. 이 설정이 없으면 `module 'TonamoxCore' was built with C++ interoperability enabled, but current compilation does not enable C++ interoperability` 오류가 발생하며 빌드에 실패합니다(메시지에는 가져온 Tonamox 모듈의 이름이 표시됩니다).

### 커밋 고정
{: id="pin-a-commit" }

`development` 브랜치의 `dffb18c` 커밋은 LocalLLMClient를 리비전으로 지정하여 의존하므로, SwiftPM은 Tonamox에 대한 버전 요구 사항(`from:` 또는 `exact:`)을 거부합니다. `revision:` 인수에 `development` 브랜치의 커밋 SHA를 넣으십시오. `branch: "development"` 설정은 푸시할 때마다 가리키는 커밋이 바뀌며, 포크가 공개되기 전에 이 브랜치의 매니페스트가 그 브랜치에 반영되면 더 이상 의존성을 해석할 수 없습니다.

---

## 의존성
{: id="dependencies" }

Tonamox의 직접 의존성은 여섯 개입니다. 이를 직접 만든 매니페스트에 추가할 필요는 없지만, 이 브랜치에서는 첫 번째 의존성을 직접 준비해야 합니다([이 브랜치 빌드](#building-this-branch) 참고).

| 패키지 | 용도 |
|---------|---------|
| [LocalLLMClient](https://github.com/tattn/LocalLLMClient) 0.5.0 | llama.cpp용 Swift 래퍼: GGUF 추론. 업스트림 0.5.0에는 빌드 b8851이 포함됨. 이 브랜치는 b13580 기반의 공개되지 않은 로컬 포크(`../LocalLLMClient-tonamox`)로 빌드함 |
| [mlx-swift-lm](https://github.com/ml-explore/mlx-swift-lm) 3.31.3 이상 | `.mlx` 모델의 MLX GPU 추론 |
| [mlx-swift](https://github.com/ml-explore/mlx-swift) 0.31.3 이상 0.31.5 미만 | mlx-swift-lm의 기반이 되는 MLX 배열 및 Metal 커널. 0.31.5는 iOS용으로 빌드되지 않음(mlx-swift #436). 0.31.6은 iOS 27에서 앱이 `main()` 이전에 멈춘다는 미해결 보고에 나온 버전임(#485). Tonamox의 lockfile 없이 의존성을 해석하면 0.31.4가 선택됨 |
| [swift-transformers](https://github.com/huggingface/swift-transformers) 1.3.0 이상 | MLX 모델 및 Core ML 텍스트 임베딩 도구(multilingual-e5)용 토크나이저 |
| [swift-jinja](https://github.com/huggingface/swift-jinja) 2.3.5 이상 | 각 GGUF 모델의 채팅 템플릿을 렌더링함. 이를 통해 llama.cpp의 턴에 실제 역할이 지정되고, KV 캐시를 유지할 수 있는 시점을 Tonamox가 직접 결정함 |
| [ml-stable-diffusion](https://github.com/apple/ml-stable-diffusion) 1.1.1(정확히 이 버전) | iOS 및 macOS의 `TonamoxImageGen` 모듈을 위한 Core ML Stable Diffusion(visionOS에서는 링크되지 않음) |

---

## 권한(entitlement)
{: id="entitlements" }

`.entitlements` 파일에 다음을 추가하십시오. 추가하지 않으면 ~500 MB보다 큰 모델을 로드할 때 OS가 앱을 종료합니다.

```xml
<key>com.apple.developer.kernel.increased-memory-limit</key>
<true/>
<key>com.apple.developer.kernel.extended-virtual-addressing</key>
<true/>
```

샌드박스 외부에 저장된 GGUF 모델을 사용하는 macOS 앱에는 다음을 추가하십시오.

```xml
<key>com.apple.security.files.user-selected.read-write</key>
<true/>
```

---

## App Group(앱 간 저장 공간 공유)
{: id="app-groups-sharing-storage-between-apps" }

선택 사항입니다. 직접 만든 여러 앱이 하나의 App Group을 통해 Tonamox의 모델, 기록(records), 대화, 문서 색인 및 (iOS의 경우) 키를 공유할 수 있습니다. 공유되는 항목, 이동하는 항목, 복사되는 항목은 [앱 간 저장 공간 공유]({{ '/guide/models' | relative_url }}#sharing-storage-between-apps-app-group) 섹션에서 설명합니다.

1. **권한.** 각 앱의 iOS 권한에 그룹을 추가하십시오.

   ```xml
   <key>com.apple.security.application-groups</key>
   <array>
       <string>group.com.example.apps</string>
   </array>
   ```

   기기에서 실행하려면 그룹이 팀에 등록되어 있고 각 앱의 프로비저닝 프로파일에 포함되어 있어야 합니다. 해당 기능(capability)을 켜면 자동 서명이 이 작업을 처리합니다. 시뮬레이터는 바이너리에 포함된 권한을 읽으므로, 시뮬레이터용 빌드에는 프로파일이 필요하지 않습니다. 키체인 항목을 위한 `keychain-access-groups` 권한은 필요하지 않습니다. iOS에서는 App Group 식별자가 키체인 접근 그룹이기도 하기 때문입니다.
2. **먼저 설정.** 각 앱의 `App.init` 안에서 다른 Tonamox 호출보다 먼저 `TonamoxSharedStorage.configure(appGroup:)` 메서드를 호출하십시오. 저장 공간에 처음 접근할 때 설정이 고정되며, 이후의 `configure` 호출은 무시됩니다.

   ```swift
   init() {
       let result = TonamoxSharedStorage.configure(appGroup: "group.com.example.apps")
       // .applied(.appGroup(identifier:container:)) on iOS with the entitlement
       // .unavailable(appGroup:) without it: storage stays private, nothing moves
       // .ignored(current:firstUse:) if storage was already used
       DownloadRecords.standard.registerDownloaded()
   }
   ```

3. **새로 고침.** 다른 앱이 변경한 내용을 다시 로드하려면 `TonamoxSharedStorage.didChangeNotification` 알림을 관찰하십시오. 일시 중단된 앱은 이 신호를 받지 못하므로, 씬이 활성화될 때도 다시 로드하십시오. TonamoxUI의 `ModelDownloadCenter` 및 TonamoxDocs의 `DocsTab` 타입은 이미 이 알림을 관찰합니다.

macOS에서는 다음과 같습니다.

- **App Sandbox를 사용하지 않는 앱:** 권한이 필요하지 않습니다. `configure` 메서드는 `.applied(.userWide(identifier:))` 값을 반환합니다. 파일은 사용자의 모든 프로세스가 이미 공유하는 `~/Library/Application Support` 폴더에 그대로 있습니다. 다운로드 기록과 이미지 모델 기록만 위치가 바뀝니다. 각 앱이 자신의 기록을 그 폴더의 공유 파일로 복사합니다. TonamoxExample의 Mac 빌드는 이 방식으로 작동하며 App Group을 포함하지 않습니다.
- **샌드박스 앱:** 그룹이 `com.apple.security.application-groups` 권한에 있어야 합니다. Tonamox는 코드 서명에서 그룹을 읽으며, 그룹이 없으면 `configure` 메서드는 `.unavailable` 값을 반환합니다. macOS에서 `group.` 접두사가 붙은 식별자를 사용하려면 그 식별자를 포함하는 프로비저닝 프로파일이 필요합니다. 키체인 항목은 공유되지 않습니다. 로그인 키체인에는 접근 그룹이 없습니다.

`tonamox` CLI와 `swift test` 명령어는 `configure` 메서드를 호출하지 않으므로, 지금까지 사용해 온 경로를 그대로 유지합니다.

---

## 접근 권한(음성)
{: id="permissions-voice" }

`TonamoxVoice` 모듈을 사용하는 경우 `Info.plist` 파일에 다음 키를 추가하십시오.

```xml
<key>NSSpeechRecognitionUsageDescription</key>
<string>Used for voice input to the local AI assistant.</string>
<key>NSMicrophoneUsageDescription</key>
<string>Used to capture your voice for the AI assistant.</string>
```

---

## 접근 권한(로컬 네트워크)
{: id="permissions-local-network" }

iOS에서 다른 컴퓨터의 모델 서버에 연결하면(예를 들어 `LocalProviderEndpoint`의 `baseURL` 값이 Mac의 Ollama 또는 `llama-server`를 가리키는 경우) 아래 문자열과 함께 로컬 네트워크(Local Network) 접근 권한 요청이 표시됩니다. TonamoxExample은 이를 다음과 같이 선언합니다.

```xml
<key>NSLocalNetworkUsageDescription</key>
<string>Connects to a model server on your local network, such as Ollama or llama-server on your Mac.</string>
```

기본 엔드포인트(`localhost:11434`, `127.0.0.1:8080`, `127.0.0.1:10100`)는 루프백 주소이므로 이 키가 필요하지 않습니다.

---

## 개인정보 보호 매니페스트
{: id="privacy-manifests" }

`TonamoxCore` 및 `TonamoxImageGen` 모듈은 각각 리소스 번들(`Tonamox_TonamoxCore.bundle`, `Tonamox_TonamoxImageGen.bundle`)에 `PrivacyInfo.xcprivacy` 파일을 포함하며, Xcode는 이 파일을 읽어 앱의 개인정보 보호 보고서에 반영합니다. 두 파일 모두 추적, 추적 도메인, 수집하는 데이터가 없다고 선언합니다. 두 파일이 선언하는, 사용 이유를 밝혀야 하는 API(required-reason API)는 다음과 같습니다.

| 모듈 | 범주 | 이유 | 사용하는 곳 |
|--------|----------|---------|---------|
| `TonamoxCore` | 파일 타임스탬프(File timestamp) | `C617.1`, `3B52.1` | Caches에 캐시된 원격 카탈로그의 경과 시간. `CoreMLModelTool`에서 컴파일하는 모델(사용자가 선택한 파일일 수 있음)의 지문 |
| `TonamoxCore` | 디스크 공간(Disk space) | `E174.1`, `85F4.1` | 모델 다운로드 전의 여유 공간 확인. 화면 표시를 위해 `ModelDownloads.availableDiskBytes()`에서 반환하는 여유 공간(TonamoxUI의 다운로드 뷰) |
| `TonamoxCore` | 사용자 기본값(User defaults) | `CA92.1` | `DownloadRecords` |
| `TonamoxImageGen` | 사용자 기본값(User defaults) | `CA92.1` | `CoreMLDiffusionModelStore` |

다른 모듈은 이러한 API를 전혀 사용하지 않으며 매니페스트를 포함하지 않습니다. App Group을 설정한 경우에도 `DownloadRecords` 및 `CoreMLDiffusionModelStore` 타입은 `UserDefaults.standard` 값을 읽지만, 앱 자체의 기록을 공유 파일로 한 번 복사하기 위해서만 읽습니다. 이 파일은 App Group의 `UserDefaults` 스위트가 아닌 일반 JSON이므로 `1C8F.1` 이유는 해당하지 않습니다.

**앱에서 선언해야 하는 내용.** Tonamox는 Tonamox 개발자에게 아무것도 보내지 않습니다. 하이브리드 에스컬레이션(더 큰 모델로 전송)은 앱의 `ConsentGate`에서 승인된 후 텍스트(시스템 프롬프트, 질문, 압축된 컨텍스트)를 앱에 설정된 엔드포인트로 보냅니다. 모델 다운로드는 Hugging Face에 파일을 요청하며, 접근이 제한된 저장소의 경우 본인의 토큰을 함께 보냅니다. 앱에 웹 검색을 추가한 경우, 승인을 받은 후 검색어를 검색 서비스로 보냅니다. 이것이 앱에서 수집하는 데이터에 해당하는지는 누가 엔드포인트를 운영하고 요청을 얼마나 오래 보관하는지에 따라 달라집니다. 해당하는 경우 앱 자체의 매니페스트와 App Store 개인정보 보호 세부 정보에 선언하십시오. 예를 들면 앱 기능(App Functionality) 목적의 `NSPrivacyCollectedDataTypeOtherUserContent` 항목입니다.

Tonamox의 매니페스트는 Tonamox 자체 코드에만 적용됩니다. `Package.resolved` 파일에 있는 패키지 중 swift-nio와 swift-crypto만 매니페스트를 포함합니다. LocalLLMClient(`llama.framework` 포함), mlx-swift, mlx-swift-lm을 비롯한 나머지 패키지는 고정된 버전에 매니페스트가 없으므로, 앱의 매니페스트를 작성할 때 이 패키지들의 API 사용 여부를 확인하십시오.

---

## 설치 확인
{: id="verify-the-install" }

```swift
import TonamoxCore

// Should print the display name and size of a model
print(Model.qwen35_2b_slim_text.displayName)       // "Qwen3.5 2B Slim (Text)"
print(Model.qwen35_2b_slim_text.approximateSizeMB) // 1010

// Check hardware compatibility
let fit = HardwareAnalyzer.assess(.qwen35_4b_gguf)
print(fit.fitLevel.label) // "Excellent", "Good", "Marginal", "Streaming" or "Too Large",
                          // from the device and the memory free now
```

---

## 모듈 레퍼런스
{: id="modules-reference" }

필요한 모듈만 가져오십시오.

```swift
import TonamoxCore   // needed by every module except TonamoxAppleIntelligence

import TonamoxUI     // prebuilt SwiftUI tabs
import TonamoxVoice  // voice pipeline
import TonamoxDocs   // RAG document library

import TonamoxAgents             // AgentCrew multi-agent pipeline (iOS 27 / macOS 27 / visionOS 27)
import TonamoxAppleIntelligence  // FoundationModels agents; no TonamoxCore dependency (iOS 27 / macOS 27 / visionOS 27)
import TonamoxImageGen           // text-to-image: Core ML Stable Diffusion on device; FLUX via mflux on macOS
import TonamoxServer             // OpenAI-compatible local server for an on-device model
```

`tonamox` 명령줄 도구와 `tonamox-mcp` 서버는 별도의 실행 파일 제품(macOS)입니다. [CLI]({{ '/guide/cli' | relative_url }}) 및 [MCP 서버]({{ '/guide/mcp' | relative_url }}) 페이지를 참고하십시오.
