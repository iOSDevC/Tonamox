"""scripts/convert/provenance.py: manifest keys and hashes, chat template resolution, refusal without a template."""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import hashlib
import json
import subprocess
import tempfile
import types
import unittest
from pathlib import Path

CONVERT = Path(__file__).resolve().parents[1] / "convert"
sys.path.insert(0, str(CONVERT))

import convert_hf_apple as convert  # noqa: E402
import provenance  # noqa: E402

TEMPLATE = "{% for m in messages %}{{ m['content'] }}{% endfor %}"


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


class FixtureCase(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)

    def folder(self, name: str, tokenizer_config: dict | None = None, jinja: str | None = None) -> Path:
        path = self.root / name
        path.mkdir()
        if tokenizer_config is not None:
            (path / "tokenizer_config.json").write_text(json.dumps(tokenizer_config))
        if jinja is not None:
            (path / "chat_template.jinja").write_text(jinja)
        return path


class PinnedBuildTests(FixtureCase):
    def test_reads_the_repository_pin(self):
        self.assertRegex(provenance.pinned_llama_cpp_build(), r"^b\d+$")

    def test_reads_tag_from_swift_source(self):
        source = self.root / "PinnedRuntimes.swift"
        source.write_text('public enum PinnedRuntimes {\n    public static let llamaCppBuild = "b4242"\n}\n')
        self.assertEqual(provenance.pinned_llama_cpp_build(source), "b4242")

    def test_missing_pin_is_an_error(self):
        source = self.root / "PinnedRuntimes.swift"
        source.write_text("public enum PinnedRuntimes {}\n")
        with self.assertRaises(provenance.ProvenanceError):
            provenance.pinned_llama_cpp_build(source)


class ChatTemplateTests(FixtureCase):
    def test_jinja_file_wins_over_tokenizer_config(self):
        folder = self.folder("m", {"chat_template": "old"}, jinja="new")
        self.assertEqual(provenance.read_chat_template(folder), "new")

    def test_named_templates_hash_stably(self):
        folder = self.folder("m", {"chat_template": [{"name": "default", "template": "x"}]})
        self.assertEqual(provenance.read_chat_template(folder),
                         json.dumps([{"name": "default", "template": "x"}], sort_keys=True))

    def test_priority_file_then_adapter_then_base(self):
        adapter = self.folder("adapter", {"chat_template": "adapter"})
        base = self.folder("base", {"chat_template": "base"})
        injected = self.root / "alpaca.jinja"
        injected.write_text("file")
        self.assertEqual(provenance.resolve_chat_template(injected, adapter, base), ("file:alpaca.jinja", "file"))
        self.assertEqual(provenance.resolve_chat_template(None, adapter, base), ("adapter", "adapter"))
        bare_adapter = self.folder("bare", {})
        self.assertEqual(provenance.resolve_chat_template(None, bare_adapter, base), ("base", "base"))

    def test_merge_without_any_template_is_refused(self):
        adapter = self.folder("adapter", {})
        base = self.folder("base")
        resolved = provenance.resolve_chat_template(None, adapter, base)
        self.assertIsNone(resolved)
        with self.assertRaises(provenance.ProvenanceError) as raised:
            provenance.require_template_for_merge(resolved, "org/lora", "org/base")
        self.assertIn("--chat-template-file", str(raised.exception))

    def test_base_template_is_written_when_merged_tokenizer_has_none(self):
        merged = self.folder("hf", {"model_max_length": 2048})
        convert.apply_chat_template(merged, ("base", TEMPLATE))
        self.assertEqual(provenance.read_chat_template(merged), TEMPLATE)
        self.assertEqual(json.loads((merged / "tokenizer_config.json").read_text())["model_max_length"], 2048)


class ManifestTests(FixtureCase):
    def test_manifest_records_sources_template_and_hashes(self):
        gguf = self.root / "model-Q4_K_M.gguf"
        gguf.write_bytes(b"GGUF-fixture")
        mlx = self.root / "model-mlx-4bit"
        (mlx / "sub").mkdir(parents=True)
        (mlx / "config.json").write_bytes(b"{}")
        (mlx / "sub" / "weights.safetensors").write_bytes(b"w")
        smoke = {"gguf": {"passed": True}}
        manifest = provenance.build_manifest(
            base=provenance.repo_record("unsloth/Llama-3.2-3B", "abc123", "llama3.2"),
            adapter=provenance.repo_record("org/lora", "def456", "apache-2.0", "checkpoint-110"),
            chat_template=("file:alpaca.jinja", TEMPLATE), gguf=gguf, gguf_quant="Q4_K_M",
            llama_cpp_build="b12655", mlx=mlx, mlx_bits=4, smoke=smoke, created="2026-12-01T00:00:00Z")

        self.assertEqual(set(manifest), {"schema", "created", "base", "adapter", "chat_template", "gguf", "mlx",
                                         "smoke"})
        self.assertEqual(manifest["base"], {"repo": "unsloth/Llama-3.2-3B", "commit": "abc123",
                                            "license": "llama3.2"})
        self.assertEqual(manifest["adapter"]["checkpoint"], "checkpoint-110")
        self.assertEqual(manifest["chat_template"],
                         {"source": "file:alpaca.jinja", "sha256": sha(TEMPLATE.encode())})
        self.assertEqual(manifest["gguf"], {"file": gguf.name, "sha256": sha(b"GGUF-fixture"), "size": 12,
                                            "quant": "Q4_K_M", "llama_cpp_build": "b12655"})
        self.assertEqual(manifest["mlx"]["bits"], 4)
        self.assertEqual([f["file"] for f in manifest["mlx"]["files"]], ["config.json", "sub/weights.safetensors"])
        self.assertEqual(manifest["mlx"]["files"][1]["sha256"], sha(b"w"))
        self.assertEqual(manifest["smoke"], smoke)

    def test_manifest_has_no_absolute_paths(self):
        gguf = self.root / "m.gguf"
        gguf.write_bytes(b"x")
        manifest = provenance.build_manifest(
            base=provenance.repo_record("org/m", "c", "mit"), adapter=None, chat_template=None, gguf=gguf,
            gguf_quant="Q4_K_M", llama_cpp_build="b1", mlx=None, mlx_bits=None, smoke={"skipped": True})
        written = provenance.write_manifest(self.root, manifest)
        self.assertEqual(written.name, "provenance.json")
        self.assertNotIn(str(self.root), written.read_text())
        self.assertIsNone(json.loads(written.read_text())["chat_template"])


