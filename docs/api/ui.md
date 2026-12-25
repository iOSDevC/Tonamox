---
layout: docs
title: TonamoxUI
parent: API Reference
nav_order: 2
description: "TonamoxUI API reference — prebuilt SwiftUI tabs for text chat, vision and OCR, a model list section and a Hugging Face model browser."
---

# TonamoxUI
{: .no_toc }

Prebuilt SwiftUI views. Import `TonamoxUI` and compose the public tab views — `TextChatTab`, `VisionTab`, `OCRTab` — into your own `TabView`. The library ships no top-level `ContentView`; you own the container. (`ContentView` exists only in the bundled `TonamoxExample` demo app, not in the `TonamoxUI` library. That app no longer uses these three tabs: its Chat tab is one multimodal chat built on `Model.capabilities`; see [The example apps]({{ '/guide/models' | relative_url }}#the-example-apps).)

## Table of contents
{: .no_toc .text-delta }

1. TOC
{:toc}

---

## Composing the tabs

`TonamoxUI` ships individual tab views. Compose them into your own `TabView` — you own the top-level container. (Add a Voice tab yourself by importing `TonamoxVoice` and placing its `VoiceChatView`.)

```swift
import SwiftUI
import TonamoxUI

@main
struct MyApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                TextChatTab()
                    .tabItem { Label("Text", systemImage: "text.bubble") }
                VisionTab()
                    .tabItem { Label("Vision", systemImage: "eye") }
                OCRTab()
                    .tabItem { Label("OCR", systemImage: "doc.viewfinder") }
            }
        }
    }
}
```

---

## Tabs

| Tab | Module | Description |
|-----|--------|-------------|
| **Text** | `TonamoxUI` | Multi-conversation chat with streaming. Model menu with a **Downloaded** section first, then MLX and GGUF. `TextChatTab(offersHuggingFaceSearch: true)` adds **Find on Hugging Face…** at the top of the menu. A model that is not downloaded shows a [download placeholder](#downloading-on-demand) instead of the chat. |
| **Vision** | `TonamoxUI` | Image analysis — Standard and Stream modes. Model picker with **Downloaded** and **Available** sections. A model that is not downloaded shows a download placeholder in place of **Analyze Image**. |
| **OCR** | `TonamoxUI` | Receipt and document extraction with FastVLM or Granite Docling. A model that is not downloaded shows a download placeholder in place of **Extract Document**. |
| **Models** | `TonamoxUI` (`ModelSection`) | No tab type. `ModelSection` is a `Section` of model rows with download (through `ModelDownloads`: the paths the backends load, the Hugging Face token, a free-space check, cancel and resume), delete, and backend, fit and speed badges; place it in your own `List`. A row does not start a file that the [Hugging Face browser](#hugging-face-browser) is downloading, and its delete also unregisters a model added from search. |
| **Voice** | `TonamoxVoice` | No tab type. Place `VoiceChatView(llm:)` in your own tab for turn-based voice chat. See [TonamoxVoice]({{ '/api/voice' | relative_url }}). |
| **Docs** | `TonamoxDocs` | `DocsTab`: document library and RAG chat. Requires `TonamoxDocs` import. Shows a download placeholder until its two models are on disk. See [TonamoxDocs]({{ '/api/rag' | relative_url }}). |

---

## Downloading on demand

No tab downloads a model until the user asks. When the selected model (or, for `DocsTab`, one of
`DocsTab.neededModels`) is not on disk, the tab shows TonamoxCore's `ModelDownloadPlaceholder`: the model, what it is
for, its size, the free space with a warning when it may not fit, and **Download**. Progress and **Cancel
download** follow, or the error and **Retry download**; when the files are on disk the tab continues on its own and
loads the model from there. A GGUF this chip cannot run, or that only layer streaming would run on iPhone or iPad, shows
the reason instead of **Download**; one that is only too large keeps the button next to a warning. A model already on
disk loads as before, on send, run or (`DocsTab`) appearance. On their first appearance the pickers start on a downloaded
model when there is one; after that they keep the user's
choice, even a catalog model that is downloading or was deleted. See
[Download on demand]({{ '/api/core' | relative_url }}#download-on-demand) for the view and `OnDemandDownloads`.

Each tab takes `autoDownload: Bool = false`. Pass `true` for the earlier behaviour, where a model that is not on disk
downloads without asking: on send (`TextChatTab`), on run (`VisionTab`, `OCRTab`) or as soon as the tab appears
(`DocsTab`).

```swift
TextChatTab(offersHuggingFaceSearch: true)   // asks before downloading
DocsTab(autoDownload: true)                  // downloads Qwen3 1.7B and FastVLM on first appearance
```

---

## Model Badges

`ModelSection` rows show per-model badges. (The Text tab's model picker shows none: it lists downloaded models first, then MLX and GGUF sections, and marks the downloaded ones.)

The Text and Vision pickers read `ModelDownloadCenter.shared.revision`, so they redraw when a download finishes or a model is deleted, and a selection that pointed at a deleted model added from search resets. A deleted catalog model stays selected and, like any catalog model that isn't downloaded, shows the download placeholder (with `autoDownload: true`, it downloads again on the next send). In the Text menu's **Downloaded** section a model that can't load now is disabled with the reason: *needs a newer chip* (a GGUF on an iPhone or iPad chip before the A13), *too large now* (`HardwareAnalyzer` rates it *Too Large*, *Streaming* for MLX, or, on iPhone and iPad, a GGUF that only layer streaming would run) or *device only* (MLX on the Simulator). The Vision picker leaves out the downloaded models that can't load now, for the same reasons. Selecting a model never loads it; loading happens on send or run, behind `ModelManager`'s memory guard.

| Badge | Meaning |
|-------|---------|
| <span class="badge badge-mlx">MLX</span> | GPU inference via mlx-swift |
| <span class="badge badge-gguf">GGUF</span> | Full load via llama.cpp |
| <span class="badge badge-stream">STREAM</span> | Layer-streaming via llama.cpp (low-RAM mode), on macOS only |

Fit level badges show device compatibility (label and SF Symbol from `ModelFitLevel`):

| Label | Symbol | Color | Fit level |
|-------|--------|-------|-----------|
| Excellent | `checkmark.seal.fill` | green | >40% RAM headroom |
| Good | `checkmark.circle.fill` | blue | 20–40% headroom |
| Marginal | `exclamationmark.triangle.fill` | orange | <20% headroom |
| Streaming | `arrow.down.circle.fill` | purple | Layer-streaming required; on macOS only, *Too Large* elsewhere |
| Too Large | `xmark.octagon.fill` | red | Not runnable on this device; the row is dimmed |

On an iPhone or iPad chip before the A13, a GGUF row has no fit or speed badge: it is dimmed and says **Needs a Newer
Chip** where the download button would be.

A speed badge follows when the chip's memory bandwidth is known: `~N tok/s`, or `~N–M tok/s` for a mixture of
experts (an uncalibrated range). It is omitted otherwise, including on iPhone, where Tonamox knows no bandwidth.

---

## Individual Components

Use individual tabs and components directly:

```swift
import TonamoxUI
import TonamoxCore

// Prebuilt tab views
TextChatTab()
VisionTab()
OCRTab()

// Models browser component: build a Section from a [Model] array.
// (There is no `ModelsTab` in TonamoxUI — compose `ModelSection` inside your own List/Form.)
ModelSection(
    title: "Text",
    icon: "text.bubble",
    color: .green,
    models: Model.textModels  // leaves uncensored models out; Model.uncensoredModels lists them
) { model in
    // handle the model's "Test" tap
}
```

---

## Keeping the screen awake

`ScreenAwakeCoordinator.shared` (`@MainActor`) is the single writer of `UIApplication.isIdleTimerDisabled`: Auto-Lock
stays off while any `ScreenAwakeReason` is held, so one feature releasing its reason does not turn the screen off
under another. `setHeld(_:for:)` adds or removes a reason and writes the flag; `heldReasons` and `keepsScreenAwake`
read the state. On macOS it only tracks the reasons. TonamoxUI declares `ScreenAwakeReason.download`; an app adds its
own with `ScreenAwakeReason("name")`. Write the flag only through the coordinator, or the next `setHeld` overwrites it.

```swift
extension ScreenAwakeReason {
    static let upload = ScreenAwakeReason("upload")
}

ScreenAwakeCoordinator.shared.setHeld(true, for: .upload)
// ...
ScreenAwakeCoordinator.shared.setHeld(false, for: .upload)
```

The flag keeps the screen from locking on its own; it does not keep an app running once the user locks the phone or
leaves the app.

---

## Hugging Face browser

Search Hugging Face, see which repos run on a device and why, download one and try it. Six public types; none
brings its own navigation container, so they fit a `NavigationStack`, a `NavigationSplitView` or a sheet.

| Type | What it is |
|------|------------|
| `HFModelSearch` | `@MainActor @Observable` state: `init(query:devices:compatibleOnly:pipelineFilter:)` and `search()`. `search()` starts over, so call it once: a `.task` inside a tab or a stack's root runs again on return. Fetched repo snapshots are cached; changing the device re-evaluates them offline. When Hugging Face answers HTTP 429 nothing is cached and no request is made until the limit resets; then it retries once, while a list or detail view is on screen. `pipelineFilter` (an `HFPipelineFilter` from TonamoxCore, such as `.chat`; `nil` by default) hides results whose declared pipeline it does not admit, and the list's controls name the pipelines it keeps. |
| `HFModelSearchList` | `init(search:selection:)`. Search field, format filter (starts on GGUF on the Simulator), sort, device picker (only with more than one device), **Compatible only**, and a verdict badge per row (plus **Adapter, not a model** for an adapter repo). Under the results it says how many **Compatible only** hides and why: too much memory (with the smallest need and the device's limit), a format or type Tonamox cannot load, or not a chat model. While Hugging Face limits requests a notice counts down to the retry, and offers **Try again** if that one is limited too. Selecting a row sets `selection` to its repo id. |
| `HFRepoDetailView` | `init(repoID:search:)`. Fetches the repo if needed. Opens with one verdict card: **Works on this iPhone** with the recommended version (quantization), its download size and the memory it needs against the device's limit (**Tight fit** or **Runs slowly** instead when that version only fits marginally or by layer streaming, with the fit caveat; a recommended version of 1 or 2 bits adds a line saying that quality drops a lot); **Too large** with the smallest version and how far it is over; **Not a standalone model** for an adapter (LoRA), naming the base, with no download (**Probably an adapter, not a model** when only a file name says so); or the blocking finding. When only memory rules the repo out, a section below suggests a text model from the catalog that fits the device chosen in the search, **This one fits and is similar** (same model or family) or **This one fits**, with its name, size and a button that shows its page in place, with a way back; no request is made until then. Then a **Download** section for repos rated runnable (quant picker, size and free space, progress, Cancel/Resume, **Try it**: load, one 32-token reply, unload), the versions smallest first (plain-language hint, size, memory bar, one **Recommended** badge, dimmed rows that cannot load with the reason; every row is dimmed when a non-memory blocker rules the repo out), files that are not versions (adapters, projectors, importance matrices), then the technical findings collapsed, device, model and license. A key button and the gated error open the token form. |
| `DownloadedModelsList` | `init(extraFolders: [URL] = [])`. Everything on disk under the model storage root and the Caches folder earlier versions used, finished or paused, with Try it, Resume, Cancel and Delete (unload every model reading the file, files, record, registry), plus the keep-awake switch. Try it and Resume are off for a file whose size is unknown (no record or catalog entry). A paused `.partial` whose finished file is already on disk (left in Caches by an older build) shows as **Leftover**: no Resume, and Delete removes only that partial. `extraFolders` are folders outside the model folders whose incomplete splits are listed too, so they can be deleted. Sets the title "Downloads". |
| `ModelDownloadCenter` | `ModelDownloadCenter.shared`: the single running download. `revision` changes whenever models are downloaded, deleted or registered, here or through a download placeholder (`OnDemandDownloads`); `keepsScreenAwake` (while a download runs it holds `ScreenAwakeReason.download` in [`ScreenAwakeCoordinator`](#keeping-the-screen-awake); changing it mid-download applies at once); `isBusy`. `isDownloading(_:)` says whether this center, a `ModelSection` row or a download placeholder is writing a model's file; `delete(_:)` unloads every model reading that file, removes its finished and partial files, forgets its record and unregisters a model added from search (catalog models stay registered), and throws while a download writes the file. It records each download started from a search result with `DownloadRecords` and registers it when it finishes; resuming a catalog file does not record it (see [Keeping downloads across launches]({{ '/guide/models' | relative_url }}#keeping-downloads-across-launches)). `reloadSharedState()` re-reads `DownloadRecords.standard`: it registers the records that appeared, unregisters the models it listed whose record is gone (another app of the group deleted them), and bumps `revision`. The center calls it on every `TonamoxSharedStorage.didChangeNotification` about `.models`; call it yourself when the app becomes active, since a suspended app misses those signals. Card controls: `status(of:)` (`ModelDownloadStatus`), `runsDownload(of:)` (whether this center's own transfer writes that model's file, so `pause()` and `cancel(_:)` stop it), public `start(_:records:)`, `pause()` (keeps the `.partial`, survives a relaunch), `resume(_:)`, `cancel(_:)` (removes the partial and the search record, never a finished file) and `deleteInstalled(_:filesInUse:extraFolders:)` (returns bytes freed; throws `ModelDeleteRefusal`: `.inUse`, `.downloading`, `.outsideModelFolders` or `.notOnDisk`, each with `name:`); see [Download controls]({{ '/guide/models' | relative_url }}#download-controls-and-deleting-a-model-tonamoxui). With `ModelDownloads.enableBackgroundTransfers(sessionIdentifier:)` a GGUF download, or an MLX snapshot as one group of per-file tasks, runs as a background `URLSession` transfer ([Background downloads]({{ '/guide/models' | relative_url }}#background-downloads-ios)): `allowsCellularDownloads` (default `false`, read at each start or resume), `activity` (`ModelDownloadActivity`: file key, model name, format, done, total, state `downloading`, `waitingForNetwork`, `paused`, `verifying`, `finished`, `failed(String)` or `cancelled`) and `activityChanged` (called on every change, progress included, for a Live Activity; throttle it), `backgroundFileKeys` (running or paused transfers; an MLX snapshot counts once, under its model's file key) and `cancelDownload(fileKey:)` (what a Live Activity's stop button calls; it stops every file of a snapshot). `activity` is also set for foreground downloads. |
| `EnvironmentValues.hfRepoCaution` | An `HFRepoCaution`, default `.none`. `HFRepoCaution(id:_:)` wraps a `@Sendable (_ repoID: String, _ tags: [String]) -> String?` closure and compares by `id`, so give each rule its own stable id. When it returns text, `HFModelSearchList` shows it under the repo id of that row (VoiceOver reads it last) and `HFRepoDetailView` under the repo id at the top, with an orange shield, verbatim. The detail page passes the tags of the search result it came from (none when the repo is not in the results). TonamoxUI applies no rule of its own; TonamoxTerminal sets it to mark models whose safety training was removed. |
| `EnvironmentValues.hfSuggestsUncensored` | `Bool`, default `false`. Whether `HFRepoDetailView` may suggest a catalog model without safety filters in place of a repo that does not fit. TonamoxTerminal passes its **Also Show Models with No Filters** switch. |
| `HuggingFaceTokenSection` | `init()`. Two `Form` sections that save, show and remove the read token for gated repos (`KeychainDownloadAuth`). Its note says the token stays in this device's Keychain, unsynced, and that apps sharing Tonamox storage through an App Group read the same token. |

```swift
import SwiftUI
import TonamoxCore
import TonamoxUI

// In a stack (iPhone): judge repos against this device only and hide the ones that won't run.
struct FindModels: View {
    @State private var search = HFModelSearch(query: "qwen", devices: [DevicePreset.thisDevice()],
                                              compatibleOnly: true)
    @State private var selection: String?

    var body: some View {
        NavigationStack {
            HFModelSearchList(search: search, selection: $selection)
                .navigationTitle("Hugging Face")
                .navigationDestination(item: $selection) { HFRepoDetailView(repoID: $0, search: search) }
        }
        .task { search.search() }
    }
}

// In a split view, with every device preset to compare against:
struct FindModelsSplit: View {
    @State private var search = HFModelSearch()
    @State private var selection: String?

    var body: some View {
        NavigationSplitView {
            HFModelSearchList(search: search, selection: $selection)
        } detail: {
            if let selection { HFRepoDetailView(repoID: selection, search: search) }
        }
        .task { search.search() }
    }
}

// A caution of the app's own on some repos; set outside navigationDestination so the repo page gets it too:
HFModelSearchList(search: search, selection: $selection)
    .navigationDestination(item: $selection) { HFRepoDetailView(repoID: $0, search: search) }
    .environment(\.hfRepoCaution, HFRepoCaution(id: "myapp.adult") { _, tags in
        tags.contains("not-for-all-audiences") ? "Adult content" : nil
    })

// Elsewhere:
NavigationStack { DownloadedModelsList() }   // extraFolders: [URL] also lists incomplete splits in those folders
Form { HuggingFaceTokenSection() }

// A chat's model finder: text-generation, image-text-to-text and any-to-any repos, plus undeclared ones.
let chatSearch = HFModelSearch(query: "qwen", devices: [DevicePreset.thisDevice()],
                               compatibleOnly: true, pipelineFilter: .chat)
```

Call `DownloadRecords.standard.registerDownloaded()` once at launch (for example in your `App`'s `init`) so models
downloaded in an earlier run are in the pickers before the first view draws. An app that shares storage through an
App Group calls `TonamoxSharedStorage.configure(appGroup:)` before it, and refreshes when it becomes active:

```swift
@main
struct MyApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        TonamoxSharedStorage.configure(appGroup: "group.com.example.apps")
        DownloadRecords.standard.registerDownloaded()
    }

    var body: some Scene {
        WindowGroup { ContentView() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { ModelDownloadCenter.shared.reloadSharedState() }
            }
    }
}
```

Limits: one download at a time; no background downloads unless the app calls
`ModelDownloads.enableBackgroundTransfers(sessionIdentifier:)` (otherwise about 30 s of background time, then Resume
continues from the partial file); `ModelDownloadCenter` uses `UIApplication.shared` on iOS, so it is not
app-extension-safe; on the Simulator MLX can't run and "this device" is the Mac's memory.

## Localization

TonamoxUI ships English (the development language), Spanish, Korean and Simplified Chinese in
`Sources/TonamoxUI/Localizable.xcstrings` (no native speaker has reviewed the Korean and Chinese texts), compiled by both `swift build` and Xcode; the package declares `defaultLocalization: "en"`. The language follows the
host app: iOS shows a framework in the app's own localization, so an app whose only language is Spanish (development
region `es`, as TonamoxTerminal) gets Spanish screens, and an English-only app gets English even on a Spanish
device. List the languages in your app (an `.lproj` each or `CFBundleLocalizations`) to follow the user's setting.

The compatibility checker's screens word TonamoxCore's typed values (`FindingFact`, `FitVerdict`,
`DevicePreset.basis`) themselves, so the headline, every finding and caveat, the «Detalles técnicos» rows, the
verdict card and the device names and memory sources are Spanish too; GB, MB and token counts use the app's locale
("8,0 GB"). Code identifiers inside those sentences (`model_type`, file paths, keys, llama.cpp builds) stay verbatim.

Not translated: download error descriptions (`ModelDownloadError`, `DownloadConflictError`) and the
`ModelDownloadPlaceholder` view, which stay English; a system error message or a llama.cpp milestone note inside a
finding; findings from other modules' rules (TonamoxImageGen's Core ML checks), which keep Core's English; prompts
sent to a model (Try it's question, the Vision tab's default prompt); model and repo names.

`scripts/check_tonamoxui_strings.py` (standard-library Python) checks the catalog: every `String(localized:)` /
`Text(…, bundle: .module)` literal has a key, every key has a Spanish value with the same number of format
specifiers, and no SwiftUI initializer takes a literal without `bundle: .module`. Run
`python3 scripts/check_tonamoxui_strings.py` from the repository root; add `--build-dir <scratch path or
DerivedData>` after a build to compare the exact keys the compiler extracted (`%@` vs `%.1f`), and `--missing` to
print missing keys as JSON.
