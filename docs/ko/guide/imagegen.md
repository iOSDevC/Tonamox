---
layout: docs
title: 이미지 생성
description: "iPhone과 Mac에서 Core ML Stable Diffusion으로 텍스트나 이미지에서 이미지를 생성하고, 동의를 거쳐 Apple Image Playground를 사용하고, macOS에서 mflux로 FLUX + lora.safetensors를 실행하는 방법입니다."
lang: ko
source_rev: 742c58c181b681fdabe5e8b6bceea04b47ce8b3e
source_hash: 2aee6998c9a79f4e
source_date: "2026-12-25"
search_exclude: true
---

# 이미지 생성 + LoRA
{: id="image-generation--lora" }

`TonamoxImageGen` 모듈에는 엔진 두 개와 정책 하나가 있습니다.

| 경로 | 플랫폼 | 실행 위치 | 참고 |
|------|-----------|---------------|-------|
| `CoreMLDiffusionEngine` | iOS, macOS | 이 기기 | 프롬프트만으로, 또는 프롬프트와 이미지로 생성. 내장 Stable Diffusion 2.1 base(512×512, ~1.07 GB를 한 번 다운로드) 또는 `CoreMLDiffusionInspector` 검사를 통과한 Hugging Face의 Core ML SD 1.x/2.x 폴더 |
| Apple Image Playground(`ImagePlaygroundPolicy`) | iOS 18.4+, macOS 15.4+, visionOS 2.4+(예제 앱은 iOS에서만 사용) | OS 27 이전에는 온디바이스, OS 27부터는 Apple의 서버 | Apple의 시트. Tonamox는 스타일과 옵션만 설정함 |
| `MFluxEngine` | macOS | 이 Mac | mflux CLI를 통한 FLUX + `lora.safetensors` |

## 온디바이스(iPhone 및 Mac): Core ML Stable Diffusion
{: id="on-device-iphone-and-mac-core-ml-stable-diffusion" }

