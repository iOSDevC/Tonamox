"""scripts/convert: safetensors-only download, auto_map refusal, adapter checkpoint pick, output layout, llama.cpp
checkout tag, training-run input, smoke wiring, setup.sh guards."""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import json
import os
import subprocess
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock

CONVERT = Path(__file__).resolve().parents[1] / "convert"
sys.path.insert(0, str(CONVERT))

import convert_hf_apple as convert  # noqa: E402
import provenance  # noqa: E402


class SafetensorsOnlyTests(unittest.TestCase):
    def test_safetensors_repo_gets_safe_patterns_without_bin(self):
        patterns = convert.require_safetensors(["model.safetensors", "config.json"], "org/m", allow_pickle=False)
        self.assertNotIn("*.bin", patterns)

    def test_pickle_only_repo_is_refused(self):
        with self.assertRaises(SystemExit) as raised:
            convert.require_safetensors(["pytorch_model.bin", "config.json"], "org/m", allow_pickle=False)
        self.assertIn("--allow-pickle", str(raised.exception.code))

    def test_pickle_only_repo_with_flag_downloads_bin(self):
        patterns = convert.require_safetensors(["pytorch_model.bin"], "org/m", allow_pickle=True)
        self.assertIn("*.bin", patterns)

    def test_remote_code_modules_are_downloaded_only_with_the_flag(self):
        files = ["model.safetensors", "modeling_custom.py"]
        self.assertNotIn("*.py", convert.require_safetensors(files, "org/m", allow_pickle=False))
        self.assertIn("*.py", convert.require_safetensors(files, "org/m", allow_pickle=False,
                                                          trust_remote_code=True))


class RemoteCodeTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        fake = types.ModuleType("transformers")
        fake.CONFIG_MAPPING = {"falcon": object()}
        patcher = mock.patch.dict(sys.modules, {"transformers": fake})
        patcher.start()
        self.addCleanup(patcher.stop)
        self.addCleanup(self.tmp.cleanup)

    def write_config(self, config: dict) -> None:
        (self.dir / "config.json").write_text(json.dumps(config))

    def test_unknown_architecture_with_auto_map_is_refused(self):
        self.write_config({"model_type": "custom_arch", "auto_map": {"AutoModel": "x.Y"}})
        with self.assertRaises(SystemExit) as raised:
            convert.check_no_remote_code(self.dir, trust_remote_code=False)
        self.assertIn("--trust-remote-code", str(raised.exception.code))

    def test_auto_map_allowed_with_flag(self):
        self.write_config({"model_type": "custom_arch", "auto_map": {"AutoModel": "x.Y"}})
        convert.check_no_remote_code(self.dir, trust_remote_code=True)

    def test_auto_map_on_architecture_transformers_ships_is_ignored(self):
        self.write_config({"model_type": "falcon", "auto_map": {"AutoModel": "x.Y"}})
        convert.check_no_remote_code(self.dir, trust_remote_code=False)

    def test_config_without_auto_map_passes(self):
        self.write_config({"model_type": "llama"})
        convert.check_no_remote_code(self.dir, trust_remote_code=False)


class AdapterCheckpointTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)

    def checkpoint(self, name: str, weights: bool = True) -> Path:
        folder = self.root / name
        folder.mkdir()
        if weights:
            (folder / "adapter_model.safetensors").write_bytes(b"x")
        return folder

    def test_newest_numeric_checkpoint_wins_over_lexical_order(self):
        self.checkpoint("checkpoint-90")
        newest = self.checkpoint("checkpoint-110")
        self.checkpoint("checkpoint-200", weights=False)
        self.assertEqual(convert.adapter_weights_dir(self.root, None), newest)

    def test_root_weights_win_over_checkpoints(self):
        self.checkpoint("checkpoint-110")
        (self.root / "adapter_model.safetensors").write_bytes(b"x")
        self.assertEqual(convert.adapter_weights_dir(self.root, None), self.root)

    def test_subfolder_without_weights_is_refused(self):
        self.checkpoint("checkpoint-5", weights=False)
        with self.assertRaises(SystemExit):
            convert.adapter_weights_dir(self.root, "checkpoint-5")

    def test_no_weights_anywhere_is_refused(self):
        with self.assertRaises(SystemExit):
            convert.adapter_weights_dir(self.root, None)


class OutputLayoutTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)

    def test_two_orgs_with_the_same_repo_name_get_separate_folders(self):
        first, _ = convert.output_layout(self.root, "meta-llama/Llama-3.2-1B".replace("/", "--"))
        second, _ = convert.output_layout(self.root, "unsloth/Llama-3.2-1B".replace("/", "--"))
        self.assertNotEqual(first, second)
        self.assertEqual(first.name, "meta-llama--Llama-3.2-1B")

    def test_leftovers_of_a_failed_run_are_removed_before_the_next(self):
        out, work = convert.output_layout(self.root, "org--m")
        (work / "hf").mkdir(parents=True)
        (work / "hf" / "model-00002-of-00002.safetensors").write_bytes(b"stale")
        (work / "adapter" / "checkpoint-200").mkdir(parents=True)
        (out / "provenance.json").write_text("{}")
        again, work_again = convert.output_layout(self.root, "org--m")
        self.assertEqual(again, out)
        self.assertFalse(work_again.exists())
        self.assertTrue((out / "provenance.json").exists())


def git(*args: str, cwd: Path) -> str:
    env = {**os.environ, "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@example.invalid",
           "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@example.invalid"}
    return subprocess.run(["git", *args], cwd=cwd, env=env, capture_output=True, text=True, check=True).stdout.strip()


class LlamaCheckoutTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.llama = Path(self.tmp.name) / "llama.cpp"
        self.llama.mkdir()

    def tag_checkout(self, tag: str) -> None:
        # Plumbing only: no hooks, no user config.
        git("init", "-q", cwd=self.llama)
        tree = git("write-tree", cwd=self.llama)
        commit = git("commit-tree", tree, "-m", "fixture", cwd=self.llama)
        git("update-ref", "HEAD", commit, cwd=self.llama)
        git("tag", tag, commit, cwd=self.llama)

    def test_checkout_at_the_pinned_tag_is_recorded(self):
        self.tag_checkout("b4242")
        self.assertEqual(convert.checked_llama_build(self.llama, "b4242"), "b4242")

    def test_checkout_at_another_tag_is_refused(self):
        self.tag_checkout("b4242")
        with self.assertRaises(SystemExit) as raised:
            convert.checked_llama_build(self.llama, "b12655")
        self.assertIn("b4242", str(raised.exception.code))

    def test_folder_that_is_not_a_tagged_checkout_is_refused(self):
        with self.assertRaises(SystemExit):
            convert.checked_llama_build(self.llama, "b12655")


class TrainingRunTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.run_dir = Path(self.tmp.name) / "terminal-v1"
        (self.run_dir / "fused").mkdir(parents=True)
        (self.run_dir / "fused" / "config.json").write_text('{"model_type": "llama"}')
        (self.run_dir / "fused" / "tokenizer_config.json").write_text('{"chat_template": "T"}')
        self.base = {"repo": "meta-llama/Llama-3.2-1B-Instruct", "commit": "abc", "license": "llama3.2"}
        self.run_record = {"model": "meta-llama/Llama-3.2-1B-Instruct", "base": self.base, "fused": "fused",
                           "dataset": {"sha256": "d", "licenses": ["mit"],
                                       "sources": [{"name": "terminal.jsonl", "license": "mit"}]}}
        (self.run_dir / "run.json").write_text(json.dumps(self.run_record))
        self.work = Path(self.tmp.name) / "out" / "_work"

    def test_run_json_base_and_datasets_are_carried_into_the_manifest(self):
        prepared = convert.prepare_training_run(self.run_dir, self.work, None, trust_remote_code=False)
        self.assertEqual(prepared["base"], self.base)
        self.assertIsNone(prepared["adapter"])
        self.assertEqual(prepared["training"]["run"], "terminal-v1")
        self.assertEqual(prepared["training"]["dataset"]["sources"][0]["license"], "mit")
        self.assertEqual(prepared["template"], ("base", "T"))
        convert.apply_chat_template(prepared["hf_dir"], ("file:x.jinja", "X"))
        self.assertEqual(json.loads((self.run_dir / "fused" / "tokenizer_config.json").read_text())["chat_template"],
                         "T", "the run's own fused folder must stay untouched")

    def test_run_without_a_recorded_base_is_refused(self):
        del self.run_record["base"]
        (self.run_dir / "run.json").write_text(json.dumps(self.run_record))
        with self.assertRaises(SystemExit) as raised:
            convert.prepare_training_run(self.run_dir, self.work, None, trust_remote_code=False)
        self.assertIn("base", str(raised.exception.code))

    def test_folder_without_fused_model_is_refused(self):
        (self.run_dir / "fused" / "config.json").unlink()
        with self.assertRaises(SystemExit):
            convert.prepare_training_run(self.run_dir, self.work, None, trust_remote_code=False)