class Card:
    def __init__(self, data: dict):
        self.data = data

    def to_dict(self) -> dict:
        return self.data


class LicenceChainTests(FixtureCase):
    def test_card_base_model_string_or_list(self):
        self.assertEqual(provenance.card_base_models({"base_model": "meta-llama/Llama-3.2-1B"}),
                         ["meta-llama/Llama-3.2-1B"])
        self.assertEqual(provenance.card_base_models({"base_model": ["a/b", "./local", "junk", "c/d"]}),
                         ["a/b", "c/d"])
        self.assertEqual(provenance.card_base_models({}), [])

    def test_declared_base_lookup_failure_leaves_licence_unknown(self):
        def model_info(repo):
            if repo == "gated/base":
                raise RuntimeError("403")
            return types.SimpleNamespace(card_data=Card({"license": "gemma"}))

        api = types.SimpleNamespace(model_info=model_info)
        records = provenance.declared_base_records(api, {"base_model": ["google/gemma-3-1b-it", "gated/base"]})
        self.assertEqual(records[0], {"repo": "google/gemma-3-1b-it", "license": "gemma"})
        self.assertEqual(records[1]["license"], None)

    def test_full_fine_tune_chain_shows_the_upstream_licence(self):
        base = provenance.repo_record("someone/llama-3.2-1b-ft", "c1", "apache-2.0", None,
                                      [{"repo": "meta-llama/Llama-3.2-1B", "license": "llama3.2"}])
        manifest = provenance.build_manifest(base=base, adapter=None, chat_template=None, gguf=None,
                                             gguf_quant=None, llama_cpp_build="b1", mlx=None, mlx_bits=None,
                                             smoke=None)
        self.assertEqual([(e["role"], e["license"]) for e in provenance.licence_chain(manifest)],
                         [("base", "apache-2.0"), ("base upstream", "llama3.2")])

    def test_training_run_chain_has_base_and_dataset_licences(self):
        training = {"run": "r", "dataset": {"sha256": "d", "licenses": ["cc-by-nc-4.0"],
                                            "sources": [{"name": "nc.jsonl", "license": "cc-by-nc-4.0"}]}}
        manifest = provenance.build_manifest(
            base=provenance.repo_record("Qwen/Qwen3-1.7B", "c", "apache-2.0"), adapter=None, chat_template=None,
            gguf=None, gguf_quant=None, llama_cpp_build="b1", mlx=None, mlx_bits=None, smoke=None,
            training=training)
        self.assertEqual(manifest["training"], training)
        chain = provenance.licence_chain(manifest)
        self.assertIn({"role": "dataset", "repo": "nc.jsonl", "license": "cc-by-nc-4.0"}, chain)

    def test_cli_lists_the_chain_and_fails_on_an_unknown_licence(self):
        manifest = {"base": {"repo": "o/m", "license": "mit", "declared_base": [{"repo": "x/y", "license": None}]}}
        path = provenance.write_manifest(self.root, manifest)
        done = subprocess.run([sys.executable, str(CONVERT / "provenance.py"), "licences", str(path)],
                              capture_output=True, text=True, timeout=30)
        self.assertEqual(done.returncode, 1, done.stderr)
        self.assertIn("base upstream\tx/y\tUNKNOWN", done.stdout)
        manifest["base"]["declared_base"][0]["license"] = "apache-2.0"
        provenance.write_manifest(self.root, manifest)
        done = subprocess.run([sys.executable, str(CONVERT / "provenance.py"), "licences", str(path)],
                              capture_output=True, text=True, timeout=30)
        self.assertEqual(done.returncode, 0, done.stderr)


class SmokeFailureTests(unittest.TestCase):
    def test_failed_or_missing_smoke_is_reported(self):
        self.assertEqual(convert.smoke_failures({"gguf": {"passed": False}, "mlx": {"passed": True}}), ["gguf"])
        self.assertEqual(convert.smoke_failures({"skipped": True}), [])


if __name__ == "__main__":
    unittest.main()
