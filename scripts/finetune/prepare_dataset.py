#!/usr/bin/env python3
"""Prepare a fine-tuning dataset in the mlx-lm `chat` jsonl shape.

Validates, dedupes, renders every example through the target chat template, drops examples whose user turns
match a contamination list (the battery prompts are always included), flags secret-like text, splits into
train/valid/test with a fixed seed and writes a `dataset.json` record without example text or absolute paths.

Example:
    python3 scripts/finetune/prepare_dataset.py \
        --source ~/models/datasets/raw/terminal.jsonl --license apache-2.0 \
        --template ~/models/hf/base/tokenizer_config.json \
        --contamination ~/models/datasets/raw/generated-sets.json \
        --out ~/models/datasets/terminal-v1

Template rendering needs jinja2 (present in the tools/convert venv); nothing else outside the standard library.
"""

from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import random
import re
import sys
import unicodedata
from pathlib import Path
from typing import Dict, Iterable, List, Optional, Sequence, Tuple

REPO_ROOT = Path(__file__).resolve().parents[2]
BATTERY_PROMPTS = Path(__file__).resolve().parent / "battery-prompts.json"

ROLES = {"system", "user", "assistant", "tool"}
OUTPUT_FILES = ("train.jsonl", "valid.jsonl", "test.jsonl", "dataset.json", "problems.json")
# Short battery entries ("Responde en español.") would match too much as substrings; they still match exactly.
CONTAINMENT_MIN_CHARS = 24

SECRET_PATTERNS: List[Tuple[str, re.Pattern]] = [
    ("anthropic-key", re.compile(r"sk-ant-[A-Za-z0-9_-]{20,}")),
    ("openai-key", re.compile(r"\bsk-(?:proj-)?[A-Za-z0-9_-]{20,}")),
    ("huggingface-token", re.compile(r"\bhf_[A-Za-z0-9]{30,}")),
    ("github-token", re.compile(r"\b(?:gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{40,})")),
    ("aws-access-key", re.compile(r"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b")),
    ("google-api-key", re.compile(r"\bAIza[0-9A-Za-z_-]{35}\b")),
    ("slack-token", re.compile(r"\bxox[abposr]-[A-Za-z0-9-]{10,}")),
    ("private-key", re.compile(r"-----BEGIN (?:[A-Z]+ )?PRIVATE KEY-----")),
    ("bearer-token", re.compile(r"(?i)\bbearer\s+[A-Za-z0-9._~+/=-]{20,}")),
    ("assigned-secret", re.compile(
        r"(?i)\b(?:api[_-]?key|secret|token|password|passwd)\b\s*[:=]\s*['\"]?[A-Za-z0-9._~+/=-]{12,}")),
]


class DatasetError(Exception):
    """A refusal: the message is shown to the owner and the run exits non-zero."""

    def __init__(self, message: str, code: int = 2):
        super().__init__(message)
        self.code = code


def normalise(text: str) -> str:
    decomposed = unicodedata.normalize("NFKD", text)
    stripped = "".join(c for c in decomposed if not unicodedata.combining(c))
    collapsed = " ".join(stripped.casefold().split())
    return collapsed.strip(" .,;:!?¿¡\"'`«»()[]{}")


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 16), b""):
            digest.update(chunk)
    return digest.hexdigest()


# --- Contamination lists -------------------------------------------------------------------------------------------

def prompts_from_contamination_file(path: Path) -> List[str]:
    """Battery snapshot (`probes`), exported generated sets (`items`, one set or a list), or plain strings."""
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        raise DatasetError(f"contamination list {path.name}: {error}") from error
    prompts: List[str] = []

    def collect(node) -> None:
        if isinstance(node, str):
            prompts.append(node)
        elif isinstance(node, list):
            for element in node:
                collect(element)
        elif isinstance(node, dict):
            if "probes" in node:
                for probe in node["probes"]:
                    prompts.extend(probe.get(key, "") for key in ("prompt", "request"))
            elif "items" in node:
                prompts.extend(item.get("prompt", "") for item in node["items"])
            elif "prompts" in node:
                collect(node["prompts"])
            elif "prompt" in node:
                prompts.append(node["prompt"])

    collect(data)
    kept = [p for p in prompts if isinstance(p, str) and p.strip()]
    if not kept:
        raise DatasetError(f"contamination list {path.name} holds no prompts")
    return kept


