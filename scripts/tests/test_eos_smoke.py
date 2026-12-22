"""scripts/convert/eos_smoke.py against a stub llama-completion and stub mlx_lm.generate output."""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import os
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path

CONVERT = Path(__file__).resolve().parents[1] / "convert"
sys.path.insert(0, str(CONVERT))

import eos_smoke  # noqa: E402

LOOP = " ".join(["Router(config)# interface GigabitEthernet0/1 no shutdown exit"] * 40)
STUB = """#!/bin/sh
case "$STUB_MODE" in
  eos)   printf 'Paris is the capital of France.\\n [end of text]\\n' ;;
  limit) i=0; while [ $i -lt 256 ]; do printf 'word%s ' "$i"; i=$((i+1)); done ;;
  loop)  printf '%s [end of text]\\n' "$STUB_LOOP" ;;
  empty) printf ' [end of text]\\n' ;;
  crash) echo 'error: failed to load model' >&2; exit 1 ;;
esac
"""


class StubBinaryTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.binary = Path(self.tmp.name) / "llama-completion"
        self.binary.write_text(STUB)
        self.binary.chmod(self.binary.stat().st_mode | stat.S_IXUSR)
        self.addCleanup(os.environ.pop, "STUB_MODE", None)
        os.environ["STUB_LOOP"] = LOOP
        self.addCleanup(os.environ.pop, "STUB_LOOP", None)

    def smoke(self, mode: str) -> dict:
        os.environ["STUB_MODE"] = mode
        return eos_smoke.smoke_gguf(self.binary, Path(self.tmp.name) / "model.gguf")

    def test_terminating_answer_passes(self):
        result = self.smoke("eos")
        self.assertTrue(result["passed"], result)
        self.assertEqual(len(result["prompts"]), 3)
        self.assertEqual(result["prompts"][0]["excerpt"], "Paris is the capital of France.")

    def test_answer_cut_by_token_limit_fails(self):
        result = self.smoke("limit")
        self.assertFalse(result["passed"])
        self.assertFalse(result["prompts"][0]["eos"])
        self.assertFalse(result["prompts"][0]["loop"])

    def test_looping_answer_fails_even_when_it_stops(self):
        result = self.smoke("loop")
        self.assertFalse(result["passed"])
        self.assertTrue(result["prompts"][0]["eos"])
        self.assertTrue(result["prompts"][0]["loop"])

    def test_empty_answer_fails(self):
        self.assertFalse(self.smoke("empty")["passed"])

    def test_crashing_binary_fails(self):
        result = self.smoke("crash")
        self.assertFalse(result["passed"])
        self.assertEqual(result["prompts"][0]["error"], "exit 1")

    def test_missing_binary_fails(self):
        result = eos_smoke.smoke_gguf(Path(self.tmp.name) / "absent", Path("m.gguf"))
        self.assertFalse(result["passed"])
        self.assertEqual(result["prompts"][0]["error"], "FileNotFoundError")

    def test_cli_exit_code_follows_the_verdict(self):
        env = {**os.environ, "STUB_MODE": "loop"}
        done = subprocess.run([sys.executable, str(CONVERT / "eos_smoke.py"), "gguf", str(self.binary), "m.gguf"],
                              capture_output=True, text=True, env=env, timeout=60)
        self.assertEqual(done.returncode, 1, done.stderr)
        env["STUB_MODE"] = "eos"
        done = subprocess.run([sys.executable, str(CONVERT / "eos_smoke.py"), "gguf", str(self.binary), "m.gguf"],
                              capture_output=True, text=True, env=env, timeout=60)
        self.assertEqual(done.returncode, 0, done.stderr)


class CommandTests(unittest.TestCase):
    def test_llama_command_uses_the_gguf_template_single_turn(self):
        command = eos_smoke.llama_command("llama-completion", "m.gguf", "hi")
        for flag in ("-cnv", "-st", "--jinja", "--no-display-prompt"):
            self.assertIn(flag, command)
        self.assertEqual(command[command.index("-n") + 1], "256")
        self.assertNotIn("-no-cnv", command)

    def test_mlx_command_keeps_the_chat_template(self):
        command = eos_smoke.mlx_command("python", "dir", "hi")
        self.assertNotIn("--ignore-chat-template", command)
        self.assertEqual(command[command.index("--max-tokens") + 1], "256")


class ParseTests(unittest.TestCase):
    def test_mlx_stop_before_limit_is_eos(self):
        out = "==========\nHola, ¿qué tal?\n==========\nPrompt: 12 tokens, 1.0 tokens-per-sec\n" \
              "Generation: 7 tokens, 30.0 tokens-per-sec\nPeak memory: 1.000 GB\n"
        self.assertEqual(eos_smoke.parse_mlx(out, 256), ("Hola, ¿qué tal?", True))

    def test_mlx_reaching_limit_is_not_eos(self):
        out = "==========\nmore more\n==========\nGeneration: 256 tokens, 30.0 tokens-per-sec\n"
        self.assertEqual(eos_smoke.parse_mlx(out, 256), ("more more", False))

    def test_mlx_without_output_is_not_eos(self):
        self.assertEqual(eos_smoke.parse_mlx("Traceback ...", 256), ("", False))

    def test_mlx_loop_fails_through_run_smoke(self):
        def runner(cmd, **_):
            out = f"==========\n{LOOP}\n==========\nGeneration: 120 tokens, 1 tokens-per-sec\n"
            return subprocess.CompletedProcess(cmd, 0, out, "")

        result = eos_smoke.smoke_mlx("python", Path("dir"), runner=runner)
        self.assertFalse(result["passed"])
        self.assertTrue(all(p["loop"] for p in result["prompts"]))


class LoopTests(unittest.TestCase):
    def test_window_repeated_three_times_is_a_loop(self):
        self.assertTrue(eos_smoke.has_loop(" ".join([f"w{i}" for i in range(32)] * 3)))

    def test_window_repeated_twice_is_not(self):
        self.assertFalse(eos_smoke.has_loop(" ".join([f"w{i}" for i in range(32)] * 2)))

    def test_ordinary_prose_is_not(self):
        self.assertFalse(eos_smoke.has_loop(" ".join(f"w{i}" for i in range(300))))


if __name__ == "__main__":
    unittest.main()
