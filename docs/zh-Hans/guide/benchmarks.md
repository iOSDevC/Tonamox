---
layout: docs
title: 性能测试
description: "Tonamox性能测试：在iPhone、iPad和Mac上的每秒token数、RAM用量和首个token延迟。"
lang: zh-Hans
source_rev: 16960993134a473cdde737f64f8f679b6b4186c6
source_hash: 70aad23b1f5c66b1
source_date: "2026-12-25"
search_exclude: true
---

# 性能测试
{: .no_toc id="benchmarks" }

在各种Apple设备上进行设备端LLM推理的示意性能数据。

{: .note }
> 下文按设备列出的表格沿用自本文档的第一个版本（2026-03-31），未在当前版本上重新测量，因此请将其视为示意值。其中的模型已于2026-11-26从内置的模型目录中移除。这些数据假定GGUF采用Q4_K_M量化，MLX采用4位量化；结果会因提示词的复杂程度和发热状态而异。实测数据请参阅[在M1 Pro上实测](#measured-on-an-m1-pro)。

## 本页目录
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## 在M1 Pro上实测
{: id="measured-on-an-m1-pro" }

一台MacBook Pro M1 Pro，32 GB，标称带宽为200 GB/s。权重为Hugging Face上的文件大小。

| 模型 | 运行引擎 | 权重 | 解码 | 来源 |
|---|---|---|---|---|
| Gemma 4 12B（11.91 B参数）Q8_0 | llama.cpp build 9660，`llama-bench` tg64，重复次数为1 | 11.78 GiB | 12.12 tok/s（预填充pp512：175.69） | 自行运行，2026-07 |
| Qwen3-14B Q4_K_M | llama.cpp build 9660，`llama-bench` tg64 | 8.38 GiB | 13.9 tok/s | [分布式推理]({{ '/guide/distributed' | relative_url }}#measured-results) |
| Qwen3-14B 4位（`mlx-community`） | mlx-lm 0.31.3，贪心解码 | 7.74 GiB | 无干扰运行时19.0–19.8 tok/s | 同上 |
| Qwen3-0.6B 4位（`mlx-community`） | mlx-lm 0.31.3，独占GPU | 0.31 GiB | 218 tok/s | 同上 |

14B MLX的基线在各次会话之间会有波动：有一次运行时正在并行下载，测得16.6–18.5 tok/s，其中一个离群值为12.1。

## 速度估算
{: id="speed-estimate" }

`HardwareAnalyzer`在下载之前按`1 / (weights ÷ (bandwidth × 0.865) + 0.0066 s)`预测解码速度：每个token都要将所有权重读取一遍，再加上每个token固定的开销，后者不会随带宽增加而减少。仅基于带宽的公式会将这部分固定开销误认为是最快的芯片效率低下，从而高估这些芯片（M2 Ultra，LLaMA 2 7B Q4_0：预测为169，实测为94）。

这两个常数是对[llama.cpp讨论#4167](https://github.com/ggml-org/llama.cpp/discussions/4167)中M1和M2各行数据进行最小二乘拟合得出的（第三方数据，LLaMA 2 7B，build 8e672ef）。当相对误差超过25%时，`EstimatorAccuracyTests`会失败：

| 门槛判定 | 数据点 | 误差 |
|---|---|---|
| 我们的实测值（上表），逐个数据点 | 4个，其中两个为已知超限项 | 10%和0.4%；已知超限项为31%和45% |
| #4167的M3和M4各行，未用于拟合，按芯片档次取中位数 | 每档5–12个 | 3–10% |
| #4167的M1–M4各行，按芯片档次取中位数 | 每档14–24个 | 3–7% |

我们自己的Mac上的已知超限项属于预期失败：出现第三个超限项时测试会失败，两个已知超限项中的任何一个回到25%以内时测试也会失败。Qwen3-0.6B的预测值为119 tok/s（实测218）：每个token固定的6.6毫秒使所有估算值的上限为1 / 0.0066 ≈ 151 tok/s，而MLX在那里每个token只用了4.6毫秒。Qwen3-14B Q4_K_M的预测值为18.2（实测13.9）。#4167中M5及更新芯片的各行不计入：`HardwareProfile`还没有这些芯片的带宽，因此在这些芯片上估算值为`nil`。这些行使用较新的build（c1d0e7a）测得，显示每个token的开销更小：该公式对M5 Max和Ultra最多低估44%（中位数31%）。

该门槛判定在计算每个数据点的大小时都不使用`experts`，因此只涵盖稠密（dense）模型的情形。对于带有`experts`条目的混合专家（MoE）模型，只计入每个token所读取的字节，其估算值是一个未经校准的范围（请参阅[模型 › 按层类型划分的KV缓存]({{ '/guide/models' | relative_url }}#kv-cache-per-layer-type-and-mixtures-of-experts)）。

---

## 文本生成：token/秒
{: id="text-generation--tokenssecond" }

### MLX后端（Apple芯片的GPU）
{: id="mlx-backend-apple-silicon-gpu" }

| 模型 | iPhone 15 | iPhone 15 Pro | M1 iPad Pro | M3 MacBook Air | M3 Pro Mac |
|-------|-----------|---------------|-------------|----------------|------------|
| Qwen3 0.6B | 约40 tok/s | 约50 tok/s | 约55 tok/s | 约70 tok/s | 约90 tok/s |
| Qwen3 1.7B | 约22 tok/s | 约30 tok/s | 约35 tok/s | 约45 tok/s | 约60 tok/s |
| Qwen3 4B | 约10 tok/s | 约14 tok/s | 约18 tok/s | 约25 tok/s | 约38 tok/s |
| Llama 3.2 3B | 约18 tok/s | 约24 tok/s | 约28 tok/s | 约40 tok/s | 约55 tok/s |

### llama.cpp后端：完整加载（macOS）
{: id="llamacpp-backend--full-load-macos" }

| 模型 | M1 Pro 16 GB | M2 Max 32 GB | M3 Pro 36 GB | M2 Ultra 96 GB |
|-------|-------------|-------------|-------------|----------------|
| Llama 3.1 8B | 约12 tok/s | 约18 tok/s | 约22 tok/s | 约35 tok/s |
| Mistral 7B | 约14 tok/s | 约20 tok/s | 约25 tok/s | 约38 tok/s |
| Qwen 2.5 7B | 约13 tok/s | 约19 tok/s | 约23 tok/s | 约36 tok/s |
| Llama 3.1 70B | — | — | 约4 tok/s | 约12 tok/s |

### 逐层运行后端（iOS）
{: id="layer-streaming-backend-ios" }

| 模型 | iPhone 15（6 GB） | iPhone 15 Pro（8 GB） | iPad Pro M2（8 GB） |
|-------|-----------------|---------------------|-------------------|
| Llama 3.1 8B | 约2–3 tok/s | 约3–4 tok/s | 约4–5 tok/s |
| Mistral 7B | 约3–4 tok/s | 约4–5 tok/s | 约5–6 tok/s |
| Qwen 2.5 7B | 约2–3 tok/s | 约3–4 tok/s | 约4–5 tok/s |

{: .note }
> 逐层运行会按需从磁盘分页读取权重（mmap），在设备上仍会将各层交由Metal运行。其速度低于完整加载时的推理，但可以运行原本根本无法放入设备内存的模型。Tonamox现在只在Mac上使用它：在iPhone和iPad上，这些模型会被拒绝，因此本页中iOS逐层运行的数值仅供参考。

---

## RAM用量峰值
{: id="peak-ram-usage" }

### MLX模型
{: id="mlx-models" }

| 模型 | RAM峰值 |
|-------|---------|
| Qwen3 0.6B | 约350 MB |
| Qwen3 1.7B | 约900 MB |
| Qwen3 4B | 约2.4 GB |
| Llama 3.2 3B | 约1.7 GB |

### GGUF：完整加载（macOS）
{: id="gguf--full-load-macos" }

| 模型 | RAM峰值 |
|-------|---------|
| Llama 3.1 8B | 约4.9 GB |
| Mistral 7B | 约4.3 GB |
| Qwen 2.5 7B | 约4.6 GB |

### GGUF：逐层运行（iOS）
{: id="gguf--layer-streaming-ios" }

| 模型 | RAM峰值（任何设备） |
|-------|----------------------|
| Llama 3.1 8B | 约650–750 MB |
| Mistral 7B | 约600–700 MB |
| Qwen 2.5 7B | 约620–720 MB |

无论模型大小如何，逐层运行的RAM用量几乎不变：操作系统会按需从磁盘分页读取权重。

---

## 首个token延迟
{: id="first-token-latency" }

从发送提示词到收到首个token的时间：

| 后端 | 设备 | 首个token延迟 |
|---------|--------|-------------------|
| MLX | iPhone 15 Pro | 80–150毫秒 |
| MLX | M3 Mac | 40–80毫秒 |
| llama.cpp（完整加载） | M3 Mac | 200–400毫秒 |
| 逐层运行（冷启动） | iPhone 15 | 800–1500毫秒 |
| 逐层运行（热启动） | iPhone 15 | 300–600毫秒 |

“热启动”表示模型权重因最近的会话而部分保留在操作系统的页面缓存中。

---

## 模型加载时间
{: id="model-load-time" }

从`ModelManager.shared.load()`到首次推理的时间（下载完成之后）：

| 模型 | 冷加载 | 热加载（已缓存在RAM中） |
|-------|-----------|---------------------|
| Qwen3 1.7B（MLX） | 约2秒 | 约0毫秒 |
| Qwen3 4B（MLX） | 约4秒 | 约0毫秒 |
| Llama 3.1 8B（GGUF，完整加载） | 约8–12秒 | 约0毫秒 |
| Llama 3.1 8B（GGUF，逐层运行） | 约1–2秒 | 约0毫秒 |

GGUF逐层运行的加载速度更快，因为启动时只分页读入最前面的几层。

---

## 如何复现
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

`lastGenerationStats`报告MLX的确切token数，并在所有后端上对预填充和解码（从首个token到最后一个token）计时；在llama.cpp上，提示词token数为估算值，注册了工具时，生成的token数也根据文本长度估算（`source == .estimated`）。在同一个MLX文本模型上，第二个提示词会复用第一个的KV缓存，只预填充两者不共有的部分，因此请在刚加载的模型上测量完整预填充的时间；`cachedPromptTokens`说明复用了多少个token，`prefillTokensPerSecond`只计算其余部分。对于带有计时的流（`.runtime`或`.measured`），`decodeIntervals`会增加token间隔的p50/p95，以及最佳1秒时间窗口内的token数（峰值）与整个解码过程的速率（持续）的对比；对于`.estimated`，它为`nil`。请参阅[生成统计]({{ '/api/core' | relative_url }}#generation-stats)。

如需使用`tonamox bench`查看各轮次之间的复用情况，请运行需要主动启用的conversation工作负载；llama.cpp报告的是复用的提示词字节数，而不是token数（`CACHED`显示为`— (N B)`）：

```sh
tonamox bench --gguf ~/models/Qwen3-4B-Q4_K_M.gguf --workload conversation --runs 1 --max-tokens 64
```
