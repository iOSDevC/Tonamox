#!/usr/bin/env bash
# LoRA fine-tune on the Mac with mlx-lm, then fuse to safetensors for scripts/convert/convert_hf_apple.py.
#
#   scripts/finetune/train_mlx.sh --model <hf-id|dir> --data <dataset dir> --size <le-1b|1-2b|3-4b> --out <run dir>
#                                 [--iters N] [--dequantize] [--skip-base-test] [--dry-run]
#
# --data is a prepare_dataset.py output (train/valid/test.jsonl + dataset.json). Needs mlx_lm.lora and
# mlx_lm.fuse on PATH (the tools/convert venv). A Hugging Face base is pinned to the commit resolve_base.py reports,
# and run.json records its licence chain for the converter's provenance.json. GGUF never comes from mlx_lm.fuse --export-gguf: it covers only
# Llama-style fp16, so the fused folder goes through convert_hf_apple.py (docs/guide/finetuning.md).
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../.." && pwd -P)"

usage() {
    sed -n '4,5p' "$0" | sed 's/^# \{0,1\}//' >&2
    exit 2
}

fail() {
    echo "train_mlx: $*" >&2
    exit 1
}

model="" data="" size="" out="" iters="" dequantize=0 base_test=1 dry_run=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --model) model="${2:-}"; shift 2 ;;
        --data) data="${2:-}"; shift 2 ;;
        --size) size="${2:-}"; shift 2 ;;
        --out) out="${2:-}"; shift 2 ;;
        --iters) iters="${2:-}"; shift 2 ;;
        --dequantize) dequantize=1; shift ;;
        --skip-base-test) base_test=0; shift ;;
        --dry-run) dry_run=1; shift ;;
        -h|--help) usage ;;
        *) echo "train_mlx: unknown argument $1" >&2; usage ;;
    esac
done
[[ -n "$model" && -n "$data" && -n "$size" && -n "$out" ]] || usage

config="$script_dir/configs/$size.yaml"
[[ -f "$config" ]] || fail "no config for size '$size' (have: $(cd "$script_dir/configs" && ls *.yaml | sed 's/\.yaml//' | tr '\n' ' '))"
if [[ -n "$iters" && ! "$iters" =~ ^[1-9][0-9]*$ ]]; then
    fail "--iters must be a positive integer"
fi

[[ -d "$data" ]] || fail "dataset directory not found: $data"
data="$(cd "$data" && pwd -P)"
for name in train valid test; do
    [[ -s "$data/$name.jsonl" ]] || fail "$name.jsonl missing or empty in the dataset; run prepare_dataset.py first"
done
[[ -f "$data/dataset.json" ]] || fail "dataset.json missing; only prepare_dataset.py output is accepted"
python3 - "$data" "$config" <<'PY' || fail "dataset refuses training (see above)"
import hashlib, json, re, sys
from pathlib import Path

data, config = Path(sys.argv[1]), Path(sys.argv[2])
record = json.loads((data / "dataset.json").read_text(encoding="utf-8"))
if record.get("counts", {}).get("secret_flagged") and record.get("secrets_reviewed") is not True:
    sys.exit("secret-like examples were never reviewed")
batch = re.search(r"^batch_size:\s*(\d+)", config.read_text(), re.M)
batch = int(batch.group(1)) if batch else 1
for name in ("train", "valid", "test"):
    path = data / f"{name}.jsonl"
    expected = (record.get("files") or {}).get(name, {}).get("sha256")
    if hashlib.sha256(path.read_bytes()).hexdigest() != expected:
        sys.exit(f"{name}.jsonl does not match dataset.json; rerun prepare_dataset.py")
    # mlx_lm.lora aborts on a split smaller than one batch, after the run has started.
    lines = sum(1 for line in path.read_text(encoding="utf-8").splitlines() if line.strip())
    if lines < batch:
        sys.exit(f"{name}.jsonl has {lines} examples, fewer than batch_size {batch} in {config.name}")
