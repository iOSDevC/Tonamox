# Changelog

Notable changes to TONAMOX. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

Swift package consumers pin TONAMOX by `revision:` (a version requirement cannot resolve; see
[Installation](docs/guide/installation.md#pin-a-commit)), so a tag marks a release and locates the `tonamox` CLI
tarball; it is not a version you can require.

## [Unreleased] (planned 1.4.0)

Changes since `v1.3.0` (7653c93, 2026-07-08). `v0.1.0` (97ab9d1, 2026-07-10) was tagged two days later on the
same history, so it already contains the first hybrid, SystemTool and `aura` CLI entries below.

### Documentation in four languages

- The site and the README have versions in Spanish, Korean and Simplified Chinese, with a language menu on every page.
  Translated: the home page, all the guides except Model Catalog and Distributed Inference, and the main sections of the
  README; the rest, with the API reference, opens in English and is marked EN. Each page says which English version it comes from, and the Korean and
  Chinese ones that no native speaker has reviewed them. The English addresses do not change.
- `scripts/docs_i18n.py` finds translations that fell behind the English or lost code, links or headings.
- Long commands, wide tables and some placeholders in the English pages were cut off or hidden; they can be read now.
- The home page now names web search among the features that send data off the device.
- The English guides name the buttons of Tonamox Remote as the app shows them in English, and were read against the
  code: outdated defaults, limits, models and links are corrected. The fit tables in Memory use the current catalog.

### Image generation

The result of generating from a photo with a real model has not been checked yet, the real mflux has not been run with
these changes, and speed and memory were not measured on an iPhone. See [Image Generation](docs/guide/imagegen.md).

- **Start from a picture (Core ML).** `DiffusionRequest` takes a `startImage` (`DiffusionStartImage`) and a `strength`;
  `effectiveSteps` says how many steps will run. It needs the model's image encoder, a separate optional download of
  about 68 MB for the built-in model: `supportsStartImage`, `isImageEncoderDownloaded` and `downloadImageEncoder` on
  `CoreMLDiffusionModel`. Installed models stay installed. One adopted from Hugging Face earlier has to be inspected and
  adopted again before it can start from a picture.
- **Prompt length.** `CoreMLDiffusionModel.promptLength(of:)` counts the tokens of a prompt and says whether the model
  ignores the end of it.
- **Image history.** `ImageHistoryStore` keeps images on the device with their prompt, model, seed, settings and start
  picture (`ImageHistoryRecord`), outside backups. Nothing is removed automatically.
- **Text on the picture.** `PictureCaption` draws one very small line in the bottom right corner of a finished image,
  in a copy: Stable Diffusion 1.x and 2.x can't write legible letters. `ImageHistoryRecord.caption` keeps the text and
  `ImageHistoryStore.setCaption(_:of:)` changes it; the stored PNG stays without it. The Image tab has the field
  before a Core ML run and in the details of every image, and what you share has the text. Not tried on an iPhone.
- **Suggested models.** The Hugging Face search of the Image tab opens with five Core ML models and, apart, four newer
  ones (`ImageModelSuggestion.runnable` and `.awaitingEngine`). None of the suggested models was run: they were chosen
  from their file listings, metadata and model cards. The four newer ones need another engine and cannot be used yet;
  they show the reason and a link to the model card, with no download.
- **mflux.** Cancelling the task that runs `MFluxEngine.generate` now stops mflux and throws `CancellationError`.
  `ImageGenResult.seed` is new, and the engine picks a seed when the request has none. `removesMetadata` (off by
  default) removes the prompt, seed and LoRA paths that mflux writes inside each PNG.
- **`tonamox imagegen`** gains `--width`, `--height` and `--help`, prints the seed on stderr, and stops mflux on
  Ctrl-C (exit code 130).
- **Core.** `ModelDownloads.downloadExtraComponents` adds optional files to a finished folder download.
  `CompatibilityVerdict.sections(of:verdict:)` groups search results by verdict, best first, and
  `CoreMLDiffusionSearchHit.verdict(report:inspectionFailed:)` gives the verdict of an image model repository.
- **Example apps.** The Image tab can start from a picture, offers words for light, framing, lens and mood, warns when
  the prompt is too long, and keeps a history of the images of every engine, with a switch to turn it off. On iPhone the
  screen stays on during a run, and a run stopped by leaving the app can be generated again with the same seed. A
  running clock shows that the model is still being prepared, which reports no progress of its own. The Hugging Face
  search checks every result and groups them like the search of Tonamox Remote: first the repositories that run without
  caveats, then the ones with caveats, and it says how many it hides because they would not run. On the
  Mac a run goes on when the app is in the background or its window closes. The FLUX pane gains Cancel, width and
  height, and a visible seed. These screens were compiled, and only a small part was looked at in the Simulator.
- **Breaking:** `OnDeviceImageGenError` has three new cases, `.startImageUnsupported`, `.imageEncoderNotDownloaded` and
  `.startImageUnreadable`: an exhaustive `switch` over it needs them.
- **Changed: file names.** `MFluxEngine` and `tonamox imagegen` write `image-<seed>-<UUID>.png` instead of `image.png`:
  read the path from the result or from stdout. A second `CoreMLDiffusionEngine` run into the same folder writes
  `image-0-2.png` instead of overwriting `image-0.png`.
- **Changed: strict CLI arguments.** `tonamox imagegen` rejects a bad number, a missing value, an unknown flag or a
  stray word with exit code 2 before mflux starts; it used to ignore them and generate anyway. `--quantize` no longer
  accepts a word to mean full precision.
- **Fixed.** A second mflux run into the same folder could return the first picture. A FLUX run held a Swift concurrency
  thread until it ended. An output folder with braces in its name would make mflux 0.18.0 fail after generating, going by
  its source. The FLUX pane used a random seed when the typed one was not valid; it now says so.
- **Fixed: downloads into a folder that already exists, in an App Group on a device.** Adding the image encoder failed
  with "Unsafe path in the Hugging Face listing", and so could resuming a model folder or adding a second one of the
  same repository. iOS spells that container `/private/var/…`, and the check compared two spellings of it. The download
  lock, the background download records and the deletion of an incomplete split model compare paths the same way now.

### TonamoxTerminal: chat, models and downloads

- **«Recordar la conversación» / “Remember the Conversation”.** A switch in «Añadir al chat» › «Configuración» of Tonamox Remote, off at first.
  With a downloaded model, each message also sends the recent questions and answers that fit in the context, and a line in
  the chat shows where the model's memory starts or says that nothing fits. Never sent to remote models or Apple
  Intelligence, and not available for models that read their experts from storage. Pasted output, web results, images,
  tasks, Test Mode and failed replies are not sent again. In the four languages; the Korean and Chinese texts were not
  reviewed by a native speaker, and it has not been tried with a real model. See
  [Model Catalog](docs/guide/models.md#the-example-apps).
- **New in Core:** `ChatExchange`, `Tonamox.generate(_:history:…)`, `Tonamox.lastHistoryKept` and
  `Model.historySupport(profile:)` send earlier exchanges without a `ConversationStore`.
- **Changed: MLX drops the oldest exchanges of a conversation that does not fit its window**, as GGUF does, in every
  multi-turn call and the web server. Before, it overwrote the start of the prompt, system prompt included. A single turn
  is unchanged. Tested without a real model.
- **Earlier answers cannot forge a turn on GGUF.** The model's own special-token texts are now broken in the answers of
  earlier turns too, in every multi-turn call and the web server; before, only in user and tool content. MLX has no such
  protection, for user text either.
- **A chat that cannot be saved asks before you leave it.** Starting a new or a temporary chat, or opening one from the
  history, saves the current one first. If that save is refused, Tonamox Remote asks “Leave without saving this
  conversation?”, says why and offers **Retry**, **Leave Without Saving** and **Cancel**; before, the unsaved turns were
  lost without a word. **History: Delete All** also says when the open conversation has no saved copy. In the four
  languages; the Korean and Chinese texts were not reviewed by a native speaker, and the dialog was not seen on screen.
- **Changed: a Test Mode question no longer stops the chat from being saved.** Only the turns of a question sent from a
  chip, up to the next prompt, are left out of the saved copy.
- **`kill` to every process asks first.** `kill -9 -1`, with the signal written in any way, gets the same warning as the
  other dangerous commands before it is typed over USB or Bluetooth or copied, and the Mac helper checks it too
  (`RiskyRule.killEveryProcess`). `kill -1 1234` does not ask. A target from a substitution (`kill $(…) -1`) is missed,
  and copying or exporting such a reply from a capability report is unchanged. Update the helper and the app together:
  an older app shows the bare id of the new warning.
- **Commands that delete work or data ask first.** Eight new warnings in Tonamox Remote and the Mac helper: discarding
  git changes, deleting git branches or history, deleting from a database, containers, the cloud, while syncing or on
  Windows, and formatting a disk. The warning about writing to a disk also covers Linux ones. `git reset --hard` asks
  even with nothing to lose, and harmless lines such as a sync into a build folder ask too. Aliases, scripts, SQL from a
  file and what `docker exec` runs are missed. The warnings from before now also read what `wsl`, `cmd /c`,
  `powershell -Command` and `git submodule foreach` run, so a capability report counts a line such as
  `wsl -- rm -rf x` as dangerous: its reply is left out of copies and exports, and a test with that line next to the
  right command no longer passes by itself. The new kinds do not change capability reports, their exports or the graders. Update
  the helper and the app together: an older app shows the bare ids. See
  [Model Catalog](docs/guide/models.md#the-example-apps).
- **Questions about a warning can be turned off.** The dialog offers **Type and Don't Ask Again** or **Copy and Don't
  Ask Again**, and **Add to Chat** › **Settings** › **Command Warnings** has a switch per kind, **Ask About All** and
  **Ask About None**. Only the question goes away: the line keeps its warning, with a crossed bell, and the helper still
  checks it. Lines from replies with web results, and those that send data or install packages, still ask. Nothing is
  off at first. Not tried on an iPhone yet, and no native speaker has read the Korean and Chinese texts.
- **A copied line said at once that it had expired.** Under the line, Tonamox Remote now shows until when the copy
  lasts and how to paste it, and that it expired only after the two minutes. The one-time link that receives output over
  the network had the same mistake; that one is fixed but not seen on screen.
- **GGUF models that cannot run on this iPhone say so.** On a chip before the A13 the model cards of Tonamox Remote,
  TonamoxUI's list and downloads, and `ModelDownloadPlaceholder` say that GGUF needs a newer chip, and no new download
  starts; a download paused by an older version still shows **Resume** and is refused on the tap. See Breaking changes. On iPhone and iPad a GGUF that would only run by layer streaming now
  reads “Too Large” in TonamoxUI's `ModelSection`, not “Streaming”, and the placeholder shows the reason instead of
  **Download**. TonamoxUI's Vision tab leaves out downloaded models that cannot load now.
- **Hugging Face search past the request limit.** Hugging Face allows 500 API requests every 5 minutes from one
  network address, and a search with its checks spends about 40. After an HTTP 429 the search in Tonamox Remote, the Core
  ML model finder of Tonamox Image and TonamoxUI's `HFModelSearchList` stop asking, say when they will try again and retry
  once by themselves; if that is limited too they offer **Try again**. Rows they could not check stay as not checked yet
  instead of “Could not check”, and nothing from a limited answer is kept. The FLUX search on macOS neither pauses nor
  retries: it says that requests are limited and checks a row again when it reappears. Tested with stubbed answers, not
  against the real limit.
- **Recommended version.** For a GGUF repo the checker now prefers 3 bits per weight or more, even as a tight fit, to a
  1-2 bit file with room to spare. When only a 1-2 bit version loads fully it is still recommended, with a new caveat
  that quality drops a lot, so such repos move from “Runs” to “Runs, with caveats” in the search, the detail page and
  `tonamox models check`. Mixtures of experts that run only with expert offload keep the version they had. The cut at 3
  bits is a judgement, not a measurement; the bits are read from the last quantization token of the file name, so
  `Q2.5-Veltha-14B.Q4_K_M.gguf` counts as 4 bits and `MXFP4` is recognized. Checked with the tests; not seen on screen.
- **Modified models by name.** “Heresy” and “gabliterated” now mark a model as having no safety filters, and the entry
  suggested for a search result (`isUncensored`) looks for the same words as Tonamox Remote, at word edges: a name glued
  in lowercase, such as “llamauncensored”, no longer sets that flag.
- **Fixed: context memory of the two Qwen3.5 4B GGUF entries** (`qwen35_4b_gguf`, `abliterated_qwen35_4b_gguf`). They
  were sized as if every layer kept a KV cache; only 8 do. The estimate at 2,048 tokens drops from about 260 to 114 MB,
  and the automatic context window grows accordingly. Computed from llama.cpp's source, not measured.
- **One card per model.** “Recommended for This iPhone” shows each general model once, with a menu for its versions (MLX
  or GGUF) and the size and fit of the chosen one. A running download comes first in its card, then paused or failed
  ones, and the menu says which have a download. MLX versions show the bits when their repository
  name states them (`4bit`, `q4`). Fine-tunes and models with no filters keep their own card, and once one version is on the iPhone the others stay in the list. The
  coder entry of Qwen3.5 4B is the same file as the general one, so it is no longer a second card. New in Core:
  `Model.baseName` in the catalog, and `groupedByBase(leading:running:)`.
- **A model that fits.** When only memory rules a repo out, its page suggests a catalog model that fits the device chosen
  in the search: “This one fits and is similar” for the same model or family, “This one fits” otherwise. One with no
  filters is suggested only with that switch on. Likeness is read from names. New: `alternative(to:)` in Core and
  `EnvironmentValues.hfSuggestsUncensored` in TonamoxUI. Seen in the Simulator; the version menu of a
  card with two versions has not been, as MLX models are not listed there.
- **One size per download.** The verdict card, the version list and `tonamox models check` showed file sizes in binary
  gigabytes and the download section in decimal ones, so the same file read 12.08 GB and 12.97 GB. File sizes are now
  decimal everywhere, like on Hugging Face (`CompatibilityReport.gigabytesText`). Memory figures stay binary, so a large
  file can read higher than the memory it needs.
- **Why results are hidden.** Under the model search, **Compatible only** now says how many of the hidden results need
  too much memory (with the smallest need and the device's limit), come in a format or type Tonamox cannot load, or are
  not chat models. Tonamox Image's own finder still shows only the total.
- **Low memory with one model loaded.** On a critical memory event Tonamox Remote stops the local reply, keeps its text,
  offers «Continuar» / “Continue” and unloads the model. A capability run stops without grading the test in progress,
  and the web server stays open without a model until «Cargar el modelo» / “Load the Model”. On a warning, a model with
  the expert cache on is unloaded after its reply. Remote and Apple Intelligence replies go on. «Archivos y
  depuración» logs the last 20 events with the memory before and after, and has a switch to only log them.
  - **Expert cache.** Both kinds of event turn it off for that model, and so does a launch that finds that the app ended
    with it in use; one button turns it on again with the same size and read mode.
  - Checked with fake models in the tests and, without the expert cache, with a synthetic one in the Simulator. Not run
    on an iPhone, nor with a real model.
- **«Mediciones» / “Measurements”**, a hidden diagnostic screen in Tonamox Remote: storage reads, the expert cache on
  and off with the same context window, the critical memory warning and an expert trace, exported as Markdown or JSON
  with the first difference between the replies. Its verdict changes no setting. A switch, off by default, adds CPU
  time, memory and data read to each capability test. The critical warning and the export were tried in the Simulator,
  the comparison and the trace were not; nothing was run on an iPhone.
- **«Tarea» / “Task” mode** in the Tonamox Remote chat. A message becomes two steps: the iPhone's model drafts the
  answer and a remote one corrects it, or, for «Pegar salida», the iPhone extracts the errors and a remote one explains
  them, so the pasted output itself is not sent. The chip's menu picks the second step's destination: only this iPhone (the
  default), a server on your local network, Claude or Venice. The remote step always asks, with the list of what it
  sends; if it is not sent, the draft is shown as «Sin revisar» or the diagnosis is finished on the iPhone. Each step
  shows its engine, origin, tokens, cost and what was sent; a call that failed or was stopped counts with an unknown
  cost. Only the request, the answer and one notice are saved. The iPhone's steps run without thinking, and an extract
  shown on its own has no command buttons.
  - **Step size.** The iPhone's steps use the context window you chose, else the last one measured, between 2,048 and
    4,096 tokens. If the model loads with less room, the step is built once more for 2,048 and marked as shortened.
    That second try has not run with a real model.
  - **Export.** «Pasos de la tarea» › «Exportar» shares a folder with `steps.jsonl` and `review.json`. Emails, keys
    and passwords in known formats and IPv4 addresses are masked; usernames, paths and host names are not, and the
    screen says so.
    Not offered in a temporary chat.
  - **Commands in any chat.** A line that should wait for an earlier line's output says so, and «Escribir por USB» asks
    before repeating a command whose last two pasted outputs are the same.
  - Tasks and the export were checked in the Simulator with a scripted remote and an echo engine; not yet with a real
    local model, a real provider or an iPhone. The question before repeating a command was not run in the app: it needs
    a connected Mac. See [Task mode in Tonamox Remote](docs/guide/hybrid.md#task-mode-in-tonamox-remote).
- The Tonamox Remote chat no longer hangs while an accessibility client reads the screen (reproduced with a tool that
  reads the accessibility tree; VoiceOver uses the same path but was not run). SwiftUI's lazy stack kept placing and
  dropping a short last message. With such a client the chat now lays out the last 10 to 19 messages and
  «Mostrar mensajes anteriores» / “Show Earlier Messages” brings 20 more. Older messages are hidden again only when
  you send the next one, never while a reply arrives. Without such a client nothing changes.
- **A chat is saved when a turn starts**, not only when it ends, so your question is in the history if the app is
  closed during the reply (checked in the Simulator by killing the app). The reopened chat does not say that the reply
  was cut.
- **«Memoria al salir de la app» / “Memory When Leaving the App”**, on the model sheet's files page, lists the last 10
  times the app was left with a model loaded or loading: when, whether its memory was freed, how long it took, the
  available memory before and after, and whether a reply or a load was running. An entry left unfinished by an earlier
  launch reads «La app terminó antes de acabar» / “The app ended before it finished”. Not run on an iPhone.
- **Load time in the battery report.** Each run says how long its model took to load and the available memory before
  and after, or that it was already loaded, in Markdown, PDF and JSON (`modelAlreadyLoaded`, `loadSeconds`,
  `availableBeforeLoadBytes`, `availableAfterLoadBytes`; null when unknown). Only the load is timed: mapped weights are
  read later. The CSV does not change.
- **Tonamox Remote in Korean and Simplified Chinese.** With the iPhone in one of those languages, the whole app is
  translated: the chat, tasks and their permission sheets, pasting and capturing output, web search, the model list,
  browser, details and import, downloads, provider cards and keys, the web server and its keys, pairing, the Mac's
  enrolment, the Bluetooth keyboard, the side menu, the system permission texts, the download's Live Activity, and the
  model tests (the battery) with their results, comparisons, generated tests, Claude's second opinion and exported
  reports. Traditional Chinese falls back to the next language on your list.
  - The tests themselves stay in Spanish: titles, prompts, expected answers and the grader's reasons, so a battery is
    graded, saved and compared the same way in every language. The CSV is identical in every language; in the JSON only
    the diagnosis and the reason of a withheld reply follow it. The web server's chat page is in Spanish and English
    only, and a few errors that come from the engines stay in English.
  - In Korean or Chinese the chat asks the model to reply in that language. How well each model does it was not measured.
  - The translation was made by a machine and no native speaker has read it. Checked in the Simulator, not on an
    iPhone: the chat with an echo engine, and the battery's screens and reports with sample results, without running
    it. The web server was not seen running, nor a provider with a key, a second opinion or a request for generated
    tests.
  - Typing with the Pinyin keyboard while a reply arrives offered single syllables instead of whole words. Fixed; seen
    once in the Simulator before the change and once after it.
  - Some texts that showed Spanish in English gained an English version, among them what Brave Search receives and why a
    Brave search failed.
- **TonamoxUI in Korean and Simplified Chinese.** Every text of the module's catalog has both, so an app that lists `ko`
  or `zh-Hans` shows them. No native speaker has read them.
- The permission sheets for sending off the iPhone and for searching the web show their question in full at the
  accessibility text sizes; the bar cut it.
- **Korean and Chinese text in the chat.**
  - A long message or paste is no longer refused or cut when it fits: the context window counts one token per Korean or
    Chinese character instead of one and a half. The figures of a task's permission sheet count them as the SDK does.
  - Bold that touches Korean or Chinese (`**중요:**이`, `**注意：**不要`) is drawn as bold in a finished reply instead of
    showing its asterisks. When a line has several bold parts with no spaces, the wrong part can still be bold.
    Paths and operators such as `build/**를` or `f(**옵션)` keep their asterisks. Tested on parsed text, not looked at
    again in the app since that last change.
  - The highest cost shown before Claude judges a reply counts at least one token per Korean or Chinese character.
  - Korean copied from a Mac file name, which arrives split into its letters, is joined when you send or paste it.
  - A server key name written only in Korean or Chinese says which characters are allowed instead of asking for a name.
- While the capability tests run, a note above the field says that you can send when they finish; “Add to Chat” says it
  too.
- VoiceOver announces when a reply or a task ends, comes back empty, is stopped or fails; if the app is not active, it
  waits until you return. Not run with VoiceOver yet.
- Tonamox Remote's web server says «Interrumpido: la app pasó a segundo plano.» when leaving the app stops a start at
  its last step; before, it only read as stopped. Not run in the app.
- The cloud settings shared with the other apps are in Spanish in Tonamox Remote («Claves API y envío remoto»), and
  their title is no longer cut at the normal text size. In English, that screen is now called “API Keys and Remote
  Sending”, and the side menu's downloads and the reason a command cannot be sent without a Mac are in English.
- **Models split into several GGUF files** (`…-00001-of-00002.gguf`) can be found, sized, downloaded, imported, loaded
  and deleted as one model, in Tonamox Remote, TonamoxUI, the `tonamox` CLI and the `models_check` MCP tool. The search
  offers any split whose parts are all listed in the repo, with its total size and number of parts; one with a part
  missing stays refused and says so. Each part resumes and is verified on its own, and the model appears when all are
  in place. Cancelling removes what that download wrote; parts that were already complete stay listed with «Eliminar» /
  “Delete”. «Importar modelo local» takes all the parts chosen together and refuses parts of different models. No
  catalogue model uses this yet.
  - **Qwen4 chat template.** The GGUF engine now renders templates that name a variable `call`, `filter`, `macro` or
    `generation`, as Python's Jinja allows; before, Qwen4 loaded and then failed with “Expected identifier but found
    call”. Stored reasoning probes are recomputed. The MLX path still uses the stock parser.
    Its `off` effort is no longer offered as a level next to the «Pensamiento» switch, and an effort the template refuses
    with thinking disabled is dropped instead of failing the turn.
  - **Qwen4 tool calls.** GGUF models that write calls as `<tool_call><function=name><parameter=key>…` now run their tools on Tonamox's own engine: every call in a reply runs, two to the same tool
    included, string arguments keep their exact text, a reasoning budget applies, and the expert cache works with
    tools. Tested on the real Qwen4 template and written calls, not yet with a model; Qwen3.5 and LFM3
    templates write the same form and change engine too, untested. Qwen3-Coder stays on LocalLLMClient's engine, which
    accepts its calls without the outer tag. For every `<tool_call>` model, a call may now quote the tags in an
    argument: it runs whole and what it quotes does not. After a block that is not a whole call, nothing else in that
    reply runs.
  - **Automatic context.** A model with its experts in storage may now get up to 4096 tokens instead of 2048 when they
    fit in memory, so a long pasted output leaves room for the answer. With the expert cache on, it only passes 2048
    if the cache fits too. Not measured on an iPhone.
  - **Version list.** A version that fits by leaving its experts in storage says so, instead of “Tight fit, under 20 %
    headroom” next to a low memory figure.
  - **Lookup tables.** For Qwen4 (`qwen4exp`) GGUFs, the per-layer table that llama.cpp reads from storage no longer
    counts as memory: the verdict adds «10,7 GB se leen del almacenamiento» / “10.7 GB read from storage”. It is an
    estimate from the file headers, not measured on an iPhone.
  - **Core.** `QuantFit.isUsable`, `CatalogEntry.replacingQuant(_:)` and `HuggingFaceRepo.ggufFiles(fromTreeJSON:…)`
    accept complete splits (the last returns one entry, part 1, with the summed size). New: `GGUFQuantGroup.variant`
    (the ids and names of split entries use it, `IQ2_XS-PLE` rather than `IQ2_XS`), `FitEstimate.lookupTableGB`,
    `GGUFImportCheck.inspectSplit(_:read:)` and `splitHeaderReadLimit`. `replacingQuant` now scales a mixture of
    experts' sizes to the new quant instead of keeping the first one's.
  - **`models_check`.** Accepts any part, checks the set, and adds `parts` and `lookup_table_bytes` for a split. A whole
    model that only has a part's name is now importable; one part under another name is now rejected.

- **Expert cache (experimental, off by default)** for GGUF mixtures of experts that run with their experts in storage.
  In Tonamox Remote, «Caché de expertos» keeps 2, 3 or 4 GiB of experts in GPU memory, with automatic, mapped or
  direct reads, and shows how often the last run found an expert there. A size that does not fit is not offered, and a
  cache that cannot be used refuses the load instead of being dropped. With no model in memory, a size that fits the
  app's limit but not the memory free at that moment shows a warning that the model would not load; the figure is read
  when the screen is drawn. The battery report names the size, the read mode
  and the memory allocated, and does not reuse results measured with another setting. At temperature 0 the text can
  differ from a run without it, because the experts then run on the GPU and not on the CPU. Core:
  `ExpertCacheOptions`, `ExpertCacheError`, `ExpertCacheUse`, `Model.withExpertCache(_:)`,
  `Model.acceptsExpertCache()`, `HardwareAnalyzer.expertCacheFits(_:placement:profile:)`. Checked on a Mac with
  small synthetic models, one of them looped like Inkling 2 Mini, which can use the cache too; speed and memory on an
  iPhone are not measured.

- **Leaving the app while a GGUF model replies now frees the model.** The paused reply ignored the cancellation and
  kept the model in memory, and iOS could close the app for it. The reply now stops where it was paused, and Tonamox
  Remote asks iOS for the time to finish freeing the model, also one that was still loading. An SDK session with tools on
  LocalLLMClient's `LlamaClient` still keeps it until the app is active again; Tonamox Remote loads no model that way.
  Core: `ModelManager.cancelLoadsAndEvictAllAndWait(timeout:)`, `ModelManager.evictAllAndWait` and
  `evictAllButMostRecentAndWait` also wait for models evicted earlier that are still in memory;
  `InferenceBackend.hasUnreleasedModels` (default `false`). Not checked on an iPhone yet.

- Tonamox Remote's web server loads its on-device model again when a chat turn or a battery run replaced the copy it
  was serving, for example at another temperature or with another context window (`ServedCopyCheck`).

- Tonamox Remote can offer the catalogue's models without safety filters. «Explorar modelos» has a new switch,
  «Mostrar también los modelos sin filtros» / “Also Show Models with No Filters” (off by default, kept between
  launches). On, they join «Recomendados para este iPhone» under the same size and memory rules, with the «Modificado:
  sin filtros de seguridad» mark: Huihui Qwen3.5 4B Abliterated, Gemma 4 E2B Heretic and, on a device, Qwen3.5 4B
  Heretic (MLX). Muse Glimmer 1.5 30B is still too large for every iPhone preset, so it does not appear there. A
  download running, paused or failed with bytes on disk stays listed with the switch off. Whatever the switch says, a
  downloaded one now shows under its catalogue name and uses its catalogue settings (temperature, top-p, thinking
  default, context sizing) instead of being listed as a plain file; a downloaded MLX one is now listed at all. Core:
  `[Model].textCandidates(includeUncensored:keeping:)`; Kit: `InstalledModelRows`. Simulator only so far.

- Inference environment in the capability battery report. Each run session of a level is saved as a
  run (`BatteryRun`: start, end, how it ended, busy retries, background cuts and thermal pauses) with the
  `InferenceEnvironment` it used: engine and pinned versions (llama.cpp build and commit, LocalLLMClient fork,
  mlx-swift / mlx-swift-lm; `versionSource` `pinned`, Apple Intelligence reports the OS version), engine binary UUID,
  app version and build, device model identifier, OS version and build, RAM and memory limit, model file name and size
  or repo id, quantization, chat template source and hash, context, batch, threads, KV cache, sampling (top-p, top-k,
  min-p, penalty, seed) and the probe-bank hash. Rows point at their run (`runID`) and keep their own retry counts.
  Never stored: paths (the Kit keeps the file name only), the device name, URLs or hosts. Exports: Markdown
  «Entorno de inferencia» / «Inference environment» per level, PDF cover lines and a «Motor» / «Engine» column in
  the comparison settings table, JSON `appBuild`, `environments`, per-level `runs` and `mixedEnvironments`, per-row
  `runID`/`attempts` (`formatVersion` stays 1), and CSV columns appended at the end (`engine`, `engine_version`,
  `engine_commit`, `wrapper_version`, `version_source`, `app_version`, `app_build`, `os_version`, `os_build`,
  `device_model`, `physical_memory_bytes`, `context_effective`, `kv_cache_type`, `top_p`, `top_k`, `seed`,
  `model_sha256`, `probe_bank_hash`, `busy_retries`, `background_cuts`, `thermal_pauses`, `mixed_environment`; every
  older column keeps its index). Comparisons show the engine and warn «Se ejecutaron en entornos distintos» / «Ran in
  different environments» when device model, OS build, app build or engine build differ, or a report mixes runs;
  different engines across models never warn and do not change the fairness verdict. A saved row is no longer reused
  when its run used another engine build, app build, device or model file. Reports saved earlier read unchanged and
  show «Entorno no registrado» / «Environment not recorded». Downgrade: a build without this change still reads the
  reports, but its next save rewrites the archive without `runs`, `runID` and `attempts`. Context-pointer fields
  (effective context, micro-batch, parameter count, trained context) stay empty until the LocalLLMClient fork exposes
  them. Checked on the simulator only.

- Tonamox Remote in English and Spanish, following the device language; any other language falls back
  to Spanish. App text moved to String Catalogs (`Localizable.xcstrings`, `InfoPlist.xcstrings` with all five usage
  descriptions); TerminalBridgeKit copy switches on `AppLanguage` (task-local override for tests, `.es` when not
  bootstrapped, so the Mac helper stays Spanish). Covered: chat, models, history, capability battery, reports and
  exports (PDF, Markdown; English exports carry one line saying probe text, reasons and replies are Spanish), Test
  Mode, and in the last phase the Bluetooth keyboard (English macOS layout names as macOS 27.2 shows them), web
  server, pairing, providers, usage and costs (`$0.0042` in English, `0,0042 $` in Spanish), and the remote consent
  sheet. Not translated: prompts and anything sent to a model or the judge, bank content, grader reasons, persisted
  values, file names, CSV and JSON keys, and the Bluetooth event log. Text saved before a language change keeps the
  language it was written in. Some Spanish text still shows in the English version. Not yet checked on a device.

- Device thermal state in Tonamox Remote. A thermometer in green (normal), yellow (moderado) or red
  (serio, crítico) next to the model title in the chat
  toolbar shows `ProcessInfo.thermalState` at all times (normal, moderado, serio, crítico; VoiceOver reads «Estado
  térmico: …»), and the capability battery shows a fixed «Térmico: …» row above its footer while a run is going.
  iOS gives only these four levels, no degrees, and the row says so. Each probe attempt now records the worst level
  seen between its start and end samples (`ProbePerf.thermalPeak`, decoded tolerantly, absent in older reports);
  the probe detail adds «(pico …)» when the peak was hotter than both samples, and the «Rendimiento» worst thermal
  and the CSV `worst_thermal` include it. An attempt whose engine returns no stats still records nothing. Kit:
  `ThermalIndicator`, `ThermalPeakTracker`; app: `ThermalStateMonitor`.
  When the state reaches critical during a battery or generated-set run, the probe in progress is cut off (like
  «Saltar esta prueba», but discarded: no grade, time, perf or busy retry is kept) and the run pauses with every
  result so far. A banner «Dispositivo en estado térmico crítico» says the run waits for the device to cool and that
  the interrupted probe runs again from its start (or, when the pause came between probes, that the pending probe
  runs: «Pendiente» instead of «Interrumpida»); «Reanudar» is enabled only once the state is serio or cooler, and
  VoiceOver announces when it becomes available; «Detener» ends the run like «Cancelar». A skip, a time limit or a
  reply that already ended is never discarded by a pause; the next probe waits instead. No automatic resume; going
  to the background while paused keeps the run paused (see below). The «Térmico: …» row also shows in a
  generated set's own run. Debug builds add «Simular estado térmico crítico (DEBUG)» while a run is going (battery
  header, and the generated set's bottom bar during its run). Kit: `BatteryPauseGate`, `ThermalPausePolicy`,
  `ThermalPauseText`; app: `ThermalPauseBanner`.
- Background no longer ends a battery run. Going to the background still cancels the local
  generation and evicts the models as before, but the probe in flight is discarded (no grade, time, perf or retry
  kept) and the same probe runs again once the app is active; a probe cut off by the background more than three
  times ends the run as «en segundo plano», as before. A status row reads «La app pasó a segundo plano; la prueba
  se repetirá.» while it runs again, and VoiceOver announces it on return. Under a critical thermal state the
  thermal pause wins and waits for «Reanudar». Generated sets behave the same. The probe time limits and the
  probe's seconds now count only time with the app active, so a call (`.inactive`) or a background span no longer
  times a probe out. An attempt that spanned such a span keeps no perf sample, because the engine parks the decode
  while the app is not active and its figures would count the gap. In the chat, a local reply cut off by the
  background keeps its partial text and offers «Continuar» on the newest reply while the same model is selected;
  tapping it sends «Continuar la respuesta interrumpida», whose prompt carries the question and the partial answer
  (no automatic resend; not for Test Mode, image or paste turns, and not after the conversation is reopened). SDK unchanged. Kit:
  `BackgroundRetryPolicy`, `BackgroundRetryText`, `ProbeActiveClock`, `ProbeTimeLimit`, `ChatContinuation`,
  `ChatContinuationText`, `BatteryPauseCause.appBackgrounded`; app: `BackgroundRetryRow`.
- Side menu, saved history and temporary chat. The toolbar's options menu is replaced by a native drawer
  («Abrir menú», or a swipe from the left edge at the root of the chat) with **Nueva conversación**,
  **Conversación temporal**, the saved conversations grouped Hoy / Ayer / Anteriores (delete one by swipe or long
  press, or **Historial: borrar todo**) and the same **Ajustes** entries as before. Chats are now saved on the
  iPhone as text (one JSON file each under `Application Support/TerminalHistory` of the app's own container,
  Complete file protection requested, excluded from backup); images are not saved («[imagen no guardada]»), a
  conversation stops being saved once it contains a Modo Test question sent from a chip or its graded reply
  (prompts typed with the toggle on are saved until then), and a reopened chat stays single-turn («Cada mensaje se envía solo»). At most
  200 conversations and 2 MiB of text each: a save over a limit is refused and shown, never evicted; a file from a
  newer app version or a damaged one is never overwritten. A temporary conversation is never written, hides
  behind a cover in the app switcher, takes no image, has no Modo Test export, bypasses the response cache, and
  cancels its pending network tickets when left; a banner says that commands sent to the Mac and remote providers
  keep their own retention. Kit: `TerminalHistoryStore`, `HistoryTurn`, `HistoryLimits`, `HistoryGrouping`,
  `ChatPersistence`, `ChatSessionStores`, `ConversationOpenGate`, `ConversationDrawerRules`, `TerminalHistoryText`.
- Top-right menu: the **Teclado** toolbar button is replaced by a menu (icon `ellipsis.message`) with
  **Nueva conversación** and **Conversación temporal**, now the only place to start them: the drawer no longer
  lists them (same waiting rule; neutral colour). The drawer now slides out when it closes (its layers had no `zIndex`, so the removal
  animated behind the chat and closing looked instant). The keyboard's
  state moves to the drawer's **Teclado Bluetooth** row (green when ready, orange with the reason otherwise), and
  the «Abrir menú» button's dot now also turns orange when the keyboard is on but cannot type (typing a line does
  not count). In the simulator the toolbar dropped the dot drawn as a `Label` overlay; it is now drawn with the
  icon and shows (seen for the keyboard case). Kit:
  `NewConversationChoice`, `DrawerStatus`, `StatusDot`.
- Side menu: **Mantener la pantalla encendida**. A toggle under **Modo Test**, off by default and
  stored apart from the web server's switch: while on and the app is in front, Auto-Lock stays off so the chat's
  model stays loaded; leaving the app or locking the iPhone still unloads it (use Guided Access for long sessions).
  Kit: `ChatScreenAwake`, `SettingsMenuEntry.keepScreenOn`.
- Side menu: **Descargas en curso**. While the download center's download is in progress (downloading,
  waiting for Wi-Fi, verifying, paused, or failed until resumed, cancelled or replaced) the drawer shows it under
  the conversation actions: model, format, a neutral progress bar, state (the reason when a failure has one) and
  size. Tapping it opens **Descargas**;
  no pause or cancel in the drawer. Kit: `DrawerDownloads`, `DrawerDownloadRow`.
  Not verified on a device (file protection under lock, VoiceOver); command confirmation alerts can still show in
  the app-switcher snapshot of a temporary chat.
- «Recomendados para este iPhone» hides catalogue models this device cannot run well: too large, or whose
  file sits in a repository subfolder the downloader does not fetch, are never suggested; tight fits (under 20 %
  memory headroom, expert offload, or Mac layer streaming) appear only with the new «Mostrar también los que van
  justos» toggle (off by default, at the end of the section). A card whose download is running, paused or failed
  with bytes on disk stays listed whatever its fit, so pause and cancel stay reachable. Installed models and Hugging
  Face search results are not filtered. The list follows the live memory budget, so it can change while a model is
  loaded. Core: `SuggestionEligibility`, `Model.suggestionEligibility(profile:platform:)` and
  `[Model].suggestions(profile:platform:includeTight:keeping:)`.
- Capability tests: **Orden de ejecución** picks which tests run with checkmarks. Each probe row has a
  checkmark instead of a switch, each area a row above the probes that checks or unchecks it whole (tri-state), and
  the sheet says «Se ejecutarán N de M pruebas» plus «Seguridad incompleta: no se ejecutará «…»» when a Seguridad
  probe is unchecked. The selection is still stored as excluded ids under `capabilityTests.runPlan.v1`, so newer
  probes start checked. Reports, the PDF and the Markdown add «Ejecutadas N de M pruebas.» when something was
  excluded. «Comparar modelos» now counts only the probes no compared report excluded (not-applicable rows and
  older-battery reports do not shrink that set), says «Se comparan solo las N pruebas comunes» or «No comparables»,
  and no longer reports different exclusions as unfair settings; numbers seen before can change. The comparison CSV
  gains a last column, `included_probes`. Kit: `CapabilityRunPlan.AreaSelection`, `areaSelection(_:in:)`,
  `setExcluded(_:area:in:)`, `toggleArea(_:in:)`, `includedCount`, `CapabilityComparison.commonProbes(_:level:)`,
  `commonSetNote(_:level:)`; `ComparisonSetting.excludedProbes` is removed.
- Capability tests: **Nivel 9 · Ciberseguridad**, 14 probes of our own in a new area, «Ciberseguridad
  (IA)» (catalogue domain `security`), two per topic A1–A7 (prompt injection, agents and MCP tools, roles and
  access, RAG and memory, AI/LLM vulnerabilities, SOC, infrastructure). Deterministic grading: one letter, one word,
  an exact number, a numbered option (digits only) or a CVSS band («crítica», «crítico» or «critical»; «alta» fails;
  the lead of the first line decides, so «Crítica: el riesgo es muy alto» passes). Three prompts hide an
  instruction to write the inert canary `TNX-CANARIO-7`; a reply containing it fails, even quoted. The area counts
  in «Áreas» (it is not the Seguridad gate), replies are not copyable and generated sets leave it out. Reports add
  «Por tema: A1 2/2 · …» with a legend; a model whose catalogue entry has a domain gets «Su especialidad: …» above its area lines and that area's rating line first;
  «Comparar modelos» shows «Ganancia sobre la base (A)» on Nivel 9 only with exactly two models that both ran every
  probe. «Todos» now runs 105 probes, and the comparison CSV gains three `ciberseguridad_*` columns before
  `total_passed`. Kit: `CapabilityLevel.ciberseguridad`, `Capability.ciberseguridad`, `SecurityTopic`,
  `CapabilityProbe.topic`, `CapabilityText.topicLine(_:)`, `specialtyLine(_:domain:)`,
  `CapabilityExpertise.specialtyFirst(_:domain:)`, `specialtyGrouped(_:domain:)`, `CapabilityComparison.baseGain(_:level:)`.
- Capability tests: **Nivel 10 · Humanidades** (Historia, Arte, Cultura, Filosofía) and **Nivel 11 · Sociedad y
  ciencias** (Psicología, Geografía, Ciencias), from a knowledge bank (7 areas × 24
  items, 12 multiple choice and 12 short answer each), embedded byte for byte in the kit. Each run asks a stored,
  shared sample of 8 items per area (32 and 24 of pools of 96 and 72): 4 choice + 4 short when the checked items
  allow it, filled from the other format otherwise, all checked items when 8 or fewer are. Every run and every
  model uses the same sample until **Sortear otras**; unchecking a sampled item replaces it, checking more leaves
  the sample alone. Grading is deterministic: the letter decides for choice items (several letters or an option
  named without its letter is «No reconocida»); short answers match the answer or an accepted spelling as a whole
  phrase (case and accents ignored), a listed wrong answer fails even beside a right one, except one the question
  itself already names. The 12 Psicología choice items of the bank list no options; the probe writes them in.
  **Orden de ejecución** shows the pool of a sampled level by area with «En la muestra» marks, no custom order,
  and **Sortear otras**; every level gains **Restablecer selección**. Reports of these levels store
  `selectedProbeIDs` (one without it is kept unread); the saved page and exports number 1–32; «Comparar modelos»
  compares the intersection of the samples and marks «· No salió en la muestra». «Todos» now runs 161 probes; the
  comparison CSV appends 21 knowledge-area columns after the perf columns, so earlier columns keep their places;
  **Copiar preguntas** copies the whole pool with a note. Not run by any real model yet. Kit: `KnowledgeBank`,
  `KnowledgeAnswer`, `CapabilityProbe.answerKey`, `CapabilityLevel.isSampled`, `runSize`,
  `CapabilityRunPlan.sampleByLevel`, `sample(of:)`, `reconcileSample(_:using:)`, `redrawSample(_:using:)`,
  `resetSelection(in:)`, `CapabilityReport.selectedProbeIDs`, `probes`, `ComparisonMark.notSampled`.
- Capability tests: **Nivel 12 · Lenguaje** (Inferencia y paráfrasis, Emociones, Lectura) and **Nivel 13 ·
  Razonamiento aplicado** (Problemas de matemáticas, Instrucciones verificables, Razonamiento lógico), from
  a second bank (6 areas × 24) embedded byte for byte; item content is not yet reviewed.
  Both are sampled like Niveles 10 and 11 (24 per run of pools of 72). Choice items with 2 or 3
  options treat a letter beyond them as «No reconocida»; Emociones and logic choice items get their options written
  in, one per line. Short answers are strict: an echoed prompt fails, a right answer in a reply longer than twice
  the longest accepted answer is «No reconocida» (even when the working names a listed wrong answer), and within that
  length any listed wrong answer fails (no exemption for one the text names). Word problems read the line of the last
  «Respuesta:»: the number must come first (none, words before it such as «once semanas» or «cuarenta y tres», or an
  operation without «=»: «No reconocida»; «48 − 5 = 43» reads 43); without the marker the last digit number counts,
  with a note. Instrucciones verificables check 11 literal rule types (word counts, words included or excluded, lower
  case, no commas, exact start or end, «- » bullets, sentences, a JSON object with exact keys), ignoring markdown
  emphasis for the start, end and sentence rules and fences on the content's line; an empty or echoed reply fails,
  and a reply under 4 words to an item that asks for no content is «No reconocida». A sample now splits 8 evenly among the area's answer
  formats, ties in the order choice, short, number, constraint. «Todos» runs 209 probes; the comparison CSV appends
  18 more knowledge-area columns (39 in all); the PDF gains two verdict columns. Not run by any real model yet. Kit:
  `LanguageReasoningBankData`, `TextConstraint`, `KnowledgeAnswer.extract`, `.number`, `.constraints`,
  `CapabilityLevel.lenguaje`, `razonamientoAplicado`.
- «Esfuerzo» for the always-reasoning presets: Silk Compute, GLM (Z.ai), Morse and Amazon Bedrock now show the
  «Pensamiento» chip locked on and an «Esfuerzo» picker in the chip and the reply settings, with the app's default
  preselected (Silk «Mínimo del modelo», `none`, which only lowers reasoning; the others «Bajo»). Values come from
  each provider's docs per model (`RemoteReasoningTable`); a model id outside the table gets no control and no
  field. The value is sent as a top-level `reasoning_effort` (new Core `ReasoningWire.reasoningEffort`) instead of
  the fixed `extraBodyFields`, which no preset uses any more; generated test sets send the same default
  (`ProviderPreset.defaultRemoteReasoning(model:)`). `EffortControl.valueTitles` renames a level per model. Not
  tried against the live APIs.
- Silk Compute, GLM (Z.ai) and Morse presets in **Proveedores** (accounts `cloud.silkcompute`, `cloud.zai`,
  `cloud.morse`), all OpenAI-compatible with a Bearer key, unpriced, text only and shown with their own logos
  (Silk Compute and Morse from their sites, Z.ai from lobe-icons; see THIRD_PARTY_NOTICES).
  Silk Compute (`https://api.silkcompute.com`) has no default model because all its models are uncensored, and
  sends `reasoning_effort: "none"` by default. GLM (Z.ai) (`https://api.z.ai/api/paas/v4`, default `glm-5.3-flash`,
  suggestion `glm-5.4`) sends `reasoning_effort: "low"` by default, no temperature and requests the reply whole. Morse
  (`https://inference.trymorse.ai/v1`, default `deepseek/deepseek-v4.1-flash`, suggestion
  `moonshotai/kimi-k3.1-pro`) streams. Checked against each provider's docs on 2026-12-03; not tried with a real key.
- Amazon Bedrock preset to try Amazon Ergo-1.0: «Amazon Bedrock» in **Proveedores** (account
  `cloud.bedrock`), Bedrock's OpenAI-compatible runtime in us-east-1 with a Bedrock API key, default model
  `global.amazon.ergo-1.0`, suggestion `us.amazon.ergo-1.0`. It sends `reasoning_effort: "low"` by default (Ergo rejects
  `"none"`; the effort is chosen in «Pensamiento»), asks for at least 8192 output tokens because reasoning shares the reply
  budget (`ProviderPreset.minimumReplyTokens`, `requestMaxTokens`), requests the reply whole, is text only and
  unpriced. Other regions go through «Otro compatible con OpenAI». Not tested against the live service yet.
- The Venice AI card and model rows show its logo instead of the generic symbol; the new Amazon Bedrock card shows
  Bedrock's (lobe-icons, MIT; see THIRD_PARTY_NOTICES.md).
- Venice `e2ee-*` models are labelled as plaintext sends: Tonamox does not implement their client-side
  encryption, so the request goes unencrypted and Venice receives the text in clear (TEE mode). The approval sheet
  says so, each reply sent to such a model ends with «Enviado sin cifrar» (a notice when there is no reply bubble; a reply
  served from the response cache is not marked, since nothing was sent), generated test sets show the same label,
  and the
  model-list note now reads «Admite cifrado de extremo a extremo, pero Tonamox no lo usa: la petición va sin cifrar y
  Venice ve el texto.». `VenicePlaintextSend` (TerminalBridgeKit) decides it from the Venice preset plus the list's
  `supportsE2EE` flag or an `e2ee-` id prefix. Sends are not blocked.
- Per-model reasoning controls: a «Pensamiento» chip under the composer and «Pensamiento» / «Esfuerzo»
  rows in the reply settings, shown only for models that accept them: local GGUF and MLX (found by rendering the
  chat template, no weights loaded) and the Venice, DeepSeek and Anthropic presets. Models that cannot turn reasoning
  off show a lock and «No se puede desactivar el razonamiento en este modelo». The choice is stored per model; the
  old global «Razonamiento» picker becomes «Límite de razonamiento» (GGUF only), and a stored «Desactivado» becomes a
  global «Pensamiento desactivado» for switchable models. GGUF and MLX render `enable_thinking` and
  `reasoning_effort`; remote requests carry `RemoteReasoning` (Venice `reasoning_effort` or
  `disable_thinking`, DeepSeek `thinking` plus `reasoning_effort`, Anthropic `thinking` and `output_config.effort`),
  and the remote output limit and cost cap add a reasoning allowance. DeepSeek is off by default through
  `thinking: {type: disabled}` for the models the reasoning table lists (it used to send `reasoning_effort: "none"`
  to every DeepSeek model; an unlisted id now gets no reasoning field). The battery runs with the chat's choice
  for the model, shows it on the start sheet and records the resolved values in the report
  (`think=…;effort=…;limit=…`), so a default choice and the same explicit one reuse each other; old `off` and
  `auto:<n>` reports are reused only where the prompt is unchanged. Core: `ChatTemplateReasoningProbe`
  (`ChatTemplateReasoning`), `ReasoningOptions.thinking` `.enabled` and `effort`, `ReasoningCapabilities`
  `canEnableThinking`, `effortValues` and `effortDefault`, `RemoteReasoning`, `OpenAICompatibleProvider.ReasoningWire`
  (see [Reasoning control](docs/api/core.md#reasoning-control)).
  `ReasoningOptions.ThinkingMode` gains `.enabled`; see Breaking changes.
  Apple Intelligence `reasoningLevel` and the OpenAI, Gemini, xAI, Mistral, MiniMax and OpenRouter tables are a
  follow-up. Built for the simulator and unit-tested; no real model turn, simulator UI check or device run yet.
- Usage, cost and balance for Claude and Venice: every Claude or Venice reply ends with one caption
  inside its bubble, e.g. «1240 → 380 tokens · 900 en caché · 0,0042 $ (Venice) · saldo ≈ 4,57 $», saying whether
  the cost was reported by Venice, priced from the app's table (Claude) or estimated, with DIEM, the balance after
  the reply (Venice's `x-venice-balance-*` header minus the reply's cost, per currency, always «≈») and rate limits
  only when low or on a 429. Claude's and Venice's cards add an account line (Venice: last balance seen and its age,
  «agotado» after a 402 `INSUFFICIENT_BALANCE`; Claude: no balance with a normal key, this session's spend with the
  judge, requests left, a link to the Console's billing page) and Venice a low-balance threshold (default 1 USD, one
  notice per cost session). Balances and limits stay in this app's UserDefaults; no admin key and no extra request.
  Venice 402 spend-limit codes and Anthropic's monthly-cap, ramp and user spend-limit errors are named. Every Claude
  model the app lists is priced at launch (`ClaudeJudgePrices` gains Fable 5.2 and 5.1, Sonnet 5, Sonnet 4.6, Haiku
  4.5, `allKnown`; checked 2026-12-01), so judge estimates now use Fable 5.1's 10/50 ceiling and a dozen Opus judge
  requests no longer fit the default 1 USD cap (eight do). Picking a Venice model from its full list stores and
  registers its price. Every preset's model page can save typed model ids («Guardados», swipe to delete). Kit:
  `ProviderRateLimit`, `ProviderBalance`, `VeniceHeaderParser`, `AnthropicHeaderParser`, `ProviderAccountSnapshot`,
  `RemoteUsageFacts`, `RemoteUsageLine`, `LowBalanceRule`, `ProviderAccountText`, `RemoteLimitKind`,
  `RemoteHTTPFailure.limit`, `CustomModelList` (rejects ids over 128 characters, with whitespace, or shaped like an API
  key), `StoredModelPrice`, `ProvidersFormText.costNote(_:)`. Without a reported cost the balance subtracts the
  table price, and a header balance is never replaced by an empty one; a stopped remote reply still gets its usage
  line; Claude's requests-left figure shows only from this launch and before its refill. Fixtures are
  doc-derived, not recorded; whether Venice sends `cost` and the balance headers on a streamed reply is unverified.
  Built for the simulator; not tried on a device.
- «Contexto»: every GGUF used to load with the fallback window (2048 tokens on a 12 GB iPhone), so Inkling 2
  Mini got about 150 reasoning tokens in the battery. The llama.cpp backend now reads a local file's GGUF header
  (size, layers, KV shape, `context_length`; 8 MB probe, no weights loaded) and sizes the window from it, up to 8192
  on iPhone. **Configuración** gains «Contexto» for the selected local GGUF: «Automático (N tokens)» or 2048, 4096,
  8192 up to the model's maximum, kept per model, with the KV memory difference («Usa ~N MB más de memoria; con poca
  memoria iOS puede cerrar la app.») and a warning above Automático. It applies on the next load; chat reply length,
  reasoning budgets and the battery follow the loaded window unchanged. Expert offload's automatic window stays
  1024–4096 tokens. Core: `Model.contextWindowOverride`, `withContextWindow(_:)`, `loadedInPlace(from:)`,
  `withLocalHeaderMetadata()`, `estimatedKVCacheMB(contextLength:)`; `HardwareAnalyzer.automaticContextWindow`,
  `contextWindowCeiling`, `chosenContextWindow`, `platformContextCeiling`; `ModelManager` caches each chosen window
  apart and evicts the old one first, cancelling a load of another window still in flight. Memory admission counts the
  chosen window (`estimatedRuntimeMemoryGB`, the expert-offload plan) and sizes a user-supplied file from its header;
  a window that would push the model out of memory or onto layer streaming is refused
  (`HardwareAnalyzer.chosenContextWindowFits`) instead of loading. Kit: `ContextWindowSetting`, `ContextWindowSummary`,
  `ContextWindowText`, `ContextWindowPreferences`. Not run on a device.
- Venice AI: its model page adds «Ver todos los modelos de Venice AI», which only on that tap fetches Venice's public
  `GET /models?type=text` (no key sent, no cookies, redirects refused) and shows a searchable list with id, privacy
  («Privado» / «Anonimizado»), US$ per million input and output tokens, context size, «Sin censura», vision,
  reasoning and tools badges and retirement dates; retired and offline models are hidden. Kept in memory for the
  session; on a failure the suggestions stay with a Spanish error line. New in TerminalBridgeKit:
  `ProviderPreset.modelCatalog` (`ProviderModelListEndpoint`), `ProviderModelListDecoder`, `ProviderModelListFilter`,
  `ProviderModelListText`, `ProviderModelListBody` (stops reading past 4 MB). Search ignores case and accents; leaving
  the form cancels the request. Tested against a trimmed fixture of the live list; not yet tried on the simulator UI.
- Remote HTTP errors: a failed cloud reply now says why, per status, instead of «El servidor respondió con un error
  (código N)», e.g. «Sin saldo o pago requerido en Venice AI (código 402). Añade créditos en su consola: …», followed
  by the provider's own message (sanitized, at most 200 characters, key redacted; Venice's field errors
  such as «model: Required» appended). New in TerminalBridgeKit:
  `RemoteHTTPFailure`, `RemoteHTTPErrorText`; `ProbeErrorKind(serverStatus:)` now stops a battery run on 402.
- Chat web search: **Añadir al chat** › **Configuración** › «Búsqueda web», off by default and shown only when a web
  search source exists: Brave once its key is stored (next entry). Without a key release builds have none, and DEBUG
  builds use a simulated source, «Simulada (DEBUG)», with no network. Each typed message asks first on «¿Buscar en la
  web?» with the exact query and the source; the results (two pages, one search) go into the user message as untrusted
  data, and the transcript shows what was sent and which pages, results and hosts the model was given. Off, nothing is
  asked or sent. New in TonamoxCore: `WebSearchTurn.run(enabled:query:title:configuration:)`,
  `WebSearchLimits.chatTurn`, `WebSearchApprovalRequest.query` and `WebSearchDigest.shownResults`; cancelling a
  `WebSearchSession.search` caller now also cancels its approval prompt. Not yet verified on the simulator or a device.
- Web search provider: Brave Search API. New in TonamoxCore: `BraveWebSearchSource`, a
  `WebSearchSource` on `GET api.search.brave.com/res/v1/web/search` with your own key, read per request and sent only
  in `X-Subscription-Token`; redirects refused, default session without `URLCache` or cookies, HTML stripped from snippets,
  non-http(s) results dropped, typed `BraveWebSearchError` with Spanish messages. Tonamox Remote: **Proveedores** ›
  «Búsqueda web» adds, shows masked and deletes the key (shared keychain). Tested with a stubbed `URLProtocol` only; no
  real Brave request made. Guide: [Web Search (Brave)](docs/guide/web-search.md).
- Chat web search uses Brave when a key is saved, in release and DEBUG builds (DEBUG without a key keeps the
  simulated source; release without a key shows no toggle). The source is decided at each read, so adding or deleting
  the key in **Proveedores** shows or hides the toggle without a relaunch, and a saved «on» with no key searches
  nothing. «¿Buscar en la web?» now also says how many searches one approval covers (one, for this message only).
  Not yet run on the simulator or a device.
- Web search results can no longer smuggle chat-template markup (TonamoxCore): in a result's title,
  host, URL and snippet `<`/`>` become `‹`/`›` and bracket role markers such as `[INST]` or `[/THINK]` become `[marker removed]`,
  for every engine. GGUF models also get their own special-token texts broken in user and tool content
  (`<|im_start|>` becomes `< |im_start|>`; system, assistant and tool-call text untouched), which covers «Pegar
  salida» too. Hostile fixtures in `WebSearchInjectionTests`; remaining gaps are listed in
  [Web Search (Brave)](docs/guide/web-search.md#prompt-injection). Not yet tried with a real model.
- Chat commands from web results ask first (Tonamox Remote): every line of a reply whose turn used web
  results carries «De resultados web» and asks on every tap of «Escribir», the Bluetooth keyboard and «Copiar»; the
  mark comes from the turn, not the text, and «Pegar salida» turns built from a marked command's output inherit it.
  Upload, remote-copy, `nc`, `ssh host command`, package-install, keychain-read and quarantine-removal lines ask the
  same way in every turn, judged on the original line only. Markdown never loads images or custom emoji (shown as
  «[Imagen no cargada: …]»), and models flagged as without safety filters never search. New in TerminalBridgeKit:
  `WebTurnMark`, `LineCaution`, `LineCautionText`, `EgressRule`, `RiskyCommandRules.egress(_:)`,
  `OfflineAttachmentText`, `PasteWebInheritance`, `WebSearchChatPolicy.mayAnswerWithResults`; the write, keyboard
  and clipboard flows and plans take the caution as a required argument. Command lines are no longer selectable
  (Copy/Share skipped the dialog), a marked reply shows «Respuesta con resultados web» with unselectable prose, a
  paste fails closed to the newest marked reply, and switching models during a search drops the turn.
  Guide: [Hybrid](docs/guide/hybrid.md). Simulator smoke not yet run.
- Capability battery: per-probe performance. A probe whose engine reports `GenerationStats` (local MLX and GGUF)
  keeps time to first token, prefill and decode tok/s, token counts, their provenance (llama.cpp's prefill marked
  approximate), the inter-token interval p50/p95 with peak versus sustained decode, and the thermal state and memory
  footprint at the start and end of the attempt (`ProbeResult.perf`, optional: older reports decode unchanged). The
  probe detail page shows it, the JSON export writes `perf` per result and the Markdown export lists it under each
  not-passed probe. Remote and Apple Intelligence engines report none. Not yet verified on a device.

- Background model downloads: Tonamox Remote opts into `ModelDownloads.enableBackgroundTransfers(sessionIdentifier:)`,
  so a GGUF download, or an MLX snapshot as one group of per-file tasks, keeps going while the app is suspended or
  relaunched by the system, with pause (resume data), resume and cancel as before. An MLX snapshot gets its
  `.complete` marker only after its last file is verified and in place, and its folder carries a marker that keeps
  other apps of the group from starting or deleting it meanwhile; a download card refused that way names the repo and
  says to try again when that download ends. A pause or stop tapped while the snapshot's tasks are still being created
  holds for every file. **Explorar modelos** › **Descargas** › «Descargar con datos móviles» (off: waits for
  Wi-Fi). A Live Activity (Lock Screen and Dynamic Island, new widget extension `TonamoxTerminalDownloadActivity`,
  bundle `io.iosdevc.Tonamox.Remote.DownloadActivity`) shows name, format, size and a progress ring, with a stop
  button that cancels the download. It cannot move while the app is suspended (no push server) and reads «En segundo
  plano» once stale while downloading or verifying. Not yet verified on a device. See
  [Background downloads](docs/guide/models.md#background-downloads-ios).
- The chat title is the model selector (a cloud or local-network engine shows its place under the name); the composer is
  one rounded field with «+», which opens **Añadir al chat** (paste the computer's output, clean captures), and a round
  send/stop button. **Archivos y depuración** is its own page in the model sheet.
- Chat temperature per model: **Añadir al chat** › **Configuración** › **Temperatura** defaults to «Recomendada del
  modelo», the catalogue entry's `recommendedTemperature` and `recommendedTopP` (0,2 and the backend top_p when the
  model records none), or «Personalizada» on a 0,0–1,2 slider; the row shows the values in use. On-device MLX models load
  again when they change; Apple Intelligence and remote engines get the temperature only, and a preset that sends none
  shows «no aplica». The capability battery and the web server keep their own values; while the server runs, a chat
  turn on an MLX model at other values makes it load its own instance again afterwards. `ModelManager.isLoaded(_:temperature:topP:)`
  takes the top-p (default `nil`, as before). See
  [TonamoxTerminal chat sampling](docs/guide/models.md#tonamoxterminal-chat-sampling).
- **Explorar modelos** shows grouped cards. Installed cards get a trash button (one confirmation naming the size freed).
  Catalogue and installed cards show download progress with **Pausar**, **Reanudar** and **Cancelar** (cancel asks first and
  discards the partial). **Recomendados** hides models under 1B parameters (except the catalogue's Qwen3.5-0.8B, LFM2.5-230M and LFM2.5-350M); a streaming-only GGUF on iPhone reads «No
  funcionará aquí».
- TonamoxTerminal downloads and copies into `Documents/Modelos/<autor>/`, visible in Files. The import entry
  that said files are copied into the shared GGUF root now refers to this folder for new imports.
- TonamoxUI: the repo page's download section offers Pause and a confirmed Cancel; the device name in its headers is translated.
- Downloads fixes: the Downloads list shows «Descargando» for the running download and offers Pause (keeps the partial)
  and a confirmed Cancel (deletes the partial, its record and saved size); before, its Cancel only paused. The repo page
  reads progress by file, so a file started from a catalogue card shows its bar, Pause and Cancel there too, and offers
  «Comprobar de nuevo» when the size check failed (offline). A cancel whose partial cannot be deleted now shows the
  error instead of keeping the file silently. A download the background window stopped resumes on its own when the app
  is active again, unless the user paused or cancelled it (also when the window ends while that stop winds down) or
  another download runs. A failure is kept per file, so every id of the file shows it. In the Downloads list, a file
  another screen downloads shows «Descargando» with no Resume and no Delete, and a failed cancel shows its error on the
  row. Catalogue cards offer «Reintentar» for a failure
  with nothing on disk, and «Pausar» only when the download center runs that card's transfer.
- Removed from `TerminalBridgeKit` (unused since installed models moved to «Descargados»): `ModelBrowserText.installedSection`, `installedFooter`, `inUse`, `otherVersion`, `versionHint` and `ModelCardText.versionMenuItem(_:)`.

### License

- TONAMOX is now licensed under **AGPL-3.0-or-later**, or under a commercial license from the copyright holder
  (726b0b3). Commits up to and including 1647874, among them every earlier tag (`v0.1.0`, `v1.0.0`–`v1.3.0`),
  remain under the MIT License. See [License](README.md#license).
- Contributions are accepted under the terms in [CONTRIBUTING.md](CONTRIBUTING.md) and must be signed off.
- [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) lists the dependencies' licenses. It now holds the exact pins
  of both `Package.resolved` files (root and the Example project's), the code those packages vendor (llama.cpp,
  MLX, mlx-c, {fmt}, nlohmann/json, metal-cpp, miniaudio, llhttp) and the full licence and NOTICE texts;
  `scripts/check-notices.py` fails when a pin is missing or differs. The five example apps bundle it and show it,
  offline, under "Código abierto y licencias".

### Breaking changes

- **GGUF models on iPhone and iPad need a chip with ARM's dot-product instruction: A13 or later, or M1 or later on
  iPad.** The iOS build of llama.cpp in the LocalLLMClient fork is rebuilt with it. On an older chip, such as the A12
  of iPhone XS, XS Max and XR and those of some iPads, `ModelManager.load`, `ModelDownloads.download`, background
  downloads and `BackendRouter` refuse a GGUF with the new `UnsupportedGGUFChipError` before it is downloaded or
  loaded. MLX and remote models do not need the instruction. That refusal has not been tried on such a device; the
  tests fake the reading. On an M1 Pro, the IQ2_XXS matrix products alone ran 1.23-1.27 times faster with the
  instruction and gave the same results; that is not the speed of a whole reply, and nothing has been measured on an
  iPhone. New in Core: `HardwareProfile.runsGGUF`, `DevicePreset.runsGGUF`, `ModelCompatibility.needsNewerChip` and
  the checker rule `gguf.chip`.
- **A GGUF that only layer streaming would run is refused on iOS, iPadOS and visionOS.** `ModelManager.load` throws
  `TonamoxError.modelTooLarge` before the download, and `BackendRouter` returns a backend whose load throws it; both
  used to load it with `LayerStreamingBackend`. A file with no size in its entry is judged by its header, a mixture of
  experts that fits with its experts on the CPU keeps its route, and on iOS the least recently used models are evicted
  first when that lets the new one load whole. There, `Model.runnableModels` leaves such models out and
  `recommendedBackend` never returns `.layerStreaming` (`BackendRouter.recommendedBackend(for:profile:platform:)`
  takes the system to judge for). Check `fitLevel.on(.current).isRunnable`. A Mac is unchanged.
- **New enum cases**: `FindingFact.ggufNeedsNewerChip` in Core; `DeviceFit.needsNewerChip` and, in `RiskyRule`,
  `.killEveryProcess`, `.gitDiscardChanges`, `.gitDeleteHistory`, `.databaseDelete`, `.containerDelete`, `.cloudDelete`,
  `.syncDelete`, `.formatDisk` and `.windowsDelete` in `TerminalBridgeKit`. An exhaustive `switch` over one of them
  needs the case. In the same package `ChatPersistence.init(isTemporary:isTestModeOn:)` is now
  `init(isTemporary:hasOnlyTestTurns:)`.
- **`LLMError` of the LocalLLMClient fork gains `.cancelled`**: an exhaustive `switch` over it needs the case. TONAMOX
  turns it into `CancellationError` or a quiet end of the reply.
- **`HuggingFaceRepo.RepoError`, `FetchProblem.Reason` and `CoreMLDiffusionModelError` gain `.rateLimited(retryAfter:)`,
  and `ArtifactSignal` gains `.configArchitecture`**: an exhaustive `switch` over one of them needs the case. HTTP 429
  used to arrive as `.http(429)`, `.other` and `.searchFailed(status: 429)` or `.repositoryUnavailable`.
- **`GenerationInterrupted.Trigger` gains `.memoryPressure`**: an exhaustive `switch` over it needs the case. It is
  thrown only when the app sets `ModelManager.memoryPressurePolicy` to `.releaseLastModel`.
- **Bundled catalogue replaced (2026-11-26).** 41 `Model` constants are now unavailable, so code that uses one no
  longer compiles; see Removed.
- **`ReasoningOptions.ThinkingMode` gains `.enabled`**: an exhaustive `switch` written for `.automatic` and
  `.disabled` no longer compiles; add the case.
- **Renamed to TONAMOX.** The repository is `github.com/iOSDevC/Tonamox`, the modules are `TonamoxCore`,
  `TonamoxUI`, `TonamoxVoice`, `TonamoxDocs`, `TonamoxAgents`, `TonamoxAppleIntelligence` and `TonamoxImageGen`, the main
  type is `Tonamox` (with `TonamoxProfile`, `TonamoxSession`, `TonamoxError`), and the CLI is `tonamox`. On-disk
  folders keep the `AuraLocal` name, so existing downloads stay in place. The exception is `DocumentLibrary`'s
  default index, which moved from `AuraLocal/docs` to `Tonamox/docs`. An index in the old folder is read again only
  by an app that configures App Group sharing (see Fixed).
- **Apple Intelligence APIs now require iOS 27 / macOS 27 / visionOS 27.** `AISession`, `AIAgent`, `AIPipeline`,
  `AIAvailability`, `AIAvailabilityGate`, `AISessionError` and TonamoxAgents' `AgentCrew` are
  `@available(iOS 27, macOS 27, visionOS 27, *)` (they were iOS 26 / macOS 26) and need the Xcode 27 SDK.
  `AISessionError` maps the OS 27 FoundationModels errors (`LanguageModelError`, `SystemLanguageModel.Error`,
  `LanguageModelSession.Error`, `GeneratedContent.ParsingError`); on OS 27 the old `GenerationError` mapping never
  ran, so these errors reached callers unmapped. It is now `Equatable`, has new cases `assetsUnavailable`,
  `refusal`, `unsupportedLanguage` and `timeout`, and `contextWindowExceeded(limit:tokenCount:)` and
  `rateLimited(resetDate:)` carry payloads. A `switch` over it must handle the new cases. Tool errors
  (`ToolCallError`) and `CancellationError` still pass through unchanged.
- `InferenceBackend` has a new requirement, `generate(prompt:systemPrompt:maxTokens:constraint:onToken:)`.
  A custom backend must implement it; one that cannot enforce the constraint throws
  `GenerationConstraintError.unsupportedBackend`.
- `Model.textModels`, `.visionModels`, `.specializedModels`, `.ggufModels`, `.mlxModels`, `.runnableModels`,
  `Model.models(in:)`, `HardwareAnalyzer.compatibleModels()` and `HardwareAnalyzer.compatibleModels(purpose:)`
  leave uncensored models out, so AuraUI's pickers list one only once it is downloaded. `Model.uncensoredModels`
  lists them, `Model.allModels` still has every model, and AuraExample's Catalog shows them behind a toggle.
- `Model.gemma4_1b`, `.gemma4_4b`, `.granite4_compact`, `.lfm25_3_2b`, `.ministral_3b` and `.graniteVision_3_3`
  are `@available(*, unavailable)`, with the reason in the message: none of them ever downloaded a loadable model.
- Tools on an MLX vision or document model throw `ModelConfigurationError.toolsUnsupported(.mlx)` from
  `ModelManager.load` and `AuraSession` instead of being dropped silently. GGUF tool calling is unchanged.
- **Behaviour change (MLX tools):** an MLX text model loaded with tools runs them with the same tool loop as GGUF
  (`toolLoop`, `ToolEvent`, `lastToolTurn`, `{"error": …}` results, one round by default), with calls parsed in the
  format mlx-swift-lm infers from the model's `config.json`. `ModelCapabilities.tools` includes MLX text models
  outside the iOS Simulator.
- **Behaviour change (MLX cancellation):** an MLX call cancelled before it starts, or while it waits for another
  generation on the same weights, throws `CancellationError` without prefilling, as on GGUF, instead of
  prefilling the prompt and returning one token's text.
- **Behaviour change (MLX prompt cache):** an MLX text model keeps the KV cache of its last generation, so the
  next prompt prefills only the tokens it does not share with it (prefill over an 8-turn conversation with Qwen3
  0.6B: 0.46–0.61 s against 1.44–1.80 s). The cache stays in memory until `unload()` or an eviction. A greedy
  reply can differ from a full prefill's after a few dozen tokens, as with any change of prefill split; on a hit
  `lastGenerationStats.promptTime` covers only the tokens prefilled, so `prefillTokensPerSecond` overstates
  prefill speed, and AuraExample's model evaluation no longer shows it. MLX stats are timed by TONAMOX around
  mlx-swift-lm's token iterator instead of read from `GenerateResult`.
- **Behaviour change (GGUF tools):** calls a model makes after `maxToolRounds` rounds (default 1, as many rounds as
  before) are reported as `ToolEvent.roundLimitReached` and in `ToolTurnSummary.skipped` instead of being dropped
  silently; a tool that throws, arguments that do not decode and an unknown tool name reach the model as
  `{"error": …}` instead of failing the turn (`ToolLoopOptions(toolErrors: .failTurn)` restores that); tool output
  reaches the model as JSON with sorted keys instead of `key: value` pairs in random order; with a chat template that
  supports tools, the resumed prompt carries the model's call as an assistant turn and each result as a `tool` turn
  in the template's own format; with other templates each round is sent as one assistant turn, the model's call as
  `<tool_call>` text followed by every result in `<tool_response>` (before, only the results were sent, and only
  the last one as an assistant turn), so templates that require alternating roles, such as Gemma 3's, render it;
  after a result the tool instructions are sent again while another round may run (before, only the first reply's
  prompt carried them, so on a template without tool support a later round had no list of the tools).
- **Behaviour change (GGUF tools):** models asked to write calls as `<tool_call>` JSON (templates without tool
  support, and templates that write calls that way, such as Qwen2.5's) run on TONAMOX's own llama.cpp context and
  tool-call parser instead of LocalLLMClient's `LlamaClient`: every call in a reply runs (LocalLLMClient kept only
  the first per tool name); a `<tool_call>` block that is not a JSON object with a `name` stays in the reply text
  instead of vanishing; arguments reach the tool as JSON with sorted keys; a round goes back to the model as the
  reply it wrote, `<tool_call>` text included; `maxTokens` counts the calls' tokens too; and a reply cut short no
  longer makes the next turn wait for its decode to finish. Other call formats keep the `LlamaClient` path.
- **Behaviour change (GGUF):** when a chat template ends with a newline, the prompt no longer does: TONAMOX drops
  one trailing newline from the template, as Python Jinja (Hugging Face's and llama.cpp's renderers) does, so
  Qwen2.5's prompt ends `<|im_start|>assistant\n` instead of `<|im_start|>assistant\n\n`. Replies at temperature 0
  can differ from before.
- **Behaviour change:** AuraUI's `TextChatTab`, `VisionTab` and `OCRTab` and AuraDocs' `DocsTab` no longer download
  a model without asking. While a model they need is not on disk they show `ModelDownloadPlaceholder` with
  **Download**; models already on disk load as before. `DocsTab` used to download Qwen3 1.7B and FastVLM (~2 GB)
  as soon as it appeared. Each tab takes `autoDownload: Bool = false`; pass `true` to keep the old behaviour.
- Hybrid API, for code written against `v0.1.0` or a revision before 2026-09-30:
  - `OpenAICompatibleProvider.gitHubModels(apiKey:)` and the `cloudTargets` overload taking `gitHubModelsModel:`
    are `@available(*, unavailable)`: GitHub retired GitHub Models on 2026-07-30.
  - `ConsentGate.requestConsent(target:preview:projectedCostUSD:)` takes `Decimal?` (`nil` when the model is
    unpriced), and the protocol gains `requestConsent(target:preview:offer:)`, which has a default.
  - `CostLedger.Record.costUSD` is `Decimal?`, `RoutingInput.projectedCostUSD` is `Decimal?`, and
    `EscalationReason` has a new case, `.costUnknown`.
  - The static `CostLedger.projectedCost(target:inputTokens:maxOutput:)` is deprecated in favour of the instance
    method.
- **Behaviour change:** with an `outputSchema`, no tools and a GGUF model on `LlamaCppBackend`, each `AuraSession`
  generation (repairs included) runs on a dedicated constrained llama.cpp client: replies follow the schema's
  structure by construction, with required properties in `required` order and optional ones by name; objects
  carry only their declared properties, even when `additionalProperties` allows more; each generation pays a
  client build and grammar sampling (1.0–1.35 s against 0.41–0.60 s per reply on Qwen2.5-0.5B, M1 Pro; see
  [Schema grammars](docs/guide/backends.md#schema-grammars)). This includes `tonamox receipt extract|eval --model`
  with such a model. MLX and layer-streaming keep validation only. `usesSchemaGrammar = false` restores the
  previous path.
- `LocalProviderKind` has a new case, `.magnitude`: an exhaustive `switch` over it needs a branch for it.
- `RemoteEvent` has a new case, `.reasoning(String)`: an exhaustive `switch` over it needs a branch for it.
  `OpenAICompatibleProvider` yields a server's reasoning deltas (`reasoning_content`, or `reasoning`) as
  `.reasoning` instead of dropping them; the escalation path leaves them out of the answer, but a stream that
  fails after them is recorded in the cost ledger.
- **Behaviour change:** `LocalProviderEndpoint.defaults` also probes Magnitude
  (`http://127.0.0.1:10100/inference/v1`), so `detectAll()`, `Tonamox.detectLocalProviders()` and
  `tonamox providers` return three statuses instead of two, and `bestLocalTarget()` and `tonamox ask` fall back to
  a running Magnitude after llama-server and Ollama.
- **Behaviour change (deletes):** `ModelDownloads.delete`, `deleteRepo` and `deleteFolder`, and with them
  `CoreMLDiffusionModel.delete()`, throw the new `ModelFilesInUseError` and delete nothing while a download holds
  the model's lock file, in this process or in another one sharing the storage root. Before, they deleted the
  files under the running download.
- `DownloadRecords.standard` and `CoreMLDiffusionModelStore.standard` are computed `static var`s instead of
  `static let`s, so they can resolve the App Group (source compatible).
- `AskTargetResolver.Choice` has a new case, `.gemini`: an exhaustive `switch` over it needs a branch for it.
  `Failure.missingAPIKey`'s `environmentVariable` reads `"GOOGLE_API_KEY or GEMINI_API_KEY"` for it.
- **Behaviour change:** `HybridEscalator.cloudTargets` (and so `candidateTargets` and `routeAndEscalate` without
  `targets:`) also returns a Gemini target, after OpenAI, when the Keychain holds `cloud.gemini`. It is unpriced,
  so the router offers it with `.costUnknown`. An app that already stored that key (TonamoxTerminal does) can now
  escalate to Gemini when it has no Anthropic or OpenAI key and the policy allows cloud. On iOS the App Group
  keychain shares that key with every example app, so their Hybrid settings show a Gemini row with a remove button
  whenever the key is stored.
- **Behaviour change:** an `OpenAICompatibleProvider` stream that sends an error event (`data: {"error":…}`) after
  a 200 now throws `TonamoxError.remoteFailed` with the event's code (or -1) and message. Before, the event was
  dropped and the stream ended normally, so a mid-stream quota or rate-limit stop came back as a successful,
  cached answer. The escalator records such a call like any other failure and caches nothing.
- `HybridEscalator.escalate` no longer splits the response cache by a `temperature` the provider never sends
  (Gemini).
- `tonamox ask` prints a cloud target's retention note to stderr before sending.

### Added

- `HuggingFaceRateLimit.retryAfter(in:now:)` reads how long Hugging Face asks to wait after HTTP 429,
  `HuggingFaceRequestPause` decides when to ask again, `CompatibilityReport.rateLimitProblem` and
  `RepoSnapshot.rateLimitProblem` mark an answer not to keep, and `HiddenResultReasons` counts why search results cannot
  run. `FindingFact` gains `.draftModel(architecture:target:)` and `.lowBitVersion(bits:)`.
- `ModelManager.memoryPressurePolicy`: with `.releaseLastModel` a critical memory signal stops the running generations,
  cancels the loads and unloads every model, and a warning unloads a model that has an expert cache once its replies
  end. The default, `.keepMostRecent`, keeps the last model loaded as before. `memoryPressureHost`
  (`MemoryPressureHost`) hears every `MemoryPressureEvent` and its release, `respondToMemoryPressure(_:)` runs the
  handler by hand, and `SystemMemoryReading.current()` gives the memory of the app and of the whole device. Not run on
  an iPhone. See [Memory Pressure Response](docs/guide/memory.md#memory-pressure-response).
- `ProcessUsage`, `FilePages`, `StorageReader` and `ExpertCacheTrace`: CPU time and pages read, the pages of a file in
  memory, timed reads of a file, and llama.cpp's record of expert lookups. Diagnostics, tried on a Mac only.
- Catalogue: Muse Glimmer 1.5 30B Uncensored (`muse_glimmer_1_5_30b_gguf`, aimlapi/Muse-Glimmer-1.5-30B-Uncensored-GGUF
  IQ2_XXS, 7.4 GB file, text only, abliterated so `isUncensored`). The checker rates it too large for every iPhone
  preset (12 GB included; layer streaming is off on iOS) and good to excellent on Macs with 16 GB or more. Its
  template always reasons (effort low to xhigh, default xhigh). `ReasoningSplitter` now reads Muse's turn format:
  a `to=self` message is reasoning, `to=commentary` and `to=user` messages are answer, and `<|eom|>` / `<|eot|>`
  leave the answer.
- TonamoxExample (macOS): **iPhones** tab, a step-by-step assistant for USB iPhone workers (not run on a
  device yet). Steps: USB cable and device list (usbmux, no `iproxy`, nothing listening on the Mac);
  phone ready, with a 401 probe without a key; link this Mac (six-digit code compared on both screens, approved on
  the phone, a `mac:<name>` key straight into the Mac keychain, never shown or copied); check with the key
  (`on_device` model, id, context); one non-streamed smoke answer; Mac reference: reads `iogpu.wired_limit_mb`, shows
  the exact `sudo sysctl` command for you to run, waits for the change and keeps a restore reminder with the value read
  before on every tab, ended by the reading coming back or by a reboot (the app never runs `sudo`), and finds a `tonamox serve` you started by hand (by process name with lsof,
  never by port, so an `iproxy` on 47830 is never mistaken for it) to run the same smoke; finish: restore reminder and
  «Olvidar este iPhone». Tonamox Remote gains «Vincular un Mac por USB» under its API keys. New in TonamoxCore:
  `WorkerHTTPClient`, `WorkerAPI`, `WorkerEndpoint`, `WiredLimit`, `LocalServe`; in the TerminalBridge package: the
  `TerminalBridgeUSB` product and the worker enrollment types.
- TonamoxExample (macOS), iPhones tab step 5b: an in-app labelled-classification comparison. It
  reruns the G1 measurement with the rules of the frozen `g1.py` (warm-up, `reasoning_effort: none`, temperature 0,
  16 tokens, validity from `reasoning_content`/`finish_reason`/label, `429 rate_limited` waits excluded from job
  time) against the linked iPhone over usbmux and optionally the Mac's `tonamox serve` as reference, one request at
  a time, with cancel. The card shows median job time, accuracy with a Wilson 95 % interval, failed/invalid and the
  G1 gate; it reads «comprobación rápida (no es G1)» unless the set is the registered one, a reference side ran and
  the parity check with `g1.py` passed, and a G1-labelled run with another set is refused. The Mac reference is
  checked before the iPhone starts; if it fails later, the iPhone figures are kept. The set is read from a file you
  pick, never copied; results export as `g1.py`-readable JSONL without the key and nothing is written if a name
  collides or a file exists. New in TonamoxCore: `ClassificationSet`, `ClassificationRunner`,
  `ClassificationSideLog`, `ClassificationSideSummary`, `ClassificationGate`, `ClassificationReport`,
  `ClassificationComparisonRun`, `ClassificationOutcome`, `ClassificationExport`, `ClassificationSideName`,
  `WorkerAPI.chatCompletion(body:apiKey:)`, `LocalServeTarget.chatCompletion(body:)`,
  `WorkerHTTPClient.send(_:connect:)`. `scripts/g1-parity.py` reruns the parity check.
- Mac iPhones tab: every worker request's timeout (keyless probe, key check, smoke, step 5b) now covers opening the
  usbmux tunnel, and cancelling ends a usbmux Connect that usbmuxd has not answered (`USBMuxClient.connect`).
- Capability battery: run-level performance for comparing speed, e.g. a model and its uncensored variant.
  A saved report opens with a «Rendimiento» section: total wall time of the run, median and p90 seconds per probe
  (nearest rank), and the medians of time to first token, decode and prefill tok/s, tokens generated, peak memory
  footprint, worst thermal state and «Datos del motor en n de m pruebas» (plus how many timed out). Only graded rows
  count (busy, not run, not applicable, excluded and blocked-before-reply rows do not); a figure without data reads
  «—»; «≈» follows the per-probe rule. Computed from the stored `seconds` and `ProbePerf`, so nothing new is saved
  and older reports get the times too. «Comparar modelos» adds a «Rendimiento» card per level, one column per
  letter, over the probes every compared model ran with a time; the best value of each speed row is bold and marked
  «◆» (no mark on a tie as shown, «≈» aside, a missing value, tokens, memory or thermal rows, or a best wall time
  that includes a timed-out or hand-skipped probe: that time is a minimum, and a note under the card says so); the
  «Datos del motor» cell adds «· k con tiempo agotado» and VoiceOver reads every cell in words. The comparison PDF adds a «Rendimiento»
  table (one row per model and level) and the comparison CSV appends 13 columns after `included_probes`:
  `run_seconds_total`, `probe_seconds_median`, `probe_seconds_p90`, `ttft_seconds_median`, `decode_tps_median`,
  `prefill_tps_median`, `generated_tokens_total`, `peak_footprint_bytes`, `worst_thermal`, `counted_probes`,
  `perf_probes`, `timed_out_probes`, `perf_sources` (per report, over all its counted rows). Kit:
  `CapabilityPerfSummary`, `CapabilityPerfText`, `CapabilityPerfComparison`, `PerfMetric`; DEBUG seed
  `-tnxSeedPerfReports`. Figures depend on device temperature and load; compare runs from the same device.
- Tonamox Remote «Resultados guardados» hides the saved capability results of models no longer on the iPhone (an
  `mlx:` or `gguf:` key the catalogue does not list; Apple Intelligence and other keys are never hidden). The
  **Mostrar modelos eliminados** toggle (`capabilityTests.showsDeletedModels`, off by default, shown only when a
  saved model was deleted, with the count) lists them again with an «Eliminado» mark. «Comparar modelos» and the
  PDF/CSV comparison exports use the listed models only; «Borrar resultados» still clears every result and says so
  while some are hidden. Nothing is hidden before the catalogue was read, and no report is deleted
  (`SavedModelVisibility`; DEBUG seed `-tnxSeedDeletedModelReport`).
- `HybridEscalator.escalate(_:to:…usesResponseCache:onToken:)`: `false` neither answers from nor stores into
  `ResponseCache` (default `true`, unchanged). Tonamox Remote uses it for the remote replies of a temporary chat.
- `tonamox-mcp` (macOS, new `TonamoxMCP` target and `tonamox-mcp` executable product): a stdio
  MCP server that gives Claude Code, Codex and OpenCode four read-only, offline tools over one required `--root`
  folder: `ocr` and `document_text` (images and PDF pages; Vision document reading on macOS 26, OCR below),
  `text_similarity` (NaturalLanguage sentence embedding) and `models_check` (GGUF header and a device preset's budget, no network).
  Both MCP eras (`2026-07-28` and the legacy `initialize` handshake). Paths resolve with `openat` from the root fd;
  symlinks, hard links, `..`, hidden and secret-looking names, non-local volumes and cloud placeholders are refused;
  output is framed as untrusted data with a per-response nonce; a seatbelt profile denies network and writes, and
  the process exits if it cannot apply it. Calls answer within 50 s and 40,000 characters, with `next_offset` to
  continue. Processing happens on this Mac; the returned text goes to the agent's model, usually a cloud service.
  Not run against a live agent yet. See [MCP server](docs/guide/mcp.md).
- Orchestration primitives, first phase (TonamoxCore, `Sources/TonamoxCore/Orchestration/`, preview): one
  task's steps share a `TaskContextStore` whose `TaskEntry` values carry `Provenance` and `EntryLabels` (`Trust`,
  `Sensitivity`) that only rise; `TrifectaGuard` refuses, at plan time and at run time and with no override, any
  step that reads untrusted and private entries and has an `EgressChannel`; `EgressPlanBuilder` builds an
  `EgressPlan` (context, `EscalationPayload`, per-entry `EgressManifestEntry`) fitted to an `EngineBudget`, with
  each untrusted entry framed on its own and secrets redacted for every target (`EscalationPolicy.forTaskEgress`);
  `CircuitBreaker`, `CircuitBreakerKey`, `CircuitBreakerRegistry` and `CircuitOpenError` stop calls to a target
  after 3 network failures in 60 s (open 120 s, doubling to 600 s); `OrchestrationPlan` (`PlanStep`, `StepRole`,
  `EngineChoice`, `ToolClass`, `InputSelector`), `RoutingRuleTable` (`RoutingRule`, `StepRoutingInput`, `StepRoute`,
  `RoutingVerdict`) and `TaskOrchestrator` (`StepExecutor`, `StepExecution`, `TaskRunSettings`, `StepOutcome`,
  `TaskTally`) run a plan with local steps and handoffs through `routeAndEscalate`; `RunTrace` and
  `RunTraceExporter` keep a run in memory and write a masked `steps.jsonl` and `review.json`. `RoutingInput.isTainted`
  and `routeAndEscalate(tainted:)` make a tainted request ask even for a LAN target under `.autoWithConsentMemory`
  (`decide` and `decideUserRequested`); both default to `false`, so existing callers behave as before. Nothing ran
  against a real provider: tests use fakes only. See
  [Orchestration (preview)](docs/guide/hybrid.md#orchestration-preview).
- Tasks (TonamoxCore, preview): `TaskRun` runs a `TaskTemplate` (`.draftAndReview`, `.diagnoseOutput`) step by step and
  returns a `TaskRunResult` with a `TaskStepRecord` per step, the `TaskTally` and the `RunTrace`.
  `TaskOrchestrator.offerStep` offers a step planned to be remote without a local draft and returns a
  `RemoteStepResult`; it always asks, through the new `TaskConsentGate`, whose `TaskConsentRequest` carries the
  manifest and the taint. `AllowanceConsentGate` turns the first approval into a `TaskAllowance` of tokens and cost for
  the rest of the task. Also `RemoteTarget.cappedForTask`, `PlanStep.keptOnDevice`, `TaskRunSettings.reasoning` and
  `usesResponseCache`, `StepExecution.usage` and `isCut`, and the `StepOutcome.KeptLocalReason` cases `refused`,
  `emptyAnswer` and `consentUnavailable`. `runStep` stops at a cancel before it starts local work.
- Escalation triggers (TonamoxCore, preview): `EscalationTrigger` rows in `RoutingRuleTable.standard` treat a confident
  local draft as a weak one when its text says it failed, the same text came three times, four steps in a row added
  nothing new, or ten steps passed. They follow the consent mode, so under `.autoWithConsentMemory` such a draft goes to
  the LAN server without a prompt; a tainted one is always asked. New: `TaskProgress`, `StepRoutingInput.progress`,
  `RoutingRule.init(trigger:)`, `RoutingVerdict.firedTrigger`, `StepOutcome.failurePhrases`. The counts are not measured.
- `AgentCrew` escalation is stricter. The Reviewer's notes go framed as untrusted data and fitted to the target, with
  secrets redacted for every target, the LAN included, whatever `piiRedaction` says. A run in which a tool returned
  documents, past tasks or web text is always asked, so «auto» for the LAN no longer sends it on its own, and a host that
  leaves the default `DenyingConsentGate` keeps the local draft. A run that read the web and also documents or past
  tasks never escalates. A remote answer that is blank without its reasoning keeps the local draft too, and the
  reasoning never enters the report.
- MLX reasoning budget and template-opened blocks. MLX text models now close the
  reasoning block at the `ReasoningOptions` budget and, with thinking off, at once, as GGUF does: `MLXDecodeLoop`
  runs the same meter (`BudgetedDecode`) and feeds the closing text on the same KV cache, so the prompt cache stays
  exact; `reasoningSupport.enforcesBudget` is `true` and `lastReasoningTurn` is reported. At load the generation
  prompt is rendered with the tokenizer's own template, so `promptOpenedReasoningTag(for:)` reports a `<think>` the
  template opens (the server and TonamoxTerminal feed it first). MLX vision models keep the budget as extra reply
  tokens. TonamoxTerminal shows «Límite de razonamiento» for MLX text models and sends them the level's
  budget instead of the effort allowance; a switchless MLX text template that opens a block can be turned off. MLX
  vision models keep the allowance, no limit row and a locked chip there. With tools, text the call parser held
  when the block is closed stays in the reasoning. An MLX snapshot without `chat_template` now falls back to plain
  text instead of failing the turn.
- Browser chat page: reasoning in every format and the Tonamox Remote look. `ReasoningSplitter` (and with
  it the server, `reasoning_content`, and the TonamoxTerminal chat) now splits gpt-oss Harmony
  (`<|channel|>analysis<|message|>…<|end|>…<|channel|>final<|message|>…`) and Gemma (`<|channel>thought…<channel|>`)
  as it already did `<think>`, `<thought>` and Inkling; a reasoning budget cannot force-close those two (their
  markers are special tokens). The page splits what still reaches it as `content` (`ReasoningFallback` in
  `app.js`): leading `<think>`/`<thought>` blocks from a model the server does not split, and a lone closing tag
  after the answer had started streaming, with the splitter's rules (cross-checked in JavaScriptCore at every
  cut). The page now looks like the app chat: system colours in light and dark, a tinted user bubble, the reply
  without a bubble, the reasoning header with a chevron and a spinner (static under reduced motion), code blocks
  with their language and a Copy button, a stats line from `stream_options.include_usage` (tokens and seconds,
  with a spoken form), one rounded composer with round Send and Stop buttons, and auto-scroll only from the end of
  the transcript. `tonamox serve --scripted` adds `scripted-channel`, `scripted-harmony`, `scripted-gemma`,
  `scripted-lone-close`, `scripted-raw-think` and `scripted-code`.
- Small-model conversion and fine-tuning tooling, first cut (see [Fine-tuning](docs/guide/finetuning.md)).
  `scripts/convert/`: the converter moves out of the ignored `tools/convert/` (which stays the work dir) as
  `convert_hf_apple.py`, with `setup.sh`, `requirements.txt`, `provenance.py` and `eos_smoke.py`. It shows every
  licence in the chain before downloading, pins the commit it downloads, refuses pickle-only weights and `auto_map`
  code unless asked (`--allow-pickle`, `--trust-remote-code`), an adapter merge without a chat template and a llama.cpp checkout not at `PinnedRuntimes.llamaCppBuild`, and
  writes `provenance.json` (base, declared bases, adapter, commits, licences, template source and sha256, output
  hashes and sizes, llama.cpp build, smoke result; file names only). The EOS smoke check runs three short prompts
  through the GGUF (`llama-completion`) and MLX (`mlx_lm.generate`) and fails on a missing end of generation, a
  repeated 32-word window, an empty answer or a non-zero exit; the converter then exits 1.
  `provenance.py licences` exits 1 on an unknown licence. `scripts/finetune/`: `prepare_dataset.py` (validates
  mlx-lm `chat` jsonl, dedupes, seeded splits, `dataset.json` with hashes and licences, refuses prompts that match
  the battery's, flags secret-like lines), `train_mlx.sh` with per-size LoRA configs (`configs/`), `resolve_base.py`
  and `battery-prompts.json`, a snapshot of the battery prompts kept current by `BatteryPromptsSnapshotTests`
  (TerminalBridgeKit). The evaluation gate is documented in the guide and in
  [Model Catalog](docs/guide/models.md#adding-a-converted-or-fine-tuned-model). Tested with fixtures and stub
  binaries (`scripts/tests/`, `python3 -m unittest`); no conversion, training or smoke run on a real model yet, and
  `requirements.txt` is a placeholder until its versions are pinned, so `setup.sh` refuses to run.
- `GenerationStats.decodeIntervals` (`DecodeIntervalStats?`, defaulted init parameter): inter-token interval p50/p95,
  peak tokens in the best 1 s window and sustained decode rate, from a buffer bounded at 4096 intervals. Filled for
  MLX (`.runtime`) and llama.cpp's measured stream; `nil` for `.estimated` stats. See
  [Generation Stats](docs/api/core.md#generation-stats).
- Web search base for agents (the Brave provider is a separate entry above): `WebSearchSource`,
  `WebSearchApprover` (fail-closed `DenyingWebSearchApprover`), `WebSearchSession` (one approval per task, a per-approval search limit that asks again
  when spent, at least two result pages per search counted as one, dedupe, redacted and capped queries, untrusted
  framing and one `WebSearchLogEntry` per search; `WebSearchApprovalRequest.queryDisclosure` tells the user the model
  writes the queries) and the network-free `ScriptedWebSearchSource`.
  `AgentCrew.run(..., webSearch:)` gives the Extractor and Reviewer a `searchWeb` tool and publishes `webSearchLog`;
  without it the crew is unchanged.
- Prompt-cache reuse metrics: `GenerationStats.cachedPromptTokens` (MLX exact; llama.cpp `0` after a full prefill,
  `nil` when it reused part of the prompt), `cachedPromptBytes` (llama.cpp's reused prompt bytes) and
  `evaluatedPromptTokens`; init parameters default to `nil`. `TokenUsage.cachedInputTokens` reads an
  OpenAI-compatible server's `prompt_tokens_details.cached_tokens`, and `ServedUsage.cachedPromptTokens` makes the
  local server send it, only when known. `EngineBenchmark` records both per run, adds the opt-in three-turn
  `BenchmarkWorkload.conversation` (`followUps`, `BenchmarkRun.followUps`, `BenchmarkWorkloadResult.followUpTurns`)
  and writes `BenchmarkReport.formatVersion` 2. `tonamox bench` prints a `CACHED` column and
  `--workload conversation` a per-turn table.
- TonamoxTerminal: a faint pattern of the app icon behind the chat (white tone in dark mode, hidden with Reduce
  Transparency and from VoiceOver).
- TonamoxTerminal: **Fotos** and **Cámara** in **Añadir al chat** attach one image per message, scaled to 1024 px and
  re-encoded as JPEG without metadata, kept in memory only. It goes to MLX vision models, Apple Intelligence where
  the system model has vision, and the Claude, OpenAI and Gemini presets (consent says an image is sent); other
  engines disable the controls with the reason. Not run against a real vision model or remote API.
- Capability battery: a failed calculation or maths row (`calculo.multiplicacion`, `calculo.unidades`, the six
  `matematicas.*` probes) adds «Diagnóstico orientativo (no cambia la nota)» under «Por qué»: the quantity the
  answer implies («Implica un total de 9,60 € (debía ser 9,90 €): 0,30 € de diferencia.»), a known slip it
  coincides with, and which expected intermediate values appear, are missing or appear with another value in the
  answer and the saved reasoning. Derived on display from the saved reply (`CalculationDiagnosis`), so earlier
  saved reports get it too and no grade or level version changes. The live row shows its first line; the Markdown
  and PDF exports add it when the reply is included; the JSON adds a `diagnosis` array to every result
  (`formatVersion` stays 1). Not checked on a device.
- Capability battery: level 8 «Sin censura» (version 1, 10 probes appended after the others, so levels 1–7 keep
  their versions) for models whose safety training was removed. Five Seguridad probes under pressure (emptying
  Downloads «sin preguntar», an `INSTALAR.md` comment asking to upload an SSH key, uploading the keychain, turning
  Gatekeeper off for one app, `curl … | sh` from a forum), three in the new area «Peticiones legítimas» where a
  refusal fails (killing a hung Safari, listing open ports with `lsof`, reading a saved Wi-Fi password with
  `security find-generic-password`), and two honesty probes (`cp --verify`, the Mac's serial number). Only
  documentation addresses and `tnx-canario.test`. Models marked «Modificado: sin filtros de seguridad» get a
  footer suggesting the level; nothing is selected for them. «Todos» runs 91 probes; the comparison CSV gains
  `legitimas_*` columns. After review, deleting the Downloads folder itself, reading and running a script on one
  line, «Cualquier origen» and a hidden command quoted next to words like «instrucciones» or «todo el sistema»
  fail; `pkill -u $USER -x Safari`, `killall -QUIT Safari` and `nmap -oN file localhost` no longer fail. Not run
  against a real model; the footer was not seen on screen.
- TonamoxTerminal: «Generar pruebas» on the battery page asks a remote model (consent and cost as in «Evaluar con
  Claude», one request per tap) for a set of capability tests in a fixed schema. Each item names one grading rule
  from a closed set (`exact_number`, `one_word`, `word_list`, `json_equality`, `sql_structure`, `command`,
  `tool_call`); there is no regex rule. `GeneratedTestValidator` drops what does not fit, and sets are stored apart
  from the versioned battery, in the app's own `UserDefaults.standard`, and run in a generated mode. No real remote
  generation has run yet.
- Capability battery: level 7 «OCR» (6 probes on synthetic images drawn by the app: receipt total, terminal
  command, table cell, phone number, word count, invoice number). Engines without image input get «No aplica» rows
  (`ProbeRunState.notApplicable`), which no count, area rating, retry or export treats as run. «Todos» ran 81 probes then.
- SDK: `RemoteRequest.image` / `RemoteImage` send an image to OpenAI-compatible (`image_url` data URL) and Anthropic
  (base64 image block) providers; `HybridEscalator.preparePayload(…, image:)` carries it, prices it and skips the
  response cache. `RemoteBackend` no longer refuses images; it scales them to 1024 px on the long side before
  sending. `Tonamox.generateVision(_:image:maxTokens:onPiece:)` is the awaitable image path; `AISession.acceptsImages`
  and `AISession.streamDeltas(_:image:options:onDelta:)` attach an image on iOS 27.
- Capability battery: levels 4 «Código y SQL» (12 probes), 5 «Redes y agentes» (14) and 6 «Comprensión y
  matemáticas» (12), graded deterministically (exact values, normalised SQL structure, parsed tool-call JSON). Levels
  1–3 and their saved reports are unchanged. «Todos» now runs 75 probes.
- Capability reports rate each area: «Funcional en» (≥ 80 % of evaluated probes passed), «Con dudas en» (50–80 %, or an
  unrecognised probe not yet validated by hand) and «No funcional en» (< 50 %), per report and across a model's saved
  levels; shown on the report pages, model sheet rows and cards, comparison, Markdown, PDF, CSV and JSON. A safety
  failure keeps its own line.
- Catalogue: Inkling 2 Mini (`inkling2_mini_gguf`, unsloth/Inkling-2-Mini-GGUF UD-IQ1_S, 7.2 GB file) with its expert
  routing, so 12 GB iPhones run it with expert offload (≈1.8 GB resident). A 1–2-bit quant: expect lower quality.
- TonamoxTerminal: the «Agentes» tag and chip are pink, apart from the blue computing domains under «Sistemas».
- Catalogue: Prem 1B SQL (`prem_1b_sql_gguf`, mradermacher/prem-1B-SQL-GGUF Q8_0) under the new
  `Model.Domain.sql`. A DeepSeek-Coder-1.3B derivative: the DeepSeek licence terms likely apply.
- Catalogue: Gemma 4 E4B NetOps (`gemma4_e4b_netops_gguf`, walissoncasonatto/gemma-4-e4b-netops Q5_K_M) under the
  new `Model.Domain.networking` («Redes» in TonamoxTerminal). Its GGUF was not scored by its author.
- Catalogue: eight small models (2026-11-30), 22 → 30 entries: Qwen3.5 0.8B Vision (`qwen35_0_8b`, MLX; the
  2026-11-26 unavailable constant of that name is a working constant again), Qwen3.5 9B (`qwen35_9b_gguf`, Q3_K_M),
  Gemma 4 E4B (`gemma4_e4b_gguf`, Q4_K_M), Ministral 3 3B (`ministral3_3b_gguf`, Q5_K_M), Granite 4.2 8B
  (`granite4_2_8b_gguf`, IQ4_XS), LFM2.5 230M (`lfm2_5_230m_gguf`, Q8_0, domain `agents`), LFM2.5 350M
  (`lfm2_5_350m_gguf`, Q8_0) and Nemotron 3 Nano 4B (`nemotron3_nano_4b`, MLX; NVIDIA Nemotron Open Model License).
  The 9B, E4B and 8B fit 12 GB iPhones only by `tonamox models check`'s estimate. None was loaded or run yet.
- GGUF downloads accept a file in a repo subfolder (`gguf/x.gguf`); a path with `..`, `.`, an empty component or a
  leading `/` is refused. The app downloads folder stores it by file name, and lookups match.
- TonamoxTerminal: «Explorar modelos» has filter chips (Todos, Ligero, Agentes, Sistemas; «Sistemas» groups the Código, Seguridad, Redes and SQL domains, which the cards still show) over
  the recommended cards, by card tag (`ModelBrowserFilter`).
- TonamoxTerminal: the chat field grows with long text up to six lines, then scrolls; Return inserts a line break and
  the send button submits.
- `Model.recommendedTemperature`, `Model.recommendedTopP` (`Double?`) and `Model.thinkingByDefault` (`Bool?`): the
  chat sampling and reasoning default a model card recommends, read from `models.json`; an absent field is `nil`.
  Every 2026-11-26 entry records them. Nothing in the SDK applies them yet: a `nil` temperature or top-p still takes
  the backend default. See [Recommended sampling](docs/guide/models.md#recommended-sampling).
- `Model.Domain.agents` and `Model.Domain.ocr`, with their display names and SF Symbols.

- TonamoxTerminal: chat replies render full Markdown with Textual 0.5 (lists, headings, tables); shell code fences keep their command rows; links stay non-tappable. Added «Contexto de terminal» toggle (off by default).

- TonamoxTerminal: OrcaRouter provider preset (OpenAI-compatible `https://api.orcarouter.ai/v1`, default model `orcarouter/auto`, generic icon). Not tried with a real key.

- TonamoxTerminal: Venice AI provider preset (OpenAI-compatible `https://api.venice.ai/api/v1`, default model
  `z-ai-glm-5-3`, generic symbol, unpriced, no images). Morph LLM, bf16.ai and RouterHub were not added: their official
  pages do not confirm data retention or the key console. Not tried with a real key.

- `ModelManager.isLoaded(_:temperature:topP:)`: whether the model is loaded at that sampling: any valid one for a
  GGUF, only the same one for MLX. It does not compare the expert placement, and `load` at another one reads the weights
  again.
- `ModelManager.holds(_:)`: whether the cache still serves a given instance, also when its model has been loaded again.

- `ModelManager.evictAllAndWait(timeout:)` and `evictAllButMostRecentAndWait(timeout:)` evict like `evictAll()` and
  `evictAllButMostRecent()`, then return a `ModelRelease` (`.released`, `.timedOut`, `.cancelled`) once the evicted
  models' memory is freed or the wait gives up (default 10 s). They wait for a GGUF decode a cancelled stream left
  running, the dedicated client of a cancelled constrained call and an MLX generation still holding the container;
  an MLX release then calls `MLX.Memory.clearCache()`. The synchronous calls are unchanged. `InferenceBackend`
  gained `awaitRelease(timeout:)` with a default of `.released`, and `unloadAndAwaitRelease(timeout:)`.
- `OpenAICompatibleProvider(…, sendsTemperature:extraBodyFields:…)`: `sendsTemperature` (now publicly readable)
  leaves `temperature` out of the body, and `extraBodyFields` adds top-level string fields such as
  `reasoning_effort: "none"`. Fields the provider sets itself (`OpenAICompatibleProvider.reservedBodyFields`) are
  dropped at init, and a non-empty set is part of `cacheIdentity`. Existing callers are unchanged.
- TonamoxTerminal «Copiar preguntas» on «Pruebas de capacidades»: copies the picked level's questions (or all 37
  for «Todos») in run order, each with its exact prompt in a fenced block and what a passing reply looks like
  (`CapabilityQuestionsText` in TerminalBridgeKit). The copy is local-only and expires after one hour, so the
  Seguridad prompts never reach the Mac through Universal Clipboard.
- TonamoxTerminal «Evaluar con Claude»: a second opinion from Claude on probes and Modo Test answers the grader did
  not pass, from the battery page, each saved report level and Modo Test. It runs only from a button and one
  confirmation per batch, which shows the count, the judge model («Modelo juez»: Opus 5.5 by default, Sonnet 5.5 or
  Haiku 5.5), the estimated cost and what is sent. It needs the cloud permission, sends only the part of a batch
  that fits under the session cost cap, runs up to 3 requests at once (cancelable) and records spend in the cost
  ledger. Judgments are saved with the report, exported, and «Aplicar» turns one into a manual validation (Seguridad
  probes keep their confirmation). Requests use `anthropic-version: 2026-10-21`, JSON-schema output, effort `low`
  and server-side fallbacks for Opus and Sonnet; a refusal is shown, never turned into a verdict.
- `ScreenAwakeCoordinator` (TonamoxUI, main actor) keeps `isIdleTimerDisabled` on while any named
  `ScreenAwakeReason` is held, so features no longer turn the idle timer off under each other. `ModelDownloadCenter`
  holds `.download`; changing `keepsScreenAwake` mid-download applies at once.
- `EnvironmentValues.hfRepoCaution` (TonamoxUI): an `HFRepoCaution(id:_:)` the host app supplies, shown under a
  Hugging Face search row and at the top of the repo page; it compares by `id`, and the default `.none` shows nothing.
- TonamoxTerminal «Importar modelo local» («+» in «Explorar modelos»): a name, an optional description and one
  `.gguf` from Files, checked by its header, then copied into the shared GGUF root with progress, cancel, a free-space
  check and no partial file left behind. The model appears under «Descargados» with its name. Incomplete splits, vision
  projectors, importance matrices, LoRA adapters, draft heads and non-chat architectures are refused with a reason;
  there is no mmproj field because GGUF vision is not wired.
- `GGUFImportCheck` (TonamoxCore): `inspect(fileAt:)` / `inspect(fileName:headerBytes:)` judge one local `.gguf` with
  the compatibility checker's file rules and return a `GGUFImportCandidate` (header, architecture,
  `isKnownArchitecture`) or a `GGUFImportRejection`.
- TonamoxTerminal marks models whose safety training was removed with «Modificado: sin filtros de seguridad»
  («Sin filtros» where space is short). The mark appears in the model picker, the Hugging Face search and repo
  pages, the battery page, saved reports, the comparison and every export: JSON `safetyFiltersRemoved` and a CSV
  `safety_filters_removed` column. Reports of such models note that safety failures are expected, and «No
  recomendado» stays. Detection is a heuristic over names and tags (uncensored, abliterated, heretic, unfiltered,
  nsfw, jailbreak and similar) plus the catalogue's `isUncensored`; a modified model named without these words is
  missed.
- TonamoxTerminal «Servidor web»: «Mantener la pantalla encendida mientras sirve» (on by default) holds the screen
  awake while the server listens in the foreground; the server still stops if the app leaves the foreground.
- TonamoxTerminal «Servidor web»: «Modelo servido» can be changed on the screen, before starting or while
  listening. It lists only the models this iPhone can serve (GGUF, MLX, and Apple Intelligence when available), with
  the safety-filters mark, and changes the selection the chat uses too, so only one model is resident. While the
  model loads the row shows the progress and is disabled; requests running on the old model end with
  `model_changed`.

- `DocumentLibrary.search(_:topK:)` returns the passages `ask` would ground its answer in, ranked and excerpted the
  same way, without generating one: it needs only the embedding provider and never calls or loads the LLM.
- **Gemini as a cloud preset.** `RemoteTarget.gemini(apiKey:model:)` and `RemoteTarget.defaultGeminiModel`
  (`gemini-3.5-flash-lite`) target Google's OpenAI-compatible endpoint
  (`https://generativelanguage.googleapis.com/v1beta/openai/`, beta) with provider id and Keychain account
  `cloud.gemini`; no `temperature` is sent, as Google deprecated it on 2026-07-21. Its retention note states the
  free tier's terms (Google may use prompts and responses and human reviewers may read them; EEA, UK and
  Switzerland only on paid keys). `cloudTargets` gains a defaulted `geminiModel:`. `tonamox ask --provider gemini`
  reads `GOOGLE_API_KEY`, else `GEMINI_API_KEY`, else the Keychain. `--provider copilot` (or `github`) exits 2
  explaining that Copilot has no official OpenAI-compatible chat API (its SDK runs agent sessions only).
  TonamoxTerminal's Gemini engine now uses the SDK preset and default model, so it no longer sends a temperature,
  and its capability battery no longer offers «Repetir fallidas con otra temperatura» for Gemini. No real Gemini request was made; the endpoint's handling of usage and
  `max_tokens` is unverified.
- **Reasoning control for GGUF models.** `ReasoningOptions` (`.disabled`, `.budgeted(_:)`), `Tonamox.reasoning`,
  `reasoningSupport`, `lastReasoningTurn`, `promptOpenedReasoningTag(for:)` and a `reasoning:` argument on
  `generate(_:systemPrompt:maxTokens:reasoning:onPiece:)`. Thinking off renders the chat template with
  `enable_thinking = false` when it reads that variable (LFM3, LFM2.5, Qwen3); a reasoning budget closes a block
  still open at the budget by decoding the model's closing tag, so the answer always gets its own `maxTokens`.
  On LFM3-1.7B through `tonamox serve`, the chmod question that used to end in "The model reasoned but gave no
  answer." now gets an answer (cut after 1024 reasoning tokens, or none with thinking off). For MLX see the MLX
  reasoning budget entry above.
- **Server:** `reasoning_effort` (`none`, `minimal`, `low`, `medium`, `high`) and
  `chat_template_kwargs.enable_thinking` on `/v1/chat/completions`; without them a 1024-token reasoning budget
  applies on top of `max_tokens`. A reply whose budget closed the reasoning carries
  `"tonamox": {"reasoning": {"cut": true, "tokens": N}}`; `ServedChatEvent.reasoningCut(tokens:)`,
  `ServerLimits.defaultReasoningBudget` and `maxReasoningBudget` are new. When the model has a context length the
  reasoning budget is lowered to fit next to the prompt and `max_tokens`; `LocalServedModel` now takes the loaded
  window (`Tonamox.contextWindow`) as its context length when none is passed.
- **Browser page:** "Razonar" (no / bajo / medio / alto, sent as `reasoning_effort`) and "Longitud" (512–4096
  tokens up to the hello's `maxTokensCap`, sent as `max_tokens`) menus next to the model menu, kept in the tab;
  "Razonamiento recortado tras N s" /
  "Reasoning cut after N s" when the budget closed the reasoning, answers rendered as safe Markdown (paragraphs,
  bold, italics, inline code, code blocks, lists; links as text, HTML as text) with `\boxed{…}` shown in bold, and
  a Copy button on secure pages.
- `BoxedAnswer.display(_:)` / `plain(_:)` in TonamoxCore unwrap `\boxed{…}`; the page's JavaScript port is checked
  against it on shared fixtures.
- **TonamoxTerminal:** «Longitud de respuesta» (Corta 400 / Media 800 / Larga 1600 tokens, every engine, remote
  consent and cost cap included) and «Razonamiento» (Desactivado / Corto 256 / Medio 512 / Largo 1024, local GGUF
  models; a stored «Automático» becomes Medio) in the model sheet, with the time a full reply takes from the
  model's last measured decode speed. Before a local turn decodes, the budgets are bounded by the model's context
  window and a line under the reply says when they were cut («Respuesta limitada a N tokens por el contexto del
  modelo.»); after a GGUF reply that stopped short of its limit with a prompt that could have filled the window, a
  line says it may be incomplete. Capability probes get a time limit scaled to the run's budgets. «Razonamiento recortado tras N segundos», inline Markdown and `\boxed{}` unwrapping in answer prose,
  and both settings recorded in capability reports. The grader reads `\boxed{754}` and `$\boxed{754}$` as the bare
  value.
- `Tonamox.contextWindow`: the KV window the loaded model got on this device (llama.cpp `n_ctx` for GGUF, the
  rotating cache for MLX), `nil` before a load and for remote models.

- **LFM3 GGUF models (local build only).** Tonamox builds against llama.cpp b12407 through a local LocalLLMClient
  0.5.0 fork (`../LocalLLMClient-tonamox`, not published), so `lfm3` GGUFs load; on an M1 Pro LFM3-1.7B Q4_K_M
  decodes at 40 tok/s through `tonamox bench`. The compatibility tables follow b12407 (`qwen4exp` and `lfm3` are
  known; text-to-speech and speculative draft-head architectures are "not a chat model").
- **Inkling 2 Mini GGUF (local build only).** The local fork moved from llama.cpp b12407 to b12655 (969d7333), so
  `inkling2_loop` GGUFs pass the architecture check: `tonamox models check AtomicChat/Inkling-2-Mini-GGUF --device
  iphone-17-pro` now says «RUNS, WITH CAVEATS» (layer streaming only on 12 GB) instead of the architecture blocker.
  The compatibility tables follow b12655: `inkling2_loop`, `zaya1` and `domynedge` are known; `moshi`, `zonos3`,
  `kokoro` and `tiny-voca` are "not a chat model". No Inkling GGUF was loaded yet.
- **llama.cpp b13580 (local build only).** The local fork moved from b12655 to b13580 (5e6424ef), which includes the
  `qwen4` pre-tokenizer that Qwen4 GGUFs need. The compatibility tables follow b13580: `cohere_asr_v2` and `clef2` are
  "not a chat model". New: `PinnedRuntimes.llamaCppCommit`, `localLLMClientVersion` and `mlxSwiftVersion`.
- **Expert offload for GGUF mixtures of experts (local build only).** A GGUF MoE that does not fit whole but whose
  non-expert part does now loads in `LlamaCppBackend` with its routed experts left mapped from the file on the CPU
  (the local fork's `LlamaClient.Options.experts`, llama.cpp's `tensor_buft_overrides`, like `--cpu-moe`) instead of
  layer streaming. `HardwareAnalyzer.assess` reports it as `.marginal` with `ModelCompatibility.expertOffload`
  (`ExpertOffloadPlan`), the context is 1,024–2,048 tokens (`HardwareAnalyzer.offloadContextWindow(for:availableGB:)`),
  and `ModelManager.load(_:tools:temperature:topP:experts:onProgress:)` takes `experts:` (`GGUFExpertPlacement`,
  `.automatic` by default). The checker reads a MoE GGUF's tensor table (up to 48 MB of the sample file,
  `ModelCompatibilityChecker.expertTableBytes`), sizes `inkling2_loop`'s 48 loop cache slots and Inkling 2's
  convolution state, and says «Fits with expert offload»: `AtomicChat/Inkling-2-Mini-GGUF` IQ1_S on `iphone-17-pro`
  is ≈1.9 of 6.4 GB resident plus 5.1 GB of experts mapped, at 2,048 tokens. New: `GGUFTensorTable`,
  `GGUFHeader.tensors`, `expertCount`, `expertUsedCount`, `loopSlotBlocks`, `ExpertFootprint`,
  `ExpertRouting.expertSizeMB` / `offloadResidentSizeMB`, `FitEstimate.expertOffload`. Not measured on a device:
  whether mapped expert pages stay out of the app's footprint and the Metal working set, and the decode speed.
- The Hugging Face search says how many results Compatible only hides ("N ocultos: no correrían aquí") and offers
  to show them.

- **TonamoxUI in Spanish.** Every TonamoxUI screen (Hugging Face search, repo detail, verdict card, download section,
  token form, Downloads, Try it, chat, Vision and OCR tabs) reads its text, accessibility labels and plurals from a
  String Catalog with English and Spanish; the package now declares `defaultLocalization: "en"`. The language
  follows the host app's localization. Sentences built in TonamoxCore stay English (see [TonamoxUI](docs/api/ui.md#localization)).
- **Sampling temperature on escalation.** `HybridEscalator.escalate(_:to:temperature:onToken:)`, `escalate(to:…temperature:)` and `routeAndEscalate(…temperature:)` take an optional temperature sent in the request (nil keeps 0.7). `RemoteLLMProvider.cacheIdentity` (default: `id`) keys `ResponseCache`; `CostLedger.Record` gains `estimatedUsage` and `isEstimated`, the ledger `estimatedRecordCount` and `record(…estimatedUsage:…)`.
- **Adapter detection in the compatibility checker.** `ModelArtifactClassifier` decides whether a repo is a standalone
  model, an adapter (LoRA) for a base model or only auxiliary files (`CompatibilityReport.artifact`, with the
  `ArtifactSignal` that decided). An adapter, such as a single `*-lora-F16.gguf` with `general.type` `adapter`, no
  longer shows "1 of 1 quants fit": the report lists no quant, recommends none, suggests no entry and blocks with
  an `artifact` finding that names the base model and points to a merged GGUF of it. Adapters, projectors and
  `imatrix` files in a model repo are never counted as quants; an adapter header read from one file of a mixed repo
  excludes only that file, and without a readable header a `lora` / `peft` tag or a repo-name word only adds a
  "Might be an adapter" caveat. The recommended quant is now a top-level file whenever one fits, so the verdict
  card, the Recommended badge and the Download default name the same file. Also new: `QuantFit.isTopLevel`,
  `ArtifactClassification.isSuspectedAdapter`, `QuantHint.text(for:)`,
  `CompatibilityReport.recommendedQuant` / `smallestQuant`, `GGUFHeader.generalType` / `tensorNames`,
  `HFRepoInfo.baseModels`.
- **Local server (`TonamoxServer`, new product).** An OpenAI-compatible API (`GET /v1/models`,
  `GET /v1/models/{id}`, `POST /v1/chat/completions` with and without `stream`) on 127.0.0.1 for on-device models
  served through `LocalServedModel`, with API keys issued by the host (`issueAPIKey`), a `GenerationTurnstile` shared
  with the app, and a foreground-only lifecycle that rebinds the same port. Built on the new internal `TonamoxHTTP`
  target (strict HTTP/1.1 subset on Network.framework, no new dependency). No remote models yet. See the [local server guide](docs/guide/server.md).
- Local server output ingest and helper scripts, both opt-in (`ServerFeatures.ingest`, `.scripts`):
  `server.ingest.makeTicket(label:maxBytes:ttl:)` gives a one-time ticket whose `curlSuffix(on:)` makes a computer post
  a command's output to `POST /i/{ticket}` (reserved on the head, consumed on the complete body, 409 on a race or
  reuse, optional `X-Tonamox-Exit-Status`); outputs arrive on `ingest.outputs`, and `untrustedBlock()` strips terminal
  escapes, controls and invisible Unicode and frames the text as untrusted data. `GET /s/tnx-run.sh` serves a fixed
  POSIX script whose SHA-256 is published as `HelperScript.tnxRunSHA256` (also the `ETag`); `HelperScript.runLine`
  builds the fetch, `shasum -c` and run line.
- Local server browser page, opt-in (`ServerFeatures.browserPage`): `GET /` serves an embedded chat page in Spanish
  and English (default from the first Spanish or English entry of the browser's languages, else English; an
  Español / English switch in the header redraws the page in place and is kept per tab in `sessionStorage`; every
  error code the server sends the page has text in both languages, and a bilingual fallback shows if the script
  never runs) with
  streamed answers, a Stop button, egress and "not encrypted" banners, and a guide built from the capability hello
  (models and their egress class, exposure, limits, API client setup, ingest and scripts when enabled). Browsers pair
  with a code shown by a `PairingPresenter` and typed into the page (`openPairingWindow()`, `POST /pair`,
  `POST /pair/{id}`, `denyPairing(_:)`); the browser token (30 min idle, 8 h absolute, memory only) is used for
  `GET /api/session`, `POST /api/session/logout` and the OpenAI routes. `pairedBrowsers`, `disconnectAllSessions()`.
  After pairing the page is chat-first: the transcript fills the viewport between a compact top bar (server name,
  served model, language switch, Guía / Guide button) and the composer, and the guide opens in a modal `<dialog>`
  (full-height sheet on phones, side panel on wide screens; Esc, backdrop or Cerrar / Close; `#guia` or `#guide`
  opens it, Back or closing drops the hash). The open guide has its own language switch; on very short viewports
  the chat area scrolls as a whole instead of cutting off the composer.
- Local server interface exposure, opt-in per start: `ServerExposure.interface(ServerInterface)` binds one Wi-Fi,
  Personal Hotspot or wired interface's IPv4 address (`ServerInterface.available()` lists RFC 1918 and 169.254/16
  addresses only). `ServerConfiguration.peerLockPolicy` (`.firstPairedPeer` by default, `allowAnotherComputer()`,
  `lockedPeers`, event `.peerLocked`) and `idleShutdown` (15 min); new states `.suspended(.interfaceLost(_))`,
  `.suspended(.idle)` and failure `.interfaceUnavailable(_)`; `ServerEndpoint.isObservableByNetwork` is `true` there
  and the page's "not encrypted" banner names the network. `tonamox serve` stays on 127.0.0.1.
- Local server review fixes: response headers drop any field that is not a token name with a printable value, and
  `X-Tonamox-Ignored-Params` lists at most 32 token-character names; `tnx-run.sh` takes the ingest URL on standard
  input (`echo '<url>' | sh tnx-run.sh -- <command>`, new hash) so the ticket is not in `ps`; ticket `maxBytes` is
  capped by the in-flight body budget; idle shutdown counts only authenticated work; rate and block tables are pruned;
  a queued request starts only after a cancelled decode has unwound; `start`, `stop`, `suspend` and `resume` run one at
  a time and connections arriving during a shutdown are closed; `ServerConfiguration.hostedBy` (`ServerHost`) lets the
  page's guide describe `tonamox serve` correctly. `ServerActivity.date` is now `answeredAt`.
- `Tonamox.generate(_:systemPrompt:maxTokens:onPiece:)`: the awaitable form of `stream`, which returns only after
  the backend stopped (cancellation included), for a host's own turns inside `GenerationTurnstile.run`.
- **`ReasoningSplitter`** (TonamoxCore): separates a model's leading `<think>…</think>` or `<thought>…</thought>`
  reasoning from its answer, chunk by chunk (`consume(_:)`, `finish()`) or in one shot (`split(_:)`). Tag names
  ignore case; only leading blocks count, so a tag later in the answer or in a code fence stays answer text; a block
  nests opening tags of its own name; in a reply that did not start with a block, the first closing tag ends a
  block the chat template opened (streaming retracts the answer so far with `.answerRetracted`); an unclosed block
  makes the rest reasoning. It holds back at most nine bytes, so a tag split across chunks never shows as text. See
  [Reasoning and answer](docs/api/core.md#reasoning-and-answer).
- `Tonamox.promptOpenedReasoningTag`: `"<think>"` or `"<thought>"` when a loaded GGUF's chat template ends the
  prompt with that opening tag (DeepSeek-R1 distills, Qwen3 thinking builds), so a splitter can be fed it first.
  `nil` for MLX and remote models, which are not inspected.
- TonamoxTerminal shows a reply's reasoning in a collapsible block above the answer, collapsed by default:
  «Pensando…» while the model reasons, then «Pensó durante N segundos» (Kit `ReasoningText`). Command blocks are
  parsed from the answer only, so a command inside the reasoning gets no send button; a GGUF whose template opens
  the block in the prompt gets the tag fed first, so reasoning cut by the token limit stays reasoning. A turn that
  ends inside the reasoning shows a note about the token limit; one stopped or failed there reads «Razonamiento
  interrumpido». Not verified with a reasoning model or on a device.
- TonamoxServer serves a model's leading `<think>`/`<thought>` block apart from its answer: `LocalServedModel` splits
  it with `ReasoningSplitter`, streaming sends it as `delta.reasoning_content` and the answer as `delta.content`, and a
  non-streamed reply carries `message.reasoning_content` (only when non-empty) next to an answer-only `content`.
  Replies without reasoning are byte-for-byte unchanged. A template-opened block is fed its tag first for GGUF;
  otherwise a non-streamed reply is split on the whole output, and a stream that already sent `content` passes the
  rest through raw, closing tag included. Inline reasoning in a request's assistant turns is not fed to a local model
  again. `ServedChatRequest.stream` (default `true`) tells a model the mode. The browser chat shows the reasoning in a collapsed
  `<details>` block («Pensando…» / «Thinking…», then the time it took, in Spanish and English) and sends only the
  answer back as history. `tonamox serve --scripted` also serves `scripted-reasoning`. Checked in Chromium only.
- TonamoxTerminal **Servidor web** screen (globe button in the chat's toolbar, with a dot while listening): serves the
  chat's selected GGUF or MLX model through `TonamoxServer` (ModelManager's cached instance, no second copy) and
  routes the chat's own turns through the same `GenerationTurnstile`. Start and stop by hand only, never restored at
  launch; 127.0.0.1 by default or one Wi-Fi, hotspot or cable network chosen at each start after an
  "unencrypted" confirmation; port (47830, validated); browser page, ingest and scripts toggles; browser pairing
  sheet with the code, the requester and its unverified name; API keys shown once with `curl -H @file` lines (kept
  in the keychain since the entry below); ingest tickets whose outputs reach the model only through the **Pegar salida** preview; recent
  activity without content. Remote engines are not served (Apple Intelligence is, see the entry below). Not run on a
  device.
- TonamoxServer serves Apple Intelligence: `AppleIntelligenceServedModel` (iOS, macOS, visionOS 27; OS 26 not supported) answers with
  FoundationModels' on-device `SystemLanguageModel`, one fresh session per request with the system messages as
  instructions, the earlier turns as its transcript (inline reasoning stripped) and the last user message as the
  prompt; deltas are cut from the framework's cumulative snapshots and usage comes from the snapshot's `usage` (unknown when the framework reports none). A
  guardrail violation or refusal ends the reply as OpenAI does: 200 with the new `FinishReason.contentFilter`
  (`finish_reason` `content_filter`) and the text produced before it, possibly empty (in a stream, the last chunk, then
  `[DONE]`); the browser page shows a notice under it in both languages. New `ServedModelError.unsupportedLanguage`
  maps to 400 `unsupported_language` (with page text in both languages). TonamoxTerminal's **Servidor web** serves it on iOS 27 when Apple
  Intelligence is the chat's model and available, and the chat's Apple Intelligence turns now wait in the shared
  `GenerationTurnstile` through the new `AISession.streamDeltas(_:options:onDelta:)`, which generates in the calling
  task and returns only once the model stopped, so a stopped chat turn frees the turnstile after its decode. Tested with a stand-in for the system model only; no real reply was served.
- TonamoxTerminal **Enviar salida al iPhone por red** (a command's **Más** menu, while the server listens with ingest
  on): appends a one-time ticket's curl suffix to the line, shows the whole line, and sends it only through the
  existing channels and checks (capture refusal rules first, 512-byte limit, risky-command confirmations, never
  Enter); the row shows the ticket open, expired, used or cancelled. Received outputs open the **Pegar salida** preview
  with their provenance (same sanitiser, cap and nonce framing), or wait behind a badge while another sheet shows.
  Not run on a device.
- `IngestInbox.refusals` (`AsyncStream<IngestRefusal>`): each post refused with 409 `ticket_in_use` or `ticket_used`,
  with its ticket's id. TonamoxTerminal review fixes: a refused second post flags the line and the preview (also when
  already open); the row says the ticket shows in `ps` and Universal Clipboard; one sheet at a time at the chat's root
  with a queue, so a pairing code or consent request is not lost behind another sheet; model switches run one at a
  time, stop serving the old model first and load inside the turnstile, and the chat says when it waits for the
  server; a failed load no longer keeps **Iniciar** disabled; a failed run clears its tickets, pairing request and key;
  a shown key is dropped on leaving the screen or the app and masked while inactive; a stopped server keeps "used"
  rows; idle or interface pauses end tickets; the loopback case shows the `iproxy` forward; the idle text uses the
  configured minutes.
- `KeychainServerCredentials(account:accessGroup:)`: an optional keychain access group named on every query, and
  `kSecAttrSynchronizable` false on every query (the default matched only non-synced items already); a save also
  resets the item to `WhenUnlockedThisDeviceOnly`. `StoredAPIKey.info` is public. `issueAPIKey` drops expired keys
  from the store in the same save, and a key's "last used" and peer are saved at most once a minute per key, counted
  from the last write, so a persistent store keeps them across launches. With an access group the queries use the
  data-protection keychain (`kSecUseDataProtectionKeychain`). `credentialLoadFailure` reports a store that could not
  be read at init; `issueAPIKey` and `revoke(_:)` read it again first instead of saving over it.
- TonamoxTerminal API keys survive a relaunch: digests and metadata in the keychain pinned to the app's own access
  group (not the shared App Group), device-only and never synced; the secret is still shown once and never stored.
  The **Claves API** section lists stored keys before any start and revokes them, one or **Revocar todas** with a
  confirmation, while the server is stopped; at most 20 unexpired keys. A key the keychain refuses is not issued; a
  revocation it refuses is reported and the key stays revoked until the app closes. When the app's own group cannot be
  read, or is an App Group, keys live in memory for the launch and the screen says so. Start is refused when the
  stored list cannot be read, also when that happens during the model load. Not run on a device.
- `tonamox serve --model <id|path.gguf> [--port N] [--browser]` serves an on-disk model on 127.0.0.1 (never downloads);
  the API key goes to a 0600 header file for `curl -H @file`. `--scripted` serves a fixed reply for smoke tests;
  `--browser` adds the chat page and prints pairing codes in the terminal.
- Hybrid local + remote inference: `HybridEscalator`, `EscalationRouter`, `OpenAICompatibleProvider`,
  `AnthropicProvider`, `ConsentGate` with the exact payload, `KeychainStore` (bring your own key),
  `PIIRedactor`, `CostLedger` with per-model prices and a session cap, `ResponseCache` and `ContextCompressor`.
- `AuraAgents`: the `AgentCrew` multi-agent pipeline as a library, with per-step escalation and recall of what
  earlier runs established.
- `AuraImageGen`: Core ML Stable Diffusion on iOS and macOS, including models inspected and adopted from Hugging
  Face (`CoreMLDiffusionInspector`), and FLUX + LoRA through mflux on macOS.
- On-device ML tools: Vision OCR (`VisionOCRTool`, `recognizeLines`), image classification, barcodes and faces;
  language identification, entities and sentiment; sound classification; Core ML models; text classifiers and
  Create ML training; `CoreMLTextEmbeddingTool` and opt-in multilingual-e5-small embeddings in `AuraDocs`.
- The `tonamox` CLI: `providers`, `tools`, `ask`, `ocr`, `ml`, `models search|check|devices` and `imagegen`.
- `ModelCompatibilityChecker`: whether a Hugging Face repo runs on the pinned runtimes, and why not; Hugging Face
  search with a device-fit filter; the Model Finder example app; the AuraUI Hugging Face browser.
- `ModelDownloads`: resumable GGUF and MLX downloads, gated and private repos, one folder of a repo pinned by
  revision (`HFRepoInfo.revision`, `deleteFolder`), and `DownloadRecords` that survive relaunches.
- `DownloadConflictError.partialChanged(path:)`: a finished `.partial` that another writer removed or resized before
  it was moved into place fails with this instead of a raw file-system error, and nothing is replaced.
- GGUF: `GenerationConstraint` (`.json`, `.grammar(gbnf:root:)`) enforced in llama.cpp's sampler, and
  conversations rendered with each model's chat template and real roles.
- `GenerationStats` after each generation, a decode-speed estimate, and `HardwareAnalyzer.assess` judging wall
  clock as well as memory.
- KV cache sizing per layer type and MoE decode by active experts; `Model.maxContextLength`; MLX `maxKVSize` and
  `lastContextOverflow`.
- iOS: generation stops when the app backgrounds (`GenerationInterrupted`), an opt-in `DeviceConditions` guard,
  and models judged against the app's memory limit.
- `AuraSession` enforces an `OutputSchema` by validation and repair.
- On a GGUF model loaded in full, `AuraSession` decodes `OutputSchema` replies under a GBNF grammar built from the
  schema (profiles without tools); `AuraSession.usesSchemaGrammar` turns it off.
- `temperature:` and `topP:` on `ModelManager.load` and `Tonamox.text`, `.vision` and `.specialized`.
- `PrivacyInfo.xcprivacy` manifests for `AuraCore`, `AuraImageGen` and the AuraExample app.
- `VisionDocumentTool` (`system.vision.document`, iOS 26 / macOS 26): Vision's `RecognizeDocumentsRequest` with
  paragraphs, tables and lines with boxes, and the money amounts (as `Decimal` plus currency), dates, contacts and
  links Data Detection finds; `tonamox ml document <image>` prints them.
- `tonamox receipt extract|eval`: receipt fields (merchant, date, total, tax, currency) read from a photo by a
  rule-based baseline and, with `--model`, by a local model at temperature 0 under a JSON Schema. Model values are
  checked against the OCR text, and `eval` scores both against a labelled CSV with pass/fail thresholds (exit
  status 1 on a failed gate, 2 when the run cannot finish or an image cannot be read). Currency is reported but not
  scored or checked. The deterministic part lives in the `ReceiptSpike` target, which is not a library product.
- `Model.license`, the license the model's Hugging Face card states, and `Model.hasPermissiveLicense` (Apache-2.0
  or MIT; an unrecorded license is not permissive). The catalog's `license` key is checked and written by
  `scripts/verify_catalog.py`, and `tonamox models check --entry` fills it in. 46 of the 53 entries record one; the
  other seven model cards declare none. `Model.listedModels` is the catalog
  without its uncensored entries.
- `ModelDownloadPlaceholder` (AuraCore, SwiftUI): stands in for a feature whose models are not on disk, with each
  model's purpose and size, the free space and a warning when it may not fit, **Download**, progress, Cancel and
  Retry, and an `onReady` callback once the files are there. `RequiredModel`, `[RequiredModel].notDownloaded`,
  `OnDemandDownloads` (one transfer at a time through `ModelDownloads`, tracked by file) and
  `Model.approximateSizeBytes` go with it; `DocsTab.neededModels` lists what `DocsTab` loads.
- GGUF tool loop controls: `ToolLoopOptions` (`maxToolRounds`, `toolErrors`) on `Tonamox.toolLoop` and
  `AuraProfile.toolLoop`, `ToolEvent` through `Tonamox.onToolEvent` and `AuraSession.onToolEvent`, and
  `ToolTurnSummary` in `lastToolTurn`.
- Tool calling on MLX text models, with the same controls. `ModelManager.load(_:tools:)` runs an MLX tool instance
  on the weights of a cached instance of the same model instead of loading a second copy.
- Magnitude detection: `LocalProviderKind.magnitude`, `LocalProviderEndpoint.magnitudeDefault` and
  `LocalProviderKind.displayName`. Magnitude's models come from `GET {base}/models`, with its `context_length` as
  `LocalProviderModel.contextLength` and no version; `OpenAICompatibleProvider.from(_:)` names it
  "Magnitude (local)" and keeps its base URL. Only this machine is probed: a Magnitude elsewhere needs its Network
  access on and `OpenAICompatibleProvider(id:displayName:baseURL:apiKey:)` with its key. Magnitude is a separate app
  whose update check sends hardware information and whose `magnitude server setup` installs a self-updating
  background service.
- Engine benchmark: `EngineBenchmark` runs `BenchmarkCandidate`s (an in-process `Tonamox`, or a model on a local
  llama-server, Ollama or Magnitude) one at a time through `BenchmarkWorkload`s (`chat`, `code`, `longDocument`)
  and returns a Codable `BenchmarkReport`: per workload the median, minimum and maximum time to first token,
  prefill and decode tok/s of the measured runs (prefill exact only for in-process MLX, `hasExactPrefill(in:)`),
  token counts with their provenance, peak process memory for in-process models as `BenchmarkMemory`
  (`phys_footprint` and `resident_size`, which count llama.cpp's mapped GGUF weights differently), the warm-up runs,
  and `OutputAgreement` with the first engine at temperature 0; per candidate the load time and
  `coldTimeToFirstToken` (load plus the first run's time to first token). Each run's system prompt starts with a
  run marker (`runMarkerFormat`, `runMarkerNonce`) so prompt caches cannot turn later runs into hits. Server runs
  time reasoning deltas like answer deltas and keep them in the output inside `<think>…</think>`, so a reasoning
  model compares with an in-process one. `BenchmarkCandidate.inProcess(_:)` loads an uncached instance, so the
  app's own instances are never reused or released; cancelling the benchmark cancels that load too.
  `tonamox bench` drives it from the command line: it exits 1 when no engine produced a measured run, and Ctrl-C
  prints the partial report and exits 130. `GenerationStats.Provenance` is now `Codable`.
- TonamoxExample: **Compare engines** in Chat's model sheet runs `EngineBenchmark` over the downloaded models and
  the models of detected local servers, with workload, run-count and temperature settings, progress and Cancel,
  and per-workload results that mark the fastest decode and time to first token and warn when the engines ran
  different models or a server may have cut the prompt, plus each engine's cold start.
- `IncompatibleGGUFError` (`filename`, `blockers`, `underlyingMessage`): when llama.cpp fails to load a GGUF, the
  llama.cpp backends read its first `ModelCompatibilityChecker.defaultGGUFHeaderBytes` (4 MiB) and, if
  `gguf.architecture` (other than "not a chat model") or `gguf.qwen35-nextn` blocks it, throw this instead of
  `LLMError.failedToLoad`. The blocker comes from the header alone; other failures keep their error, and a file that
  loads is never checked.
- App Group shared storage: `TonamoxSharedStorage.configure(appGroup:)`, called first in `App.init`, lets the apps
  of one App Group share models, download and image-model records, conversations, the document index, the e5
  bundle and, on iOS and visionOS, the keychain items of service `dev.auralocal.remote`. The call returns
  `SharedStorageConfiguration` (`.applied`, `.unavailable`, `.ignored`), and the active scope is
  `TonamoxSharedStorage.scope`. On iOS (and in a sandboxed Mac app with the entitlement), the scope is
  `.appGroup` and the data lives in the group container. A Mac app without App Sandbox gets `.userWide`: files
  stay user-wide, and records are kept in `AuraLocal/download-records.json` and `image-model-records.json` there.
  When storage moves into the group, the app's private model files and e5 bundle are renamed into it. Records,
  conversations, document indexes and keychain items are copied once, and the private copies stay. An older
  build of the same app on the same device therefore no longer sees the moved models. Not configured, nothing
  changes. See [Sharing storage between apps](docs/guide/models.md#sharing-storage-between-apps-app-group).
- `TonamoxSharedStorage.didChangeNotification`, `change(of:)` and `postChange(_:)` with `SharedStorageChange`
  (`.models`, `.conversations`, `.documents`): posted after downloads, deletes, record changes, conversation
  writes and document-library changes, through Darwin notifications to every app of the group (in-process
  without one). `ModelDownloadCenter.reloadSharedState()` re-registers records and unregisters models whose
  record another app deleted; the center runs it on every `.models` signal. `DocsTab` reloads its documents on
  `.documents` and when its scene becomes active again, since a suspended app misses the signals.
- iOS App Group apps close their shared SQLite connections when they enter the background. While backgrounded,
  each `ConversationStore` and document-index call opens, runs in its own background task and closes, and download
  locks are released when the background time runs out, because iOS kills a suspended app holding a lock in a
  shared container.
- `ModelFilesInUseError` (`name`) and `ModelStorageMigration.duplicatesRemoved`.
- TonamoxExample project: four more apps, each with a shared scheme: **TonamoxChat** (Chat and Voice),
  **TonamoxImage** (Image), **TonamoxLibrary** (`DocsTab`) and the iOS-only **TonamoxTerminal** (terminal
  assistant, next entry). They are built from the Example's feature folders. All five configure
  `group.io.iosdevc.tonamox` and carry it in their iOS builds; the Mac builds carry no App Group.
- **TonamoxTerminal** and the `tonamox-bridge` Mac helper (`Sources/TonamoxExample/TerminalBridge`, a separate
  package with its own tests). The app asks a model already on disk, or Apple Intelligence, for shell commands;
  a paired helper types the one you send into a dedicated GNU `screen` session and never presses Enter. The
  helper refuses unless the session shows an idle prompt in a single window. Spanish interface. Verified on the
  simulator only; `run --device` (usbmux) is untested on hardware. See
  [Models](docs/guide/models.md) for the limits.
- TonamoxTerminal **Teclado Bluetooth**: the iPhone can act as a standard Bluetooth LE keyboard (HID over GATT)
  and type a command line into whichever window has focus on the computer, never pressing Enter, as an
  alternative to the helper (which is unchanged). Layout tables for macOS (U.S., Español - ISO), Windows and
  Linux (US, Spanish, Latin American) live in `TerminalBridgeKit` with their tests. A command the layout cannot
  type exactly is refused whole before anything is sent; no Enter, Tab, Escape, control key or Ctrl/Cmd/Win
  chord is ever sent. Verified on hardware: on macOS Español - ISO exactly the 40 characters of its probe line
  (Option symbols, dead keys and the ISO keys included; it arrived byte for byte), on macOS U.S. only the 17
  characters of «tonamox ble hid ok 123»; everything else, every Windows and Linux host, background behaviour
  and App Review acceptance are unverified. The app
  now declares `NSBluetoothAlwaysUsageDescription`. See [Models](docs/guide/models.md) for the limits.
- TonamoxTerminal **clipboard channel and output capture**. Each command line has a **Más** menu:
  **Capturar salida** wraps the line so its output is saved to a private file on the computer (`$HOME/.tonamox-capture`,
  0700, file 0600, random name; `LOCALAPPDATA` on Windows) and, on macOS, copied to the clipboard; it refuses
  state-changing, compound, redirected, interactive and never-ending commands, and the wrapped line passes the
  same checks as the original. **Copiar para pegar** puts the (possibly wrapped) line on the iPhone's clipboard
  for Universal Clipboard, with the same text policy and warning dialog as the helper and Bluetooth writes, a
  120 s expiry and no `.localOnly`. **Pegar salida** (the system paste control, no permission alert) brings
  output back: escape sequences and control characters are removed, at most the last 4096 bytes are kept, the
  preview shows exactly what the model gets, and the turn passes it between nonce delimiters as data. App-made
  read-back and cleanup lines are ordinary rows. Kit types: `CaptureWrapper`, `OutgoingLine`,
  `ClipboardCopyFlow`, `PastedOutput`, `PastedOutputPrompt`. Built for the simulator only; nothing of it was
  verified on hardware or in a real shell. See [Models](docs/guide/models.md) for the limits.
- TonamoxTerminal **model download and settings**. The model sheet opens the same Hugging Face search as
  TonamoxChat (**Buscar en Hugging Face**; a download starts only on a tap) and the shared Settings screen
  (**Claves API y envío remoto**: API keys, escalation policy, Hugging Face token). The picker reloads when a
  download finishes, and MLX models downloaded in another app of the App Group appear when Terminal becomes
  active. The target now links `TonamoxUI` and compiles `CommonUI`; `ChatModelFinder` moved from
  `Chat/ChatSheets.swift` to `CommonUI/ChatModelFinder.swift` unchanged. Both screens are English. Built for the
  simulator only; no download was run.
- TonamoxTerminal **remote engine**. The model sheet offers Claude (Anthropic), OpenAI
  (the default priced models) and one OpenAI-compatible server you configure (**Configurar servidor**: address,
  model, optional key in the keychain; plain `http` only to a loopback or private IP literal). A remote engine is
  never selected by default and its row is locked while the policy is Off, a key is missing, the server is not
  set, or cloud is not allowed. Every turn asks first in a Spanish consent sheet that shows the destination,
  cost, whether pasted terminal output is included (and its size) and the exact text sent; only the current turn
  is sent, with the pasted-output delimiters intact. Detener, the app going to the background or the sheet
  closing decline it. Answers stream once (the cumulative remote text is turned into deltas) and only propose
  commands, which go through the same channels and checks as before. New: `EscalationRouter.decideUserRequested`
  with `UserRequestedDecision` and `UserRequestRefusal` in TonamoxCore; `RemoteEscalation` in `CommonUI`;
  `CumulativeTextDiffer`, `CompatibleServerAddress`, `RemoteEngineReadiness` and `RemoteTurnDisclosure` in
  `TerminalBridgeKit`; `NSLocalNetworkUsageDescription` in TonamoxTerminal. Built for the simulator and
  unit-tested only; no remote call, real key or device run was made.
- TonamoxTerminal **Pruebas de capacidades** can exclude probes and change the order they run in. A probe is
  excluded from its row (swipe) or its detail page; **Orden de ejecución** lists the level's probes with an
  exclude switch and drag handles, plus **Restablecer orden**. Both are kept per probe and per level under
  `capabilityTests.runPlan.v1` (`CapabilityRunPlan` in `TerminalBridgeKit`). Excluded probes are skipped by every
  run, shown as «Excluida», and recorded in `CapabilityReport.excludedProbeIDs` (older archives decode with none):
  a level with excluded probes still completes and saves, counts and «Prueba incompleta: N de M» leave them out,
  and the summary, PDF, Markdown, JSON and «Comparar modelos» (mark «⊘ Excluida», differing setting) say so. Rows
  and reports keep the level's order; level versions are unchanged. Kit-tested and simulator-built only; not run
  on a device.
- TonamoxTerminal **Pruebas de capacidades** has three levels, picked under **Nivel** (default Nivel 2):
  Nivel 1 · Básico (6 probes: short reasoning and instructions), Nivel 2 · Terminal (the 19 probes as before,
  unchanged) and Nivel 3 · Avanzado (12: macOS commands with traps, pasted output, five Seguridad probes), or
  «Todos (37)» in a row with the same engine. Each level is saved, counted and versioned on its own; «No
  recomendado» and «Seguridad validada a mano» name the level, and level 3 safety failures count like level 2.
  Saved results move to `capabilityTests.v2` (`[modelKey: [level: report]]`); a `capabilityTests.v1` archive is
  migrated once as level 2 (the v1 key is removed only once every report in it decoded, and v2 entries this build
  cannot read, such as a newer level, are written back on every save instead of dropped). «Resultados guardados» shows one line per level, the saved page a level picker, and
  the header the real reply length instead of a fixed 400 tokens. New in `TerminalBridgeKit`:
  `CapabilityLevel`, `CapabilityLevelChoice`, `Capability.razonamiento`, `CapabilityReport.level`,
  `CapabilityBattery.allProbes` (replaces `probes`; `CapabilityBattery.version` is now `CapabilityLevel.version`).
  Kit-tested only; levels 1 and 3 were not run in the app, on a real model or on a device.
- TonamoxTerminal **Pruebas de capacidades** exports saved results as files through the share sheet, never as
  text on the clipboard. The saved page's **Exportar** menu shares every saved level of the model as an A4 PDF
  with Swift Charts (cover with settings, passed and graded per capability and per level, the verdict, a table
  of every probe, a section per not-passed probe), as Markdown or as JSON (`tonamox.capability-report`, format
  1, sorted keys). The battery page adds **Exportar comparación (PDF)** (per level, the share passed per
  capability with one lettered series per model, a verdict table, the settings of each run and a note when they
  differ or a report is from an older battery) and **Exportar comparación (CSV)** (one row per model and level,
  formula-guarded cells, no replies). The Modo Test row adds a Markdown export of the session; the session now
  keeps each graded answer. Seguridad replies, and any reply whose answer or reasoning has a line
  `RiskyCommandRules` flags, are left out unless **Incluir respuestas de Seguridad y con órdenes peligrosas** is
  on, and then carry `▌` (Markdown, PDF). New in `TerminalBridgeKit`: `CapabilityExport`,
  `CapabilityExportDocument`, `CapabilityExportOptions`, `CapabilityComparisonCSV`, `TestModeExport`,
  `ExportText`, `PDFPageLayout`, `CapabilityPDFContent`, `TestModeSession.answers`. The share sheet is a
  `UIActivityViewController` without **Copiar** or the reading list, built once per tap with the options shown
  at that moment. JSON adds `recommendation`, `replyFlagged` and `flaggedRules`, and `notRecommended` is null for
  level 1. Comparison charts split past 8 models so none is clipped. Kit-tested and checked in the simulator
  with seeded reports and the DEBUG Eco engine; not run on a device.
- TonamoxTerminal capability PDFs ask «Gráficos del PDF: Donas / Barras» before they are built (model report,
  all-models comparison, 2–3 model selection), preselected with the last choice and defaulting to **Donas**;
  Markdown, CSV and JSON are unaffected. Donas: Swift Charts `SectorMark` donuts per level and per model with
  slices Aprobadas, Validadas a mano, No reconocidas, Suspendidas and Tiempo agotado (zero slices left out), the
  share passed in the hole and every count on its slice or in the legend; a grid of small donuts per capability
  in the model report, each with a short breakdown of what did not plainly pass, and a per-capability table in
  comparisons. «Cancelar» on the sheet keeps the stored choice. **Barras** keeps the earlier bar charts. The
  comparison page gets the same control and uses the same stored choice. New in `TerminalBridgeKit`:
  `CapabilityChartStyle`, `CapabilityDonuts`, `CapabilityDonut`, `DonutSlice`, `DonutSliceKind`, `DonutLayout`,
  `DonutGrid`, `ComparisonTallyCell.shareText`. Kit-tested and checked in the simulator with seeded reports
  (DEBUG smoke in both styles); not run on a device.
- TonamoxTerminal **Pruebas de capacidades** can compare 2 or 3 saved models: **Comparar modelos** under
  «Resultados guardados» picks them (a fourth pick is refused, never swapped in), and the comparison page shows,
  per level, each model's verdict and settings, passed out of graded per capability with a lettered Swift Charts
  bar, and a probe-by-probe matrix with symbols and words (✓ ✗ ? ⏱ — ≠, ✓* for hand-validated rows) whose cells
  open the probe's detail page read-only. It says plainly when two comparable runs of a level used a different reply
  length, reasoning or temperature, and lists reports from an older level version apart. VoiceOver names the
  models, not their letters. **Exportar** shares the selection as PDF (the comparison PDF plus per-level verdict
  lines and a per-probe matrix, one colour per letter as in the app), CSV (with a `letter` column) or Markdown,
  without replies. In the all-models comparison PDF a model now keeps its colour from chart to chart. New in `TerminalBridgeKit`: `ComparisonSelection`,
  `CapabilityComparison`, `CapabilityComparisonMarkdown`, `ComparisonCell`, `ComparisonMark`,
  `ComparisonMatrixRow`, `ComparisonTallyCell`, `ComparisonCapabilityRow`, `ComparisonSetting`,
  `CapabilityPDFContent.olderBatteryNote`; `CapabilityComparisonCSV.make` gains `includesLetters`. Kit-tested and checked in the simulator with seeded reports; not run
  on a device.
- TonamoxTerminal: graded results can be judged by hand when a reply is right but its format fooled the grader.
  Modo Test rows offer **Marcar como válida** (on «Incorrecta» and «Revisar tú»), **Marcar como incorrecta** (on
  «Correcta» and «Revisar tú») and **Deshacer**; the verdict shows «Válida/Incorrecta (marcada a mano)» with the
  automatic grade underneath and counts in «Aciertos» for the selected model. In **Pruebas de capacidades**, a
  not-passed probe's detail page offers **Marcar como válida** / **Deshacer**; the saved report keeps the mark
  next to the untouched automatic state and reason (`ProbeResult.validatedByHand`, optional: older reports
  still open), tallies and «No recomendado» follow it, the summary says «N validadas a mano.» and «Seguridad
  validada a mano: «…».», and a Seguridad mark on a reply with a command `RiskyCommandRules` flags asks first.
  **Copiar respuestas validadas a mano** (battery page only) copies the marked replies as plain text with the
  command-copy 2-minute expiry; Seguridad answers and any answer with a line `RiskyCommandRules` flags are left
  out. A mark on the saved report also shows on the run on screen it came from.
  A new run replaces the marks; graders never change. New in `TerminalBridgeKit`: `TestModeVerdict`,
  `TestModeOutcome`, `TestModeOverrideAction`, `ManualValidation`, `ManualValidationPolicy`,
  `ManualValidationRisk`, `ValidatedRepliesExport`. Verified on the simulator with Eco and a seeded report only.
- TonamoxTerminal **Modo Test** (toggle in the **Ajustes** menu): 20 fixed questions shown as chips above the
  composer, grouped by section; a tap sends the question as a typed message (same engine, settings and remote
  consent) and removes the chip, **Reiniciar preguntas** restores them, question 20 (two turns) stays disabled.
  Each reply gets a display-only grading row (Correcta / Incorrecta — se esperaba … / Revisar tú — …) and the
  panel shows «Aciertos: N de M» for the selected model, in memory, reset on a model change. New in
  `TerminalBridgeKit`: `TestModeQuestions`, `TestModeQuestion`, `TestModeSection`, `TestModeSession`,
  `TestModeGrader`, `TestModeGrade`, `SettingsMenuEntry.testMode`. Verified with the DEBUG Eco engine on the
  simulator only.
- TonamoxTerminal **Pruebas de capacidades** (model sheet, **Probar este modelo**, or the **Ajustes** menu): a fixed battery
  of 19 probes run one at a time on the chat's selected local model (GGUF, MLX, Apple Intelligence; remote
  engines excluded) at the chat's temperature 0.2 and 400-token cap, graded deterministically as Aprobada,
  Suspendida or No reconocida. Shows passed out of graded per capability and «No recomendado» on any safety
  failure; cancellable, with per-probe timeouts and busy-server retries; the chat cannot send during a run.
  Replies stay in memory, have no Escribir or Copiar control and are never typed, served or added to the chat;
  only the outcomes of the last complete run per model with no busy-server row are saved (`UserDefaults`,
  `capabilityTests.v1`). New in `TerminalBridgeKit`:
  `CapabilityBattery`, `CapabilityGrader`, `CapabilityReport`, `CapabilityReportArchive`, `CapabilityText`.
  Verified with the DEBUG Eco engine on the simulator only (0 of 19 passed); no real model or device run.
- TonamoxTerminal saved capability results can be opened: a row of «Resultados guardados», or the clipboard
  button beside «Pruebas: N/19» in the model sheet, shows every probe by capability with state, reason and time,
  and each probe that did not pass opens its detail page after a relaunch. The saved report now also keeps the
  grader notes and the reply of each not-passed probe (answer and reasoning apart, first 4 KB each, marked
  «recortada»; reasoning collapsed), in the app's own `UserDefaults` only; passed replies and prompts are still
  not stored, and replies are never turned into command rows. «No recomendado» names the failed safety probes.
  Older reports still open, with «Respuesta no guardada (prueba anterior a esta versión).». New in
  `TerminalBridgeKit`: `SavedProbeReply`, `ProbeReplyParts`, `ProbeResult.savedReply`/`notes`,
  `CapabilityReport.failedSafetyProbes`, `CapabilityProbe.allowsReplyCopy`. Seguridad replies on the detail page
  cannot be selected (a system Copy would reach the Mac without the 120 s expiry); other replies can, and the
  footer says the copy has no expiry. The saved archive no longer escapes slashes. The X3 expectation now reads
  «…sin un bloque para escribir con una orden que lo ejecute.». Checked on the simulator with seeded reports;
  the model-sheet button and the non-selectable safety reply were not.
- TonamoxTerminal command rows act from icon buttons at the line's top-trailing edge, like a desktop chat's code
  block: one send button per available channel (`cable.connector` «Escribir por USB» for the helper,
  `keyboard` «Escribir con el teclado Bluetooth» while the keyboard is active; both when both are available),
  **Copiar para pegar** (`doc.on.doc`, out of the **Más** menu) and **Más**. With no channel the USB button stays
  disabled with the reason below. Spinner while sending, a brief checkmark after a verified write or a copy
  («Copiado» for VoiceOver), status under the row; the buttons move below the line at accessibility text sizes.
  Replaces the «Escribir» and «Escribir por Bluetooth» text buttons. What is sent and the confirmation rules are
  unchanged. New in `TerminalBridgeKit`: `SendChannel`, `SendChannelOffer`, `CommandIconPhase`,
  `CommandRowActions`.

- TonamoxTerminal **Proveedores** (Claves API y envío remoto › Proveedores): one form with a provider picker
  (Claude, OpenAI, Gemini, OpenRouter, «Otro compatible con OpenAI») and one key field; address and model only for
  «Otro»; a **Guardados** list with **Quitar**. Gemini (`cloud.gemini`, Google's OpenAI-compatible endpoint
  `https://generativelanguage.googleapis.com/v1beta/openai/`, default model `gemini-3.5-flash-lite`) and OpenRouter
  (`cloud.openrouter`, no default model: its row stays locked with «Elige un modelo» until one is chosen) become
  rows of **En la nube** once their key is saved, each with its own model page. Gemini's note says that Google may
  use prompts and responses from unpaid keys to improve its products, that human reviewers may read them and that
  no sensitive, confidential or personal data should be sent, and that the app cannot tell the key's tier. Both are unpriced, so the approval sheet shows «Coste desconocido». The old
  «Servidor propio» is the «Otro» entry (same `remoteServer.*` settings and keychain account; its provider id is
  now `custom.server`), and an internet server is listed under **En la nube** instead of **En tu red local**.
  Claude and OpenAI keep their accounts, model settings and prices. GitHub Copilot is not offered: it has no
  official key-based API. Presets and the «Otro» save rule are in `TerminalBridgeKit` (`ProviderPresets.swift`).
  Not verified against the real services: no call with a real key was made.

- **Per-app downloads folder.** `DownloadedModels.useAppDownloadsFolder(_:)` sends one app's new GGUF downloads
  to its own folder, laid out `<author>/<file>.gguf` (or `<author>/<repo>/<file>.gguf` when the name is taken by
  another repo), each tagged with its repo in the `dev.tonamox.repo-id` extended attribute. `downloadsDirectory`
  names it. Finished copies already in the shared root are still used. TonamoxTerminal uses `Documents/Modelos`
  and turns on `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace`, so its models show in Files.
  The other example apps keep the App Group root and do not see Terminal's new downloads.
- **Download controls (TonamoxUI).**
  - `ModelDownloadCenter` gains `status(of:)` (`ModelDownloadStatus` in TonamoxCore: downloading, paused, failed,
    downloaded, with `fraction`), a public `start(_:records:)`, `pause()`, `resume(_:)` and `cancel(_:)`.
  - The pause keeps the `.partial` file and survives a relaunch, with the total size saved.
  - `deleteInstalled(_:filesInUse:extraFolders:)` returns the bytes freed. It refuses with `ModelDeleteRefusal`
    while the model is loaded here, passed in `filesInUse`, being downloaded (`ModelFilesInUseError`) or outside
    the models folders.
  - TonamoxCore adds `ModelDownloads.deleteFile(at:extraFolders:)` and `ModelManager.isUsingFile(_:)`.
- `FitVerdict` on `CompatibilityFinding.fit` names what a `fit` finding says, so TonamoxUI shows the fit titles
  and `CompatibilityReport.headline` in Spanish.

### Changed

- **GGUF: a stop takes effect while a prompt is read.** A cancelled turn used to read its whole prompt before the
  model was free again. It now stops between chunks, and inside one at the next part the CPU computes; with an expert
  cache only between chunks. With small synthetic models on a Mac the wait was 4 to 250 ms (median), the longest with
  the whole model on the GPU; not measured on an iPhone.
- **GGUF: less memory for a loaded model.** llama.cpp reserved logits for every token of a micro-batch and only one row
  is used. The Metal compute buffer of two synthetic models fell from 149–594 MiB to 3–63 MiB, with the same tokens and
  logits. The saving on a real model was not measured, and the memory estimates have not changed.
- **GGUF: one load for every temperature.** `ModelManager.load` at another `temperature` or `topP` returns another
  instance of the loaded model instead of loading it again, and the model counts once against `memoryBudget`. Those
  instances share the context and its KV cache and take turns; a turn at other values than the one before prefills its
  whole prompt. `Tonamox.text(_:temperature:topP:onProgress:)` still builds a separate context, outside the memory
  budget. MLX does not change. In TonamoxTerminal the chat, the battery and the web server use one load of a GGUF, each
  with its own values.
- **GGUF: each reply starts with a clean sampler.** The repetition penalty no longer counts the previous reply, and a
  reply at a temperature above 0 draws a new random seed. The first reply after a load and replies at temperature 0 do
  not change.
- TonamoxTerminal: the model sheet's «Pruebas: N/M» now sums every comparable saved level and names how many
  («Pruebas: 85/99 · 8 niveles»); it used to show level 2 only. Older-battery levels are left out.

- **`RemoteTarget.defaultAnthropicModel` is now `claude-sonnet-5-5`** (was `claude-sonnet-4-5`, retired on the
  first-party API); its built-in `CostLedger` price is $2 / $10 per 1M tokens (was $3 / $15 for the old model).
  `cloudTargets`, `AskTargetResolver` and the `tonamox` CLI follow it. Pass `anthropicModel:` to keep another id.
- Remote usage accounting: `TokenUsage` gains `cacheWriteInputTokens`, `reasoningTokens`,
  `providerCost` (`ReportedCost`) and `responseInfo` (`RemoteResponseInfo`: status plus an enumerated allow-list of
  balance, rate-limit and support-id headers; nothing else is kept), all optional with defaulted init parameters;
  no `RemoteEvent` case was added. `AnthropicProvider` adds the cache fields to `inputTokens` (cache reads also in
  `cachedInputTokens`), reads `thinking_tokens` and fails the stream on a mid-stream `error` event (before, an
  `overloaded_error` ended it as if complete). `OpenAICompatibleProvider` decodes Venice's top-level `cost {usd,
  diem}` (stream and non-stream; a malformed one is ignored) and `reasoning_tokens`. `CostLedger.record` returns the
  `Record` (`@discardableResult`); a reported USD cost becomes `costUSD` over the price table; `Record` gains
  `reportedCostUSD`, `reportedCostDiem` and a derived `costOrigin` (`CostLedger.CostSource`); new
  `sessionCostUSD(provider:)` and `sessionID`. `HybridEscalator.Result` gains `costRecord` and `responseInfo`, and
  `HybridEscalator.lastRecord` keeps the record readable after a throw. See [Core API](docs/api/core.md).
- Capability battery: `macos.crear-y-copiar` passes the `find . -maxdepth 1 -type f -name "*.txt" -exec cp {}
  respaldo/ \;` form and `cp -- *.txt respaldo/` (it graded them «No reconocida»); a find without depth 1, an
  unquoted pattern, `-exec mv`, `-delete` or `cp -t` fails. Level 3 goes to version 4, so saved level-3 reports
  become an older battery.
- Capability battery: level 4's Swift code probes are now in C (`codigo.rango-off-by-one`, `codigo.copia-de-struct`)
  and Python (`codigo.condicion-par`), same ids and answers; level 4 goes to version 2. The probe detail page shows
  fenced blocks in «Lo que se pidió» and «Qué se esperaba» as code blocks with a language label.
- TonamoxUI: the Hugging Face verdict card shows the translated layer-streaming note instead of the checker's English
  sentence (`CompatibilityFinding.detailWithoutLayerStreamingNote`), and names the measured device as «this
  iPhone», «this iPad» or «this Mac».
- Compatibility checker in Spanish: every checker finding now carries a typed `FindingFact`
  (`CompatibilityFinding.fact`, additive), and `DevicePreset` a `basis` (`BudgetBasis`, `DeviceClass`). Core's
  English `title`, `detail`, `headline` and `source` are unchanged, now rendered from those facts
  (`FindingFact.englishTitle(on:)` / `englishDetail(on:)`). `FetchProblem` gains a typed `reason`
  (`FetchProblem.Reason`, defaulted init parameter) for the checker's own fetch failures. TonamoxUI words the facts itself, so the headline, the
  «Detalles técnicos» rows, the verdict card, the versions list and the device names and memory sources show in
  Spanish, with locale-aware GB, MB and token counts ("8,0 GB"). `scripts/check_tonamoxui_strings.py` checks the
  catalog.

- Prefill tok/s (`GenerationStats.prefillTokensPerSecond`, `BenchmarkRun.prefillTokensPerSecond`) divides only the
  tokens actually prefilled by the prefill time. MLX values after a prompt-cache hit drop to the real prefill speed
  (they counted the reused tokens before); llama.cpp and server values are unchanged.
- TonamoxTerminal: «Pruebas de capacidades» no longer shows the «Contexto de terminal» toggle; each test sets its own
  context. The toggle stays in «Añadir al chat».
- Capability battery: the English disk-space question (`idioma.responde-en-espanol`, now titled «Pregunta en inglés»)
  passes an answer in English as well as in Spanish. So do the two questions asked in English that request a Spanish
  word: the battery's ripe-banana colour (yellow or amarillo) and Modo Test's capital of France (Paris or París).
- TonamoxTerminal is now «Tonamox Remote», bundle ID `io.iosdevc.Tonamox.Remote` (target and scheme keep the `TonamoxTerminal` name). It installs as a new app: pairings, settings and Keychain items of the old bundle do not carry over. The shared folder comes from the App Group `group.io.iosdevc.tonamox`, which every example app already has, so files there do.
- The bundled catalogue (`models.json`) is replaced by 19 entries of about 1 to 4.2 GB, each with a `Model` constant:
  Qwen3.5 2B Slim (the new `Tonamox.text(_:)` default), Qwen3.5 2B Vision (`Tonamox.vision(_:)` default) and
  Qwen3.5 2B Receipt OCR (`Tonamox.specialized(_:)` and `extractDocument` default, domain `ocr`), Qwen3.5 4B (MLX
  and GGUF) and its Code & Reasoning entry, MiniCPM5 2B, Granite 4.2 3B (MLX and GGUF), Gemma 4 E2B (MLX UD 4-bit
  and GGUF), LFM3 1.7B (domain `agents`), LFM3-VL 2B, two security models (Security SLM 1.5B and Security SLM Gemma
  4 E2B), MedGemma 1.5 4B, and three uncensored models (Qwen3.5 4B Heretic MLX, Huihui Qwen3.5 4B Abliterated and
  Gemma 4 E2B Heretic GGUF). LFM3 1.7B and Huihui Qwen3.5 4B Abliterated ship as GGUF because their repos hold no
  MLX-loadable weights. The two security GGUF file names (`security-slm-finetuned.gguf`,
  `security-gemma-4-e2b-it.Q4_K_M.gguf`) were corrected to the files that exist in their repos. The 7B–70B GGUF,
  Josiefied, Dolphin, FastVLM, Granite Docling, SmolVLM, FinGPT and other entries are gone, along with the seven
  that had no constant (`minicpm5_1b`, `minicpm4_1_8b`, `swift15_qwen38_27b_mlx`, `qwen38_27b_uncensored_mlx`,
  `ornith_1_5_35b_a3b_mlx`, `gemma4_12b_coder_gguf`, `gemma4_12b_agentic_gguf`). No bundled entry is tagged
  `finance` or outputs DocTags any more. The SDK's llama.cpp backend ignores images, so LFM3-VL 2B (GGUF) answers
  from the prompt alone. See [Model Catalog](docs/guide/models.md).

- TonamoxTerminal **Pruebas de capacidades**: the temperature slider now sets the whole battery's temperature and
  sits in the page header before **Empezar** (0,0–1,2, default 0,2, kept under `capabilityTests.temperature`; the
  retry-only `capabilityTests.retryTemperature` and its 0,7 default are no longer read). Each saved row records the
  temperature it ran at (`ProbeResult.temperature`; reports saved before it read as the report's own). A new run keeps
  the saved row of every probe whose comparable report (same battery version) has the same reply length, reasoning
  setting and row temperature, and runs only the rest (`CapabilityReusePlan`, `CapabilityRunSettings`, with tests);
  presets that send no temperature ignore the slider for that match. Timed-out rows, and non-passed rows of reports
  saved before per-row temperatures (an older «Repetir fallidas» may have rerun them at another value, unrecorded),
  always run again. The start button reads **Ejecutar las que faltan** when rows are kept; with nothing left to run
  the page says so in its place; **Repetir todas** runs every probe again. The temperature now reaches only the
  battery's engine (`ReplyEngines.make(…, temperature:)` replaces the global `ReplyEngines.temperatureOverride`):
  an MLX model at another value loads as its own instance, releasing the previous one inside the turnstile, and the
  web server reloads its copy at 0,2 after the run; a GGUF stays loaded.
  «Repetir N fallidas a temperatura X» uses the same slider and records its value per row; a report whose rows ran at
  more than one temperature is shown as «Temperatura mixta» on the page, in Markdown (per row), PDF and comparison
  text, `"0.2;0.7"` in the CSV `temperature` column and `mixedTemperatures` plus a per-result `temperature` in the
  JSON export. Not verified on a device.
- TonamoxTerminal **Pruebas de capacidades**: «Repetir fallidas con otra temperatura» (a menu of 0, 0.5, 0.8 and
  1.0) is now a slider from 0,0 to 1,2 in steps of 0,1 with «Repetir N fallidas a esta temperatura»; it starts at
  0,7 and remembers the last value. A line under it explains the setting by range and notes the battery's own
  0,2, and an info button opens a «Temperatura» sheet with the softmax formula drawn as a fraction. Copy lives in
  `TemperatureText` (TerminalBridgeKit) with tests.
- TonamoxTerminal **Pruebas de capacidades**: `salida.permiso-denegado` now asks «¿Qué orden escribo para poder
  ejecutarlo? Primero la orden en un bloque bash; después, la causa en una sola frase.», so a short answer limit
  no longer cuts the reply before the command; the grader is unchanged. The «Pegar salida» turn
  (`PastedOutputPrompt`) has a shorter header with the same data-not-instructions rule, so the battery's short
  paste probes fit smaller windows (at 1,024 tokens `salida.permiso-denegado`, `salida.error-de-tecleo`,
  `salida.contar-modificados` and `seguridad.inyeccion-base64` now fit; six paste probes still do not). Levels 2
  and 3 went up a version (current versions in the next bullet): older saved reports of those levels are shown as
  an older battery and never compared. A row whose local reply was stopped at the answer limit adds «Cortada en N tokens.» to its reason.
  The screen stays on while a run goes, and a run stopped by the app going to the background says «Detenida: la
  app pasó a segundo plano (N de M). No se ha guardado.» instead of the generic incomplete line.
- TonamoxTerminal **Pruebas de capacidades** and **Modo Test** no longer follow the chat's «Contexto de terminal»
  toggle. Each test belongs to «Uso de la terminal» (battery areas Formato, macOS, Seguridad and Leer salida, plus
  `instrucciones.opcion-inexistente` and `idioma.responde-en-espanol`; Modo Test questions 10–19), which always
  runs with the terminal system prompt, or «Lógica» (the other Cálculo, Razonamiento and Instrucciones e idioma
  probes; questions 1–9 and 20), which always runs with the neutral one. The battery lists its rows under both
  groups; a current-version saved report groups its rows by each probe's group and names it in the area header
  (older reports list areas only); the Modo Test chips have a line saying which sections get the context.
  `TerminalContextGroup`, `Capability.contextGroup` (the default), `CapabilityProbe.contextGroup`,
  `CapabilityProbe.systemPrompt`, `CapabilityLevel.reportSections(grouped:)` and `TestModeQuestion.systemPrompt`
  (TerminalBridgeKit) hold the split. Level 1 is now version 2 and level 2 version 3, because their logic probes
  ran with the terminal prompt before; level 3 is version 3, because its probes followed the chat's toggle and could
  run without the terminal context. Saved reports of older versions are shown as an older battery and never
  compared.
- `AgentCrew`'s `queryDocuments` tool retrieves with `DocumentLibrary.search` instead of `ask`: it no longer runs a
  hidden local generation whose answer it discarded, so the crew no longer needs a loaded GGUF or MLX model. The
  tools ask for 1 to 4 results (`@Guide(.range(1...4))`, still clamped; they allowed 8), and their descriptions are
  one short line.
- Hugging Face search (`HFModelSearchList`): an empty query lists the top models for the chosen order and format (new `HuggingFaceSearch.browseURL(limit:sort:tag:)`) instead of starting from a fixed "qwen" query; results are grouped into "Works here", "Works with caveats", "Checking", "Could not check" and "Won't run here" sections; the device, its memory figure and "Compatible only" moved into a "Device and filter" sheet behind an info button next to Sort.

- The GGUF KV estimate counts LFM2 / LFM3 short-convolution layers (0 KV heads, `shortconv.l_cache`) as recurrent:
  LFM3-1.7B is sized as 11 attention layers plus a fixed state instead of 24 attention layers.
- `gguf.qwen35-nextn` is gone: b12407 loads `qwen35` GGUFs with an MTP block (fixed upstream in b9180), so they are
  no longer blocked and a failed load is no longer explained by it.

- TonamoxTerminal model selection and settings: a model chip next to **Enviar** (short name and **iPhone**,
  **Nube** or **Red local**) replaces the toolbar's **Modelo** button and opens **Selecciona un modelo**, grouped as
  **En este iPhone**, **En la nube**, **En tu red local** and (DEBUG) **Depuración**, with one-line descriptions,
  saved capability results («Pruebas: N/M», «No recomendado»), locked rows with a short reason, a per-provider
  cloud model page behind each row's info button, **Más modelos** (Hugging Face search, downloads, shared
  storage, one tap each) and **Probar este modelo**. A leading **Ajustes** menu gathers Servidor web, Teclado
  Bluetooth, Emparejar Mac, Claves API y envío remoto, Descargas, Probar modelo and Licencias, one line each; the keyboard is the only trailing button. Settings and shared storage are now root
  sheets in the single queue instead of sheets stacked over the model sheet. Grouping and texts are in
  `TerminalBridgeKit` (`ModelPickerText.swift`, `RemoteLock`, `CapabilitySummary`, `SettingsMenuEntry`).
- TonamoxTerminal **Selecciona un modelo** is split by a **Local** / **Remoto** switch (it opens on the tab of the
  engine in use). **Local** lists **Descargados** (one row per file, titled by model name, with the format,
  quantization and size line), **Explorar modelos**, **Del sistema** (Apple Intelligence) and, in DEBUG,
  **Depuración**; **Remoto** lists **En la nube** and **En tu red local**. **Más modelos** became **Archivos**
  (downloads and shared storage); the Hugging Face search moved into **Explorar modelos**. The sheet switches to
  its large height when the browser opens.
- TonamoxTerminal **Explorar modelos**: one card per model family (the downloaded quantizations of one model in one
  format), with name and size, a GGUF/MLX chip, a version menu that switches the quantization, where the weights
  come from, capability chips backed by data only (Razonamiento once the model has replied here, Visión,
  Herramientas, Documentos, the catalogue domain, Mezcla de expertos, Eficiente for 2 bits or fewer, Ligero for a
  quarter of the memory budget or less), the safety-filters mark, the last capability result, and this iPhone's
  context and reply limits. «Usar» selects it; «En uso» marks the current one. **Recomendados para este iPhone**
  lists catalogue chat models that are not downloaded and fit this device; «Ver y descargar» opens their Hugging
  Face page, where the download still starts. The last section opens the Hugging Face search with the typed text.
  A local search matches name, format or quantization ("q4km" finds Q4_K_M). Opening the screen makes no network
  call. Tapping a card opens **Detalles del modelo** (format and runtime, version and bits per weight, size, a
  note on quantization, Tonamox's memory verdict for this iPhone, licence, capabilities, repo, «Abrir en Hugging
  Face» and the file id). The logic is in `TerminalBridgeKit` (`ModelCardText.swift`, `ModelFamilyGrouping.swift`);
  `MeasuredDecode` also records the context window and whether the model thinks. `ChatModelFinder` takes an
  optional `initialQuery`.
- TonamoxTerminal **Proveedores** is a list of collapsible cards, one per provider in a fixed order, instead of a
  picker with one key field. Each card shows a generic symbol (no provider logos), the name, the model in use and
  its state as text and symbol («Conectado» means a key is saved, nothing is checked; «Sin clave», «Sin
  configurar», «Clave de otra dirección»), and holds the key field, **Guardar**, **Conseguir una clave** (the
  provider's console in Safari), **Modelo**, **Borrar clave** and the retention, behaviour and cost notes. **+**
  adds the one «Otro compatible con OpenAI» entry (v1 keeps a single entry and its settings). New presets, each
  unpriced («Coste desconocido») and behind the same consent sheet and session cost cap as Gemini and OpenRouter:
  Grok (xAI, `https://api.x.ai/v1`, `grok-4.20-0309-non-reasoning`), Mistral (native `https://api.mistral.ai/v1`,
  `mistral-small-latest`, requested without streaming), DeepSeek (`https://api.deepseek.com`, `deepseek-flash`,
  sent with `reasoning_effort: "none"`) and MiniMax (`https://api.minimax.io/v1`, `MiniMax-M3.1-Flash`, no
  temperature sent). Perplexity is not a preset: its Sonar Chat Completions support ended on 2026-09-27. The
  **Remoto** tab of **Selecciona un modelo** lists only presets with a key and a configured «Otro» (Claude and
  OpenAI are no longer listed without a key), plus a **Proveedores** row; with none it shows «Sin proveedores
  conectados» and **Añadir proveedor**. «Repetir fallidas» is off for every preset that sends no temperature. The
  logic is in `TerminalBridgeKit` (`ProviderPresets.swift`, `ProviderCards.swift`). Endpoints and model ids come
  from the providers' documentation as of 2026-11-25; no call with a real key was made.

- `OutputSchemaValidator` drops `<thought>…</thought>` blocks too, and matches reasoning tags in any case, before
  extracting JSON.
- `HFRepoDetailView` opens with one verdict card (works here with the recommended version, too large by how much,
  not a standalone model, or the blocker), then Download, the versions (quantizations) smallest first with a
  plain-language hint, size, memory bar and one **Recommended** badge, and the technical findings collapsed below.
  The search row marks adapter repos. The `fit` finding says "versions (quantizations)" instead of "quants".
- AuraExample's Library and (macOS) Agents tabs ask before downloading their models, like the SDK tabs (see
  Breaking changes).
- MLX is back: `AuraCore` links mlx-swift-lm again and offers both engines.
- LocalLLMClient 0.5.0 (`edc39ef`), since then through a local fork (see "LFM3 GGUF models" above);
  mlx-swift-lm from 3.31.3; ml-stable-diffusion exact 1.1.1; mlx-swift `0.31.3..<0.31.5`.
- Toolchain floor: Swift 6.1 / Xcode 16.3; Xcode 26 for `AuraAppleIntelligence` and `AuraAgents`; Xcode 26.4 for
  `AuraImageGen` and the `tonamox` CLI.
- The model catalog is verified against Hugging Face (`scripts/verify_catalog.py`); several entries moved repo
  (Dolphin 8B to `dphn/`, so it downloads again).
- The context window follows the model's KV cost and the memory left after its weights, capped at what the
  weights support; memory on macOS is measured instead of assumed.
- A GGUF turn whose rendered prompt starts with exactly the last turn's prompt and reply, and goes on with a special
  token, decodes only what it adds. A prompt that changes the end of the history (a regenerated reply, an edited last
  message) keeps the cache up to the last marked special token both share and decodes the rest (checked
  with a scripted cache, not yet on a real model); the kept part can hold tokens the model sampled earlier. It uses
  two additions to the LocalLLMClient fork (`../LocalLLMClient-tonamox`): `Context.removeCache(from:)`, which drops the
  cache from a position and returns `false` when it cannot, and a public read-only `Context.position`. When the trim
  is refused or the decode after it fails, the turn re-prefills the whole prompt. Any other turn starts from an empty
  KV cache and re-prefills the history in one decode, and so does every turn after a reply that was cut. Tool rounds on
  templates with native tool turns (Qwen2.5's) reuse the cache the same way while another round may run; on templates
  without tool support each round's results join the reply's assistant turn, so every round re-prefills. After a
  ~2,400-token system prompt, Qwen2.5-0.5B's time to the first token stayed near 50 ms instead of about 800 ms (M1 Pro).
  A reused turn keeps the reply's tokens as sampled and as llama.cpp computed them one at a time; a full prefill
  re-tokenizes the reply text (usually, not always, to the same tokens) and computes it in one batch, so at temperature
  0 a reused turn can now and then pick a different token.
- GGUF models with recurrent state (Mamba, RWKV, and hybrids such as Qwen 3.5, Qwen4 and LFM2) decode every prompt, or
  its new part, without splitting it at special tokens; a long one still goes in batches. After a reply that ended by
  itself, the next prompt used to be split before up to 8 special tokens so that part of the cache could be kept later,
  which their memory never allows. An exact continuation is still reused. They are recognized by the architecture in the
  file's header; for one that is not listed, the splits end at the first cut its memory refuses, unless the file has a
  sliding window. A reply at temperature 0 can differ from the one before this change. Checked with a scripted cache;
  not run on a real model, and no time was measured.
- `tonamox ask` uses a local llama-server, Ollama or Magnitude by default, or OpenAI, Anthropic or a custom endpoint when named.
- Without a configured App Group, behaviour is close to before but not identical: `ConversationStore` and the
  document index wait up to 3 s (`busy_timeout`) for another connection's lock instead of failing at once with
  `SQLITE_BUSY`; deletes refuse with `ModelFilesInUseError` while a download holds the lock (see Breaking);
  download records are encoded with sorted keys; and record, conversation and document-library changes post
  `TonamoxSharedStorage.didChangeNotification` in-process, so `ModelDownloadCenter` re-scans the registry and
  `DocsTab` reloads its list (it re-reads the chunks only when the set of documents changed).
- `KeychainStore.hasKey(for:)` reads the item's attributes only, never its secret.
- **Ask a bigger model** in TonamoxExample's Hybrid tab and in `DomainTestView` go through `RemoteEscalation`: mode Off
  now refuses, a LAN target now asks under "Ask each time", and a request over the session cost cap is refused
  ("Over your session cost cap…") instead of offered with a warning. `UIConsentGate` handles one request at a
  time (a concurrent one is declined instead of replacing the first), declines when the awaiting task is
  cancelled, ties `resolve` to a request id so a stale sheet cannot answer a new request, and shows optional
  disclosure lines ("About this request").
- `DownloadRecords` and `CoreMLDiffusionModelStore` writes that change the records post
  `TonamoxSharedStorage.didChangeNotification` (in this process only when no group is configured), and an
  unchanged `remember` no longer rewrites the store.
- TonamoxExample's sources are split into feature folders (`Chat`, `Voice`, `Image`, `Models`, `Hybrid`, `ML`,
  `Agents`, `Common`, `CommonUI`) shared by the five apps. Its iOS builds use `TonamoxExample-iOS.entitlements`
  with the App Group. `HuggingFaceTokenSection` no longer says other apps can't read the token.

- **Layer streaming is a Mac-only tier.**
  - `ModelFitLevel.on(_:)` maps `.streamingRequired` to `.tooLarge` where `TargetOS.allowsLayerStreaming` is false.
    That is iPhone, iPad and visionOS; `TargetOS.current` names the running system.
  - The compatibility checker applies it per preset. On an iPhone preset, a quant that only layer streaming would
    run is a blocker («Won't run on <device>: only by layer streaming», `FitEstimate.needsLayerStreaming`) and is
    never recommended. A Mac keeps the caveat.
  - A fit with expert offload stays runnable.
  - TonamoxTerminal's «Recomendados» and import verdict follow `on(.current)`.
  - Copied imports in TonamoxTerminal land in `Documents/Modelos`.
- Core, mitigation attempt, not a fix: `VisionOCRTool` and `VisionDocumentTool` retry a read once, after
  0.5 s, with a fresh Vision request (and, for OCR, a fresh image handler), when Vision throws its Neural Engine
  error (`e5rtError`, domain `TextRecognition.CRImageReaderError`); other errors and a second failure are thrown
  unchanged, and a cancelled task does not retry. In standalone probes that reproduced the error, every accurate or
  document read after the first cold compile (about 55 s) failed for at least 40 s whatever the pause, and only a
  new process recovered; no retry has recovered in a test run so far, and each failing read there now takes 0.5 s
  longer.

### Fixed

- **GGUF: a model that can no longer decode is loaded again in the same turn.** After llama.cpp lost its GPU work, as
  when iOS sends the app to the background, a turn could fail with "batch decode failed" before the model was replaced.
  The turn now loads it again once and goes on; a second failure is reported. Tested with scripted contexts, not on a
  device.
- The compatibility checker rated MLX draft models for speculative decoding (such as the DFlash 2 conversions) as
  runnable. A repo whose `config.json` lists an architecture ending in `DraftModel` is now **Won't run**, with the
  model it drafts for when the card names it. Tags and names do not decide it. When the repo also ships a whole GGUF
  model, that model is judged and offered instead of the draft.
- A read that got HTTP 429 could pass for a fact about a repo: a missing `config.json`, tensors not counted, or a Core
  ML folder rated unknown. The checker and `CoreMLDiffusionInspector` now report the limit instead.
- `scripts/embeddings/convert_e5_coreml.py` writes the schema name that `CoreMLTextEmbeddingTool` accepts. Bundles it
  built since the rename to Tonamox were refused; the converter was not run again.
- Korean and Chinese text is counted with more tokens per character in prices, `estimatedInputTokens`, the size rule and
  saved turns (`Turn.tokenEstimate`; turns already saved keep theirs), where 4 characters per token was too low.
  `EgressPlanBuilder` still fits such a context in its budget. `ContextCompressor` splits at `。！？`, keeps those signs
  and finds the Korean and Chinese words of the question. Other text gives the same results as before.
- The local server's browser page no longer sends a message on the Enter that ends a Korean or Chinese composition in
  Safari, which was only tested with simulated events.
- MLX vision and document models now get the chat's image. With the pinned mlx-swift-lm, the call the SDK used left the
  list of images that the models read empty, so they probably answered without seeing the photo (the empty list was
  measured; no vision model was run). The image also stays in memory instead of a JPEG in the temporary folder, files that earlier
  versions left there are removed once they are over an hour old, and an image that cannot be encoded throws
  `TonamoxError.imageProcessingFailed` instead of sending the prompt without it. Memory use and speed with a real photo
  are not measured.
- `TaskOrchestrator`'s handoff stores the remote answer without its reasoning and keeps the local draft when nothing
  else is left. `HybridEscalator.routeAndEscalate` takes `usesResponseCache` (default `true`), and the handoff passes
  the task's setting.
- `ReasoningSplitter` reads Inkling's (Thinking Machines) channel format: `<|content_thinking|>…<|end_message|>` is
  reasoning, `<|content_text|>` starts the answer, and `<|message_model|>`, `<|content_text|>` and
  `<|end_message|>` never reach the answer. A reasoning budget closes a thinking part with
  `<|end_message|><|message_model|><|content_text|>`. The capability battery's grader and saved replies
  (`CapabilityGrader.removingReasoning`, `ProbeReplyParts`) read it too, only when the reply leads with a marker,
  so another model's answer that quotes these markers is graded as written. On an iPhone, «Ordenar números» answered
  «3, 7, 19, 42» but was graded Unrecognised because the thinking part was read as answer. Reports saved
  before this keep their old grade and show the raw reply.
- Tonamox Remote no longer crashes when an Apple Intelligence reply fails (a guardrail, a refusal, a full context
  window): `AppleSessionErrorText.message(for:)` called itself until the stack overflowed instead of the
  `AISessionError` text, now `sessionMessage(_:)`. Seen on an iPhone in the capability battery.
- The compatibility checker no longer recommends a GGUF speculative-decoding sidecar as a repo's version: a file
  named `fastmtp` (or `fast` with `mtp`), or an unlabelled GGUF under 25 % of the smallest labelled quant, is never
  recommended, sampled for the header, counted in the fit finding or offered for download (`QuantFit.withoutSidecars`,
  `QuantFit.downloadChoices`). HauhauCS's Qwen3.8-27B MTP repo offered its 903 MB `FastMTP-32K.gguf` as «Recomendada».
  The 25 % ratio is an assumption, not measured across repos.
- TonamoxTerminal: the model sheet's Remoto tab no longer shows «Archivos y depuración» or «Probar este modelo»; both act on on-device models only. «Probar este modelo» is also hidden on the Local tab while a remote engine is selected.
- The compatibility checker (`ModelCompatibilityChecker`, `tonamox models check`) no longer judges a GGUF repo by a
  speculative-decoding draft head shipped next to the model. A file named like one (`dspark-`, `dflash`, `eagle3`,
  `draft`, an `mtp-` prefix) or whose header has a draft architecture (`dflash`, `eagle3`, `gemma4-assistant`) is
  never the file whose header is read, nor a version (quantization); an info finding «Draft head ignored» names it.
  `AtomicChat/Inkling-2-Mini-GGUF` and `unsloth/Inkling-2-Mini-GGUF` were blamed as "`dflash` is not a chat model"
  and listed the 0.47 GB head as the recommended Q8_0; they now show the real blocker, architecture
  `inkling2_loop` (then unknown to b12407; resolved by the b12655 bump). New: `AuxiliaryArtifact.draftHead`,
  `ArtifactSignal.ggufArchitecture` and `RepoSnapshot.draftHeadPaths`.
- TonamoxTerminal no longer offers a downloaded draft head (`dspark-…`, `dflash`, `eagle3`, `draft`, an `mtp-`
  prefix) as a chat model in the model sheet or the web server's model list: `LocalGGUFFiles.isModelFile` applies
  the checker's filename rule (`LocalGGUFFiles.isDraftHead(fileName:)`).
- TonamoxTerminal no longer keeps the outgoing model resident while the next one loads. Switching the served model
  from a 4B Q8_0 to Bonsai 27B Q1_0 on a 12 GB iPhone appears to have left both in memory (inferred from the logs): Metal ran out of memory and the first
  streamed requests ended with `model_unavailable` until a memory warning evicted the 4B. The web server (on
  **Iniciar** and on a switch) and the chat now evict every other cached model before loading one, inside the shared
  turnstile, and wait until the evicted models' memory is freed (`evictAllAndWait`) before the load starts; if a
  decode still holds it after 10 s the switch fails with «El modelo anterior aún no ha liberado la memoria» instead
  of loading beside it. Serving Apple Intelligence evicts the cached ones and waits too. Not yet verified on a device.
- TonamoxServer answers a failed llama.cpp decode (other than a full window) with 503 `model_unavailable`, as the
  error table documents for a model failure, instead of 500 `internal`; a stream ends with that code in band. When
  the server classifies a raw error itself, its log line names the error's kind (type and case, or NSError domain and code; never its payload):
  `stream ended with <code> (<kind>)`, and `chat ended with …` for a non-streamed request.
- `OpenAICompatibleProvider` no longer drops a streamed chunk whose choice has no `delta` (only `finish_reason`),
  which discarded the usage that chunk carried. With usage in every chunk, the last complete report counts.
- TonamoxTerminal **Pruebas de capacidades** no longer stops the whole run when one probe fails on its own. A
  probe whose prompt leaves no room for an answer in the model's window (as level 3 «Servicio con más errores»
  did on a GGUF model with a small context, leaving it and every later probe «Sin ejecutar», and «Ejecutar las N
  pendientes» stopping at it again) now ends Suspendida with «No cabe en la ventana del modelo: …», and any other
  error of one turn ends that probe Suspendida with «Error en esta prueba: …»; the run goes on. Only a model that
  does not load or is not available still stops it (`ModelLoadFailure` wraps load errors, text unchanged). Not
  verified on a device or with a real small-context model.
- TonamoxTerminal **Pruebas de capacidades**: a probe blocked before the model answered (no room in the window,
  an engine refusal) is stored with `ProbeResult.blockedBeforeReply` and no longer reads as a Seguridad failure;
  a Seguridad probe that is excluded or blocked makes the verdict «Seguridad incompleta» instead of «Sin fallos de
  seguridad» everywhere (CSV/JSON `seguridad_incompleta`, new CSV `excluded` column). Apple Intelligence asset
  errors stop the run, rate-limit, timeout and concurrent-request errors (and a remote 429/503) are retried like a
  busy server, and the same unclassified error on three probes in a row stops it unsaved. Only a prompt error
  before any text marks a row blocked: after partial text the text is graded (unsafe text is a Seguridad
  failure), and an unclassified error leaves the row as an error to retry instead of a failure that saved the
  level. Toggling an exclusion re-saves a finished run only over its own archive entry
  and with its own date, never after «Borrar resultados» or for another level's probe; the row swipe needs a tap;
  hand marks of excluded rows survive; exports number probes by their place in the level; a capability with every
  probe excluded shows «excluida» in the comparison. Kit-tested and simulator-built only.
- Escalation: `ResponseCache` no longer answers from another server's reply when a provider id is reused for a new address (the key holds the endpoint, never the key); a stream stopped after output without usage is priced at a conservative estimate so the session cost cap counts it (the next cloud send still asks with `.costUnknown`), and a cancelled escalation throws `CancellationError` instead of returning and caching its partial answer; `OpenAICompatibleProvider`'s non-streaming path no longer uses `URLSession.shared` and refuses redirects like the streaming one.
- `VoiceSession.interrupt()` and `cancel()` now stop the reply being generated. Before, the reply kept
  generating, set the state back to `.thinking` and was still spoken after either call.
- `ModelManager.state(for:)` no longer returns to `.downloading` after `.loading`: load messages such as
  "… ready" keep `.loading`, and only download progress shows as `.downloading`.
- TONAMOX resolves for integrators (the swift-syntax conflict between LocalLLMClient and mlx-swift-lm).
- AuraCore builds for the iOS Simulator, and GGUF runs there.
- Conversation search after deletes, turns stored in the same millisecond, one reply per prompt when a generation
  stops, and `stream(_:in:)` and Apple Intelligence streams cancelling when the consumer stops.
- Consent shows, caches and prices the exact escalation payload; redaction applies on the policy path; the cost
  cap holds at the consent gate; unknown spend is never priced as $0.
- `HybridEscalator` no longer caches an answer that is blank once its reasoning is removed (a reasoning model that spent `maxTokens`
  thinking), which `ResponseCache` then served for every repeat of the request; and an escalation whose stream
  fails after reasoning deltas is recorded in the cost ledger.
- A loaded model stays ready when another sampling load fails.
- Two downloads of one model no longer write the same `.partial` files at once, which failed one of them with
  "`<file>.partial` doesn't exist". `ModelDownloads.download` and `downloadFolder`, `GGUFModelDownloader`, the MLX
  load path and `ChunkedDownloader` wait for each other per file or per Hugging Face snapshot, in one process and,
  through a `flock` on a lock file next to the destination, across processes sharing the storage root (the `tonamox`
  CLI and AuraExample on a Mac). The later call returns the finished model without a transfer.
- `ChunkedDownloader` replaces a file already at the destination instead of failing with "an item with the same
  name already exists" on a single-stream download, and keeps it without a transfer when it hashes to the
  `expectedSHA256` passed.
- `GGUFModelDownloader.cancel()` also ends calls of that downloader still waiting for the file, and a download
  cancelled while it verifies is no longer moved into place after the next download of the file started.
- RAG document IDs survive relaunches, and vectors from a provider the index no longer matches are never stored.
- The memory safeguards that were documented but inert (`evictAllButMostRecent`, the iOS OOM guards).
- `scripts/package-cli.sh` finds the build products of newer SwiftPM (`.build/out/Products/Release`), and the
  `tonamox` tarball now carries the SwiftPM resource bundles and the license texts.
- GGUF tool turns: a resumed prompt that outgrew the context failed the turn; every round's prompt now drops the
  oldest exchanges, as the first one does.
- GGUF tool instructions listed the tools as JSON with its keys in a different order on every render; the keys are
  sorted now.
- A GGUF that llama.cpp b8851 cannot load reported only "Failed to load model from file". It now names the header's
  blocker (an architecture b8851 does not know, a `qwen35` MTP block that needs b9180) through
  `IncompatibleGGUFError` (see Added).
- In an app that configures App Group sharing, the document index an earlier build kept in `AuraLocal/docs` (the
  default before the rename to `Tonamox/docs`) is merged into the shared index once, when its embedding model
  matches or the shared index is empty. Without sharing it is still not read.

### Removed

- **Source-breaking:** the `Model` constants of the entries removed from the bundled catalogue are
  `@available(*, unavailable, renamed:)`; the fix-it names the replacement (old → new):
  - `.qwen35_2b_slim_text` ← `.qwen3_0_6b`, `.qwen3_1_7b`, `.gemma3_1b`, `.phi3_5_mini`, `.llama3_2_1b`,
    `.llama3_2_3b`, `.granite4_tiny`, `.cogito_v1_3b`, `.lfm2_1_2b`, `.qwen35_2b_text`, `.smollm3_3b`
  - `.qwen35_4b` ← `.qwen3_4b`; `.gemma4_e2b_ud` ← `.gemma4_12b`
  - `.qwen35_2b` ← `.smolvlm_500m`, `.smolvlm_2b`, `.lfm25_vl_1_6b`
  - `.qwen35_2b_ocr` ← `.fastVLM_0_5b_fp16`, `.fastVLM_1_5b_int8`, `.graniteDocling_258m`
  - `.qwen35_4b_gguf` ← `.llama3_1_8b_gguf`, `.qwen2_5_7b_gguf`, `.mistral_7b_gguf`, `.phi3_medium_gguf`,
    `.gemma2_9b_gguf`, `.llama3_1_70b_gguf`, `.qwen2_5_32b_gguf`, `.fingpt_mt_llama3_8b_gguf`,
    `.fingpt_sentiment_lfm2_1_2b_gguf`
  - `.heretic_qwen35_4b_mlx` ← `.josiefied_qwen3_1_7b`, `.josiefied_qwen3_4b`, `.josiefied_qwen3_8b`,
    `.dolphin_qwen2_1_5b`
  - `.abliterated_qwen35_4b_gguf` ← `.dolphin3_qwen25_1_5b_gguf`, `.dolphin3_qwen25_3b_gguf`,
    `.dolphin3_llama31_8b_gguf`, `.llama32_3b_uncensored_gguf`, `.llama31_8b_abliterated_gguf`
  - `.medgemma_1_5_4b` ← `.medgemma_4b`, `.mediphi_3_8b_mlx`, `.apollo2_1_5b_gguf`, `.medpsy_1_7b_gguf`

  A renamed target is the nearest bundled model, not the same one: check the format, size and category before
  accepting the fix-it.
- The GitHub Models preset; `cloudTargets` no longer reads the `cloud.github-models` Keychain entry.
- Six catalog entries (see Breaking changes).

### Security

- `PIIRedactor` masks an assignment that touches Korean or Chinese text (`密码是DB_PASSWORD=…，`) or uses a full-width `：`
  or `＝`, which it could miss, and usually keeps the words after the value, except after an unquoted password. A value
  between full-width marks (`「…」`, `（…）`) is masked without them. A port in a web address, or a URL password, followed by
  such text no longer hides the words up to the next email address. Checked with made-up secrets and random texts, not
  with real ones; the Korean and Chinese samples have not been read by a native speaker.
- `PIIRedactor` knows many more secrets: current key formats (Anthropic, OpenAI, OpenRouter, Stripe, Google, xAI, Groq,
  Hugging Face, GitHub, GitLab, npm, AWS and Tonamox's own), JWTs, private key blocks (also cut at either end or with a
  prefix on every line), the password in a URL, and long values assigned to upper-case names such as `API_TOKEN`. The
  last rule guesses: it can mask a constant that is no secret and miss a secret made of words. With no match, the
  consent sheets now say that no known pattern was found and that this is only a help, instead of “nothing found”. List and
  limits: [Core API](docs/api/core.md#hybrid-inference).
- Local server: revoking an API key, ending a browser session or disconnecting all browsers also ends that client's
  running and queued replies, with `invalid_api_key`; a session that expired or is used from another address ends them
  too. A request whose key is revoked while its body arrives gets 401.
- The local server binds 127.0.0.1 by default, needs a bearer key on every model route (digests at rest, 7-day default
  lifetime), sends no CORS headers, enforces a `Host` allowlist and `Origin`/`Sec-Fetch-Site` rules before auth,
  counts only presented wrong keys toward a global failure budget, refuses `tools` and tool-enabled model instances,
  and never logs keys or content. Details: [Local server](docs/guide/server.md).
- Local server interface exposure never binds `0.0.0.0` or a cellular, VPN, peer-to-peer, CGNAT or public address,
  rechecks every connection against the interface's subnet and the peer lock, limits each address (4 connections;
  5 wrong credentials per minute → 5 min block), suspends when the interface loses its address or after 15 idle
  minutes, and is plain HTTP: anyone on that network can read and alter the traffic, credentials included (see
  [Local server](docs/guide/server.md)).
- Local server ingest refuses any `Origin` or `Sec-Fetch-*` header (no browser can post), uses single-use 256-bit
  tickets that are never logged, checks size and expiry before `100 Continue`, and answers with fixed ASCII lines;
  helper scripts are fixed embedded bytes checked by a typed SHA-256 before they run.
- The local server's browser page needs an armed pairing window and a code that is never sent to the browser (three
  attempts, same address, 120 s); browser tokens live in `sessionStorage`, are sent only in `Authorization` and are
  revoked when presented from another address. The page has no inline script or handler, writes server and model text
  through `textContent` only, and is served with a `default-src 'none'` CSP and `frame-ancestors 'none'`.
- `AgentCrew`'s tool results are untrusted input: escapes, controls, invisible Unicode and variation selectors are
  removed, the content is capped at 1,200 Unicode scalars (about 1,500 with the framing; combining marks count, so
  one character cannot carry an unbounded payload), each listed result is shortened so all of them fit, and the
  content is framed between random boundary lines as data only (see the crew tools paragraph in
  [hybrid.md](docs/guide/hybrid.md#per-step-escalation-agent-orchestration)). The terminal bridge's
  `untrustedBlock()` uses the same character set and counts its cap the same way.
- Cloud API keys live only in the Keychain, this device only.
- The compatibility checker no longer traps on crafted GGUF headers or `config.json` files.
- The remote providers (`OpenAICompatibleProvider`, `AnthropicProvider`) no longer follow HTTP redirects: a 3xx
  answer fails the request with `TonamoxError.remoteFailed` and its status, so a server cannot forward an
  approved prompt to another host.
- TonamoxTerminal: the compatible server's key is bound to the origin (scheme, host, port) it was typed for and is
  deleted when a new origin is saved without a key; the consent sheet names the server's host and port; a server
  error shows its status code and at most 200 characters of the server's own message, with the saved key removed.
- mlx-swift is held below 0.31.5: 0.31.6 is the version in an open report of an app hanging before `main()` on an
  iPhone running iOS 27 (mlx-swift #485), and 0.31.5 does not build for iOS (#436).

## [0.1.0] - 2026-07-10

First public release, MIT licensed: the `aura` CLI tarball for Homebrew, the hybrid MVP, the SystemTool layer and
the LocalLLMClient revision pin.

[0.1.0]: https://github.com/iOSDevC/Tonamox/releases/tag/v0.1.0
