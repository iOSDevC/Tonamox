---
layout: docs
title: Guide
nav_order: 2
has_children: true
permalink: /guide/
---

# Guide

Step-by-step documentation for integrating Tonamox into your app.

{: .warning }
> This branch depends on a LocalLLMClient fork that is not published, so a fresh clone does not build yet. See
> [Installation]({{ '/guide/installation' | relative_url }}#building-this-branch).

## On-device ML, not just LLMs

[On-device ML tools]({{ '/guide/ml-tools' | relative_url }}) covers the Vision, NaturalLanguage, SoundAnalysis, Core ML and
Create ML tools in `TonamoxCore`: what each one does, where it runs, Swift and `tonamox ml` examples, a
train → ship → classify walkthrough, and how to run your own Core ML model.

## Will this Hugging Face model run?

[Finding compatible models]({{ '/guide/models' | relative_url }}#finding-compatible-models) checks any Hugging
Face repo against the runtimes Tonamox pins (mlx-swift-lm 3.31.3, llama.cpp b13580) and a device's memory
budget without downloading the weights: from Swift (`ModelCompatibilityChecker`), the CLI (`tonamox models`) or
the Model Finder example app.

## Images on device

[Image Generation]({{ '/guide/imagegen' | relative_url }}#on-device-iphone-and-mac-core-ml-stable-diffusion) runs Core ML
Stable Diffusion 2.1 base on iPhone and Mac after a one-time ~1.07 GB download, or another Core ML SD 1.x/2.x
model from Hugging Face that `CoreMLDiffusionInspector` accepts. It also covers Apple's Image
Playground sheet (Private Cloud Compute from iOS 27) and FLUX + LoRA on macOS.

## Conversations

[Conversations & History]({{ '/guide/conversations' | relative_url }}) stores multi-turn chats in SQLite with
full-text search. Cancelling the task that runs a `stream(_:in:)` loop cancels the generation and saves the text
generated so far as the reply, or removes the user turn when there was none; on a GGUF model loaded with tools
whose call format runs on LocalLLMClient's `LlamaClient` (for example Llama 3.1's or Mistral's), llama.cpp keeps
decoding until generation ends, and the next turn waits for it; with `<tool_call>` templates (Qwen2.5's,
Qwen4's, and templates without tool support) the decode stops as without tools
([Multi-Turn Chat]({{ '/guide/conversations' | relative_url }}#multi-turn-chat)).

## Download models and keep them

[Downloading without loading]({{ '/guide/models' | relative_url }}#downloading-without-loading) covers
`ModelDownloads`: resumable GGUF (single files and complete splits) and MLX downloads, the Hugging Face token, the free-space check, and
`DownloadRecords` for keeping downloads across launches. TonamoxUI's
[Hugging Face browser]({{ '/api/ui' | relative_url }}#hugging-face-browser) puts search, per-device verdicts and
downloads in your app.

## iOS lifecycle and memory

When an iOS app backgrounds, its running generations stop and throw `GenerationInterrupted` with the text so far
([Background Lifecycle]({{ '/guide/memory' | relative_url }}#background-lifecycle-ios)).
[Device conditions]({{ '/guide/memory' | relative_url }}#device-conditions) is the opt-in thermal guard, and
[iOS]({{ '/guide/memory' | relative_url }}#ios) explains the app-memory-limit budget.

## Sampling and tools

`ModelManager.shared.load` and the `Tonamox.text` / `.vision` / `.specialized` factories take `temperature:` and
`topP:`, fixed for the instance's lifetime; temperature 0 is greedy on both backends
([Sampling]({{ '/guide/backends' | relative_url }}#sampling-temperature-and-top-p)). Tool calling needs a GGUF
model or an MLX text model: with an MLX vision or document model, `load` and `TonamoxSession` throw
`ModelConfigurationError.toolsUnsupported(.mlx)` before loading anything.

## Constrained and structured output

[Constrained Generation]({{ '/guide/backends' | relative_url }}#constrained-generation-gguf-only) restricts a GGUF
reply to JSON or a GBNF grammar. `TonamoxSession` enforces a profile's `OutputSchema` by validation and repair and,
on a GGUF model loaded in full (`LlamaCppBackend`) and without tools, also decodes under a grammar built from the
schema ([Structured output]({{ '/api/core' | relative_url }}#structured-output)).

## Ask a bigger model

[Hybrid Inference]({{ '/guide/hybrid' | relative_url }}) escalates to your own llama-server/Ollama box or a
bring-your-own-key Anthropic, OpenAI or Gemini model; GitHub Models was retired. `routeAndEscalate` builds the request
once, redacted per `EscalationPolicy.piiRedaction` (cloud targets by default) and compressed; when it asks your
`ConsentGate`, the gate sees that exact payload, and approval sends it unchanged
([Consent sees the exact payload]({{ '/guide/hybrid' | relative_url }}#consent-sees-the-exact-payload)).
[`tonamox ask`]({{ '/guide/cli' | relative_url }}#ask-a-bigger-model-tonamox-ask) uses a local server unless you name a
cloud provider or pass a `--base-url` (a public host there counts as cloud).

## Search the web

[Web Search (Brave)]({{ '/guide/web-search' | relative_url }}) covers `BraveWebSearchSource`, a `WebSearchSource` on
the Brave Search API with your own key: what each request sends, at least two pages per search, error mapping, Brave's terms
on storing results, and what is not verified.

## Serve a model to other tools

[Local server]({{ '/guide/server' | relative_url }}) covers `TonamoxServer` and `tonamox serve`: an OpenAI-compatible API
for one on-device model on 127.0.0.1 or, from an app, on one network you choose (unencrypted), with API keys and an
optional browser chat page.

## Tools for coding agents (MCP)

[MCP server]({{ '/guide/mcp' | relative_url }}) covers `tonamox-mcp`, a stdio server that gives Claude Code, Codex
and OpenCode on-device OCR, document reading, text similarity and an offline GGUF check over one `--root` folder on
a Mac. Processing happens on the Mac; the text the tools return goes to the agent's model, usually a cloud service.

## Convert and fine-tune small models

[Fine-tuning]({{ '/guide/finetuning' | relative_url }}) covers the scripts that convert Hugging Face models and LoRA
adapters to GGUF and MLX, prepare a dataset and train a LoRA on a Mac. They are a first cut: no step has been run end to
end on a real model yet.

## Research: distributed inference over USB

[Distributed Inference over USB (research)]({{ '/guide/distributed' | relative_url }}) records an evaluation of
a Mac orchestrating USB-tethered iPhones for speculative decoding and embeddings: measured results, transport
and iOS findings, and what Tonamox would need. No mesh API ships; the only piece that did is the
multilingual-e5-small embedding provider.