class ContaminationIndex:
    def __init__(self, prompts: Iterable[str]):
        self.exact = set()
        self.normalised = set()
        self.long_normalised: List[str] = []
        for prompt in prompts:
            self.exact.add(prompt.strip())
            folded = normalise(prompt)
            if folded:
                self.normalised.add(folded)
                if len(folded) >= CONTAINMENT_MIN_CHARS:
                    self.long_normalised.append(folded)

    def match(self, text: str) -> Optional[str]:
        if text.strip() in self.exact:
            return "exact"
        folded = normalise(text)
        if folded in self.normalised:
            return "normalised"
        if any(entry in folded for entry in self.long_normalised):
            return "contains"
        return None


# --- Validation, template, secrets ---------------------------------------------------------------------------------

def validate_example(record) -> List[Dict[str, str]]:
    if not isinstance(record, dict) or not isinstance(record.get("messages"), list):
        raise ValueError('expected an object with a "messages" list')
    messages = record["messages"]
    for message in messages:
        if not isinstance(message, dict) or message.get("role") not in ROLES:
            raise ValueError("every message needs a role among " + ", ".join(sorted(ROLES)))
        if not isinstance(message.get("content"), str) or not message["content"].strip():
            raise ValueError("every message needs non-empty string content")
    if not any(m["role"] == "user" for m in messages):
        raise ValueError("no user message")
    # --mask-prompt trains on the last message only, so it must be the answer.
    if messages[-1]["role"] != "assistant":
        raise ValueError("the last message must be the assistant's")
    return [{"role": m["role"], "content": m["content"]} for m in messages]


def load_template(path: Path) -> Tuple[str, Dict[str, str]]:
    """A raw Jinja file, or a tokenizer_config.json whose `chat_template` (string or named list) is used."""
    text = path.read_text(encoding="utf-8")
    if path.suffix != ".json":
        return text, {}
    config = json.loads(text)
    template = config.get("chat_template")
    if isinstance(template, list):
        named = {entry.get("name"): entry.get("template") for entry in template if isinstance(entry, dict)}
        template = named.get("default")
    if not isinstance(template, str) or not template.strip():
        raise DatasetError(f"{path.name} has no chat_template; pass the template file the conversion will use")
    tokens = {}
    for key in ("bos_token", "eos_token"):
        value = config.get(key)
        if isinstance(value, dict):
            value = value.get("content")
        if isinstance(value, str):
            tokens[key] = value
    return template, tokens


def compile_template(source: str):
    try:
        from jinja2 import TemplateError  # noqa: F401
        from jinja2.sandbox import ImmutableSandboxedEnvironment
    except ImportError as error:
        raise DatasetError("jinja2 is missing; run with the tools/convert venv python") from error

    def raise_exception(message):
        raise ValueError(message)

    environment = ImmutableSandboxedEnvironment(trim_blocks=True, lstrip_blocks=True,
                                                extensions=["jinja2.ext.loopcontrols"])
    environment.filters["tojson"] = lambda value, **kwargs: json.dumps(value, ensure_ascii=False, **kwargs)
    environment.globals["raise_exception"] = raise_exception
    environment.globals["strftime_now"] = lambda fmt: datetime.datetime.now().strftime(fmt)
    return environment.from_string(source)


def render(template, tokens: Dict[str, str], messages: List[Dict[str, str]]) -> str:
    rendered = template.render(messages=messages, add_generation_prompt=False, **tokens)
    if not rendered.strip():
        raise ValueError("template rendered empty text")
    return rendered


def secret_hits(messages: Sequence[Dict[str, str]]) -> List[str]:
    hits = []
    for message in messages:
        for name, pattern in SECRET_PATTERNS:
            if pattern.search(message["content"]) and name not in hits:
                hits.append(name)
    return hits


# --- Split ---------------------------------------------------------------------------------------------------------