PY

out="$(python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$out")"
case "$out/" in
    "$repo_root"/*) fail "runs never go into the repository; choose --out outside it" ;;
esac
mkdir -p "$out"
[[ -z "$(ls -A "$out")" ]] || fail "$out is not empty; use a new run directory"

if [[ $dry_run -eq 0 ]]; then
    for tool in mlx_lm.lora mlx_lm.fuse; do
        command -v "$tool" >/dev/null || fail "$tool not on PATH; activate the tools/convert venv"
    done
fi

train_model="$model"
if [[ $dry_run -eq 0 ]]; then
    train_model="$(python3 "$script_dir/resolve_base.py" "$model" "$out/base.json")" \
        || fail "could not resolve the base model $model"
fi

# A quantized base trains as QLoRA; llama.cpp's converter needs the fused weights dequantized.
if [[ -f "$train_model/config.json" ]] && grep -q '"quantization"' "$train_model/config.json"; then
    dequantize=1
fi

run() {
    echo "+ $*" >&2
    [[ $dry_run -eq 1 ]] || "$@"
}

lora_args=(--model "$train_model" --data "$data" -c "$config")
[[ -z "$iters" ]] || train_iters=(--iters "$iters")

if [[ $base_test -eq 1 ]]; then
    run mlx_lm.lora "${lora_args[@]}" --test --adapter-path "" 2>&1 | tee "$out/base-test.log"
fi
run mlx_lm.lora "${lora_args[@]}" --train --test --mask-prompt --fine-tune-type lora \
    --adapter-path "$out/adapters" ${train_iters[@]+"${train_iters[@]}"} 2>&1 | tee "$out/train.log"

fuse_args=(--model "$train_model" --adapter-path "$out/adapters" --save-path "$out/fused")
[[ $dequantize -eq 0 ]] || fuse_args+=(--dequantize)
run mlx_lm.fuse "${fuse_args[@]}" 2>&1 | tee "$out/fuse.log"

[[ $dry_run -eq 0 ]] || exit 0
[[ -d "$out/fused" ]] || fail "mlx_lm.fuse wrote no fused model"

python3 - "$out" "$model" "$size" "$config" "$data/dataset.json" "${iters:-}" "$dequantize" <<'PY'
import hashlib, json, re, sys
from pathlib import Path

out, model, size, config, dataset, iters, dequantize = sys.argv[1:]
out = Path(out)
dataset_record = json.loads(Path(dataset).read_text(encoding="utf-8"))

def ppl(log):
    path = out / log
    if not path.exists():
        return None
    found = re.findall(r"Test ppl ([0-9]+(?:\.[0-9]+)?)", path.read_text(errors="replace"))
    return float(found[-1]) if found else None

def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()

record = {
    # A local base is named by folder only, so no home path lands in the record.
    "model": model if not Path(model).exists() else Path(model).name,
    "size": size,
    "config": {"name": Path(config).name, "sha256": sha(config)},
    "iters_override": int(iters) if iters else None,
    "base": json.loads((out / "base.json").read_text(encoding="utf-8")),
    "dataset": {"sha256": sha(dataset), "licenses": dataset_record.get("licenses"),
                "sources": [{"name": s.get("name"), "license": s.get("license")}
                            for s in dataset_record.get("sources") or []]},
    "dequantized": dequantize == "1",
    "held_out_perplexity": {"base": ppl("base-test.log"), "tuned": ppl("train.log")},
    "fused": "fused",
}
(out / "run.json").write_text(json.dumps(record, indent=2) + "\n")
print(f"held-out perplexity: base {record['held_out_perplexity']['base']}, "
      f"tuned {record['held_out_perplexity']['tuned']}")
PY
echo "fused model: $out/fused. Next: scripts/convert/convert_hf_apple.py --training-run $out, then the gate." >&2
