---
layout: docs
title: 图像生成
description: "在iPhone和Mac上使用Core ML Stable Diffusion从文本或图片生成图像，经同意后使用Apple的图乐园（Image Playground），并在macOS上通过mflux使用FLUX + lora.safetensors。"
lang: zh-Hans
source_rev: 742c58c181b681fdabe5e8b6bceea04b47ce8b3e
source_hash: 2aee6998c9a79f4e
source_date: "2026-12-25"
search_exclude: true
---

# 图像生成 + LoRA
{: id="image-generation--lora" }

`TonamoxImageGen`包含两个引擎和一个策略：

| 途径 | 平台 | 运行位置 | 备注 |
|------|-----------|---------------|-------|
| `CoreMLDiffusionEngine` | iOS、macOS | 本设备 | 可以只用提示词，也可以用提示词加一张图片。内置Stable Diffusion 2.1 base（512×512，一次性下载约1.07 GB），或Hugging Face上`CoreMLDiffusionInspector`接受的Core ML SD 1.x/2.x文件夹 |
| Apple的图乐园（Image Playground，`ImagePlaygroundPolicy`） | iOS 18.4+、macOS 15.4+、visionOS 2.4+（示例App仅在iOS上使用） | OS 27之前在设备端；从OS 27起在Apple的服务器上 | Apple的面板；Tonamox只设置其风格和选项 |
| `MFluxEngine` | macOS | 本机Mac | 通过mflux CLI使用FLUX + `lora.safetensors` |

## 在设备端（iPhone和Mac）：Core ML Stable Diffusion
{: id="on-device-iphone-and-mac-core-ml-stable-diffusion" }