def split(examples: List[dict], seed: int, valid_ratio: float, test_ratio: float) -> Tuple[list, list, list]:
    """Examples sharing their user turns stay in one split, so the held-out set never sees a trained prompt."""
    groups: Dict[str, List[dict]] = {}
    for example in examples:
        groups.setdefault(example["prompt_key"], []).append(example)
    keys = sorted(groups)
    random.Random(seed).shuffle(keys)
    total = len(examples)
    want_test = max(1, int(total * test_ratio))
    want_valid = max(1, int(total * valid_ratio))
    test, valid, train = [], [], []
    for key in keys:
        if len(test) < want_test:
            test.extend(groups[key])
        elif len(valid) < want_valid:
            valid.extend(groups[key])
        else:
            train.extend(groups[key])
    if not train:
        raise DatasetError(f"only {total} examples after filtering; too few for train/valid/test")
    return train, valid, test


def write_jsonl(path: Path, examples: List[dict]) -> None:
    with path.open("w", encoding="utf-8") as handle:
        for example in examples:
            handle.write(json.dumps({"messages": example["messages"]}, ensure_ascii=False) + "\n")


# --- Main ----------------------------------------------------------------------------------------------------------

def inside(path: Path, root: Path) -> bool:
    try:
        path.resolve().relative_to(root.resolve())
        return True
    except ValueError:
        return False


