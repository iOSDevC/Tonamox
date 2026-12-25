---
layout: docs
title: Memory Management
parent: Guide
nav_order: 4
description: "How Tonamox manages RAM on iOS and macOS — LRU cache, memory pressure, OOM prevention."
---

# Memory Management
{: .no_toc }

## Table of contents
{: .no_toc .text-delta }

1. TOC
{:toc}

---

## Overview

On-device LLMs can consume significant RAM. Tonamox has multiple layers of protection against out-of-memory crashes (jetsam on iOS):

1. **`HardwareAnalyzer`** — flags models that won't fit (pure analysis). Enforcement lives in `ModelManager.load`, which refuses a `.tooLarge` model up front by throwing `TonamoxError.modelTooLarge` **before** downloading it or risking a jetsam kill mid-load. On iPhone and iPad it refuses the same way a GGUF that only layer streaming would run, and, with `UnsupportedGGUFChipError`, any GGUF on a chip before the A13 (see [Requirements]({{ '/guide/installation' | relative_url }}#requirements)).
2. **`ModelManager` LRU cache** — evicts the least-recently-used model when RAM is needed
3. **`MemoryBudgetManager`** (layer-streaming backend only) — checks available memory every 32 tokens during generation and stops early if RAM becomes critical. When the OS reports *unknown* — which on iOS is exactly what happens once the process is at or over its jetsam limit — this is treated as **pressure**, never as "plenty free". Full-load llama.cpp and MLX do not check memory mid-generation.
4. **`BackgroundLifecycle`** — when an iOS app enters the background, cancels every running local generation (text and Core ML images) and refuses new ones until it returns. Installed when a model loads. See [Background Lifecycle](#background-lifecycle-ios).
5. **Memory pressure listener** — `DispatchSource.makeMemoryPressureSource` + `UIApplication.didReceiveMemoryWarningNotification` trigger immediate eviction of non-active models; an app can also let the last one go. See [Memory Pressure Response](#memory-pressure-response).
6. **`DeviceConditions`** (opt-in) — stops a generation on critical heat, and optionally in Low Power Mode or on a low battery. See [Device conditions](#device-conditions).

---

## LRU Model Cache

`ModelManager.shared` maintains a least-recently-used cache of up to `memoryBudget` loaded models (public, read-only). A GGUF takes one entry per expert placement, chosen context window and expert cache: its instances at different temperature or top-p settings share that entry, with its context and KV cache. An MLX model takes one entry per sampling setting, each a separate load of the model (see [Sampling]({{ '/guide/backends' | relative_url }}#sampling-temperature-and-top-p)). The budget is computed once, when `ModelManager.shared` is first used, from the memory the process could allocate at that moment (not total device RAM): `min(4, max(1, (available − 2 GB) / 1.5 GB))`, or 1 when the OS reports unknown.

| Available memory at first use | Cache size |
|-----------|------------|
| under ~4.9 GB, or unknown | 1 model (evicts on every switch) |
| ~4.9–6.4 GB | 2 models |
| ~6.4–7.9 GB | 3 models |
| ~7.9 GB or more | 4 models (the cap) |

When you load a model that would exceed the budget, the LRU model is automatically `unload()`ed before the new one loads.
On iOS more can go: models are also evicted while the new one would not fit the app's memory limit beside them
(see [iOS](#ios)).

That automatic eviction does not wait for the memory to be freed: a decode still running on the evicted model (for
example one a cancelled stream left behind) keeps it resident until it ends. To be sure the outgoing model is gone
before loading a large one, evict it yourself and wait:

```swift
let release = await ModelManager.shared.evictAllAndWait(timeout: .seconds(10))
guard release == .released else { return }   // .timedOut or .cancelled: the old weights are still in memory
let llm = try await ModelManager.shared.load(.qwen35_2b_slim_text)
```

---

## Memory Pressure Response

When iOS sends a memory warning, `ModelManager` immediately evicts all models **except the most recently used**:

```swift
// This happens automatically — you don't need to call it
// But you can manually evict:
ModelManager.shared.evict(.qwen35_2b_slim_text)
ModelManager.shared.evictAll()
```

That last model stays loaded by default, even at the critical level, because your app may still hold the `Tonamox`
that `load` returned. An app that can load its model again can let it go too:

```swift
ModelManager.shared.memoryPressurePolicy = .releaseLastModel   // default: .keepMostRecent
ModelManager.shared.memoryPressureHost = host                  // optional; held weakly
```

| Level | What `.releaseLastModel` adds |
|-------|-------------------------------|
| Critical | Stops the running generations, cancels the loads in progress and unloads every model |
| Warning | Unloads a model that has an expert cache once its replies end; without one, nothing |

- A stopped generation throws `GenerationInterrupted` with `reason == .memoryPressure` and the text produced so far.
- An instance kept from before the unload throws `TonamoxError.modelNotLoaded`: call `load` again.
- A model loaded with `tools` is never in the manager's cache: its instance belongs to your app. A critical signal
  stops its generation but does not unload it, so release it yourself, for example from your `MemoryPressureHost`.
- Signals within 30 seconds of the first one are a single `MemoryPressureEvent`. A critical signal after a warning
  still acts, and so does a warning that finds an expert cache loaded since.
- A `MemoryPressureHost` is told about every event before anything is stopped, and about each release. Its
  `afterReplies(_:)` decides when the unload after a warning runs.
- `respondToMemoryPressure(_:)` runs the same handler by hand, and `SystemMemoryReading.current()` reads the memory of
  the app and of the whole device.

Not checked on an iPhone yet: how often iOS sends a critical signal before it closes an app, and whether the memory is
freed in time. A prompt being prefilled by llama.cpp cannot be interrupted, so its model is freed later.

Tonamox Remote uses `.releaseLastModel`; see [Models]({{ '/guide/models' | relative_url }}#memory-warnings-in-tonamox-remote).

---

## Per-Generation Budget (MemoryBudgetManager)

During **layer-streaming** inference (`LayerStreamingBackend` only; full-load llama.cpp and MLX do not check), `MemoryBudgetManager` monitors RAM every 32 tokens. It is
**internal** to TonamoxCore — there is no public singleton to call and no `availableMemoryGB`
property on it. To read available RAM from your own code, use the public `HardwareProfile`:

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

If memory becomes critical mid-generation (checked every 32 tokens), the layer-streaming
backend stops early and returns the partial text generated so far — it does not throw an error.

---

## Platform Memory Budgets

### iOS

On the running iPhone or iPad the budget is the app's memory limit, read by
`HardwareProfile.memoryLimitBytes()`: `os_proc_available_memory()` plus the app's `phys_footprint`
(`task_vm_info`), capped at 74 % of physical RAM. `<os/proc.h>` defines `os_proc_available_memory()` as
the limit minus `phys_footprint`, so the sum is the limit itself. The cap is there because one 8 GB iPad
reported 8142 MiB available.

- `HardwareProfile.current().availableMemoryGB` carries this figure on iOS, so `DevicePreset.thisDevice()`
  (the Model Finder, `tonamox models check`), `HardwareAnalyzer.assess` and the refusal in
  `ModelManager.load` agree, and a verdict does not shrink while a model is loaded.
- Because the limit does not shrink, `ModelManager.load` takes the estimated memory of the models it keeps
  cached off it: when the new model would be Too Large beside them, or would only run by layer streaming, the least
  recently used are evicted first, and the load is refused only when the model does not fit on its own.
- What is left right now, `HardwareProfile.availableMemoryBytes()`, still drives the safety checks: the
  layer-streaming pressure check, the `ModelManager` cache size, the Core ML image memory gate, and the
  context window (the KV cache is allocated on top of what the app already holds).
- When iOS reports unknown (at the jetsam limit, or not an app), `memoryLimitBytes()` returns `nil`,
  `current()` shows 60 % of RAM for display, and `thisDevice()` labels it an estimate. The safety checks
  still treat unknown as pressure.
- The limit includes what the app already uses for everything else, so a model rated Marginal against it
  can exceed the limit by that amount.
- Metal and Neural Engine memory: `<mach/task_info.h>` splits memory tagged graphics and neural into
  footprint and no-footprint ledgers, so tagged GPU and ANE allocations count toward `phys_footprint`
  unless the allocator marks them no-footprint. Which Metal and ANE allocations land in which ledger is
  not documented and was not measured on a device.

What actually fits depends far more on the **entitlements** than on the device, because they set
the app's budget. Both middle columns are refused on iPhone and iPad: layer streaming is a Mac tier. A GGUF is rated
Streaming only while RAM can still cache a third of the weights — below that llama.cpp re-reads them from storage every
token and decode collapses.

| App budget | Rated Streaming | Rated Too Large | Notes |
|-----------|---------|---------|-------|
| ~1.5 GB (no entitlement) | up to ~4.5 GB of weights (Qwen3.5 9B at Q3_K_M) | **Granite 4.2 8B, Gemma 4 E4B and larger** | GGUFs up to ~1 GB of weights load fully; the strongest argument for adding both entitlements |
| ~3 GB (6 GB device, entitled) | up to ~9 GB of weights (8B, 9B, E4B, Muse Glimmer 1.5 30B at IQ2_XXS) | no catalog GGUF; 32B Q4+ | GGUFs up to ~2.5 GB of weights load fully; Inkling 2 Mini loads with its experts on the CPU |
| ~4.5 GB (8 GB device, entitled) | up to ~13.5 GB (same set) | no catalog GGUF; 32B Q4+ | Qwen3.5 4B and Gemma 4 E2B also load fully |

Computed from the shipping catalog with the current fit rules (streaming needs RAM for a third of
the weights) — its largest GGUF has 7.4 GB of weights. A 32B Q4 (18 GB of weights, not in the catalog) is
rated Too Large up to a ~6 GB budget and Streaming at the ~6.4 GB `iphone-17-pro` estimate, where the catalog's GGUFs of
up to ~5.3 GB of weights load fully.

### macOS

| Mac preset | Largest catalog GGUF that loads fully | GPU layers |
|-----------|----------------------|-----------|
| 16 GB | Muse Glimmer 1.5 30B (IQ2_XXS, 7.4 GB) | All |
| 32 GB | the same | All |
| 64 GB | the same | All |

The largest model `HardwareAnalyzer.assess` rates as a full load at each [device preset]({{ '/guide/models' | relative_url }}#device-presets):
the Metal budget is estimated at ≈2/3 of RAM up to 36 GB and ≈3/4 above, and the 32 GB row uses a measured 20 GB.
That is the largest GGUF in the catalog. By the same rules a 32B Q4 (~18 GB) streams on 16 GB and loads fully, rated
marginal, on 32 GB; a 70B Q4 (~39 GB) streams on 32 GB and loads fully, rated marginal, on 64 GB.

On the running Mac, `HardwareProfile.current()` reports the memory the kernel can hand out now (free +
inactive + purgeable pages), not the Metal budget. `HardwareAnalyzer.assess`, `BackendRouter` and the
refusal in `ModelManager.load` therefore judge a model against what is free at that moment, and can rate it
lower, or stream it, while other apps hold memory. `DevicePreset.thisDevice()` (the Model Finder,
`tonamox models check`) uses Metal's `recommendedMaxWorkingSetSize` instead, so on a Mac the two verdicts can
differ. On iOS both use the app's memory limit.

The context window is derived per model by `HardwareAnalyzer.recommendedContextWindow(for:)` from its
KV cost and the memory left after the weights (1024–32768 tokens on macOS, up to 8192 on iOS). It reaches the
ceiling when enough memory is left and falls to the 1024 floor when little is left after the weights. A GGUF
whose entry has no KV metadata (a `.localFile` or other user-supplied model) gets it from its header when the
llama.cpp backend is built: `Model.withLocalHeaderMetadata()` reads the 8 MB header probe (plus the tensor table of
a mixture of experts) for the file size, layer count, KV shape and `context_length`, without loading weights. An
entry that already carries KV metadata, size and a ceiling is not read; one that still lacks KV metadata after the
read, or whose header does not parse, gets the fallback tier. `Model.loadedInPlace(from:)` gives an in-place file
its catalogue entry's figures instead, keeping the file's id; `HardwareAnalyzer.automaticContextWindow(for:)`
returns, without reading any file, the window the llama.cpp backend would pick (the expert-offload window when the
model runs with its experts on the CPU).

A GGUF can also load with a window the caller chooses: `model.withContextWindow(4096)` sets
`Model.contextWindowOverride`, which the llama.cpp backend uses instead of the computed window, clamped by
`HardwareAnalyzer.chosenContextWindow(_:for:)` to at least 512 tokens and at most `contextWindowCeiling(for:)`
(8192 on iOS, 32768 on macOS, never past `maxContextLength`). The backend does not check memory, but `ModelManager`
does: its admission counts the chosen window's cache (`estimatedRuntimeMemoryGB`, and the expert-offload plan's
`residentGB`), sizes a user-supplied file from its header, and throws `TonamoxError.modelTooLarge` when the window is
what makes the model not fit (`HardwareAnalyzer.chosenContextWindowFits(_:profile:)`). The compute buffers are a
guess, so a window near the limit can still end the app. `ModelManager` caches each chosen window apart from the
automatic one and, before a plain load with a new window, evicts the cached instances of the same model with another
window and cancels a load of one still in flight, so one file is never loaded twice. MLX ignores the override. Expert offload's own automatic window stays 1024–4096 tokens; only an explicit
choice goes past it.

An expert cache (`model.withExpertCache(_:)`, see [Fit Levels]({{ '/guide/models' | relative_url }}#fit-levels)) works the
same way: each size and read mode is its own instance, a load with another one replaces the loaded copy, and admission
counts its bytes. One that cannot fit throws `ExpertCacheError.tooLarge` before the loaded copy is evicted; the free
memory is checked again once that copy is gone, and a load refused then leaves nothing loaded.

### MLX KV window

MLX uses the same window as its KV cache size (`maxKVSize`), fixed when the backend is created. Past it,
MLX keeps the first 4 tokens and overwrites the oldest of the rest without an error; after such a
generation `Tonamox.lastContextOverflow` says how many tokens no longer fit. Entries without KV metadata
(`kvHeads == 0`) get the fallback window: 8192 or 4096 on a Mac, 2048 or 1024 on iOS.
Architectures that build their own caches, such as Qwen 3.5 text models, Gemma 3 and 4, and LFM2, ignore
the window: their cache still grows with the conversation, and `lastContextOverflow` stays `nil`.
A text model keeps its last generation's KV cache between calls, so the next prompt prefills only what is new
(see [Prompt cache]({{ '/guide/backends' | relative_url }}#prompt-cache-and-tool-rounds-mlx)): that memory stays in
use until `unload()` or an eviction.

---

## Background Lifecycle (iOS)

When the app enters the background, `BackgroundLifecycle.shared`:

- cancels every generation running through `Tonamox` (MLX, llama.cpp, layer streaming) or
  `CoreMLDiffusionEngine`. Each call throws `GenerationInterrupted` with `reason == .appBackgrounded`;
  `partialText` holds the text produced so far (a stream has already yielded it, then finishes with the error);
- sets `isPaused`. Until the app returns to the foreground, new generations throw the same error without starting;
- with `aggressiveMemorySaving`, evicts every model except the most recently used one.

Its observers are installed when a model loads or an image generation starts, so there is nothing to set up.
An app that is already in the background when it loads its first model reads as foreground until it returns.

```swift
do {
    reply = try await llm.chat(prompt)
} catch let stop as GenerationInterrupted {
    reply = stop.partialText   // truncated
}

// Optional: free RAM on backgrounding; evicted models reload lazily on next use.
BackgroundLifecycle.shared.aggressiveMemorySaving = true
```

To free every model instead, call `ModelManager.shared.cancelLoadsAndEvictAllAndWait(timeout:)` inside a UIKit background
task: it also cancels loads in progress and waits, up to the timeout, until the memory is freed. Tonamox Remote does
this each time it goes to the background. Not checked on an iPhone yet.

When each engine actually stops:

- **MLX:** at the next token.
- **llama.cpp** (full load and streaming, constrained JSON / GBNF calls included): the call returns at once.
  LocalLLMClient has already paused the decode on `willResignActive`, and the cancelled decode stops there, so
  evicting the model frees it while the app is in the background. With tools on LocalLLMClient's `LlamaClient` the
  decode stays paused until the app is active and then runs to the end of generation; the next chat turn on that
  model waits for it. A prompt being prefilled cannot be interrupted.
- **Core ML Stable Diffusion:** at the next denoising step. Loading the model and the final decode cannot
  be interrupted.

`BackgroundLifecycle` observes UIKit's background notifications on iOS only. On macOS and visionOS nothing is
cancelled.

---

## Device conditions

`DeviceConditions` is an opt-in guard for long generations on a hot or nearly flat device. It is assessed
before a generation starts and every `checkInterval` streamed tokens or denoising steps (default 8):

| Reading | Default | Configure |
|---------|---------|-----------|
| `ProcessInfo.thermalState` | warn at `.serious`, block at `.critical` | `warnAtThermalState`, `blockAtThermalState` (`nil` turns either off) |
| Low Power Mode | warn | `lowPowerMode: .normal / .warn / .block` |
| Battery level, unplugged | ignored | `warnBelowBatteryLevel`, `blockBelowBatteryLevel` (0...1) |

At **warn** the generation continues and `onWarning` is called once per transition into warn. At **block**
it is cancelled and the call throws `GenerationInterrupted` with `reason == .deviceConditions(assessment)` and
the text produced so far. A device already at block refuses to start.

```swift
llm.deviceGuard = DeviceConditions(onWarning: { assessment in
    print("Device is \(assessment.causes)")  // e.g. [.thermal(.serious)]
})

let images = CoreMLDiffusionEngine(deviceGuard: DeviceConditions())
```

The battery is read only when your app has turned on `UIDevice.current.isBatteryMonitoringEnabled`. That
switch is process-wide, so Tonamox never turns it on; without it, or on a Mac, the battery thresholds are
ignored. Image generation reads the battery once when the run starts and the thermal state and Low Power
Mode at every check. `deviceGuard` is set per `Tonamox` instance, and instances from `ModelManager` are
shared.

---

## Entitlement

Two entitlements matter, and Tonamox needs **both**:

- **Increased Memory Limit** — raises the resident (physical RAM) limit before jetsam kills you.
- **Extended Virtual Addressing** — raises the *address-space* limit. llama.cpp loads GGUF weights
  with `use_mmap = true`, and layer-streaming's whole premise is mapping a file far larger than RAM.
  Without this, iOS caps the address space and **terminates the app** when a large mapping hits it,
  so mmap buys much less than it should.

**Always add both for apps using Tonamox:**

```xml
<key>com.apple.developer.kernel.increased-memory-limit</key>
<true/>
<key>com.apple.developer.kernel.extended-virtual-addressing</key>
<true/>
```

With both entitlements, the limit is raised to ~3 GB on 6 GB devices and proportionally higher on larger devices.

> **Trade-off worth knowing:** raising the resident limit also makes the app a *bigger* jetsam
> target — iOS preferentially kills high-memory apps once they are backgrounded. Pair it with
> `BackgroundLifecycle.shared.aggressiveMemorySaving = true` so every model except the most recently
> used one is evicted on background.
