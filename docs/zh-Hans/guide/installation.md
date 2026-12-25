---
layout: docs
title: 安装
description: "通过Swift Package Manager将Tonamox添加到你的iOS、macOS或visionOS项目。"
lang: zh-Hans
source_rev: dd886ba5c4baf3f6088554ed05330cfedb8c861d
source_hash: 4ab6c2f19d564867
source_date: "2026-12-25"
search_exclude: true
---

# 安装
{: .no_toc id="installation" }

## 本页目录
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

{: .important }
> Tonamox依据**AGPL-3.0-or-later**授权，或依据版权所有者提供的商业许可证授权。根据AGPL，链接了Tonamox并对外分发的App或软件包，必须以与AGPL-3.0兼容的条款发布，并提供其源代码；如果你修改了Tonamox，并让他人通过网络使用它，也必须向他们提供你所修改版本的源代码。AGPL的条件与App Store的条款相冲突；闭源App、在App Store发布，或不公开源代码的网络服务，都需要商业许可证。你下载的模型有各自的许可证。如译文与原文有出入，以英文文本和LICENSE文件为准。请参阅[许可证]({{ '/license' | relative_url }})。

## 要求
{: id="requirements" }

| 要求 | 最低版本 |
|-------------|---------|
| iOS | 18.0+ |
| macOS | 15.0+ |
| visionOS | 2.0+ |
| Xcode | 16.3+（Swift 6.1）；`TonamoxAppleIntelligence`和`TonamoxAgents`需要Xcode 27；`TonamoxImageGen`和`tonamox` CLI需要Xcode 26.4 |
| Swift | 6.1工具链（你的清单可以保持tools-version 6.0） |
| 芯片（在iPhone和iPad上使用GGUF模型时） | A13或更新的芯片；在iPad上也可以是M1或更新的芯片 |

{: .important }
> Tonamox需要**Swift 6.1**工具链，因为LocalLLMClient 0.5.0和mlx-swift-lm声明的tools-version为6.1；还需要**C++互操作模式**，因为llama.cpp后端（`LocalLLMClient`）包含C++头文件。凡是导入`TonamoxCore`或任何基于它构建的模块的target，都必须启用C++互操作性。`TonamoxAppleIntelligence`和`TonamoxAgents`导入FoundationModels，因此只能使用iOS 27 / macOS 27 SDK（Xcode 27）构建，其API在运行时需要iOS 27、macOS 27或visionOS 27。`TonamoxImageGen`以及基于它构建的`tonamox` CLI使用`ImagePlaygroundOptions`，它最早出现在26.4 SDK（Xcode 26.4）中。

**GGUF与较旧的芯片**。在此分支上，llama.cpp的iOS构建使用ARM的点积（dot product）指令。A13之前的芯片没有该指令，例如iPhone XS、XS Max和XR的A12，以及部分iPad的A10、A12、A12X或A12Z。在这些设备上，GGUF模型会在下载或加载之前被拒绝，并抛出`UnsupportedGGUFChipError`。MLX模型和远程模型不需要该指令。尚未在配备这类芯片的设备上试过这一拒绝行为。Mac和模拟器不受影响。

---

## 构建此分支
{: id="building-this-branch" }

{: .warning }
> 此分支目前还无法安装。它的`Package.swift`依赖`../LocalLLMClient-tonamox`，这是LocalLLMClient的一个本地复刻（fork），尚未发布。

