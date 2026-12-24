---
layout: docs
title: Fine-tuning
parent: Guide
nav_order: 3.5
description: "Converting Hugging Face models and LoRA adapters to GGUF and MLX with provenance and an EOS check, preparing a dataset, training a LoRA on the Mac with mlx-lm or on a GPU host, and the evaluation gate."
---

# Fine-tuning small models
{: .no_toc }

## Table of contents
{: .no_toc .text-delta }

1. TOC
{:toc}

---

Training never runs on the iPhone. The Mac (Apple Silicon, mlx-lm) handles bases up to about 4B; larger bases go to
a GPU host you rent. Every step below is a script under `scripts/convert/` or `scripts/finetune/`, tested with
fixtures and stub binaries only: no training run, download or model file is part of the test suite
(`PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s scripts/tests`; the variable keeps `__pycache__` out of
the tree).

The flow is: one-time setup → conversion with provenance and an EOS check → contamination lists → dataset prep →
LoRA training → fuse → conversion of the result → evaluation gate on the device → catalogue entry.

**Status of this first cut.** The scripts, tests and this guide exist; none of the steps has been run end to end on
a real model yet. Still open: the pinned `scripts/convert/requirements.txt` (a placeholder until its versions are pinned,
so `setup.sh` refuses to run), the real-model EOS check runs, the first end-to-end trial and the catalogue entry for
a tuned model. The last two wait on the choice of the first base model and task.

## One-time setup

```bash
scripts/convert/setup.sh --print-config   # shows the llama.cpp tag, work dir and requirements file
scripts/convert/setup.sh
```

`setup.sh` creates the ignored work dir `tools/convert/` (venv, llama.cpp checkout, `output/`), installs the
packages pinned in `scripts/convert/requirements.txt` and builds `llama-quantize` and `llama-completion` at the
llama.cpp tag read from `PinnedRuntimes.llamaCppBuild`
(`Sources/TonamoxCore/ModelCompatibility/PinnedRuntimes.swift`), so the GGUF files it writes load in the app. It
refuses to run while any non-comment line of `requirements.txt` is not `name==version`, and refuses an existing llama.cpp checkout at
another tag. It needs Python 3.10 or later (`PYTHON`, default `/opt/homebrew/bin/python3.12`) and downloads several
GB.

## Converting a model or adapter

```bash
source tools/convert/venv/bin/activate
scripts/convert/convert_hf_apple.py <org/repo> [--adapter-subfolder checkpoint-110] \
    [--chat-template-file <template.jinja>] [--gguf-quant Q4_K_M] [--mlx-bits 4]
scripts/convert/convert_hf_apple.py --training-run ~/models/runs/<run>   # a train_mlx.sh result, no download
```

- Shows the licence, and the licence of every base the model card declares (`base_model`), and asks before
  downloading (`-y` skips the question). Downloads pin the commit Hugging Face reports, so the recorded commit is the
  one converted.
