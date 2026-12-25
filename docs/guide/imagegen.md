---
layout: docs
title: Image Generation
parent: Guide
nav_order: 8.5
description: "Text-to-image and image-to-image on iPhone and Mac with Core ML Stable Diffusion, Apple Image Playground behind consent, and FLUX + lora.safetensors on macOS via mflux."
---

# Image Generation + LoRA

`TonamoxImageGen` has two engines and one policy:

| Path | Platforms | Where it runs | Notes |
|------|-----------|---------------|-------|
| `CoreMLDiffusionEngine` | iOS, macOS | This device | From a prompt, or a prompt and a picture. Stable Diffusion 2.1 base built in (512×512, ~1.07 GB one-time download), or a Core ML SD 1.x/2.x folder from Hugging Face that `CoreMLDiffusionInspector` accepts |
| Apple Image Playground (`ImagePlaygroundPolicy`) | iOS 18.4+, macOS 15.4+, visionOS 2.4+ (the Example uses it on iOS only) | On device before OS 27; Apple's servers from OS 27 | Apple's sheet; Tonamox only sets its styles and options |
| `MFluxEngine` | macOS | This Mac | FLUX + `lora.safetensors` through the mflux CLI |

## On device (iPhone and Mac): Core ML Stable Diffusion

`CoreMLDiffusionEngine` runs Apple's [Core ML Stable Diffusion](https://github.com/apple/ml-stable-diffusion)
pipeline in process. The only network traffic is the download of the model and, if you want to start from a
picture, of its image encoder; prompts and images stay on the device.

```swift
import TonamoxImageGen

let model = CoreMLDiffusionModel.stableDiffusion21Base
if !model.isDownloaded {
    try await model.download { done, total in print(done, "of", total) }   // ~1.07 GB, no account
}

let engine = CoreMLDiffusionEngine()            // .neuralEngine, .automatic memory mode
let output = try await engine.generate(DiffusionRequest(prompt: "a lighthouse at dusk", steps: 20)) { event in
    print(event)                                // .preparingModel, .step(n, of: total), .decoding
}
output.images.first?.image                       // PlatformImage
output.images.first?.fileURL                     // PNG on disk
output.seed                                      // the seed used (random when the request had none)
await engine.unload()                            // free the pipeline; the next run reloads it
```

