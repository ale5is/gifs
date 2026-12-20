import copy
import importlib.util
import json
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
MANIFEST = ROOT / "mods" / "Levels" / "PS1_TrackROM" / "tracks.manifest.json"
HEADER = ROOT / "decompile" / "General" / "AltMods" / "Gasmoxian" / "custom_tracks_registry.h"
MENU = ROOT / "decompile" / "General" / "AltMods" / "Gasmoxian" / "menu.c"
LOADER = ROOT / "mods" / "Levels" / "PS1_TrackROM" / "src" / "LOAD_TenStages.c"
PLUGIN_PATH = ROOT / "plugins" / "plugin.py"
GENERATOR_PATH = ROOT / "tools" / "gasmoxian_tracks" / "generate_registry.py"
BACKUP_BUILDER = ROOT / "launcher" / "Build-GasmoxianBackup.ps1"


def _load_module(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class GasmoxianTrackRegistryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
        cls.header = HEADER.read_text(encoding="utf-8")
        cls.menu = MENU.read_text(encoding="utf-8")
        cls.loader = LOADER.read_text(encoding="utf-8")
        cls.plugin_source = PLUGIN_PATH.read_text(encoding="utf-8")
        cls.plugin = _load_module("gasmoxian_track_plugin", PLUGIN_PATH)
        cls.generator = _load_module("gasmoxian_track_registry_generator", GENERATOR_PATH)

    def test_generated_c_header_is_exactly_derived_from_the_manifest(self):
        data = self.generator.load_manifest()
        self.assertEqual(self.header, self.generator.render_header(data))
        self.assertIn('#define GASMOXIAN_TRACK_HASTY_HEDGES 0x14', self.header)
        self.assertIn('#define GASMOXIAN_TRACK_WUMPA_WORLD 0x15', self.header)
        self.assertIn('X(GASMOXIAN_TRACK_HASTY_HEDGES, 608, 609, "HASTY HEDGES", GASMOXIAN_TRACK_MODE_RACE)', self.header)
        self.assertIn('X(GASMOXIAN_TRACK_WUMPA_WORLD, 610, 611, "WUMPA WORLD", GASMOXIAN_TRACK_MODE_RACE)', self.header)

    def test_lrpg2_race_tracks_are_registered_with_their_existing_retail_slots(self):
        data = self.generator.load_manifest()
        tracks = [track for track in data["tracks"] if track["symbol"].startswith("GASMOXIAN_TRACK_LRPG2_")]
        self.assertEqual(len(tracks), 19)
        self.assertEqual([track["level_id"] for track in tracks], list(range(19)))
        self.assertEqual([track["lev_bigfile_index"] for track in tracks], list(range(1, 146, 8)))
        self.assertEqual([track["vrm_bigfile_index"] for track in tracks], list(range(0, 145, 8)))
        self.assertLessEqual(max(track["lev_size"] for track in tracks), 0x00200000)
        self.assertIn('X(GASMOXIAN_TRACK_LRPG2_00, 1, 0, "NEON PARADISE", GASMOXIAN_TRACK_MODE_RACE)', self.header)
        self.assertIn('X(GASMOXIAN_TRACK_LRPG2_17, 137, 136, "CROW FOREST", GASMOXIAN_TRACK_MODE_RACE)', self.header)
        self.assertIn('X(GASMOXIAN_TRACK_LRPG2_18, 145, 144, "ICY TRACK", GASMOXIAN_TRACK_MODE_BATTLE)', self.header)
        self.assertIn('X(GASMOXIAN_TRACK_HASTY_HEDGES, 608, 609, "HASTY HEDGES", GASMOXIAN_TRACK_MODE_RACE)', self.header)
        self.assertIn('X(GASMOXIAN_TRACK_WUMPA_WORLD, 610, 611, "WUMPA WORLD", GASMOXIAN_TRACK_MODE_RACE)', self.header)

    def test_lrpg2_battle_map_is_not_registered_as_a_race(self):
        data = self.generator.load_manifest()
        battle = next(track for track in data["tracks"] if track["level_id"] == 18)
        self.assertEqual(battle["display_name"], "ICY TRACK")
        self.assertEqual(battle["mode"], "battle")
        self.assertEqual(self.generator.load_lrpg2_tracks()[-1]["mode"], "battle")

    def test_custom_track_mode_selects_race_or_battle_runtime_paths(self):
        custom_header = (ROOT / "decompile" / "General" / "AltMods" / "Gasmoxian" / "custom_tracks.h").read_text(encoding="utf-8")
        states = (ROOT / "decompile" / "General" / "AltMods" / "Gasmoxian" / "states.c").read_text(encoding="utf-8")
        hooks = (ROOT / "decompile" / "General" / "AltMods" / "Gasmoxian" / "hooks.c").read_text(encoding="utf-8")
        battle_runtime = (ROOT / "mods" / "Levels" / "PS1_TrackROM" / "src" / "battle_runtime.c").read_text(encoding="utf-8")
        self.assertIn("GASMOXIAN_IS_CUSTOM_RACE_TRACK", custom_header)
        self.assertIn("GASMOXIAN_IS_CUSTOM_BATTLE_TRACK", custom_header)
        self.assertIn("GASMOXIAN_IS_CUSTOM_RACE_TRACK(octr->levelID)", states)
        self.assertIn("GASMOXIAN_IS_CUSTOM_BATTLE_TRACK(octr->levelID)", states)
        self.assertIn("GASMOXIAN_IS_CUSTOM_BATTLE_TRACK(gGT->levelID)", hooks)
        self.assertIn("GASMOXIAN_IS_CUSTOM_RACE_TRACK(gGT->levelID)", hooks)
        self.assertIn("GASMOXIAN_IS_CUSTOM_RACE_TRACK(gGT->levelID)", battle_runtime)

    def test_registry_build_workflow_runs_when_lrpg2_manifest_changes(self):
        workflow = (ROOT / ".github" / "workflows" / "build-gasmoxian-local-host.yml").read_text(encoding="utf-8")
        self.assertIn("tools/lrpg2_tracks/**", workflow)
        self.assertIn("python tools/gasmoxian_tracks/generate_registry.py --check", workflow)

    def test_backup_builder_handles_expected_python_probe_failures_and_preserves_wheel_script_quotes(self):
        script = BACKUP_BUILDER.read_text(encoding="utf-8")
        self.assertIn("function Invoke-PythonLogged", script)
        self.assertIn("$ErrorActionPreference = 'Continue'", script)
        self.assertIn("Set-Content -LiteralPath $extractScript -Value $extractCode -Encoding UTF8", script)
        self.assertIn("Invoke-PythonLogged -PythonExe $PythonExe -Arguments @($extractScript, $wheel.FullName, $SitePackages)", script)
        self.assertNotIn("& $PythonExe -c $extractCode", script)

    def test_manifest_rejects_noncontiguous_slots_before_generating_c(self):
        invalid = copy.deepcopy(self.manifest)
        invalid["tracks"][1]["lev_bigfile_index"] = 620
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "tracks.manifest.json"
            path.write_text(json.dumps(invalid), encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "contiguous LEV/VRM pair"):
                self.generator.load_manifest(path)

    def test_menu_and_loader_consume_the_generated_registry(self):
        self.assertIn('#include "custom_tracks.h"', self.menu)
        self.assertIn("GASMOXIAN_FindCustomTrack(id)", self.menu)
        self.assertIn("GASMOXIAN_FindCustomTrack(octr->levelID)", self.menu)
        self.assertIn("GASMOXIAN_FindCustomTrack(gGT->levelID)", self.loader)
        self.assertNotIn("customTrackOffset", self.loader)

    def test_bigfile_packager_consumes_manifest_names_paths_hashes_and_base_count(self):
        expected = []
        for track in self.manifest["tracks"]:
            expected.extend(
                [
                    (track["lev_file"], track["lev_bigfile_path"].replace("/", "\\"), track["lev_sha256"]),
                    (track["vrm_file"], track["vrm_bigfile_path"].replace("/", "\\"), track["vrm_sha256"]),
                ]
            )
        self.assertEqual(self.plugin.BASE_BIGFILE_ENTRY_COUNT, self.manifest["base_bigfile_entry_count"])
        self.assertEqual(self.plugin.CUSTOM_TRACK_ENTRIES, tuple(expected))
        self.assertNotIn("hastyhedges.lev", self.plugin_source)
        self.assertNotIn("wumpaworld.lev", self.plugin_source)


if __name__ == "__main__":
    unittest.main()
