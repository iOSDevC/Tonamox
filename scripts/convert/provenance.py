"""Provenance record written next to each converted model: where the weights came from and what was produced.

Standard library only, so the tests run without the conversion venv.
"""
from __future__ import annotations

import datetime
import hashlib
import json
import re
from pathlib import Path

SCHEMA_VERSION = 1
MANIFEST_NAME = "provenance.json"
REPO_ROOT = Path(__file__).resolve().parents[2]
PINNED_RUNTIMES = REPO_ROOT / "Sources" / "TonamoxCore" / "ModelCompatibility" / "PinnedRuntimes.swift"
_LLAMA_BUILD = re.compile(r'static\s+let\s+llamaCppBuild\s*=\s*"(b\d+)"')


class ProvenanceError(Exception):
    pass


def pinned_llama_cpp_build(source: Path = PINNED_RUNTIMES) -> str:
    """The llama.cpp tag the app runs, read from PinnedRuntimes.swift so it is never duplicated."""
    match = _LLAMA_BUILD.search(source.read_text(encoding="utf-8"))
    if not match:
        raise ProvenanceError(f"No llamaCppBuild in {source.name}")
    return match.group(1)


def sha256_file(path: Path, chunk: int = 1 << 20) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(chunk), b""):
            digest.update(block)
    return digest.hexdigest()


def sha256_text(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def read_chat_template(model_dir: Path) -> str | None:
    """The chat template a Hugging Face folder carries: chat_template.jinja first (newer transformers), then
    tokenizer_config.json. A list of named templates is returned as canonical JSON so it hashes stably."""
    jinja = model_dir / "chat_template.jinja"
    if jinja.is_file():
        text = jinja.read_text(encoding="utf-8")
        return text if text.strip() else None
    config_file = model_dir / "tokenizer_config.json"
    if not config_file.is_file():
        return None
    template = json.loads(config_file.read_text(encoding="utf-8")).get("chat_template")
    if not template:
        return None
    return template if isinstance(template, str) else json.dumps(template, sort_keys=True, ensure_ascii=False)


def resolve_chat_template(template_file: Path | None, adapter_dir: Path | None,
                          base_dir: Path | None) -> tuple[str, str] | None:
    """(source, text) by priority: an explicit file, then the adapter, then the base. None when nobody has one."""
    if template_file is not None:
        return f"file:{template_file.name}", template_file.read_text(encoding="utf-8")
    for source, folder in (("adapter", adapter_dir), ("base", base_dir)):
        if folder is not None:
            text = read_chat_template(folder)
            if text:
                return source, text
    return None


def require_template_for_merge(resolved: tuple[str, str] | None, adapter_repo: str, base_repo: str) -> None:
    """A merged adapter without a template makes the runtime guess a format, which is how AWS-Sage looped."""
    if resolved is None:
        raise ProvenanceError(
            f"Neither {adapter_repo} nor {base_repo} carries a chat template; pass --chat-template-file "
            "with the format the adapter was trained on.")


def describe_file(path: Path) -> dict:
    return {"file": path.name, "sha256": sha256_file(path), "size": path.stat().st_size}


def describe_dir(path: Path) -> dict:
    files = sorted(p for p in path.rglob("*") if p.is_file())
    return {"dir": path.name,
            "files": [dict(describe_file(p), file=p.relative_to(path).as_posix()) for p in files]}


def card_licence(card: dict) -> str | None:
    return card.get("license_name") or card.get("license")


def card_base_models(card: dict) -> list[str]:
    """The repos a model card's `base_model` names (a string or a list); local paths and junk are dropped."""
    declared = card.get("base_model")
    names = [declared] if isinstance(declared, str) else declared if isinstance(declared, list) else []
    return [n for n in names if isinstance(n, str) and n.count("/") == 1 and not n.startswith((".", "/"))]


def declared_base_records(api, card: dict) -> list[dict]:
    """Licence of every base the card declares. A full fine-tune inherits these terms whatever its own card says."""
    records = []
    for repo in card_base_models(card):
        try:
            info = api.model_info(repo)
            licence = card_licence(info.card_data.to_dict() if info.card_data else {})
            records.append({"repo": repo, "license": licence})
        except Exception:  # gated, private or deleted: the licence stays unknown, never guessed
            records.append({"repo": repo, "license": None, "error": "lookup failed"})
    return records


def repo_record(repo: str | None, commit: str | None, licence: str | None, checkpoint: str | None = None,
                declared_base: list[dict] | None = None) -> dict:
    record = {"repo": repo, "commit": commit, "license": licence}
    if checkpoint is not None:
        record["checkpoint"] = checkpoint
    if declared_base:
        record["declared_base"] = declared_base
    return record


def licence_chain(manifest: dict) -> list[dict]:
    """Every licence the output inherits (base, the bases it declares, adapter, training datasets). G10 reads this;
    an entry whose licence is None blocks a shared catalogue entry until the owner resolves it."""
    chain = []

    def add(role: str, record: dict | None) -> None:
        if not record:
            return
        chain.append({"role": role, "repo": record.get("repo") or record.get("local_dir"),
                      "license": record.get("license")})
        for upstream in record.get("declared_base") or []:
            chain.append({"role": f"{role} upstream", "repo": upstream.get("repo"),
                          "license": upstream.get("license")})

    add("base", manifest.get("base"))
    add("adapter", manifest.get("adapter"))
    for source in ((manifest.get("training") or {}).get("dataset") or {}).get("sources") or []:
        chain.append({"role": "dataset", "repo": source.get("name"), "license": source.get("license")})
    return chain


def build_manifest(*, base: dict, adapter: dict | None, chat_template: tuple[str, str] | None,
                   gguf: Path | None, gguf_quant: str | None, llama_cpp_build: str,
                   mlx: Path | None, mlx_bits: int | None, smoke: dict | None,
                   training: dict | None = None, created: str | None = None) -> dict:
    """Only file names, never absolute paths: the manifest may be published next to the weights."""
    manifest = {
        "schema": SCHEMA_VERSION,
        "created": created or datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "base": base,
        "adapter": adapter,
        "chat_template": None if chat_template is None else {
            "source": chat_template[0], "sha256": sha256_text(chat_template[1])},
        "gguf": None,
        "mlx": None,
        "smoke": smoke,
    }
    if training is not None:
        manifest["training"] = training
    if gguf is not None:
        manifest["gguf"] = dict(describe_file(gguf), quant=gguf_quant, llama_cpp_build=llama_cpp_build)
    if mlx is not None:
        manifest["mlx"] = dict(describe_dir(mlx), bits=mlx_bits)
    return manifest


def write_manifest(out_dir: Path, manifest: dict) -> Path:
    target = out_dir / MANIFEST_NAME
    target.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return target


def main(argv: list[str] | None = None) -> int:
    import argparse

    parser = argparse.ArgumentParser(description="Reads a provenance.json.")
    parser.add_argument("command", choices=["licences"])
    parser.add_argument("manifest")
    args = parser.parse_args(argv)
    manifest = json.loads(Path(args.manifest).read_text(encoding="utf-8"))
    chain = licence_chain(manifest)
    for entry in chain:
        print(f"{entry['role']}\t{entry['repo']}\t{entry['license'] or 'UNKNOWN'}")
    return 1 if any(entry["license"] is None for entry in chain) else 0


if __name__ == "__main__":
    raise SystemExit(main())
