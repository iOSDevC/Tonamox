<!-- source_rev: f77285e970f1cf77078ad85d3b4ea6ef338bcf47 source_hash: d2e7a7c73b96fe45 source_date: 2026-12-25 -->

[English](README.md) · [Español](README.es.md) · [한국어](README.ko.md) · [简体中文](README.zh-Hans.md)

> 本页为机器翻译，未经母语者审阅。

<p align="center">
  <img src="docs/media/logo.png" alt="TONAMOX" width="260">
</p>

<a id="tonamox"></a>
# TONAMOX

> 在2026年10月之前，TONAMOX以AuraLocal的名称发布。磁盘上的文件夹保留`AuraLocal`名称（`<Application Support>/AuraLocal/…`、`Caches/AuraLocal/…`），以便继续读取早期构建版本下载的模型、对话和缓存。

适用于iOS/macOS/visionOS的轻量级设备端LLM和VLM Swift软件包。可运行Qwen3.5、Gemma 4、LFM3、Granite 4.2、MiniCPM5等模型，默认在本地私密运行（除非你主动启用向云端的转交（escalation），否则不需要API密钥）。同时支持MLX（Apple芯片的GPU）和llama.cpp/GGUF，后者最大支持70B，包括在Mac上逐层运行（layer streaming）内存放不下的模型。