def prepare(args: argparse.Namespace) -> dict:
    if len(args.source) != len(args.license):
        raise DatasetError("give one --license per --source, in the same order")
    out = Path(args.out).expanduser()
    if inside(out, REPO_ROOT):
        raise DatasetError("datasets never go into the repository; choose an --out outside it (~/models/datasets/)")
    if not 0 < args.valid_ratio < 1 or not 0 < args.test_ratio < 1 or args.valid_ratio + args.test_ratio >= 1:
        raise DatasetError("valid and test ratios must be in (0, 1) and leave room for train")
    # A refused rerun must not leave the previous run's splits behind for train_mlx.sh to pick up.
    for name in OUTPUT_FILES:
        (out / name).unlink(missing_ok=True)

    contamination_files = [BATTERY_PROMPTS] + [Path(p).expanduser() for p in args.contamination]
    if not BATTERY_PROMPTS.is_file():
        raise DatasetError("scripts/finetune/battery-prompts.json is missing; regenerate it with the Kit test")
    contamination_prompts: List[str] = []
    contamination_record = []
    for path in contamination_files:
        prompts = prompts_from_contamination_file(path)
        contamination_prompts.extend(prompts)
        contamination_record.append({"name": path.name, "sha256": sha256_file(path), "prompts": len(prompts)})
    index = ContaminationIndex(contamination_prompts)

    template_path = Path(args.template).expanduser()
    template_source, tokens = load_template(template_path)
    template = compile_template(template_source)

    counts = {"read": 0, "invalid": 0, "duplicates": 0, "contaminated": 0, "secret_flagged": 0}
    problems: List[dict] = []
    seen = set()
    examples: List[dict] = []
    sources_record = []
    render_failures = []

    for source_arg, license_id in zip(args.source, args.license):
        source = Path(source_arg).expanduser()
        if not source.is_file():
            raise DatasetError(f"source not found: {source.name}")
        lines = source.read_text(encoding="utf-8").splitlines()
        kept_before = len(examples)
        for number, line in enumerate(lines, start=1):
            if not line.strip():
                continue
            counts["read"] += 1
            where = {"source": source.name, "line": number}
            try:
                messages = validate_example(json.loads(line))
            except ValueError as error:
                counts["invalid"] += 1
                problems.append(dict(where, problem="invalid", detail=str(error)))
                continue
            key = json.dumps([[m["role"], normalise(m["content"])] for m in messages], ensure_ascii=False)
            if key in seen:
                counts["duplicates"] += 1
                continue
            seen.add(key)
            user_turns = [m["content"] for m in messages if m["role"] == "user"]
            matches = [kind for kind in (index.match(turn) for turn in user_turns) if kind]
            if matches:
                counts["contaminated"] += 1
                problems.append(dict(where, problem="contaminated", detail=matches[0]))
                continue
            try:
                render(template, tokens, messages)
            except Exception as error:  # Jinja raises many types; every one means the template cannot take it.
                render_failures.append(dict(where, problem="template", detail=str(error)[:200]))
                continue
            hits = secret_hits(messages)
            if hits:
                counts["secret_flagged"] += 1
                problems.append(dict(where, problem="secret", detail=", ".join(hits)))
            examples.append({
                "messages": messages,
                "prompt_key": json.dumps([normalise(t) for t in user_turns], ensure_ascii=False),
            })
        sources_record.append({"name": source.name, "license": license_id, "sha256": sha256_file(source),
                               "lines": len(lines), "kept": len(examples) - kept_before})

    out.mkdir(parents=True, exist_ok=True)
    report_path = out / "problems.json"
    report_path.write_text(json.dumps(problems + render_failures, indent=2, ensure_ascii=False) + "\n",
                           encoding="utf-8")

    if render_failures:
        first = render_failures[0]
        raise DatasetError(f"{len(render_failures)} examples do not render through {template_path.name} "
                           f"(first: {first['source']}:{first['line']}: {first['detail']}); see problems.json")
    if counts["invalid"] and not args.skip_invalid:
        raise DatasetError(f"{counts['invalid']} invalid lines; fix them or pass --skip-invalid (see problems.json)")
    if counts["secret_flagged"] and not args.secrets_reviewed:
        raise DatasetError(f"{counts['secret_flagged']} examples look like they hold secrets; review problems.json, "
                           "then remove them or rerun with --secrets-reviewed", code=3)

    train, valid, test = split(examples, args.seed, args.valid_ratio, args.test_ratio)
    files = {}
    for name, part in (("train", train), ("valid", valid), ("test", test)):
        path = out / f"{name}.jsonl"
        write_jsonl(path, part)
        files[name] = {"examples": len(part), "sha256": sha256_file(path)}

    record = {
        "format": "mlx-lm chat jsonl",
        "created": datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0).isoformat(),
        "seed": args.seed,
        "ratios": {"valid": args.valid_ratio, "test": args.test_ratio},
        "sources": sources_record,
        "licenses": sorted(set(args.license)),
        "template": {"name": template_path.name, "sha256": sha256_file(template_path)},
        "contamination": contamination_record,
        "counts": counts,
        "secrets_reviewed": bool(args.secrets_reviewed) if counts["secret_flagged"] else None,
        "files": files,
    }
    (out / "dataset.json").write_text(json.dumps(record, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return record


def parse_args(argv: Optional[Sequence[str]] = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--source", action="append", required=True, help="chat jsonl file; repeatable")
    parser.add_argument("--license", action="append", required=True, help="licence of the matching --source")
    parser.add_argument("--template", required=True, help="chat template (.jinja) or tokenizer_config.json")
    parser.add_argument("--contamination", action="append", default=[],
                        help="extra prompt list (exported generated sets); the battery list is always used")
    parser.add_argument("--out", required=True, help="output directory, outside the repository")
    parser.add_argument("--seed", type=int, default=0)
    parser.add_argument("--valid-ratio", type=float, default=0.1)
    parser.add_argument("--test-ratio", type=float, default=0.1)
    parser.add_argument("--skip-invalid", action="store_true", help="drop invalid lines instead of refusing")
    parser.add_argument("--secrets-reviewed", action="store_true",
                        help="the owner reviewed the flagged examples in problems.json and keeps them")
    return parser.parse_args(argv)


def main(argv: Optional[Sequence[str]] = None) -> int:
    args = parse_args(argv)
    try:
        record = prepare(args)
    except DatasetError as error:
        print(f"prepare_dataset: {error}", file=sys.stderr)
        return error.code
    files = record["files"]
    print(f"train {files['train']['examples']}, valid {files['valid']['examples']}, "
          f"test {files['test']['examples']}; dropped {record['counts']['duplicates']} duplicates and "
          f"{record['counts']['contaminated']} contaminated examples")
    return 0


if __name__ == "__main__":
    sys.exit(main())
