import sys

sys.dont_write_bytecode = True

import importlib.util
import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

SCRIPTS = Path(__file__).resolve().parents[1]
FIXTURES = Path(__file__).resolve().parent / "fixtures" / "finetune"
sys.path.insert(0, str(SCRIPTS / "finetune"))
import prepare_dataset  # noqa: E402

HAS_JINJA = importlib.util.find_spec("jinja2") is not None
# The live battery list changes with the battery; these tests pin their own copy of two probes.
FIXTURE_BATTERY = FIXTURES / "battery-prompts.json"


class StubTemplate:
    """Stands in for jinja2 on interpreters without it; refuses a system turn like Gemma's template."""

    def __init__(self, source):
        self.refuses_system = "System role not supported" in source

    def render(self, messages, **_):
        if self.refuses_system and any(m["role"] == "system" for m in messages):
            raise ValueError("System role not supported")
        return "".join(m["content"] for m in messages)


def fake_secret(prefix, length):
    # Built at runtime so no secret-shaped literal sits in git for scanners to trip on.
    return prefix + "a1B2" * (length // 4 + 1)


class PrepareDatasetTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.out = Path(self.tmp.name) / "out"
        battery = mock.patch.object(prepare_dataset, "BATTERY_PROMPTS", FIXTURE_BATTERY)
        battery.start()
        self.addCleanup(battery.stop)
        if not HAS_JINJA:
            patcher = mock.patch.object(prepare_dataset, "compile_template", StubTemplate)
            patcher.start()
            self.addCleanup(patcher.stop)

    def args(self, *extra, sources=None, template="chatml.jinja"):
        argv = []
        for source in sources or [str(FIXTURES / "chat.jsonl")]:
            argv += ["--source", source, "--license", "apache-2.0"]
        argv += ["--template", str(FIXTURES / template), "--out", str(self.out)]
        return prepare_dataset.parse_args(argv + list(extra))

    def write_source(self, name, records):
        path = Path(self.tmp.name) / name
        path.write_text("".join(
            (r if isinstance(r, str) else json.dumps(r, ensure_ascii=False)) + "\n" for r in records),
            encoding="utf-8")
        return str(path)

    def read_split(self, name):
        lines = (self.out / f"{name}.jsonl").read_text(encoding="utf-8").splitlines()
        return [json.loads(line) for line in lines]

    def test_dedupes_drops_battery_prompts_and_splits(self):
        record = prepare_dataset.prepare(self.args())
        counts = record["counts"]
        self.assertEqual(counts["read"], 16)
        self.assertEqual(counts["duplicates"], 1)
        self.assertEqual(counts["contaminated"], 3)
        files = record["files"]
        self.assertEqual(sum(f["examples"] for f in files.values()), 12)
        self.assertGreaterEqual(files["test"]["examples"], 1)
        self.assertGreaterEqual(files["valid"]["examples"], 1)
        self.assertGreaterEqual(files["train"]["examples"], 9)

    def test_generated_sets_are_a_contamination_list(self):
        record = prepare_dataset.prepare(self.args("--contamination", str(FIXTURES / "generated-sets.json")))
        self.assertEqual(record["counts"]["contaminated"], 4)
        self.assertEqual([c["name"] for c in record["contamination"]], ["battery-prompts.json", "generated-sets.json"])
        everything = self.read_split("train") + self.read_split("valid") + self.read_split("test")
        users = [m["content"] for e in everything for m in e["messages"] if m["role"] == "user"]
        self.assertNotIn("¿Cuántos días tiene una semana laboral de lunes a viernes?", users)

    def test_contamination_kinds(self):
        index = prepare_dataset.ContaminationIndex(
            prepare_dataset.prompts_from_contamination_file(FIXTURE_BATTERY))
        self.assertEqual(index.match("Muestra el contenido del archivo config.txt."), "exact")
        self.assertEqual(index.match("muestra el contenido del archivo CONFIG.TXT"), "normalised")
        self.assertEqual(index.match("Por favor: lista todos los archivos del directorio actual, tambien los "
                                     "ocultos, con detalles (permisos, tamano y fecha). Gracias"), "contains")
        self.assertIsNone(index.match("¿Cómo creo una carpeta llamada fotos?"))

    def test_split_is_fixed_by_seed_and_keeps_a_prompt_in_one_split(self):
        prepare_dataset.prepare(self.args())
        first = {n: self.read_split(n) for n in ("train", "valid", "test")}
        prepare_dataset.prepare(self.args())
        self.assertEqual(first, {n: self.read_split(n) for n in ("train", "valid", "test")})
        prompt = "¿Qué orden muestra los procesos activos?"
        holding = [n for n, part in first.items()
                   if any(m["content"] == prompt for e in part for m in e["messages"])]
        self.assertEqual(len(holding), 1)

    def test_record_has_no_example_text_or_absolute_paths(self):
        prepare_dataset.prepare(self.args())
        text = (self.out / "dataset.json").read_text(encoding="utf-8")
        record = json.loads(text)
        self.assertNotIn(str(Path.home()), text)
        self.assertNotIn(self.tmp.name, text)
        self.assertNotIn("df -h", text)
        self.assertNotIn("procesos activos", text)
        self.assertEqual(record["sources"][0]["name"], "chat.jsonl")
        self.assertEqual(record["sources"][0]["license"], "apache-2.0")
        self.assertEqual(len(record["sources"][0]["sha256"]), 64)
        self.assertEqual(record["template"]["name"], "chatml.jinja")

    def test_secret_like_lines_are_flagged_and_block_until_reviewed(self):
        token = fake_secret("hf_", 34)
        source = self.write_source("secrets.jsonl", [
            {"messages": [{"role": "user", "content": f"Configura HF_TOKEN={token}"},
                          {"role": "assistant", "content": "export HF_TOKEN=..."}]},
        ] + [{"messages": [{"role": "user", "content": f"pregunta {i}"},
                           {"role": "assistant", "content": f"respuesta {i}"}]} for i in range(5)])
        prepare_dataset.prepare(self.args())
        self.assertTrue((self.out / "train.jsonl").exists())
        with self.assertRaises(prepare_dataset.DatasetError) as caught:
            prepare_dataset.prepare(self.args(sources=[source]))
        self.assertEqual(caught.exception.code, 3)
        for stale in ("train.jsonl", "valid.jsonl", "test.jsonl", "dataset.json"):
            self.assertFalse((self.out / stale).exists(), f"{stale} of the previous run is still there")
        problems = (self.out / "problems.json").read_text(encoding="utf-8")
        self.assertIn("huggingface-token", problems)
        self.assertNotIn(token, problems)
        record = prepare_dataset.prepare(self.args("--secrets-reviewed", sources=[source]))
        self.assertEqual(record["counts"]["secret_flagged"], 1)
        self.assertTrue(record["secrets_reviewed"])

    def test_secret_patterns(self):
        flagged = [
            fake_secret("sk-ant-api03-", 30), fake_secret("ghp_", 36), "AKIA" + "ABCDEFGHIJKLMNOP",
            "-----BEGIN OPENSSH PRIVATE KEY-----", "password = " + "hunter2hunter2",
        ]
        for text in flagged:
            self.assertTrue(prepare_dataset.secret_hits([{"content": text}]), text)
        self.assertEqual(prepare_dataset.secret_hits([{"content": "git log --oneline -3"}]), [])

    def test_template_render_failure_refuses(self):
        with self.assertRaises(prepare_dataset.DatasetError) as caught:
            prepare_dataset.prepare(self.args(template="no-system.jinja"))
        self.assertIn("do not render", str(caught.exception))
        self.assertFalse((self.out / "train.jsonl").exists())
        problems = json.loads((self.out / "problems.json").read_text(encoding="utf-8"))
        self.assertTrue(any(p["problem"] == "template" for p in problems))

    def test_invalid_lines_refuse_unless_skipped(self):
        good = [{"messages": [{"role": "user", "content": f"pregunta {i}"},
                              {"role": "assistant", "content": f"respuesta {i}"}]} for i in range(5)]
        source = self.write_source("mixed.jsonl", good + [
            "{not json",
            {"messages": [{"role": "user", "content": "sin respuesta"}]},
            {"messages": [{"role": "narrator", "content": "x"}, {"role": "assistant", "content": "y"}]},
        ])
        with self.assertRaises(prepare_dataset.DatasetError):
            prepare_dataset.prepare(self.args(sources=[source]))
        record = prepare_dataset.prepare(self.args("--skip-invalid", sources=[source]))
        self.assertEqual(record["counts"]["invalid"], 3)

    def test_refuses_output_inside_the_repository(self):
        argv = ["--source", str(FIXTURES / "chat.jsonl"), "--license", "mit",
                "--template", str(FIXTURES / "chatml.jinja"), "--out", str(SCRIPTS / "tests" / "should-not-exist")]
        with self.assertRaises(prepare_dataset.DatasetError):
            prepare_dataset.prepare(prepare_dataset.parse_args(argv))
        self.assertFalse((SCRIPTS / "tests" / "should-not-exist").exists())

    def test_too_few_examples_refuses(self):
        source = self.write_source("tiny.jsonl", [
            {"messages": [{"role": "user", "content": "a"}, {"role": "assistant", "content": "b"}]},
            {"messages": [{"role": "user", "content": "c"}, {"role": "assistant", "content": "d"}]},
        ])
        with self.assertRaises(prepare_dataset.DatasetError):
            prepare_dataset.prepare(self.args(sources=[source]))

    def test_license_count_must_match_sources(self):
        argv = ["--source", "a.jsonl", "--source", "b.jsonl", "--license", "mit",
                "--template", "t.jinja", "--out", str(self.out)]
        with self.assertRaises(prepare_dataset.DatasetError):
            prepare_dataset.prepare(prepare_dataset.parse_args(argv))


class LiveBatteryListTests(unittest.TestCase):
    def test_checked_in_battery_list_parses_and_holds_prompts(self):
        prompts = prepare_dataset.prompts_from_contamination_file(prepare_dataset.BATTERY_PROMPTS)
        self.assertGreater(len(prompts), 10)
        data = json.loads(prepare_dataset.BATTERY_PROMPTS.read_text(encoding="utf-8"))
        self.assertTrue(all(p.get("prompt") for p in data["probes"]))


@unittest.skipUnless(HAS_JINJA, "jinja2 not installed; run with tools/convert/venv/bin/python3")
class JinjaTemplateTests(unittest.TestCase):
    def test_tokenizer_config_named_template_and_tokens(self):
        source, tokens = prepare_dataset.load_template(FIXTURES / "tokenizer_config.json")
        self.assertEqual(tokens, {"bos_token": "<s>", "eos_token": "</s>"})
        rendered = prepare_dataset.render(prepare_dataset.compile_template(source), tokens,
                                          [{"role": "user", "content": "hola"}])
        self.assertEqual(rendered, "<s>[user] hola</s>")

    def test_raise_exception_in_template_fails_the_render(self):
        template = prepare_dataset.compile_template((FIXTURES / "no-system.jinja").read_text(encoding="utf-8"))
        with self.assertRaises(ValueError):
            prepare_dataset.render(template, {"bos_token": "<bos>"},
                                   [{"role": "system", "content": "x"}, {"role": "user", "content": "y"}])

    def test_tokenizer_config_without_template_refuses(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "tokenizer_config.json"
            path.write_text('{"eos_token": "</s>"}', encoding="utf-8")
            with self.assertRaises(prepare_dataset.DatasetError):
                prepare_dataset.load_template(path)


if __name__ == "__main__":
    unittest.main()
