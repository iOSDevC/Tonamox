<p align="center">
  <img src="docs/media/logo.png" alt="TONAMOX" width="260">
</p>

# TONAMOX

[English](README.md) · [Español](README.es.md) · [한국어](README.ko.md) · [简体中文](README.zh-Hans.md)

> TONAMOX was published as AuraLocal until October 2026. On-disk folders keep the `AuraLocal` name (`<Application Support>/AuraLocal/…`, `Caches/AuraLocal/…`) so models, conversations and caches downloaded by earlier builds stay readable.

Lightweight on-device LLM & VLM Swift package for iOS/macOS/visionOS. Run Qwen3.5, Gemma 4, LFM3, Granite 4.2, MiniCPM5 and more — locally and privately by default (no API keys unless you opt into cloud escalation). Supports both MLX (Apple Silicon GPU) and llama.cpp/GGUF (up to 70B, including layer-streaming on a Mac for models that do not fit in memory).

> **This branch does not build from a fresh clone yet:** it needs a LocalLLMClient fork that is not published. See [Installation](#installation).

**Documentation:** [TONAMOX documentation](https://iosdevc.github.io/Tonamox/) — installation, hybrid inference, RAG, the CLI and the other guides.
Research notes, not a shipped feature: [Distributed inference](docs/guide/distributed.md).

---

## Highlights

- **Dual-backend inference** — MLX for GPU inference (≤4B on most iPhones, 8B at the iPhone 17 Pro budget, up to 35B on a Mac); llama.cpp/GGUF for 1B–70B, with full Metal acceleration, or layer-streaming on a Mac when a model doesn't fit. On iPhone and iPad, GGUF models need an A13 chip or later.
- **Layer-streaming mode** — Loads a GGUF that does not fit in memory. Macs only: on iPhone, iPad and Vision Pro the compatibility checker and the model suggestions report such a model as won't run, and `ModelManager.load` refuses it before downloading. The OS pages weights from disk on demand, so the app's own footprint stays small — but mapped pages that are faulted in still count toward the resident size jetsam measures, so they are evictable rather than free.
- **`InferenceBackend` protocol** — Clean abstraction over all backends; `BackendRouter` selects the optimal engine automatically based on model format and device RAM.
- **GGUF model catalog** — 19 single-file GGUF entries of 0.2–7.4 GB (among them Qwen3.5 4B, Gemma 4 E2B, Granite 4.2 3B, LFM3 1.7B, LFM3-VL 2B and Inkling 2 Mini, two security models and three uncensored variants; see [the GGUF table](#text-models--gguf-llamacpp)), with automatic download from HuggingFace, resume support, and `@Published` progress. `scripts/verify_catalog.py` checks every catalog entry against Hugging Face ([Verifying the catalog](docs/guide/models.md#verifying-the-catalog)).
- **GQA-aware memory estimates** — KV cache calculations account for Grouped-Query Attention (Llama 3.1 8B: 256 MB at FP16/2048 ctx vs ~1 GB with naive full-attention assumption). Entries can also declare `kvLayers` (sliding-window and recurrent layers, sized as mlx-swift-lm allocates them) and `experts`: a mixture of experts' decode speed is estimated from the bytes a token reads, an uncalibrated range, while fit still uses the whole download. See [KV cache per layer type](docs/guide/models.md#kv-cache-per-layer-type-and-mixtures-of-experts).
- **Expert offload for mixtures of experts** — A GGUF MoE that does not fit whole can load with its experts mapped from storage and the rest on the GPU. An experimental expert cache, off by default (`Model.withExpertCache(_:)`), keeps the most used experts in GPU memory. Neither is measured on an iPhone. See [Fit Levels](docs/guide/models.md#fit-levels).
- **Unified model management** — `ModelManager.shared.load()` provides LRU caching, in-flight deduplication, automatic memory-pressure eviction, and backend-aware GGUF downloading.
- **Swift 6 concurrency** — All public APIs are `@MainActor`-isolated or `Sendable`, with `actor`-based stores for data-race safety.
- **OOM prevention that fails safe** — One source of truth (`HardwareProfile.availableMemoryBytes()`) asks the OS and returns `nil` rather than inventing a number. iOS reports "unknown" exactly when the process is at its jetsam limit, so unknown counts as *pressure*: the model cache keeps one model, and layer-streaming, on a Mac, shrinks its context to 512 tokens and stops a reply early (checked every 32 tokens). Paired with `DispatchSource` listeners and per-generation checks.
- **Hybrid RAG pipeline** — FTS5 keyword pre-filter + Accelerate cosine re-ranking, stored in SQLite. Zero external dependencies.
- **Local provider detection** — `Tonamox.detectLocalProviders()` discovers a running Ollama (`:11434`), llama.cpp `llama-server` (`:8080/v1`) or Magnitude (`:10100/inference/v1`) on this machine and the models each exposes, via a dependency-free URLSession probe (never throws — a down server is a normal result).
- **Token-optimized hybrid inference** — Stay local by default: `Tonamox.stream()` runs on-device models, and `HybridEscalator` sends a request to your own llama-server/Ollama box or a cloud model only when needed, streaming its answer through an `onToken` callback. It **cuts the tokens sent to the remote** via selective-context compression (input-dependent), an in-memory response cache (repeat calls in a session cost **$0**), and PII redaction (on by default for cloud targets on the policy path). Every escalation returns its token counts, and `CostLedger` records its cost, for a receipt. The policy path is off by default and consent-gated. See [Hybrid Inference](#hybrid-inference-local--remote).
- **Agent orchestration (Architect-step escalation)** — `AgentCrew` (Extractor → Reviewer → Architect → Reporter) escalates the Architect's local draft to a bigger model when it looks weak, reusing the same compression + consent + cost machinery.
- **On-device ML tools, not just LLMs** — Typed, availability-checked wrappers over Apple's ML frameworks, using models that ship with the OS and no extra dependencies: Vision (OCR lines, image classification, barcodes & QR, face detection), NaturalLanguage (language ID, named entities, sentiment, embeddings), SoundAnalysis (303 everyday sounds), a runner for **your own Core ML models**, and **on-device Create ML training** of text classifiers. `SystemToolRegistry` reports which built-in tools run on each device. See [On-device ML tools](#on-device-ml-tools).
- **`tonamox` CLI & binaries** — A headless integration harness (`tonamox providers | tools | ask | ocr | ml | models | receipt | bench | imagegen | serve`) plus build scripts for a release CLI and a drag-to-Applications `.dmg`. See [CLI & Binaries](#cli--binaries).
- **Will this Hugging Face model run here?** — `ModelCompatibilityChecker` reads a repo's config and GGUF/safetensors headers and reports, for a device preset, whether Tonamox's pinned runtimes (mlx-swift-lm 3.31.3, llama.cpp b13580) can load it, why not, and its `models.json` entry. Also `tonamox models search|check|devices` and the Model Finder example app.
- **Multilingual dense RAG (opt-in)** — `AutoEmbeddingProvider(embeddingModelAt:)` swaps TF-IDF for multilingual-e5-small via Core ML; the index re-embeds itself when the provider changes.
- **On-device image generation** — `CoreMLDiffusionEngine` (TonamoxImageGen) runs Core ML Stable Diffusion 2.1 base on iPhone and Mac after a one-time ~1.07 GB download, or a Core ML SD 1.x/2.x folder from Hugging Face that `CoreMLDiffusionInspector` judges runnable; FLUX + LoRA via mflux on macOS. See [Image Generation](#image-generation).
- **Stops when an iOS app backgrounds** — running MLX, llama.cpp and Core ML generations are cancelled and throw `GenerationInterrupted` with the text so far; an opt-in `DeviceConditions` guard stops on critical heat. See [Background Lifecycle](#background-lifecycle-ios).
- **Constrained and structured output** — a GGUF loaded in full takes `constraint: .json` or a GBNF grammar; `TonamoxSession` constrains decoding on a GGUF loaded in full with a grammar built from a profile's `OutputSchema` (profiles without tools) and still validates and repairs, re-prompting with the violations; MLX and layer-streaming validate and repair only. See [Structured output](docs/api/core.md#structured-output).
- **Reasoning control** — `ReasoningOptions` turns a model's thinking on or off, sets its effort and caps its reasoning tokens, where the model's chat template allows it. See [Reasoning control](docs/api/core.md#reasoning-control).
- **Local server** — `TonamoxServer` serves an on-device model through an OpenAI-compatible API on 127.0.0.1, or on one network you choose (unencrypted), with API keys and an optional browser chat page. On iOS it runs only in the foreground. See [Local server](docs/guide/server.md).
- **Web search for agents and chat (opt-in)** — `BraveWebSearchSource` uses your own Brave Search API key and asks before searching; tested with stubbed requests only. See [Web Search (Brave)](docs/guide/web-search.md).
- **Conversion and fine-tuning scripts** — a first cut under `scripts/convert/` and `scripts/finetune/`, not yet run end to end on a real model. See [Fine-tuning](docs/guide/finetuning.md).
- **Model downloads** — `ModelDownloads` fetches GGUF (single files or complete splits, `…-00001-of-00002.gguf`) and MLX models without loading them, resumes `.partial` files across relaunches (restarting when the file's ETag changes), sends the Keychain Hugging Face token and checks free space; `DownloadRecords` keeps them across launches. An iOS app can opt into background transfers (not verified on a device). See [Downloading without loading](docs/guide/models.md#downloading-without-loading).

---

## Screenshots

The [example apps](#demo-app-dmg) in the iPhone Simulator, before any model is downloaded. "Remote" is Tonamox Remote
(scheme `TonamoxTerminal`). What the screens say about fit and context is not measured on an iPhone.

<table>
  <tr>
    <td align="center"><img src="docs/media/screenshots/remote-chat.png" alt="Tonamox Remote chat in English with no model on the iPhone: the title shows Echo, the debug build's test engine, the status says Waiting for Mac, and a hint points to Explore Models" width="170"><br>Remote: chat</td>
    <td align="center"><img src="docs/media/screenshots/remote-model-explorer.png" alt="Explore Models screen with category filters and recommended GGUF models, each with size, version, licence, capability tags and a View and Download button" width="170"><br>Remote: Explore Models</td>
    <td align="center"><img src="docs/media/screenshots/remote-model-details.png" alt="Model Details sheet for Qwen3.5 4B: format and engine, version and precision, file size, whether it fits on this iPhone, licence and capabilities" width="170"><br>Remote: Model Details</td>
    <td align="center"><img src="docs/media/screenshots/remote-capability-tests.png" alt="Capability Tests screen before a run: level picker set to Level 2 Terminal with 19 tests, Run Order, Copy Questions and a temperature slider at 0.2" width="170"><br>Remote: Capability Tests</td>
  </tr>
  <tr>
    <td align="center"><img src="docs/media/screenshots/remote-web-server.png" alt="Web Server settings with the default port 47830, switches for the web page, output intake and scripts, a keep-screen-on switch, and no API keys stored" width="170"><br>Remote: Web Server</td>
    <td align="center"><img src="docs/media/screenshots/remote-chat-es.png" alt="Tonamox Remote chat in Spanish with no model on the iPhone and a hint pointing to Explorar modelos" width="170"><br>Remote: chat in Spanish</td>
    <td align="center"><img src="docs/media/screenshots/remote-model-explorer-es.png" alt="Explore Models screen in Spanish (Explorar modelos) with category filters and recommended GGUF models" width="170"><br>Remote: Explore Models in Spanish</td>
    <td align="center"><img src="docs/media/screenshots/remote-chat-dark.png" alt="Tonamox Remote chat in dark mode with no model on the iPhone" width="170"><br>Remote: dark mode</td>
  </tr>
  <tr>
    <td align="center"><img src="docs/media/screenshots/chat-start.png" alt="TonamoxChat start screen with no chat model, offering Browse the catalog and Find on Hugging Face" width="170"><br>TonamoxChat</td>
    <td align="center"><img src="docs/media/screenshots/image-start.png" alt="TonamoxImage screen with the On device and Apple segments and a Stable Diffusion model that is not downloaded; a notice says it can't produce images in the Simulator" width="170"><br>TonamoxImage</td>
    <td align="center"><img src="docs/media/screenshots/library-start.png" alt="TonamoxLibrary Documents screen listing the two models to download, for answering questions and for reading text in images; a notice says MLX models can't run in the Simulator" width="170"><br>TonamoxLibrary</td>
    <td align="center"><img src="docs/media/screenshots/example-on-device-ml.png" alt="TonamoxExample's On-device ML screen listing Apple Vision tools: OCR and document reader available, image classification, barcode reader and face detection marked as unavailable in the Simulator" width="170"><br>TonamoxExample: ML tab</td>
  </tr>
</table>

---

## Requirements

- **iOS 18+** / **macOS 15+** / **visionOS 2+**
- **Xcode 16.3+** (Swift 6.1: LocalLLMClient 0.5.0 and mlx-swift-lm 3.31.3 declare tools-version 6.1); **Xcode 27** (iOS 27 / macOS 27 SDK) to build `TonamoxAppleIntelligence` and `TonamoxAgents`, which import FoundationModels and require iOS 27 / macOS 27 / visionOS 27 at run time; **Xcode 26.4+** (26.4 SDKs) to build `TonamoxImageGen` and the `tonamox` CLI, which use `ImagePlaygroundOptions`
- **Swift 6.1+** (C++ interoperability mode enabled — required by llama.cpp)
- **GGUF models on iPhone and iPad: A13 chip or later, or M1 or later on iPad.** iPhone XS, XS Max and XR (A12) and the iPads with an A10, A12, A12X or A12Z lack the ARM dot-product instruction that this branch's iOS build of llama.cpp uses, so a GGUF is refused there before it is downloaded (not tried on such a device). MLX models, remote models and, where the system offers it, Apple Intelligence do not need the instruction
- `Increased Memory Limit` **and** `Extended Virtual Addressing` entitlements (both required for models > 500 MB — the second one is what lets iOS map a large model file into memory)

> **Note:** The C++ interoperability requirement means all targets that import `TonamoxCore`, or a module built on it, must enable `.interoperabilityMode(.Cxx)` in their `Package.swift` `swiftSettings`. In an Xcode app target, set the build setting `SWIFT_OBJC_INTEROP_MODE = objcxx` (as `Examples/ModelFinder/project.yml` does).

---

## Installation

> **This branch cannot be installed yet.** Its `Package.swift` depends on `../LocalLLMClient-tonamox`, a local fork of
> LocalLLMClient that has not been published. Two things follow:
>
> - **A fresh clone does not build.** `swift build`, `swift test` and the example apps need that folder next to the
>   checkout. It is LocalLLMClient 0.5.0 (`edc39ef`) rebuilt on llama.cpp b13580 with a locally built xcframework. This
>   repository does not hold its sources; the patches in [contrib/localllmclient](contrib/localllmclient/README.md) are
>   separate proposals for upstream and do not replace it.
> - **It cannot be a package dependency.** SwiftPM refuses a package fetched by URL that depends on a local package,
>   with a commit rule and with a branch rule.
>
> `development` at `dffb18c` still declares the upstream LocalLLMClient 0.5.0 (llama.cpp b8851), so the steps below are
> for that commit, or for a later one once the fork is published. Its model catalog and APIs are older than the ones
> described here. The terminal bridge (`Sources/TonamoxExample/TerminalBridge`) is a separate package with no
> dependencies, and it builds without the fork.

Add via Swift Package Manager (in Xcode's **Add Package** dialog, choose a commit rule, not a version rule):

```
https://github.com/iOSDevC/Tonamox
```

Or in `Package.swift`, pinned to a commit on `development`:

```swift
// swift-tools-version: 6.0
.package(url: "https://github.com/iOSDevC/Tonamox", revision: "<commit SHA from development>")
```

> A version requirement (`from:` / `exact:`) cannot resolve. That commit depends on LocalLLMClient by
> `revision:` (its `unsafeFlags` rule out a version pin), and SwiftPM rejects a version-pinned package
> whose dependencies are pinned by revision or branch. `branch: "development"` moves under you, and stops resolving
> if this branch's manifest reaches it before the fork is published.

If your package imports `TonamoxCore`, add the C++ interop setting:

```swift
.target(
    name: "MyTarget",
    dependencies: [.product(name: "TonamoxCore", package: "Tonamox")],
    swiftSettings: [.interoperabilityMode(.Cxx)]
)
```

### Dependencies

| Dependency | Purpose |
|-----------|---------|
| [mlx-swift-lm](https://github.com/ml-explore/mlx-swift-lm) | MLX GPU inference for `.mlx` models |
| [mlx-swift](https://github.com/ml-explore/mlx-swift) | MLX arrays and Metal kernels under mlx-swift-lm (`0.31.3..<0.31.5`: 0.31.5 does not build for iOS, 0.31.6 is in an open pre-`main()` hang report on iOS 27) |
| [LocalLLMClient](https://github.com/tattn/LocalLLMClient) | Swift wrapper for llama.cpp — GGUF inference + Metal kernels. This branch uses an unpublished fork of 0.5.0 on llama.cpp b13580 ([Installation](#installation)) |
| [swift-transformers](https://github.com/huggingface/swift-transformers) | `Tokenizers` — tokenization for MLX models |
| [swift-jinja](https://github.com/huggingface/swift-jinja) | `Jinja` — renders each GGUF's chat template so turns carry real roles (from 2.3.5; LocalLLMClient already resolves it) |
| [ml-stable-diffusion](https://github.com/apple/ml-stable-diffusion) | `StableDiffusion` — Core ML text-to-image for `TonamoxImageGen` (pinned `exact: "1.1.1"`: upstream `main` requires swift-transformers 0.1.8; not linked on visionOS) |

`TonamoxCore` and `TonamoxImageGen` ship `PrivacyInfo.xcprivacy` manifests (no tracking, no collected data, and the required-reason APIs they use); see [Privacy manifests](docs/guide/installation.md#privacy-manifests) for what your app still declares.

### Modules

| Module | Contents |
|--------|----------|
| `TonamoxCore` | Core inference, dual-backend engine, models, conversation persistence, hybrid escalation, on-device ML tools, Hugging Face compatibility checker, model downloads, structured output (`TonamoxSession`) |
| `TonamoxUI` | SwiftUI views and ViewModels for drop-in UI |
| `TonamoxVoice` | Turn-based voice (on-device STT + TTS), 100% local |
| `TonamoxDocs` | RAG document library — PDF, DOCX, text, images · TF-IDF or multilingual-e5-small embeddings |
| `TonamoxAppleIntelligence` | Apple FoundationModels agents, tools & structured output (iOS 27 / macOS 27 / visionOS 27) |
| `TonamoxAgents` | Reusable multi-agent orchestration (`AgentCrew`) with hybrid escalation of its Architect step |
| `TonamoxImageGen` | Text-to-image: Core ML Stable Diffusion on device (iOS + macOS), built in or inspected and adopted from Hugging Face; FLUX + LoRA via mflux (macOS) |
| `TonamoxServer` | OpenAI-compatible local HTTP server for an on-device model, with an optional browser chat page |

---

## Backend Architecture

`BackendRouter` automatically selects the best engine based on model format and device hardware:

```
model.format == .mlx                      →  MLXBackend             (Apple Silicon GPU; not the Simulator)
model.format == .gguf + fits in memory    →  LlamaCppBackend        (full Metal offload, macOS or iOS)
model.format == .gguf + streamingRequired →  LayerStreamingBackend  (mmap; macOS only, refused elsewhere)
```

On an iPhone or iPad with a chip before the A13, `ModelManager.load` refuses every GGUF with `UnsupportedGGUFChipError`:
the iOS build of llama.cpp uses ARM's dot-product instruction. MLX and remote models do not need it. The refusal has not
been tried on such a device.

| Backend | Platform | Model Size | Peak RAM | Tokens/sec |
|---------|----------|-----------|---------|------------|
| MLX | iOS + macOS | 0.8B–4B in the catalog (≤4B on most iPhones) | ~1 – 20 GB | 20–45 (≤4B) |
| llama.cpp (standard) | iOS + macOS, when the model fits | 230M–30B in the catalog (any GGUF up to 70B) | ~1 – 40 GB | 8–20 (Mac) |
| Layer-streaming | macOS, when it does not fit | 7B–14B | ~1 GB for a 7B–8B (estimate, iOS context) | Not measured on a Mac |

The backends differ in what they honour:

| | MLX | GGUF (llama.cpp) |
|---|---|---|
| Tools (`ModelManager.load(_:tools:)`, `TonamoxProfile.tools`) | Text models run the tool-calling loop (`toolLoop.maxToolRounds` rounds per turn, default 1); vision and document models throw `ModelConfigurationError.toolsUnsupported(.mlx)` before loading | Runs the tool-calling loop (`toolLoop.maxToolRounds` rounds per turn, default 1) |
| `temperature` / `topP` | Fixed per instance; each setting loads the model again | Fixed per instance; the instances `ModelManager` returns for a model share one load |
| `constraint:` (JSON / GBNF) | Throws `GenerationConstraintError.unsupportedBackend` | Enforced when loaded in full; layer-streaming throws |
| Images | Vision models | Ignored (text only) |

You can inspect which backend a model will use:

```swift
import TonamoxCore

let backend = BackendRouter.recommendedBackend(for: .qwen35_4b_gguf)
// → .llamaCpp       when the whole file fits the device budget
// → .layerStreaming when only streaming fits (macOS only)
// → still .llamaCpp when not even streaming fits: recommendedBackend never reports a refusal.
//   Check HardwareAnalyzer.assess(.qwen35_4b_gguf).fitLevel.on(.current).isRunnable
//   (ModelManager.load throws TonamoxError.modelTooLarge when it is false for memory)
```

---

## Hybrid Inference (local + remote)

Tonamox is **local-first**: everything runs on-device by default. `Tonamox.stream()` and
`chat()` run on-device models only; `HybridEscalator` is the remote path. It sends a request to
your own `llama-server`/Ollama box or a cloud model (Anthropic / OpenAI), selected **per request**,
and streams the answer through an `onToken` callback. When a task exceeds the local model it
**escalates**, but only after **shrinking the payload** so the remote (often paid) call sends far
fewer tokens. The policy path is **opt-in and consent-gated**: `routeAndEscalate` returns `nil`
when the request stays local (policy off, no target, a missing key) and throws when consent is
declined or the call fails. In every one of those cases your code keeps the local answer.

### Token savings — the headline feature

Spending as few remote tokens as possible is the whole point. Four mechanisms **stack**:

| Mechanism | What it does | Effect |
|---|---|---|
| **Local-first routing** | Answer on-device whenever the local model suffices | Remote tokens: **0** |
| **Selective-context compression** | Keep only the sentences relevant to the question, within a budget derived from the remote's context window | **Fewer** input tokens when the context exceeds the budget (input-dependent; a context that fits is sent unchanged) |
| **Response cache** | Identical escalations in the same app session replay the prior answer (in-memory, cleared on relaunch) | Repeat calls: **$0** |
| **PII redaction** | Strip secrets before sending: `routeAndEscalate` per `EscalationPolicy.piiRedaction` (cloud targets by default), `escalate(…)` with `redactPII: true` | Safer payload |

`HybridEscalator.Result` carries `compression` (`originalTokens`, `compressedTokens`, `factor`) and
`usage`, and `CostLedger.shared.records` keeps each call's `costUSD` (`nil` when its price is
unknown; `sessionCostUSD` sums the priced calls and `unpricedRecordCount` counts the others), so
your UI can show a receipt per escalation. The Example app's Hybrid tab shows one and lists each
call's cost in its escalation history, marking unknown costs "unpriced".

### Mixed integration at a glance

1. **Local GGUF** answers by default — **0 remote tokens**.
2. The **router** decides local-vs-remote per request (size overflow, local uncertainty, sensitive domain, policy, cost cap).
3. On escalation: **redact → compress → consent** (every cloud request; your LAN box too under `.askEachTime`), then call the chosen remote — *your own* `llama-server`/Ollama first, cloud (BYOK) second. `routeAndEscalate` redacts per `EscalationPolicy.piiRedaction` (cloud targets by default), shows the gate the exact payload, and sends it unchanged.
4. The remote streams back through `HybridEscalator`'s `onToken` callback (cumulative text). If `routeAndEscalate` returns `nil` or throws, keep the local answer: the `nil` check and the `catch` are your code's.

### Detect local providers

```swift
import TonamoxCore

// Probe a running Ollama (:11434), llama.cpp llama-server (:8080/v1) and Magnitude (:10100/inference/v1) concurrently.
let providers = await Tonamox.detectLocalProviders()   // never throws
for p in providers where p.isAvailable {
    print(p.kind, p.version ?? "", p.models.map(\.name))
}
```

> On iOS, reaching a llama-server or Ollama box elsewhere on your LAN shows the Local Network permission prompt.
> Add `NSLocalNetworkUsageDescription` to your Info.plist, as the Example app does ("Connects to a model server on
> your local network, such as Ollama or llama-server on your Mac."). The default endpoints are loopback and do not
> need it.

> Magnitude is a separate app: its update check sends hardware information, and `magnitude server setup` installs a
> self-updating background service. Only the local one is probed; a Magnitude on another machine needs its Network
> access on and `OpenAICompatibleProvider(id:displayName:baseURL:apiKey:)` with its key.

### Escalate a request

```swift
// Discover the best local "bigger model" and send a compressed request to it.
if let target = await HybridEscalator.bestLocalTarget() {
    let result = try await HybridEscalator().escalate(
        to: target,
        systemPrompt: "Answer concisely.",
        context: longContext,          // compressed to the remote's budget
        question: userQuestion,
        redactPII: !target.isLocalNetwork) { partial in
            // cumulative streamed text
        }
    print(result.answer)
    print("sent \(result.compression.compressedTokens) of \(result.compression.originalTokens) tokens",
          "· \(result.usage?.totalTokens ?? 0) remote tokens",
          result.fromCache ? "· (cached)" : "")
}
```

### Auto-routing & policy

An `EscalationPolicy` (per-profile, default `.off`) plus a pure `EscalationRouter`
decide **local vs remote** (rules R1–R7: consent gate, target availability,
reachability, size overflow, local uncertainty + sensitive-domain bias, cost cap).
Cloud escalations ask your `ConsentGate` **on every request**; under `.autoWithConsentMemory`,
your own LAN box escalates without asking. Remembering consent per conversation is up to your
`ConsentGate`. Without `localAnswer`, only size overflow can trigger an escalation.

```swift
let escalator = HybridEscalator()
let result = try await escalator.routeAndEscalate(
    policy: profile.escalation,        // .off, or EscalationPolicy(mode: .askEachTime / .autoWithConsentMemory, allowCloud: true)
    context: history, question: prompt,
    domain: .security,                 // with localAnswer, short answers in security/medicine escalate more readily
    localAnswer: localDraft,           // the local model's draft; enables R5/R6
    consent: myConsentGate)            // your ConsentGate; offer.payload is the exact request to approve
// result == nil → the router kept the request local; keep localDraft
```

### Agent orchestration (Architect-step escalation)

`AgentCrew` (in `TonamoxAgents`) runs Extractor → Reviewer → Architect → Reporter on-device and
escalates only the **Architect** step: when its local draft looks weak (the router's
low-confidence trigger), `HybridEscalator.routeAndEscalate(localAnswer:)` sends it to a bigger
model, reusing the same compression, consent, and cost machinery. Fail-closed: any error or a
*stay-local* decision keeps the local draft.

### What's included

| Area | Type(s) |
|---|---|
| Discovery | `LocalProviderDetector`, `LocalProviderStatus`, `LocalProviderModel` |
| Providers | `RemoteLLMProvider`, `OpenAICompatibleProvider` (llama-server / Ollama / Magnitude / OpenAI / Gemini), `AnthropicProvider` |
| Transport (internal) | SSE parsing (inside the providers' `stream(_:)`) and a remote `InferenceBackend` used by `HybridEscalator.escalate(to:…)` |
| Routing | `EscalationRouter` (R1–R7), `EscalationPolicy`, `RoutingDecision`, `AskTargetResolver` (one target for a one-shot ask) |
| Compression | `ContextCompressor` + pluggable `SelfInfoScorer` (default `HeuristicScorer`) |
| Privacy & cost | `ConsentGate`, `KeychainStore` (BYOK, this-device-only), `PIIRedactor`, `CostLedger`, `ResponseCache`, `NetworkMonitor` |

> **GitHub Models is retired.** GitHub shut down GitHub Models on 2026-07-30.
> `OpenAICompatibleProvider.gitHubModels(apiKey:)` is now `unavailable` (a compile error naming the
> replacements), `HybridEscalator.cloudTargets` no longer reads the `cloud.github-models` Keychain
> key, and `tonamox ask` uses your own llama-server/Ollama/Magnitude, or an Anthropic/OpenAI key when you
> name that provider.

**Privacy & cost:** cloud API keys live only in the Keychain (never in source, files,
or logs). `ConsentGate` receives the target, the projected cost (`nil` when the model is unpriced)
and the exact payload (`EscalationOffer.payload`: system prompt, user message, `maxTokens` and
redaction count), which is what approval sends; your app presents it: the Example app ships a sheet,
and the library's only built-in gate, `DenyingConsentGate`, declines everything. `routeAndEscalate`
calls `requestConsent(target:preview:offer:)`, whose `EscalationOffer` adds the router's reason, the
session's spend and the cap; its default implementation declines an offer over the cap and passes any
other to `requestConsent(target:preview:projectedCostUSD:)`. `PIIRedactor`
strips obvious secrets from the context and the question: on `routeAndEscalate` per
`EscalationPolicy.piiRedaction` (cloud targets by default), on `escalate(to:)` when you pass
`redactPII: true`; `CostLedger` records per-escalation token
usage and cost; `ResponseCache` avoids paying twice for identical requests within one app session.

Prices live on the ledger your `HybridEscalator` uses (`CostLedger.shared` by default). Add the
models you use, in USD per 1M tokens:

```swift
let ledger = CostLedger.shared
// One model of a provider…
ledger.setPrice(TokenPrice(inputUSDPerMillion: 1, outputUSDPerMillion: 4),
                provider: "cloud.openai", model: "my-openai-model")
// …or every model of a custom provider (its RemoteLLMProvider.id). Passing nil removes a price.
ledger.setPrice(TokenPrice(inputUSDPerMillion: 0.5, outputUSDPerMillion: 1.5), provider: "my-gateway")
ledger.startNewSession()   // the cap and sessionCostUSD restart; records keeps the history
```

> **Limitations.**
> - Redaction is pattern-based (emails and common key and token formats) and skips the system
>   prompt, which is always sent verbatim.
> - Built-in prices cover only the two default cloud models: `claude-sonnet-5-5` on `cloud.anthropic`
>   ($2 in / $10 out per 1M tokens) and `gpt-4o` on `cloud.openai` ($2.50 / $10), approximate list
>   prices. Any other cloud model, including a custom `OpenAICompatibleProvider`, is unpriced until
>   you call `setPrice(_:provider:model:)`: its calls record `costUSD == nil`, not $0, and the router
>   offers such an escalation with the reason `.costUnknown` instead of checking it against the cap.
>   A cloud response without both token counts is also recorded as `nil`, and so is a cloud call that
>   fails after streaming text without reporting usage. Local-network targets are always $0.
> - The cost cap applies when the request's projected cost is above $0 (a LAN target never trips it):
>   if the session's priced spend (`sessionCostUSD`) plus that projection exceeds
>   `costCapUSDPerSession`, the router offers with `.costCapped`, the default
>   `requestConsent(target:preview:offer:)` declines, and `routeAndEscalate` throws
>   `TonamoxError.escalationDeclined`. Only a gate that implements that method can let the user go over.
>   Unpriced calls add nothing to `sessionCostUSD`, so while `unpricedRecordCount` is above zero a
>   priced request under the cap is offered as `.costUnknown`. `escalate(to:)` checks no cap.

> **Deferred — true self-information compression.** The current scorer is heuristic
> (relevance + recency). A real Selective-Context scorer needs per-token logprobs from
> the local model, but `LocalLLMClient`'s `llama_context` is `package`-private, so it
> can't be reused. A `LlamaCppSelfInfoScorer` would load its own `llama_context` via the
> C API (`llama.h` is available) and run a windowed prefill (à la `perplexity.cpp`) — it
> drops in behind `SelfInfoScorer` without touching callers. Not yet shipped (doubles
> model memory + heavy iOS-side C interop).

See the [Hybrid guide](docs/guide/hybrid.md).

---

## Image Generation

**On device (iPhone and Mac).** `CoreMLDiffusionEngine` runs Apple's Core ML Stable Diffusion 2.1 base
(6-bit, 512×512) in process. The model is a one-time ~1.07 GB download from Hugging Face with no account;
prompts and images never leave the device. Speed on A19 is not measured yet (Apple measured 7.9 s for 20 steps
on an iPhone 14 Pro Max), and the first run on a device spends minutes preparing the model for the Neural Engine.
In the Simulator `generate` throws `.simulatorUnsupported`; test on a device.

```swift
import TonamoxImageGen

let model = CoreMLDiffusionModel.stableDiffusion21Base
if !model.isDownloaded { try await model.download { _, _ in } }   // ~1.07 GB, resumable

let engine = CoreMLDiffusionEngine()                    // Neural Engine, automatic memory mode
let output = try await engine.generate(DiffusionRequest(prompt: "a lighthouse at dusk", steps: 20))
output.images.first?.fileURL                            // PNG on disk
output.seed                                             // reuse it to reproduce the image
```

Other Core ML Stable Diffusion 1.x/2.x folders on Hugging Face can be searched, judged for the device from their
Unet's `metadata.json` and adopted with `CoreMLDiffusionInspector` and `CoreMLDiffusionModel(variant:)`; SDXL is
not supported yet. See [Other models from Hugging Face](docs/guide/imagegen.md#other-models-from-hugging-face).

The preset has no safety checker and carries the CreativeML Open RAIL++-M license's use restrictions. Apple's
Image Playground sheet is the other option on iPhone; from iOS 27 Apple runs it on its servers, so
`ImagePlaygroundPolicy` lists the styles that exclude ChatGPT and the Example asks before every use.

**FLUX + LoRA (macOS).** `MFluxEngine` generates images with **FLUX** and folds in `lora.safetensors` adapters.
It drives [mflux](https://github.com/filipstrand/mflux) (FLUX on Apple MLX) as a subprocess — so it is **macOS
only** (a Swift package can't embed the Python runtime FLUX needs) and needs mflux installed:

```bash
uv tool install mflux      # one-time; the Example app has a button that runs this for you
```

> **Two real prerequisites** (the Example surfaces both):
> 1. **mflux installed** — the assisted-install button, or the command above.
> 2. **A downloadable model** — the plain `schnell`/`dev` aliases resolve to black-forest-labs'
>    **gated** HuggingFace repos (need a login + accepted license). Point `--model` at an **ungated
>    pre-quantized** repo to skip auth entirely, e.g. `dhairyashil/FLUX.1-schnell-mflux-4bit`.

```swift
import TonamoxImageGen

let engine = MFluxEngine()                       // isAvailable == false off macOS / if mflux is missing
let result = try await engine.generate(ImageGenRequest(
    prompt: "a red fox in snow, cinematic",
    model: "dhairyashil/FLUX.1-schnell-mflux-4bit",  // ungated, pre-quantized → no HF login
    baseModel: "schnell",                            // architecture for custom repos
    steps: 4,
    loras: [LoRA(url: loraURL, scale: 0.9)]          // your lora.safetensors + weight
))
result.image      // PlatformImage (NSImage)
result.fileURL    // the PNG on disk
```

CLI:

```bash
tonamox imagegen "a red fox in snow" \
  --model dhairyashil/FLUX.1-schnell-mflux-4bit --base-model schnell \
  --lora /path/to/style.safetensors --lora-scale 0.9 --steps 4
```

### Find a model that fits your machine

Search HuggingFace and filter by what this device can actually run — the Example's Image tab has
**Search HuggingFace…** with an *"Only what runs"* toggle, plus gated/kind badges:

```swift
let hits = try await HuggingFaceSearch.search("flux schnell mflux")
let report = await ModelCompatibilityChecker().check(hits[0].id, on: .thisDevice())
print(report.status.label, report.headline)  // e.g. "Runs, with caveats — mflux support not verified"
```

Fit is judged by **kind**, not raw size: an `.llm` peaks ≈1.15× its weights and can layer-stream, a
`.diffusion` model peaks **≈2.2×** (text encoder + VAE + activations) and cannot. That multiplier is
measured — so a 6.8 GB FLUX reads *too large* with 13 GB free, *good* with ~20 GB and *excellent* from
~25 GB, instead of a naive "it's only 6.8 GB, it fits."

**Measured** on an M1 Pro (32 GB), schnell 4-bit, 1024×1024, 4 steps: **peak memory footprint ≈ 20 GB**
(the *runtime* peak — not the ~9 GB on-disk size), **~25 s/step ≈ 100 s** of diffusion (≈2–3 min/image
with model load). It fits a 32 GB Mac but runs best **exclusively** (it presses the ~21.5 GB Metal wired
limit) — don't co-load an LLM. FLUX does **not** run on iPhone (far too large; use `CoreMLDiffusionEngine`);
the mflux subprocess is also blocked by the macOS **App Sandbox**, so it serves the
`tonamox` CLI and non-sandboxed apps (like the Example), not App-Store-sandboxed apps.

See the [Image generation guide](docs/guide/imagegen.md).

---

## On-device ML tools

Not everything needs an LLM. `TonamoxCore` wraps Apple's machine-learning frameworks as typed tools
that run on-device with no extra package dependencies. The analysis tools use models that ship
with the OS, so they need no download and work offline; BERT transfer learning may first download
OS embedding assets for the text's script.

| Category | Tools |
|---|---|
| Vision | `VisionOCRTool` (text, or lines with boxes), `VisionDocumentTool` (paragraphs, tables, amounts and dates; iOS 26 / macOS 26), `VisionImageClassificationTool`, `VisionBarcodeTool` (QR + 23 other symbologies), `VisionFaceDetectionTool` (detection only) |
| Language | `NLLanguageIdentificationTool`, `NLEntityRecognitionTool`, `NLSentimentTool`, `NLEmbeddingTool` |
| Audio | `SoundClassificationTool` (303 everyday sounds in an audio file) |
| Custom models | `CoreMLModelTool` (describe and run your own Core ML models), `TextClassifierTool` (Create ML text classifiers), `CoreMLTextEmbeddingTool` (sentence embeddings from a Core ML bundle such as multilingual-e5-small) |
| Training | `TextClassifierTrainer` (train a text classifier on-device with Create ML) |

```swift
import Foundation
import TonamoxCore

// Read a QR code and the text around it.
let reader = VisionBarcodeTool()
guard await reader.availability().isAvailable else { return }   // false in the Simulator
let scan = try Data(contentsOf: URL(fileURLWithPath: "/path/to/ticket.png"))
let codes = try reader.detectBarcodes(inImageData: scan)
let lines = try VisionOCRTool().recognizeLines(inImageData: scan)
print(codes.compactMap(\.payload), lines.map(\.text))

// Train an expense classifier on-device, then use it.
let report = try await TextClassifierTrainer().train(
    csvAt: URL(fileURLWithPath: "/path/to/expenses.csv"),
    writingModelTo: URL.documentsDirectory.appending(path: "Expenses.mlmodel"),
    algorithm: .transferLearning(.bertEmbedding))
let category = try await TextClassifierTool(modelAt: report.modelURL).classify("Taxi to the airport").label
```

Every tool reports `availability()`; check it before calling, since the execution methods do not.
For example, Vision classification, barcodes and faces report unavailable in the Simulator, and
Create ML training is unavailable in the iOS / visionOS Simulator.
`SystemToolRegistry.discover()` lists the built-in tools with their availability;
`CoreMLModelTool`, `TextClassifierTool` and `CoreMLTextEmbeddingTool` are created per model file or bundle instead. Try them with `tonamox tools` and `tonamox ml …`, or in the **ML** tab of the
example app. Full guide, with a train → ship → classify walkthrough and a bring-your-own-model
section: [On-device ML tools](docs/guide/ml-tools.md).

---

## CLI & Binaries

Two ways to run and ship these features beyond the source package.

### `tonamox` CLI

A headless integration harness (macOS) that drives the hybrid + native-tool features —
handy as a reference and in CI. Build with `scripts/build-cli.sh` (or
`swift build -c release --product tonamox`); both need the fork described in [Installation](#installation).

```
tonamox providers                      # detect Ollama / llama-server / Magnitude + models
tonamox tools                          # list on-device ML tools by category, with availability
tonamox ask "<prompt>" [--provider auto|local|openai|anthropic|gemini] [--model <id>] [--base-url <url>]
                                    # ask a bigger model: your llama-server/Ollama/Magnitude unless you name a cloud API
tonamox ocr <image>                    # extract text via native Vision OCR
tonamox ml <subcommand> …              # on-device ML: classify-image, barcodes, faces, ocr-lines, document,
                                    # language, entities, sentiment, similarity, sounds,
                                    # coreml-describe, coreml-predict, train-text, classify-text
tonamox imagegen "<prompt>" [--lora <path>] …  # FLUX image generation via mflux (macOS)
tonamox models search|check|devices …  # which Hugging Face models run here, and why not
tonamox receipt extract|eval …         # receipt fields by rule and by a local model, scored (macOS 26)
tonamox bench --gguf <path> --server llama-server …  # which engine runs a model fastest on this Mac
tonamox serve --model <id|path.gguf> [--port N] [--browser]  # OpenAI-compatible API on 127.0.0.1
```

`ask` sends to a running llama-server, else Ollama, else Magnitude, and never picks a cloud API on its own.
`--provider openai` / `--provider anthropic` use `OPENAI_API_KEY` / `ANTHROPIC_API_KEY` (else the
Keychain accounts `cloud.openai` / `cloud.anthropic`); `--provider gemini` uses `GOOGLE_API_KEY`, else
`GEMINI_API_KEY`, else `cloud.gemini`; `--base-url <url> --model <id>` targets any
other OpenAI-compatible server, with an optional `AURA_API_KEY`. All flags:
[CLI guide](docs/guide/cli.md).

`tonamox-mcp --root <folder>` (build with `swift build -c release --product tonamox-mcp`) is a stdio MCP server
that gives Claude Code, Codex and OpenCode on-device OCR, document reading, text similarity and an offline GGUF
check over the files in one folder. The text it returns goes to the agent's model, usually a cloud service; see the
[MCP server guide](docs/guide/mcp.md).

### Demo app (`.dmg`)

`scripts/build-app.sh` builds `TonamoxExample.app` and packages it into
`build/TonamoxExample.dmg` with a drag-to-**Applications** alias. The app is
development-signed (runs on this Mac); to distribute it, re-sign with a Developer ID
identity and notarize (`xcrun notarytool submit … && xcrun stapler staple …`).
Requires macOS 26.2; the Agents tab (AgentCrew) needs macOS 27. It needs the fork too, and the example project refers
to this package as `../../../AuraLocal`, so the checkout folder must be named `AuraLocal`.

TonamoxExample also runs on iPhone (iOS 18.6+); the Agents tab is Mac-only (macOS 27). Each section gets its own models:
**Chat** (text, images and documents in one conversation, with Text, Vision, OCR and Tools badges per model)
downloads from the catalog or searches Hugging Face for chat models that run on the phone, **Voice** uses the
downloaded text models, **Library** asks before downloading the two models it answers and reads images with, and
**Models** (under More) lists what is on disk with its size and Delete. Chat's model sheet also opens **Compare
engines**, which times the downloaded models and any local llama-server, Ollama or Magnitude on the same prompts
(`EngineBenchmark`). See
[The example apps](docs/guide/models.md#the-example-apps). **Image** generates images on the phone with Core ML
Stable Diffusion after a one-time ~1.07 GB download, and offers Apple's Image Playground, asking before each use
from iOS 27, when it runs on Apple's servers. On the Mac, an **iPhones** tab links an iPhone running Tonamox Remote over
USB and checks the model it serves (not run on a device yet).

Next to TonamoxExample, the same Xcode project (`Sources/TonamoxExample/TonamoxExample.xcodeproj`) holds four smaller
apps built from the Example's feature folders. Each app has its own shared scheme:

| Scheme | Bundle ID | Platforms | What it is |
|--------|-----------|-----------|------------|
| `TonamoxExample` | `io.iosdevc.AuraExample` | iOS, macOS | every tab above, plus Hybrid, ML and Licencias |
| `TonamoxChat` | `io.iosdevc.TonamoxChat` | iOS, macOS | Chat and Voice (+ Settings and Licencias on iOS) |
| `TonamoxImage` | `io.iosdevc.TonamoxImage` | iOS, macOS | Image (+ Settings and Licencias on iOS) |
| `TonamoxLibrary` | `io.iosdevc.TonamoxLibrary` | iOS, macOS | Library, `DocsTab` (+ Settings and Licencias on iOS) |
| `TonamoxTerminal` | `io.iosdevc.Tonamox.Remote` | iOS only | **Tonamox Remote**: a chat that proposes shell commands and sends the ones you choose to a computer (see below) |

**Tonamox Remote** is in English and Spanish. It follows the device language and uses Spanish for any other; the prompts
sent to the model and the test questions stay in Spanish.

- **Who answers:** a model on disk (GGUF or MLX) or Apple Intelligence. A cloud provider (14 presets, among them Claude,
  OpenAI and Gemini) or your own OpenAI-compatible server answers only when you pick it, and you approve each message.
- **How a command reaches the computer**, never with Enter:
  - A paired Mac helper types it into a GNU `screen` session.
  - The iPhone types it as a Bluetooth keyboard into whichever window has focus. This is verified on hardware only for
    one probe line on macOS Español - ISO and one test line on macOS U.S.
  - You copy it and paste it on the Mac through Universal Clipboard, optionally wrapped to save its output to a private
    file. **Paste Computer Output** brings that output to the model as sanitised, capped, delimited data. Clipboard and
    capture are unverified on hardware.
- **Models:** tap the chat title to open **Select a Model**. It lists the downloaded models. **Explore Models**
  shows those recommended for this iPhone and the Hugging Face search, and imports a local `.gguf`, split files
  included. Downloads start only on a tap, can continue in the background and show a Live Activity.
- **Chat:** **Thinking** and effort per model, context size, temperature, one image per message, and web search with your
  own Brave key, which asks before each search.
- **History:** chats are saved on the iPhone as text, in the app's own container and outside backups. A **Temporary
  Conversation** is never written.
- **Capability Tests:** 13 levels, from basic commands to applied reasoning, with saved reports, model comparison and
  PDF, Markdown, CSV and JSON exports. The device's thermal state is shown, and a run pauses when it is critical.
- **Web Server:** serves the selected on-device model over the [local server](docs/guide/server.md#tonamoxterminal) on
  127.0.0.1 or, chosen at each start, on one Wi-Fi, hotspot or cable network without encryption, with browser pairing,
  API keys and opt-in output ingest (unverified on a device).

Many of these were checked only in the simulator; [The example apps](docs/guide/models.md#the-example-apps) and the
[changelog](CHANGELOG.md) say which.

Each app calls `TonamoxSharedStorage.configure(appGroup: "group.io.iosdevc.tonamox")` first. Their iOS builds
carry that App Group, so on one iPhone they share models, records, conversations, the document library and the
keys saved in Settings. The first launch of a build with the group moves the Example's downloaded models into the
group container, so an Example build from a branch without this change no longer sees them on that device. Its
conversations, records and keys stay. The Mac builds carry no App Group and share the user-wide folders, as before.
`scripts/build-app.sh` packages only `TonamoxExample`. See
[Sharing storage between apps](docs/guide/models.md#sharing-storage-between-apps-app-group).

### Model Finder (`Examples/ModelFinder`)

A small iOS 18 / macOS 15 app that searches Hugging Face and shows, per repo, whether Tonamox's pinned
runtimes can run it on a chosen device (this one, iPhone classes, Macs) and why not — with the exact
`models.json` entry for the ones that run, and downloads them. It hosts TonamoxUI's Hugging Face browser
([TonamoxUI](docs/api/ui.md#hugging-face-browser)). See [its README](Examples/ModelFinder/README.md) and
[Finding compatible models](docs/guide/models.md#finding-compatible-models).

The same check from code:

```swift
import TonamoxCore

let report = await ModelCompatibilityChecker().check("mlx-community/Qwen3-4B-4bit", on: .iPhone8GB)
print(report.status.label, "—", report.headline)
for finding in report.blockers { print("blocker:", finding.title) }
if let entry = report.suggestedEntry { print(entry.jsonText()) }   // the models.json entry, when it runs
```

---

## Text Chat

```swift
import TonamoxCore

// MLX small model — one-liner
let reply = try await Tonamox.chat("How much did I spend this week?")

// Reusable instance (loads model once — preferred for multiple calls)
let llm = try await Tonamox.text(.qwen35_2b_slim_text) { progress in
    print(progress) // "Downloading Qwen3.5 2B Slim (Text): 42%"
}
let summary = try await llm.chat("Summarize my expenses")

// Streaming
for try await token in llm.stream("Explain this transaction") {
    print(token, terminator: "")
}

// With system prompt
let answer = try await llm.chat(
    "What is the VAT rate in Mexico?",
    systemPrompt: "You are a personal finance assistant."
)

// Repeatable output: temperature 0 is greedy on MLX and GGUF alike
let extractor = try await Tonamox.text(.qwen35_2b_slim_text, temperature: 0)
```

`temperature` and `topP` (also on `ModelManager.shared.load`) hold for the instance's lifetime; `nil` keeps the
backend default. See [Sampling](docs/guide/backends.md#sampling-temperature-and-top-p).

After a call returns, `llm.lastGenerationStats` holds its token counts and timings (`source` says whether they
are runtime counters, measured, or estimated). On MLX, `llm.lastContextOverflow` reports how many tokens outgrew
the KV window (`maxKVSize`), which MLX drops without an error. See [Generation Stats](docs/api/core.md#generation-stats)
and [MLX KV window](docs/guide/memory.md#mlx-kv-window).

### Using GGUF Large Models

GGUF models are downloaded automatically from HuggingFace on first use. Use `ModelManager` to track progress:

```swift
import TonamoxCore

// Load via ModelManager — handles GGUF download + backend selection automatically
let llm = try await ModelManager.shared.load(.qwen35_4b_gguf)

// Observe download progress (in a SwiftUI view: @ObservedObject var manager = ModelManager.shared)
let manager = ModelManager.shared

switch manager.state(for: .qwen35_4b_gguf) {
case .idle: break                                   // not started
case .downloading(let progress): print(progress)    // human-readable progress text
case .loading: break                                // downloaded, loading into memory
case .ready: break                                  // ready for inference
case .failed(let error): print(error)               // download or load error
}

// Chat — same API regardless of backend
let reply = try await llm.chat("Write a short story about a robot.")

// Streaming — works with all backends
for try await token in llm.stream("Explain quantum computing simply") {
    print(token, terminator: "")
}

// Constrained output: JSON or a GBNF grammar. Only a GGUF loaded in full (LlamaCppBackend);
// MLX, layer-streaming and remote throw.
let person = try await llm.chat("Return a JSON object with name and age for: Ana, 31.",
                                maxTokens: 128, constraint: .json)
```

Each constrained call runs on its own short-lived llama.cpp client; see
[Constrained generation](docs/guide/backends.md#constrained-generation-gguf-only) for the cost and the limits.

Every GGUF turn renders the conversation with the model's own chat template (real system, user and assistant
roles). A turn that extends the last one's prompt and reply decodes only what it adds; any other turn starts from an
empty KV cache; see [Multi-turn conversations (GGUF)](docs/guide/backends.md#multi-turn-conversations-gguf).

### Text Models — MLX (GPU, Apple Silicon)

| Model | Size | Best for |
|-------|------|----------|
| `.qwen35_2b_slim_text` ⭐ | ~1.0 GB | Balanced (default) |
| `.minicpm5_2b` | ~1.4 GB | OpenBMB alternative |
| `.granite4_2_3b` | ~2.0 GB | IBM alternative |
| `.qwen35_4b` | ~2.9 GB | Higher quality |
| `.qwen35_4b_coder_mlx` | ~2.9 GB | Code and reasoning (domain `.code`) |
| `.heretic_qwen35_4b_mlx` | ~2.3 GB | Uncensored Qwen3.5 4B (MXFP4) |
| `.gemma4_e2b_ud` | ~4.3 GB | Google Gemma 4 E2B |
| `.nemotron3_nano_4b` | ~2.1 GB | NVIDIA Nemotron 3 Nano 4B (hybrid Mamba) |
| `.qwen35_0_8b` | ~0.6 GB | Qwen3.5 0.8B with image input (vision) |

### Text Models — GGUF (llama.cpp)

| Model | Disk Size | Notes |
|-------|-----------|-------|
| `.qwen35_4b_gguf` ⭐ | ~2.9 GB | Qwen3.5 4B, Q4_K_M |
| `.gemma4_e2b_gguf` | ~3.3 GB | Google Gemma 4 E2B |
| `.granite4_2_3b_gguf` | ~2.1 GB | IBM Granite 4.2 3B |
| `.lfm3_1_7b_gguf` | ~1.0 GB | Agents and tool calling (domain `.agents`) |
| `.lfm3_vl_2b_gguf` | ~1.0 GB | LFM3-VL 2B as text only (no projector) |
| `.security_slm_1_5b_gguf` | ~1.1 GB | Blue/red team and AI security (domain `.security`) |
| `.security_gemma_e2b_gguf` | ~3.3 GB | Mobile security (domain `.security`) |
| `.inkling2_mini_gguf` | ~7.2 GB | Inkling 2 Mini, IQ1_S; mixture of experts, 12 GB iPhones with expert offload (an estimate) |
| `.gemma4_e4b_netops_gguf` | ~5.3 GB | OSPF/BGP troubleshooting (domain `.networking`) |
| `.prem_1b_sql_gguf` | ~1.3 GB | Text-to-SQL (domain `.sql`) |
| `.qwen35_9b_gguf` | ~4.5 GB | Qwen3.5 9B, Q3_K_M; 12 GB iPhones |
| `.gemma4_e4b_gguf` | ~4.7 GB | Google Gemma 4 E4B; 12 GB iPhones |
| `.granite4_2_8b_gguf` | ~4.7 GB | IBM Granite 4.2 8B, IQ4_XS; 12 GB iPhones |
| `.ministral3_3b_gguf` | ~2.4 GB | Mistral Ministral 3 3B, Q5_K_M |
| `.lfm2_5_350m_gguf` | ~0.4 GB | Liquid LFM2.5 350M, ultra-light |
| `.lfm2_5_230m_gguf` | ~0.2 GB | Extraction and tool calls (domain `.agents`) |
| `.abliterated_qwen35_4b_gguf` | ~2.6 GB | Uncensored Qwen3.5 4B |
| `.heretic_gemma4_e2b_gguf` | ~3.3 GB | Uncensored Gemma 4 E2B |
| `.muse_glimmer_1_5_30b_gguf` | ~7.4 GB | Uncensored Muse Glimmer 1.5 30B, IQ2_XXS; Macs only by the checker |

`.lfm3_vl_2b_gguf` (~1.0 GB) is a vision model, but llama.cpp here loads no projector, so it is listed as text and
ignores images. Whether a model runs on a device is `HardwareAnalyzer.assess`'s call; see [Text Models — GGUF](docs/guide/models.md#text-models--gguf).

> **Tip:** Use `HardwareAnalyzer.compatibleModels()` to get a device-specific list sorted by fit level.

---

## Vision / Image Analysis

```swift
import TonamoxCore

// One-liner receipt extraction
let json = try await Tonamox.extractDocument(receiptImage)
// → {"store":"OXXO","date":"2026-03-06","items":[...],"total":125.50,"currency":"MXN"}

// Reusable instance
let vlm = try await Tonamox.vision(.qwen35_2b) { print($0) }

// Free-form image analysis
let description = try await vlm.analyze("What items are on this receipt?", image: photo)

// Streaming with image
for try await token in vlm.streamVision("Describe this image", image: photo) {
    print(token, terminator: "")
}
```

### Vision Models

| Model | Size | Best for |
|-------|------|----------|
| `.qwen35_2b` ⭐ | ~1.6 GB | Default |
| `.medgemma_1_5_4b` | ~3.2 GB | Medical text and images (domain `.medicine`) |

---

## OCR & Document Extraction

Specialized models optimized for receipts, invoices, and structured documents.

```swift
import TonamoxCore

// Qwen3.5 2B Receipt OCR — outputs structured JSON
let ocr = try await Tonamox.specialized(.qwen35_2b_ocr) { print($0) }
let json = try await ocr.extractDocument(receiptImage)
```

`Tonamox.parseDocTags(_:)` converts DocTags markup to Markdown for a model whose entry sets `docTags`; no model
in the bundled catalog does.

### Specialized Models

| Model | Size | Output |
|-------|------|--------|
| `.qwen35_2b_ocr` ⭐ | ~1.6 GB | JSON (receipts, domain `.ocr`) |

---

## Hardware Compatibility

```swift
import TonamoxCore

// Check fit for the current device
let result = HardwareAnalyzer.assess(.qwen35_4b_gguf)

switch result.fitLevel {
case .excellent:         break  // runs comfortably
case .good:              break  // runs well
case .marginal:          break  // runs but may be slow
case .streamingRequired: break  // too large for monolithic load; layer-streaming on a Mac, refused on iOS
case .tooLarge:          break  // cannot run on this device even with streaming
}

print(result.fitLevel.on(.current).isRunnable) // false for .tooLarge and, on iOS, for .streamingRequired

// Listed models (uncensored ones only if passed in from:): .tooLarge last, then downloaded first, then best fit
let compatible = HardwareAnalyzer.compatibleModels()

// Custom profile (for UI preview or device picker)
let profile = HardwareProfile(totalMemoryGB: 8.0, availableMemoryGB: 4.0, deviceName: "iPhone 15")
let results = HardwareAnalyzer.compatibleModels(profile: profile)
```

### Memory Budget — Layer-Streaming Mode (7B Q4 on 6 GB iPhone)

An estimate of the backend's own memory on a phone. Tonamox uses layer streaming on Macs only and refuses this load on
iPhone and iPad.

| Component | Memory |
|-----------|--------|
| iOS system | ~2.5 GB |
| Available for app | ~1.5 GB |
| Current layer weights (Q4) | ~130 MB |
| Prefetched next layer | ~130 MB |
| Embedding table | ~130 MB |
| KV cache (1024–2048 tokens, GQA, fp16) | ~56–256 MB |
| Activations + overhead | ~80 MB |
| Safety margin | ~250 MB |
| **Total app usage** | **~0.8–1 GB** (incl. the 250 MB margin) |

---

## Background Lifecycle (iOS)

When an iOS app enters the background, Tonamox cancels every running text generation (MLX, llama.cpp)
and Core ML image generation, and refuses new ones until the app returns. The call throws
`GenerationInterrupted` with the text produced so far. `BackgroundLifecycle` starts observing when a
model loads; nothing to set up. With `aggressiveMemorySaving`, backgrounding also evicts every model
except the most recently used.

```swift
import TonamoxCore

do {
    reply = try await llm.chat(prompt)
} catch let stop as GenerationInterrupted {
    reply = stop.partialText   // truncated: backgrounded, or a DeviceConditions guard blocked
}

// Evict every model except the most recently used when backgrounded
BackgroundLifecycle.shared.aggressiveMemorySaving = true

// Opt in: stop on critical heat, warn on .serious and in Low Power Mode
llm.deviceGuard = DeviceConditions()
```

Nothing is cancelled on macOS, where apps are not suspended. See the
[memory guide](https://iosdevc.github.io/Tonamox/guide/memory#background-lifecycle-ios).

---

## Receipt Scanner Example

```swift
import Foundation
import TonamoxCore

struct ReceiptData: Codable {
    let store: String
    let date: String
    let items: [Item]
    let subtotal: Double
    let tax: Double
    let total: Double
    let currency: String

    struct Item: Codable {
        let name: String
        let quantity: Int
        let price: Double
    }
}

func scanReceipt(_ image: PlatformImage) async throws -> ReceiptData {
    let json = try await Tonamox.extractDocument(image)
    return try JSONDecoder().decode(ReceiptData.self, from: Data(json.utf8))
}
```

---

## Conversation Persistence

`ConversationStore` provides a SQLite-backed store (no external dependencies) for persisting chat history. The LLM automatically loads a context window of the most recent turns that fit within the token budget.

```swift
import TonamoxCore

let store = ConversationStore.shared

// Create a conversation
let conv = try await store.createConversation(model: .qwen35_2b_slim_text, title: "Finance assistant")

// Chat with automatic history — context window managed automatically
let llm = try await Tonamox.text(.qwen35_2b_slim_text)
let reply  = try await llm.chat("What is 2+2?", in: conv.id)
let reply2 = try await llm.chat("Why?", in: conv.id) // includes previous exchange

// Streaming with history (leaving the loop early cancels the generation; its text so far is saved as the reply)
for try await token in llm.stream("Tell me more", in: conv.id) {
    print(token, terminator: "")
}

// One-liner (creates conversation automatically)
let (greeting, convID) = try await Tonamox.chat("Hello", model: .qwen35_2b_slim_text)

// List all conversations
let conversations = try await store.allConversations()

// Full-text search across all messages
let results = try await store.search("VAT Mexico")

// Auto-title based on first message
try await llm.autoTitle(conversationID: conv.id)

// Prune and summarize long conversations
try await llm.summarizeAndPrune(conversationID: conv.id)
```

### Context Window Management

When a conversation exceeds the token budget, `summarizeAndPrune` uses the model itself to summarize older turns and replace them with a compact system-level summary — preserving semantic continuity without truncating abruptly.

```swift
// TonamoxUI's TextChatTab calls this after every reply; with the Tonamox API, call it yourself
// (a no-op below maxContextTokens)
try await llm.summarizeAndPrune(
    conversationID: conv.id,
    keepLastN: 10,         // always keep the 10 most recent turns
    maxContextTokens: 4096
)
```

---

## Voice Interface

`TonamoxVoice` provides a turn-based (half-duplex) voice pipeline using only Apple frameworks — no external dependencies, no network calls.

```
Microphone → SFSpeechRecognizer (on-device) → Tonamox.stream() → AVSpeechSynthesizer
```

Sentences are streamed to TTS **while the LLM is still generating** — the assistant starts speaking after the first complete sentence, not after the full response.

Speech is recognized in one locale: `Config.locale`, else the device's first preferred language, else `en-US`. Each sentence of the reply is language-detected with `NLLanguageRecognizer` to pick the TTS voice (enhanced quality first). A code such as `"es"` becomes the first of the user's preferred languages that starts with it (`"es-MX"` only if listed), otherwise it stays `"es"`.

### Drop-in button

```swift
import TonamoxVoice

// Minimal — manages its own VoiceSession internally
VoiceButton(llm: llm)

// With external session for full state control
@StateObject var session = VoiceSession(llm: llm)

VoiceButton(session: session)
Text(session.transcript)  // live STT transcript
Text(session.response)    // live LLM response
```

### Full voice chat view

```swift
import TonamoxVoice

// Complete UI: transcript bubble + response bubble + VoiceButton
VoiceChatView(llm: llm)

// With persistent conversation
VoiceChatView(llm: llm, conversationID: conv.id)
```

### Manual pipeline control

```swift
import TonamoxVoice

let session = VoiceSession(llm: llm, conversationID: conv.id)

// Request permissions once on launch
let granted = await session.requestPermissions()

// Start — silence detection triggers LLM automatically
try await session.startListening()

// Or stop manually
await session.stopListening()

// Stop speaking and the reply in progress
session.interrupt()

// The same, and also stop recording
session.cancel()
```

### Configuration

```swift
var config = VoiceSession.Config()
config.silenceThreshold     = 1.4    // seconds of silence before triggering LLM
config.maxRecordingDuration = 30     // max recording time in seconds
config.speakingRate         = 0.5    // TTS rate (0–1)
config.maxTokens            = 512    // max LLM tokens per response
config.systemPrompt         = "You are a helpful assistant. Be concise."

let session = VoiceSession(llm: llm, config: config)
```

### VoiceSession States

| State | Meaning |
|-------|---------|
| `.idle` | Ready, waiting for input |
| `.listening` | Recording + live transcription |
| `.thinking(partial:)` | LLM streaming, partial response available |
| `.speaking(sentence:)` | TTS playing current sentence |
| `.error(String)` | Something went wrong |

### Required permissions

Add to your `Info.plist`:

```xml
<key>NSSpeechRecognitionUsageDescription</key>
<string>Used for voice input to the local AI assistant.</string>
<key>NSMicrophoneUsageDescription</key>
<string>Used to capture your voice for the AI assistant.</string>
```

---

## Document Library (RAG)

`TonamoxDocs` provides a fully local Retrieval-Augmented Generation (RAG) pipeline. Index documents once, then ask questions in natural language. No API keys, no cloud services.

### Supported formats

| Format | Parser |
|--------|--------|
| `.pdf` | PDFKit (text extraction per page) |
| `.docx` | ZIP + XML (no external dependencies) |
| `.txt`, `.md`, `.markdown` | Plain text |
| `.png`, `.jpg`, `.jpeg`, `.heic`, `.tiff` | MLX VLM OCR (needs a `visionLLM` in `configure`; otherwise `unsupportedFormat`) |

### Retrieval pipeline

```
query → embed (TF-IDF, or multilingual-e5-small) → FTS5 top-20 candidates → cosine re-rank top-5 → LLM
```

Two-stage hybrid search: FTS5 for fast keyword recall, cosine similarity for semantic precision. All vectors stored as BLOBs in SQLite — no external vector database required.

**Dense multilingual embeddings (opt-in).** `AutoEmbeddingProvider()` stays TF-IDF: no download.
`AutoEmbeddingProvider(embeddingModelAt: bundleURL)` uses **multilingual-e5-small** on the Neural
Engine (384-dim, Spanish/English and ~100 other languages; 2–20 ms per chunk on an M1 Pro) when its
~225 MB bundle is installed, and TF-IDF otherwise. Build the bundle with
`uv run scripts/embeddings/convert_e5_coreml.py --out <dir>`, call `warmUp()` before use (the first
load compiles the model for the Neural Engine, ~35 s), and mind the 512-token limit per chunk and
the ~95 MB its tokenizer takes in memory. Switching providers re-embeds the stored chunks
automatically. See [Embedding providers](docs/guide/rag.md#embedding-providers).

### Quick start

```swift
import TonamoxCore
import TonamoxDocs

// 1. Configure once (e.g. in app startup)
let llm      = try await Tonamox.text(.qwen35_2b_slim_text)
let embedder = AutoEmbeddingProvider()

let library = DocumentLibrary.shared
await library.configure(embeddingProvider: embedder, llm: llm,
                        visionLLM: try await Tonamox.vision())   // needed to index images
try await library.open()

// 2. Index documents — progress delivered on @MainActor
try await library.add(url: pdfURL) { progress in
    print(progress) // "Embedding MyDoc: 42%"
}
try await library.add(url: docxURL)
try await library.add(url: imageURL)   // OCR via VLM

// Rebuild TF-IDF weights after indexing
await library.refreshCorpus()

// 3. Ask questions
let answer = try await library.ask("What is the contract amount?")
print(answer.text)

// 4. Inspect sources
for source in answer.sources {
    print("[\(source.documentTitle) p.\(source.pageNumber)] score: \(source.score)")
    print(source.excerpt)
}
```

### Document chat

```swift
import TonamoxDocs

// DocumentChat keeps a message list and cites sources per message
let chat = DocumentChat(library: library, llm: llm)

let reply1 = try await chat.send("What is the payment schedule?")
let reply2 = try await chat.send("What are the penalties for late payment?") // answered on its own

for msg in chat.messages {
    print(msg.role, msg.text)
    print(msg.sources.map { $0.documentTitle }) // cited documents
}
```

> **Limitation:** `DocumentChat` answers each question independently. Earlier turns are kept in
> `messages` and persisted to `ConversationStore`, but never sent to the model, so a follow-up must
> name its subject.

### Advanced options

```swift
// Custom chunk size and overlap
let library = DocumentLibrary(
    chunkTargetTokens:    512,   // target tokens per chunk
    chunkOverlapFraction: 0.1    // 10% overlap between chunks
)

// Ask with more context
let answer = try await library.ask(
    "Summarize the key obligations",
    topK:             8,      // retrieve 8 chunks (default 5)
    maxContextTokens: 4096,   // context budget for LLM
    systemPrompt:     "You are a legal assistant. Be precise and cite page numbers."
)

// Manage library
let docs = try await library.allDocuments()
try await library.removeDocument(id: doc.id)
```

### Drop-in tab

Add `DocsTab` to any existing `TabView`:

```swift
import TonamoxDocs

TabView {
    // ... existing tabs
    DocsTab()
        .tabItem { Label("Docs", systemImage: "doc.text.magnifyingglass") }
}
```

Until its text and OCR models are on the device, the tab shows a placeholder with their size, the free space and a
**Download** button; nothing downloads before the user taps it. `DocsTab(autoDownload: true)` downloads them on
first appearance instead.

---

## Prebuilt SwiftUI Interface

`TonamoxUI` ships composable tab views — drop them into your **own** `TabView`. (There is no
prebuilt `ContentView`; the one in the Example app is demo code, not part of the library.)

```swift
import SwiftUI
import TonamoxUI

@main
struct MyApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                TextChatTab().tabItem { Label("Chat", systemImage: "bubble.left") }
                VisionTab().tabItem  { Label("Vision", systemImage: "photo") }
                OCRTab().tabItem     { Label("OCR", systemImage: "doc.text.viewfinder") }
            }
        }
    }
}
```

For voice, add `TonamoxVoice` and place `VoiceChatView(llm:)` in a tab (it needs an `Tonamox` instance).

No tab downloads a model on its own. While the selected model is not on the device, `TextChatTab`, `VisionTab`,
`OCRTab` and `DocsTab` show `ModelDownloadPlaceholder` (TonamoxCore): the model, what it is for, its size, the free
space and **Download**, then progress with Cancel, or the error with Retry. Pass `autoDownload: true` to any of them
to download without asking, as before. Use the placeholder in your own screens the same way
([Download on demand](docs/api/core.md#download-on-demand)).

| Tab | Module | Description |
|-----|--------|-------------|
| **Text** | `TonamoxUI` | Multi-conversation chat; model picker with downloaded models first, then MLX and GGUF sections |
| **Vision** | `TonamoxUI` | Image analysis with standard and streaming modes |
| **OCR** | `TonamoxUI` | Document and receipt extraction |
| **Models** (`ModelSection`) | `TonamoxUI` | A `List` section, not a tab: download status, backend badge, fit badge per model |
| **Hugging Face browser** | `TonamoxUI` | Views, not a tab: search, per-device verdicts, download, Downloads list and Try it ([TonamoxUI](docs/api/ui.md#hugging-face-browser)) |
| **Voice** | `TonamoxVoice` | Turn-based voice chat; TTS voice picked per sentence |
| **Docs** | `TonamoxDocs` | Document library and RAG chat |

`ModelSection` shows three badge types per model:
- **MLX** (blue) — GPU inference via mlx-swift
- **GGUF** (purple) — Full load via llama.cpp
- **STREAM** (orange) — Layer-streaming via llama.cpp (low RAM mode, macOS)

---

## Model Management

`ModelManager` is the recommended way to load models. It prevents redundant downloads, shares instances across tabs, handles GGUF downloads transparently, and manages memory pressure automatically.

```swift
import TonamoxCore

// Load from anywhere — returns cached instance if already loaded
// For GGUF models, downloads the file from HuggingFace first
let llm = try await ModelManager.shared.load(.qwen35_2b_slim_text)
let largeLLM = try await ModelManager.shared.load(.qwen35_4b_gguf)

// Observe per-model state (in a SwiftUI view: @ObservedObject var manager = ModelManager.shared)
let manager = ModelManager.shared

switch manager.state(for: .qwen35_4b_gguf) {
case .idle: break                                // not loaded
case .downloading(let progress): print(progress) // human-readable progress text
case .loading: break                             // file downloaded, loading into memory
case .ready: break                               // ready for inference
case .failed(let error): print(error)            // download or load error
}

// Check which backend a model will use
let backend = manager.recommendedBackend(for: .qwen35_4b_gguf)
// → .llamaCpp, or .layerStreaming on a Mac where the model does not fit

// Manual eviction
ModelManager.shared.evict(.qwen35_4b_gguf)
ModelManager.shared.evictAll()
```

### Model Storage

Downloads go to `ModelStorage.rootDirectory` — `<Application Support>/AuraLocal/Models`, excluded from iCloud and
device backups — rather than Caches, which iOS empties when storage runs low. On iOS and in a sandboxed Mac app the
folder is inside the app container; a non-sandboxed macOS process (the `tonamox` CLI, the TonamoxExample Mac app) uses
`~/Library/Application Support/AuraLocal/Models`, shared between them. Models an earlier version downloaded into
Caches still load from there; a sandboxed app moves them over on first use (rename only, never a copy or an
overwrite), and a non-sandboxed Mac app can call `ModelStorage.migrateLegacyDownloads()`.

Apps of one App Group can share models, download records, conversations, the document library and (on iOS) keys:
call `TonamoxSharedStorage.configure(appGroup:)` first in `App.init`. On iOS the data then lives in the group
container. The app's own models are moved there by rename, and everything else is copied, with the app's own copy
kept. A Mac app without App Sandbox keeps its user-wide folders and shares only its records through a file there.
See [Sharing storage between apps](docs/guide/models.md#sharing-storage-between-apps-app-group).

Each downloaded LFS file is hashed and compared with the SHA-256 Hugging Face publishes for it before it is moved
into place; a mismatch deletes it and throws `ModelIntegrityError.checksumMismatch`. See
[Where models are stored](docs/guide/models.md#where-models-are-stored) and
[SHA-256 verification](docs/guide/models.md#sha-256-verification).

### Memory Budget

The LRU cache budget is computed once, when `ModelManager.shared` is created: (available memory − 2 GB)
÷ 1.5 GB, rounded down and clamped to 1…4 models. It is 1 when the OS reports no figure (the process is
at its jetsam limit).

On iOS, `ModelManager.load` judges a model against the app's memory limit (`HardwareProfile.memoryLimitBytes()`:
available memory plus the app's footprint, capped at 74 % of RAM) and subtracts the estimated memory of the cached
models from it. Least recently used models are evicted until the new one loads whole beside the rest; the load throws
`TonamoxError.modelTooLarge` only when the model does not fit on its own, also when only layer streaming would run it. See
[iOS](docs/guide/memory.md#ios).

When the OS sends a memory warning (`DispatchSource.makeMemoryPressureSource` + `UIApplication.didReceiveMemoryWarningNotification`), all models except the most recently used are evicted immediately.

---

## Entitlements

Add to your `.entitlements` file for models larger than 500 MB:

```xml
<key>com.apple.developer.kernel.increased-memory-limit</key>
<true/>
<key>com.apple.developer.kernel.extended-virtual-addressing</key>
<true/>
```

For GGUF models on macOS (models stored outside the sandbox):

```xml
<key>com.apple.security.files.user-selected.read-write</key>
<true/>
```

---

## Concurrency Model

Tonamox is designed for Swift 6 strict concurrency:

| Type | Isolation | Rationale |
|------|-----------|-----------|
| `Tonamox` | `@MainActor` | Wraps MLX/llama.cpp callbacks that fire on main thread |
| `TonamoxEngine` | `@MainActor` | Delegates to `InferenceBackend` protocol |
| `MLXBackend` | `@MainActor` | Owns MLX model container and GPU state |
| `LlamaCppBackend` | `@MainActor` | Owns one GGUF turn engine (a llama.cpp context, or a `LlamaClient` for tool-call formats other than `<tool_call>` JSON); a turn that extends the last one reuses its KV cache, any other starts from an empty one |
| `LayerStreamingBackend` | `@MainActor` | Same per-turn context, plus `MemoryBudgetManager` |
| `MemoryBudgetManager` | `@MainActor` | Reads `os_proc_available_memory()` and publishes pressure state |
| `BackgroundLifecycle` | `@MainActor` | Cancels running generations on UIApplication background notifications; published `isPaused` |
| `ModelManager` | `@MainActor` | `ObservableObject` publishing `@Published` state |
| `GGUFModelDownloader` | `@MainActor` | `ObservableObject` publishing download progress |
| `ConversationStore` | `actor` | Serializes SQLite reads/writes without locks |
| `DocumentLibrary` | `actor` | Coordinates parsing, embedding, and vector store |
| `VoiceSession` | `@MainActor` | Drives `AVAudioEngine` + `SFSpeechRecognizer` on main |
| `Model`, `Turn`, `Conversation` | `Sendable` | Value types safe to pass across isolation boundaries |

All streaming APIs use `AsyncThrowingStream` to bridge inference callbacks to Swift async/await.

---

## Architecture

```
TonamoxCore
├── InferenceBackend (protocol)
│   ├── MLXBackend          →  MLXLLM / MLXVLM (Apple Silicon GPU, .mlx models)
│   ├── LlamaCppBackend     →  LocalLLMClient → llama.cpp Metal (GGUF that fits in memory)
│   └── LayerStreamingBackend → LocalLLMClient → mmap streaming (GGUF that does not fit)
│
├── BackendRouter           →  selects backend by model.format + HardwareAnalyzer
├── TonamoxEngine              →  thin delegator to InferenceBackend
├── Tonamox               →  public facade (.text / .vision / .specialized / .chat)
│
├── HardwareAnalyzer        →  fit levels (excellent / good / marginal / streamingRequired / tooLarge)
│                              GQA-aware KV cache estimates, streaming memory budget
├── MemoryBudgetManager     →  jetsam monitoring, adaptive context, per-generation pressure checks
├── BackgroundLifecycle     →  cancels generations on iOS backgrounding + optional eviction
│
├── ModelManager            →  LRU cache, memory-pressure eviction, GGUF download orchestration
├── GGUFModelDownloader     →  HuggingFace downloads with resume + @Published progress
├── Downloads/              →  ModelDownloads (resumable GGUF + MLX, ETag, HF token, free space) · DownloadRecords
├── Lifecycle/              →  GenerationInterrupted · DeviceConditions
├── TonamoxSession             →  profile-driven turns; OutputSchema grammar (GGUF) + validated + repaired
│
├── Hybrid/ + Remote/       →  HybridEscalator, EscalationRouter, providers, CostLedger
├── SystemTools/            →  Vision · NaturalLanguage · SoundAnalysis · Core ML · Create ML tools, SystemToolRegistry
├── ModelCompatibility/     →  ModelCompatibilityChecker, DevicePreset, CompatibilityReport
│
├── ConversationStore       →  SQLite-backed chat history (actor)
└── Tonamox+History       →  context window · auto-title · summarize+prune

TonamoxUI (optional) — composable views; you supply the TabView
├── TextChatTab   →  TextChatViewModel  →  ConversationStore
│                    Model picker: Downloaded, then MLX and GGUF sections
├── VisionTab     →  VisionViewModel
├── OCRTab        →  OCRViewModel
├── ModelSection  →  ModelRow · BackendBadge · FitBadge  (a component, not a full tab)
└── HuggingFace/  →  HFModelSearchList · HFRepoDetailView · DownloadedModelsList
                     ModelDownloadCenter · HuggingFaceTokenSection  (docs/api/ui.md#hugging-face-browser)

TonamoxVoice (optional)
├── VoiceSession          →  SFSpeechRecognizer (on-device STT)
│                         →  Tonamox.stream() + ConversationStore
│                         →  AVSpeechSynthesizer (on-device TTS)
├── VoiceButton           →  SwiftUI mic button with state animations
└── VoiceChatView         →  Full voice chat UI  (VoiceChatView(llm:))

TonamoxDocs (optional)
├── DocumentLibrary          →  add() · ask() · allDocuments() · refreshCorpus()
├── DocumentParserDispatcher →  PDF (PDFKit) · DOCX (ZIP+XML) · TXT · Image (VLM OCR)
├── DocumentChunker          →  sliding window · sentence boundaries · overlap
├── AutoEmbeddingProvider    →  TF-IDF sparse (default) · multilingual-e5-small via Core ML (opt-in)
├── VectorStore              →  SQLite BLOB vectors · FTS5 pre-filter · cosine re-rank
├── DocumentChat             →  per-question Q&A · source citations · history in ConversationStore
└── DocsTab                  →  SwiftUI tab · file picker · progress bar · chat sheet

TonamoxImageGen (optional)
├── CoreMLDiffusionEngine    →  Core ML Stable Diffusion on device (iOS + macOS): SD 2.1 base or an adopted model
├── CoreMLDiffusionInspector →  search Hugging Face, judge Core ML SD folders per device, pinned to a commit
├── ImagePlaygroundPolicy    →  egress-safe styles and options for Apple's Image Playground sheet
└── MFluxEngine              →  FLUX + LoRA via the mflux subprocess (macOS)

TonamoxServer (optional)
└── TonamoxServer            →  OpenAI-compatible API over LocalServedModel · API keys · browser page and pairing

Sources/
├── TonamoxCore/
│   └── LlamaCpp/           (LlamaCppBackend, LayerStreamingBackend, MemoryBudgetManager,
│                            GGUFModelDownloader, BackgroundLifecycle)
├── TonamoxUI/
├── TonamoxVoice/
├── TonamoxDocs/
├── TonamoxAgents/
├── TonamoxAppleIntelligence/
├── TonamoxImageGen/
├── TonamoxServer/             (local server; TonamoxHTTP/ is its internal HTTP layer)
├── TonamoxMCP/                (tools behind tonamox-mcp)
├── ReceiptSpike/              (receipt rules and scoring behind `tonamox receipt`; not a product)
├── tonamox/                   (CLI)
├── tonamox-mcp/               (stdio MCP server, macOS)
└── TonamoxExample/            (TonamoxExample.xcodeproj: the TonamoxExample, TonamoxChat, TonamoxImage,
                                TonamoxLibrary and TonamoxTerminal apps; feature folders Chat, Voice, Image,
                                Models, Hybrid, ML, Agents, Terminal, shared by them with Common and CommonUI)
    └── TerminalBridge/        (its own Swift package, outside the root manifest: TerminalBridgeKit,
                                TerminalBridgeUSB, TerminalBridgeHelper and the macOS `tonamox-bridge` executable)

Examples/
└── ModelFinder/

Downloaded models live under ModelStorage.rootDirectory (<Application Support>/AuraLocal/Models, in the App Group
container once TonamoxSharedStorage.configure(appGroup:) applied one; ~/Library/Application Support/AuraLocal/Models
for a non-sandboxed Mac process):
  MLX:  <root>/huggingface/hub/models--<org>--<repo>/snapshots/main/
  GGUF: <root>/models/<org>/<repo>/<file>.gguf
```

---

## License

Tonamox is dual-licensed: under the GNU Affero General Public License, or under a commercial license from the
copyright holder.

**AGPL-3.0-or-later.** Tonamox is free software: you can redistribute it and/or modify it under the terms of the
[GNU Affero General Public License](LICENSE) as published by the Free Software Foundation, either version 3 of the
License, or (at your option) any later version.

Copyright (C) 2026 iOSDevC

Tonamox is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied
warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
details.

**Commercial license.** To use Tonamox where the AGPL's terms don't fit, such as a closed-source app, an App
Store release, or a network service whose source you don't publish, get a commercial license from the copyright
holder: contact [iOSDevC](https://github.com/iOSDevC).

- **What the AGPL means for your app:** an app or package that links Tonamox and is distributed must be released
  under AGPL-3.0-compatible terms, with its source available. If you modify Tonamox and let people use it over a
  network, you must offer them the source of your version too. The AGPL's conditions conflict with the App
  Store's terms.
- **Earlier versions:** commits published before the license change (up to `1647874`, including the `v0.1.0` tag)
  remain available under the MIT License they shipped with.
- **Contributions** are accepted under the terms in [CONTRIBUTING.md](CONTRIBUTING.md), which keep the commercial
  license possible.
- **Dependencies** keep their own licenses (MIT, Apache-2.0, BSD); all are compatible with AGPL-3.0 and with the
  commercial license. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- **Models** downloaded at run time are not part of Tonamox and carry their own licenses; check each model
  card before you use or redistribute one.
