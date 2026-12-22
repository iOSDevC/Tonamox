import sys

sys.dont_write_bytecode = True

import hashlib
import json
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "finetune" / "train_mlx.sh"
REPO = Path(__file__).resolve().parents[2]

# Each stub appends its name and argv (one JSON list per line) to $STUB_LOG and never touches a model.
STUB = """#!/bin/sh
python3 -c 'import json, sys; print(json.dumps(sys.argv[1:]))' "$(basename "$0")" "$@" >> "$STUB_LOG"
if [ "$(basename "$0")" = "mlx_lm.lora" ]; then
    [ -n "${STUB_LORA_FAIL:-}" ] && { echo "boom" >&2; exit 7; }
    case " $* " in *" --train "*) echo "Test loss 1.100, Test ppl 3.004." ;; *) echo "Test loss 1.500, Test ppl 4.482." ;; esac
fi
if [ "$(basename "$0")" = "mlx_lm.fuse" ]; then
    while [ $# -gt 0 ]; do [ "$1" = "--save-path" ] && mkdir -p "$2" && echo '{}' > "$2/config.json"; shift; done
fi
"""

# Stands in for huggingface_hub on PYTHONPATH: no network, a fixed commit and licences, a local "snapshot".
FAKE_HUB = """
import os
from pathlib import Path
from types import SimpleNamespace

CARDS = {
    "org/base-1b": {"license": "apache-2.0", "base_model": "upstream/base-1b"},
    "upstream/base-1b": {"license": "llama3.2"},
}


class _Card:
    def __init__(self, data):
        self.data = data

    def to_dict(self):
        return self.data


class HfApi:
    def model_info(self, repo):
        return SimpleNamespace(sha="c0ffee", card_data=_Card(CARDS.get(repo, {})))


def snapshot_download(repo, revision=None, allow_patterns=None):
    path = Path(os.environ["FAKE_HUB_ROOT"]) / repo.replace("/", "--") / revision
    path.mkdir(parents=True, exist_ok=True)
    (path / "config.json").write_text(os.environ.get("FAKE_HUB_CONFIG", "{}"))
    return str(path)
"""


class TrainMLXTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.bin = self.tmp / "bin"
        self.bin.mkdir()
        for name in ("mlx_lm.lora", "mlx_lm.fuse"):
            path = self.bin / name
            path.write_text(STUB)
            path.chmod(path.stat().st_mode | stat.S_IEXEC)
        self.log = self.tmp / "calls.log"
        self.hub = self.tmp / "pylib" / "huggingface_hub"
        self.hub.mkdir(parents=True)
        (self.hub / "__init__.py").write_text(FAKE_HUB)
        self.data = self.tmp / "dataset"
        self.data.mkdir()
        for name in ("train", "valid", "test"):
            self.write_split(name, 4)
        self.write_record({"counts": {"secret_flagged": 0}, "secrets_reviewed": None})
        self.out = self.tmp / "run"

    def write_split(self, name, examples):
        (self.data / f"{name}.jsonl").write_text('{"messages": []}\n' * examples)

    def write_record(self, record):
        files = {name: {"sha256": hashlib.sha256((self.data / f"{name}.jsonl").read_bytes()).hexdigest()}
                 for name in ("train", "valid", "test") if (self.data / f"{name}.jsonl").exists()}
        record = {"licenses": ["mit"], "sources": [{"name": "terminal.jsonl", "license": "mit", "sha256": "x"}],
                  "files": files, **record}
        (self.data / "dataset.json").write_text(json.dumps(record))

    def run_script(self, *extra, size="1-2b", model="org/base-1b", out=None, env=None):
        environment = {"PATH": f"{self.bin}:/usr/bin:/bin", "STUB_LOG": str(self.log), "HOME": str(self.tmp),
                       "PYTHONPATH": str(self.hub.parent), "FAKE_HUB_ROOT": str(self.tmp / "hub"),
                       "PYTHONDONTWRITEBYTECODE": "1"}
        environment.update(env or {})
        argv = ["bash", str(SCRIPT), "--model", model, "--data", str(self.data), "--size", size,
                "--out", str(out or self.out), *extra]
        return subprocess.run(argv, env=environment, capture_output=True, text=True, timeout=60)

    def calls(self):
        if not self.log.exists():
            return []
        return [json.loads(line) for line in self.log.read_text().splitlines()]

    def test_base_test_train_and_fuse_in_order(self):
        result = self.run_script()
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.calls()
        self.assertEqual([c[0] for c in calls], ["mlx_lm.lora", "mlx_lm.lora", "mlx_lm.fuse"])
        config = str(SCRIPT.parent / "configs" / "1-2b.yaml")
        base, train, fuse = calls
        self.assertIn("--test", base)
        self.assertNotIn("--train", base)
        self.assertEqual(base[base.index("--adapter-path") + 1], "")
        for flag in ("--train", "--test", "--mask-prompt"):
            self.assertIn(flag, train)
        self.assertEqual(train[train.index("-c") + 1], config)
        snapshot = str(self.tmp / "hub" / "org--base-1b" / "c0ffee")
        for call in calls:
            self.assertEqual(call[call.index("--model") + 1], snapshot, "training must use the pinned snapshot")
        self.assertEqual(train[train.index("--data") + 1], str(self.data.resolve()))
        adapters = train[train.index("--adapter-path") + 1]
        self.assertEqual(fuse[fuse.index("--adapter-path") + 1], adapters)
        self.assertEqual(Path(fuse[fuse.index("--save-path") + 1]).name, "fused")
        self.assertNotIn("--export-gguf", fuse)
        self.assertNotIn("--dequantize", fuse)
        record = json.loads((self.out / "run.json").read_text())
        self.assertEqual(record["held_out_perplexity"], {"base": 4.482, "tuned": 3.004})
        self.assertEqual(record["config"]["name"], "1-2b.yaml")
        self.assertNotIn(str(self.tmp), json.dumps(record))
        self.assertEqual(record["base"], {"repo": "org/base-1b", "commit": "c0ffee", "license": "apache-2.0",
                                          "declared_base": [{"repo": "upstream/base-1b", "license": "llama3.2"}]})
        self.assertEqual(record["dataset"]["licenses"], ["mit"])
        self.assertEqual(record["dataset"]["sources"], [{"name": "terminal.jsonl", "license": "mit"}])

    def test_quantized_hub_base_is_dequantized_on_fuse(self):
        result = self.run_script(env={"FAKE_HUB_CONFIG": '{"quantization": {"bits": 4}}'})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("--dequantize", self.calls()[-1])

    def test_split_smaller_than_the_batch_is_refused(self):
        self.write_split("test", 3)
        self.write_record({"counts": {"secret_flagged": 0}})
        result = self.run_script()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("fewer than batch_size 4", result.stderr)
        self.assertEqual(self.calls(), [])
        self.assertEqual(self.run_script(size="3-4b").returncode, 0)

    def test_split_changed_after_prep_is_refused(self):
        with (self.data / "train.jsonl").open("a") as handle:
            handle.write('{"messages": [{"role": "user", "content": "added by hand"}]}\n')
        result = self.run_script()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("train.jsonl does not match dataset.json", result.stderr)
        self.assertEqual(self.calls(), [])

    def test_iters_override_and_skip_base_test(self):
        result = self.run_script("--iters", "50", "--skip-base-test")
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.calls()
        self.assertEqual([c[0] for c in calls], ["mlx_lm.lora", "mlx_lm.fuse"])
        self.assertEqual(calls[0][calls[0].index("--iters") + 1], "50")
        self.assertIsNone(json.loads((self.out / "run.json").read_text())["held_out_perplexity"]["base"])

    def test_quantized_local_base_is_dequantized_on_fuse(self):
        model = self.tmp / "base-4bit"
        model.mkdir()
        (model / "config.json").write_text('{"quantization": {"bits": 4, "group_size": 64}}')
        result = self.run_script(model=str(model))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("--dequantize", self.calls()[-1])
        record = json.loads((self.out / "run.json").read_text())
        self.assertEqual(record["model"], "base-4bit")
        self.assertEqual(record["base"]["local_dir"], "base-4bit")
        self.assertIsNone(record["base"]["commit"])

    def test_training_failure_stops_before_fuse(self):
        result = self.run_script("--skip-base-test", env={"STUB_LORA_FAIL": "1"})
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual([c[0] for c in self.calls()], ["mlx_lm.lora"])
        self.assertFalse((self.out / "run.json").exists())

    def test_refusals_run_nothing(self):
        cases = {
            "unknown size": dict(size="7b"),
            "output inside repo": dict(out=REPO / "scripts" / "tests" / "run-should-not-exist"),
            "bad iters": dict(extra=("--iters", "0")),
        }
        for label, case in cases.items():
            with self.subTest(label):
                result = self.run_script(*case.get("extra", ()), size=case.get("size", "1-2b"),
                                         out=case.get("out"))
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(self.calls(), [])
        self.assertFalse((REPO / "scripts" / "tests" / "run-should-not-exist").exists())

    def test_refuses_unreviewed_secret_flags(self):
        self.write_record({"counts": {"secret_flagged": 2}, "secrets_reviewed": False})
        result = self.run_script()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("never reviewed", result.stderr)
        self.assertEqual(self.calls(), [])
        self.write_record({"counts": {"secret_flagged": 2}, "secrets_reviewed": True})
        self.assertEqual(self.run_script().returncode, 0)

    def test_refuses_dataset_without_record_or_test_split(self):
        (self.data / "test.jsonl").unlink()
        self.assertNotEqual(self.run_script().returncode, 0)
        self.write_split("test", 4)
        (self.data / "dataset.json").unlink()
        self.assertNotEqual(self.run_script().returncode, 0)
        self.assertEqual(self.calls(), [])

    def test_refuses_non_empty_run_directory(self):
        self.out.mkdir()
        (self.out / "old.log").write_text("x")
        self.assertNotEqual(self.run_script().returncode, 0)
        self.assertEqual(self.calls(), [])

    def test_refuses_without_mlx_lm_on_path(self):
        for path in self.bin.iterdir():
            path.unlink()
        result = self.run_script()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("not on PATH", result.stderr)

    def test_dry_run_prints_commands_only(self):
        for path in self.bin.iterdir():
            path.unlink()
        result = self.run_script("--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        printed = result.stdout + result.stderr
        self.assertIn("+ mlx_lm.lora", printed)
        self.assertIn("+ mlx_lm.fuse", printed)
        self.assertNotIn("--export-gguf", printed)
        self.assertEqual(self.calls(), [])


sys.path.insert(0, str(SCRIPT.parent))
import resolve_base  # noqa: E402


class ResolveBaseTests(unittest.TestCase):
    def test_local_folder_licence_and_declared_base_come_from_the_card(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp) / "Llama-3.2-1B-Instruct-4bit"
            folder.mkdir()
            (folder / "README.md").write_text(
                "---\nlicense: llama3.2\nbase_model:\n- meta-llama/Llama-3.2-1B-Instruct\ntags:\n- mlx\n---\n# x\n")
            path, record = resolve_base.resolve_local(folder)
        self.assertEqual(Path(path).name, folder.name)
        self.assertEqual(record["license"], "llama3.2")
        self.assertEqual(record["local_dir"], folder.name)
        self.assertEqual(record["declared_base"], [{"repo": "meta-llama/Llama-3.2-1B-Instruct", "license": None}])


if __name__ == "__main__":
    unittest.main()
