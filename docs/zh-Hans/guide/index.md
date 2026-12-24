---
layout: docs
title: 指南
permalink: /zh-Hans/guide/
lang: zh-Hans
source_rev: 51df6e1e9275efff4361f9ce1fb4ee1d73be5c62
source_hash: 6331651ea05f22f3
source_date: "2026-12-23"
search_exclude: true
---

# 指南
{: id="guide" }

将Tonamox集成到App中的分步文档。

{: .warning }
> 此分支依赖一个尚未发布的LocalLLMClient复刻（fork），因此全新克隆目前还无法构建。请参阅[安装]({{ '/guide/installation' | relative_url }}#building-this-branch)。

## 不只是LLM，还有设备端机器学习
{: id="on-device-ml-not-just-llms" }

[设备端机器学习工具]({{ '/guide/ml-tools' | relative_url }})介绍`TonamoxCore`中的Vision、NaturalLanguage、SoundAnalysis、Core ML和Create ML工具：每个工具的作用、运行位置、Swift和`tonamox ml`示例、训练→随App发布→分类的完整演练，以及如何运行你自己的Core ML模型。

## 这个Hugging Face模型能运行吗？
{: id="will-this-hugging-face-model-run" }

[查找兼容的模型]({{ '/guide/models' | relative_url }}#finding-compatible-models)可针对Tonamox固定的运行引擎版本（mlx-swift-lm 3.31.3、llama.cpp b13580）和设备的内存预算检查任何Hugging Face仓库，无需下载权重：可通过Swift（`ModelCompatibilityChecker`）、CLI（`tonamox models`）或示例App Model Finder进行。

## 设备端图像
{: id="images-on-device" }

[图像生成]({{ '/guide/imagegen' | relative_url }}#on-device-iphone-and-mac-core-ml-stable-diffusion)在一次性下载约1.07 GB后，可在iPhone和Mac上运行Core ML Stable Diffusion 2.1 base，也可以运行Hugging Face上`CoreMLDiffusionInspector`接受的其他Core ML SD 1.x/2.x模型。该指南还介绍Apple的图乐园（Image Playground）面板（从iOS 27起使用专用云计算，即Private Cloud Compute）以及macOS上的FLUX + LoRA。

## 对话
{: id="conversations" }

[对话与历史记录]({{ '/guide/conversations' | relative_url }})将多轮聊天存储在SQLite中，并支持全文搜索。如果取消用于运行`stream(_:in:)`循环的任务，生成会随之取消，到目前为止生成的文本会保存为回答；如果没有生成任何文本，则移除用户的那一轮。对于加载时带有工具、且调用格式在LocalLLMClient的`LlamaClient`上运行的GGUF模型（例如Llama 3.1或Mistral的格式），llama.cpp会继续解码，直到生成结束，下一轮会等待它完成；对于使用`<tool_call>`的模板（Qwen2.5和Qwen4的模板，以及不支持工具的模板），解码会像没有工具时一样停止（[多轮聊天]({{ '/guide/conversations' | relative_url }}#multi-turn-chat)）。

## 下载并保留模型
{: id="download-models-and-keep-them" }

[只下载不加载]({{ '/guide/models' | relative_url }}#downloading-without-loading)介绍`ModelDownloads`：支持断点续传的GGUF（单个文件和完整的分片）与MLX下载、Hugging Face令牌、可用空间检查，以及用于在多次启动之间保留下载内容的`DownloadRecords`。TonamoxUI的[Hugging Face浏览器]({{ '/api/ui' | relative_url }}#hugging-face-browser)可将搜索、针对各设备的结论和下载功能加入你的App。

## iOS生命周期和内存
{: id="ios-lifecycle-and-memory" }

iOS App进入后台时，正在运行的生成会停止，并抛出`GenerationInterrupted`，其中包含到目前为止的文本（[后台生命周期]({{ '/guide/memory' | relative_url }}#background-lifecycle-ios)）。[设备状况]({{ '/guide/memory' | relative_url }}#device-conditions)是需要主动启用的过热保护，[iOS]({{ '/guide/memory' | relative_url }}#ios)部分则说明基于App内存上限的预算。

## 采样和工具
{: id="sampling-and-tools" }

`ModelManager.shared.load`以及`Tonamox.text` / `.vision` / `.specialized`工厂方法接受`temperature:`和`topP:`，其值在实例的整个生命周期内固定不变；温度为0时，两个后端都采用贪心解码（[采样]({{ '/guide/backends' | relative_url }}#sampling-temperature-and-top-p)）。工具调用需要GGUF模型或MLX文本模型：使用MLX视觉或文档模型时，`load`和`TonamoxSession`会在加载任何内容之前抛出`ModelConfigurationError.toolsUnsupported(.mlx)`。

## 约束输出和结构化输出
{: id="constrained-and-structured-output" }

[约束生成]({{ '/guide/backends' | relative_url }}#constrained-generation-gguf-only)将GGUF模型的回答限制为JSON或GBNF语法。`TonamoxSession`通过验证和修复来强制执行配置中的`OutputSchema`；对于完整加载（`LlamaCppBackend`）且不带工具的GGUF模型，还会按照根据该schema构建的语法进行解码（[结构化输出]({{ '/api/core' | relative_url }}#structured-output)）。

## 询问更大的模型
{: id="ask-a-bigger-model" }

[混合推理]({{ '/guide/hybrid' | relative_url }})可将请求转交（escalation）给你自己的llama-server/Ollama主机，或转交给你自备密钥的Anthropic、OpenAI或Gemini模型；GitHub Models已停用。`routeAndEscalate`只构建一次请求，按照`EscalationPolicy.piiRedaction`进行脱敏（默认针对云端目标）并压缩；当它询问你的`ConsentGate`时，后者看到的正是该内容，批准后会原样发送（[同意时看到的正是发送的内容]({{ '/guide/hybrid' | relative_url }}#consent-sees-the-exact-payload)）。[`tonamox ask`]({{ '/guide/cli' | relative_url }}#ask-a-bigger-model-tonamox-ask)使用本地服务器，除非你指定云端提供商或传入`--base-url`（其中的公网主机视为云端）。

## 搜索网页
{: id="search-the-web" }

[网页搜索（Brave）]({{ '/guide/web-search' | relative_url }})介绍`BraveWebSearchSource`，它是基于Brave Search API的`WebSearchSource`，使用你自己的密钥：每个请求发送的内容、每次搜索至少两页结果、错误映射、Brave关于存储结果的条款，以及尚未验证的内容。

## 将模型提供给其他工具
{: id="serve-a-model-to-other-tools" }

[本地服务器]({{ '/guide/server' | relative_url }})介绍`TonamoxServer`和`tonamox serve`：一个与OpenAI兼容的API，用于一个设备端模型，在127.0.0.1上提供；从App中使用时，也可在你选择的一个网络上提供（未加密）。它使用API密钥，并可选用浏览器聊天页面。

## 面向编程智能体的工具（MCP）
{: id="tools-for-coding-agents-mcp" }

[MCP服务器]({{ '/guide/mcp' | relative_url }})介绍`tonamox-mcp`，这是一个stdio服务器，在Mac上针对一个`--root`文件夹为Claude Code、Codex和OpenCode提供设备端OCR、文档读取、文本相似度和离线GGUF检查。处理过程在Mac上进行；工具返回的文本会发送给智能体所用的模型，通常是云端服务。

## 转换和微调小模型
{: id="convert-and-fine-tune-small-models" }

[微调]({{ '/guide/finetuning' | relative_url }})介绍一组脚本，用于将Hugging Face模型和LoRA适配器转换为GGUF和MLX、准备数据集，以及在Mac上训练LoRA。它们只是初版：还没有任何步骤在真实模型上端到端运行过。

## 研究：通过USB进行分布式推理
{: id="research-distributed-inference-over-usb" }

[通过USB进行分布式推理（研究）]({{ '/guide/distributed' | relative_url }})记录了一项评估：由Mac编排通过USB连接的iPhone，进行推测解码和嵌入计算。内容包括实测结果、传输和iOS方面的发现，以及Tonamox所需的条件。未发布任何网格API；唯一已发布的部分是multilingual-e5-small嵌入提供程序。