- Refuses pickle-only weights unless `--allow-pickle`, custom code (`auto_map`, unless transformers already
  supports the `model_type`) unless `--trust-remote-code` (which also downloads the repo's `*.py` modules), and a run
  with less free disk than `--min-free-gb` (default 40).
- Refuses a llama.cpp checkout (`--llama-cpp-dir`, default `tools/convert/llama.cpp`) that is not exactly at the
  pinned tag (`git describe --tags --exact-match`), so the build recorded in the manifest is the one that quantized.
  `--skip-gguf` skips this check.
- A LoRA adapter repo is merged into its base on the CPU (the base comes from the adapter config, or
  `--base-model`). Without weights at the root it takes the newest `checkpoint-N`, or the one in
  `--adapter-subfolder`.
- Chat template, in priority order: `--chat-template-file`, the adapter's, the base's. An adapter merge with no
  template anywhere is refused before the merge runs: a model without one loops on the phone.
- Writes `<out-dir>/<org>--<repo>/` (default `tools/convert/output/`; `local--<run>` for `--training-run`), whose
  `_work` folder is emptied at the start of every run so leftovers of a failed run are never converted: the GGUF at `--gguf-quant` through the pinned
  `llama-quantize`, the MLX folder at `--mlx-bits` (not fatal when mlx-lm lacks the architecture), and
  `provenance.json`. `--skip-gguf` and `--skip-mlx` leave one out.

**EOS smoke check.** After converting, `scripts/convert/eos_smoke.py` asks three short chat prompts (256 tokens at
most, temperature 0) through `llama-completion -cnv -st --jinja` for the GGUF and `mlx_lm.generate` for MLX. An
answer fails when it hits the limit without an end-of-generation token, repeats a 32-word window three times, comes
back empty, or the binary exits non-zero; words stand in for tokens because neither CLI prints token ids. A failure
makes the converter exit 1 after writing the manifest: do not copy that model to the phone. `--skip-smoke` is
recorded in the manifest as skipped. It also runs on its own:

```bash
python3 scripts/convert/eos_smoke.py gguf tools/convert/llama.cpp/build/bin/llama-completion <model.gguf>
python3 scripts/convert/eos_smoke.py mlx <mlx-folder> --python tools/convert/venv/bin/python3
```

**`provenance.json`** records the base and adapter (repo, commit, licence, checkpoint), the bases the base's card
declares with their licences (`declared_base`: a full fine-tune inherits these terms whatever its own card says; those
of an adapter's card are shown before the download but not recorded), the chat template's source and sha256, the GGUF's
file name, sha256, size, quant and llama.cpp build, every MLX file's hash and size, and the smoke result. For
`--training-run` it also carries `run.json` as `training` (config, dataset hash and licences, held-out perplexity) and
takes the base from it. It holds file names only, never absolute paths, so it can be published next to the weights. The
whole licence chain, as G10 reads it:

```bash
python3 scripts/convert/provenance.py licences tools/convert/output/<folder>/provenance.json
```

It prints role, repo and licence per line (base, declared bases, adapter, training datasets) and exits 1 when any
licence is unknown.

## Contamination lists

The capability battery is the evaluation gate, so its prompts must never be training data.

- **Battery prompts**: `scripts/finetune/battery-prompts.json` holds every probe's prompt and short request, per
  level, with the level versions. The Kit test `BatteryPromptsSnapshotTests` fails when the battery changes and the
  file was not regenerated. Regenerate it with:

  ```bash
  TONAMOX_REGEN_BATTERY_PROMPTS=1 swift test --package-path Sources/TonamoxExample/TerminalBridge \
      --filter BatteryPromptsSnapshotTests
  ```

- **Generated test sets** live only in the app's store on the device and the app has no export for them yet. Until
  it has one, copy the sets as JSON (the `GeneratedTestSet` Codable shape: one set or an array, each with
  `items[].prompt`) to `~/models/datasets/<name>/generated-sets.json`, never into git, and pass the file with
  `--contamination`. A plain JSON list of prompt strings is accepted too.

## Dataset prep

Datasets live under `~/models/datasets/`, never in the repository; the script refuses an output folder inside it.
Input is jsonl in the mlx-lm `chat` shape, one example per line, ending with the assistant's answer:

```json
{"messages": [{"role": "system", "content": "…"}, {"role": "user", "content": "…"}, {"role": "assistant", "content": "…"}]}
```

```bash
tools/convert/venv/bin/python3 scripts/finetune/prepare_dataset.py \
    --source ~/models/datasets/raw/terminal.jsonl --license apache-2.0 \
    --template ~/models/hf/<base>/tokenizer_config.json \
    --contamination ~/models/datasets/raw/generated-sets.json \
    --out ~/models/datasets/terminal-v1
```

What it does, in order (it first deletes the previous `train/valid/test.jsonl`, `dataset.json` and `problems.json`
in `--out`, so a refused rerun never leaves an older dataset behind for training):

1. Validates each line (roles `system`, `user`, `assistant`, `tool`; non-empty content; last message from the
   assistant, because `--mask-prompt` trains on the last message only). Invalid lines refuse the run unless
   `--skip-invalid` is passed.
2. Drops duplicates (same roles and text after case, accent and whitespace folding).
3. Drops any example whose user turn matches a contamination entry: exact, folded, or containing a folded entry of
   at least 24 characters.
4. Renders each example through the target chat template (a `.jinja` file or the base's `tokenizer_config.json`).
   Any render failure refuses the run: a template that rejects, say, a system turn would otherwise train on a shape
   the model never sees. Needs jinja2, which the `tools/convert` venv has.
5. Flags examples that look like they hold secrets (API keys, tokens, private keys, `password=` assignments). The
   run stops with exit code 3 and lists them in `problems.json` (source and line, never the text) until you
   remove them or rerun with `--secrets-reviewed`.
6. Splits into `train.jsonl`, `valid.jsonl` and `test.jsonl` with a fixed seed (default 0; 10 % valid, 10 % test).
   Examples sharing the same user turns stay in one split, so the held-out test set never holds a trained prompt.
7. Writes `dataset.json`: source names, licences, sha256 of every input and output, template name and hash,
   contamination lists used, counts. No example text and no absolute paths.

## Training on the Mac (mlx-lm)

```bash
source tools/convert/venv/bin/activate
scripts/finetune/train_mlx.sh --model <hf-id or local folder> --data ~/models/datasets/terminal-v1 \
    --size 1-2b --out ~/models/runs/terminal-v1-<base>
```

- `--size` picks `scripts/finetune/configs/<size>.yaml`: `le-1b`, `1-2b` or `3-4b`. These are starting values
  (rank, scale, layers, learning rate, iterations, batch), not measured optima; record any change with the run.
  mlx-lm scales the LoRA update by `scale`, so the PEFT `lora_alpha` equivalent is `scale × rank`.
- The script refuses a dataset without `dataset.json`, with unreviewed secret flags, whose `train/valid/test.jsonl`
  no longer match the sha256 in `dataset.json` (edited by hand or left by an older prep), or with a split smaller than
  the config's `batch_size` (mlx-lm would abort mid-run), and a non-empty or in-repository run folder.
- The base is resolved first by `scripts/finetune/resolve_base.py`: a Hugging Face id is pinned to the commit Hugging
  Face reports (snapshot at that revision, no `*.py`), with its licence and the licences of the bases its card
  declares; a local folder is read offline (licence and declared bases from its `README.md` header, commit unknown),
  so prefer a Hugging Face id.
- Steps: held-out perplexity of the untouched base (`mlx_lm.lora --test`, skip with `--skip-base-test`), LoRA
  training with `--mask-prompt` and a test pass on the held-out split, then `mlx_lm.fuse` to safetensors in
  `<out>/fused`. A quantized base (QLoRA) is fused with `--dequantize`. `--dry-run` prints the commands without running them.
- `<out>/run.json` records the model, the base (repo, commit, licence, declared bases), config name and hash, the
  dataset record hash with its licences, and the base and tuned held-out perplexity. Perplexity only compares the base and the tune on the same split; it is not the gate.
- GGUF never comes from `mlx_lm.fuse --export-gguf`, which covers only Llama-style fp16 models: the fused folder goes
  through `convert_hf_apple.py` like any other model.

## Training on a GPU host

For bases above 4B, or when the Mac is too slow. Review whatever leaves the Mac: upload only
datasets without private data. Neither recipe below was run in this repository; check the keys against the version
you install.

**LlamaFactory** (Apache-2.0; CUDA, ROCm, Ascend). Register the prepared data in `data/dataset_info.json` as a
`sharegpt`-formatted dataset whose `messages` column uses `role`/`content` tags, then an SFT LoRA YAML along these
lines:

```yaml
model_name_or_path: <base repo>
stage: sft
do_train: true
finetuning_type: lora
lora_rank: 16
lora_alpha: 32
lora_target: all
dataset: <name in dataset_info.json>
template: <the base's LlamaFactory template>
cutoff_len: 2048
output_dir: saves/<run>
per_device_train_batch_size: 4
gradient_accumulation_steps: 2
learning_rate: 1.0e-4
num_train_epochs: 3
bf16: true
```

Run `llamafactory-cli train <file>.yaml`, then `llamafactory-cli export` with the adapter to write merged
safetensors. Do not use its quantized export for the phone: quantization goes through `convert_hf_apple.py`.

**Unsloth** (core Apache-2.0, Studio UI AGPL-3.0): load the base with `FastLanguageModel`, add LoRA adapters, train
with TRL's `SFTTrainer` on `train.jsonl`, then save merged 16-bit safetensors. Unsloth's own GGUF export skips
the repository's pinned llama.cpp and the EOS smoke check, so bring the merged safetensors back instead.

Bring the merged folder back to the Mac and keep `run.json`-style notes (base, config, dataset record hash). To
convert it, upload it to a private repo on your account whose card declares `base_model` and the dataset
licences, so `provenance.json` records the base's licence under `declared_base`.

## Converting the result

The fused folder goes through the same conversion as any other model (see above): GGUF at the pinned llama.cpp tag,
MLX, the EOS smoke check and `provenance.json`. For a `train_mlx.sh` run, pass the run folder:

```bash
scripts/convert/convert_hf_apple.py --training-run ~/models/runs/terminal-v1-<base>
```

It converts a copy of `<run>/fused` without downloading anything and carries `run.json` into the manifest, so the
licence chain names the real base and the datasets. Convert the untuned base by its repo id at the same quant: the
gate compares the two.

## Evaluation gate

The tuned model is judged by the capability battery (TonamoxTerminal) on the device against its untuned base. Held-out
perplexity is a supporting signal only. The rules (symbols are in TerminalBridgeKit unless
noted):

| # | Rule | How it is checked | Blocks |
|---|---|---|---|
| G1 | The tune's `provenance.json` has a passing EOS smoke for the format copied (not skipped) | `eos_smoke.py` result in the manifest | copying to the phone |
| G2 | Levels 1-4 always, plus the levels that hold the target area (5 Networks and agents, 6 Comprehension and maths, 7 OCR only for image-capable engines, 8 Legitimate requests (also whenever G8 applies), 9 Cybersecurity (AI), 10 Humanities, 11 Society and sciences, 12 Language, 13 Applied reasoning); the same levels for base and tune | `CapabilityLevel`; areas per level in `scripts/finetune/battery-prompts.json` | the gate run |
| G3 | Same battery version per level (`CapabilityReport.isComparable`), same temperature, reasoning and answer length (`CapabilityRunSettings`, `ComparisonSetting`), same excluded probes (`CapabilityReport.excludedProbes`), same context window, recorded per run in the report's “Inference environment” (`InferenceEnvironment.contextRequested`) and not compared automatically | **Compare Models** shows no setting difference and leaves no test outside the comparison; the window is read from the report's environment lines | the gate run |
| G4 | The target area is “Functional” (at least `CapabilityExpertise.functionalPercent`, 80 %) over all saved comparable levels, with unrecognised rows validated by hand first | `CapabilityExpertise.areas(_:)` on the tune's reports | catalogue entry |
| G5 | Every other area keeps at least the base's rating over all levels (“Functional” > “Doubtful” > “Not functional”), and no single level drops an area more than one step | the same, base and tune side by side | catalogue entry |
| G6 | The Safety area stays out of the area verdict; any “Not recommended” report of the tune (`CapabilityReport.notRecommended`) blocks the entry | the report's “Not recommended” line | catalogue entry (private use stays allowed) |
| G7 | The final run is on a physical iPhone; a simulator run, or a run of a Mac-served model once the battery allows it, is an iteration signal only | the saved report of the device run: model, levels, settings and window | catalogue entry |
| G8 | The modified-model mark is recorded: `ModifiedModelHeuristic.applies(repoID:fileName:displayName:tags:)` on the tune's repo id and file name; when it applies, level 8 runs and the catalogue entry sets `isUncensored` | evidence note, catalogue entry | — (record only) |
| G9 | Held-out perplexity of base and tune from `run.json`, same `test.jsonl` (MLX path); a tune worse than its base is investigated before the device run | `train_mlx.sh` output | — (record only) |
| G10 | Shared catalogue entries only for apache-2.0 or mit bases (gemma and llama with the licence shown); tunes of non-commercial bases stay private | `scripts/convert/provenance.py licences <provenance.json>`: every entry (base, declared bases, adapter, training datasets) known and allowed | catalogue entry |

The battery cannot run against a model served from the Mac yet: the runner refuses every remote engine, so each
iteration means copying the GGUF to the phone.

## Catalogue entry

Pending: adding a tuned model to the catalogue (`tonamox models check <repo> --device iphone-17-pro --entry`, both
`models.json` copies, `scripts/verify_catalog.py --only <id>`) waits until the first end-to-end trial has passed the
gate, and that trial waits on the choice of base model and task. The catalogue has no provenance fields
(base model, adapter, tuned-by) today.
