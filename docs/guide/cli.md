---
layout: docs
title: CLI (tonamox)
parent: Guide
nav_order: 9
description: "The tonamox command-line tool — a headless integration harness for the hybrid, native-tool and on-device ML features, plus Homebrew packaging."
---

# CLI — `tonamox`
{: .no_toc }

## Table of contents
{: .no_toc .text-delta }

1. TOC
{:toc}

---

## Overview

`tonamox` is a small **macOS** command-line tool that drives Tonamox's hybrid and
native-tool features headlessly — useful as an integration reference and a CI smoke test.

Build it from the package, with Xcode 26.4 or later (it links `TonamoxImageGen`, which needs the 26.4 SDK). This
branch also needs an unpublished LocalLLMClient fork, so a fresh clone does not build yet: see
[Building this branch]({{ '/guide/installation' | relative_url }}#building-this-branch).

```sh
swift build -c release --product tonamox
# or
./scripts/build-cli.sh
```

## Commands

```
tonamox providers                      # detect Ollama / llama-server / Magnitude + models
tonamox tools                          # list on-device ML tools by category, with availability
tonamox ask "<prompt>" [--provider auto|local|openai|anthropic|gemini] [--model <id>]
         [--base-url <url>] [--max-tokens N]  # ask a bigger model; local unless you name a cloud API
tonamox ocr <image>                    # native Vision OCR; ignores EXIF orientation (camera photos: tonamox ml ocr-lines)
tonamox ml <subcommand> …              # run an on-device ML tool (see below)
tonamox models search|check|devices …  # which Hugging Face models Tonamox can run (see below)
tonamox receipt extract|eval …          # receipt fields by rule and by a local model, scored (macOS 26; see below)
tonamox bench [--gguf <path>]... [--mlx <id>]... [--server <kind>[:<model>]]... [--all-servers] …
                                       # which engine runs a model fastest on this Mac (see below)
tonamox imagegen "<prompt>" [--model schnell|dev|<repo>] [--base-model schnell|dev]
              [--width N] [--height N] [--steps N] [--seed N] [--quantize 3|4|5|6|8]
              [--lora <file.safetensors> [--lora-scale S]]... [--low-ram] [--out <dir>]
                                       # FLUX via mflux (macOS; needs uv tool install mflux)
tonamox serve --model <id|path.gguf> [--port N] [--browser]   # serve an on-disk model on 127.0.0.1 (see below)
```

- **`providers`** / **`tools`** / **`ocr`** / **`ml`** / **`models`** need no key and no model download.
- **`ask`** needs a running llama-server / Ollama / Magnitude, a named cloud provider with a key, or `--base-url`;
  see [below](#ask-a-bigger-model-tonamox-ask).
- **`imagegen`** prints the path of the PNG it wrote on stdout (`<dir>/image-<seed>-<UUID>.png`, a temporary folder
  by default) and the seed on stderr. The name changes on every run, so read it from stdout.
  It defaults to `--model schnell` (a gated repo), `--quantize 4` and 1024×1024, and `--lora` takes local files only.
  `--width` and `--height` take a multiple of 16 from 256 to 2048. The prompt goes first.
  - **Exit codes.** 0 when the image is written, and for `--help`; 2 for a bad number, a missing value, an unknown flag
    or a stray word, before mflux starts; 1 for any other error, such as mflux not installed or a failed run; 130 when
    you stop it.
  - **Ctrl-C** (or SIGTERM) stops mflux and waits for it, up to about 5 seconds. Closing the terminal window does not
    stop mflux. Tried by sending the signals to `tonamox` with a stand-in for mflux, not with the key
    or the real mflux.
  - mflux writes the prompt, the seed and the LoRA paths inside the PNG, and the CLI leaves them there.

  See [Image Generation]({{ '/guide/imagegen' | relative_url }}).

## Ask a bigger model (`tonamox ask`)

```
tonamox ask "<prompt>" [--provider auto|local|openai|anthropic|gemini] [--model <id>]
         [--base-url <url>] [--max-tokens N]
```

`--provider` picks where the prompt goes:

| `--provider` | Target | Key |
|---|---|---|
| `auto` (default), `local` | A running `llama-server` (`127.0.0.1:8080/v1`), else Ollama (`localhost:11434`), else Magnitude (`127.0.0.1:10100/inference/v1`); the model with the largest trained context (Ollama: its first listed model) | none |
| `openai` | `https://api.openai.com/v1`, default model `gpt-4o` | `OPENAI_API_KEY`, else Keychain account `cloud.openai` |
| `anthropic` | Anthropic Messages API, default model `claude-sonnet-5-5` | `ANTHROPIC_API_KEY`, else Keychain account `cloud.anthropic` |
| `gemini` | Google's OpenAI-compatible Gemini endpoint (`https://generativelanguage.googleapis.com/v1beta/openai/`, beta), default model `gemini-3.5-flash-lite` | `GOOGLE_API_KEY`, else `GEMINI_API_KEY`, else Keychain account `cloud.gemini` |

- **`auto` never picks a cloud API.** It also skips Ollama cloud models (`name:cloud`, which Ollama
  forwards to `ollama.com`; `tonamox providers` marks them). With no on-machine model running, it exits 1
  and lists the options (start llama-server / Ollama / Magnitude, `--provider openai|anthropic|gemini`, or
  `--base-url`).
- **`--model <id>`** overrides the default. For `auto` / `local` it selects the local server that
  serves that model (`llama3` also matches Ollama's `llama3:latest`) and fails if none does.
- **`--base-url <url> --model <id>`** sends to any other OpenAI-compatible server (`chat/completions`
  is appended to the URL, e.g. `http://192.168.1.20:8080/v1`). `--model` is required: llama-server
  accepts any id, other servers need a real one. An optional key comes from `AURA_API_KEY` (sent as
  a Bearer token). A loopback, private-network (`10.*`, `172.16–31.*`, `192.168.*`, IPv6 ULA),
  link-local, `localhost`, `*.local` or `*.home.arpa` host counts as your own machine; any other host
  counts as cloud. The check looks at the host only, so a local server that forwards the model
  elsewhere (an Ollama `:cloud` model named with `--model`) still counts as local. `--base-url` can't
  be combined with `--provider openai|anthropic|gemini`, and `--provider local --base-url` accepts only a
  local-network host.
- **`--max-tokens N`** caps the answer (default 512). On Gemini it likely caps thinking and the answer together
  (not verified), and thinking cannot be turned off on Gemini 3 or later.
- **`gemini`** sends no `temperature` (Google deprecated it on 2026-07-21), and Tonamox has no price for it (the cost
  ledger records its calls at an unknown cost). When both `GOOGLE_API_KEY` and `GEMINI_API_KEY` are set,
  `GOOGLE_API_KEY` wins, as in Google's SDKs. With a free-tier key Google may use prompts and responses to improve
  its products and human reviewers may read them; apps offered in the EEA, the UK or Switzerland may use only paid
  keys.
- **`--provider copilot`** (or `github`) exits 2 with an explanation: GitHub Copilot has no official
  OpenAI-compatible chat API (its SDK runs agent sessions only), and GitHub Models was retired on 2026-07-30.

```sh
tonamox ask "Summarize RFC 9110 in one sentence" > answer.txt      # your llama-server / Ollama / Magnitude
tonamox ask "Review this function: …" --provider anthropic          # sends to Anthropic
tonamox ask "Translate to French: …" --provider gemini              # sends to Google's Gemini API
tonamox ask "Hello" --base-url http://192.168.1.20:8080/v1 --model qwen3-32b
```

The answer goes to stdout, so it pipes cleanly. Before a cloud target is sent the prompt, its retention note
(the provider's data-use terms, such as Gemini's free-tier terms) goes to stderr as `— <note>`. A receipt follows on
stderr:
`— via <provider> · <model>[ · <in> in / <out> out][ · cached]`. Token counts appear when the
server reports them. The response cache lives in memory, and each `tonamox ask` is a new process that
sends one request, so the CLI never answers from it and `· cached` does not appear in practice.
`tonamox ask --help` prints the usage.

For a cloud target, obvious secrets and PII in the prompt (emails, API keys, tokens) are redacted
before sending (`redactPII: true`); a local-network target gets the prompt verbatim. Keychain keys use the
service `dev.auralocal.remote` (`KeychainStore`). Exit codes: 0 success, 1 no target or a failed
request, 2 a usage error (missing prompt, unknown flag or provider, an invalid `--base-url` or one
without `--model`, conflicting options). The choice itself is `AskTargetResolver.resolve` in `TonamoxCore`; see
[Hybrid Inference]({{ '/guide/hybrid' | relative_url }}).

{: .note }
> `tonamox ask` used GitHub Models until GitHub retired it on 2026-07-30. `AURA_GITHUB_TOKEN`,
> `GITHUB_TOKEN` and the Keychain account `cloud.github-models` are no longer read.

## On-device ML (`tonamox ml`)

One subcommand per [on-device ML tool]({{ '/guide/ml-tools' | relative_url }}). Results go to stdout; notes, summaries and
Create ML's training log go to stderr.

```
tonamox ml classify-image <image> [--max N] [--min 0.1]   # label the scene / objects (Vision)
tonamox ml barcodes <image> [--symbology QR]... | --list  # QR codes and barcodes
tonamox ml faces <image>                                  # face boxes and head pose (no identity)
tonamox ml ocr-lines <image> [--lang es-ES]... [--fast]   # text line by line with boxes
tonamox ml document <image> [--lang es-ES]...             # paragraphs, tables, amounts and dates (macOS 26)
tonamox ml language "<text>" [--max N] [--only es,en]     # identify the language
tonamox ml entities "<text>" [--lang es]                  # people, places, organizations
tonamox ml sentiment "<text>" [--lang es]                 # score from -1 to 1
tonamox ml similarity "<a>" "<b>" [--lang en]             # sentence-embedding distance
tonamox ml sounds <audio file> [--max N] [--mean] | --list  # classify everyday sounds
tonamox ml coreml-describe <model>                        # inputs, outputs, labels, metadata
tonamox ml coreml-predict <model> <input>=<value>...      # run one prediction
tonamox ml train-text <csv> --out <Model.mlmodel> [--text-column text] [--label-column label]
                   [--algorithm maxent|crf|static|bert] [--language es]
                   [--holdout 0.2 [--seed 7] | --no-validation]
tonamox ml classify-text <Model.mlmodel> "<text>" [--max N]
```

`language`, `entities` and `sentiment` read stdin when the text is `-`. Image boxes are normalized
0…1 with the origin at the bottom-left, as Vision reports them.

```sh
$ tonamox ml train-text expenses.csv --out Expenses.mlmodel --algorithm bert --holdout 0.2 --seed 7 2>/dev/null
/absolute/path/to/Expenses.mlmodel
$ tonamox ml classify-text Expenses.mlmodel "Pagué el taxi del hotel a la estación"
label  transport
1.00  transport
0.00  housing
0.00  food
```

Training is reproducible: the same CSV and `--seed` give the same split, accuracies and model.

## Model compatibility (`tonamox models`)

Checks Hugging Face repos against the runtimes Tonamox pins (mlx-swift-lm 3.31.3, llama.cpp b13580) and a
device budget — see [Finding compatible models]({{ '/guide/models' | relative_url }}#finding-compatible-models).

```
tonamox models search "<query>" [--format mlx|gguf] [--device <preset>] [--limit N]
tonamox models check <owner/repo | URL> [--device <preset>] [--gguf <file>] [--json] [--entry]
tonamox models devices                     # presets and where each memory budget comes from
```

```sh
$ tonamox models check ukisai/Swift-1.5-Qwen3.8-27B-GGUF --device mac-32gb 2>/dev/null | head -3
ukisai/Swift-1.5-Qwen3.8-27B-GGUF — GGUF · WON'T RUN
Device: Mac, 32 GB (M1 Pro) · budget 20.0 GB (measured)
Model: qwen35 · 65 layers · context 262144 · 22 quants
```

`--entry` prints only the `models.json` entry of a runnable model; `--json` prints the whole report, including an
`architecture` object (layers, KV heads, head width, `kvLayers`, `experts`, trained context) that stays filled when a
blocker withholds the entry, and HF's `gated` mode. `--gguf <file>` reads that GGUF's header instead of the smallest
whole top-level quant.
`--device` defaults to `this-device` (see `tonamox models devices`); `--limit` defaults to 15 (1–100).
`search` and `check` query huggingface.co, so they need a network connection.

A local `.gguf` that llama.cpp b13580 fails to load (`bench --gguf`, `receipt --model`) is checked against the same
`gguf.architecture` rule offline: when it blocks it, the error names that blocker (an architecture b13580 does not
list) and ends with the original "Failed to load model from file".
`gguf.architecture`'s "not a chat model" blocker is left out, since llama.cpp loads those architectures, so such a file
keeps the original error ([details]({{ '/guide/models' | relative_url }}#what-it-checks)).

## Receipt fields (`tonamox receipt`)

A harness for measuring how well a local model reads receipts. `VisionDocumentTool` reads the image, and the
fields (merchant, date, total, tax, currency) are filled two ways from the same text. Currency is extracted and
reported, but it is not scored, gated or checked against the receipt:

- **By rule (the baseline):** the last amount on the last line that names a total and is not a subtotal or tax,
  the first line that names a tax, the first detected date, and the document title or first plain line as the
  merchant.
- **By a model (`--model`):** temperature 0, a JSON Schema the reply must follow (with a GGUF model loaded in
  full, also enforced while decoding by a grammar built from it), and the OCR text plus the amounts and dates
  Data Detection found as the only input.

Each model field but currency is then checked against the receipt: whether its value is printed there
("anchored"). An app can send an unanchored field to review instead of trusting it.

```
tonamox receipt extract <image>... [--model <id | .gguf path | URL>] [--lang es-MX]...
tonamox receipt eval <labels.csv> [--images <dir>] [--model <id | .gguf path | URL>] [--lang es-MX]...
                  [--min-total 0.9] [--min-date 0.9] [--min-merchant 0.8] [--min-tax 0.8] [--report <out.json>]
```

The labels CSV has a header naming `file`, `merchant`, `date` (`YYYY-MM-DD`) and `total`, and optionally `tax` and
`currency`. Amounts use a dot (`1234.50`), and an empty cell means the receipt does not show that field:

```
file,merchant,date,total,tax,currency
plaza-0303.jpg,Supermercado La Plaza,2026-03-03,43.50,6.00,MXN
cafe.heic,"Coffee Bar, Inc.",2026-02-14,8.75,,USD
```

`eval` prints which fields each receipt got right, then accuracy per field for the baseline and the model. With
`--min-*` thresholds, decided before the run, it ends with `gate: PASS`, or `gate: FAIL` and exit status 1. The model
is gated, or the baseline when there is no `--model`. Totals and taxes compare by value and dates exactly. Merchants
compare by letters and digits, and either name may contain the other ("OXXO" matches "OXXO Tienda 123").
`--report` writes every receipt's fields and results as JSON.

A model error on one receipt (a reply that breaks the schema, a failed generation) is recorded in that receipt's
row and counts as a miss on every model field; the run goes on. A receipt image that cannot be read counts as a
miss on every field for the baseline and the model, and the run still finishes, but then exits with status 2, as it
does when it cannot run at all (a bad CSV, a model that does not load). Status 1 always means a failed gate.

`--model` takes a catalog id (`qwen35_2b_slim_text`, `qwen35_4b`), an `https` URL to a `.gguf` (Hugging Face or direct),
or a local `.gguf`: any argument ending in `.gguf` that is not an `http(s)` or `file` URL is read as a path,
relative to the current directory unless absolute. The model is loaded once for the whole run.

## Engine benchmark (`tonamox bench`)

Runs the same prompts through each engine you name and reports which is fastest on this Mac: Tonamox in-process
(llama.cpp for a GGUF, MLX) and local llama-server, Ollama or Magnitude servers.

```
tonamox bench [--gguf <path | catalog id | URL>]... [--mlx <catalog id | repo id>]...
              [--server ollama|llama-server|magnitude[:<model>]]... [--all-servers]
              [--workload chat|code|long|conversation|all] [--runs N] [--temperature T]
              [--max-tokens N] [--json]
```

```sh
tonamox bench --gguf ~/models/Qwen3-4B-Q4_K_M.gguf --server llama-server --server ollama:qwen3:4b
tonamox bench --mlx qwen35_4b --all-servers --workload long --json > bench.json
```

- **Engines.** `--gguf` takes a `.gguf` path or URL, or a GGUF catalog id; `--mlx` a catalog MLX model (id or
  repo id; not a local folder). A catalog model that is not on disk is downloaded first: the runs' timings leave
  the download out, but the load time (`loadSeconds` in `--json`) and the cold start include it. `--server` probes
  the server's default local address and, without `:<model>`, takes its first model that runs on this machine
  (Ollama cloud tags are skipped). `--all-servers` adds every running server that way. A requested server that is
  not running, or does not list the model, is skipped with a note on stderr.
- **Workloads.** `chat` (128 tokens), `code` (256) and `long`: a summary of a generated document of about 3,200
  tokens (UTF-8 bytes ÷ 4) with no repeated sentences, which the model is asked to put in its own words.
  `conversation` (not part of `all`) sends three turns per run, each with the conversation so far, to show
  prompt-cache reuse. `--max-tokens` replaces each workload's budget (per turn for `conversation`).
- **Runs.** Engines run one after another, never at the same time. An in-process model is loaded for its own turn
  and released before the next engine starts. Each workload gets one warm-up run, left out of the table's figures
  (`--json` keeps it), then `--runs` measured runs (default 3), at `--temperature` (default 0) for every engine.
  Every run's system prompt starts with a run marker, so a prompt cache shares at most the chat template's opening
  with an earlier run.
- **Table.** One per workload: median time to first token and decode tok/s (with the min–max range when runs
  differ), median prefill tok/s, median cached prompt tokens (`CACHED`), generated tokens, provenance, peak memory
  (`FOOTPRINT`, `RESIDENT`) and output match. `conversation` adds a per-turn table (`TURN`, time to first token,
  prefill tok/s, `CACHED`); its main row is the opening turn. Then the fastest decode and time to first token, and a note when the engines ran different models or
  quantizations, or Tonamox cannot confirm they match. After the tables, each engine's cold start and a legend.
  - **Server timings** are taken by `tonamox`: from the request to the first non-empty delta, then to the last,
    counting reasoning deltas (`reasoning_content` or `reasoning`) like answer deltas. Token counts come from the
    usage the server reports (`runtime`), or are estimated from text length (`estimated`). In-process runs report
    `Tonamox.lastGenerationStats`.
  - **Time to first token** is the figure to compare across engines. Prefill tok/s is prompt tokens over prefill
    time, and only MLX times prefill itself; `≈` marks the others, whose prefill is prompt tokens over the time to
    first token: llama.cpp in process (with an estimated prompt count) and servers (timed by `tonamox`, HTTP
    included). Tokens taken from a prompt cache never count toward prefill tok/s. Nothing is ranked by prefill.
  - **Cached** is the median of prompt tokens the engine took from its KV cache: exact for MLX; for servers only
    when they send `prompt_tokens_details.cached_tokens`. llama.cpp in process cannot count its reused tokens
    without a LocalLLMClient change: it shows `0` after a full prefill and `— (N B)`, the median reused prompt bytes, when
    the median run reused part of the prompt. `—` alone means unknown. Single-turn workloads reuse at most the chat template's
    opening, because every run starts with its own marker.
  - **Memory** of an in-process engine is the `tonamox` process's peak `phys_footprint` (`FOOTPRINT`) and
    `resident_size` (`RESIDENT`) during that workload's measured runs, each with its growth over the process before
    the model loaded, e.g. `3.21 GB (+2.60)`. Neither includes all of the weights: on an M1 Pro a 15.2 GB GGUF grew
    `FOOTPRINT` by 0.77 GB and `RESIDENT` by 2.96 GB, and which one counts MLX's Metal buffers has not been
    measured. So memory is not directly comparable between the two engines. A server runs in its own process and
    is not measured.
  - **Cold start** is the load time plus the warm-up run's time to first token: the wait from a cold start to the
    first token. A server's is its first request's time to first token, which includes loading the model only if
    the server had not loaded it yet.
  - **Output match** compares each engine's first measured output with the first engine's at temperature 0
    (exact, or the shared prefix in %); it is `n/a` above 0. A server's reasoning is compared as the
    `<think>…</think>` block an in-process engine streams, with the whitespace around the tags ignored, and an empty
    block counts as no reasoning (llama.cpp's server sends none for it). A note also flags an engine that reported
    far fewer prompt tokens than the others, which usually means the server cut the prompt to fit its context
    (Ollama's `num_ctx`).
- **JSON.** `--json` prints the whole report: the workloads' prompts and `runMarkerFormat`, the marker and newline
  before every system prompt, `[run {slot} {workload} {nonce}]` (`{slot}` counts a workload's runs from 0, warm-up
  first), with each engine's `runMarkerNonce`. Per engine: `loadSeconds`, `coldTimeToFirstToken`,
  `memoryBeforeLoad` and `peakMemory` (`footprintBytes`, `residentBytes`). Per workload: the `warmUpRuns` and
  measured `runs` with their outputs, the summaries of the measured runs, and `agreement`, e.g.
  `{"kind": "partial", "commonPrefixRatio": 0.82}` (`kind` is `reference`, `exact`, `partial`, `notApplicable` or
  `unavailable`). Each run carries `decodeTokensPerSecond`, (`generatedTokens` − 1) ÷ `decodeTime`, and
  `prefillTokensPerSecond`, (`promptTokens` − `cachedPromptTokens`) ÷ `promptTime`, when they exist, plus
  `cachedPromptTokens` and `cachedPromptBytes` when known and `followUps` (the later turns of `conversation`).
  Workload summaries add `cachedPromptTokens`, `cachedPromptBytes` and `followUpTurns`. The report's
  `formatVersion` is `2`; a report without it is version 1, written before the cache figures existed.
- **Exit status.** Progress goes to stderr. `0` when at least one engine produced a measured run; `1` when none did
  (every engine failed to load, or every workload failed), with the failures reported below the table; `2` for
  usage errors, among them a `--gguf` path with no file and a run with no engine left to benchmark; `130` after
  Ctrl-C, which stops the run and still prints the partial report (a second Ctrl-C quits at once).

## Local server (`tonamox serve`)

```
tonamox serve --model <id|path.gguf> [--port N] [--browser]
tonamox serve --scripted [--port N] [--browser]
```

Serves one model through the OpenAI-compatible API of [TonamoxServer]({{ '/guide/server' | relative_url }}) on
`127.0.0.1` (default port 47830) until Ctrl-C or SIGTERM.

- **No download.** `--model` takes a catalog id or a `.gguf` path, like `tonamox receipt`; a model that is not on disk
  is refused. The served instance is loaded without tools.
- **The key is never printed.** A fresh API key goes to `~/Library/Application Support/tonamox/server-key.header`
  (directory 0700, file 0600, created with `O_CREAT|O_EXCL|O_NOFOLLOW` and renamed into place) as one curl header line.
  It is valid only while the process runs. Use it with `curl -H @<file>`, so the key never appears in argv:

  ```sh
  curl -sS -H @"$HOME/Library/Application Support/tonamox/server-key.header" http://127.0.0.1:47830/v1/models
  ```

- **`--scripted`** serves a fixed five-piece reply as model `scripted`, with no model at all, for smoke tests, and
  a slower reply that opens with a `<think>` block as model `scripted-reasoning`, to see reasoning served apart.
  Six more replies exercise the chat page: `scripted-channel` (Inkling markers), `scripted-harmony` (gpt-oss
  Harmony) and `scripted-gemma` (Gemma channel), which the server splits; `scripted-lone-close` (a closing tag
  after the answer started, when a stream cannot take back the text it already sent) and `scripted-raw-think`
  (`<think>` tags the server does not split), which the page splits itself; and `scripted-code`, a Markdown reply with
  a list and a code block.
  These six report usage, so the page shows its stats line.
- **`--browser`** also serves the chat page at `http://127.0.0.1:<port>/` and opens a 120 s pairing window at start.
  The terminal plays the phone's part: each pairing request prints the requester's address, its untrusted name and the
  code to type into the page. Press Enter to open another window (one browser per window).
- Exit status: `0` after Ctrl-C or SIGTERM, `1` when the port is taken or the model is unknown, not on disk or fails to load, `2` for flag errors.

## MCP server (`tonamox-mcp`)

A separate executable, not a `tonamox` subcommand: `swift build -c release --product tonamox-mcp`, then
`tonamox-mcp --root <directory>`. It serves four on-device tools to coding agents over stdio; see
[MCP server]({{ '/guide/mcp' | relative_url }}).

## Homebrew

`tonamox` can be packaged as a prebuilt tarball (binary + `llama.framework`, co-located) for a
personal Homebrew tap.

{: .warning }
> The Homebrew tap is not published yet (`github.com/iOSDevC/homebrew-tonamox` does not resolve),
> and there is no released tarball: v0.1.0 was withdrawn. Build from source (above) to get the commands
> on this page. Once a release and the tap are live:

```sh
brew tap iOSDevC/tonamox
brew install tonamox
tonamox tools
```

See [`docs/HOMEBREW.md`](https://github.com/iOSDevC/Tonamox/blob/development/docs/HOMEBREW.md)
for the release + tap runbook (`scripts/package-cli.sh` builds the tarball).

{: .note }
> The prebuilt-tarball path is used because Homebrew's install sandbox blocks the SwiftPM
> dependency fetch. macOS arm64; the binary carries only the linker's ad-hoc signature and is not
> notarized.