- **全新克隆无法构建**。`swift build`、`swift test`和示例App都需要该文件夹与检出目录位于同一级。它是基于llama.cpp b13580重新构建的LocalLLMClient 0.5.0（`edc39ef`），使用本地构建的xcframework。此仓库不包含其源代码。[`contrib/localllmclient`](https://github.com/iOSDevC/Tonamox/tree/development/contrib/localllmclient)中的补丁是另行向上游提出的建议，不能替代它。
- **它不能作为软件包依赖项**。如果通过URL获取的软件包依赖本地软件包，SwiftPM会拒绝它（`is required using a revision-based requirement and it depends on local package`），无论使用提交规则还是分支规则。
- **目前可以使用的版本**。`development`在`dffb18c`处仍声明上游的LocalLLMClient 0.5.0（llama.cpp b8851）。[Swift Package Manager](#swift-package-manager)中的步骤适用于该提交，或复刻发布后更晚的提交。它的模型目录和API比本指南介绍的更旧。
- **示例App**。`TonamoxExample.xcodeproj`以`../../../AuraLocal`引用此软件包，因此检出文件夹必须命名为`AuraLocal`。
- **没有该复刻时**，此分支只能构建终端桥接，因为该软件包没有依赖项：`swift build --package-path Sources/TonamoxExample/TerminalBridge`。

---

## Swift Package Manager
{: id="swift-package-manager" }

{: .important }
> 这些步骤不适用于此分支自身的提交。请参阅[构建此分支](#building-this-branch)。

### Xcode（推荐）
{: id="xcode-recommended" }

1. 在Xcode中打开你的项目
2. 选择**File → Add Package Dependencies…**
3. 输入仓库的URL：
   ```
   https://github.com/iOSDevC/Tonamox
   ```
4. 在**Dependency Rule**下选择**Commit**，然后粘贴`development`上某个提交的SHA。版本规则无法解析；请参阅[固定到某个提交](#pin-a-commit)。
5. 将需要的模块添加到你的target
6. 在App target的**Build Settings**中，将**C++ and Objective-C Interoperability**设为**C++ / Objective-C++**（`SWIFT_OBJC_INTEROP_MODE = objcxx`）。凡是导入`TonamoxCore`或任何基于它构建的模块的target，都需要此设置。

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
> `.interoperabilityMode(.Cxx)`设置是**必需的**。没有它，构建会失败，并显示`module 'TonamoxCore' was built with C++ interoperability enabled, but current compilation does not enable C++ interoperability`（消息中会指出你所导入的Tonamox模块）。

### 固定到某个提交
{: id="pin-a-commit" }

`development`在`dffb18c`处按修订版本依赖LocalLLMClient，因此SwiftPM会拒绝对Tonamox使用版本要求（`from:`或`exact:`）。请在`revision:`中填写`development`上某个提交的SHA。`branch: "development"`会随每次推送而变动；如果此分支的清单在复刻发布之前进入该分支，它将无法再解析。

---

## 依赖项
{: id="dependencies" }

Tonamox有6个直接依赖项。你无需将它们添加到自己的清单中，但在此分支上，第一个依赖项必须手动提供（请参阅[构建此分支](#building-this-branch)）：

| 软件包 | 用途 |
|---------|---------|
| [LocalLLMClient](https://github.com/tattn/LocalLLMClient) 0.5.0 | llama.cpp的Swift封装：GGUF推理。上游0.5.0捆绑的是构建版本b8851；此分支使用基于b13580的本地未发布复刻进行构建（`../LocalLLMClient-tonamox`） |
| [mlx-swift-lm](https://github.com/ml-explore/mlx-swift-lm) 3.31.3或更高版本 | 为`.mlx`模型提供MLX GPU推理 |
| [mlx-swift](https://github.com/ml-explore/mlx-swift) 0.31.3或更高版本，但低于0.31.5 | mlx-swift-lm底层的MLX数组和Metal内核。0.31.5无法为iOS构建（mlx-swift #436）；一份尚未关闭的报告（#485）指出App在iOS 27上于`main()`之前挂起，涉及的版本是0.31.6；在没有Tonamox锁定文件的情况下，解析会得到0.31.4 |
| [swift-transformers](https://github.com/huggingface/swift-transformers) 1.3.0或更高版本 | 用于MLX模型以及Core ML文本嵌入工具（multilingual-e5）的分词器 |
| [swift-jinja](https://github.com/huggingface/swift-jinja) 2.3.5或更高版本 | 渲染每个GGUF模型的聊天模板，使llama.cpp的各轮对话获得真正的角色，并由Tonamox自行决定何时可以保留KV缓存 |
| [ml-stable-diffusion](https://github.com/apple/ml-stable-diffusion) 1.1.1（精确版本） | 在iOS和macOS上为`TonamoxImageGen`提供Core ML Stable Diffusion（在visionOS上不链接） |

---

## 权限（entitlement）
{: id="entitlements" }

将以下权限添加到你的`.entitlements`文件。如果没有它们，在加载大于约500 MB的模型时，操作系统会终止你的App。

```xml
<key>com.apple.developer.kernel.increased-memory-limit</key>
<true/>
<key>com.apple.developer.kernel.extended-virtual-addressing</key>
<true/>
```

对于使用存放在沙盒之外的GGUF模型的macOS App：

```xml
<key>com.apple.security.files.user-selected.read-write</key>
<true/>
```

---

## App Group（在App之间共享储存空间）
{: id="app-groups-sharing-storage-between-apps" }

可选。你的多个App可以通过一个App Group共享Tonamox的模型、记录、对话、文档索引和（在iOS上）密钥。哪些内容会共享、哪些会移动、哪些会拷贝，请参阅[在App之间共享储存空间]({{ '/guide/models' | relative_url }}#sharing-storage-between-apps-app-group)。

1. **权限**。将该群组添加到每个App的iOS权限中：

   ```xml
   <key>com.apple.security.application-groups</key>
   <array>
       <string>group.com.example.apps</string>
   </array>
   ```

   在设备上，该群组必须已为你的团队注册，并包含在每个App的预置描述文件中。启用此功能后，自动签名会完成这项工作。模拟器构建版本不需要描述文件，因为模拟器会读取嵌入在二进制文件中的权限。钥匙串项目不需要`keychain-access-groups`条目：在iOS上，App Group标识符同时也是钥匙串访问群组。
2. **先配置**。在每个App中，请在`App.init`里调用`TonamoxSharedStorage.configure(appGroup:)`，且须先于任何其他Tonamox调用。首次访问储存空间时，配置即固定，之后的`configure`会被忽略：

   ```swift
   init() {
       let result = TonamoxSharedStorage.configure(appGroup: "group.com.example.apps")
       // .applied(.appGroup(identifier:container:)) on iOS with the entitlement
       // .unavailable(appGroup:) without it: storage stays private, nothing moves
       // .ignored(current:firstUse:) if storage was already used
       DownloadRecords.standard.registerDownloaded()
   }
   ```

3. **刷新**。观察`TonamoxSharedStorage.didChangeNotification`，以便重新载入其他App更改的内容；场景变为活跃状态时也要重新载入，因为被挂起的App会错过这些信号。TonamoxUI的`ModelDownloadCenter`和TonamoxDocs的`DocsTab`已经会观察它。

在macOS上：

- **未启用App沙盒（App Sandbox）的App**：不需要任何权限。`configure`返回`.applied(.userWide(identifier:))`。文件保留在`~/Library/Application Support`中，该用户的所有进程本来就共享此位置。只有下载记录和图像模型记录会改变位置：每个App会将自己的记录拷贝到那里的一个共享文件中。TonamoxExample的Mac构建版本就是这样工作的，不带有App Group。
- **启用沙盒的App**：该群组必须列在`com.apple.security.application-groups`中。Tonamox从代码签名中读取它；如果没有，`configure`会返回`.unavailable`。在macOS上，以`group.`开头的标识符需要包含它的预置描述文件。钥匙串项目不会共享：登录钥匙串没有访问群组。

`tonamox` CLI和`swift test`从不调用`configure`，因此会继续使用它们一直以来所用的路径。

---

## 权限（语音）
{: id="permissions-voice" }

如果使用`TonamoxVoice`，请将以下键添加到`Info.plist`：

```xml
<key>NSSpeechRecognitionUsageDescription</key>
<string>Used for voice input to the local AI assistant.</string>
<key>NSMicrophoneUsageDescription</key>
<string>Used to capture your voice for the AI assistant.</string>
```

---

## 权限（本地网络）
{: id="permissions-local-network" }

在iOS上，访问另一台机器上的模型服务器时（即`LocalProviderEndpoint`的`baseURL`指向该机器，例如你Mac上的Ollama或`llama-server`），系统会显示带有以下字符串的“本地网络”权限提示。TonamoxExample声明了它：

```xml
<key>NSLocalNetworkUsageDescription</key>
<string>Connects to a model server on your local network, such as Ollama or llama-server on your Mac.</string>
```

默认端点（`localhost:11434`、`127.0.0.1:8080`、`127.0.0.1:10100`）是环回地址，不需要此权限。

---

## 隐私清单
{: id="privacy-manifests" }

`TonamoxCore`和`TonamoxImageGen`各自在其资源包（`Tonamox_TonamoxCore.bundle`、`Tonamox_TonamoxImageGen.bundle`）中附带一个`PrivacyInfo.xcprivacy`，Xcode会将其读入你的App的隐私报告。两者均声明不跟踪、没有跟踪域名、不收集数据。它们声明了以下需要说明原因的API（required-reason API）：

| 模块 | 类别 | 原因 | 用于 |
|--------|----------|---------|---------|
| `TonamoxCore` | 文件时间戳 | `C617.1`、`3B52.1` | Caches中已缓存的远程模型目录的存在时长；`CoreMLModelTool`所编译模型的指纹，该模型可以是用户选取的文件 |
| `TonamoxCore` | 磁盘空间 | `E174.1`、`85F4.1` | 下载模型前的可用空间检查；`ModelDownloads.availableDiskBytes()`返回的供显示的可用空间（TonamoxUI的下载视图） |
| `TonamoxCore` | 用户默认设置 | `CA92.1` | `DownloadRecords` |
| `TonamoxImageGen` | 用户默认设置 | `CA92.1` | `CoreMLDiffusionModelStore` |

其他模块不使用这些API，也不附带清单。配置App Group后，`DownloadRecords`和`CoreMLDiffusionModelStore`仍会读取`UserDefaults.standard`，但仅用于将App自己的记录一次性拷贝到共享文件中。该文件是普通JSON，而不是App Group的`UserDefaults`套件，因此`1C8F.1`原因不适用。

**你的App需要声明的内容**。Tonamox不会向其开发者发送任何内容。混合推理的转交（escalation）会在你的`ConsentGate`批准之后，将文本（系统提示词、问题和压缩后的上下文）发送到你的App所配置的端点；模型下载会向Hugging Face请求文件，对于访问受限的仓库会附带你的令牌；如果你的App加入了网页搜索，它会在获得批准后将搜索内容发送到搜索服务。这些是否属于你的App所收集的数据，取决于端点由谁运行以及请求保留多久；因此，如果适用，请在你的App自己的清单和App Store隐私详情中声明，例如用于App功能（App Functionality）的`NSPrivacyCollectedDataTypeOtherUserContent`。

Tonamox的清单只涵盖其自身的代码。在其`Package.resolved`所列的软件包中，只有swift-nio和swift-crypto附带清单；其余软件包，包括LocalLLMClient及其`llama.framework`、mlx-swift和mlx-swift-lm，在所固定的版本中均不附带清单，因此请检查它们的API使用情况，以完善你的App的清单。

---

## 验证安装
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

## 模块参考
{: id="modules-reference" }

只导入需要的模块：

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

`tonamox`命令行工具和`tonamox-mcp`服务器是单独的可执行产品（macOS）。请参阅[CLI]({{ '/guide/cli' | relative_url }})和[MCP服务器]({{ '/guide/mcp' | relative_url }})。