class LicenceLookupTests(unittest.TestCase):
    def test_show_license_records_the_declared_base_licence(self):
        class Card:
            def __init__(self, data):
                self.data = data

            def to_dict(self):
                return self.data

        infos = {
            "someone/llama-3.2-1b-ft": types.SimpleNamespace(
                sha="c1", card_data=Card({"license": "apache-2.0", "base_model": "meta-llama/Llama-3.2-1B"})),
            "meta-llama/Llama-3.2-1B": types.SimpleNamespace(sha="c0", card_data=Card({"license": "llama3.2"})),
        }
        api = types.SimpleNamespace(model_info=lambda repo: infos[repo])
        licence, commit, declared = convert.show_license(api, "someone/llama-3.2-1b-ft", assume_yes=True)
        self.assertEqual((licence, commit), ("apache-2.0", "c1"))
        self.assertEqual(declared, [{"repo": "meta-llama/Llama-3.2-1B", "license": "llama3.2"}])


class SmokeWiringTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)

    def test_missing_llama_completion_is_a_failed_smoke(self):
        gguf = self.root / "m.gguf"
        gguf.write_bytes(b"x")
        result = convert.smoke(gguf, None, self.root / "llama.cpp", skip=False)
        self.assertFalse(result["gguf"]["passed"])
        self.assertEqual(convert.smoke_failures(result), ["gguf"])

    def test_failed_smoke_writes_the_manifest_then_exits_1(self):
        out = self.root / "out"
        work = out / "_work"
        work.mkdir(parents=True)
        manifest = {"schema": 1, "smoke": {"gguf": {"passed": False}}}
        with self.assertRaises(SystemExit) as raised:
            convert.finish(out, work, manifest, keep_intermediates=False)
        self.assertNotIn(raised.exception.code, (0, None))
        self.assertEqual(json.loads((out / "provenance.json").read_text())["smoke"], manifest["smoke"])
        self.assertFalse(work.exists())

    def test_passing_or_skipped_smoke_finishes(self):
        out = self.root / "out"
        out.mkdir()
        for smoke in ({"gguf": {"passed": True}}, {"skipped": True}):
            convert.finish(out, out / "_work", {"smoke": smoke}, keep_intermediates=True)


class SetupScriptTests(unittest.TestCase):
    def run_setup(self, *args: str, **env: str) -> subprocess.CompletedProcess:
        return subprocess.run(["bash", str(CONVERT / "setup.sh"), *args], capture_output=True, text=True,
                              env={**os.environ, **env}, stdin=subprocess.DEVNULL, timeout=30)

    def test_tag_comes_from_pinned_runtimes(self):
        with tempfile.TemporaryDirectory() as tmp:
            pinned = Path(tmp) / "Sources" / "TonamoxCore" / "ModelCompatibility" / "PinnedRuntimes.swift"
            pinned.parent.mkdir(parents=True)
            pinned.write_text('public enum PinnedRuntimes {\n    public static let llamaCppBuild = "b4242"\n}\n')
            done = self.run_setup("--print-config", REPO_ROOT=tmp)
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertIn("llama_cpp_tag=b4242", done.stdout)

    def test_partly_pinned_requirements_stop_before_any_install(self):
        with tempfile.TemporaryDirectory() as tmp:
            requirements = Path(tmp) / "requirements.txt"
            requirements.write_text("# header\ntorch==2.5.1\ntransformers\npeft\n")
            work = Path(tmp) / "work"
            done = self.run_setup(REQUIREMENTS=str(requirements), WORK_DIR=str(work), PYTHON="/nonexistent")
            self.assertEqual(done.returncode, 1)
            self.assertIn("transformers", done.stderr)
            self.assertFalse(work.exists())

    def test_fully_pinned_requirements_pass_the_pin_check(self):
        with tempfile.TemporaryDirectory() as tmp:
            requirements = Path(tmp) / "requirements.txt"
            requirements.write_text("# header\n\ntorch==2.5.1\ntransformers[torch]==4.46.0\n")
            work = Path(tmp) / "work"
            done = self.run_setup(REQUIREMENTS=str(requirements), WORK_DIR=str(work), PYTHON="/nonexistent")
            self.assertEqual(done.returncode, 1)
            self.assertIn("Python 3.10", done.stderr)
            self.assertNotIn("name==version", done.stderr)
            self.assertFalse(work.exists())

    def test_unpinned_requirements_stop_before_any_install(self):
        with tempfile.TemporaryDirectory() as tmp:
            requirements = Path(tmp) / "requirements.txt"
            requirements.write_text("# placeholder\n#   torch transformers\ntorch\n")
            work = Path(tmp) / "work"
            done = self.run_setup(REQUIREMENTS=str(requirements), WORK_DIR=str(work), PYTHON="/nonexistent")
            self.assertEqual(done.returncode, 1)
            self.assertIn("name==version", done.stderr)
            self.assertFalse(work.exists())


if __name__ == "__main__":
    unittest.main()
