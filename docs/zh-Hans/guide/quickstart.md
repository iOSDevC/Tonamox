---
layout: docs
title: 快速入门
description: "在5分钟内让Tonamox在你的iOS或macOS App中运行起来。"
lang: zh-Hans
source_rev: 93921333999ab194051b59285c8a2858dc861fb1
source_hash: 5336a388451b1594
source_date: "2026-12-23"
search_exclude: true
---

# 快速入门
{: .no_toc id="quick-start" }

在5分钟内让设备端LLM推理在你的App中运行起来。

## 本页目录
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## 1. 添加软件包
{: id="1-add-the-package" }

{: .warning }
> 此分支目前还不能作为软件包添加：它依赖一个尚未发布的LocalLLMClient复刻（fork）。以下步骤适用于使用上游软件包的提交，例如`development`上的`dffb18c`，其模型和API比此处展示的更旧。请参阅[构建此分支]({{ '/guide/installation' | relative_url }}#building-this-branch)。

需要Xcode 16.3或更高版本（Swift 6.1）。

在Xcode中：选择**File → Add Package Dependencies…**，输入`https://github.com/iOSDevC/Tonamox`，将**Dependency Rule**设为**Commit**，然后粘贴`development`上某个提交的SHA。接着，在App target的**Build Settings**中，将**C++ and Objective-C Interoperability**设为**C++ / Objective-C++**（`SWIFT_OBJC_INTEROP_MODE = objcxx`）。凡是导入`TonamoxCore`或任何基于它构建的模块的target，都需要此设置。

在`Package.swift`中：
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

SwiftPM会拒绝对Tonamox使用版本要求（`from:`或`exact:`）。请改为固定到`development`上某个提交的SHA；请参阅[固定到某个提交]({{ '/guide/installation' | relative_url }}#pin-a-commit)。

---

## 2. 添加权限（entitlement）
{: id="2-add-the-entitlements" }

在Xcode中，打开target的**Signing & Capabilities**标签页，添加**Increased Memory Limit**和**Extended Virtual Addressing**。或者将以下内容添加到`.entitlements`：

```xml
<key>com.apple.developer.kernel.increased-memory-limit</key>
<true/>
<key>com.apple.developer.kernel.extended-virtual-addressing</key>
<true/>
```

---

## 3. 第一次聊天
{: id="3-your-first-chat" }

```swift
import TonamoxCore

// Simplest possible usage — one line
let reply = try await Tonamox.chat("Hello, what can you do?")
print(reply)
```

首次调用会自动下载`Qwen3.5 2B Slim (Text)`（约1 GB），并将其缓存，供之后启动时使用。

{: .note }
> 默认模型是MLX模型，而MLX需要支持Metal的GPU。在iOS模拟器中，加载会失败，并显示*MLX models can't run on the iOS Simulator*。请在设备或Mac上运行；在模拟器中，也可以使用`ModelManager.shared.load(_:)`加载GGUF模型，它会先下载模型，然后在模拟器中用CPU运行。

---

## 4. 可复用的实例（推荐）
{: id="4-reusable-instance-recommended" }

只加载一次模型，并在多次调用中复用：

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

## 5. 开箱即用的SwiftUI界面
{: id="5-drop-in-swiftui-interface" }

添加`TonamoxUI`，即可使用现成的聊天、视觉和OCR视图。在你自己的`TabView`中组合这些公开的标签页视图：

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

标签页不会自行下载任何内容：所选模型不在此设备上时，它们会显示一个占位界面，其中包含模型大小、可用空间和“**Download**”按钮，下载完成后便会继续。如果希望改为在首次发送或运行时下载，请传入`autoDownload: true`。

`TextChatTab(offersHuggingFaceSearch: true)`会在模型菜单的开头显示“**搜索Hugging Face…**”，用于为此设备搜索、检查和下载模型。如果要在重新启动后再次列出这些下载的模型，请在`App`的`init`中调用`DownloadRecords.standard.registerDownloaded()`（`import TonamoxCore`），且须在第一个视图读取模型列表之前调用。请参阅[示例App]({{ '/guide/models' | relative_url }}#the-example-apps)。

---

## 后续步骤
{: id="next-steps" }

- [安装详情 →]({{ '/guide/installation' | relative_url }})
- [选择合适的模型 →]({{ '/guide/models' | relative_url }})
- [了解后端 →]({{ '/guide/backends' | relative_url }})
- [API参考 →]({{ '/api/core' | relative_url }})