`CoreMLDiffusionEngine`在进程内运行Apple的[Core ML Stable Diffusion](https://github.com/apple/ml-stable-diffusion)流水线。网络流量只来自下载：模型本身，以及从图片开始生成时所需的图像编码器；提示词和图像留在设备上。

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

示例App（TonamoxExample和TonamoxImage）的“**Image**”标签页运行此引擎。在iOS上，它的分段为“**On device**”和“**Apple**”（图乐园）；在macOS上为“**FLUX (mflux)**”和“**Stable Diffusion (Core ML)**”。“**Model**”选择器列出内置模型和从Hugging Face采用的每个模型，每行显示Ready或Not downloaded；“**Find on Hugging Face…**”会打开搜索，并针对每个仓库和每个文件夹给出结论（请参阅[Hugging Face上的其他模型](#other-models-from-hugging-face)）。它会检查所有结果，先列出可以正常运行的仓库，再列出运行时有注意事项的仓库；“**Compatible only**”默认开启，会隐藏无法运行的仓库并显示其数量。选择一个模型会应用其步数、引导系数（guidance）和计算单元。该标签页会在下载前询问，并显示大小和许可证；在“**Advanced**”下提供负面提示词、步数、引导系数、种子、每次运行的图像数量、计算单元和内存模式（步数为1–50，因此也适合步数较少的模型：turbo类名称为4，LCM为8）。轻点图像可查看其设置，并可使用“**Share**”。只有当App声明了`NSPhotoLibraryAddUsageDescription`时，共享面板中的“**存储图像**”（Save Image）才会将图像添加到“照片”，示例App已声明。“**Delete**”（如果Hugging Face模型未完整下载，则为“**Remove**”）会移除所采用的模型及其文件，并选择内置模型。在引擎能够运行的设备上，“**Use this model**”（随后在显示大小和许可证的提示中选择“**Use**”）会添加并选择该模型，如果设备上还没有该版本，则会下载它；在模拟器中，它只添加并选择模型，不会下载任何内容，而且那里的内存适配结论使用的是Mac的内存。起始图像、提示词辅助选项和历史记录请参阅[示例App的Image标签页](#the-image-tab-in-the-example-apps)。

搜索栏为空时，最先显示“**Suggested**”部分（`ImageModelSuggestion.runnable`）：五个Core ML仓库，分别适合一般用途、照片、较少步数、较小的下载和故事插图。它们是在2026-12-25根据文件列表、元数据和模型卡片挑选的；按照检查器的规则，它们可在内存预算为6.0 GB的iPhone 17 Pro Max上运行，其中两个有注意事项。这些模型都没有实际运行过，也都无法在图像中写出可读的文字。建议列表本身不会向Hugging Face请求任何内容；打开界面时开始的搜索则会，而且在显示该部分期间，搜索结果会略去建议的仓库。打开某一行会像检查其他仓库一样检查该仓库，并由得出的结论决定“**Use this model**”是否可用。“**Can't run here yet**”（`ImageModelSuggestion.awaitingEngine`）列出四个较新的图像模型，它们需要另一种引擎，因此目前还无法使用。根据模型卡片，ERNIE-Image-Turbo可写出可读的文字，FLUX.2 klein可编辑图像；另外两个没有声明这两种能力。它们在此处没有下载选项，只有原因和指向模型卡片的链接；“**Compatible only**”打开时，它们一开始是折叠的，只显示数量。

<img src="{{ '/media/screenshots/image-start.png' | relative_url }}" alt="TonamoxImage界面，包含On device和Apple两个分段，以及一个未下载的Stable Diffusion模型；一条提示说明它在模拟器中无法生成图像" width="280">

模拟器中TonamoxImage的Image标签页，此引擎在模拟器中无法生成图像。

### 模型
{: id="the-model" }

`CoreMLDiffusionModel.stableDiffusion21Base`是Apple对Stable Diffusion 2.1 base的6位调色板化（palettized）转换版本（`apple/coreml-stable-diffusion-2-1-base-palettized`，`split_einsum_v2/compiled`），固定到修订版本`dca5f2fda9c5143c71aded72bbb4ce39f3c2cc9c`，因此上游重新上传不会改变实际运行的内容。

- **下载**。17个文件，共1,072,887,285字节：文本编码器、Unet和VAE解码器（`.mlmodelc`），以及`vocab.json`和`merges.txt`。VAE编码器是单独的可选下载，只有[从图片开始生成](#starting-from-a-picture)时才需要。该仓库不限制访问，也不会发送Hugging Face令牌。
- **储存空间**。`ModelDownloads.downloadFolder(repoID:revision:folder:include:auth:progress:)`写入`ModelStorage.rootDirectory`（Application Support，不包含在备份内；请参阅[模型的存储位置]({{ '/guide/models' | relative_url }}#where-models-are-stored)）下的`<root>/huggingface/hub/models--apple--coreml-stable-diffusion-2-1-base-palettized/snapshots/main/split_einsum_v2/compiled`，从`.partial`文件继续下载，并检查每个LFS文件的SHA-256。较早版本下载到Caches中的文件夹会在原处继续使用，直到迁移为止（`resourcesDirectory`）。这些文件可能会在两次运行之间被删除，因此`generate`每次调用时都会重新检查`isDownloaded`。该文件夹会记录其文件来自哪个修订版本，而`isDownloaded`要求必须是所固定的版本。来自任何其他修订版本的文件，无论是否下载完成，都会在下一次下载之前删除。TonamoxUI的“下载”列表将每个图像模型显示为其仓库的一个已暂停的MLX快照。在那里“继续”不可用；其“删除”会移除该仓库的所有文件夹，并且不会卸载正在运行的图像引擎。`CoreMLDiffusionModel.delete()`只移除该模型自己的文件夹，如果其中有图像编码器，也会一并移除（`ModelDownloads.deleteFolder(repoID:folder:)`）。
- **输出**。仅512×512：Unet的输入形状是固定的。不支持LoRA。
- **没有安全检查器**。该仓库不提供`SafetyChecker.mlmodelc`，因此没有任何机制过滤图像。发布此功能的App需要自行决定如何审核内容。
- **许可证**。CreativeML Open RAIL++-M，它限制某些用途，并要求你将这些限制同样施加于你的用户。请在[模型卡片](https://huggingface.co/apple/coreml-stable-diffusion-2-1-base-palettized)中阅读。
- **质量**。明显低于FLUX、SDXL或图乐园；图像中的手和文字效果较差。

### 从图片开始生成
{: id="starting-from-a-picture" }

请求可以附带一张起始图像（图生图，image-to-image）。这需要模型的图像编码器，须另行下载；内置模型的编码器约为68 MB。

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

- **强度**。`strength`（默认为0.6）必须大于0且小于1。值越大，图片的改动越大。实际运行的步数为`steps` × `strength`，向下取整：20步、强度0.6时运行12步。如果两者的组合不足一步，例如4步、强度0.2，则会抛出`.invalidRequest`。进度按实际运行的步数计算，而`DiffusionOutput.steps`是请求的步数。没有起始图像时，`strength`会被忽略。
- **图片**。`DiffusionStartImage`可读取ImageIO能够解码的任何格式。它会应用EXIF方向、去除元数据、将透明部分合并到白色背景上，并将图片缩小到最长边不超过1536 px。运行时只使用中央的正方形区域，并将其缩放到模型的尺寸。`pngData()`返回不含元数据的图片，且尚未进行该裁剪。
- **图像编码器**。它来自模型所固定的修订版本，可以继续下载，并与模型的其余部分一样接受检查。在下载期间以及取消或失败之后，模型仍可使用。如果引擎在没有编码器时就已加载流水线，则会在首次使用起始图像时重新加载流水线。如需移除编码器，请删除模型。
- **哪些模型支持**。如果文件夹中没有完整的`VAEEncoder.mlmodelc`，`supportsStartImage`为`false`；在此版本之前采用的模型也是如此，因为其记录中没有`imageEncoderBytes`。重新检查并采用该文件夹即可补上这一项；只有当仓库有更新的提交时，才会重新下载权重。补上大小后的记录与旧记录不相等，因此请按`id`比较模型。
- **错误**。`.startImageUnsupported`、`.imageEncoderNotDownloaded(sizeBytes:)`和`.startImageUnreadable`。
- **未经验证**。使用真实模型从照片开始生成的结果尚未检查：测试只进行到调用流水线为止。

### Hugging Face上的其他模型
{: id="other-models-from-hugging-face" }

`CoreMLDiffusionInspector`在Hugging Face上查找Core ML Stable Diffusion仓库，并针对某台设备判断每个文件夹，无需下载权重。它读取仓库在当前提交处的文件列表，然后读取每个候选文件夹中Unet的`metadata.json`（约4 KB），并固定到该提交。`CoreMLDiffusionModel(variant:)`会将结论为“**可运行**”（Runs）或“**可运行，但有注意事项**”（Runs, with caveats）的文件夹转换为固定到同一提交的模型。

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

- **搜索**。`search(_:limit:)`运行三个查询：按`coreml`标签、按`core-ml`标签，以及按名称（附加“coreml”）查询，因此带有任一标签或没有标签的仓库都会出现。只用普通词语是行不通的：排在最前面的结果全是diffusers仓库。粘贴仓库URL时，会搜索其id。它只保留文件名表明存在可加载文件夹的仓库，或文件名表明因某个Core ML特有的原因而不受支持的仓库。空查询会列出下载次数最多的仓库。`hit.verdict(report:inspectionFailed:)`返回最佳文件夹的结论，在检查仓库之前返回`nil`；`CompatibilityVerdict.sections(of:verdict:)`按该结论对结果分组，最好的排在最前。`inspect(_:on:)`接受任何`owner/repo`或仓库URL，无论搜索是否列出；对于粘贴的仓库，示例App的查找界面会提供“**Inspect**”。
- **建议的模型**。`ImageModelSuggestion`是静态数据，在`checkedOn`所示的日期读取：仓库的`id`、`displayName`、`purpose`、`licenseSummary`（`licenseName`和`licenseNote`）以及`cardURL`。它的`availability`类型为`ImageModelSuggestion.EngineSupport`，值为`.coreML(downloadBytes:acceptsPicture:)`或`.missing(reason:filesBytes:statedMemoryGB:)`。建议并不是结论：请将其`inspectableRepoID`传给`inspect(_:on:)`；没有引擎能运行该模型时，它为`nil`。`memoryProblem(budgetGB:)`说明模型卡片所述的内存何时超出预算，`removingSuggested(from:)`从搜索结果中去掉`runnable`中的仓库。
- **布局（仅根据文件名）**。文件夹需要包含`TextEncoder.mlmodelc`、`Unet.mlmodelc`或两个`UnetChunk1/2.mlmodelc`、`VAEDecoder.mlmodelc`、`vocab.json`和`merges.txt`，并且每个模型目录都包含`coremldata.bin`、`model.mil`和`weights/weight.bin`。如果文件夹同时包含完整的Unet及其分块，则只下载分块，因为流水线使用的是分块。`SafetyChecker`和ControlNet模型从不下载，完整的`VAEEncoder.mlmodelc`则只在你要求时下载（其大小见`imageEncoderBytes`）。这项工作由`CoreMLDiffusionLayout`完成。
- **规则（根据`metadata.json`）**。`CoreMLDiffusionRules`会阻止以下情况：转换时未包含无分类器引导（classifier-free guidance）的Unet（batch为1）、图像修补（inpainting）和instruct-pix2pix的Unet、SDXL、有状态的Unet、ControlNet残差等额外输入、要求的OS版本高于设备所运行的版本、非正方形输出、在iPhone的神经网络引擎（Neural Engine）上使用1 GiB或更大的未分块fp16 Unet、v-prediction模型、位于仓库根目录的文件夹，以及访问受限的仓库。ORIGINAL注意力属于注意事项：它在GPU上运行。LCM名称属于注意事项（运行时没有LCM调度器）；turbo、lightning、Hyper-SD、DMD和TCD名称会将步数设为4，引导系数设为1.0，LCM则为8和1.0（估算值）。许可证缺失或为`other`，或者标为非商业（`nc`）或`community`，属于注意事项。如果探测被跳过或失败，结论为“**未知**”（Unknown），绝不会是“**可运行**”；访问受限的仓库不会被探测，结论为“**无法运行**”（Won't run）。每项检查结果都是一个`CompatibilityFinding`，其`rule`为它的id（`R1`…`R19`、`FIT`）。
- **内存**。结论使用引擎的估算值，即文件夹所列确切字节数的2.2倍，但会将其与设备预算比较（`HardwareAnalyzer.fitLevel(forWeightsBytes:kind: .diffusion, profile:)`）：在iPhone上为App的全部内存上限，在Mac上为Metal工作集上限。引擎则将其与加载时的可用内存比较（`HardwareProfile.availableMemoryBytes()`，不包括App已占用的内存），因此评为“**Fits**”或“**Tight**”的文件夹仍可能被拒绝，并抛出`.insufficientMemory`。2.2这一系数是在FLUX上实测的，而不是在Core ML上，因此在这里只是估算值。相对于`DevicePreset.iPhone17Pro`的预算（6.4 GB，第三方数据），fp16 SD 2.x文件夹（约2.5 GB）的结果为“**Tight**”；只有在设备上运行才能得出真实的峰值。
- **持久化**。`CoreMLDiffusionModelStore`将采用的模型保存在`UserDefaults`中。`TonamoxSharedStorage.configure(appGroup:)`应用某个作用域之后，则改为保存在`AuraLocal/image-model-records.json`中，群组中的每个App都会读取该文件；首次访问共享位置时，会将App自己的记录一次性拷贝到其中（请参阅[在App之间共享储存空间]({{ '/guide/models' | relative_url }}#sharing-storage-between-apps-app-group)）。`all`先列出内置模型，然后按显示名称列出各条记录；内置模型从不存储。请在下载开始时调用`remember(_:)`，这样未完成的下载在重新启动后仍会列出；`forget(_:)`会移除记录并保留文件（`delete()`会移除文件）。模型id不包含修订版本，因此采用同一文件夹的较新提交会替换原有记录。采用内置模型自己的文件夹时，得到的是固定在其修订版本的`stableDiffusion21Base`，因为两者在磁盘上会共用一个文件夹。是否已下载始终以磁盘上的文件为准（`isDownloaded`）。
- **删除**。`CoreMLDiffusionModel.delete()`会移除该文件夹中已下载和未下载完的文件，范围包括储存空间的根目录、共享储存空间时App的私有根目录，以及Caches。如果该仓库的某个下载正持有锁，无论是在此App还是其他App中，它都会抛出`ModelFilesInUseError`，并且不删除任何内容。Core ML会将模型的编译副本保存在由系统管理的缓存中，此操作不会触及该缓存。在一次Mac测试中，一个下载大小为0.89 GB的GPU模型在其中留下了约1.9 GB。
- **离开设备的内容**。搜索文本和仓库id会发送到huggingface.co，随后是下载。检查器的请求不带Hugging Face令牌、cookie或`Authorization`头，下载也不发送令牌，因此访问受限的仓库只会被报告，不会被打开。提示词和图像留在设备上。
- **尚不支持**。SDXL（需要单独的运行程序，以及在手机上实测的内存估算）、位于仓库根目录的文件夹、只提供`.zip`归档或未编译`.mlpackage`的仓库，以及Core AI的`.aimodel`。仓库的`SafetyChecker`不会被下载，因此图像不经过滤。LCM和turbo在运行时的DPM-Solver++下的质量不作保证。
- **未在iPhone上验证**。端到端运行过的只有Apple的SD 1.5 6位文件夹，而且是在Mac上，使用的是加入起始图像之前的版本。对于其他每个模型，神经网络引擎的首次编译、延迟、内存峰值和jetsam均未在iPhone上实测。

错误类型为`CoreMLDiffusionModelError`：`.invalidRepoID`、`.searchFailed`、`.repositoryUnavailable`（文件列表返回非2xx状态，例如401、403或404，或者列表无法读取或没有完整的提交sha）、`.rateLimited`（HTTP 429；Hugging Face提供等待时间时会附带秒数，此时Image标签页会自动重试一次）、`.network`和`.notRunnable`。对于不存在的仓库，Hugging Face会对匿名请求返回401，因此输错的id会显示“not found, or private”；访问受限的仓库可以正常列出，得到的则是R17检查结果。

### 请求、内存和取消
{: id="requests-memory-and-cancellation" }

- **验证**。`DiffusionRequest`接受的`steps`为1–50，`guidanceScale`为1–20，`imageCount`为1–4。提示词为空或值超出范围时，会抛出`OnDeviceImageGenError.invalidRequest(field:reason:)`；不会将任何值调整到范围内。
- **提示词长度**。模型读取77个token，其中包括起始和结束token，因此你的提示词最多占75个，其余部分会被忽略。`model.promptLength(of:)`返回一个`DiffusionPromptLength`（`tokens`、`limit`、`isTruncated`），按模型自己的词汇表计数；如果词汇表尚未在磁盘上，或在visionOS上，则返回`nil`。首次调用会解析词汇表，因此请不要在主actor上调用。
- **种子**。种子为`nil`时会随机选取一个，并在`DiffusionOutput.seed`和每个`ImageGenResult.seed`中返回。同一次运行的所有图像共用该种子，因此要重新得到4张中的第2张，就需要用相同的设置把4张全部重新运行一遍。
- **文件**。每张图像以`image-<index>.png`为名写入`outputDirectory`（默认为一个新的临时文件夹），编号从0开始。之后再运行并写入同一文件夹时，会写入`image-<index>-2.png`，然后是`-3`，绝不会替换已有文件。请使用每个结果的`fileURL`。
- **内存检查**。加载之前，引擎将峰值估算为下载大小 × 2.2（`HardwareAnalyzer.peakMemoryGB(forWeightsBytes:kind: .diffusion)`，约2.36 GB），如果`HardwareProfile.availableMemoryBytes()`报告的值更小，则抛出`.insufficientMemory`。在iPhone和iPad上，内存未知时也会阻止（`.insufficientMemory`，可用内存为0）：App已达到其jetsam上限时，iOS会报告未知。在Mac上，未知只表示内核查询失败，不会阻止运行。对于使用起始图像的运行，以及模型保持已加载的情况，已下载的图像编码器会将其大小 × 2.2计入估算值（内置模型约为151 MB）。因此，在已经从文本生成过图像的引擎上，首次使用起始图像时可能会抛出`.insufficientMemory`。
- **内存模式**。如果可用内存至少为估算峰值的两倍，`.automatic`会在两次运行之间保持模型已加载（`.resident`），否则按需加载每个阶段（`.lowMemory`，速度较慢）。如需自行选择，请传入`.resident`或`.lowMemory`。在`.lowMemory`下，运行被取消或失败时，会卸载仍处于加载状态的阶段。
- **计算单元**。`.neuralEngine`（默认）或`.gpu`。没有仅使用CPU的选项：在CPU上，此模型的潜变量（latents）从第一步起就是NaN，因此每张图像都是全黑的（在macOS上实测）。引擎会在每一步之后检查潜变量；出现NaN或无穷大时，会停止运行并抛出`.generationFailed`。
- **不支持模拟器**。模拟器没有神经网络引擎，而CPU途径只会得到全黑的图像，因此`generate`会在加载任何内容之前抛出`.simulatorUnsupported`。`engine.unavailability`会事先报告这一点，在visionOS上则报告`.unsupportedPlatform`，因此界面可以在提供下载之前加以说明。请在设备上测试。
- **一次只运行一个**。在同一引擎上并发进行第二次`generate`时，会抛出`.busy`。
- **取消**。取消发起调用的任务时，会在下一个去噪步骤停止，并抛出`CancellationError`。加载模型和最后的解码无法中断。
- **后台和设备状况**。在iPhone和iPad上，App进入后台时，会以同样的方式停止运行，并抛出`GenerationInterrupted`（`.appBackgrounded`）；App处于后台时，`generate`会在加载之前抛出该错误。在Mac上，进入后台不会停止运行。`CoreMLDiffusionEngine(deviceGuard: DeviceConditions())`会主动启用针对发热、低电量模式和电池的保护，在运行之前以及每隔`checkInterval`步进行检查；达到阻止级别时，会抛出`GenerationInterrupted`（`.deviceConditions`）。使用默认值时，只有发热状态为“危险”（critical）时才会阻止运行：低电量模式只会发出警告，电池则被忽略。请参阅[内存管理]({{ '/guide/memory' | relative_url }}#device-conditions)。

错误类型为`OnDeviceImageGenError`：`.unsupportedPlatform`（visionOS）、`.simulatorUnsupported`、`.modelNotDownloaded`、`.insufficientMemory`、`.invalidRequest`、`.startImageUnsupported`、`.imageEncoderNotDownloaded`、`.startImageUnreadable`、`.busy`、`.modelLoadFailed`、`.generationFailed`、`.filteredBySafetyChecker`、`.imagePlaygroundUnavailable`和`.consentDeclined`。每个错误都有`errorDescription`和`recoverySuggestion`。

### 性能（估算值，未在A19上实测）
{: id="performance-estimated-not-measured-on-a19" }

| | 估算值 | 依据 |
|--|----------|-------|
| 预热后的运行，512×512，20步，iPhone 17 Pro / Pro Max | 约5–10秒 | Apple在iPhone 14 Pro Max上测得7.9秒（6位权重、fp16激活值、`SPLIT_EINSUM_V2`、神经网络引擎）；Apple称低内存模式最多增加2秒 |
| 在设备上首次运行 | 最长几分钟 | Core ML会为神经网络引擎准备一次模型，并缓存结果 |
| 内存峰值 | 约1.5–2.5 GB | 2.2倍的经验法则；根据第三方数据，在具备两项增加内存的权限（entitlement）时，App在12 GB iPhone上的上限约为6.4 GB |
| iOS模拟器 | 无图像 | 没有神经网络引擎，而在CPU上潜变量为NaN；引擎会抛出`.simulatorUnsupported` |

### 依赖项
{: id="dependency" }

在iOS、macOS和Mac Catalyst上，`TonamoxImageGen`链接`apple/ml-stable-diffusion`中的`StableDiffusion`，并固定为`exact: "1.1.1"`（1.1.1未声明支持visionOS，引擎在那里会抛出`.unsupportedPlatform`）。之所以使用确切版本，是因为上游的`main`固定了`swift-transformers` 0.1.8，与Tonamox的最低版本1.3冲突。它会在下游的依赖解析结果中增加一个固定项，即`ml-stable-diffusion`。其CLI target所用的`swift-argument-parser`已通过LocalLLMClient存在于依赖图中。Tonamox自己的锁定文件则增加了这两项。Apple将Core AI介绍为Core ML的后继者，因此预计以后需要迁移。

## Apple的图乐园（Image Playground）
{: id="apple-image-playground" }

`ImagePlaygroundPolicy`保存用于显示Apple的`imagePlaygroundSheet`的设置。Tonamox不通过图乐园生成图像；该面板是Apple的界面和流水线。

```swift
import ImagePlayground
import TonamoxImageGen

content
    .imagePlaygroundSheet(isPresented: $presenting, concept: prompt) { url in /* move the file */ }
    // Always pass the list: the default `in:` is `.all`, which includes the ChatGPT style.
    .imagePlaygroundGenerationStyle(ImagePlaygroundPolicy.defaultStyle, in: ImagePlaygroundPolicy.allowedStyles)
```

- **风格**。`allowedStyles`为动画、插图和素描。绝不提供`.externalProvider`（ChatGPT）。
- **运行位置**。`ImagePlaygroundPolicy.processing`依据Apple的说明：OS 27之前在设备端运行（适用于除外部提供商以外的所有风格），从OS 27起在专用云计算（Private Cloud Compute）上运行，并有每日限额。它读取OS的主版本号，因此同样的规则适用于iOS、macOS和visionOS。没有任何API按请求报告这一点。当`processing.leavesDevice`为true时，请在每次显示面板之前询问用户；示例App就是这样做的，拒绝时不会发送任何内容，并显示`.consentDeclined`。
- **选项**。在iOS、macOS和visionOS 26.4+上，`.imagePlaygroundOptions(ImagePlaygroundPolicy.options)`会关闭个性化。
- **可用性**。`supportsImagePlayground`只是一个Bool，因此无法区分它为false的原因（Apple智能已关闭、地区、语言、设备、模拟器）。
- **未使用**：`ImageCreator`。它在iOS 27中已弃用，其初始化方法在那里会抛出`notSupported`，而且Apple表示，到公开发布时它将无法编译，这会使每个集成方的构建失败。

## 通过mflux使用FLUX（macOS）
{: id="flux-via-mflux-macos" }

`MFluxEngine`增加了**FLUX**文本生成图像功能，并可轻松加载`lora.safetensors`。它将[mflux](https://github.com/filipstrand/mflux)（基于Apple MLX的FLUX）作为**子进程**运行。

### 为什么FLUX只在macOS上提供
{: id="why-flux-stays-on-macos" }

FLUX是一个参数量约12B的扩散模型。Swift软件包无法嵌入mflux所需的Python运行时，因此`TonamoxImageGen`会查找并执行已安装的`mflux-generate`。直截了当地说，结果如下：

- **仅限macOS**。在macOS以外的平台上，API虽然存在，但`MFluxEngine.isAvailable == false`，并且`generate`会抛出`.unsupportedPlatform`。仅量化后的权重就有6.8–9.2 GB，峰值约为其两倍，远远超出iPhone App的内存上限；在iPhone上请使用`CoreMLDiffusionEngine`。
- **仅限非沙盒环境**。macOS的App沙盒（App Sandbox）会阻止执行外部CLI，因此这适用于`tonamox` CLI和非沙盒App（示例App设置了`ENABLE_APP_SANDBOX = NO`），而不适用于App Store的沙盒App。进程内运行且可在沙盒中安全使用的Swift引擎（`flux.swift`）**不**可用：它固定了`swift-transformers 0.1.x`，而Tonamox使用的是`1.3.x`，这一依赖项冲突无法解决。

### 先决条件
{: id="prerequisites" }

**1. 安装mflux**（一次性）。示例App有一个“**Install mflux**”按钮，它会运行以下命令：

```bash
uv tool install mflux
```

**2. 选择一个能够下载的模型**。单独的`schnell` / `dev`别名指向black-forest-labs在Hugging Face上**访问受限**的仓库：如果没有登录并接受许可证，它们会返回`401`。简单的办法是使用一个**不限制访问且已预先量化**的仓库，下载时无需身份验证：

- `dhairyashil/FLUX.1-schnell-mflux-4bit`（4位，约9 GB）
- `dhairyashil/FLUX.1-schnell-mflux-8bit`（8位）

> 将别名与`--quantize`一起使用时，会下载**完整**的模型（数十GB），并在加载时进行量化；预先量化的仓库则只下载量化后的权重。默认值就是前一种做法：`ImageGenRequest(prompt:)`和`tonamox imagegen "…"`使用`model: "schnell"`和`quantize: 4`，因此请始终在`model`（`--model`）中传入不限制访问的仓库，并传入`baseModel`（`--base-model`）。

### Swift
{: id="swift" }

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

- **尺寸**。`width`和`height`默认为1024。FLUX的边长为16的倍数；mflux 0.18.0会将其他值向下取整。
- **文件**。每次运行都会将`image-<seed>-<UUID>.png`写入`outputDirectory`（默认为一个新的临时文件夹），因此写入同一文件夹的多次运行绝不会冲突。
- **取消**。取消任务时，会要求mflux停止；如果5秒后它仍未停止，则强制终止它。进程结束后，该调用会抛出`CancellationError`。被取消或失败的运行不会留下PNG。
- **元数据**。mflux 0.18.0会将提示词、种子和LoRA文件的完整路径写入每个PNG内部。`MFluxEngine(removesMetadata: true)`会重写该文件，只保留像素；默认值为`false`。

错误带有类型（`ImageGenError`）：`.engineNotFound(installHint:)`、`.loraNotFound`、`.unsupportedPlatform`、`.generationFailed`、`.outputMissing`。

取消、文件名和元数据是用mflux的替代程序测试的；尚未用此版本运行过真实的mflux。

### CLI
{: id="cli" }

```bash
tonamox imagegen "a red fox in snow" \
  --model dhairyashil/FLUX.1-schnell-mflux-4bit --base-model schnell \
  --lora /path/to/style.safetensors --lora-scale 0.9 \
  --width 768 --height 1024 --steps 4 --seed 42
```

`tonamox imagegen`的标志：`--model`、`--base-model`、`--width`、`--height`、`--steps`、`--seed`、`--quantize`和`--low-ram`会先经过检查，再传给mflux。`--width`和`--height`接受256到2048之间的16的倍数（默认为1024）。`--lora <file>`可多次指定，`--lora-scale S`设置其前面那个`--lora`的缩放系数（scale）；它们会转换为mflux的`--lora-paths`/`--lora-scales`。`--out <dir>`选择文件夹（默认为一个临时文件夹）。CLI会在stdout上打印该PNG的路径，在stderr上打印种子，并保留mflux的元数据，因此你共享的文件会显示你的提示词和LoRA的路径。退出状态码和Ctrl-C请参阅[CLI指南]({{ '/guide/cli' | relative_url }}#commands)。

### 性能（实测）
{: id="performance-measured" }

M1 Pro（32 GB），schnell 4位，1024×1024，4步：

| 指标 | 值 |
|--------|-------|
| 内存占用峰值 | **≈ 20 GB**（运行时峰值，而不是约9 GB的磁盘大小） |
| 速度 | **≈ 25秒/步 → 约100秒**（扩散过程）；包括模型加载在内，每张图像约2–3分钟 |
| 首次运行时的下载 | 约9 GB（预先量化），取决于网络 |

32 GB的Mac内存足够运行它，但最好**独占**运行：约20 GB的峰值已逼近约21.5 GB的Metal wired内存上限，因此不要同时加载LLM。使用较低的分辨率（512×512）会快得多。

## 图像历史记录
{: id="image-history" }

`ImageHistoryStore`将生成的图像保存在设备上，并附带重新生成它们所需的信息。它适用于任何一个引擎。除非你调用它，否则不会保存任何内容。以下代码保存[从图片开始生成](#starting-from-a-picture)中的那次运行：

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

- **位置**。`.standard`使用App自己的`Application Support/<bundle id>/ImageHistory`，绝不使用App Group。`ImageHistoryStore(directory:)`可指定其他文件夹。该文件夹不包含在备份内。
- **内容**。每张图像一个文件夹：PNG、起始图像（如果有），以及`record.json`，其中包含输入的提示词和实际发送的提示词、模型、修订版本、种子和设置。PNG按原样拷贝，包括元数据；其他格式会转换为PNG。对于没有起始图像的运行，请将`nil`作为`startImagePNG`传入，并省略`strength`。
- **不会自动移除**。图像数量没有上限。请显示`totalBytes()`，并提供删除选项。
- **锁定的设备**。这些文件向iOS请求“未打开文件的保护”（complete unless open）保护类别，因此设备锁定时无法读取它们。`records()`会略去它无法读取的内容：请在App变为活跃状态时再次调用它。尚未在iPhone上检查。
- **图像上的文字**。Stable Diffusion 1.x和2.x无法写出可读的字母，因此请将文字绘制在完成的图像上：`try PictureCaption("Madrid, 2026")?.pngData(over: file)`返回一份副本，其右下角有一行很小的文字，并带有轮廓线，在深色和浅色部分上都能看清。该副本是方向已校正的PNG，并保留文件的元数据。它会解码整张图像，因此请在主actor之外调用；`drawn(on:)`对`CGImage`执行同样的操作。空白文字得到`nil`，`PictureCaption.text`中的换行会变为空格。宽度超过图像一半的文字最多会缩小15 %；如果仍然放不下，末尾会变为“…”；`isTruncated(width:height:)`可在绘制之前告知这一点。存储的PNG不含文字，文字保存在`ImageHistoryRecord.caption`中；之后可用`setCaption(_:of:)`更改，或传入`nil`将其移除。没有此字段的App版本仍会列出该图像，只是不显示文字。
- **引擎**。`ImageHistoryRecord.Engine`为`.coreML`、`.flux`、`.imagePlayground`或`.unknown(String)`，最后一项用于由更新版本写入的记录。

## 示例App的Image标签页
{: id="the-image-tab-in-the-example-apps" }

- **起始图像（仅限Core ML）**。可从“照片”（iOS）或文件中选择；只使用其中央的正方形区域。“**How much to change**”的范围为5%到95%，并显示将运行多少步。该部分提供图像编码器的下载并显示其大小，下载之前会先询问。选择图片后，如果缺少编码器、模型无法从图片开始生成，或按当前设置一步也不会运行，“**Generate**”将不可用，其下方会显示原因。使用较早版本添加的模型会提示它无法从图片开始生成；请通过“**Find on Hugging Face…**”重新添加它。
- **提示词辅助选项（仅限Core ML）**。风格预设和“**Light, framing, lens, mood**”下的选项只会向提示词添加词语，“**Text sent to the model**”会显示结果。如果结果超出模型读取的长度，会出现警告。添加的词语位于末尾，因此会最先被忽略。
- **图像上的文字（Text on the picture）**。可选，是一行简短的文字，由App而不是模型以很小的字号写在右下角。可在使用Core ML生成之前输入，也可之后在列表中任何图像的详细信息中添加、更改和移除。大图和你共享的内容带有文字；缩略图和存储的文件没有，Mac上的“**Reveal in Finder**”显示的也是该存储文件。对于Core ML图像，“**Use these settings**”会恢复这行文字；FLUX界面和Apple界面会说明它们不保留文字。请勿将共享的副本用作起始图像：模型会将其中的字母变成符号。
- **历史记录**。所有引擎的图像共用一个列表。“**Save to history**”默认打开。关闭后，新图像会标为“**Not saved**”：App关闭时，它们会从列表中消失，其文件最迟在App再次打开时删除。“**Use these settings**”会填写表单，并说明哪些内容无法恢复。“**Generate again**”会使用同一种子重复该次运行，包括其中的所有图像。“**Delete all saved images…**”不会影响未保存的图像。
- **图乐园**。历史记录只保留发送到Apple面板的提示词和风格；该面板不报告种子，因此对于这些图像，“**Generate again**”不可用。
- **离开App**。在iPhone和iPad上，离开App或锁定屏幕会停止设备端的运行。随后会出现提示“**The image was not finished**”，并提供“**Generate again**”，它会使用相同的设置和种子从第一步重新开始。如果iOS关闭了App，该选项就会消失。运行期间屏幕会保持常亮。在Mac上，进入后台或关闭窗口后，运行仍会继续。
- **FLUX界面（Mac）**。它提供“**Cancel**”，宽度和高度可在256到2048之间以64为步长调整，并显示每次运行的种子。其图像会存入同一份历史记录，不带mflux的元数据。LoRA文件不会保存在其中：如需重新生成图像，请再次添加它们。退出App时，会要求mflux停止。

在iPhone上，这些界面首次加载内置模型用了约一分钟；生成的图像尚未检查。尚未在Mac上尝试过在运行期间关闭窗口。

## 查找适合设备的模型（兼容性过滤）
{: id="finding-a-model-that-fits-compatibility-filter" }

`HuggingFaceSearch`搜索Hugging Face，`ModelCompatibilityChecker`则说明某个结果能否在**这台**机器上运行：对于扩散流水线，它会计算每个`.safetensors`的大小，并应用下文的峰值系数（请参阅[查找兼容的模型]({{ '/guide/models' | relative_url }}#finding-compatible-models)）。示例App的Image标签页（FLUX，macOS）提供“**Search HuggingFace…**”，其中包含“**Only what runs**”开关、访问受限标记和类型标记，以及用于填入模型的“**Use**”按钮。

```swift
let checker = ModelCompatibilityChecker()
let hits = try await HuggingFaceSearch.search("flux schnell mflux", sort: .downloads)
for hit in hits {
    let report = await checker.check(hit.id, on: .thisDevice())
    print(hit.id, hit.gated ? "(gated)" : "", report.status.label, report.bestFit?.summary ?? "")
}
```

**为什么`kind`很重要**。对于图像模型，根据磁盘大小来判断下载内容会产生误导：

| 类型 | RAM峰值与权重之比 | 能否逐层运行 |
|------|--------------------|------------------|
| `.llm` | 约1.15倍（权重 + 额外开销 + KV） | 是 |
| `.diffusion` | **约2.2倍**（文本编码器 + VAE + 激活值同时驻留） | 否 |

2.2倍是实测值，而不是假设：FLUX schnell 4位在磁盘上为9.2 GB，峰值约为20 GB。已对照线上仓库验证：8.9 GB的`.safetensors` → 估算峰值19.7 GB，实测约20 GB。因此，对于6.8 GB的FLUX，在预算为13 GB的Mac上（即其Metal工作集上限，而不是可用内存），会正确显示为“**过大**”（too large）；预算约为20 GB时为“**良好**”（good）；从约25 GB起才为“**极佳**”（excellent）。而简单地按大小计算，每次都会得出“极佳”。

`hit.gated`会标出需要登录Hugging Face的仓库（black-forest-labs的FLUX仓库访问受限），以便你改为选择不限制访问的镜像。

## LoRA说明
{: id="lora-notes" }

`TonamoxImageGen`**仅接受本地的**`.safetensors`文件（路径不存在时会抛出`ImageGenError.loraNotFound`）；如需使用Hugging Face上的LoRA，请先下载。使用多个LoRA时，每个都有自己的缩放系数。mflux还提供精选风格（`--lora-style`），以及用于构建你自己的LoRA的`mflux-lora-library` / `mflux-train`工具链；后者不在`TonamoxImageGen`的范围内，它负责加载，而不是训练。
