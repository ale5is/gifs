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
    def test_custom_track_entries_use_the_verified_lgp_1p_hashes(self):
        expected = {
            "hastyhedges.lev": "cb3f11a9e457e92cd118d28661923291e65c980b0f757a164ff71aa4425add0a",
            "hastyhedges.vrm": "6dc4dfbce2ba1f380ec80fc1ef97aa7f0d0980885888a4e780ac0f7825c11cbb",
            "wumpaworld.lev": "a0d91706532b52ea177505b5e5d575f3270b78621caeaf7871e885cc80bda647",
            "wumpaworld.vrm": "161262f9ebc8b306e3d8fd83eeb66d427e438a9efe7e1fda672142a806651ea5",
        }
        self.assertEqual({filename: digest for filename, _, digest in plugin.CUSTOM_TRACK_ENTRIES}, expected)

    def test_extract_appends_tracks_to_new_bigfile_slots_and_build_reextracts_them(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            game = root / "disc"
            working = root / "rebuild_PS1"
            project = root / "project"
            plugins = project / "plugins"
            track_root = project / "mods" / "Levels" / "PS1_TrackROM" / "src" / "tracks"
            game.mkdir()
            working.mkdir()
            plugins.mkdir(parents=True)
            track_root.mkdir(parents=True)
            (game / "BIGFILE.BIG").write_bytes(b"original-bigfile")

            entries = []
            for filename, relative_path, _ in plugin.CUSTOM_TRACK_ENTRIES:
                source = track_root / filename
                source.write_bytes((filename + "-test-data").encode("ascii"))
                entries.append((filename, relative_path, plugin._sha256(source)))

            calls = []

            def fake_run(command, check, **kwargs):
                calls.append((command, kwargs))
                cwd = Path(kwargs.get("cwd", os.getcwd()))
                if command[1] == "BIGFILE.BIG" and cwd == game:
                    extracted = game / "bigfile"
                    if extracted.exists():
                        shutil.rmtree(extracted)
                    extracted.mkdir()
                    (extracted / "entry.bin").write_bytes(b"entry")
                    (game / "bigfile.txt").write_text("\n".join(f"retail/{i:03}.bin" for i in range(plugin.BASE_BIGFILE_ENTRY_COUNT)) + "\n", encoding="ascii")
                elif Path(command[1]).name == "bigfile.txt":
                    self.assertEqual(Path(cwd), game)
                    for _, relative_path, _ in entries:
                        self.assertTrue((game / "bigfile" / Path(*relative_path.split("\\"))).is_file())
                    (game / "BIGFILE.BIG").write_bytes(b"rebuilt-bigfile")
                else:
                    self.assertEqual(command[1], "BIGFILE.BIG")
                    extracted = cwd / "bigfile"
                    extracted.mkdir()
                    (cwd / "bigfile.txt").write_text(
                        "\n".join(f"retail/{i:03}.bin" for i in range(plugin.BASE_BIGFILE_ENTRY_COUNT))
                        + "\n"
                        + "\n".join(f"file_{i:04}.bin" for i in range(plugin.BASE_BIGFILE_ENTRY_COUNT, plugin.BASE_BIGFILE_ENTRY_COUNT + len(entries)))
                        + "\n",
                        encoding="ascii",
                    )
                    for i, (filename, _, _) in enumerate(entries, start=plugin.BASE_BIGFILE_ENTRY_COUNT):
                        destination = extracted / f"file_{i:04}.bin"
                        shutil.copy2(track_root / filename, destination)

            original_cwd = os.getcwd()
            try:
                os.chdir(working)
                with patch.object(plugin, "BASE_BIGFILE_ENTRY_COUNT", 608), patch.object(plugin, "CUSTOM_TRACK_ENTRIES", tuple(entries)), patch.object(plugin, "_bigtool", return_value="fake-bigtool.exe"), patch.object(plugin.subprocess, "run", side_effect=fake_run):
                    plugin.extract(str(plugins) + os.sep, str(game) + os.sep, "ntsc-u")
                    lines = (game / "bigfile.txt").read_text(encoding="ascii").splitlines()
                    self.assertEqual(len(lines), 612)
                    self.assertEqual(lines[608:], [entry[1] for entry in entries])
                    plugin.extract(str(plugins) + os.sep, str(game) + os.sep, "ntsc-u")
                    self.assertEqual(len((game / "bigfile.txt").read_text(encoding="ascii").splitlines()), 612)
                    plugin.build(str(plugins) + os.sep, str(game) + os.sep, "ntsc-u")
            finally:
                os.chdir(original_cwd)

            self.assertEqual(len(calls), 4)
            self.assertTrue((game / "BIGFILE.BIG").is_file())
            self.assertFalse((working / "bigfile").exists())

    def test_extract_rejects_missing_bigfile(self):
        with tempfile.TemporaryDirectory() as temporary:
            with patch.object(plugin, "_bigtool", return_value="fake-bigtool.exe"):
                with self.assertRaises(FileNotFoundError):
                    plugin.extract(temporary, temporary + os.sep, "ntsc-u")

    def test_build_rejects_a_changed_retail_bigfile_entry(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            game = root / "disc"
            working = root / "rebuild_PS1"
            project = root / "project"
            plugins = project / "plugins"
            track_root = project / "mods" / "Levels" / "PS1_TrackROM" / "src" / "tracks"
            game.mkdir()
            working.mkdir()
            plugins.mkdir(parents=True)
            track_root.mkdir(parents=True)
            (game / "BIGFILE.BIG").write_bytes(b"original-bigfile")

            entries = []
            for filename, relative_path, _ in plugin.CUSTOM_TRACK_ENTRIES:
                source = track_root / filename
                source.write_bytes((filename + "-test-data").encode("ascii"))
                entries.append((filename, relative_path, plugin._sha256(source)))

            retail_paths = [f"retail/{index:03}.bin" for index in range(608)]
            retail_payloads = {
                relative_path: f"retail-entry-{index}".encode("ascii")
                for index, relative_path in enumerate(retail_paths)
            }

            def fake_run(command, check, **kwargs):
                cwd = Path(kwargs.get("cwd", os.getcwd()))
                if command[1] == "BIGFILE.BIG" and cwd == game:
                    extracted = game / "bigfile"
                    if extracted.exists():
                        shutil.rmtree(extracted)
                    extracted.mkdir()
                    for relative_path, payload in retail_payloads.items():
                        destination = extracted / Path(*relative_path.split("/"))
                        destination.parent.mkdir(parents=True, exist_ok=True)
                        destination.write_bytes(payload)
                    (game / "bigfile.txt").write_text("\n".join(retail_paths) + "\n", encoding="ascii")
                elif Path(command[1]).name == "bigfile.txt":
                    self.assertEqual(cwd, game)
                    (game / "BIGFILE.BIG").write_bytes(b"rebuilt-bigfile")
                else:
                    self.assertEqual(command[1], "BIGFILE.BIG")
                    extracted = cwd / "bigfile"
                    extracted.mkdir()
                    verify_paths = [f"file_{index:04}.bin" for index in range(612)]
                    (cwd / "bigfile.txt").write_text("\n".join(verify_paths) + "\n", encoding="ascii")
                    for index, relative_path in enumerate(retail_paths):
                        source = game / "bigfile" / Path(*relative_path.split("/"))
                        destination = extracted / f"file_{index:04}.bin"
                        if source.is_file():
                            shutil.copy2(source, destination)
                    for index, (filename, _, _) in enumerate(entries, start=608):
                        shutil.copy2(track_root / filename, extracted / f"file_{index:04}.bin")

            original_cwd = os.getcwd()
            try:
                os.chdir(working)
                with patch.object(plugin, "BASE_BIGFILE_ENTRY_COUNT", 608), patch.object(plugin, "CUSTOM_TRACK_ENTRIES", tuple(entries)), patch.object(plugin, "_bigtool", return_value="fake-bigtool.exe"), patch.object(plugin.subprocess, "run", side_effect=fake_run):
                    plugin.extract(str(plugins) + os.sep, str(game) + os.sep, "ntsc-u")
                    plugin.build(str(plugins) + os.sep, str(game) + os.sep, "ntsc-u")
                    (game / "bigfile" / "retail" / "230.bin").write_bytes(b"patched-overlay-230")
                    (game / "bigfile" / "retail" / "232.bin").write_bytes(b"patched-overlay-232")
                    plugin.build(str(plugins) + os.sep, str(game) + os.sep, "ntsc-u")

                    retail_entry = game / "bigfile" / "retail" / "229.bin"
                    retail_entry.write_bytes(b"corrupted-retail-entry")

                    with self.assertRaisesRegex(RuntimeError, "retail BIGFILE entry 229 changed"):
                        plugin.build(str(plugins) + os.sep, str(game) + os.sep, "ntsc-u")
            finally:
                os.chdir(original_cwd)


if __name__ == "__main__":
    unittest.main()
