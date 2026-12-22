#!/usr/bin/env python3
"""EOS smoke check: a converted model must answer short chat prompts and stop on its own.

    python scripts/convert/eos_smoke.py gguf <llama-completion> <model.gguf>
    python scripts/convert/eos_smoke.py mlx <mlx-model-dir> [--python <venv python>]

Prints a JSON result and exits 1 when any prompt runs into the token limit without EOS, repeats itself, or comes
back empty. Standard library only.
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path
from typing import Callable

PROMPTS = (
    "What is the capital of France? Answer in one sentence.",
    "List three primary colours.",
    "Escribe un saludo corto en español.",
)
N_PREDICT = 256
# Tokens are approximated by whitespace-separated words: neither CLI prints token ids.
LOOP_WINDOW = 32
LOOP_REPEATS = 3
CONTEXT = 4096
TIMEOUT_S = 600
# llama-completion prints this after an end-of-generation token; reaching -n prints nothing.
LLAMA_EOS_MARKER = "[end of text]"
_MLX_BLOCK = re.compile(r"^==========\n(.*?)\n==========$", re.S | re.M)
_MLX_GENERATED = re.compile(r"^Generation: (\d+) tokens", re.M)

Runner = Callable[..., "subprocess.CompletedProcess[str]"]


def has_loop(text: str, window: int = LOOP_WINDOW, repeats: int = LOOP_REPEATS) -> bool:
    words = text.split()
    seen: dict[tuple[str, ...], int] = {}
    for start in range(len(words) - window + 1):
        key = tuple(words[start:start + window])
        seen[key] = seen.get(key, 0) + 1
        if seen[key] >= repeats:
            return True
    return False


def judge(prompt: str, answer: str, eos: bool, error: str | None = None) -> dict:
    loop = has_loop(answer)
    empty = not answer.strip()
    return {
        "prompt": prompt,
        "eos": eos,
        "loop": loop,
        "empty": empty,
        "words": len(answer.split()),
        "excerpt": answer.strip()[:160],
        "error": error,
        "passed": error is None and eos and not loop and not empty,
    }


def llama_command(binary: str, gguf: str, prompt: str, n_predict: int = N_PREDICT) -> list[str]:
    # Flags read from `llama-completion --help` at b12655: -cnv + --jinja render the prompt through the GGUF's own
    # chat template, -st exits after one answer instead of waiting for input. llama-cli at that tag prints no EOS
    # marker, so llama-completion is the binary to use.
    return [binary, "-m", gguf, "-p", prompt, "-cnv", "-st", "--jinja", "--no-display-prompt",
            "-n", str(n_predict), "-c", str(CONTEXT), "--temp", "0", "--seed", "0", "--simple-io", "--no-warmup"]


def parse_llama(stdout: str, n_predict: int) -> tuple[str, bool]:
    text = stdout.rstrip()
    if text.endswith(LLAMA_EOS_MARKER):
        return text[: -len(LLAMA_EOS_MARKER)], True
    return text, False


def mlx_command(python: str, model_dir: str, prompt: str, n_predict: int = N_PREDICT) -> list[str]:
    # mlx_lm.generate applies the tokenizer's chat template unless --ignore-chat-template is passed.
    return [python, "-m", "mlx_lm.generate", "--model", model_dir, "--prompt", prompt,
            "--max-tokens", str(n_predict), "--temp", "0"]


def parse_mlx(stdout: str, n_predict: int) -> tuple[str, bool]:
    block = _MLX_BLOCK.search(stdout)
    generated = _MLX_GENERATED.search(stdout)
    answer = block.group(1) if block else ""
    # A stop on EOS leaves generation short of the limit; reaching it exactly counts as running out.
    return answer, bool(generated) and int(generated.group(1)) < n_predict


def run_smoke(tool: str, command: Callable[[str], list[str]], parse: Callable[[str, int], tuple[str, bool]],
              prompts: tuple[str, ...] = PROMPTS, n_predict: int = N_PREDICT,
              runner: Runner = subprocess.run, timeout: float = TIMEOUT_S) -> dict:
    results = []
    for prompt in prompts:
        try:
            done = runner(command(prompt), stdin=subprocess.DEVNULL, capture_output=True, text=True,
                          timeout=timeout)
        except (OSError, subprocess.TimeoutExpired) as error:
            results.append(judge(prompt, "", False, error=type(error).__name__))
            continue
        answer, eos = parse(done.stdout, n_predict)
        error = None if done.returncode == 0 else f"exit {done.returncode}"
        results.append(judge(prompt, answer, eos, error=error))
    return {"tool": tool, "n_predict": n_predict, "loop_window": LOOP_WINDOW, "loop_repeats": LOOP_REPEATS,
            "passed": all(r["passed"] for r in results), "prompts": results}


def smoke_gguf(binary: Path, gguf: Path, runner: Runner = subprocess.run, n_predict: int = N_PREDICT) -> dict:
    return run_smoke("llama-completion", lambda p: llama_command(str(binary), str(gguf), p, n_predict),
                     parse_llama, n_predict=n_predict, runner=runner)


def smoke_mlx(python: str, model_dir: Path, runner: Runner = subprocess.run, n_predict: int = N_PREDICT) -> dict:
    return run_smoke("mlx_lm.generate", lambda p: mlx_command(python, str(model_dir), p, n_predict),
                     parse_mlx, n_predict=n_predict, runner=runner)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="EOS smoke check for a converted model.")
    sub = parser.add_subparsers(dest="kind", required=True)
    gguf = sub.add_parser("gguf")
    gguf.add_argument("binary", help="llama-completion built at the pinned llama.cpp tag")
    gguf.add_argument("model")
    mlx = sub.add_parser("mlx")
    mlx.add_argument("model")
    mlx.add_argument("--python", default=sys.executable)
    for p in (gguf, mlx):
        p.add_argument("-n", "--n-predict", type=int, default=N_PREDICT)
    args = parser.parse_args(argv)
    if args.kind == "gguf":
        result = smoke_gguf(Path(args.binary), Path(args.model), n_predict=args.n_predict)
    else:
        result = smoke_mlx(args.python, Path(args.model), n_predict=args.n_predict)
    print(json.dumps(result, indent=2, ensure_ascii=False))
    return 0 if result["passed"] else 1


if __name__ == "__main__":
    sys.exit(main())
