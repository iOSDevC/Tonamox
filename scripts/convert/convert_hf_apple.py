#!/usr/bin/env python3
"""Convert a Hugging Face model, or a LoRA adapter merged onto its base, to GGUF and MLX for Tonamox on iPhone.

    scripts/convert/setup.sh                       # once: venv + llama.cpp in tools/convert/ (ignored work dir)
    source tools/convert/venv/bin/activate
    python scripts/convert/convert_hf_apple.py <org/repo> [--base-model <org/base>] [--gguf-quant Q4_K_M]
    python scripts/convert/convert_hf_apple.py --training-run <train_mlx.sh run dir>

Outputs go to tools/convert/output/<org>--<repo>/ (local--<run> for a training run), with provenance.json (sources, commits, licences, chat template, file
hashes, EOS smoke result). Exits 1 when the smoke check fails, after writing the manifest.
"""
from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import sys
from pathlib import Path

import eos_smoke
import provenance

HERE = Path(__file__).resolve().parent
WORK_DIR = provenance.REPO_ROOT / "tools" / "convert"
# Weights only as safetensors: pickled .bin files can run code when loaded.
SAFE_PATTERNS = ["*.safetensors", "*.safetensors.index.json", "*.json", "*.model", "*.tiktoken", "*.txt",
                 "tokenizer*", "*.jinja"]
# A tokenizer_config.json alone is not a tokenizer: the vocabulary is in one of these.
TOKENIZER_FILES = ("tokenizer.json", "tokenizer.model")


def run(cmd: list[str], step: str, fatal: bool = True) -> bool:
    print(f"\n[*] {step}\n    $ {' '.join(cmd)}")
    code = subprocess.run(cmd).returncode
    if code == 0:
        return True
    print(f"[!] Falló «{step}» (código {code}).", file=sys.stderr)
    if fatal:
        sys.exit(code)
    return False


def repo_files(api, repo_id: str) -> list[str]:
    try:
        return api.list_repo_files(repo_id)
    except Exception as error:  # gated, private, or missing
        sys.exit(f"[!] No se pudo listar {repo_id}: {error}\n    Si tiene licencia, acéptala en la web y ejecuta: hf auth login")


def show_license(api, repo_id: str, assume_yes: bool) -> tuple[str | None, str | None, list[dict]]:
    """Shows the licence of the repo and of every base its card declares, asks before downloading, and returns
    (licence, commit, declared bases) so the download pins that commit."""
    info = api.model_info(repo_id)
    card = info.card_data.to_dict() if info.card_data else {}
    licence = provenance.card_licence(card)
    declared = provenance.declared_base_records(api, card)
    print(f"[*] {repo_id}: licencia {licence or 'no declarada'} (commit {info.sha})")
    for upstream in declared:
        print(f"    base declarada {upstream['repo']}: licencia {upstream['license'] or 'desconocida'}")
    if not assume_yes and input("    ¿Continuar con la descarga? [s/N] ").strip().lower() not in ("s", "si", "sí", "y"):
        sys.exit("Cancelado.")
    return licence, info.sha, declared


def require_safetensors(files: list[str], repo_id: str, allow_pickle: bool,
                        trust_remote_code: bool = False) -> list[str]:
    patterns = list(SAFE_PATTERNS)
    # auto_map names modules that transformers loads from the local folder, so they must be downloaded too.
    if trust_remote_code:
        patterns.append("*.py")
    if any(f.endswith(".safetensors") for f in files):
        return patterns
    if not allow_pickle:
        sys.exit(f"[!] {repo_id} solo publica pesos .bin (pickle). Revisa el repo y vuelve con --allow-pickle.")
    return patterns + ["*.bin"]


def check_no_remote_code(directory: Path, trust_remote_code: bool) -> None:
    config_file = directory / "config.json"
    if not config_file.exists() or trust_remote_code:
        return
    config = json.loads(config_file.read_text())
    if "auto_map" not in config:
        return
    from transformers import CONFIG_MAPPING

    # Older repos (Falcon) still declare their own code although transformers now ships the architecture.
    if config.get("model_type") in CONFIG_MAPPING:
        print(f"[*] El repo declara código propio, pero transformers ya soporta «{config['model_type']}»: no se usa.")
        return
    sys.exit("[!] El modelo pide código propio (auto_map). Revísalo y vuelve con --trust-remote-code.")


