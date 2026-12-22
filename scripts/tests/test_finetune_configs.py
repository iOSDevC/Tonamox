import importlib.util
import unittest
from pathlib import Path

CONFIGS = Path(__file__).resolve().parents[1] / "finetune" / "configs"
SIZES = ["le-1b", "1-2b", "3-4b"]

# Keys of mlx_lm.lora CONFIG_DEFAULTS in mlx-lm 0.32.2 that a starting config may set.
KNOWN_KEYS = {
    "fine_tune_type", "optimizer", "optimizer_config", "seed", "num_layers", "batch_size", "iters", "val_batches",
    "learning_rate", "steps_per_report", "steps_per_eval", "save_every", "test_batches", "max_seq_length",
    "grad_checkpoint", "grad_accumulation_steps", "clear_cache_threshold", "lr_schedule", "lora_parameters",
    "mask_prompt",
}
# train_mlx.sh owns these per run; a config that set them would hide what the run actually used.
RUN_KEYS = {"model", "data", "adapter_path", "train", "test", "resume_adapter_file", "config"}
REQUIRED = {"fine_tune_type", "mask_prompt", "seed", "num_layers", "batch_size", "iters", "learning_rate",
            "test_batches", "max_seq_length", "lora_parameters"}


def scalar(text):
    if text in ("true", "false"):
        return text == "true"
    for kind in (int, float):
        try:
            return kind(text)
        except ValueError:
            pass
    return text


def load_simple_yaml(path):
    """The subset the configs use: `key: scalar` and one level of two-space nesting. PyYAML is not in python3."""
    root, current = {}, None
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.split(" #")[0].rstrip() if not raw.lstrip().startswith("#") else ""
        if not line:
            continue
        key, _, value = line.strip().partition(":")
        value = value.strip()
        if raw.startswith("  "):
            if current is None:
                raise ValueError(f"{path.name}: nested key without parent: {raw}")
            current[key] = scalar(value)
        elif value:
            root[key], current = scalar(value), None
        else:
            root[key] = current = {}
    return root


class FinetuneConfigTests(unittest.TestCase):
    def configs(self):
        return {size: load_simple_yaml(CONFIGS / f"{size}.yaml") for size in SIZES}

    def test_one_config_per_size_and_nothing_else(self):
        self.assertEqual(sorted(p.stem for p in CONFIGS.glob("*.yaml")), sorted(SIZES))

    def test_schema(self):
        for size, config in self.configs().items():
            with self.subTest(size=size):
                self.assertTrue(REQUIRED <= set(config), REQUIRED - set(config))
                self.assertFalse(set(config) & RUN_KEYS)
                self.assertTrue(set(config) <= KNOWN_KEYS, set(config) - KNOWN_KEYS)
                self.assertEqual(config["fine_tune_type"], "lora")
                self.assertIs(config["mask_prompt"], True)
                self.assertEqual(config["test_batches"], -1, "held-out perplexity must use the whole test split")
                self.assertTrue(config["num_layers"] == -1 or config["num_layers"] > 0)
                self.assertIsInstance(config["learning_rate"], float)
                self.assertTrue(0 < config["learning_rate"] <= 1e-3)
                self.assertGreater(config["iters"], 0)
                self.assertGreaterEqual(config["batch_size"], 1)
                lora = config["lora_parameters"]
                self.assertEqual(set(lora), {"rank", "scale", "dropout"})
                self.assertIn(lora["rank"], (4, 8, 16, 32, 64))
                self.assertGreater(lora["scale"], 0)
                self.assertTrue(0 <= lora["dropout"] <= 0.5)

    def test_larger_bases_never_ask_for_more_memory_per_step(self):
        configs = [self.configs()[size] for size in SIZES]
        for smaller, larger in zip(configs, configs[1:]):
            self.assertLessEqual(larger["batch_size"], smaller["batch_size"])
            self.assertLessEqual(larger["lora_parameters"]["rank"], smaller["lora_parameters"]["rank"])
            self.assertLessEqual(larger["max_seq_length"], smaller["max_seq_length"])

    @unittest.skipUnless(importlib.util.find_spec("yaml"), "PyYAML not installed")
    def test_simple_parser_agrees_with_pyyaml(self):
        import yaml
        for size in SIZES:
            path = CONFIGS / f"{size}.yaml"
            self.assertEqual(load_simple_yaml(path), yaml.safe_load(path.read_text(encoding="utf-8")), size)


if __name__ == "__main__":
    unittest.main()
