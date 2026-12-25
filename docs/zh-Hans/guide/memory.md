---
layout: docs
title: 内存管理
description: "Tonamox如何在iOS和macOS上管理RAM：LRU缓存、内存压力，以及防止内存不足（OOM）。"
lang: zh-Hans
source_rev: 1699133ff6f64cc45d4ee68eeb62b9ac90353b53
source_hash: 416758d39509eac9
source_date: "2026-12-25"
search_exclude: true
---

# 内存管理
{: .no_toc id="memory-management" }

## 本页目录
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## 概述
{: id="overview" }

设备端LLM可能占用大量RAM。Tonamox有多层保护，防止因内存不足而崩溃（在iOS上即jetsam）：

1. **`HardwareAnalyzer`**：标记内存放不下的模型（纯分析）。实际的拦截由`ModelManager.load`执行，它会预先拒绝`.tooLarge`模型：在下载模型**之前**就抛出`TonamoxError.modelTooLarge`，也就不会冒加载途中被jetsam终止的风险。在iPhone和iPad上，它会以同样的方式拒绝只能逐层运行的GGUF；在A13之前的芯片上，则会以`UnsupportedGGUFChipError`拒绝任何GGUF（请参阅[要求]({{ '/guide/installation' | relative_url }}#requirements)）。
2. **`ModelManager`的LRU缓存**：需要RAM时，逐出最久未使用的模型
3. **`MemoryBudgetManager`**（仅限逐层运行后端）：生成期间每32个token检查一次可用内存，如果RAM达到临界状态，则提前停止。当操作系统报告为*未知*时（在iOS上，这恰恰发生在进程达到或超过其jetsam上限时），会视为**内存紧张**，绝不会视为“内存充足”。完整加载的llama.cpp和MLX在生成过程中不检查内存。
4. **`BackgroundLifecycle`**：iOS App进入后台时，取消所有正在运行的本地生成（文本和Core ML图像），并在App返回之前拒绝新的生成。在模型加载时安装。请参阅[后台生命周期](#background-lifecycle-ios)。
5. **内存压力监听器**：`DispatchSource.makeMemoryPressureSource` + `UIApplication.didReceiveMemoryWarningNotification`会触发立即逐出非活跃模型；App也可以允许逐出最后一个模型。请参阅[对内存压力的响应](#memory-pressure-response)。
6. **`DeviceConditions`**（需主动启用）：在发热状态为“危险”（critical）时停止生成，也可选择在低电量模式下或电池电量低时停止。请参阅[设备状况](#device-conditions)。

---

## LRU模型缓存
{: id="lru-model-cache" }

`ModelManager.shared`维护一个LRU（最近最少使用）缓存，最多包含`memoryBudget`个已加载的模型（公开，只读）。GGUF按专家的放置位置、所选的上下文窗口和专家缓存各占一个条目：温度或top-p设置不同的实例共享该条目，包括其上下文和KV缓存。MLX模型每种采样设置占一个条目，每个都会单独加载一次模型（请参阅[采样]({{ '/guide/backends' | relative_url }}#sampling-temperature-and-top-p)）。预算只在首次使用`ModelManager.shared`时计算一次，依据的是进程在那一刻能够分配的内存（而不是设备的RAM总量）：`min(4, max(1, (available − 2 GB) / 1.5 GB))`；如果操作系统报告为未知，则为1。

| 首次使用时的可用内存 | 缓存大小 |
|-----------|------------|
| 低于约4.9 GB，或未知 | 1个模型（每次切换都会逐出） |
| 约4.9–6.4 GB | 2个模型 |
| 约6.4–7.9 GB | 3个模型 |
| 约7.9 GB或更多 | 4个模型（上限） |

如果你加载的模型会超出预算，则在加载新模型之前，会自动对最久未使用的模型调用`unload()`。在iOS上，移除的可能更多：只要新模型与这些模型一起放不进App的内存上限，就会继续逐出它们（请参阅[iOS](#ios)）。

这种自动逐出不会等待内存释放：如果被逐出的模型上仍有解码在运行（例如已取消的流式输出所遗留的解码），模型会一直驻留，直到该解码结束。如需在加载大型模型之前确保旧模型已经移除，请自行逐出并等待：

```swift
let release = await ModelManager.shared.evictAllAndWait(timeout: .seconds(10))
guard release == .released else { return }   // .timedOut or .cancelled: the old weights are still in memory
let llm = try await ModelManager.shared.load(.qwen35_2b_slim_text)
```

---

## 对内存压力的响应
{: id="memory-pressure-response" }

iOS发出内存警告时，`ModelManager`会立即逐出**除最近使用的模型以外**的所有模型：

```swift
// This happens automatically — you don't need to call it
// But you can manually evict:
ModelManager.shared.evict(.qwen35_2b_slim_text)
ModelManager.shared.evictAll()
```

默认情况下，即使达到严重级别，最后这个模型也会保持加载，因为你的App可能仍持有`load`返回的`Tonamox`。能够重新加载模型的App可以允许把它也卸载：

```swift
ModelManager.shared.memoryPressurePolicy = .releaseLastModel   // default: .keepMostRecent
ModelManager.shared.memoryPressureHost = host                  // optional; held weakly
```

| 级别 | `.releaseLastModel`增加的行为 |
|-------|-------------------------------|
| 严重 | 停止正在运行的生成，取消正在进行的加载，并卸载所有模型 |
| 警告 | 模型有专家缓存时，在其回答结束后卸载；没有则不做其他处理 |

- 被停止的生成会抛出`GenerationInterrupted`，其中`reason == .memoryPressure`，并带有截至当时生成的文本。
- 卸载之前保留的实例会抛出`TonamoxError.modelNotLoaded`：请重新调用`load`。
- 使用`tools`加载的模型不会进入管理器的缓存：其实例归你的App所有。严重信号会停止它的生成，但不会卸载它，因此请自行释放，例如在你的`MemoryPressureHost`中释放。
- 第一个信号之后30秒内的信号属于同一个`MemoryPressureEvent`。警告之后的严重信号仍会触发处理；如果此后加载了专家缓存，再次收到的警告也会触发处理。
- `MemoryPressureHost`会在停止任何工作之前收到每个事件，也会收到每次卸载的通知。警告之后的卸载何时执行，由它的`afterReplies(_:)`决定。
- `respondToMemoryPressure(_:)`可手动运行同一段代码，`SystemMemoryReading.current()`可读取App和整台设备的内存。

尚未在iPhone上验证：iOS在关闭App之前发出严重信号的频率，以及内存能否及时释放。llama.cpp正在处理的提示词无法中断，因此其模型会稍后才释放。

Tonamox Remote使用`.releaseLastModel`；请参阅[模型]({{ '/guide/models' | relative_url }}#memory-warnings-in-tonamox-remote)。

---

## 每次生成的预算（MemoryBudgetManager）
{: id="per-generation-budget-memorybudgetmanager" }

在**逐层运行**的推理期间（仅限`LayerStreamingBackend`；完整加载的llama.cpp和MLX不进行检查），`MemoryBudgetManager`每32个token监测一次RAM。它是TonamoxCore的**内部**类型：没有可供调用的公开单例，它也没有`availableMemoryGB`属性。如需在自己的代码中读取可用RAM，请使用公开的`HardwareProfile`：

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

如果内存在生成过程中达到临界状态（每32个token检查一次），逐层运行后端会提前停止，并返回到目前为止生成的部分文本，不会抛出错误。

---

## 各平台的内存预算
{: id="platform-memory-budgets" }

### iOS
{: id="ios" }

在当前运行的iPhone或iPad上，预算就是App的内存上限，由`HardwareProfile.memoryLimitBytes()`读取：`os_proc_available_memory()`加上App的`phys_footprint`（`task_vm_info`），且不超过物理RAM的74%。`<os/proc.h>`将`os_proc_available_memory()`定义为上限减去`phys_footprint`，因此两者之和就是上限本身。之所以设置这一限制，是因为有一台8 GB的iPad报告可用内存为8142 MiB。

- 在iOS上，`HardwareProfile.current().availableMemoryGB`给出的就是这个数值，因此`DevicePreset.thisDevice()`（Model Finder、`tonamox models check`）、`HardwareAnalyzer.assess`和`ModelManager.load`中的拒绝判断彼此一致，并且结论不会因为已加载某个模型而变差。
- 由于该上限不会减小，`ModelManager.load`会从中减去它保留在缓存中的模型的估算内存：如果新模型与它们同时存在时会评为“过大”，或只能逐层运行，则先逐出最久未使用的模型；只有当新模型单独存在时也放不下，才会拒绝加载。
- 当前实际剩余的内存，即`HardwareProfile.availableMemoryBytes()`，仍然用于各项安全检查：逐层运行的内存压力检查、`ModelManager`的缓存大小、Core ML图像的内存检查，以及上下文窗口（KV缓存是在App已占用的内存之外另行分配的）。
- 当iOS报告为未知时（达到jetsam上限，或者不是App），`memoryLimitBytes()`返回`nil`，`current()`显示RAM的60%以供展示，`thisDevice()`则将其标为估算值。安全检查仍将未知视为内存紧张。
- 该上限包含App已用于其他所有用途的内存，因此按该上限评为“勉强够用”的模型，可能会超出上限，超出的量就是这部分内存。
- Metal和神经网络引擎（Neural Engine）的内存：`<mach/task_info.h>`将标记为图形（graphics）和神经网络（neural）的内存分为两类账目，即计入内存占用的（footprint）和不计入的（no-footprint），因此带标记的GPU和ANE分配会计入`phys_footprint`，除非分配方将其标记为no-footprint。哪些Metal和ANE分配会记入哪个账目，没有文档说明，也未在设备上实测。

实际能放下什么模型，主要取决于**权限（entitlement）**，设备本身的影响要小得多，因为App的预算由权限决定。中间两列的模型在iPhone和iPad上都会被拒绝：逐层运行仅用于Mac。只有当RAM仍能缓存三分之一的权重时，GGUF才会评为“逐层运行”（Streaming）；低于这一比例时，llama.cpp每处理一个token都要从储存空间重新读取权重，生成速度会急剧下降。

| App预算 | 评为“逐层运行” | 评为“过大” | 说明 |
|-----------|---------|---------|-------|
| 约1.5 GB（无权限） | 权重最多约4.5 GB（Q3_K_M的Qwen3.5 9B） | **Granite 4.2 8B、Gemma 4 E4B及更大的模型** | 权重不超过约1 GB的GGUF会完整加载；添加这两项权限的最有力理由 |
| 约3 GB（6 GB设备，具备权限） | 权重最多约9 GB（8B、9B、E4B、IQ2_XXS的Muse Glimmer 1.5 30B） | 目录中没有这样的GGUF；32B Q4及以上 | 权重不超过约2.5 GB的GGUF会完整加载；Inkling 2 Mini加载时将其专家放在CPU上 |
| 约4.5 GB（8 GB设备，具备权限） | 最多约13.5 GB（模型相同） | 目录中没有这样的GGUF；32B Q4及以上 | Qwen3.5 4B和Gemma 4 E2B也会完整加载 |

以上数值根据随附的目录和当前的内存适配规则计算得出（逐层运行需要能容纳三分之一权重的RAM）；目录中最大的GGUF有7.4 GB的权重。32B Q4（18 GB的权重，不在目录中）在预算不超过约6 GB时评为“过大”，在`iphone-17-pro`约6.4 GB的估算值下评为“逐层运行”；在该估算值下，目录中权重不超过约5.3 GB的GGUF会完整加载。

### macOS
{: id="macos" }

| Mac预设 | 目录中能完整加载的最大GGUF | GPU层数 |
|-----------|----------------------|-----------|
| 16 GB | Muse Glimmer 1.5 30B（IQ2_XXS，7.4 GB） | 所有层 |
| 32 GB | 相同 | 所有层 |
| 64 GB | 相同 | 所有层 |

上表是`HardwareAnalyzer.assess`在每个[设备预设]({{ '/guide/models' | relative_url }}#device-presets)下评为完整加载的最大模型：Metal预算的估算值在RAM不超过36 GB时约为RAM的2/3，超过时约为3/4；32 GB一行使用实测的20 GB。该模型就是目录中最大的GGUF。按照相同的规则，32B Q4（约18 GB）在16 GB上逐层运行，在32 GB上完整加载，评为勉强够用；70B Q4（约39 GB）在32 GB上逐层运行，在64 GB上完整加载，评为勉强够用。

在当前运行的Mac上，`HardwareProfile.current()`报告内核此刻能够分配的内存（空闲 + 非活跃 + 可清除的页），而不是Metal预算。因此，`HardwareAnalyzer.assess`、`BackendRouter`和`ModelManager.load`中的拒绝判断，都是根据那一刻的空闲内存来评判模型；当其他App占用内存时，它们可能会给出较低的评级，或改为逐层运行。`DevicePreset.thisDevice()`（Model Finder、`tonamox models check`）则使用Metal的`recommendedMaxWorkingSetSize`，因此在Mac上，两种结论可能不同。在iOS上，两者都使用App的内存上限。

上下文窗口由`HardwareAnalyzer.recommendedContextWindow(for:)`针对每个模型得出，依据是其KV开销和加载权重后剩余的内存（在macOS上为1024–32768个token，在iOS上最多为8192）。剩余内存足够时，窗口会达到上限；加载权重后剩余内存很少时，会降到1024的下限。如果GGUF的条目没有KV元数据（`.localFile`或其他由用户提供的模型），则在创建llama.cpp后端时从其文件头获取：`Model.withLocalHeaderMetadata()`会读取8 MB的文件头探测数据（对于混合专家（MoE）模型，还会读取张量表），从中得到文件大小、层数、KV形状和`context_length`，而不加载权重。如果条目已带有KV元数据、大小和上限，则不会读取文件头；如果读取之后仍缺少KV元数据，或文件头无法解析，则使用后备档位。`Model.loadedInPlace(from:)`则为就地加载的文件采用其目录条目的数值，并保留该文件的id；`HardwareAnalyzer.automaticContextWindow(for:)`不读取任何文件，直接返回llama.cpp后端会选择的窗口（如果模型运行时将其专家放在CPU上，则为专家留在储存空间（expert offload）时的窗口）。

GGUF也可以用调用方选择的窗口加载：`model.withContextWindow(4096)`会设置`Model.contextWindowOverride`，llama.cpp后端会用它代替计算得出的窗口，并由`HardwareAnalyzer.chosenContextWindow(_:for:)`限制为至少512个token、至多`contextWindowCeiling(for:)`（在iOS上为8192，在macOS上为32768，且绝不超过`maxContextLength`）。后端不检查内存，但`ModelManager`会检查：其准入检查会计入所选窗口的缓存（`estimatedRuntimeMemoryGB`，以及专家留在储存空间的方案的`residentGB`），根据文件头计算用户所提供文件的大小，并在模型因该窗口而内存不足时抛出`TonamoxError.modelTooLarge`（`HardwareAnalyzer.chosenContextWindowFits(_:profile:)`）。计算缓冲区的大小只是猜测值，因此接近上限的窗口仍可能导致App被终止。`ModelManager`会将每个所选窗口与自动窗口分开缓存；在用新窗口进行普通加载之前，它会逐出同一模型使用其他窗口的已缓存实例，并取消仍在进行的此类加载，因此同一个文件绝不会加载两次。MLX会忽略该覆盖值。专家留在储存空间时，其自身的自动窗口仍为1024–4096个token；只有明确选择的窗口才能超过它。

专家缓存（`model.withExpertCache(_:)`，请参阅[内存适配级别]({{ '/guide/models' | relative_url }}#fit-levels)）的工作方式相同：每种大小和读取模式都是单独的实例，使用其他大小或模式的加载会替换已加载的副本，准入检查也会计入其字节数。如果专家缓存放不下，则会在逐出已加载的副本之前抛出`ExpertCacheError.tooLarge`；该副本移除后，会再次检查空闲内存，如果此时加载被拒绝，则不会留下任何已加载的模型。

### MLX的KV窗口
{: id="mlx-kv-window" }

MLX使用同一个窗口作为其KV缓存的大小（`maxKVSize`），在创建后端时固定。超过该大小后，MLX会保留最前面的4个token，并从其余token中最旧的开始覆盖，且不报错；在这样的生成之后，`Tonamox.lastContextOverflow`会说明有多少个token已放不下。没有KV元数据的条目（`kvHeads == 0`）使用后备窗口：在Mac上为8192或4096，在iOS上为2048或1024。Qwen 3.5文本模型、Gemma 3和4，以及LFM2等架构会构建自己的缓存，并忽略该窗口：它们的缓存仍会随对话增长，而`lastContextOverflow`保持为`nil`。文本模型会在两次调用之间保留上一次生成的KV缓存，因此下一个提示词只预填充新的内容（请参阅[提示词缓存]({{ '/guide/backends' | relative_url }}#prompt-cache-and-tool-rounds-mlx)）：这部分内存会一直占用，直到调用`unload()`或模型被逐出。

---

## 后台生命周期（iOS）
{: id="background-lifecycle-ios" }

App进入后台时，`BackgroundLifecycle.shared`会：

- 取消通过`Tonamox`（MLX、llama.cpp、逐层运行）或`CoreMLDiffusionEngine`运行的所有生成。每个调用都会抛出`GenerationInterrupted`，其`reason == .appBackgrounded`；`partialText`包含到目前为止生成的文本（流式输出已经将其输出，随后以该错误结束）；
- 设置`isPaused`。在App返回前台之前，新的生成会抛出相同的错误，且不会启动；
- 如果启用了`aggressiveMemorySaving`，则逐出除最近使用的模型以外的所有模型。

其观察者会在模型加载或图像生成开始时安装，因此无需进行任何设置。如果App在加载其第一个模型时已处于后台，则在它返回之前，会被视为处于前台。

```swift
do {
    reply = try await llm.chat(prompt)
} catch let stop as GenerationInterrupted {
    reply = stop.partialText   // truncated
}

// Optional: free RAM on backgrounding; evicted models reload lazily on next use.
BackgroundLifecycle.shared.aggressiveMemorySaving = true
```

如需改为释放所有模型，请在UIKit后台任务中调用`ModelManager.shared.cancelLoadsAndEvictAllAndWait(timeout:)`：它还会取消正在进行的加载，并等待内存释放，最长等到超时为止。Tonamox Remote每次进入后台时都会这样做。尚未在iPhone上检查过。

各引擎实际停止的时间：

- **MLX**：在下一个token处。
- **llama.cpp**（完整加载和逐层运行，包括JSON / GBNF约束调用）：调用会立即返回。LocalLLMClient已在`willResignActive`时暂停解码，已取消的解码会在该处停止，因此在App处于后台时逐出模型，就会将其释放。如果在LocalLLMClient的`LlamaClient`上带有工具，解码会保持暂停，直到App变为活跃状态，然后一直运行到生成结束；该模型上的下一轮聊天会等待它。正在预填充的提示词无法中断。
- **Core ML Stable Diffusion**：在下一个去噪步骤处。加载模型和最后的解码无法中断。

`BackgroundLifecycle`仅在iOS上观察UIKit的后台通知。在macOS和visionOS上不会取消任何内容。

---

## 设备状况
{: id="device-conditions" }

`DeviceConditions`是一种需要主动启用的保护机制，用于在设备过热或电量即将耗尽时进行的长时间生成。它会在生成开始之前进行评估，并在此后每经过`checkInterval`个流式输出的token或去噪步骤（默认为8）评估一次：

| 读数 | 默认值 | 配置 |
|---------|---------|-----------|
| `ProcessInfo.thermalState` | 在`.serious`时警告，在`.critical`时阻止 | `warnAtThermalState`、`blockAtThermalState`（设为`nil`可关闭相应的一项） |
| 低电量模式 | 警告 | `lowPowerMode: .normal / .warn / .block` |
| 电池电量，未接通电源时 | 忽略 | `warnBelowBatteryLevel`、`blockBelowBatteryLevel`（0...1） |

处于**警告**级别时，生成会继续，并且每次进入警告级别时都会调用一次`onWarning`。处于**阻止**级别时，生成会被取消，调用会抛出`GenerationInterrupted`，其`reason == .deviceConditions(assessment)`，并包含到目前为止生成的文本。如果设备已处于阻止级别，则会拒绝启动。

```swift
llm.deviceGuard = DeviceConditions(onWarning: { assessment in
    print("Device is \(assessment.causes)")  // e.g. [.thermal(.serious)]
})

let images = CoreMLDiffusionEngine(deviceGuard: DeviceConditions())
```

只有当你的App已打开`UIDevice.current.isBatteryMonitoringEnabled`时，才会读取电池状态。该开关对整个进程有效，因此Tonamox绝不会将其打开；未打开时，或者在Mac上，电池阈值会被忽略。图像生成只在运行开始时读取一次电池状态，而在每次检查时都会读取发热状态和低电量模式。`deviceGuard`按每个`Tonamox`实例设置，而来自`ModelManager`的实例是共享的。

---

## 权限（entitlement）
{: id="entitlement" }

有两项权限很重要，Tonamox**两者**都需要：

- **Increased Memory Limit**：提高常驻内存（物理RAM）的上限，超过该上限时jetsam会终止你的App。
- **Extended Virtual Addressing**：提高*地址空间*的上限。llama.cpp以`use_mmap = true`加载GGUF权重，而逐层运行的整个前提就是映射一个远大于RAM的文件。没有这项权限时，iOS会限制地址空间，并在大型映射达到该限制时**终止App**，因此mmap带来的好处远低于应有的水平。

**使用Tonamox的App请始终添加两者**：

```xml
<key>com.apple.developer.kernel.increased-memory-limit</key>
<true/>
<key>com.apple.developer.kernel.extended-virtual-addressing</key>
<true/>
```

同时具备这两项权限时，6 GB设备上的上限会提高到约3 GB，更大的设备上则按比例提高。

> **值得了解的权衡**：提高常驻内存的上限，也会使App成为*更大的*jetsam目标，因为iOS会优先终止进入后台后占用大量内存的App。请同时设置`BackgroundLifecycle.shared.aggressiveMemorySaving = true`，以便在进入后台时逐出除最近使用的模型以外的所有模型。