def check_disk(path: Path, needed_gb: float) -> None:
    free_gb = shutil.disk_usage(path).free / 1e9
    if free_gb < needed_gb:
        sys.exit(f"[!] Hacen falta unos {needed_gb:.0f} GB libres y hay {free_gb:.0f} GB.")


def adapter_weights_dir(adapter_dir: Path, subfolder: str | None) -> Path:
    """The folder holding adapter_model.*: the repo root, `subfolder`, or the newest checkpoint-N when the root has none."""
    def has_weights(folder: Path) -> bool:
        return any(folder.glob("adapter_model.*"))

    if subfolder:
        chosen = adapter_dir / subfolder
        if not has_weights(chosen):
            sys.exit(f"[!] {subfolder} no tiene adapter_model.*")
        return chosen
    if has_weights(adapter_dir):
        return adapter_dir
    checkpoints = sorted((p for p in adapter_dir.glob("checkpoint-*") if has_weights(p)),
                         key=lambda p: int(p.name.split("-")[-1]) if p.name.split("-")[-1].isdigit() else -1)
    if not checkpoints:
        sys.exit("[!] El repo no publica pesos del adaptador (adapter_model.*).")
    print(f"[*] La raíz no tiene pesos del adaptador; uso {checkpoints[-1].name}")
    return checkpoints[-1]


def prepare(args, api, work: Path) -> dict:
    """Downloads (and merges) the model. Returns hf_dir plus the base/adapter records and the chat template."""
    from huggingface_hub import snapshot_download

    template_file = Path(args.chat_template_file) if args.chat_template_file else None
    files = repo_files(api, args.repo_id)
    licence, commit, declared = show_license(api, args.repo_id, args.yes)
    merged = work / "hf"
    if "adapter_config.json" not in files:
        patterns = require_safetensors(files, args.repo_id, args.allow_pickle, args.trust_remote_code)
        print(f"[*] Modelo completo: descargando {args.repo_id}")
        snapshot_download(args.repo_id, local_dir=merged, allow_patterns=patterns, revision=commit)
        check_no_remote_code(merged, args.trust_remote_code)
        return {"hf_dir": merged, "base": provenance.repo_record(args.repo_id, commit, licence, None, declared),
                "adapter": None, "template": provenance.resolve_chat_template(template_file, None, merged)}

    adapter_dir = work / "adapter"
    snapshot_download(args.repo_id, local_dir=adapter_dir, revision=commit,
                      allow_patterns=require_safetensors(files, args.repo_id, args.allow_pickle,
                                                         args.trust_remote_code))
    weights_dir = adapter_weights_dir(adapter_dir, args.adapter_subfolder)
    base_id = args.base_model or json.loads((adapter_dir / "adapter_config.json").read_text()).get(
        "base_model_name_or_path")
    if not base_id or base_id.startswith((".", "/")) or base_id.count("/") != 1:
        sys.exit(f"[!] El adaptador apunta a una base no válida ({base_id!r}). Indícala con --base-model <org/modelo>.")
    base_files = repo_files(api, base_id)
    base_licence, base_commit, base_declared = show_license(api, base_id, args.yes)
    base_dir = work / "base"
    snapshot_download(base_id, local_dir=base_dir, revision=base_commit,
                      allow_patterns=require_safetensors(base_files, base_id, args.allow_pickle,
                                                         args.trust_remote_code))
    check_no_remote_code(base_dir, args.trust_remote_code)
    template = provenance.resolve_chat_template(template_file, adapter_dir, base_dir)
    try:
        provenance.require_template_for_merge(template, args.repo_id, base_id)
    except provenance.ProvenanceError as error:
        sys.exit(f"[!] {error}")

    import torch
    from peft import PeftModel
    from transformers import AutoConfig, AutoModelForCausalLM, AutoTokenizer

    config = AutoConfig.from_pretrained(base_dir, trust_remote_code=args.trust_remote_code)
    dtype = getattr(config, "torch_dtype", None) or torch.float16
    if isinstance(dtype, str):
        dtype = getattr(torch, dtype)
    print(f"[*] Fusionando el LoRA sobre {base_id} en CPU ({dtype})")
    # The adapter's tokenizer wins when it ships one: fine-tunes often add tokens.
    tokenizer_source = adapter_dir if any((adapter_dir / f).exists() for f in TOKENIZER_FILES) else base_dir
    tokenizer = AutoTokenizer.from_pretrained(tokenizer_source, trust_remote_code=args.trust_remote_code)
    model = AutoModelForCausalLM.from_pretrained(base_dir, torch_dtype=dtype, device_map="cpu",
                                                 low_cpu_mem_usage=True, trust_remote_code=args.trust_remote_code)
    if len(tokenizer) != model.get_input_embeddings().weight.shape[0]:
        model.resize_token_embeddings(len(tokenizer))
    model = PeftModel.from_pretrained(model, weights_dir).merge_and_unload()
    merged.mkdir(parents=True, exist_ok=True)
    model.save_pretrained(merged, safe_serialization=True)
    tokenizer.save_pretrained(merged)
    checkpoint = None if weights_dir == adapter_dir else weights_dir.relative_to(adapter_dir).as_posix()
    return {"hf_dir": merged, "base": provenance.repo_record(base_id, base_commit, base_licence, None, base_declared),
            "adapter": provenance.repo_record(args.repo_id, commit, licence, checkpoint), "template": template}


