---
layout: docs
title: 后端
description: "Tonamox的双后端架构如何针对每个模型和每台设备，在MLX与llama.cpp/GGUF之间作出选择。"
lang: zh-Hans
source_rev: 3f5f9cee78578e9f5aff1c717ea565ff9c7c6bb7
source_hash: ae4f82043477dc5e
source_date: "2026-12-25"
search_exclude: true
---

# 后端
{: .no_toc id="backends" }

## 本页目录
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## 概述
{: id="overview" }

Tonamox在内部使用两个运行引擎，由`BackendRouter`自动选择：

| 后端 | 引擎 | 格式 | 平台 | 内存峰值（估算） |
|---------|--------|---------|-----------|---------|
| `MLXBackend` | mlx-swift | `.mlx` | iOS设备 + macOS（不包括模拟器） | 约1 – 20 GB |
| `LlamaCppBackend` | llama.cpp | `.gguf` | iOS + macOS，模型能放入内存时 | 约1 – 40 GB |
| `LayerStreamingBackend` | llama.cpp + mmap | `.gguf` | macOS，模型放不进内存时；iPhone、iPad和Vision Pro会拒绝该模型 | 7B–8B模型约1 GB |

三者都实现同一个`InferenceBackend`协议，因此无论运行的是哪个后端，你的代码都完全相同。每次生成之后，`Tonamox.lastGenerationStats`会报告token数和计时：MLX直接提供其运行引擎的计数；llama.cpp后端自行对流式输出计时，并根据渲染后的文本估算提示词的token数，带有工具时，输出的token数也是估算的（请参阅[生成统计]({{ '/api/core' | relative_url }}#generation-stats)）。

{: .warning }
> API相同，行为却不同。**工具**（`ModelManager.shared.load(_:tools:temperature:topP:experts:onProgress:)`、`TonamoxProfile.tools`）可在GGUF后端和MLX文本模型上运行；使用MLX视觉或文档模型时，`ModelManager.load`和`TonamoxSession`会在加载任何内容之前抛出`ModelConfigurationError.toolsUnsupported(.mlx)`。llama.cpp后端只支持文本（`image:`参数会被忽略）。两类后端都会传递带有角色的多轮历史记录；llama.cpp后端使用GGUF自带的聊天模板渲染它（请参阅[多轮对话](#multi-turn-conversations-gguf)）。`chat`/`stream`的`constraint:`只有`LlamaCppBackend`会强制执行；MLX、逐层运行和远程后端会抛出`GenerationConstraintError.unsupportedBackend`（请参阅[约束生成](#constrained-generation-gguf-only)）。`TonamoxSession`在每个后端上都会强制执行`TonamoxProfile.outputSchema`，方法是验证每个回答并重新提示；在`LlamaCppBackend`上，如果配置不带工具，还会按照根据该schema构建的语法解码每个回答（请参阅[schema语法](#schema-grammars)）；其他API会忽略它（请参阅[结构化输出]({{ '/api/core' | relative_url }}#structured-output)）。`TonamoxSession`使用`TonamoxProfile.sampling`的`temperature`和`topP`加载模型，并在每一轮使用其`maxTokens`；`topK`和`contextOverride`不会应用（请参阅[采样](#sampling-temperature-and-top-p)）。

`BackendKind`还声明了`.remote`和`.hybrid`，但没有任何TonamoxCore API会返回它们；远程推理通过`HybridEscalator`进行（请参阅[混合推理]({{ '/guide/hybrid' | relative_url }})）。

---

## 自动选择
{: id="automatic-selection" }

初始化`TonamoxEngine`时，`BackendRouter`会选择一个后端：

```swift
// Internal to TonamoxCore, shown for illustration: TonamoxEngine calls it on init.
// From app code, call BackendRouter.recommendedBackend(for:) instead.
let backend = BackendRouter.selectBackend(for: model, sampling: sampling, tools: tools)
```

路由逻辑如下：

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

关于因逐层运行而拒绝，有两点细节。专家放在CPU上就能放下的混合专家模型绝不会因此被拒绝；使用`experts: .cpu`或`.cpuFirstLayers(n)`的加载也不会，因为它们从不逐层运行。此外，在iPhone和iPad上，如果GGUF的条目没有大小（例如`.localFile`），则根据从其文件头读取的大小来判断。

如需查看某个模型在当前设备上会使用哪个后端：

```swift
import TonamoxCore

let kind = BackendRouter.recommendedBackend(for: .qwen35_4b_gguf)
// → .llamaCpp        when the whole file fits the device budget
// → .layerStreaming  when only streaming fits (macOS only)
```

`recommendedBackend`只回答*使用哪个引擎*，不回答*内存是否足够*：对于`.tooLarge`的GGUF，它仍会报告`.llamaCpp`；对于在iPhone或iPad上只能逐层运行的GGUF也是如此。请先检查`HardwareAnalyzer.assess(model).fitLevel.on(.current).isRunnable`。

---

## 采样（温度和top-p）
{: id="sampling-temperature-and-top-p" }

`ModelManager.shared.load(_:tools:temperature:topP:experts:onProgress:)`和各工厂方法（`Tonamox.text(_:temperature:topP:onProgress:)`、`.vision`、`.specialized`）接受温度和top-p。它们在实例的整个生命周期内有效；没有针对单次调用的设置。

```swift
// Repeatable extraction: temperature 0 is greedy on both backends.
let llm = try await ModelManager.shared.load(.qwen35_4b_gguf, temperature: 0)
let total = try await llm.chat("Coffee 3.50, bagel 2.25. Reply with the total only.", maxTokens: 16)
```

| | `nil`（默认值） | 温度为0 |
|---|---|---|
| GGUF（`LlamaCppBackend`、`LayerStreamingBackend`） | 温度0.7，top-p 0.95 | llama.cpp的温度采样器只保留可能性最高的token |
| MLX | 温度0.7（文本）、0.1（视觉）、0（OCR/文档）；top-p关闭（1） | `GenerateParameters.sampler()`返回`ArgMaxSampler` |

- **为何按实例设置**：一个实例只保留一种设置，因此共享的实例绝不会因其他调用方而改变。同一个模型的GGUF实例共享一个已加载的上下文，每一轮都会在其第一个token之前在其中设置自己的值。MLX模型则每种设置加载一次。
- **缓存**：`ModelManager`在填入默认值之后，为每个模型和每种设置缓存一个实例：`load(model)`和`load(model, temperature: 0.7, topP: 0.95)`返回同一个GGUF实例。对于已加载的GGUF，另一种设置是基于同一次加载的新实例：不会再次读取模型，并且只计入`memoryBudget`一次。对于MLX模型，另一种设置会再次加载模型，并计入两次。`evict(_:)`、`isLoaded(_:)`和`cancelLoad(_:)`作用于该模型的所有设置。
- **共享一个GGUF的实例**也共享其KV缓存，并轮流运行：一个实例会等待另一个实例的回复结束。如果某一轮的设置与上一轮不同，则会对整个提示词进行预填充。对其中一个实例调用`release(_:)`时，只要另一个实例仍在使用模型，模型就会保持加载。如需单独的上下文，请使用`Tonamox.text(_:temperature:topP:onProgress:)`：这是第二次加载，不计入内存预算。
- **验证**：温度低于0、为无穷大或NaN时，会抛出`ModelConfigurationError.invalidTemperature`；top-p不在`0 < topP <= 1`范围内时，会抛出`.invalidTopP`。两者都会在下载或加载任何内容之前抛出。
- **约束调用**在专用的客户端上运行，使用该实例的温度和top-p。
- 在GGUF上，**温度为0时**，重复惩罚（对最近64个token为1.1）不起作用，因为LocalLLMClient在温度采样器之后才应用它。贪心解码可能会重复自身的内容；请据此设定`maxTokens`的上限。
- `TonamoxSession`使用`TonamoxProfile.sampling.temperature`和`.topP`加载其模型（`SamplingParams.default`为0.7 / 0.95，`.precise`为0.2 / 0.95）。在MLX上，这会打开top-p，与普通的`load`不同。

---

## MLX后端
{: id="mlx-backend" }

用于所有`.mlx`格式的模型：在目录中，从Qwen3.5 0.8B Vision (Fast)（约0.6 GB）到Gemma 4 E2B (UD 4-bit)（约4.2 GB）。特定设备的内存是否足够运行某个模型，由`HardwareAnalyzer.assess(_:)`判断。

**特性**：
- 通过Metal完全在Apple芯片的GPU上运行
- 模型权重以MLX数组的形式加载到统一内存中
- 支持文本生成模型和视觉（多模态）模型
- GPU缓存按模型权重的大小调整（约为权重的1/12），限制在128 MB – 512 MB之间
- KV缓存的上限由`HardwareAnalyzer.recommendedContextWindow(for:)`决定（`maxKVSize`）。超过该上限后，MLX会覆盖最旧的token，且不报错；`Tonamox.lastContextOverflow`会报告这一情况。Qwen 3.5文本模型、Gemma 3和4，以及LFM2等架构会构建自己的缓存，并忽略该上限（请参阅[内存管理]({{ '/guide/memory' | relative_url }}#mlx-kv-window)）
- 对于≤4B的模型，在iPhone 15 Pro / M系列Mac上为每秒20–45个token
- 文本模型使用与GGUF后端相同的循环运行工具调用；视觉和文档模型带有工具时，`ModelManager.load`和`TonamoxSession`会抛出`ModelConfigurationError.toolsUnsupported(.mlx)`（请参阅[提示词缓存和工具回合](#prompt-cache-and-tool-rounds-mlx)）
- 文本模型会保留上一次生成的KV缓存，只预填充下一个提示词中缓存未包含的部分（请参阅[提示词缓存和工具回合](#prompt-cache-and-tool-rounds-mlx)）

**使用时机**：目录中`format`为`.mlx`的任何条目，即Qwen3.5（文本、视觉、OCR、编程、Heretic）、MiniCPM5、Granite 4.2、Gemma 4 E2B、Nemotron 3 Nano和MedGemma 1.5。

### 提示词缓存和工具回合（MLX）
{: id="prompt-cache-and-tool-rounds-mlx" }

- **提示词缓存**：文本模型的每次生成都会保留其KV缓存，以及其中包含的确切token，即提示词和每个采样得到的token，包括停止token。下一个提示词会与它们逐个token比较；缓存会裁剪到两者共有的最长前缀，并至少留出一个提示词token，只预填充其余部分。以下情况会使用新的缓存并进行完整预填充：提示词与缓存没有任何共同部分；缓存中有某一层无法裁剪（Qwen 3.5的循环层，或对话超出窗口之后Gemma 3的滑动窗口层）；提示词达到或超过`maxKVSize`。视觉和文档模型，以及包含图像的调用，始终进行完整预填充。没有公开的开关。
- **节省的开销**：在M1 Pro上使用Qwen3 0.6B 4-bit进行一段8轮的贪心解码对话（运行四次`swift test`），有7个提示词复用了缓存，86%的提示词token没有再次预填充，预填充总共用时0.46–0.61秒，而不使用缓存时为1.44–1.80秒（第8轮有494个token：在第一次运行中为53毫秒，不使用缓存时为321毫秒）。如果模板会改写较早的助手轮次，则复用会在改写处终止：Qwen3会去掉较早回答的`<think>`块，因此每一轮都会重新预填充上一个回答和新的用户轮次。
- **token相同，文本不一定相同**：如果复用的每个token都是预填充得到的（例如在Qwen3的各轮之间，其模板会去掉较早回答的think块），命中缓存后的缓存状态与在同一token处拆分的完整预填充相同，回答也与后者逐位一致。复用的回答token（工具回合，或逐字保留回答的模板）会保留其解码步骤写入的K/V。fp16的结果还取决于提示词如何拆分成批次，因此贪心解码的回答可能会在几十个token之后偏离未拆分的完整预填充：在上述对话中，8个回答中有4个不同，这与不复用缓存、仅更改预填充的分块大小时发生变化的回答数量相同。
- **内存与统计**：缓存在两次生成之间保持已分配状态，大小与对话的KV相同；`unload()`会释放它，因此逐出也会释放它。命中缓存时，`lastGenerationStats.promptTime`只涵盖所预填充的token，`promptTokens`计入整个提示词，`cachedPromptTokens`计入复用的部分；`prefillTokensPerSecond`只用预填充的token数（`evaluatedPromptTokens`）除以`promptTime`。如需测量完整预填充的用时，请逐出模型（`ModelManager.shared.evict(_:)`），然后重新加载。
- **带有工具时**：加载时带有工具的文本模型会运行下文针对GGUF以及[工具调用]({{ '/api/core' | relative_url }}#tool-calling-gguf-and-mlx)中所述的循环：`toolLoop`所设的回合（round，默认为1）、`ToolEvent`、`lastToolTurn`、`{"error": …}`结果、键已排序的JSON输出，以及由该轮的所有回答共用的一个`maxTokens`，其中生成的每个token都计入，包括调用的文本。
  - **解析**：mlx-swift-lm根据模型的`config.json`（`model_type`）推断格式，并使用该格式的解析器；如果未推断出任何格式，则解析`<tool_call>`标签中的JSON。如果模型写出的是其他格式，则得不到任何调用，其调用文本会作为普通文本流式输出。对于带标签的格式（`<tool_call>`中的JSON、xmlFunction、gemma……），文本无法解析的调用会被丢弃，既不运行也不显示。对于Llama 3不带标签的格式（Llama 3.2 1B和3B，已不在目录中），无法解析的`{…}`会作为文本流式输出，而始终没有闭合的`{`之后的文本会在回答结束时丢失。回答中的每个调用都会运行，包括对同一工具的两次调用。
  - **模型看到的内容**：工具以`tools`的形式传给聊天模板，不附带Tonamox的任何指令，因此如果模型的模板忽略`tools`，模型就永远不会知道这些工具。一个回合会以如下形式传回：一个带有`tool_calls`的助手轮次，以及每个结果对应的一个`tool`轮次（带有`tool_call_id`和`name`）；如果模板对此抛出错误，该轮的每个回合都会以一个由`<tool_call>`和`<tool_response>`文本组成的助手轮次传回。每个回答都会渲染整个对话，而提示词缓存只预填充其中未包含的部分：在实际模型测试中，一个回合之后的回答复用了其200个提示词token中的149个。仅在Qwen3 0.6B 4-bit上检查过。
  - 在工具运行期间**取消**，会取消其任务并抛出`CancellationError`；在回答期间取消，会截断回答，该轮返回到目前为止的文本。如果在回答开始之前取消（包括回答正在等待使用相同权重的另一次生成时），该轮会抛出`CancellationError`，不解码该回答。此后不会有任何内容继续解码。
- **共享权重**：如果同一模型已有缓存的实例，`ModelManager.load(_:tools:)`会让带有工具的实例使用该实例的权重运行，而不是加载第二份副本。两者一次只有一个进行生成，权重会保留在内存中，直到两者都被释放。
- **取消**：如果调用在开始之前取消，或在等待使用相同权重的另一次生成时取消，无论是否带有工具，都会抛出`CancellationError`，不进行预填充，也不改动提示词缓存。如果在回答期间取消，则会截断回答并返回到目前为止的文本。

---

## LlamaCpp后端
{: id="llamacpp-backend" }

用于完整文件能放入可用内存的`.gguf`模型。

**特性**：
- 底层使用`LocalLLMClient` → llama.cpp
- 在Mac或iOS设备上，完全交由Metal GPU运行（所有层，即llama.cpp的默认设置）；在模拟器中仅使用CPU
- 上下文窗口：`HardwareAnalyzer.recommendedContextWindow(for:)`根据模型的GQA KV开销（如果条目有`kvLayers`，则按层的类型计算）和加载权重后剩余的内存（预留0.4 GB）得出：取能够容纳的512的最大倍数，绝不低于1024，在macOS上绝不高于32768，在iOS上绝不高于8192，并以条目的`maxContextLength`为上限。没有KV元数据（`kvHeads == 0`）的条目会改用8192（内存≥32 GB的Mac）、4096（内存更小的Mac）、2048（内存≥8 GB的iOS设备）或1024。
- 在macOS上最多8个线程，在iOS上最多4个
- 在M系列Mac上为每秒8–20个token，取决于模型大小

**使用时机**：在App内存预算之内的GGUF模型：对于预算估算约为10.7 GB的16 GB Mac，包括目录中的所有GGUF；对于具备权限（entitlement）、预算约3 GB的6 GB iPhone，包括权重不超过约2.5 GB的GGUF。

```swift
// On a Mac, Qwen3.5 4B (GGUF, ~2.8 GB) loads in full with this backend
let llm = try await ModelManager.shared.load(.qwen35_4b_gguf)
```

### 多轮对话（GGUF）
{: id="multi-turn-conversations-gguf" }

两个llama.cpp后端都将每次调用（`chat`、`stream`、`chat(_:in:)`、`stream(_:in:)`、`generate(messages:)`）视为针对整个对话的一轮，并且模型保持加载状态。如果某一轮渲染后的提示词恰好以KV缓存中保留的上一轮文本开头，则只解码其余部分；如果只有一部分与该文本相同，则可以将缓存保留到某个带标记的特殊token（请参阅下文的**提示词更改后继续使用缓存**）；任何其他轮次都从空的KV缓存和空的解码批次开始（请参阅下文的**复用KV缓存**）。如果新的提示词不是已缓存提示词的延续，所固定的LocalLLMClient（0.5.0）从不清除缓存，因此缓存每一轮都会增长，直到上下文溢出（上下文为1024个token时，大约在第8轮），之后的轮次会失败或异常终止；它在上游所需的修复已准备为`contrib/localllmclient/0004`。Tonamox会自行比较文本，并在缓存完全无法保留时将其清除。

- **角色**：历史记录使用GGUF的`tokenizer.chat_template`和特殊token（`bos_token`、`eos_token`……）渲染，这些内容按照llama.cpp的解析方式从文件中读取，所用的Jinja引擎和消息结构与LocalLLMClient的`.chat`输入相同。单次`chat(_:systemPrompt:)`调用会将系统提示词作为系统轮次发送，而不是作为用户轮次中的文本。没有模板的GGUF会得到`System:` / `User:` / `Assistant:`形式的对话记录。模板末尾的一个换行符会被去掉，这与Python Jinja（Hugging Face和llama.cpp的渲染器）的做法相同，而swift-jinja不会这样做：Qwen2.5的提示词以`<|im_start|>assistant\n`结尾，而过去末尾还有第二个换行符。
- **每个模板都能接受的内容**：所有系统轮次（包括`summarizeAndPrune`的摘要）会按顺序合并为开头的一个系统轮次；第一个用户轮次之前的助手轮次会并入系统文本；连续的用户轮次或助手轮次会合并；空的助手轮次会被舍弃。如果模板拒绝系统角色（Gemma 2），或将对话的一部分渲染为空，则会先得到纯字符串形式的内容，若仍不行，则将系统文本放在第一个用户轮次的开头。
- **溢出**：如果渲染后的历史记录放不进上下文，则会从最旧的问答开始舍弃，直到能够容纳；系统轮次和最新的用户轮次始终保留。LocalLLMClient不公开分词器，因此第一次溢出的代价是一次被拒绝的预填充；后端会从中得出每字节token数的比率，此后便在预填充之前进行裁剪，并为回答留出空间（`maxTokens`，最多为上下文的四分之一）。模型每次加载时都没有该比率，在iOS上逐出后重新加载也是如此，因此在第一次溢出之前，如果历史记录能够容纳，但剩余空间少于`maxTokens`，回答会在上下文末尾被截断，且不报错。继续已保存的对话是常见的情形：`chat(_:in:)`最多发送`maxContextTokens`（默认为3072），这多于条目和文件头都未提供KV元数据时iOS改用的1024或2048个token，也多于混合专家（MoE）模型在专家放在CPU上时得到的1024–4096个token。上下文较小时，请传入能为`maxTokens`留出空间的`maxContextTokens`，并留有余量，因为它是估算值（每个token约4个字符，韩语和中文更少）。裁剪不会在`lastContextOverflow`中报告。如果仅系统轮次加上最新的用户轮次就超出上下文，则会抛出`LLMError.failedToDecode`（`context size exceeded`）。
- **复用KV缓存**：在自行结束的回答（生成结束或上下文已满）之后，缓存中保留该轮的提示词和回答。如果下一轮渲染后的提示词恰好以该文本开头（逐字节相同），并且紧接着是模型的某个特殊token（在ChatML模板上为`<|im_end|>`，从GGUF的token类型中读取），则会保留缓存：只解码其余部分。llama.cpp的分词器会先在特殊token处拆分，因此其余部分的分词结果与它位于整个提示词末尾时相同（已在Qwen2.5和SmolLM2上与模型自身的分词器进行核对）。
- **提示词更改后继续使用缓存**：如果提示词不是缓存内容的完全延续，则会将缓存保留到两段文本共有的最后一个带标记的特殊token，舍弃其余部分，只从该处开始解码（重新生成的回答、编辑过的最后一条消息）。标记记录在以下位置：复用缓存的轮次中新内容开始的位置、每个已解码部分的最后8个特殊token，以及恰好为某个特殊token文本的采样片段，因此所保留的部分可能包含模型在较早回答中采样得到的token。没有任何驻留内容的轮次（第一轮、回答被截断之后的一轮，或`reusesPromptCache`关闭时）会像以前一样，在一次解码中完成预填充，不记录标记，因为llama.cpp的结果取决于提示词如何分批；因此，重新生成第一个回答时会重新预填充。带有循环状态的模型（Mamba、RWKV，以及Qwen 3.5、Qwen4和LFM2等混合模型）无法舍弃部分缓存：只有当提示词是缓存内容的完全延续时才保留缓存，否则会进行完整的重新预填充；每个提示词或其新的部分在解码时不记录标记，也不在特殊token处拆分（较长的提示词仍会分批处理）。这些模型根据GGUF文件头中的架构识别。对于不在列表中的架构，其内存类型（memory）第一次拒绝截断后就不再记录标记，除非文件带有滑动窗口。仅使用脚本化的缓存检查过；尚未在真实模型上运行过。任何其他情况都会像以前一样，清空缓存后重新预填充整个提示词：
  - 被`maxTokens`、`shouldStop`、取消或App进入后台截断的回答，或失败的轮次；
  - 历史记录中的回答与返回时不完全一致（Tonamox的历史记录方法会按返回的原样存储），除非两个提示词的共有部分中有带标记的特殊token；
  - 开头发生变化的历史记录：如果某一轮的溢出裁剪比上一轮舍弃了更多最旧的历史记录，则会重新预填充，除非两个提示词的共有部分中有带标记的特殊token。`chat(_:in:)`的`maxContextTokens`窗口会将所保留的最旧一轮对齐到最多4轮的步长（stride），因此其开头在两次移动之间保持不变，只有发生移动的轮次才无法命中缓存；
  - 会改写较早助手轮次的模板（Qwen3会去掉其中的`<think>`块），例外情况相同；
  - 没有特殊token类型的GGUF，以及解码其余部分时出现的任何错误（包括上下文溢出）。

  约束调用在自己的客户端上运行，不改动缓存。复用缓存的轮次会原样保留回答中采样得到的token，以及llama.cpp逐个计算这些token的结果；完整预填充则会对回答文本重新分词（通常会得到相同的token，但并非总是如此），并在一个批次中计算，因此在温度为0时，复用缓存的轮次偶尔会选择与完整预填充不同的token。在温度为0时实测：在Qwen2.5-0.5B Q4_K_M上，两段10轮对话的回答完全相同；在上下文为1024的一段22轮对话中，17个复用缓存的轮次里有1个回答不同，而两种方式的提示词token是相同的（因此差异来自计算方式）；在SmolLM2-360M上，三段对话的回答全部相同（`GGUFPromptReuseLiveTests`）。
- **开销**：完整预填充的用时随历史记录线性增长：在M1 Pro上使用Qwen2.5-0.5B Q4_K_M时，3038个token的历史记录用时1.28秒（每个token约0.42毫秒，测量时有其他构建正在运行）；更大的模型用时按比例增加。复用缓存的轮次只解码其新的部分：在约2,400个token的系统提示词之后，10轮中输出首个片段所需的时间保持在48–81毫秒，而不是759–887毫秒，10轮总共用时8.5秒，而不是15.2秒（模型和机器相同，每轮16–20个新token，而不是2,487–2,842个；`GGUFPromptReuseLiveTests`）。
- **被截断的回答**：因`maxTokens`、取消或App进入后台而结束的回答，不会影响下一轮。解码在单独的任务中运行，因此调用会立即返回；下一轮会等待该解码停止（最多再生成一个token，或等到提示词中已交给GPU的部分处理完；使用专家缓存时，则等到提示词的当前分块处理完），并清除它留在队列中的token。
- **带有工具时**，一轮按**回合**运行。一个回合是一个回答所请求的全部调用：这些调用按模型写出的顺序运行，然后模型根据其结果再次回答。出现以下情况时，该轮结束：回答未请求任何工具；回答被截断；或者在`toolLoop.maxToolRounds`个回合之后（默认为1，回合数与以前相同），回答仍请求工具。最后这些调用不会运行，并以`ToolEvent.roundLimitReached`的形式报告，也会列在`lastToolTurn.skipped`中。所有回合共用该轮的`maxTokens`（请参阅[工具调用]({{ '/api/core' | relative_url }}#tool-calling-gguf-and-mlx)）。由哪段代码读取调用，取决于要求模型以何种方式写出调用：
  - **`<tool_call>`标签**，其中包含JSON（`<tool_call>{"name": …, "arguments": {…}}</tool_call>`）或`<function=name><parameter=key>value</parameter></function>`：适用于不支持工具的模板（它们通过注入的工具指令采用JSON形式），以及以其中任一形式写出调用的模板，例如Qwen2.5的模板（JSON）和Qwen4的模板（`<function=…>`；Qwen3.5和LFM3的模板写出相同的形式，未经测试），加载时会通过渲染一个示例调用来检查。不带`<think>`的`<function=…>`模板（例如Qwen3-Coder的模板）会交给LocalLLMClient的解析器处理（见下一项），因为其模型可能会省略`<tool_call>`标签。该轮与不带工具的轮次一样，在Tonamox自己的上下文上运行，并由Tonamox的解析器读取调用：回答中的每个调用都会运行，包括对同一工具的两次调用；如果某个`<tool_call>`块不是一个完整的调用，则它及其之后的所有内容都会留在可见文本中，且该文本中的任何内容都不会运行，因为它可能是某个参数所引用的调用；参数以键已排序的JSON形式传给工具。在`<function=…>`形式中，工具声明为字符串的参数会保留其确切文本，任何其他值则按JSON读取（`True`、`False`和`None`也是如此），如果不是JSON，则作为字符串传递。`<function=…>`形式尚未在此路径上使用真实模型运行过。该回合会以如下形式加入对话：与模型写出的内容完全一致的回答，包括其`<tool_call>`文本，然后是每个结果对应的一个工具轮次。对于原生渲染工具轮次的模板（Qwen2.5的模板），下一个回答的提示词会从该回答之后的一个特殊token处继续，并延续KV缓存（请参阅**复用KV缓存**）。这仅在可能还有下一个回合时成立：最后一个允许的回合之后的回答（默认值为1时，即第一个回合之后的回答）在发送时不带工具指令，并会重新预填充。对于不支持工具的模板（SmolLM2和Gemma 3的模板），每个回合的结果会在一个换行符（而不是特殊token）之后并入回答的助手轮次，因此没有任何回合能够延续缓存；Qwen4在包含推理过程（reasoning）的回答之后也是如此，因为其模板将推理过程放在不同的位置。包含回合的轮次不会留下任何可供下一轮延续的内容，因为对话只保留其最终回答。这类提示词会重新预填充，除非它们与缓存的共有部分中有带标记的特殊token（请参阅**提示词更改后继续使用缓存**）。`maxTokens`计入模型写出的每个token，包括其调用。被截断的回答会停止其解码，与不带工具时一样。
  - **其他格式**（例如Llama 3.1、Mistral和Gemma 4的格式，以及在`<tool_call>`之外以XML写出参数的模板）在LocalLLMClient的`LlamaClient`及其解析器上运行，渲染方式相同，且每个回合都从干净的状态开始：每个回合都会再次预填充整个对话。在一个回答中，LocalLLMClient对每个工具名称只保留第一个调用（0.5.0中的`LlamaClient.swift:119-124`），并且`maxTokens`只计入可见文本。该客户端在任何人都无法取消的任务中解码，因此被截断的回答会立即返回，但**下一**轮会等待，直到该解码到达生成结束处或填满上下文（在0.5B模型上需要数秒）。调用`unload()`之后（逐出也是如此），模型会保留在内存中，直到该解码结束，因此在此期间重新加载会同时持有两份副本；如果进程在解码结束之前退出，则会在`ggml_metal_device_free`中异常终止。
  - **错误**：抛出错误的工具、无法解码的参数和未知的工具名称，都会以`{"error": "…"}`的形式传给模型，该轮会继续进行。`ToolLoopOptions(toolErrors: .failTurn)`则会让该轮抛出错误：工具自身的错误、LocalLLMClient的`ToolError.argumentDecodingFailed`或`LLMError.invalidParameter`。在工具运行期间取消该轮，会取消工具的任务并抛出`CancellationError`。
  - **模型看到的内容**：工具的输出，形式为键已排序的JSON（如果输出包含JSON无法表示的值，例如`Date`，则为按键排序的`key: value`对）。如果聊天模板提到了`tools`（例如Qwen2.5的模板），则每个结果都是一个采用模板自身格式的`tool`轮次；在LocalLLMClient路径上，回答的调用是一个带有`tool_calls`的助手轮次。其他模板，以及任何在原生渲染时抛出错误的模板，会将每个回合作为一个助手轮次接收：先是以`<tool_call>`文本表示的回答的调用，然后是各个结果，每个都包装在`<tool_response>`中（这是LocalLLMClient对结果采用的包装方式），因此要求用户轮次与助手轮次交替出现的模板（例如Gemma 3的模板）会接受它。LocalLLMClient自身的继续方式只发送结果。在结果之后，只有在可能还有下一个回合时，才会再次发送工具指令（调用格式和工具，键已排序）；对于未提到`tools`的模板，这些指令是其唯一的工具列表，因此调用链可以在之后的回合中转而使用另一个工具。
  - **限制**：每个回合的提示词都像第一个回合一样进行裁剪，但最新的用户轮次及其之后的各个回合始终保留，因此如果工具输出过大，超出上下文，该轮会失败，并抛出`LLMError.failedToDecode`。

---

## 约束生成（仅GGUF）
{: id="constrained-generation-gguf-only" }

`chat`和`stream`接受一个可选的`constraint:`，由llama.cpp的采样器逐个token强制执行：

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

| 后端 | `constraint:` |
|---------|---------------|
| `LlamaCppBackend` | 强制执行 |
| `MLXBackend` | 抛出`GenerationConstraintError.unsupportedBackend(.mlx)` |
| `LayerStreamingBackend` | 抛出`.unsupportedBackend(.layerStreaming)` |
| `RemoteBackend` | 抛出`.unsupportedBackend(.remote)` |

`.json`使用LocalLLMClient自带的`json.gbnf`语法，其根为一个对象。如果`.grammar`为空白，或被llama.cpp拒绝（语法错误、规则未定义、没有名为`root`的规则、左递归），则会抛出`GenerationConstraintError.invalidGrammar(root:)`。

### 为何每次调用都有自己的客户端
{: id="why-each-call-gets-its-own-client" }

llama.cpp在创建上下文时就固定了语法，因此已加载模型的上下文无法强制执行语法。`LlamaCppBackend`会在专用的短期客户端上运行每次约束调用，该客户端基于同一个GGUF文件构建：

- **上下文**：渲染后提示词的UTF-8字节数 + `maxTokens` + 256，向上取整为256的倍数（llama.cpp本来也会补齐到该倍数），并以`HardwareAnalyzer.recommendedContextWindow(for:)`为上限；如果模型使用的是你选择的窗口，或专家留在储存空间（expert offload）时的窗口，则以该窗口为上限。一个token涵盖的内容绝不会少于一个字节，因此低于上限时，提示词始终能够容纳；代价是预留过多，因为英语文本平均每个token有数个字节。上限起作用时，窗口可能会在回答结束之前填满，此时生成会停止且不报错，像`maxTokens`一样截断输出。
- **采样**：使用实例的温度和top-p，以及已加载模型的线程数。不带工具。
- **调度**：一个后端上的调用，无论是否带有约束，都按到达的顺序依次进行；专用客户端会在调用返回之前释放，已加载模型的上下文绝不会被改动。在轮到自己之前就取消的调用会抛出`CancellationError`，不进行解码。约束调用开始时，被截断的聊天轮次可能仍在完成其最后一个token（带有工具时，则是解码到生成结束）；约束调用会在自己的上下文上与它同时运行。

在M1 Pro（32 GB，macOS 26.7.1）上实测，使用Qwen2.5-0.5B-Instruct Q4_K_M（491 MB）、约150字节的提示词、`maxTokens: 128`，生成约26个token（专用上下文为768个token；主会话以8192运行）。测量时有其他构建占用机器（最后一次运行开始时，1分钟平均负载为146，结束时为182；其他几次运行未记录），因此请将这些延迟视为上限。

| | 实测 |
|---|---|
| 构建专用客户端，页面缓存已预热，主会话已加载 | 中位数238毫秒（220–281，n=7）；负载较高时为450毫秒 |
| 在新进程中首次构建，GGUF不在页面缓存中 | 549–1133毫秒（n=3） |
| 在新进程中首次构建，GGUF在页面缓存中 | 260–499毫秒（n=3） |
| `chat(constraint: .json)`，端到端 | 中位数1.56秒（负载较高时为2.78秒），而同样的无约束`chat`为0.25秒（0.31秒） |
| 仅语法采样 | 在无约束解码之外，每个生成的token增加约66–74毫秒 |
| 构建后的专用客户端（未进行生成） | 窗口为768个token时+10 MB；如果使用8192个token的主窗口，则为+94到+97 MB |
| 每次约束调用的峰值，相对于已加载的会话 | 第一次调用+145到+157 MB；之后的调用+82到+152 MB |
| 20次约束调用之后的进程内存占用 | 相对于已加载的会话+94到+141 MB；约13次调用之后不再增长（两次运行均如此） |

约束调用的大部分时间用于语法采样，而不是构建客户端：所固定的客户端对每个token都会在整个词汇表（此处为152k个token）上运行两次语法，而复用的客户端在其唯一一次有效的调用中也要付出同样的代价。调用之后仍保留的内存占用，是分配器留作复用的已释放内存（`vmmap`将其报告为空的`MALLOC_LARGE`/`MALLOC_SMALL`区域；`malloc_zone_pressure_relief`没有归还其中任何部分）。它不会再增长，但在iOS上会计入jetsam上限，每次调用的峰值也是如此。

### 限制
{: id="limits" }

- `maxTokens`仍会截断输出，而被截断的JSON对象无法解析。请为整个对象留出足够的token。达到上下文上限时，也会以同样的方式截断，同样不报错。
- 已取消的约束调用会抛出`CancellationError`；它绝不会返回不完整的输出。
- 提示词与无约束调用一样，使用模型的聊天模板渲染，系统提示词位于单独的轮次中，但不带工具指令。
- 只有`chat(_:systemPrompt:maxTokens:constraint:)`和`stream(_:systemPrompt:maxTokens:constraint:)`接受约束；使用历史记录和视觉的调用方式则不接受。`TonamoxSession`会在内部为配置的`outputSchema`使用约束（见下文）。

### schema语法
{: id="schema-grammars" }

对于具有`outputSchema`且不带工具的配置，`TonamoxSession`会通过上述约束路径运行每次生成（包括修复），使用的是Tonamox根据编译后的schema构建的GBNF语法。每个回答仍会进行验证和修复。MLX和逐层运行只保留验证，设置`TonamoxSession.usesSchemaGrammar = false`时也是如此。语法强制执行的内容列在[API参考]({{ '/api/core' | relative_url }}#schema-grammars)中。

使用`GGUFSchemaGrammarLiveTests`在同一台M1 Pro（32 GB，macOS 26.7.1）上实测：温度为0，person schema（`name`，以及带有`minimum: 0`的`age`），四个单句提示词，`maxRepairAttempts = 0`，每个模型运行两次。时间为每次`stream`调用的实际经过时间。测量时有其他构建占用机器（第一次Qwen运行之后，1分钟平均负载为5.5；第二次运行之后为27–29，其时间列在括号中），因此请将这些时间视为上限：

| 模型 | 使用语法 | 仅验证 |
|---|---|---|
| Qwen2.5-0.5B-Instruct Q4_K_M（152k个token的词汇表） | 1.00–1.35秒（1.11–2.93秒）；4个回答中有4个符合；12–18个token | 0.41–0.60秒（0.45–0.69秒）；4个中有4个符合；回答相同 |
| SmolLM2-360M-Instruct Q4_K_M（49k个token的词汇表） | 0.54–0.60秒（1.08–1.66秒）；4个中有4个符合；18–20个token | 0.82–0.92秒（1.54–2.32秒）；4个中有0个符合：每个回答有58–61个token，都是复述schema |

未针对schema语法测量内存；上文中每次调用的峰值仅针对`.json`测量。

- 语法固定了成员的顺序（必需属性按`required`中的顺序排列），因此回答的开头可能与模型在没有约束时写出的不同。使用`required: ["age", "name"]`时，两个模型都先写出`age`。
- `maxTokens`仍会截断回答，而字符串、数字或自由形式的对象可能会一直延续到被截断为止：在schema `{}`下使用开放式提示词时，Qwen2.5-0.5B不断重复成员，直到达到`maxTokens`（200）。被截断的回答无法通过验证，会进行修复。
- 语法无法表达的限制（`maximum`、大于64的长度）仍会带来修复的开销。

---

## 逐层运行后端
{: id="layer-streaming-backend" }

用于过大而无法整体加载、但通过逐层运行条件检查（`.streamingRequired`）的`.gguf`模型。只有Mac使用它：在iPhone、iPad和Vision Pro上，兼容性检查器和模型建议会将这类模型报告为无法运行，`ModelManager.load`会在下载之前拒绝它（请参阅[内存适配级别]({{ '/guide/models' | relative_url }}#fit-levels)）。下文的iPhone数值描述的是该后端本身；Tonamox在iPhone上不使用它。

**工作原理**：

传统的LLM加载方式会在推理之前将整个模型读入RAM。对于6 GB iPhone上4.7 GB的Llama 3.1 8B文件（具备increased-memory-limit权限时，App约有3 GB可用；不具备时约1.5 GB，此时8B会被拒绝），完整加载必然会导致崩溃。

逐层运行使用**mmap**：操作系统将文件映射到虚拟地址空间，但只加载实际访问的页面。推理一次处理一个Transformer层：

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

**特性**：
- 在设备上，所有层都交由Metal GPU运行（llama.cpp的默认设置）；在模拟器中仅使用CPU。权重通过mmap映射（`use_mmap = true`），因此常驻内存保持在较低水平。
- 上下文窗口：在iOS上为2048个token（在macOS上为4096），在加载时选定；扣除250 MB余量后，可用内存不超过512 MB时会减少到1024，不超过256 MB或操作系统报告为未知时会减少到512。内存紧张时（可用内存少于250 MB，或未知），回答也会以256个token为上限。
- 在[性能测试]({{ '/guide/benchmarks' | relative_url }})中的iPhone和iPad上，约为每秒2–6个token（仅供参考；未在Mac上测量）
- `MemoryBudgetManager`每32个token检查一次可用内存（在iOS上使用`os_proc_available_memory()`，在macOS上使用内核的VM统计数据），如果内存达到临界状态，则提前停止

**使用时机**：在Mac上，对`HardwareAnalyzer`评为`.streamingRequired`的GGUF模型调用`ModelManager.load`时。

### 内存预算（6 GB iPhone上的7B Q4_K_M）
{: id="memory-budget-7b-q4_k_m-on-6-gb-iphone" }

| 组成部分 | RAM用量 |
|-----------|-----------|
| iOS系统 | 约2.5 GB |
| App可用的预算 | 约1.5 GB |
| 当前层（Q4） | 约130 MB |
| 下一层的预取 | 约130 MB |
| 嵌入表 | 约130 MB |
| KV缓存（上下文1024–2048，GQA；8个KV头） | 约128–256 MB |
| 激活值 + 额外开销 | 约80 MB |
| 安全余量 | 约250 MB |
| **App总峰值** | **上下文为1024时约0.85 GB，为2048时约1 GB（包括250 MB余量）** |

### 考虑GQA的KV缓存
{: id="gqa-aware-kv-cache" }

现代模型使用分组查询注意力（Grouped-Query Attention，GQA），与简单地按完整注意力估算相比，KV缓存的大小会大幅减小：

| 模型 | 层数 | KV头数 | 头维度 | KV缓存（上下文2048，FP16） |
|-------|--------|----------|----------|--------------------------|
| Qwen3.5 4B (GGUF) | 33（其中8层有KV缓存） | 4 | 256 | 约114 MB（其中50 MB为固定状态） |
| Granite 4.2 3B (GGUF) | 40 | 8 | 64 | 约160 MB |
| MiniCPM5 2B | 42 | 2 | 128 | 约84 MB |
| Security SLM 1.5B | 28 | 2 | 128 | 约56 MB |

`model.estimatedKVCacheGB(contextLength:)`将此公式（`4 × layers × KV heads × head dim × context`字节）应用于目录的元数据，并返回上述数值；带有`kvLayers`的条目会按层的类型求和（请参阅[模型 › 按层类型划分的KV缓存]({{ '/guide/models' | relative_url }}#kv-cache-per-layer-type-and-mixtures-of-experts)）。

---

## macOS与iOS的差异
{: id="macos-vs-ios-differences" }

| | macOS | iOS |
|---|---|---|
| GGUF后端 | 取决于内存适配：放得下时使用`LlamaCppBackend`，否则使用`LayerStreamingBackend` | 放得下时使用`LlamaCppBackend`，否则拒绝加载。预算约为3 GB时（6 GB iPhone，具备权限），目录中权重不超过约2.5 GB的GGUF会完整加载，更大的则被拒绝（Inkling 2 Mini在加载时将其专家放在CPU上） |
| GPU层数 | 所有层（llama.cpp的默认设置） | 在设备上为所有层；在模拟器中为0 |
| 上下文窗口 | 完整加载：根据内存得出，1024–32768；逐层运行：4096，内存紧张时减少到1024/512 | 根据内存得出，1024–8192 |
| 线程数 | ≤8（完整加载）/ ≤6（逐层运行） | ≤4 |
| 可行的最大模型 | 70B（在64 GB Mac约48 GB的预算估算值下完整加载） | 目录中权重不超过约5.3 GB的GGUF（在`iphone-17-pro`约6.4 GB的估算值下完整加载）；约3 GB时不超过约2.5 GB。混合专家模型可以更大，其专家放在CPU上 |
| 后台推理 | 继续运行 | 进入后台时取消；调用会抛出`GenerationInterrupted`，其中包含到目前为止的文本 |

---

## 后台生命周期（iOS）
{: id="background-lifecycle-ios" }

`BackgroundLifecycle.shared`会在模型加载时开始观察。收到`didEnterBackground`时，它会取消所有正在运行的生成，并在`willEnterForeground`之前拒绝新的生成；两者都会抛出`GenerationInterrupted`（`reason == .appBackgrounded`，`partialText` = 到目前为止的文本）。

- **MLX**：在下一个token处停止。
- **GGUF**（完整加载和逐层运行）：调用会立即返回。从`willResignActive`开始，LocalLLMClient会在两个token之间暂停llama.cpp；已取消的回答会在该处停止，不再解码。例外情况是带有工具的LocalLLMClient `LlamaClient`：其暂停的解码会在`didBecomeActive`之后继续，该模型上的下一轮会等待它；在自己的上下文上运行的约束调用可能会与它同时运行。

如需在进入后台时同时释放内存：

```swift
// Evicts every model except the most recently used (ModelManager.shared.evictAllButMostRecent()).
BackgroundLifecycle.shared.aggressiveMemorySaving = true
```

在macOS或visionOS上不会取消任何内容。详情以及需要主动启用的`DeviceConditions`保护机制（发热、低电量模式、电池）：[内存管理]({{ '/guide/memory' | relative_url }}#background-lifecycle-ios)。
