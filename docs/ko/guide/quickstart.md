---
layout: docs
title: 빠른 시작
description: "iOS 또는 macOS 앱에서 5분 이내에 Tonamox를 실행하는 방법입니다."
lang: ko
source_rev: 93921333999ab194051b59285c8a2858dc861fb1
source_hash: 5336a388451b1594
source_date: "2026-12-23"
search_exclude: true
---

# 빠른 시작
{: .no_toc id="quick-start" }

앱에서 5분 이내에 온디바이스 LLM 추론을 실행합니다.

## 목차
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## 1. 패키지 추가
{: id="1-add-the-package" }

{: .warning }
> 이 브랜치는 아직 패키지로 추가할 수 없습니다. 공개되지 않은 LocalLLMClient 포크에 의존하기 때문입니다. 아래 단계는 `development` 브랜치의 `dffb18c` 커밋처럼 업스트림 패키지를 사용하는 커밋에서 작동하며, 그 커밋의 모델과 API는 여기에 나온 것보다 오래되었습니다. [이 브랜치 빌드]({{ '/guide/installation' | relative_url }}#building-this-branch) 섹션을 참고하십시오.

Xcode 16.3 이상(Swift 6.1)이 필요합니다.

Xcode에서 **File → Add Package Dependencies…** 메뉴를 선택하고 `https://github.com/iOSDevC/Tonamox` 주소를 입력한 다음, **Dependency Rule** 항목을 **Commit** 값으로 설정하고 `development` 브랜치의 커밋 SHA를 붙여넣으십시오. 그런 다음 앱 타깃의 **Build Settings** 탭에서 **C++ and Objective-C Interoperability** 항목을 **C++ / Objective-C++** 값(`SWIFT_OBJC_INTEROP_MODE = objcxx`)으로 설정하십시오. `TonamoxCore` 모듈이나 이를 기반으로 만든 모듈을 가져오는 모든 타깃에 이 설정이 필요합니다.

`Package.swift` 파일에서는 다음과 같이 추가하십시오.
```swift
// swift-tools-version: 6.0
platforms: [.iOS(.v18), .macOS(.v15)],   // Tonamox's minimums (visionOS: .v2)
dependencies: [
    .package(url: "https://github.com/iOSDevC/Tonamox", revision: "<commit SHA from development>"),
],
targets: [
    .target(
        name: "MyTarget",
        dependencies: [.product(name: "TonamoxCore", package: "Tonamox")],
        swiftSettings: [.interoperabilityMode(.Cxx)]  // required
    )
]
```

SwiftPM은 Tonamox에 대한 버전 요구 사항(`from:` 또는 `exact:`)을 거부합니다. 대신 `development` 브랜치의 커밋 SHA로 고정하십시오. [커밋 고정]({{ '/guide/installation' | relative_url }}#pin-a-commit) 섹션을 참고하십시오.

---

## 2. 권한(entitlement) 추가
{: id="2-add-the-entitlements" }

Xcode에서 타깃의 **Signing & Capabilities** 탭을 열고 **Increased Memory Limit** 및 **Extended Virtual Addressing** 항목을 추가하십시오. 또는 `.entitlements` 파일에 다음을 추가하십시오.

```xml
<key>com.apple.developer.kernel.increased-memory-limit</key>
<true/>
<key>com.apple.developer.kernel.extended-virtual-addressing</key>
<true/>
```

---

## 3. 첫 대화
{: id="3-your-first-chat" }

```swift
import TonamoxCore

// Simplest possible usage — one line
let reply = try await Tonamox.chat("Hello, what can you do?")
print(reply)
```

처음 호출하면 `Qwen3.5 2B Slim (Text)` 모델(~1 GB)을 자동으로 다운로드하고, 다음 실행부터 사용할 수 있도록 캐시에 저장합니다.

{: .note }
> 기본 모델은 MLX 모델이며, MLX에는 Metal GPU가 필요합니다. iOS 시뮬레이터에서는 *MLX models can't run on the iOS Simulator* 오류가 발생하며 로드에 실패합니다. 기기나 Mac에서 실행하거나, 시뮬레이터에서는 `ModelManager.shared.load(_:)` 메서드로 GGUF 모델을 로드하십시오. 이 메서드는 먼저 모델을 다운로드하고, 시뮬레이터에서는 CPU로 실행합니다.

---

## 4. 재사용할 수 있는 인스턴스(권장)
{: id="4-reusable-instance-recommended" }

모델을 한 번 로드하여 여러 호출에서 재사용하십시오.

```swift
import Combine
import TonamoxCore

@MainActor
class MyViewModel: ObservableObject {
    @Published var response = ""
    private var llm: Tonamox?

    func setup() async throws {
        llm = try await Tonamox.text(.qwen35_2b_slim_text) { progress in
            print(progress)  // "Downloading Qwen3.5 2B Slim (Text): 42%"
        }
    }

    func ask(_ question: String) async throws {
        guard let llm else { return }
        for try await token in llm.stream(question) {
            response += token
        }
    }
}
```

---

## 5. 바로 사용할 수 있는 SwiftUI 인터페이스
{: id="5-drop-in-swiftui-interface" }

미리 만들어진 대화, 비전, OCR 뷰를 사용하려면 `TonamoxUI` 모듈을 추가하십시오. 공개(public) 탭 뷰를 직접 만든 `TabView` 안에 배치하십시오.

```swift
import SwiftUI
import TonamoxUI

@main
struct MyApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                TextChatTab()
                    .tabItem { Label("Chat", systemImage: "text.bubble") }
                VisionTab()
                    .tabItem { Label("Vision", systemImage: "eye") }
                OCRTab()
                    .tabItem { Label("OCR", systemImage: "doc.text.viewfinder") }
            }
        }
    }
}
```

탭은 자동으로는 아무것도 다운로드하지 않습니다. 선택한 모델이 이 기기에 없으면 모델의 크기, 여유 공간, **Download** 버튼이 있는 안내 화면을 표시하고, 다운로드가 끝나면 이어서 진행합니다. 처음 보내거나 실행할 때 다운로드하게 하려면 `autoDownload: true` 인수를 전달하십시오.

`TextChatTab(offersHuggingFaceSearch: true)` 뷰를 사용하면 모델 메뉴의 맨 앞에 **Hugging Face 검색…** 항목이 표시되며, 이 항목으로 이 기기에 맞는 모델을 검색하고 확인하고 다운로드할 수 있습니다. 앱을 다시 실행한 후에도 다운로드한 모델을 목록에 표시하려면, 첫 번째 뷰가 모델 목록을 읽기 전에 `App` 타입의 `init` 안에서 `DownloadRecords.standard.registerDownloaded()` 메서드를 호출하십시오(`import TonamoxCore` 필요). [예제 앱]({{ '/guide/models' | relative_url }}#the-example-apps) 섹션을 참고하십시오.

---

## 다음 단계
{: id="next-steps" }

- [설치 세부 정보 →]({{ '/guide/installation' | relative_url }})
- [알맞은 모델 선택 →]({{ '/guide/models' | relative_url }})
- [백엔드 이해 →]({{ '/guide/backends' | relative_url }})
- [API 레퍼런스 →]({{ '/api/core' | relative_url }})