The **Image** tab of the example apps (TonamoxExample and TonamoxImage) runs this engine. On iOS its segments are
**On device** and **Apple** (Image Playground); on macOS they are **FLUX (mflux)** and **Stable Diffusion (Core ML)**.
A **Model** picker lists the built-in model and every model adopted from Hugging Face, with Ready or Not downloaded
per row; **Find on Hugging Face…** opens a search with a verdict per repo and per folder (see
[Other models from Hugging Face](#other-models-from-hugging-face)). It checks every result and lists first the repos
that run without caveats, then the ones with caveats; **Compatible only**, on at first, hides the ones that would not
run and says how many. Picking a model applies its steps, guidance
and compute unit. The tab asks before downloading and shows the size and license, and offers the negative prompt,
steps, guidance, seed, images per run, compute units and memory mode under **Advanced** (steps 1–50, so few-step
models fit: 4 for turbo-style names, 8 for LCM). Tap an image for its settings and **Share**. The share sheet's
**Save Image** adds the image to Photos only when the app declares `NSPhotoLibraryAddUsageDescription`, which the
example apps do. **Delete** (or **Remove**, when a Hugging Face model is not fully downloaded) drops an adopted model
with its files and selects the built-in one. On a device where the engine can run, **Use this model** (then **Use** in
an alert with the size and license) adds and selects the model and downloads it if that version is not on the device
yet; in the Simulator it only adds and selects it, nothing is downloaded, and the fit verdicts there use the Mac's
memory. The start picture, prompt helpers and history are described in
[The Image tab in the example apps](#the-image-tab-in-the-example-apps).

While the search field is empty, a **Suggested** section comes first (`ImageModelSuggestion.runnable`): five Core ML
repos for general use, photographs, few steps, a smaller download and story illustrations. They were chosen on
2026-12-25 from their file listings, metadata and model cards; by the inspector's rules they run on an iPhone 17 Pro
Max with a 6.0 GB budget, two of them with caveats. None has been run, and none can write readable text in a picture.
The suggestions themselves ask Hugging Face nothing; the search that starts when the screen opens does, and its
results leave out the suggested repos while the section is shown. Opening a row inspects that repo as any other, and
that verdict decides whether **Use this model** is available. **Can't run here yet**
(`ImageModelSuggestion.awaitingEngine`) lists four newer image models that need another engine, so they can't be used
yet. By their cards, ERNIE-Image-Turbo writes readable text and FLUX.2 klein edits pictures; the other two claim
neither. They have no download here, only the reason and a link to the model card, and they start folded under their
count while **Compatible only** is on.

<img src="{{ '/media/screenshots/image-start.png' | relative_url }}" alt="TonamoxImage screen with the On device and Apple segments and a Stable Diffusion model that is not downloaded; a notice says it can't produce images in the Simulator" width="280">

The Image tab in TonamoxImage, in the Simulator, where this engine cannot produce images.

### The model

`CoreMLDiffusionModel.stableDiffusion21Base` is Apple's 6-bit palettized conversion of Stable Diffusion 2.1
base (`apple/coreml-stable-diffusion-2-1-base-palettized`, `split_einsum_v2/compiled`), pinned to revision
`dca5f2fda9c5143c71aded72bbb4ce39f3c2cc9c` so an upstream re-upload cannot change what runs.

- **Download.** 17 files, 1,072,887,285 bytes: the text encoder, Unet and VAE decoder (`.mlmodelc`), plus
  `vocab.json` and `merges.txt`. The VAE encoder is a separate, optional download that only
  [starting from a picture](#starting-from-a-picture) needs. The repo is ungated and no Hugging Face
  token is sent.
- **Storage.** `ModelDownloads.downloadFolder(repoID:revision:folder:include:auth:progress:)` writes to
  `<root>/huggingface/hub/models--apple--coreml-stable-diffusion-2-1-base-palettized/snapshots/main/split_einsum_v2/compiled`
  under `ModelStorage.rootDirectory` (Application Support, excluded from backup; see
  [Where models are stored]({{ '/guide/models' | relative_url }}#where-models-are-stored)), resumes `.partial` files
  and checks each LFS file's SHA-256. A folder an earlier version downloaded into Caches is used from there until
  it is migrated (`resourcesDirectory`). The files can be deleted between runs, so `generate` re-checks
  `isDownloaded` on every call.
  The folder records the revision its files come from, and `isDownloaded` requires the pinned one. Files from
  any other revision, finished or partial, are deleted before the next download.
  TonamoxUI's Downloads list shows every image model as a paused MLX snapshot of its repo. Resume is off there;
  its Delete removes every folder of that repo and does not unload a running image engine.
  `CoreMLDiffusionModel.delete()` removes only the model's own folder, with the image encoder if it is there
  (`ModelDownloads.deleteFolder(repoID:folder:)`).
- **Output.** 512×512 only: the Unet's input shape is fixed. No LoRA.
- **No safety checker.** The repo ships no `SafetyChecker.mlmodelc`, so nothing filters the images. An app
  that ships this needs its own moderation decision.
- **License.** CreativeML Open RAIL++-M, which restricts some uses and requires passing those restrictions on
  to your users. Read it from the [model card](https://huggingface.co/apple/coreml-stable-diffusion-2-1-base-palettized).
- **Quality.** Clearly below FLUX, SDXL or Image Playground; hands and text in images come out poorly.

### Starting from a picture

A request can carry a start image (image-to-image). It needs the model's image encoder, a second download of
about 68 MB for the built-in model.

```swift
if model.supportsStartImage, !model.isImageEncoderDownloaded {
    try await model.downloadImageEncoder { done, total in print(done, "of", total) }   // the model must be downloaded
}

let photo = try DiffusionStartImage(contentsOf: photoURL)   // or (data:); decodes, so not on the main actor
let request = DiffusionRequest(prompt: "a watercolor painting of a harbor", steps: 20,
                               startImage: photo, strength: 0.6)
request.effectiveSteps                                      // 12
let output = try await engine.generate(request)
```

- **Strength.** `strength` (default 0.6) must be above 0 and below 1. A higher value changes the picture more. The
  steps that run are `steps` × `strength`, rounded down: 20 steps at 0.6 run 12. A pair that gives less than one
  step, such as 4 steps at 0.2, throws `.invalidRequest`. Progress counts the steps that run, while
  `DiffusionOutput.steps` is the number requested. Without a start image, `strength` is ignored.
- **The picture.** `DiffusionStartImage` reads any format ImageIO decodes. It applies the EXIF orientation, drops
  the metadata, flattens transparency onto white and scales the picture down to at most 1536 px on its longest
  side. The run uses only the center square, scaled to the model's size. `pngData()` returns the picture without
  metadata, before that crop.
- **Image encoder.** It comes from the model's pinned revision, resumes, and is checked like the rest of the model.
  The model stays usable during the download and after a cancel or a failure. An engine that had already loaded its
  pipeline without the encoder reloads the pipeline for the first start image. To remove the encoder, delete the model.
- **Which models.** `supportsStartImage` is `false` when the folder has no complete `VAEEncoder.mlmodelc`, and for
  models adopted before this version, whose record has no `imageEncoderBytes`. Inspect and adopt the folder again to
  fill it in; the weights are downloaded again only if the repo has a newer commit. A record that gained the size is
  not equal to the old one, so compare models by `id`.
- **Errors.** `.startImageUnsupported`, `.imageEncoderNotDownloaded(sizeBytes:)` and `.startImageUnreadable`.
- **Not verified.** The result of starting from a photo with a real model has not been checked yet: the tests stop
  at the call to the pipeline.

### Other models from Hugging Face

`CoreMLDiffusionInspector` finds Core ML Stable Diffusion repos on Hugging Face and judges each folder for a
device without downloading weights. It reads the repo listing at its current commit, then each candidate
folder's Unet `metadata.json` (about 4 KB), pinned to that commit. `CoreMLDiffusionModel(variant:)` turns a
folder rated **Runs** or **Runs, with caveats** into a model pinned to the same commit.

```swift
import TonamoxCore
import TonamoxImageGen

let inspector = CoreMLDiffusionInspector()
let hits = try await inspector.search("dreamshaper")       // sends the text to huggingface.co
let report = try await inspector.inspect(hits[0].id)        // listing + up to 4 metadata.json probes
guard let best = report.recommended, best.verdict.isRunnable else { return }
let model = try CoreMLDiffusionModel(variant: best)        // throws unless the folder runs
CoreMLDiffusionModelStore.standard.remember(model)         // listed again after a relaunch
try await model.download { done, total in print(done, "of", total) }
let engine = CoreMLDiffusionEngine(model: model, computeUnits: model.preferredComputeUnits)
let output = try await engine.generate(DiffusionRequest(prompt: "a lighthouse at dusk",
                                                        steps: model.recommendedSteps,
                                                        guidanceScale: model.recommendedGuidance))
```

- **Search.** `search(_:limit:)` runs three queries: by the `coreml` tag, by the `core-ml` tag, and by name
  with "coreml" added, so repos with either tag or none show up. A plain word alone would not work: its top
  hits are all diffusers repos. A pasted repository URL searches its id. It keeps only repos whose file names
  show a loadable folder, or a Core ML specific reason they are not supported. An empty query lists the most
  downloaded ones. `hit.verdict(report:inspectionFailed:)` is the best folder's verdict, or `nil` before the repo is
  inspected; `CompatibilityVerdict.sections(of:verdict:)` groups the hits by it, best first. `inspect(_:on:)` takes any
  `owner/repo` or repository URL, listed by the search or not; the Example's finder offers **Inspect** for a pasted one.
- **Suggestions.** `ImageModelSuggestion` is static data, read on the date in `checkedOn`: the repo `id`,
  `displayName`, `purpose`, `licenseSummary` (`licenseName` and `licenseNote`) and `cardURL`. Its `availability`, an
  `ImageModelSuggestion.EngineSupport`, is `.coreML(downloadBytes:acceptsPicture:)` or
  `.missing(reason:filesBytes:statedMemoryGB:)`. A suggestion is not a verdict: pass its `inspectableRepoID`, `nil`
  when no engine can run the model, to `inspect(_:on:)`. `memoryProblem(budgetGB:)` says when the memory stated on the
  card is over a budget, and `removingSuggested(from:)` takes the `runnable` repos out of the search hits.
- **Layout (file names only).** A folder needs `TextEncoder.mlmodelc`, `Unet.mlmodelc` or both
  `UnetChunk1/2.mlmodelc`, `VAEDecoder.mlmodelc`, `vocab.json` and `merges.txt`, each model directory holding
  `coremldata.bin`, `model.mil` and `weights/weight.bin`. When a folder has both the whole Unet and its chunks,
  only the chunks are downloaded, because the pipeline uses them. `SafetyChecker` and ControlNet
  models are never downloaded, and a complete `VAEEncoder.mlmodelc` only when you ask for it (its size is in
  `imageEncoderBytes`). `CoreMLDiffusionLayout` does this.
- **Rules (from `metadata.json`).** `CoreMLDiffusionRules` blocks a Unet converted without classifier-free
  guidance (batch 1), inpainting and instruct-pix2pix Unets, SDXL, stateful Unets, extra inputs such as
  ControlNet residuals, a newer OS than the device runs, non-square output, an fp16 unchunked Unet of 1 GiB or
  more on the iPhone's Neural Engine, v-prediction models, folders at the repo root and gated repos. ORIGINAL
  attention is a caveat: it runs on the GPU. LCM names are a caveat (the runtime has no LCM scheduler);
  turbo, lightning, Hyper-SD, DMD and TCD names set 4 steps and guidance 1.0, LCM 8 and 1.0 (estimates). A
  missing or `other` license, or one marked non-commercial (`nc`) or `community`, is a caveat. When the probe
  was skipped or failed the verdict is **Unknown**, never **Runs**; gated repos are not probed and are
  **Won't run**. Each finding is a `CompatibilityFinding` whose `rule` is its id (`R1`…`R19`, `FIT`).
- **Memory.** The verdict uses the engine's estimate, 2.2× the folder's exact listed bytes, but compares it
  with the device budget (`HardwareAnalyzer.fitLevel(forWeightsBytes:kind: .diffusion, profile:)`): on
  iPhone the app's whole memory limit, on a Mac the Metal working-set limit. The engine compares it with the
  memory free when it loads (`HardwareProfile.availableMemoryBytes()`, which leaves out what the app already
  holds), so a folder rated **Fits** or **Tight** can still be refused with `.insufficientMemory`. The 2.2
  factor was measured on FLUX, not Core ML, so it is an estimate here. fp16 SD 2.x folders (about 2.5 GB)
  come out **Tight** against the `DevicePreset.iPhone17Pro` budget (6.4 GB, a third-party figure); only a run
  on the device shows the real peak.
- **Persistence.** `CoreMLDiffusionModelStore` keeps adopted models in `UserDefaults`. Once
  `TonamoxSharedStorage.configure(appGroup:)` has applied a scope, it keeps them in
  `AuraLocal/image-model-records.json` instead, which every app of the group reads; the first shared access copies
  the app's own records into it once (see
  [Sharing storage between apps]({{ '/guide/models' | relative_url }}#sharing-storage-between-apps-app-group)).
  `all` lists the built-in model first, then the records by display name, and the built-in model is never stored.
  Call `remember(_:)` when a download starts, so a partial download is listed after a relaunch; `forget(_:)` drops
  a record and leaves the files (`delete()` removes them). The model id leaves the revision out, so adopting a
  newer commit of the same folder replaces the record. Adopting the built-in model's own folder gives
  `stableDiffusion21Base` at its pinned revision, since both would share one folder on disk. Files on disk stay
  the source of truth (`isDownloaded`).
- **Deleting.** `CoreMLDiffusionModel.delete()` removes the folder's downloaded and partial files, in the storage
  root, in the app's private root when storage is shared, and in Caches. While a download of the repo holds its
  lock, in this app or another one, it throws `ModelFilesInUseError` and deletes nothing. Core ML keeps its
  compiled copy of a model in a system-managed cache that this does not touch. In one Mac test a GPU
  model with a 0.89 GB download left about 1.9 GB there.
- **What leaves the device.** The search text and repo ids, sent to huggingface.co, and then the download.
  The inspector's requests carry no Hugging Face token, cookie or `Authorization` header, and the download sends
  no token, so gated repos are reported, not opened. Prompts and images stay on the device.
- **Not supported yet.** SDXL (a separate runner and a memory estimate measured on the phone are needed),
  folders at the repo root, repos that ship only `.zip` archives or uncompiled `.mlpackage`s, and Core AI
  `.aimodel`s. The repo's `SafetyChecker` is not downloaded, so images are not filtered. LCM and turbo quality
  under the runtime's DPM-Solver++ is not guaranteed.
- **Unverified on iPhone.** Only Apple's SD 1.5 6-bit folder was run end to end, on a Mac, with the version before start
  pictures. The first Neural Engine compile, latency, peak memory and jetsam for
  each other model are unmeasured on iPhone.

Errors are `CoreMLDiffusionModelError`: `.invalidRepoID`, `.searchFailed`, `.repositoryUnavailable` (a non-2xx
listing, such as 401, 403 or 404, or a listing that is unreadable or has no full commit sha), `.rateLimited`
(HTTP 429, with the seconds to wait when Hugging Face sends them; the Image tab then retries once by itself), `.network`
and `.notRunnable`. Anonymous Hugging Face answers 401 for a repo that does not exist, so a mistyped id reads "not
found, or private"; a gated repo lists fine and gets the R17 finding instead.

### Requests, memory and cancellation

- **Validation.** `DiffusionRequest` takes `steps` 1–50, `guidanceScale` 1–20 and `imageCount` 1–4. An empty
  prompt or an out-of-range value throws `OnDeviceImageGenError.invalidRequest(field:reason:)`; nothing is
  clamped.
- **Prompt length.** The model reads 77 tokens, start and end tokens included, so 75 of your prompt, and ignores the
  rest. `model.promptLength(of:)` returns a `DiffusionPromptLength` (`tokens`, `limit`, `isTruncated`) counted with
  the model's own vocabulary, or `nil` while that is not on disk and on visionOS. The first call parses the
  vocabulary, so call it off the main actor.
- **Seed.** A `nil` seed picks a random one, returned in `DiffusionOutput.seed` and in each `ImageGenResult.seed`.
  The images of one run share it, so getting image 2 of 4 back means running all 4 again with the same settings.
- **Files.** Each image is written as `image-<index>.png`, from 0, into `outputDirectory` (default: a new temporary
  folder). A later run into the same folder writes `image-<index>-2.png`, then `-3`, and never replaces a file. Use
  each result's `fileURL`.
- **Memory gate.** Before loading, the engine estimates the peak as the download size × 2.2
  (`HardwareAnalyzer.peakMemoryGB(forWeightsBytes:kind: .diffusion)`, about 2.36 GB) and throws
  `.insufficientMemory` when `HardwareProfile.availableMemoryBytes()` reports less. On iPhone and iPad,
  unknown memory blocks too (`.insufficientMemory` with 0 available): iOS reports unknown when the app is
  already at its jetsam limit. On a Mac, unknown only means the kernel query failed, and it does not block.
  A downloaded image encoder adds its size × 2.2 to the estimate (about 151 MB for the built-in model) for runs with
  a start image and whenever the models stay loaded. So the first start image can throw `.insufficientMemory` on an
  engine that has already generated from text.
- **Memory mode.** `.automatic` keeps the models loaded between runs (`.resident`) when at least twice the
  estimated peak is free, and otherwise loads each stage on demand (`.lowMemory`, slower). Pass `.resident` or
  `.lowMemory` to choose. In `.lowMemory`, a cancelled or failed run unloads the stage it left loaded.
- **Compute units.** `.neuralEngine` (default) or `.gpu`. There is no CPU-only option: on the CPU this model's
  latents are NaN from the first step, so every image comes out black (measured on macOS). The engine checks
  the latents after every step; NaN or infinity stops the run with `.generationFailed`.
- **Not in the Simulator.** It has no Neural Engine, and the CPU path only gives black images, so `generate`
  throws `.simulatorUnsupported` before loading anything. `engine.unavailability` reports it up front, and
  `.unsupportedPlatform` on visionOS, so a UI can say so before offering the download. Test on a device.
- **One at a time.** A second concurrent `generate` on the same engine throws `.busy`.
- **Cancellation.** Cancelling the calling task stops at the next denoising step and throws
  `CancellationError`. Loading the model and the final decode cannot be interrupted.
- **Background and device conditions.** On iPhone and iPad, moving the app to the background stops the run the same
  way and throws `GenerationInterrupted` (`.appBackgrounded`); while the app is in the background, `generate` throws it
  before loading. On a Mac the background does not stop a run. `CoreMLDiffusionEngine(deviceGuard: DeviceConditions())`
  opts in to the heat, Low Power Mode and battery guard, checked before the run and every `checkInterval` steps; at
  block it throws `GenerationInterrupted` (`.deviceConditions`). With the defaults only critical heat blocks: Low Power
  Mode just warns and the battery is ignored. See
  [Memory]({{ '/guide/memory' | relative_url }}#device-conditions).

Errors are `OnDeviceImageGenError`: `.unsupportedPlatform` (visionOS), `.simulatorUnsupported`,
`.modelNotDownloaded`, `.insufficientMemory`, `.invalidRequest`, `.startImageUnsupported`,
`.imageEncoderNotDownloaded`, `.startImageUnreadable`, `.busy`, `.modelLoadFailed`, `.generationFailed`,
`.filteredBySafetyChecker`, `.imagePlaygroundUnavailable` and `.consentDeclined`. Each has an `errorDescription` and
a `recoverySuggestion`.

### Performance (estimated, not measured on A19)

| | Estimate | Basis |
|--|----------|-------|
| Warm run, 512×512, 20 steps, iPhone 17 Pro / Pro Max | ~5–10 s | Apple measured 7.9 s on iPhone 14 Pro Max (6-bit weights, fp16 activations, `SPLIT_EINSUM_V2`, Neural Engine); Apple says low-memory mode added up to 2 s |
| First run on a device | up to a few minutes | Core ML prepares the model for the Neural Engine once and caches the result |
| Peak memory | ~1.5–2.5 GB | the 2.2× heuristic; a third-party figure puts an app's limit on a 12 GB iPhone at about 6.4 GB with both increased-memory entitlements |
| iOS Simulator | no images | no Neural Engine, and on the CPU the latents are NaN; the engine throws `.simulatorUnsupported` |

### Dependency

`TonamoxImageGen` links `StableDiffusion` from `apple/ml-stable-diffusion`, pinned `exact: "1.1.1"` on iOS, macOS
and Mac Catalyst (1.1.1 declares no visionOS, where the engine throws `.unsupportedPlatform`). It is exact
because upstream `main` pins `swift-transformers` 0.1.8, which conflicts with Tonamox's 1.3 floor. It adds
one pin to a downstream resolve, `ml-stable-diffusion`. The `swift-argument-parser` its CLI target uses is
already in the graph through LocalLLMClient. Tonamox's own lockfile gained both.
Apple presents Core AI as Core ML's successor, so expect a migration later.

## Apple Image Playground

`ImagePlaygroundPolicy` holds the settings for presenting Apple's `imagePlaygroundSheet`. Tonamox does not
generate through Image Playground; the sheet is Apple's UI and pipeline.

```swift
import ImagePlayground
import TonamoxImageGen

content
    .imagePlaygroundSheet(isPresented: $presenting, concept: prompt) { url in /* move the file */ }
    // Always pass the list: the default `in:` is `.all`, which includes the ChatGPT style.
    .imagePlaygroundGenerationStyle(ImagePlaygroundPolicy.defaultStyle, in: ImagePlaygroundPolicy.allowedStyles)
```

- **Styles.** `allowedStyles` is animation, illustration and sketch. `.externalProvider` (ChatGPT) is never
  offered.
- **Where it runs.** `ImagePlaygroundPolicy.processing` follows Apple's statements: on device before OS 27
  (for every style except the external provider), Private Cloud Compute from OS 27, with daily limits. It
  reads the OS major version, so the same rule applies on iOS, macOS and visionOS. No API reports it per
  request. When `processing.leavesDevice` is true, ask the user before every presentation; the example
  does, and declining sends nothing and shows `.consentDeclined`.
- **Options.** On iOS, macOS and visionOS 26.4+, `.imagePlaygroundOptions(ImagePlaygroundPolicy.options)`
  turns personalization off.
- **Availability.** `supportsImagePlayground` is a single Bool, so the reason it is false (Apple Intelligence
  off, region, language, device, Simulator) cannot be told apart.
- **Not used: `ImageCreator`.** It is deprecated in iOS 27, its initializer throws `notSupported` there, and
  Apple says it will not compile at the public release, which would break every integrator's build.

## FLUX via mflux (macOS)

`MFluxEngine` adds **FLUX** text-to-image with easy `lora.safetensors` loading. It runs
[mflux](https://github.com/filipstrand/mflux) (FLUX on Apple MLX) as a **subprocess**.

### Why FLUX stays on macOS

FLUX is a ~12B-parameter diffusion model. A Swift package cannot embed the Python runtime mflux
needs, so `TonamoxImageGen` locates and execs an already-installed `mflux-generate`. Consequences,
stated plainly:

- **macOS only.** Off macOS the API exists but `MFluxEngine.isAvailable == false` and `generate`
  throws `.unsupportedPlatform`. The quantized weights alone are 6.8–9.2 GB and the peak is about twice
  that, far beyond an iPhone app's memory limit; use `CoreMLDiffusionEngine` there.
- **Non-sandboxed only.** The macOS App Sandbox blocks exec-ing an external CLI, so this serves the
  `tonamox` CLI and non-sandboxed apps (the Example has `ENABLE_APP_SANDBOX = NO`) — not App-Store
  sandboxed apps. An in-process, sandbox-safe Swift engine (`flux.swift`) is **not** available: it
  pins `swift-transformers 0.1.x` while Tonamox is on `1.3.x` — an unresolvable dependency conflict.

### Prerequisites

**1. Install mflux** (one-time). The Example app has an **Install mflux** button that runs this:

```bash
uv tool install mflux
```

**2. Pick a model that downloads.** The bare `schnell` / `dev` aliases point at black-forest-labs'
**gated** HuggingFace repos — they return `401` without a login and an accepted license. The easy
path is an **ungated pre-quantized** repo, which downloads with no auth:

- `dhairyashil/FLUX.1-schnell-mflux-4bit` (4-bit, ~9 GB)
- `dhairyashil/FLUX.1-schnell-mflux-8bit` (8-bit)

> Using an alias with `--quantize` downloads the **full** model (tens of GB) and quantizes on load;
> a pre-quantized repo downloads only the quantized weights. This is what the defaults do:
> `ImageGenRequest(prompt:)` and `tonamox imagegen "…"` use `model: "schnell"` with `quantize: 4`, so
> always pass an ungated repo in `model` (`--model`) plus `baseModel` (`--base-model`).

### Swift

```swift
import TonamoxImageGen

let engine = MFluxEngine()
guard engine.isAvailable else { /* macOS + mflux required */ return }

let result = try await engine.generate(ImageGenRequest(
    prompt: "a red fox in snow, cinematic lighting",
    model: "dhairyashil/FLUX.1-schnell-mflux-4bit",
    baseModel: "schnell",          // required for custom repos; omit for the bare aliases
    steps: 4,
    seed: 42,
    lowRAM: false,                 // true trades speed for a smaller peak
    loras: [LoRA(url: loraURL, scale: 0.9)]
))
result.image     // PlatformImage
result.fileURL   // PNG on disk
result.seed      // the seed used, also when the request had none
```

- **Size.** `width` and `height` default to 1024. FLUX sides are multiples of 16; mflux 0.18.0 rounds other
  values down.
- **Files.** Each run writes `image-<seed>-<UUID>.png` into `outputDirectory` (default: a new temporary folder), so
  runs into one folder never collide.
- **Cancellation.** Cancelling the task asks mflux to stop and kills it after 5 seconds if it has not. The call
  throws `CancellationError` once the process is gone. A cancelled or failed run leaves no PNG.
- **Metadata.** mflux 0.18.0 writes the prompt, the seed and the full paths of the LoRA files inside every PNG.
  `MFluxEngine(removesMetadata: true)` rewrites the file with the pixels only; the default is `false`.

Errors are typed (`ImageGenError`): `.engineNotFound(installHint:)`, `.loraNotFound`,
`.unsupportedPlatform`, `.generationFailed`, `.outputMissing`.

Cancellation, file names and metadata were tested with stand-ins for mflux; the real one has not been run with this
version.

### CLI

```bash
tonamox imagegen "a red fox in snow" \
  --model dhairyashil/FLUX.1-schnell-mflux-4bit --base-model schnell \
  --lora /path/to/style.safetensors --lora-scale 0.9 \
  --width 768 --height 1024 --steps 4 --seed 42
```

`tonamox imagegen` flags: `--model`, `--base-model`, `--width`, `--height`, `--steps`, `--seed`, `--quantize` and
`--low-ram` are checked and passed to mflux. `--width` and `--height` take a multiple of 16 from 256 to 2048 (default
1024). `--lora <file>` is repeatable, and `--lora-scale S` sets the scale of the `--lora` before it; they become
mflux's `--lora-paths`/`--lora-scales`. `--out <dir>` picks the folder (default: a temporary one). The CLI prints the
PNG's path on stdout and the seed on stderr, and keeps mflux's metadata, so the file you share shows your prompt and
LoRA paths. Exit codes and Ctrl-C are in the
[CLI guide]({{ '/guide/cli' | relative_url }}#commands).

### Performance (measured)

M1 Pro (32 GB), schnell 4-bit, 1024×1024, 4 steps:

| Metric | Value |
|--------|-------|
| Peak memory footprint | **≈ 20 GB** (runtime peak, not the ~9 GB on-disk size) |
| Speed | **≈ 25 s/step → ~100 s** diffusion; ~2–3 min/image with model load |
| First-run download | ~9 GB (pre-quantized), network-bound |

It fits a 32 GB Mac but runs best **exclusively** — the ~20 GB peak presses the ~21.5 GB Metal wired
limit, so don't co-load an LLM. Lower resolution (512×512) is substantially faster.

## Image history

`ImageHistoryStore` keeps generated images on the device with what is needed to repeat them. It works with any of
the engines. Nothing is saved unless you call it. This saves the run of
[Starting from a picture](#starting-from-a-picture):

```swift
let store = ImageHistoryStore.standard
let finishedAt = Date()                              // one date per run keeps its images in order
for (index, result) in output.images.enumerated() {
    let record = ImageHistoryRecord(
        createdAt: finishedAt, engine: .coreML, modelID: model.id, modelName: model.displayName,
        modelRevision: model.revision, prompt: request.prompt, finalPrompt: request.prompt,
        steps: request.steps, guidance: Double(request.guidanceScale), seed: result.seed,
        imageIndex: index, imageCount: request.imageCount,
        width: model.imageSide, height: model.imageSide, strength: request.strength)
    try await store.save(record, imageAt: result.fileURL, startImagePNG: photo.pngData())
}

let records = await store.records()                  // newest first
if let newest = records.first {
    let picture = store.imageURL(for: newest)        // only builds a path: no await
    try await store.delete(id: newest.id)
}
let bytes = await store.totalBytes()
try await store.deleteAll()
```

- **Where.** `.standard` uses the app's own `Application Support/<bundle id>/ImageHistory`, never the App Group.
  `ImageHistoryStore(directory:)` takes another folder. The folder is excluded from backup.
- **What.** One folder per image: the PNG, the start picture if there was one, and `record.json` with the prompt as
  typed and as sent, model, revision, seed and settings. A PNG is copied as it is, metadata included; other formats
  are converted to PNG. For a run without a start picture, pass `nil` as `startImagePNG` and leave out `strength`.
- **No automatic removal.** There is no limit on the number of images. Show `totalBytes()` and offer to delete.
- **Locked device.** The files ask iOS for the "complete unless open" protection class, so they can't be read while
  the device is locked. `records()` leaves out what it can't read: call it again when the app becomes active. Not
  checked on an iPhone.
- **Text on the picture.** Stable Diffusion 1.x and 2.x can't write legible letters, so draw them over the finished
  image: `try PictureCaption("Madrid, 2026")?.pngData(over: file)` returns a copy with one very small line in the
  bottom right corner, outlined so it reads over dark and bright parts. The copy is an upright PNG with the file's
  metadata. It decodes the whole picture, so call it off the main actor; `drawn(on:)` does the same with a `CGImage`.
  Blank text gives a `nil` caption, and in `PictureCaption.text` line breaks are spaces. A line wider than half the
  picture is drawn up to 15 % smaller, and if it still doesn't fit, its end becomes "…"; `isTruncated(width:height:)`
  tells before drawing. The stored PNG stays clean and `ImageHistoryRecord.caption` keeps the text;
  `setCaption(_:of:)` changes it later, or removes it with `nil`. App versions without this field still list the image
  and leave the text out.
- **Engine.** `ImageHistoryRecord.Engine` is `.coreML`, `.flux`, `.imagePlayground` or `.unknown(String)`, for
  records a newer version wrote.

## The Image tab in the example apps

- **Start picture (Core ML only).** Choose it from Photos (iOS) or a file; only its center square is used.
  **How much to change** goes from 5 to 95 % and shows how many steps will run. The section offers the image encoder,
  with its size, and asks before downloading it. With a picture chosen, **Generate** is off, with the reason below it,
  while the encoder is missing, the model can't start from a picture or the settings would run no step. A model added
  with an older version says that it can't start from a picture; add it again from **Find on Hugging Face…**.
- **Prompt helpers (Core ML only).** The style preset and the choices under **Light, framing, lens, mood** only
  add words to the prompt, and **Text sent to the model** shows the result. A warning appears when it is longer than
  the model reads. The added words go last, so they are the first to be ignored.
- **Text on the picture.** Optional, one short line that the app, not the model, writes very small in the bottom right
  corner. Type it before generating with Core ML, or add, change and remove it later in the details of any image in
  the list. The large picture and what you share have the text; thumbnails and the stored file don't, which is also
  the file that **Reveal in Finder** shows on the Mac. **Use these settings** brings it back for Core ML images; the
  FLUX and Apple panes say that they don't keep it. Don't use a shared copy as a start picture: the model would turn
  its letters into symbols.
- **History.** The images of every engine share one list. **Save to history** is on by default. With it off, new
  images are marked **Not saved**: they leave the list when the app closes, and their files are deleted at the latest
  when it opens again. **Use these settings** fills the form and says what it could not restore. **Generate again**
  repeats the run with its seed, all of its images included. **Delete all saved images…** leaves the unsaved ones
  alone.
- **Image Playground.** The history keeps only the prompt and style sent to Apple's sheet, which reports no seed, so
  **Generate again** is off for those images.
- **Leaving the app.** On iPhone and iPad, leaving the app or locking the screen stops an on-device run. A notice,
  **The image was not finished**, then offers **Generate again**, which starts over from the first step with the same
  settings and seed. The offer is lost if iOS closes the app. The screen is kept on during a run. On the Mac a run
  goes on in the background and after its window is closed.
- **FLUX pane (Mac).** It has **Cancel**, width and height from 256 to 2048 in steps of 64, and shows the seed of each
  run. Its images go to the same history, without mflux's metadata. LoRA files are not kept there: add them again to
  repeat an image. Quitting the app asks mflux to stop.

On an iPhone these screens loaded the built-in model in about a minute on the first run; the resulting image has not
been checked. Closing the window during a run has not been tried on a Mac.

## Finding a model that fits (compatibility filter)

`HuggingFaceSearch` searches HF, and `ModelCompatibilityChecker` says whether a result runs on **this**
machine — for a diffusion pipeline it sizes every `.safetensors` and applies the peak multiplier below (see
[Finding compatible models]({{ '/guide/models' | relative_url }}#finding-compatible-models)). The Example's Image tab (FLUX, macOS) has
**Search HuggingFace…**, with an **Only what runs** toggle, gated/kind badges, and a **Use** button that fills
in the model.

```swift
let checker = ModelCompatibilityChecker()
let hits = try await HuggingFaceSearch.search("flux schnell mflux", sort: .downloads)
for hit in hits {
    let report = await checker.check(hit.id, on: .thisDevice())
    print(hit.id, hit.gated ? "(gated)" : "", report.status.label, report.bestFit?.summary ?? "")
}
```

**Why `kind` matters.** Judging a download by its on-disk size is misleading for image models:

| Kind | Peak RAM vs weights | Can layer-stream |
|------|--------------------|------------------|
| `.llm` | ~1.15× (weights + overhead + KV) | yes |
| `.diffusion` | **~2.2×** (text encoder + VAE + activations co-resident) | no |

The 2.2× is measured, not assumed — FLUX schnell 4-bit is 9.2 GB on disk and peaks ~20 GB. Validated
against the live repo: 8.9 GB of `.safetensors` → estimated 19.7 GB peak vs ~20 GB measured. So a 6.8 GB
FLUX correctly reads **too large** on a Mac with a 13 GB budget (its Metal working-set limit, not its free
memory), **good** with ~20 GB and **excellent** only from ~25 GB — where naive size-based math would have
called it "excellent" every time.

`hit.gated` flags repos that need a HuggingFace login (black-forest-labs' FLUX repos are gated) so you
can pick an ungated mirror instead.

## LoRA notes

`TonamoxImageGen` accepts **local `.safetensors` files only** (a missing path throws
`ImageGenError.loraNotFound`); download a Hugging Face LoRA first. Multiple LoRAs each take a scale. mflux
also ships curated styles (`--lora-style`) and a `mflux-lora-library` / `mflux-train` toolchain for
building your own — outside `TonamoxImageGen`'s scope, which is loading, not training.
