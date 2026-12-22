#!/usr/bin/env python3
"""Resolve the base model train_mlx.sh trains on: commit, licence and the bases its card declares.

    python3 scripts/finetune/resolve_base.py <hf-id|local dir> <record.json>

Prints the path to train on (for a Hugging Face id, a snapshot pinned to the commit recorded) and writes the base
record that run.json and the converter's provenance.json carry. A local folder is read offline: its licence comes
from README.md front matter, its commit stays unknown.
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "convert"))
import provenance  # noqa: E402

# mlx-lm's own download list without "*.py": custom model code is never fetched for training.
PATTERNS = ["*.json", "*.safetensors", "tokenizer.model", "*.tiktoken", "*.txt", "*.jinja"]
_FRONT_MATTER = re.compile(r"\A---\n(.*?)\n---", re.S)


def front_matter(readme: Path) -> dict:
    """license and base_model from a model card's YAML header; a small reader, since PyYAML may be absent."""
    if not readme.is_file():
        return {}
    match = _FRONT_MATTER.match(readme.read_text(encoding="utf-8", errors="replace"))
    if not match:
        return {}
    card: dict = {}
    key = None
    for line in match.group(1).splitlines():
        item = re.match(r"^\s*-\s+(.+)$", line)
        if item and key:
            card.setdefault(key, [])
            if isinstance(card[key], list):
                card[key].append(item.group(1).strip().strip("'\""))
            continue
        pair = re.match(r"^([A-Za-z_]+):\s*(.*)$", line)
        if pair:
            key, value = pair.group(1), pair.group(2).strip().strip("'\"")
            if value:
                card[key] = value
    return card


def resolve_local(folder: Path) -> tuple[str, dict]:
    card = front_matter(folder / "README.md")
    declared = [{"repo": repo, "license": None} for repo in provenance.card_base_models(card)]
    record = provenance.repo_record(None, None, provenance.card_licence(card), None, declared)
    record["local_dir"] = folder.name
    return str(folder), record


def resolve_hub(repo: str, api, download) -> tuple[str, dict]:
    info = api.model_info(repo)
    card = info.card_data.to_dict() if info.card_data else {}
    record = provenance.repo_record(repo, info.sha, provenance.card_licence(card), None,
                                    provenance.declared_base_records(api, card))
    path = download(repo, revision=info.sha, allow_patterns=PATTERNS)
    return str(path), record


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print(__doc__.strip().splitlines()[2].strip(), file=sys.stderr)
        return 2
    model, target = argv
    if Path(model).is_dir():
        path, record = resolve_local(Path(model).resolve())
    else:
        try:
            from huggingface_hub import HfApi, snapshot_download
        except ImportError:
            print("huggingface_hub is missing; activate the tools/convert venv", file=sys.stderr)
            return 1
        path, record = resolve_hub(model, HfApi(), snapshot_download)
    Path(target).write_text(json.dumps(record, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"base {record.get('repo') or record.get('local_dir')}: licence {record['license'] or 'unknown'}, "
          f"commit {record['commit'] or 'unknown'}", file=sys.stderr)
    for upstream in record.get("declared_base") or []:
        print(f"  declared base {upstream['repo']}: licence {upstream['license'] or 'unknown'}", file=sys.stderr)
    print(path)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
