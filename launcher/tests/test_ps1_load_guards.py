import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
CUSTOM_LOADER = ROOT / "mods" / "Levels" / "PS1_TrackROM" / "src" / "LOAD_TenStages.c"
REFERENCE_LOADER = ROOT / "decompile" / "General" / "LOAD" / "LOAD_A45_TenStages.c"


class Ps1LoadGuardTests(unittest.TestCase):
    def test_ps1_build_skips_cutscene_audio_backup(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        guard = source.index("#ifndef REBUILD_PS1", source.index("case 0:"))
        call = source.index("Cutscene_VolumeBackup();", guard)
        end_guard = source.index("#endif", call)
        self.assertLess(guard, call)
        self.assertLess(call, end_guard)

    def test_gasmoxian_first_load_skips_copyright_vram(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        guard = source.index("#if !defined(REBUILD_PC) && !defined(USE_GASMOXIAN)", source.index("case 0:"))
        load = source.index("LOAD_VramFile(bigfile, 0x1fe", guard)
        display = source.index("MainInit_VRAMDisplay();", load)
        end_guard = source.index("#endif", display)
        self.assertLess(guard, load)
        self.assertLess(load, display)
        self.assertLess(display, end_guard)

    def test_custom_loader_keeps_reference_boot_guards(self):
        custom = CUSTOM_LOADER.read_text(encoding="utf-8")
        reference = REFERENCE_LOADER.read_text(encoding="utf-8")
        self.assertIn("#ifndef REBUILD_PS1", reference)
        self.assertIn("#if !defined(REBUILD_PC) && !defined(USE_GASMOXIAN)", reference)
        self.assertIn("#ifndef REBUILD_PS1", custom)
        self.assertIn("#if !defined(REBUILD_PC) && !defined(USE_GASMOXIAN)", custom)


if __name__ == "__main__":
    unittest.main()