def prepare_training_run(run_dir: Path, work: Path, template_file: Path | None, trust_remote_code: bool) -> dict:
    """A train_mlx.sh run: converts <run>/fused without any download and carries run.json forward, so the manifest
    names the real base (repo, commit, licence) and the dataset licences instead of an upload repo."""
    run_file = run_dir / "run.json"
    fused = run_dir / "fused"
    if not run_file.is_file() or not (fused / "config.json").is_file():
        sys.exit(f"[!] {run_dir.name} no es una ejecución de train_mlx.sh (faltan run.json o fused/config.json).")
    run_record = json.loads(run_file.read_text(encoding="utf-8"))
    base = run_record.get("base")
    if not isinstance(base, dict) or not (base.get("repo") or base.get("local_dir")):
        sys.exit(f"[!] {run_file.name} no registra la base (base.repo); repite el entrenamiento con train_mlx.sh actual.")
    merged = work / "hf"
    # A copy, so the template written below never changes the run's own fused folder.
    shutil.copytree(fused, merged)
    check_no_remote_code(merged, trust_remote_code)
    training = {k: v for k, v in run_record.items() if k not in ("base", "fused")}
    training["run"] = run_dir.name
    return {"hf_dir": merged, "base": base, "adapter": None, "training": training,
            "template": provenance.resolve_chat_template(template_file, None, merged)}


def fix_falcon_kv_heads(hf_dir: Path) -> None:
    """transformers saves num_kv_heads = num_attention_heads for multi-query Falcon (7B), which has one KV head."""
    config_file = hf_dir / "config.json"
    config = json.loads(config_file.read_text())
    if (config.get("model_type") == "falcon" and config.get("multi_query")
            and not config.get("new_decoder_architecture") and config.get("num_kv_heads", 1) != 1):
        config["num_kv_heads"] = 1
        config_file.write_text(json.dumps(config, indent=2))
        print("[*] Falcon multi-query: num_kv_heads = 1")


def set_chat_template(hf_dir: Path, template: str, label: str) -> None:
    """Writes the template into tokenizer_config.json, which both the GGUF converter and mlx-lm carry over."""
    config_file = hf_dir / "tokenizer_config.json"
    config = json.loads(config_file.read_text()) if config_file.exists() else {}
    config["chat_template"] = template
    config_file.write_text(json.dumps(config, indent=2, ensure_ascii=False))
    (hf_dir / "chat_template.jinja").unlink(missing_ok=True)
    print(f"[*] Plantilla de chat: {label}")


def apply_chat_template(hf_dir: Path, template: tuple[str, str] | None) -> None:
    """Makes the folder carry the template recorded in the manifest (e.g. the base's, when the adapter's tokenizer
    replaced it with none)."""
    if template is None:
        print("[!] El modelo no trae plantilla de chat: el GGUF dependerá de la que adivine el runtime.",
              file=sys.stderr)
        return
    source, text = template
    if provenance.read_chat_template(hf_dir) != text:
        set_chat_template(hf_dir, text, source)