`CoreMLDiffusionEngine` 타입은 Apple의 [Core ML Stable Diffusion](https://github.com/apple/ml-stable-diffusion) 파이프라인을 프로세스 안에서(in-process) 실행합니다. 네트워크 트래픽은 모델 다운로드와, 이미지에서 시작하려는 경우 그 모델의 이미지 인코더 다운로드뿐이며, 프롬프트와 이미지는 기기에 남습니다.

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

예제 앱(TonamoxExample 및 TonamoxImage)의 **Image** 탭은 이 엔진을 실행합니다. 이 탭의 세그먼트는 iOS에서는 **On device** 및 **Apple**(Image Playground), macOS에서는 **FLUX (mflux)** 및 **Stable Diffusion (Core ML)** 항목입니다. **Model** 선택기는 내장 모델과 Hugging Face에서 추가한 모든 모델을 나열하며, 행마다 Ready 또는 Not downloaded 상태를 표시합니다. **Find on Hugging Face…** 버튼은 저장소와 폴더마다 판정을 보여 주는 검색을 엽니다([Hugging Face의 다른 모델](#other-models-from-hugging-face) 참고). 이 검색은 모든 결과를 확인하여 문제없이 실행되는 저장소를 먼저, 주의 사항이 있는 저장소를 그다음에 표시합니다. 처음부터 켜져 있는 **Compatible only** 스위치는 실행되지 않을 저장소를 숨기고 그 수를 알려 줍니다. 모델을 선택하면 그 모델의 단계 수, 가이던스(guidance), 연산 장치(compute unit)가 적용됩니다. 이 탭은 다운로드하기 전에 확인을 요청하며 크기와 라이선스를 보여 줍니다. **Advanced** 항목에서는 네거티브 프롬프트(negative prompt), 단계 수, 가이던스, 시드, 실행당 이미지 수, 연산 장치, 메모리 모드를 설정할 수 있습니다(단계 수는 1–50이므로 단계가 적은 모델도 사용할 수 있음. turbo 계열 이름은 4, LCM은 8). 이미지를 탭하면 그 이미지의 설정과 **Share** 버튼이 표시됩니다. 공유 시트의 **이미지 저장**(Save Image) 항목은 앱이 `NSPhotoLibraryAddUsageDescription` 키를 선언한 경우에만 이미지를 사진 앱에 추가하며, 예제 앱은 이 키를 선언합니다. **Delete** 버튼(Hugging Face 모델이 완전히 다운로드되지 않았으면 **Remove**)은 추가한 모델을 파일과 함께 제거하고 내장 모델을 선택합니다. 엔진을 실행할 수 있는 기기에서 **Use this model** 버튼을 누른 다음 크기와 라이선스를 보여 주는 알림에서 **Use** 버튼을 누르면, 모델을 추가하고 선택하며, 그 버전이 아직 기기에 없으면 다운로드합니다. 시뮬레이터에서는 모델을 추가하고 선택하기만 하고 아무것도 다운로드하지 않으며, 그곳의 적합도 판정은 Mac의 메모리를 기준으로 합니다. 시작 이미지, 프롬프트 도우미, 기록은 [예제 앱의 Image 탭](#the-image-tab-in-the-example-apps) 섹션에서 설명합니다.

검색란이 비어 있는 동안에는 **Suggested** 섹션(`ImageModelSuggestion.runnable`)이 먼저 표시됩니다. 일반 용도, 사진, 적은 단계 수, 더 작은 다운로드, 이야기 삽화를 위한 Core ML 저장소 다섯 개입니다. 2026-12-25에 파일 목록, 메타데이터, 모델 카드를 보고 골랐습니다. 검사기의 규칙에 따르면 예산이 6.0 GB인 iPhone 17 Pro Max에서 작동하며, 그중 두 개에는 주의 사항이 있습니다. 실행해 본 모델은 하나도 없으며, 이미지에 읽을 수 있는 글자를 쓸 수 있는 모델도 없습니다. 추천 목록 자체는 Hugging Face에 아무것도 요청하지 않습니다. 화면을 열 때 시작되는 검색은 요청을 보내며, 이 섹션이 표시되는 동안 검색 결과에서는 추천 저장소를 제외합니다. 행을 열면 다른 저장소와 똑같이 그 저장소를 검사하며, 그 판정에 따라 **Use this model** 버튼을 사용할 수 있는지가 정해집니다. **Can't run here yet** 항목(`ImageModelSuggestion.awaitingEngine`)은 다른 엔진이 필요하여 아직 사용할 수 없는 더 새로운 이미지 모델 네 개를 나열합니다. 모델 카드에 따르면 ERNIE-Image-Turbo 모델은 읽을 수 있는 글자를 쓰고 FLUX.2 klein 모델은 이미지를 편집합니다. 나머지 두 모델의 카드에는 두 가지 모두 언급되어 있지 않습니다. 이 모델들은 여기에서 다운로드할 수 없고 이유와 모델 카드 링크만 표시되며, **Compatible only** 스위치가 켜져 있는 동안에는 개수만 보이도록 접힌 상태로 시작합니다.

<img src="{{ '/media/screenshots/image-start.png' | relative_url }}" alt="On device 및 Apple 세그먼트와 다운로드하지 않은 Stable Diffusion 모델이 있는 TonamoxImage 화면. 시뮬레이터에서는 이미지를 생성할 수 없다는 안내가 표시되어 있음" width="280">

시뮬레이터에서 실행한 TonamoxImage의 Image 탭입니다. 시뮬레이터에서는 이 엔진이 이미지를 생성할 수 없습니다.

### 모델
{: id="the-model" }

`CoreMLDiffusionModel.stableDiffusion21Base` 모델은 Apple이 Stable Diffusion 2.1 base를 6비트로 팔레트화(palettized)하여 변환한 모델(`apple/coreml-stable-diffusion-2-1-base-palettized`, `split_einsum_v2/compiled`)입니다. 업스트림에서 파일을 다시 업로드해도 실행되는 내용이 바뀌지 않도록 `dca5f2fda9c5143c71aded72bbb4ce39f3c2cc9c` 리비전으로 고정되어 있습니다.

- **다운로드.** 파일 17개, 1,072,887,285바이트입니다. 텍스트 인코더, Unet, VAE 디코더(`.mlmodelc`)와 `vocab.json` 및 `merges.txt` 파일입니다. VAE 인코더는 별도의 선택적 다운로드이며, [이미지에서 시작](#starting-from-a-picture)할 때만 필요합니다. 이 저장소는 접근이 제한되어 있지 않으며, Hugging Face 토큰은 전송하지 않습니다.
- **저장 공간.** `ModelDownloads.downloadFolder(repoID:revision:folder:include:auth:progress:)` 메서드는 `ModelStorage.rootDirectory`(Application Support, 백업에서 제외. [모델이 저장되는 위치]({{ '/guide/models' | relative_url }}#where-models-are-stored) 참고) 아래의 `<root>/huggingface/hub/models--apple--coreml-stable-diffusion-2-1-base-palettized/snapshots/main/split_einsum_v2/compiled` 폴더에 저장하고, `.partial` 파일을 이어서 다운로드하며, 각 LFS 파일의 SHA-256을 확인합니다. 이전 버전이 Caches에 다운로드한 폴더는 마이그레이션될 때까지 그 위치에서 사용합니다(`resourcesDirectory`). 실행과 실행 사이에 파일이 삭제될 수 있으므로, `generate` 메서드는 호출할 때마다 `isDownloaded` 값을 다시 확인합니다. 폴더에는 파일을 가져온 리비전이 기록되며, `isDownloaded` 값이 참이려면 고정된 리비전이어야 합니다. 완료 여부와 관계없이 다른 리비전의 파일은 다음 다운로드 전에 삭제됩니다. TonamoxUI의 다운로드 목록은 모든 이미지 모델을 해당 저장소의 일시 정지된 MLX 스냅샷으로 표시합니다. 이 목록에서는 재개 기능이 꺼져 있습니다. 삭제 기능은 해당 저장소의 모든 폴더를 제거하며, 실행 중인 이미지 엔진을 메모리에서 내리지는 않습니다. `CoreMLDiffusionModel.delete()` 메서드는 모델 자체의 폴더만 제거하며, 이미지 인코더가 있으면 함께 제거합니다(`ModelDownloads.deleteFolder(repoID:folder:)`).
- **출력.** 512×512만 가능합니다. Unet의 입력 형태가 고정되어 있기 때문입니다. LoRA는 사용할 수 없습니다.
- **안전 검사기 없음.** 저장소에 `SafetyChecker.mlmodelc`가 없으므로 이미지를 필터링하는 것은 아무것도 없습니다. 이 모델을 앱에 넣어 배포하려면 콘텐츠를 어떻게 관리할지 직접 결정해야 합니다.
- **라이선스.** CreativeML Open RAIL++-M입니다. 일부 용도를 제한하며, 그 제한을 앱의 사용자에게도 적용하도록 요구합니다. [모델 카드](https://huggingface.co/apple/coreml-stable-diffusion-2-1-base-palettized)에서 라이선스를 읽으십시오.
- **품질.** FLUX, SDXL, Image Playground보다 확실히 낮습니다. 손과 이미지 속 글자는 제대로 표현되지 않습니다.

### 이미지에서 시작
{: id="starting-from-a-picture" }

요청에 시작 이미지를 넣어 이미지에서 이미지를 생성할 수 있습니다(image-to-image). 이때 모델의 이미지 인코더가 필요합니다. 인코더는 별도로 한 번 더 다운로드하며, 내장 모델의 경우 약 68 MB입니다.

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

- **강도.** `strength` 값(기본값 0.6)은 0보다 크고 1보다 작아야 합니다. 값이 클수록 이미지가 더 많이 바뀝니다. 실제로 실행되는 단계 수는 `steps` × `strength` 값에서 소수점 이하를 버린 수입니다. 20단계에 0.6이면 12단계를 실행합니다. 4단계에 0.2처럼 한 단계보다 적게 나오는 조합은 `.invalidRequest` 오류를 발생시킵니다. 진행률은 실행되는 단계를 세지만, `DiffusionOutput.steps` 값은 요청한 단계 수입니다. 시작 이미지가 없으면 `strength` 값은 무시됩니다.
- **이미지.** `DiffusionStartImage` 타입은 ImageIO가 디코딩하는 모든 포맷을 읽습니다. EXIF 방향을 적용하고, 메타데이터를 제거하고, 투명한 부분을 흰색 배경에 합치고, 긴 변이 최대 1536 px가 되도록 이미지를 축소합니다. 실행에는 가운데의 정사각형 부분만 모델의 크기에 맞춰 사용합니다. `pngData()` 메서드는 이렇게 자르기 전의 이미지를 메타데이터 없이 반환합니다.
- **이미지 인코더.** 모델의 고정된 리비전에서 가져오고, 이어서 다운로드할 수 있으며, 모델의 나머지 파일과 같은 방식으로 확인합니다. 다운로드하는 동안에도, 다운로드가 취소되거나 실패한 후에도 모델은 계속 사용할 수 있습니다. 인코더 없이 이미 파이프라인을 로드한 엔진은 첫 시작 이미지를 받을 때 파이프라인을 다시 로드합니다. 인코더를 제거하려면 모델을 삭제하십시오.
- **지원하는 모델.** 폴더에 완전한 `VAEEncoder.mlmodelc`가 없으면 `supportsStartImage` 값은 `false`입니다. 이 버전 이전에 추가하여 기록에 `imageEncoderBytes` 값이 없는 모델도 마찬가지입니다. 이 값을 채우려면 폴더를 다시 검사하고 추가하십시오. 가중치는 저장소에 더 새로운 커밋이 있을 때만 다시 다운로드합니다. 크기가 추가된 기록은 이전 기록과 같지 않으므로, 모델은 `id` 값으로 비교하십시오.
- **오류.** `.startImageUnsupported`, `.imageEncoderNotDownloaded(sizeBytes:)`, `.startImageUnreadable`입니다.
- **확인 안 됨.** 실제 모델로 사진에서 시작한 결과는 아직 확인하지 않았습니다. 테스트는 파이프라인을 호출하는 지점까지만 확인합니다.

### Hugging Face의 다른 모델
{: id="other-models-from-hugging-face" }

`CoreMLDiffusionInspector` 타입은 Hugging Face에서 Core ML Stable Diffusion 저장소를 찾고, 가중치를 다운로드하지 않고 폴더마다 기기에서 작동하는지 판정합니다. 현재 커밋의 저장소 파일 목록을 읽은 다음, 후보 폴더마다 그 커밋으로 고정하여 Unet의 `metadata.json`(약 4 KB)을 읽습니다. `CoreMLDiffusionModel(variant:)` 이니셜라이저는 **작동함**(Runs) 또는 **작동함, 주의 사항 있음**(Runs, with caveats) 판정을 받은 폴더를 같은 커밋으로 고정된 모델로 만듭니다.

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

- **검색.** `search(_:limit:)` 메서드는 `coreml` 태그, `core-ml` 태그, 그리고 ‘coreml’을 덧붙인 이름으로 검색하는 세 가지 쿼리를 실행하므로, 두 태그 중 하나가 있는 저장소와 태그가 없는 저장소가 모두 나타납니다. 일반 단어만으로는 찾을 수 없습니다. 상위 결과가 모두 diffusers 저장소이기 때문입니다. 저장소 URL을 붙여넣으면 그 id를 검색합니다. 파일 이름에서 로드할 수 있는 폴더가 확인되거나, 지원하지 않는 이유가 Core ML과 관련된 것으로 확인되는 저장소만 남깁니다. 검색어가 비어 있으면 가장 많이 다운로드된 저장소를 나열합니다. `hit.verdict(report:inspectionFailed:)` 메서드는 가장 좋은 폴더의 판정을 반환하며, 저장소를 검사하기 전에는 `nil` 값을 반환합니다. `CompatibilityVerdict.sections(of:verdict:)` 메서드는 이 판정에 따라 결과를 좋은 순서대로 묶습니다. `inspect(_:on:)` 메서드는 검색 결과에 있는지와 관계없이 모든 `owner/repo` 또는 저장소 URL을 받습니다. 예제 앱의 검색 화면은 붙여넣은 저장소에 대해 **Inspect** 버튼을 제공합니다.
- **추천 모델.** `ImageModelSuggestion` 타입은 `checkedOn` 값의 날짜에 읽은 정적 데이터입니다. 저장소 `id`, `displayName`, `purpose`, `licenseSummary`(`licenseName` 및 `licenseNote`), `cardURL` 속성이 있습니다. `ImageModelSuggestion.EngineSupport` 타입인 `availability` 값은 `.coreML(downloadBytes:acceptsPicture:)` 또는 `.missing(reason:filesBytes:statedMemoryGB:)`입니다. 추천은 판정이 아닙니다. `inspectableRepoID` 값을 `inspect(_:on:)` 메서드에 전달하십시오. 모델을 실행할 수 있는 엔진이 없으면 이 값은 `nil`입니다. `memoryProblem(budgetGB:)` 메서드는 모델 카드에 적힌 메모리가 예산을 초과하는 경우를 알려 주고, `removingSuggested(from:)` 메서드는 검색 결과에서 `runnable` 목록의 저장소를 제외합니다.
- **구성(파일 이름만 확인).** 폴더에는 `TextEncoder.mlmodelc`, `Unet.mlmodelc` 또는 `UnetChunk1/2.mlmodelc` 두 개, `VAEDecoder.mlmodelc`, `vocab.json`, `merges.txt`가 있어야 하며, 각 모델 디렉터리에는 `coremldata.bin`, `model.mil`, `weights/weight.bin`이 있어야 합니다. 폴더에 전체 Unet과 나누어진 청크가 모두 있으면 청크만 다운로드합니다. 파이프라인이 청크를 사용하기 때문입니다. `SafetyChecker` 및 ControlNet 모델은 절대 다운로드하지 않으며, 완전한 `VAEEncoder.mlmodelc`는 요청할 때만 다운로드합니다(크기는 `imageEncoderBytes` 값에 있음). 이 작업은 `CoreMLDiffusionLayout` 타입이 수행합니다.
- **규칙(`metadata.json` 기준).** `CoreMLDiffusionRules` 타입은 classifier-free guidance 없이 변환된 Unet(배치 1), 인페인팅(inpainting) 및 instruct-pix2pix Unet, SDXL, 상태를 저장하는(stateful) Unet, ControlNet 잔차(residual) 같은 추가 입력, 기기에서 실행 중인 것보다 새로운 OS, 정사각형이 아닌 출력, iPhone의 Neural Engine에서 실행하는 1 GiB 이상의 나누어지지 않은 fp16 Unet, v-prediction 모델, 저장소 루트에 있는 폴더, 접근이 제한된 저장소를 차단합니다. ORIGINAL 어텐션은 주의 사항이며, GPU에서 실행됩니다. LCM 이름도 주의 사항입니다(런타임에 LCM 스케줄러가 없음). turbo, lightning, Hyper-SD, DMD, TCD 이름은 단계 수를 4, 가이던스를 1.0으로 설정하고, LCM은 8과 1.0으로 설정합니다(추정값). 라이선스가 없거나 `other`인 경우, 또는 비상업용(`nc`)이나 `community`로 표시된 라이선스는 주의 사항입니다. 확인 요청을 건너뛰었거나 요청이 실패한 경우의 판정은 **알 수 없음**(Unknown)이며 절대 **작동함** 판정이 되지 않습니다. 접근이 제한된 저장소에는 확인 요청을 보내지 않으며 판정은 **작동하지 않음**(Won't run)입니다. 각 결과는 `CompatibilityFinding` 값이며, `rule` 속성이 그 id(`R1`…`R19`, `FIT`)입니다.
- **메모리.** 판정에는 엔진의 추정값, 즉 폴더 목록에 표시된 정확한 바이트 수의 2.2배를 사용하지만, 이를 기기의 예산과 비교합니다(`HardwareAnalyzer.fitLevel(forWeightsBytes:kind: .diffusion, profile:)`). iPhone에서는 앱의 메모리 한도 전체, Mac에서는 Metal 작업 집합(working set) 한도입니다. 엔진은 추정값을 로드할 때의 여유 메모리(`HardwareProfile.availableMemoryBytes()`, 앱이 이미 사용 중인 메모리는 제외됨)와 비교하므로, **맞음**(Fits) 또는 **빠듯함**(Tight) 판정을 받은 폴더도 `.insufficientMemory` 오류로 거부될 수 있습니다. 2.2라는 계수는 Core ML이 아니라 FLUX에서 측정한 것이므로 여기서는 추정값입니다. fp16 SD 2.x 폴더(약 2.5 GB)는 `DevicePreset.iPhone17Pro` 예산(6.4 GB, 제3자가 제시한 수치)을 기준으로 **빠듯함** 판정을 받습니다. 실제 최대 메모리는 기기에서 실행해야만 알 수 있습니다.
- **보관.** `CoreMLDiffusionModelStore` 타입은 추가한 모델을 `UserDefaults`에 보관합니다. `TonamoxSharedStorage.configure(appGroup:)` 메서드가 범위를 적용한 후에는 그룹의 모든 앱이 읽는 `AuraLocal/image-model-records.json` 파일에 대신 보관합니다. 공유 저장 공간에 처음 접근할 때 앱 자체의 기록을 이 파일로 한 번 복사합니다([앱 간 저장 공간 공유]({{ '/guide/models' | relative_url }}#sharing-storage-between-apps-app-group) 참고). `all` 속성은 내장 모델을 먼저 나열하고 그다음에 기록을 표시 이름 순으로 나열하며, 내장 모델은 절대 저장하지 않습니다. 다운로드가 시작될 때 `remember(_:)` 메서드를 호출하십시오. 그러면 일부만 다운로드한 모델도 앱을 다시 실행한 후 목록에 표시됩니다. `forget(_:)` 메서드는 기록을 제거하고 파일은 남겨 둡니다(파일은 `delete()` 메서드로 제거). 모델 id에는 리비전이 포함되지 않으므로, 같은 폴더의 더 새로운 커밋을 추가하면 기록이 대체됩니다. 내장 모델 자체의 폴더를 추가하면 고정된 리비전의 `stableDiffusion21Base` 모델이 됩니다. 둘이 디스크에서 같은 폴더를 공유하게 되기 때문입니다. 실제 상태의 기준은 항상 디스크에 있는 파일입니다(`isDownloaded`).
- **삭제.** `CoreMLDiffusionModel.delete()` 메서드는 저장 공간 루트, 저장 공간을 공유하는 경우 앱의 전용 루트, 그리고 Caches에서 폴더의 다운로드된 파일과 미완료 파일을 제거합니다. 이 앱이나 다른 앱에서 저장소를 다운로드하는 작업이 잠금을 보유하고 있는 동안에는 `ModelFilesInUseError` 오류를 발생시키고 아무것도 삭제하지 않습니다. Core ML은 모델의 컴파일된 사본을 시스템이 관리하는 캐시에 보관하며, 이 메서드는 그 캐시를 건드리지 않습니다. Mac에서 실행한 한 테스트에서는 다운로드 크기가 0.89 GB인 GPU 모델이 그곳에 약 1.9 GB를 남겼습니다.
- **기기에서 나가는 정보.** 검색 텍스트와 저장소 id를 huggingface.co로 보내고, 그다음에 다운로드합니다. 검사기의 요청에는 Hugging Face 토큰, 쿠키, `Authorization` 헤더가 없고 다운로드도 토큰을 보내지 않으므로, 접근이 제한된 저장소는 보고만 하고 열지 않습니다. 프롬프트와 이미지는 기기에 남습니다.
- **아직 지원하지 않음.** SDXL(별도의 실행기와 iPhone에서 측정한 메모리 추정값이 필요함), 저장소 루트에 있는 폴더, `.zip` 압축 파일이나 컴파일하지 않은 `.mlpackage`만 제공하는 저장소, Core AI `.aimodel`입니다. 저장소의 `SafetyChecker`는 다운로드하지 않으므로 이미지는 필터링되지 않습니다. 런타임의 DPM-Solver++에서 LCM 및 turbo의 품질은 보장되지 않습니다.
- **iPhone에서 확인 안 됨.** 처음부터 끝까지 실행해 본 것은 Apple의 SD 1.5 6비트 폴더뿐이며, 시작 이미지 기능이 추가되기 전의 버전으로 Mac에서 실행했습니다. 그 밖의 모델에 대해서는 첫 Neural Engine 컴파일, 지연 시간, 최대 메모리, jetsam을 iPhone에서 측정하지 않았습니다.

오류는 `CoreMLDiffusionModelError` 타입이며 `.invalidRepoID`, `.searchFailed`, `.repositoryUnavailable`(401, 403, 404처럼 2xx가 아닌 파일 목록 응답, 또는 읽을 수 없거나 전체 커밋 sha가 없는 파일 목록), `.rateLimited`(HTTP 429. Hugging Face가 보내면 대기 시간(초)이 포함되며, 이때 Image 탭은 자동으로 한 번 다시 시도합니다), `.network`, `.notRunnable`이 있습니다. Hugging Face는 익명 요청에 대해 존재하지 않는 저장소에도 401로 응답하므로, id를 잘못 입력하면 ‘not found, or private’로 표시됩니다. 접근이 제한된 저장소는 파일 목록을 정상적으로 반환하며, 대신 R17 결과를 받습니다.

### 요청, 메모리 및 취소
{: id="requests-memory-and-cancellation" }

- **검증.** `DiffusionRequest` 타입은 `steps` 1–50, `guidanceScale` 1–20, `imageCount` 1–4 범위를 받습니다. 프롬프트가 비어 있거나 값이 범위를 벗어나면 `OnDeviceImageGenError.invalidRequest(field:reason:)` 오류를 발생시키며, 값을 범위에 맞춰 조정하지 않습니다.
- **프롬프트 길이.** 모델은 시작 토큰과 끝 토큰을 포함해 77토큰, 즉 프롬프트에서는 75토큰을 읽고 나머지는 무시합니다. `model.promptLength(of:)` 메서드는 모델 자체의 어휘로 계산한 `DiffusionPromptLength` 값(`tokens`, `limit`, `isTruncated`)을 반환하며, 어휘가 디스크에 없는 동안과 visionOS에서는 `nil`을 반환합니다. 첫 호출에서 어휘를 파싱하므로 메인 액터(main actor) 밖에서 호출하십시오.
- **시드.** 시드가 `nil`이면 무작위 시드를 선택하여 `DiffusionOutput.seed` 속성과 각 `ImageGenResult.seed` 속성으로 반환합니다. 한 번의 실행에서 생성한 이미지는 그 시드를 공유하므로, 4개 중 2번째 이미지를 다시 얻으려면 같은 설정으로 4개를 모두 다시 생성해야 합니다.
- **파일.** 각 이미지는 `outputDirectory` 폴더(기본값은 새 임시 폴더)에 `image-<index>.png`라는 이름으로 저장되며, 번호는 0부터 시작합니다. 같은 폴더에 다시 실행하면 `image-<index>-2.png`, 그다음에는 `-3`으로 저장하며, 기존 파일을 절대 대체하지 않습니다. 각 결과의 `fileURL` 값을 사용하십시오.
- **메모리 확인.** 엔진은 로드하기 전에 최대 메모리를 다운로드 크기 × 2.2로 추정하고(`HardwareAnalyzer.peakMemoryGB(forWeightsBytes:kind: .diffusion)`, 약 2.36 GB), `HardwareProfile.availableMemoryBytes()` 메서드가 그보다 적은 값을 보고하면 `.insufficientMemory` 오류를 발생시킵니다. iPhone과 iPad에서는 메모리를 알 수 없는 경우에도 실행을 차단합니다(사용 가능한 메모리가 0인 `.insufficientMemory`). 앱이 이미 jetsam 한도에 도달했을 때 iOS가 알 수 없음으로 보고하기 때문입니다. Mac에서 알 수 없음은 커널 조회가 실패했다는 뜻일 뿐이며, 실행을 차단하지 않습니다. 이미지 인코더를 다운로드했으면 시작 이미지가 있는 실행과 모델이 로드된 상태로 유지되는 모든 경우에 인코더 크기 × 2.2가 추정값에 더해집니다(내장 모델의 경우 약 151 MB). 따라서 이미 텍스트로 이미지를 생성한 엔진에서도 첫 시작 이미지가 `.insufficientMemory` 오류를 발생시킬 수 있습니다.
- **메모리 모드.** `.automatic` 모드는 추정한 최대 메모리의 두 배 이상이 비어 있으면 실행과 실행 사이에 모델을 로드된 상태로 유지하고(`.resident`), 그렇지 않으면 단계마다 필요할 때 로드합니다(`.lowMemory`, 더 느림). 직접 선택하려면 `.resident` 또는 `.lowMemory` 값을 전달하십시오. `.lowMemory` 모드에서 실행이 취소되거나 실패하면 로드된 채로 남은 단계를 메모리에서 내립니다.
- **연산 장치.** `.neuralEngine`(기본값) 또는 `.gpu`입니다. CPU 전용 옵션은 없습니다. CPU에서는 이 모델의 잠재값(latents)이 첫 단계부터 NaN이므로 모든 이미지가 검은색으로 나옵니다(macOS에서 측정). 엔진은 단계가 끝날 때마다 잠재값을 확인하며, NaN이나 무한대가 있으면 `.generationFailed` 오류로 실행을 중단합니다.
- **시뮬레이터에서 사용할 수 없음.** 시뮬레이터에는 Neural Engine이 없고 CPU 경로에서는 검은색 이미지만 나오므로, `generate` 메서드는 아무것도 로드하기 전에 `.simulatorUnsupported` 오류를 발생시킵니다. `engine.unavailability` 속성은 이를 미리 알려 주며 visionOS에서는 `.unsupportedPlatform` 값을 알려 주므로, UI는 다운로드를 제안하기 전에 이 사실을 표시할 수 있습니다. 기기에서 테스트하십시오.
- **한 번에 하나씩.** 같은 엔진에서 두 번째 `generate` 호출을 동시에 실행하면 `.busy` 오류를 발생시킵니다.
- **취소.** 호출하는 쪽의 작업을 취소하면 다음 노이즈 제거 단계에서 중단되고 `CancellationError` 오류가 발생합니다. 모델 로드와 마지막 디코딩은 중단할 수 없습니다.
- **백그라운드 및 기기 상태.** iPhone과 iPad에서는 앱이 백그라운드로 전환되면 같은 방식으로 실행이 중단되고 `GenerationInterrupted`(`.appBackgrounded`) 오류가 발생합니다. 앱이 백그라운드에 있는 동안 `generate` 메서드는 로드하기 전에 이 오류를 발생시킵니다. Mac에서는 백그라운드로 전환해도 실행이 중단되지 않습니다. `CoreMLDiffusionEngine(deviceGuard: DeviceConditions())` 이니셜라이저를 사용하면 발열, 저전력 모드, 배터리 보호 기능이 켜지며, 실행 전과 `checkInterval` 단계마다 상태를 확인합니다. 차단 수준에 도달하면 `GenerationInterrupted`(`.deviceConditions`) 오류를 발생시킵니다. 기본값에서는 위험(critical) 수준의 발열만 실행을 차단합니다. 저전력 모드는 경고만 하고 배터리는 무시합니다. [메모리 관리]({{ '/guide/memory' | relative_url }}#device-conditions) 페이지를 참고하십시오.

오류는 `OnDeviceImageGenError` 타입이며 `.unsupportedPlatform`(visionOS), `.simulatorUnsupported`, `.modelNotDownloaded`, `.insufficientMemory`, `.invalidRequest`, `.startImageUnsupported`, `.imageEncoderNotDownloaded`, `.startImageUnreadable`, `.busy`, `.modelLoadFailed`, `.generationFailed`, `.filteredBySafetyChecker`, `.imagePlaygroundUnavailable`, `.consentDeclined`가 있습니다. 각 오류에는 `errorDescription` 및 `recoverySuggestion` 속성이 있습니다.

### 성능(추정값, A19에서 측정하지 않음)
{: id="performance-estimated-not-measured-on-a19" }

| | 추정값 | 근거 |
|--|----------|-------|
| 첫 실행 이후의 실행, 512×512, 20단계, iPhone 17 Pro / Pro Max | ~5–10 s | Apple이 iPhone 14 Pro Max에서 7.9초로 측정함(6비트 가중치, fp16 활성화 값, `SPLIT_EINSUM_V2`, Neural Engine). Apple에 따르면 저메모리 모드에서는 최대 2초가 더 걸림 |
| 기기에서 첫 실행 | 최대 몇 분 | Core ML이 모델을 Neural Engine용으로 한 번 준비하고 결과를 캐시함 |
| 최대 메모리 | ~1.5–2.5 GB | 2.2× 경험칙. 제3자가 제시한 수치에 따르면 메모리 증가 권한(entitlement) 두 개를 모두 사용하는 앱의 한도는 12 GB iPhone에서 약 6.4 GB |
| iOS 시뮬레이터 | 이미지 없음 | Neural Engine이 없고 CPU에서는 잠재값이 NaN임. 엔진은 `.simulatorUnsupported` 오류를 발생시킴 |

### 의존성
{: id="dependency" }

`TonamoxImageGen` 모듈은 `apple/ml-stable-diffusion`의 `StableDiffusion`을 링크하며, iOS, macOS, Mac Catalyst에서 `exact: "1.1.1"`로 고정되어 있습니다(1.1.1은 visionOS를 선언하지 않으며, visionOS에서 엔진은 `.unsupportedPlatform` 오류를 발생시킵니다). 버전을 정확히 고정한 이유는 업스트림 `main` 브랜치가 `swift-transformers` 0.1.8을 고정하고 있어 Tonamox의 하한인 1.3과 충돌하기 때문입니다. 이 의존성은 Tonamox를 사용하는 프로젝트의 의존성 해석 결과에 `ml-stable-diffusion` 고정 항목 하나를 추가합니다. 이 패키지의 CLI 타깃이 사용하는 `swift-argument-parser`는 LocalLLMClient를 통해 이미 의존성 그래프에 있습니다. Tonamox 자체의 잠금 파일(lockfile)에는 둘 다 추가되었습니다. Apple은 Core AI를 Core ML의 후속 기술로 소개하므로, 나중에 마이그레이션이 있을 것으로 예상하십시오.

## Apple Image Playground
{: id="apple-image-playground" }

`ImagePlaygroundPolicy` 타입에는 Apple의 `imagePlaygroundSheet`를 표시하기 위한 설정이 있습니다. Tonamox는 Image Playground를 통해 이미지를 생성하지 않습니다. 시트는 Apple의 UI이자 파이프라인입니다.

```swift
import ImagePlayground
import TonamoxImageGen

content
    .imagePlaygroundSheet(isPresented: $presenting, concept: prompt) { url in /* move the file */ }
    // Always pass the list: the default `in:` is `.all`, which includes the ChatGPT style.
    .imagePlaygroundGenerationStyle(ImagePlaygroundPolicy.defaultStyle, in: ImagePlaygroundPolicy.allowedStyles)
```

- **스타일.** `allowedStyles` 값은 애니메이션, 일러스트레이션, 스케치입니다. `.externalProvider`(ChatGPT)는 절대 제공하지 않습니다.
- **실행 위치.** `ImagePlaygroundPolicy.processing` 속성은 Apple의 설명을 따릅니다. OS 27 이전에는 온디바이스(외부 제공업체를 제외한 모든 스타일)이고, OS 27부터는 일일 한도가 있는 Private Cloud Compute입니다. 이 속성은 OS의 주 버전을 읽으므로 iOS, macOS, visionOS에 같은 규칙이 적용됩니다. 요청별로 이를 알려 주는 API는 없습니다. `processing.leavesDevice` 값이 참이면 시트를 표시할 때마다 먼저 사용자에게 물으십시오. 예제 앱은 이렇게 하며, 거부하면 아무것도 보내지 않고 `.consentDeclined` 오류를 표시합니다.
- **옵션.** iOS, macOS, visionOS 26.4+에서 `.imagePlaygroundOptions(ImagePlaygroundPolicy.options)` 수정자는 개인 맞춤 설정을 끕니다.
- **사용 가능 여부.** `supportsImagePlayground` 값은 하나의 Bool이므로, 거짓인 이유(Apple Intelligence 꺼짐, 지역, 언어, 기기, 시뮬레이터)를 구별할 수 없습니다.
- **사용하지 않음: `ImageCreator`.** iOS 27에서 지원 중단 예정(deprecated)이고, 그 버전에서는 이니셜라이저가 `notSupported` 오류를 발생시킵니다. 또한 Apple은 정식 출시 버전에서 이 타입이 컴파일되지 않을 것이라고 밝혔으며, 그러면 Tonamox를 통합한 모든 앱의 빌드가 실패합니다.

## mflux를 통한 FLUX(macOS)
{: id="flux-via-mflux-macos" }

`MFluxEngine` 타입은 `lora.safetensors` 파일을 쉽게 로드할 수 있는 **FLUX** 텍스트-이미지 생성 기능을 추가합니다. [mflux](https://github.com/filipstrand/mflux)(Apple MLX에서 실행되는 FLUX)를 **하위 프로세스**로 실행합니다.

### FLUX를 macOS에서만 제공하는 이유
{: id="why-flux-stays-on-macos" }

FLUX는 매개변수가 ~12B인 확산(diffusion) 모델입니다. Swift 패키지에는 mflux에 필요한 Python 런타임을 포함할 수 없으므로, `TonamoxImageGen` 모듈은 이미 설치된 `mflux-generate` 명령어를 찾아 실행합니다. 그 결과를 분명하게 밝히면 다음과 같습니다.

- **macOS 전용.** macOS가 아닌 플랫폼에도 API는 있지만, `MFluxEngine.isAvailable == false`이고 `generate` 메서드는 `.unsupportedPlatform` 오류를 발생시킵니다. 양자화한 가중치만 해도 6.8–9.2 GB이고 최대 메모리는 그 두 배 정도이므로 iPhone 앱의 메모리 한도를 훨씬 넘습니다. 그러한 플랫폼에서는 `CoreMLDiffusionEngine` 타입을 사용하십시오.
- **샌드박스를 사용하지 않는 경우에만 사용 가능.** macOS의 App Sandbox는 외부 CLI의 실행을 차단하므로, 이 기능은 `tonamox` CLI와 샌드박스를 사용하지 않는 앱(예제 앱의 설정은 `ENABLE_APP_SANDBOX = NO`)을 위한 것이며, App Store의 샌드박스 앱을 위한 것이 아닙니다. 프로세스 안에서 실행되고 샌드박스에서도 안전한 Swift 엔진(`flux.swift`)은 사용할 수 **없습니다**. 이 엔진은 `swift-transformers 0.1.x`를 고정하는데 Tonamox는 `1.3.x`를 사용하므로, 해결할 수 없는 의존성 충돌이 발생합니다.

### 사전 요구 사항
{: id="prerequisites" }

**1. mflux 설치**(한 번만). 예제 앱에는 다음 명령어를 실행하는 **Install mflux** 버튼이 있습니다.

```bash
uv tool install mflux
```

**2. 다운로드할 수 있는 모델 선택.** 단순 별칭인 `schnell` / `dev`는 black-forest-labs의 **접근이 제한된** HuggingFace 저장소를 가리키며, 로그인하고 라이선스에 동의하지 않으면 `401` 응답을 반환합니다. 쉬운 방법은 **미리 양자화되어 있고 접근이 제한되지 않은** 저장소를 사용하는 것이며, 이러한 저장소는 인증 없이 다운로드됩니다.

- `dhairyashil/FLUX.1-schnell-mflux-4bit`(4비트, ~9 GB)
- `dhairyashil/FLUX.1-schnell-mflux-8bit`(8비트)

> 별칭을 `--quantize` 옵션과 함께 사용하면 **전체** 모델(수십 GB)을 다운로드하고 로드할 때 양자화합니다. 미리 양자화된 저장소는 양자화된 가중치만 다운로드합니다. 기본값은 전자처럼 작동합니다. `ImageGenRequest(prompt:)` 이니셜라이저와 `tonamox imagegen "…"` 명령어는 `model: "schnell"` 및 `quantize: 4` 값을 사용하므로, 항상 `model`(`--model`)에 접근이 제한되지 않은 저장소를 전달하고 `baseModel`(`--base-model`)도 함께 전달하십시오.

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

- **크기.** `width` 및 `height` 값의 기본값은 1024입니다. FLUX 이미지의 각 변은 16의 배수이며, mflux 0.18.0은 다른 값을 내림합니다.
- **파일.** 실행할 때마다 `outputDirectory` 폴더(기본값은 새 임시 폴더)에 `image-<seed>-<UUID>.png` 파일을 저장하므로, 한 폴더에 여러 번 실행해도 이름이 절대 겹치지 않습니다.
- **취소.** 작업을 취소하면 mflux에 중단을 요청하고, 5초 후에도 중단되지 않았으면 강제로 종료합니다. 프로세스가 완전히 종료되면 호출에서 `CancellationError` 오류가 발생합니다. 취소되거나 실패한 실행은 PNG를 남기지 않습니다.
- **메타데이터.** mflux 0.18.0은 모든 PNG 안에 프롬프트, 시드, LoRA 파일의 전체 경로를 기록합니다. `MFluxEngine(removesMetadata: true)` 이니셜라이저를 사용하면 픽셀만 남기고 파일을 다시 씁니다. 기본값은 `false`입니다.

오류는 타입이 지정되어 있으며(`ImageGenError`), `.engineNotFound(installHint:)`, `.loraNotFound`, `.unsupportedPlatform`, `.generationFailed`, `.outputMissing`이 있습니다.

취소, 파일 이름, 메타데이터는 mflux 대신 테스트용 대체 프로그램으로 테스트했으며, 이 버전으로 실제 mflux를 실행한 적은 없습니다.

### CLI
{: id="cli" }

```bash
tonamox imagegen "a red fox in snow" \
  --model dhairyashil/FLUX.1-schnell-mflux-4bit --base-model schnell \
  --lora /path/to/style.safetensors --lora-scale 0.9 \
  --width 768 --height 1024 --steps 4 --seed 42
```

`tonamox imagegen` 명령어의 옵션은 다음과 같습니다. `--model`, `--base-model`, `--width`, `--height`, `--steps`, `--seed`, `--quantize`, `--low-ram` 옵션은 확인을 거쳐 mflux에 전달됩니다. `--width` 및 `--height` 옵션은 256부터 2048까지의 16의 배수를 받습니다(기본값 1024). `--lora <file>` 옵션은 여러 번 사용할 수 있고, `--lora-scale S` 옵션은 바로 앞에 있는 `--lora` 옵션의 스케일을 설정합니다. 이 둘은 mflux의 `--lora-paths`/`--lora-scales` 옵션으로 변환됩니다. `--out <dir>` 옵션은 폴더를 선택합니다(기본값은 임시 폴더). CLI는 PNG의 경로를 stdout으로, 시드를 stderr로 출력하며 mflux의 메타데이터를 그대로 두므로, 공유하는 파일에는 프롬프트와 LoRA 경로가 드러납니다. 종료 코드와 Ctrl-C에 대한 설명은 [CLI 가이드]({{ '/guide/cli' | relative_url }}#commands)에 있습니다.

### 성능(측정값)
{: id="performance-measured" }

M1 Pro(32 GB), schnell 4비트, 1024×1024, 4단계:

| 지표 | 값 |
|--------|-------|
| 최대 메모리 사용량 | **≈ 20 GB**(실행 중 최댓값이며, 디스크에서 차지하는 ~9 GB가 아님) |
| 속도 | 확산 과정은 **≈ 25 s/step → ~100 s**. 모델 로드를 포함하면 이미지당 ~2–3분 |
| 첫 실행 시 다운로드 | ~9 GB(미리 양자화됨), 네트워크 속도에 따라 다름 |

32 GB Mac에서 실행할 수 있지만 **단독으로** 실행할 때 가장 잘 작동합니다. ~20 GB의 최대 메모리는 ~21.5 GB인 Metal의 고정(wired) 메모리 한도에 가까우므로, LLM을 함께 로드하지 마십시오. 해상도가 낮으면(512×512) 훨씬 빠릅니다.

## 이미지 기록
{: id="image-history" }

`ImageHistoryStore` 타입은 생성한 이미지를 다시 생성하는 데 필요한 정보와 함께 기기에 보관합니다. 어느 엔진과도 함께 사용할 수 있습니다. 직접 호출하지 않으면 아무것도 저장하지 않습니다. 다음 코드는 [이미지에서 시작](#starting-from-a-picture) 섹션의 실행 결과를 저장합니다.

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

- **위치.** `.standard` 저장소는 앱 자체의 `Application Support/<bundle id>/ImageHistory` 폴더를 사용하며, App Group은 절대 사용하지 않습니다. `ImageHistoryStore(directory:)` 이니셜라이저는 다른 폴더를 받습니다. 이 폴더는 백업에서 제외됩니다.
- **내용.** 이미지마다 폴더가 하나씩 있으며, 여기에는 PNG, 시작 이미지(사용한 경우), `record.json` 파일이 들어 있습니다. 이 파일에는 입력한 프롬프트와 실제로 보낸 프롬프트, 모델, 리비전, 시드, 설정이 있습니다. PNG는 메타데이터를 포함해 그대로 복사하고, 다른 포맷은 PNG로 변환합니다. 시작 이미지가 없는 실행이면 `startImagePNG` 인자에 `nil`을 전달하고 `strength` 인자는 생략하십시오.
- **자동 삭제 없음.** 이미지 수에는 제한이 없습니다. `totalBytes()` 값을 표시하고 삭제 기능을 제공하십시오.
- **잠긴 기기.** 파일에 iOS의 ‘complete unless open’ 보호 클래스를 요청하므로, 기기가 잠겨 있는 동안에는 읽을 수 없습니다. `records()` 메서드는 읽을 수 없는 기록을 제외하므로, 앱이 활성화되면 다시 호출하십시오. iPhone에서는 확인하지 않았습니다.
- **이미지 위의 텍스트.** Stable Diffusion 1.x 및 2.x는 읽을 수 있는 글자를 쓰지 못하므로, 완성된 이미지 위에 직접 그리십시오. `try PictureCaption("Madrid, 2026")?.pngData(over: file)` 호출은 오른쪽 아래 모서리에 아주 작은 텍스트 한 줄을 넣은 사본을 반환하며, 어두운 부분과 밝은 부분에서 모두 읽히도록 글자에 윤곽선을 넣습니다. 사본은 방향을 바로잡은 PNG이며 파일의 메타데이터를 유지합니다. 이미지 전체를 디코딩하므로 메인 액터 밖에서 호출하십시오. `drawn(on:)` 메서드는 `CGImage` 값으로 같은 작업을 합니다. 빈 텍스트이면 결과가 `nil`이고, `PictureCaption.text` 속성에서는 줄바꿈이 공백으로 바뀝니다. 이미지 너비의 절반보다 긴 줄은 최대 15 % 더 작게 그리며, 그래도 맞지 않으면 끝부분을 ‘…’로 바꿉니다. `isTruncated(width:height:)` 메서드는 그리기 전에 이를 알려 줍니다. 저장된 PNG에는 텍스트가 들어가지 않고 `ImageHistoryRecord.caption` 속성이 텍스트를 보관합니다. 나중에 `setCaption(_:of:)` 메서드로 바꾸거나 `nil` 값으로 제거할 수 있습니다. 이 필드가 없는 앱 버전에서도 이미지는 목록에 표시되며 텍스트만 빠집니다.
- **엔진.** `ImageHistoryRecord.Engine` 값은 `.coreML`, `.flux`, `.imagePlayground`, 또는 더 새로운 버전이 작성한 기록을 위한 `.unknown(String)`입니다.

## 예제 앱의 Image 탭
{: id="the-image-tab-in-the-example-apps" }

- **시작 이미지(Core ML 전용).** 사진 앱(iOS)이나 파일에서 선택하며, 가운데의 정사각형 부분만 사용합니다. **How much to change** 슬라이더는 5 %에서 95 %까지이며, 몇 단계가 실행되는지 보여 줍니다. 이 섹션은 이미지 인코더를 크기와 함께 제시하고, 다운로드하기 전에 확인을 요청합니다. 이미지를 선택한 상태에서 인코더가 없거나, 모델이 이미지에서 시작할 수 없거나, 현재 설정으로 실행될 단계가 없으면 **Generate** 버튼이 비활성화되고 그 아래에 이유가 표시됩니다. 이전 버전에서 추가한 모델에는 이미지에서 시작할 수 없다는 안내가 표시됩니다. **Find on Hugging Face…** 버튼으로 다시 추가하십시오.
- **프롬프트 도우미(Core ML 전용).** 스타일 프리셋과 **Light, framing, lens, mood** 항목의 선택지는 프롬프트에 단어를 덧붙이기만 하며, 그 결과는 **Text sent to the model** 항목에 표시됩니다. 결과가 모델이 읽는 길이보다 길면 경고가 나타납니다. 덧붙인 단어는 맨 뒤에 오므로 가장 먼저 무시됩니다.
- **이미지 위의 텍스트(Text on the picture).** 선택 사항이며, 모델이 아니라 앱이 오른쪽 아래 모서리에 아주 작게 쓰는 짧은 한 줄입니다. Core ML로 생성하기 전에 입력하거나, 나중에 목록에 있는 이미지의 세부 정보에서 추가, 변경, 제거하십시오. 큰 이미지와 공유하는 이미지에는 텍스트가 있지만, 썸네일과 저장된 파일에는 없습니다. Mac에서 **Reveal in Finder** 버튼이 보여 주는 것도 이 저장된 파일입니다. **Use these settings** 버튼은 Core ML 이미지의 텍스트를 다시 불러오며, FLUX 화면과 Apple 화면은 텍스트를 유지하지 않는다고 알려 줍니다. 공유한 사본을 시작 이미지로 사용하지 마십시오. 모델이 글자를 기호로 바꿔 버립니다.
- **기록.** 모든 엔진의 이미지가 하나의 목록에 표시됩니다. **Save to history** 스위치는 기본적으로 켜져 있습니다. 이 스위치를 끄면 새 이미지에 **Not saved** 표시가 붙습니다. 이런 이미지는 앱을 닫으면 목록에서 사라지고, 파일은 늦어도 앱을 다시 열 때 삭제됩니다. **Use these settings** 버튼은 입력란을 채우고 복원하지 못한 항목을 알려 줍니다. **Generate again** 버튼은 같은 시드로 그 실행의 모든 이미지를 다시 생성합니다. **Delete all saved images…** 버튼은 저장하지 않은 이미지를 그대로 둡니다.
- **Image Playground.** 기록에는 Apple의 시트로 보낸 프롬프트와 스타일만 보관됩니다. 시트가 시드를 알려 주지 않으므로, 이러한 이미지에서는 **Generate again** 버튼이 비활성화됩니다.
- **앱을 나갈 때.** iPhone과 iPad에서 앱을 나가거나 화면을 잠그면 온디바이스 실행이 중단됩니다. 그 후 **The image was not finished** 안내에 **Generate again** 버튼이 표시되며, 이 버튼은 같은 설정과 시드로 첫 단계부터 다시 시작합니다. iOS가 앱을 종료하면 이 버튼은 사라집니다. 실행하는 동안에는 화면이 켜진 상태로 유지됩니다. Mac에서는 앱이 백그라운드에 있거나 윈도우를 닫은 후에도 실행이 계속됩니다.
- **FLUX 화면(Mac).** **Cancel** 버튼과 256부터 2048까지 64 단위로 조절하는 너비 및 높이 설정이 있으며, 실행마다 시드를 표시합니다. 이미지는 mflux의 메타데이터 없이 같은 기록에 저장됩니다. LoRA 파일은 기록에 보관되지 않으므로, 이미지를 다시 생성하려면 다시 추가하십시오. 앱을 종료하면 mflux에 중단을 요청합니다.

iPhone에서 이 화면들로 내장 모델을 처음 로드하는 데 약 1분이 걸렸으며, 생성된 이미지는 아직 확인하지 않았습니다. 실행 중에 윈도우를 닫는 동작은 Mac에서 테스트하지 않았습니다.

## 기기에 맞는 모델 찾기(호환성 필터)
{: id="finding-a-model-that-fits-compatibility-filter" }

`HuggingFaceSearch` 타입은 HF를 검색하고, `ModelCompatibilityChecker` 타입은 검색 결과가 **이** 컴퓨터에서 작동하는지 알려 줍니다. 확산 파이프라인의 경우 모든 `.safetensors` 파일의 크기를 합산하고 아래의 최대 메모리 배수를 적용합니다([호환되는 모델 찾기]({{ '/guide/models' | relative_url }}#finding-compatible-models) 참고). 예제 앱의 Image 탭(FLUX, macOS)에는 **Search HuggingFace…** 버튼이 있으며, 이 검색 화면에는 **Only what runs** 스위치, 접근 제한 및 종류 배지, 그리고 모델을 자동으로 입력하는 **Use** 버튼이 있습니다.

```swift
let checker = ModelCompatibilityChecker()
let hits = try await HuggingFaceSearch.search("flux schnell mflux", sort: .downloads)
for hit in hits {
    let report = await checker.check(hit.id, on: .thisDevice())
    print(hit.id, hit.gated ? "(gated)" : "", report.status.label, report.bestFit?.summary ?? "")
}
```

**`kind` 값이 중요한 이유.** 이미지 모델의 경우 디스크 크기로 다운로드를 판단하면 잘못 판단하게 됩니다.

| 종류 | 가중치 대비 최대 RAM | 레이어 단위 실행 가능 여부 |
|------|--------------------|------------------|
| `.llm` | ~1.15×(가중치 + 오버헤드 + KV) | 예 |
| `.diffusion` | **~2.2×**(텍스트 인코더 + VAE + 활성화 값이 동시에 메모리에 상주) | 아니요 |

2.2×는 가정이 아니라 측정한 값입니다. FLUX schnell 4비트는 디스크에서 9.2 GB이고 최대 메모리는 ~20 GB입니다. 실제 저장소로 검증한 결과, `.safetensors` 8.9 GB → 추정한 최대 메모리 19.7 GB, 측정값 ~20 GB였습니다. 따라서 6.8 GB FLUX는 예산이 13 GB인 Mac(여유 메모리가 아니라 Metal 작업 집합 한도)에서 **너무 큼**(too large), ~20 GB에서 **좋음**(good), ~25 GB부터 비로소 **매우 좋음**(excellent)으로 올바르게 표시됩니다. 크기만으로 단순하게 계산했다면 매번 ‘매우 좋음’이라고 했을 것입니다.

`hit.gated` 속성은 HuggingFace 로그인이 필요한 저장소를 표시하므로(black-forest-labs의 FLUX 저장소는 접근이 제한됨), 접근이 제한되지 않은 미러를 대신 선택할 수 있습니다.

## LoRA 참고 사항
{: id="lora-notes" }

`TonamoxImageGen` 모듈은 **로컬 `.safetensors` 파일만** 받습니다(경로에 파일이 없으면 `ImageGenError.loraNotFound` 오류 발생). Hugging Face의 LoRA는 먼저 다운로드하십시오. LoRA를 여러 개 사용하면 각각 스케일을 받습니다. mflux는 엄선한 스타일(`--lora-style`)과, 직접 LoRA를 만들기 위한 `mflux-lora-library` / `mflux-train` 툴체인도 제공합니다. 이는 학습이 아니라 로드를 담당하는 `TonamoxImageGen` 모듈의 범위를 벗어납니다.
