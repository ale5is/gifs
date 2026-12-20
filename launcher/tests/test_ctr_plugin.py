import importlib.util
import os
import shutil
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch


PLUGIN_PATH = Path(__file__).resolve().parents[2] / "plugins" / "plugin.py"
SPEC = importlib.util.spec_from_file_location("ctr_disc_plugin", PLUGIN_PATH)
plugin = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(plugin)


class CtrDiscPluginTests(unittest.TestCase):
    def _fixture(self, root: Path):
        game = root / "disc"
        project = root / "project"
        plugins = project / "plugins"
        track_root = project / "mods" / "Levels" / "PS1_TrackROM" / "src" / "tracks"
        game.mkdir()
        plugins.mkdir(parents=True)
        track_root.mkdir(parents=True)

        entries = []
        for index, filename, relative_path, _ in plugin.LGP_REPLACEMENT_ENTRIES:
            source = track_root / filename
            source.write_bytes((filename + "-verified-test-data").encode("ascii"))
            entries.append((index, filename, relative_path, plugin._sha256(source)))

        retail_paths = [f"retail/{index:03}.bin" for index in range(plugin.BASE_BIGFILE_ENTRY_COUNT)]
        for index, _, relative_path, _ in entries:
            retail_paths[index] = relative_path
        retail_payloads = {
            relative_path: f"retail-entry-{index}".encode("ascii")
            for index, relative_path in enumerate(retail_paths)
        }
        (game / "BIGFILE.BIG").write_bytes(b"original-bigfile")
        return game, plugins, track_root, entries, retail_paths, retail_payloads

    def test_replacement_entries_target_only_the_two_retail_1p_slots(self):
        expected = {
            24: ("hastyhedges.vrm", "levels\\tracks\\island1\\1P\\data.vrm"),
            25: ("hastyhedges.lev", "levels\\tracks\\island1\\1P\\data.lev"),
            32: ("wumpaworld.vrm", "levels\\tracks\\temple1\\1P\\data.vrm"),
            33: ("wumpaworld.lev", "levels\\tracks\\temple1\\1P\\data.lev"),
        }
        self.assertEqual(
            {index: (filename, path) for index, filename, path, _ in plugin.LGP_REPLACEMENT_ENTRIES},
            expected,
        )
        self.assertEqual(plugin.BASE_BIGFILE_ENTRY_COUNT, 608)

    def test_extract_and_build_replace_assets_without_appending_or_shifting_entries(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            game, plugins, track_root, entries, retail_paths, retail_payloads = self._fixture(root)
            calls = []

            def fake_run(command, check, **kwargs):
                calls.append((command, kwargs))
                cwd = Path(kwargs.get("cwd", os.getcwd()))
                if command[1] == "BIGFILE.BIG" and cwd == game:
                    extracted = game / "bigfile"
                    if extracted.exists():
                        shutil.rmtree(extracted)
                    extracted.mkdir()
                    for relative_path, payload in retail_payloads.items():
                        destination = extracted / Path(*relative_path.split("\\"))
                        destination.parent.mkdir(parents=True, exist_ok=True)
                        destination.write_bytes(payload)
                    (game / "bigfile.txt").write_text("\n".join(retail_paths) + "\n", encoding="ascii")
                elif Path(command[1]).name == "bigfile.txt":
                    self.assertEqual(cwd, game)
                    lines = (game / "bigfile.txt").read_text(encoding="ascii").splitlines()
                    self.assertEqual(len(lines), 608)
                    for index, filename, relative_path, expected_hash in entries:
                        target = game / "bigfile" / Path(*relative_path.split("\\"))
                        self.assertEqual(plugin._sha256(target), expected_hash)
                        self.assertEqual(lines[index].lower(), relative_path.lower())
                    (game / "BIGFILE.BIG").write_bytes(b"rebuilt-bigfile")
                else:
                    self.assertEqual(command[1], "BIGFILE.BIG")
                    verify_folder = cwd / "bigfile"
                    verify_folder.mkdir()
                    (cwd / "bigfile.txt").write_text("\n".join(retail_paths) + "\n", encoding="ascii")
                    for relative_path in retail_paths:
                        source = game / "bigfile" / Path(*relative_path.split("\\"))
                        destination = verify_folder / Path(*relative_path.split("\\"))
                        destination.parent.mkdir(parents=True, exist_ok=True)
                        shutil.copy2(source, destination)

            with patch.object(plugin, "LGP_REPLACEMENT_ENTRIES", tuple(entries)), patch.object(
                plugin, "_bigtool", return_value="fake-bigtool.exe"
            ), patch.object(plugin.subprocess, "run", side_effect=fake_run):
                plugin.extract(str(plugins) + os.sep, str(game) + os.sep, "ntsc-u")
                lines = (game / "bigfile.txt").read_text(encoding="ascii").splitlines()
                self.assertEqual(len(lines), 608)
                for index, filename, relative_path, expected_hash in entries:
                    target = game / "bigfile" / Path(*relative_path.split("\\"))
                    self.assertEqual(plugin._sha256(target), expected_hash)
                    self.assertEqual(lines[index].lower(), relative_path.lower())

                # The two overlay entries are independently rebuilt by buildList.
                for index in (230, 232):
                    relative_path = lines[index]
                    target = game / "bigfile" / Path(*relative_path.split("\\"))
                    target.write_bytes(f"patched-overlay-{index}".encode("ascii"))

                plugin.build(str(plugins) + os.sep, str(game) + os.sep, "ntsc-u")
                self.assertEqual(len(calls), 3)
                self.assertEqual(len(lines), 608)
                self.assertTrue((game / "BIGFILE.BIG").is_file())

                # A non-target retail entry must still be byte-identical.
                corrupted = game / "bigfile" / Path(*lines[229].split("\\"))
                corrupted.write_bytes(b"corrupted-retail-entry")
                with self.assertRaisesRegex(RuntimeError, "retail BIGFILE entry 229 changed"):
                    plugin.build(str(plugins) + os.sep, str(game) + os.sep, "ntsc-u")

    def test_extract_rejects_a_retail_slot_path_mismatch(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            game, plugins, _, entries, retail_paths, retail_payloads = self._fixture(root)

            def fake_run(command, check, **kwargs):
                extracted = game / "bigfile"
                extracted.mkdir(exist_ok=True)
                (game / "bigfile.txt").write_text("\n".join(retail_paths) + "\n", encoding="ascii")
                for relative_path, payload in retail_payloads.items():
                    destination = extracted / Path(*relative_path.split("\\"))
                    destination.parent.mkdir(parents=True, exist_ok=True)
                    destination.write_bytes(payload)

            bad_paths = list(entries)
            index, filename, _, digest = bad_paths[0]
            bad_paths[0] = (index, filename, "levels\\tracks\\wrong\\1P\\data.vrm", digest)
            with patch.object(plugin, "LGP_REPLACEMENT_ENTRIES", tuple(bad_paths)), patch.object(
                plugin, "_bigtool", return_value="fake-bigtool.exe"
            ), patch.object(plugin.subprocess, "run", side_effect=fake_run):
                with self.assertRaisesRegex(RuntimeError, "refusing to replace an unknown slot"):
                    plugin.extract(str(plugins) + os.sep, str(game) + os.sep, "ntsc-u")


if __name__ == "__main__":
    unittest.main()
