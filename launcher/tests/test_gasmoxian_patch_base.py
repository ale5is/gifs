import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
BUILDER = ROOT / "launcher" / "Build-GasmoxianBackup.ps1"


class GasmoxianPatchBaseTests(unittest.TestCase):
    def test_builder_applies_the_pinned_official_xdelta_to_the_clean_bin(self):
        source = BUILDER.read_text(encoding="utf-8")
        self.assertIn(
            "https://github.com/kkv0n/Penguin-MODSK/releases/download/Patch/octr_gasmoxian.xdelta",
            source,
        )
        self.assertIn(
            "D4E9BA448369B9AC6CB179D16E19052C74763D0ECA619599ECBE9529C9485AE8",
            source,
        )
        self.assertIn(
            "https://raw.githubusercontent.com/kkv0n/Gasmox-Launcher/b796ab884e4248b7e8242f03e671bedb5cabd82f/third_party/xdelta.native.3.0.11.1/build/Windows/xdelta3.exe",
            source,
        )
        self.assertIn("'-d -f -s", source)
        self.assertIn("606366768", source)
        self.assertIn(
            "CC03EEB8EB36E848A978564A53C073234E07544E0E0B94A762DD81561B7C4E07",
            source,
        )

    def test_builder_replaces_existing_gasmoxian_root_module_without_duplicate_xml(self):
        source = BUILDER.read_text(encoding="utf-8")
        self.assertIn("for existing in list(dir_tree):", source)
        self.assertIn('existing.attrib.get("name", "").upper() == filename', source)
        self.assertIn("dir_tree.remove(existing)", source)


if __name__ == "__main__":
    unittest.main()
