import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
HEADER = ROOT / "decompile" / "General" / "AltMods" / "Gasmoxian" / "custom_tracks.h"
MENU = ROOT / "decompile" / "General" / "AltMods" / "Gasmoxian" / "menu.c"
LOADER = ROOT / "mods" / "Levels" / "PS1_TrackROM" / "src" / "LOAD_TenStages.c"
PLUGIN = ROOT / "plugins" / "plugin.py"


class GasmoxianTrackRegistryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.header = HEADER.read_text(encoding="utf-8")
        cls.menu = MENU.read_text(encoding="utf-8")
        cls.loader = LOADER.read_text(encoding="utf-8")
        cls.plugin = PLUGIN.read_text(encoding="utf-8")

    def test_registry_is_the_single_mapping_for_custom_track_ids_and_bigfile_pairs(self):
        entries = re.findall(
            r"^\s*X\((GASMOXIAN_TRACK_[A-Z_]+),\s*(\d+),\s*(\d+),\s*\"([^\"]+)\"\)",
            self.header,
            re.MULTILINE,
        )
        self.assertEqual(
            entries,
            [
                ("GASMOXIAN_TRACK_HASTY_HEDGES", "608", "609", "HASTY HEDGES"),
                ("GASMOXIAN_TRACK_WUMPA_WORLD", "610", "611", "WUMPA WORLD"),
            ],
        )
        ids = {
            name: int(value, 0)
            for name, value in re.findall(r"#define\s+(GASMOXIAN_TRACK_[A-Z_]+)\s+(0x[0-9a-fA-F]+|\d+)", self.header)
        }
        self.assertEqual([ids[name] for name, *_ in entries], [20, 21])

    def test_menu_and_loader_consume_the_shared_registry(self):
        self.assertIn("GASMOXIAN_FindCustomTrack(id)", self.menu)
        self.assertIn("GASMOXIAN_FindCustomTrack(octr->levelID)", self.menu)
        self.assertIn("GASMOXIAN_FindCustomTrack(gGT->levelID)", self.loader)
        self.assertNotIn("customTrackOffset", self.loader)

    def test_python_bigfile_packager_uses_the_same_lev_vrm_slot_order(self):
        entries = re.findall(
            r'\("([^\"]+)",\s*"([^\"]+)",\s*"([0-9a-f]{64})"\)',
            self.plugin,
        )
        self.assertEqual(
            [(filename, path) for filename, path, _ in entries],
            [
                ("hastyhedges.lev", "levels\\\\tracks\\\\gasmoxian\\\\hastyhedges\\\\data.lev"),
                ("hastyhedges.vrm", "levels\\\\tracks\\\\gasmoxian\\\\hastyhedges\\\\data.vrm"),
                ("wumpaworld.lev", "levels\\\\tracks\\\\gasmoxian\\\\wumpaworld\\\\data.lev"),
                ("wumpaworld.vrm", "levels\\\\tracks\\\\gasmoxian\\\\wumpaworld\\\\data.vrm"),
            ],
        )
        self.assertEqual(
            [digest for _, _, digest in entries],
            [
                "cb3f11a9e457e92cd118d28661923291e65c980b0f757a164ff71aa4425add0a",
                "6dc4dfbce2ba1f380ec80fc1ef97aa7f0d0980885888a4e780ac0f7825c11cbb",
                "a0d91706532b52ea177505b5e5d575f3270b78621caeaf7871e885cc80bda647",
                "161262f9ebc8b306e3d8fd83eeb66d427e438a9efe7e1fda672142a806651ea5",
            ],
        )
        self.assertIn("BASE_BIGFILE_ENTRY_COUNT = 608", self.plugin)


if __name__ == "__main__":
    unittest.main()
