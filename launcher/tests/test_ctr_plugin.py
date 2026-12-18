import importlib.util
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch


PLUGIN_PATH = Path(__file__).resolve().parents[2] / "plugins" / "plugin.py"
SPEC = importlib.util.spec_from_file_location("ctr_disc_plugin", PLUGIN_PATH)
plugin = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(plugin)


class CtrDiscPluginTests(unittest.TestCase):
    def test_extract_and_build_checks_bigtool_outputs_and_cleans_temp_folder(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            game = root / "disc"
            working = root / "rebuild_PS1"
            game.mkdir()
            working.mkdir()
            (game / "BIGFILE.BIG").write_bytes(b"original-bigfile")

            calls = []

            def fake_run(command, check, **kwargs):
                calls.append((command, kwargs))
                if command[1] == "BIGFILE.BIG":
                    self.assertEqual(kwargs.get("cwd"), str(game) + os.sep)
                    extracted = game / "bigfile"
                    extracted.mkdir()
                    (extracted / "entry.bin").write_bytes(b"entry")
                    (game / "bigfile.txt").write_text("entry list", encoding="ascii")
                else:
                    self.assertTrue((working / "bigfile" / "entry.bin").is_file())
                    (game / "BIGFILE.BIG").write_bytes(b"rebuilt-bigfile")

            original_cwd = os.getcwd()
            try:
                os.chdir(working)
                with patch.object(plugin, "_bigtool", return_value="fake-bigtool.exe"), patch.object(plugin.subprocess, "run", side_effect=fake_run):
                    plugin.extract(str(root / "plugins"), str(game) + os.sep, "ntsc-u")
                    plugin.build(str(root / "plugins"), str(game) + os.sep, "ntsc-u")
            finally:
                os.chdir(original_cwd)

            self.assertEqual(len(calls), 2)
            self.assertTrue((game / "BIGFILE.BIG").is_file())
            self.assertFalse((working / "bigfile").exists())

    def test_extract_rejects_missing_bigfile(self):
        with tempfile.TemporaryDirectory() as temporary:
            with patch.object(plugin, "_bigtool", return_value="fake-bigtool.exe"):
                with self.assertRaises(FileNotFoundError):
                    plugin.extract(temporary, temporary + os.sep, "ntsc-u")


if __name__ == "__main__":
    unittest.main()