def to_gguf(hf_dir: Path, out: Path, name: str, llama: Path, quant: str, keep: bool) -> Path:
    script = llama / "convert_hf_to_gguf.py"
    quantize = llama / "build" / "bin" / "llama-quantize"
    if not script.exists() or not quantize.exists():
        sys.exit(f"[!] Falta llama.cpp compilado en {llama}. Ejecuta scripts/convert/setup.sh.")
    f16 = out / f"{name}-F16.gguf"
    target = out / f"{name}-{quant.upper()}.gguf"
    run([sys.executable, str(script), str(hf_dir), "--outfile", str(f16), "--outtype", "f16"], "GGUF F16")
    run([str(quantize), str(f16), str(target), quant.upper()], f"Cuantizando GGUF a {quant.upper()}")
    if not keep:
        f16.unlink(missing_ok=True)
    print(f"[+] GGUF: {target} ({target.stat().st_size / 1e9:.2f} GB)")
    return target


def to_mlx(hf_dir: Path, out: Path, name: str, bits: int) -> Path | None:
    target = out / f"{name}-mlx-{bits}bit"
    shutil.rmtree(target, ignore_errors=True)
    # Not fatal: mlx-lm (and mlx-swift-lm on iPhone) support fewer architectures than llama.cpp.
    if run([sys.executable, "-m", "mlx_lm.convert", "--hf-path", str(hf_dir), "--mlx-path", str(target),
            "-q", "--q-bits", str(bits)], f"MLX {bits}-bit", fatal=False):
        print(f"[+] MLX: {target}")
        return target
    return None


def smoke(gguf: Path | None, mlx: Path | None, llama: Path, skip: bool) -> dict:
    if skip:
        return {"skipped": True}
    result = {}
    if gguf is not None:
        binary = llama / "build" / "bin" / "llama-completion"
        if binary.exists():
            print("\n[*] Prueba de EOS (GGUF)")
            result["gguf"] = eos_smoke.smoke_gguf(binary, gguf)
        else:
            result["gguf"] = {"passed": False, "error": "llama-completion missing: run scripts/convert/setup.sh"}
    if mlx is not None:
        print("\n[*] Prueba de EOS (MLX)")
        result["mlx"] = eos_smoke.smoke_mlx(sys.executable, mlx)
    return result


def smoke_failures(result: dict) -> list[str]:
    return [kind for kind, outcome in result.items() if isinstance(outcome, dict) and not outcome.get("passed")]


def output_layout(out_dir: Path, label: str) -> tuple[Path, Path]:
    """(out, work) for one source. The org stays in the folder name so two orgs never share outputs, and the work
    folder starts empty: snapshot_download only adds files, so leftovers from a failed run would be converted
    under the new run's provenance."""
    out = out_dir.resolve() / label
    work = out / "_work"
    shutil.rmtree(work, ignore_errors=True)
    out.mkdir(parents=True, exist_ok=True)
    return out, work


def checked_llama_build(llama: Path, pinned: str) -> str:
    """The tag of the llama.cpp checkout that will quantize, which must be the one the app runs."""
    try:
        done = subprocess.run(["git", "-C", str(llama), "describe", "--tags", "--exact-match"],
                              capture_output=True, text=True, timeout=30)
        tag = done.stdout.strip() if done.returncode == 0 else None
    except (OSError, subprocess.SubprocessError):
        tag = None
    if tag != pinned:
        sys.exit(f"[!] llama.cpp en {llama} está en {tag or 'un commit sin etiqueta'} y la app usa {pinned}. "
                 "Usa scripts/convert/setup.sh o un checkout en esa etiqueta.")
    return tag


def finish(out: Path, work: Path, manifest: dict, keep_intermediates: bool) -> Path:
    """Writes the manifest, then exits 1 when an EOS smoke check failed, so the record exists either way."""
    manifest_file = provenance.write_manifest(out, manifest)
    if not keep_intermediates:
        shutil.rmtree(work, ignore_errors=True)
    print(f"[+] Procedencia: {manifest_file}")
    failed = smoke_failures(manifest.get("smoke") or {})
    if failed:
        sys.exit(f"[!] La prueba de EOS falló ({', '.join(failed)}): el modelo no se detiene solo o se repite. "
                 "No lo copies al iPhone; revisa la plantilla de chat.")
    return manifest_file