> **此分支目前还无法从全新克隆构建**：它需要一个尚未发布的LocalLLMClient复刻（fork）。请参阅[安装](#installation)。

**文档**：[TONAMOX文档](https://iosdevc.github.io/Tonamox/zh-Hans/)，包括安装、混合推理、RAG、CLI和其他指南。以下是研究笔记，并非已发布的功能：[分布式推理](https://iosdevc.github.io/Tonamox/guide/distributed)。

---

<a id="requirements"></a>
## 要求

- **iOS 18+** / **macOS 15+** / **visionOS 2+**
- **Xcode 16.3+**（Swift 6.1：LocalLLMClient 0.5.0和mlx-swift-lm 3.31.3声明的tools-version为6.1）；构建`TonamoxAppleIntelligence`和`TonamoxAgents`需要**Xcode 27**（iOS 27 / macOS 27 SDK），这两个模块导入FoundationModels，运行时需要iOS 27 / macOS 27 / visionOS 27；构建`TonamoxImageGen`和`tonamox` CLI需要**Xcode 26.4+**（26.4 SDK），两者都使用`ImagePlaygroundOptions`
- **Swift 6.1+**（启用C++互操作模式，llama.cpp需要它）
- **iPhone和iPad上的GGUF模型：需要A13或更新的芯片，在iPad上也可以是M1或更新的芯片**。iPhone XS、XS Max和XR（A12），以及配备A10、A12、A12X或A12Z的iPad，没有此分支的llama.cpp iOS构建所使用的ARM点积（dot product）指令，因此GGUF会在下载之前被拒绝（尚未在这类设备上试过）。MLX模型、远程模型，以及系统提供时的Apple Intelligence都不需要该指令
- `Increased Memory Limit`**和**`Extended Virtual Addressing`权限（entitlement）（大于500 MB的模型两者都需要；有了第二项，iOS才能将大型模型文件映射到内存）

> **注意**：C++互操作性要求意味着，所有导入`TonamoxCore`或任何基于它构建的模块的target都必须在其`Package.swift`的`swiftSettings`中启用`.interoperabilityMode(.Cxx)`。在Xcode的App target中，请将构建设置设为`SWIFT_OBJC_INTEROP_MODE = objcxx`（`Examples/ModelFinder/project.yml`就是这样做的）。

---

<a id="installation"></a>
## 安装

> **此分支目前还无法安装**。它的`Package.swift`依赖`../LocalLLMClient-tonamox`，这是LocalLLMClient的一个本地复刻，尚未发布。由此带来两个结果：
>
> - **全新克隆无法构建**。`swift build`、`swift test`和示例App都需要该文件夹与检出目录位于同一级。它是基于llama.cpp b13580重新构建的LocalLLMClient 0.5.0（`edc39ef`），使用本地构建的xcframework。此仓库不包含其源代码；[contrib/localllmclient](contrib/localllmclient/README.md)中的补丁是另行向上游提出的建议，不能替代它。
> - **它不能作为软件包依赖项**。如果通过URL获取的软件包依赖本地软件包，SwiftPM会拒绝它，无论使用提交规则还是分支规则。
>
> `development`在`dffb18c`处仍声明上游的LocalLLMClient 0.5.0（llama.cpp b8851），因此以下步骤适用于该提交，或复刻发布后更晚的提交。它的模型目录和API比此处介绍的更旧。终端桥接（`Sources/TonamoxExample/TerminalBridge`）是一个没有依赖项的独立软件包，无需该复刻即可构建。

通过Swift Package Manager添加（在Xcode的**Add Package**对话框中，请选择提交规则，而不是版本规则）：

```
https://github.com/iOSDevC/Tonamox
```

或者在`Package.swift`中添加，并固定到`development`上的某个提交：

```swift
// swift-tools-version: 6.0
.package(url: "https://github.com/iOSDevC/Tonamox", revision: "<commit SHA from development>")
```

> 版本要求（`from:` / `exact:`）无法解析。该提交通过`revision:`依赖LocalLLMClient（其`unsafeFlags`使其无法按版本固定），而SwiftPM会拒绝这样的软件包：自身按版本固定，依赖项却按修订版本或分支固定。`branch: "development"`会在你不知情时变动；如果此分支的清单在复刻发布之前进入该分支，它将无法再解析。

如果你的软件包导入`TonamoxCore`，请添加C++互操作设置：

```swift
.target(
    name: "MyTarget",
    dependencies: [.product(name: "TonamoxCore", package: "Tonamox")],
    swiftSettings: [.interoperabilityMode(.Cxx)]
)
```

<a id="dependencies"></a>
### 依赖项

| 依赖项 | 用途 |
|-----------|---------|
| [mlx-swift-lm](https://github.com/ml-explore/mlx-swift-lm) | 为`.mlx`模型提供MLX GPU推理 |
| [mlx-swift](https://github.com/ml-explore/mlx-swift) | mlx-swift-lm底层的MLX数组和Metal内核（`0.31.3..<0.31.5`：0.31.5无法为iOS构建，一份尚未关闭的报告指出0.31.6在iOS 27上于`main()`之前挂起） |
| [LocalLLMClient](https://github.com/tattn/LocalLLMClient) | llama.cpp的Swift封装：GGUF推理 + Metal内核。此分支使用0.5.0的一个未发布的复刻，基于llama.cpp b13580（[安装](#installation)） |
| [swift-transformers](https://github.com/huggingface/swift-transformers) | `Tokenizers`：MLX模型的分词 |
| [swift-jinja](https://github.com/huggingface/swift-jinja) | `Jinja`：渲染每个GGUF的聊天模板，使各轮对话带有真正的角色（从2.3.5起；解析LocalLLMClient时已经包含它） |
| [ml-stable-diffusion](https://github.com/apple/ml-stable-diffusion) | `StableDiffusion`：为`TonamoxImageGen`提供Core ML文本生成图像（固定为`exact: "1.1.1"`：上游`main`要求swift-transformers 0.1.8；在visionOS上不链接） |

`TonamoxCore`和`TonamoxImageGen`附带`PrivacyInfo.xcprivacy`清单，其中声明不跟踪、不收集数据，并列出它们使用的需要说明原因的API（required-reason API）；你的App仍需声明的内容，请参阅[隐私清单](https://iosdevc.github.io/Tonamox/zh-Hans/guide/installation#privacy-manifests)。

<a id="modules"></a>
### 模块

| 模块 | 内容 |
|--------|----------|
| `TonamoxCore` | 核心推理、双后端引擎、模型、对话持久化、混合推理转交、设备端机器学习工具、Hugging Face兼容性检查器、模型下载、结构化输出（`TonamoxSession`） |
| `TonamoxUI` | 用于开箱即用界面的SwiftUI视图和ViewModel |
| `TonamoxVoice` | 轮流对话式语音（设备端STT + TTS），100%本地 |
| `TonamoxDocs` | RAG文档库：PDF、DOCX、文本、图像 · TF-IDF或multilingual-e5-small嵌入 |
| `TonamoxAppleIntelligence` | Apple FoundationModels智能体、工具和结构化输出（iOS 27 / macOS 27 / visionOS 27） |
| `TonamoxAgents` | 可复用的多智能体编排（`AgentCrew`），其Architect步骤支持混合推理转交 |
| `TonamoxImageGen` | 文本生成图像：设备端Core ML Stable Diffusion（iOS + macOS），使用内置模型，或检查并采用Hugging Face上的模型；通过mflux使用FLUX + LoRA（macOS） |
| `TonamoxServer` | 为设备端模型提供与OpenAI兼容的本地HTTP服务器，并可选用浏览器聊天页面 |

---

<a id="license"></a>
## 许可证

Tonamox采用双重许可：GNU Affero通用公共许可证，或由版权所有者提供的商业许可证。本节是译文；如有出入，以英文文本和LICENSE文件为准。

**AGPL-3.0-or-later**。Tonamox是自由软件：你可以依据自由软件基金会发布的[GNU Affero通用公共许可证](LICENSE)的条款再分发和/或修改它，可以使用该许可证的第3版，也可以（由你选择）使用任何更新的版本。

Copyright (C) 2026 iOSDevC

发布Tonamox是希望它能有用，但不提供任何担保；甚至不提供对适销性或特定用途适用性的默示担保。详情请参阅GNU Affero通用公共许可证。

**商业许可证**。如果要在AGPL条款不合适的情况下使用Tonamox，例如闭源App、在App Store发布，或不公开源代码的网络服务，请向版权所有者获取商业许可证：联系[iOSDevC](https://github.com/iOSDevC)。

- **AGPL对你的App意味着什么**：链接了Tonamox并对外分发的App或软件包，必须以与AGPL-3.0兼容的条款发布，并提供其源代码。如果你修改了Tonamox，并让他人通过网络使用它，也必须向他们提供你所修改版本的源代码。AGPL的条件与App Store的条款相冲突。
- **早期版本**：在许可证变更之前发布的提交（直至`1647874`，包括`v0.1.0`标签）仍可按其发布时附带的MIT许可证使用。
- **贡献**按[CONTRIBUTING.md](CONTRIBUTING.md)中的条款接受，这些条款使商业许可证得以继续提供。
- **依赖项**保留各自的许可证（MIT、Apache-2.0、BSD），均与AGPL-3.0和商业许可证兼容。请参阅[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
- 运行时下载的**模型**不属于Tonamox，并有各自的许可证；使用或再分发模型之前，请查看其模型卡片。

---

完整的README为英文：[README.md](README.md)。
