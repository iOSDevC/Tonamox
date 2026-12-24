import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class E5ManifestTests(unittest.TestCase):
    def test_script_writes_the_schema_the_loader_accepts(self):
        loader = (ROOT / "Sources/TonamoxCore/SystemTools/TextEmbeddingModel.swift").read_text()
        script = (ROOT / "scripts/embeddings/convert_e5_coreml.py").read_text()
        accepted = re.search(r'schemaName = "([^"]+)"', loader).group(1)
        written = re.search(r'"schema": "([^"]+)"', script).group(1)
        self.assertEqual(written, accepted)


if __name__ == "__main__":
    unittest.main()