def main() -> None:
    if sys.version_info < (3, 10):
        sys.exit("Se necesita Python 3.10 o posterior: activa tools/convert/venv.")
    parser = argparse.ArgumentParser(description="Convierte un modelo o LoRA de Hugging Face a GGUF y MLX.")
    parser.add_argument("repo_id", nargs="?", help="org/repo en Hugging Face")
    parser.add_argument("--training-run", help="carpeta de una ejecución de train_mlx.sh (convierte <run>/fused)")
    parser.add_argument("--base-model", help="org/modelo base cuando el adaptador apunta a una ruta local")
    parser.add_argument("--adapter-subfolder", help="subcarpeta con adapter_model.* (p. ej. checkpoint-110)")
    parser.add_argument("--chat-template-file", help="plantilla Jinja para el GGUF y MLX")
    parser.add_argument("--out-dir", default=str(WORK_DIR / "output"))
    parser.add_argument("--llama-cpp-dir", default=str(WORK_DIR / "llama.cpp"))
    parser.add_argument("--gguf-quant", default="Q4_K_M")
    parser.add_argument("--mlx-bits", type=int, default=4)
    parser.add_argument("--skip-gguf", action="store_true")
    parser.add_argument("--skip-mlx", action="store_true")
    parser.add_argument("--skip-smoke", action="store_true", help="no ejecutar la prueba de EOS (queda anotado)")
    parser.add_argument("--keep-intermediates", action="store_true", help="conserva la carpeta HF y el GGUF F16")
    parser.add_argument("--min-free-gb", type=float, default=40, help="espacio libre mínimo antes de empezar")
    parser.add_argument("--allow-pickle", action="store_true", help="acepta pesos .bin (pickle)")
    parser.add_argument("--trust-remote-code", action="store_true", help="permite el código propio del repo")
    parser.add_argument("-y", "--yes", action="store_true", help="no preguntar tras mostrar la licencia")
    args = parser.parse_args()
    if bool(args.repo_id) == bool(args.training_run):
        sys.exit("[!] Indica org/repo o --training-run <carpeta>, no ambos.")
    if args.repo_id and args.repo_id.count("/") != 1:
        sys.exit("[!] Usa el formato org/repo.")

    llama = Path(args.llama_cpp_dir).resolve()
    pinned = provenance.pinned_llama_cpp_build()
    llama_build = None if args.skip_gguf else checked_llama_build(llama, pinned)
    if args.training_run:
        run_dir = Path(args.training_run).expanduser().resolve()
        name = run_dir.name
        out, work = output_layout(Path(args.out_dir), f"local--{name}")
    else:
        name = args.repo_id.split("/")[1]
        out, work = output_layout(Path(args.out_dir), args.repo_id.replace("/", "--"))
    check_disk(out, args.min_free_gb)

    if args.training_run:
        template_file = Path(args.chat_template_file) if args.chat_template_file else None
        prepared = prepare_training_run(run_dir, work, template_file, args.trust_remote_code)
    else:
        from huggingface_hub import HfApi

        prepared = prepare(args, HfApi(), work)
    hf_dir = prepared["hf_dir"]
    fix_falcon_kv_heads(hf_dir)
    apply_chat_template(hf_dir, prepared["template"])
    gguf = None if args.skip_gguf else to_gguf(hf_dir, out, name, llama, args.gguf_quant, args.keep_intermediates)
    mlx = None if args.skip_mlx else to_mlx(hf_dir, out, name, args.mlx_bits)
    smoke_result = smoke(gguf, mlx, llama, args.skip_smoke)
    manifest = provenance.build_manifest(
        base=prepared["base"], adapter=prepared["adapter"], chat_template=prepared["template"],
        gguf=gguf, gguf_quant=args.gguf_quant.upper(), llama_cpp_build=llama_build,
        mlx=mlx, mlx_bits=args.mlx_bits, smoke=smoke_result, training=prepared.get("training"))
    finish(out, work, manifest, args.keep_intermediates)
    print(f"\n[✓] Archivos en {out}\n    Para probar el GGUF en el iPhone, cópialo a Archivos › En mi iPhone › "
          "Tonamox Remote › Modelos, o impórtalo con «+» en Explorar modelos.")


if __name__ == "__main__":
    main()
