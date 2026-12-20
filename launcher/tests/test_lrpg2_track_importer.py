import json
import re
import unittest
from pathlib import Path, PurePosixPath


ROOT = Path(__file__).resolve().parents[2]
PROFILE_PATH = ROOT / "tools" / "lrpg2_tracks" / "source_profiles.json"
MANIFEST_PATH = ROOT / "tools" / "lrpg2_tracks" / "tracks.manifest.json"
SCHEMA_PATH = ROOT / "tools" / "lrpg2_tracks" / "manifest.schema.json"

SOURCE_BASE_SHA256 = "F780BF2331476AABFC00772FA758B12DD95EBFBC907968132CBD3CDD4E2C07C0"
SOURCE_PATCH_SHA256 = "917ABDF79AE8EDEAE3DBE26FE85EDC8E3AE60E360D2118E44A9616F0A7140500"
PATCHED_SOURCE_SHA256 = "B74C0CE0153C69572A410F72753C0F845401FAE01276EE8E0A3843265218DA7B"

PROTECTED_ENTRIES = {
    608: "cb3f11a9e457e92cd118d28661923291e65c980b0f757a164ff71aa4425add0a",
    609: "6dc4dfbce2ba1f380ec80fc1ef97aa7f0d0980885888a4e780ac0f7825c11cbb",
    610: "a0d91706532b52ea177505b5e5d575f3270b78621caeaf7871e885cc80bda647",
    611: "161262f9ebc8b306e3d8fd83eeb66d427e438a9efe7e1fda672142a806651ea5",
}

EXPECTED_LEV_INDICES = list(range(1, 146, 8))
EXPECTED_NAMES = [
    "NEON PARADISE",
    "CHASQUI RALLY",
    "COUNTRY SPEEDWAY",
    "MARIO CIRCUIT 1",
    "DIWALI",
    "SNOWY VALLEY",
    "THE DAIRY TRACK",
    "DRACULAS CASTLE",
    "PEPSI CITY",
    "SPECTER STATION",
    "SLIDE COLISEUM TURBO",
    "ACID LAKE",
    "BIG FOREST",
    "GARDEN SPEEDWAY",
    "NEONSTADION",
    "SIDS HOUSE",
    "TOASTY TERRACE",
    "CROW FOREST",
    "ICY TRACK",
]


class Lrpg2TrackManifestTests(unittest.TestCase):
    def load_json(self, path: Path):
        self.assertTrue(path.is_file(), f"Required Task 1 artifact is missing: {path}")
        return json.loads(path.read_text(encoding="utf-8"))

    def test_source_profile_pins_ntsc_u_source_patch_and_reconstructed_image(self):
        data = self.load_json(PROFILE_PATH)
        self.assertEqual(data["schema_version"], 1)
        self.assertEqual(len(data["profiles"]), 1)
        profile = data["profiles"][0]
        self.assertEqual(profile["profile_id"], "ctr-ntsc-u-newupdate")
        self.assertEqual(profile["game_id"], "SCUS-94426")
        self.assertEqual(profile["source"]["base_disc_sha256"], SOURCE_BASE_SHA256)
        self.assertEqual(profile["source"]["patch_sha256"], SOURCE_PATCH_SHA256)
        self.assertEqual(profile["source"]["patched_disc_sha256"], PATCHED_SOURCE_SHA256)
        self.assertEqual(profile["source"]["bigfile_entry_count"], 608)

    def test_target_profile_pins_the_four_existing_gasmoxian_lgp_entries(self):
        data = self.load_json(PROFILE_PATH)
        target = data["profiles"][0]["target"]
        self.assertEqual(target["bigfile_entry_count"], 612)
        actual = {entry["index"]: entry["sha256"] for entry in target["protected_entries"]}
        self.assertEqual(actual, PROTECTED_ENTRIES)

    def test_manifest_has_exactly_19_unique_track_and_bigfile_slots(self):
        data = self.load_json(MANIFEST_PATH)
        tracks = data["tracks"]
        self.assertEqual(data["schema_version"], 1)
        self.assertEqual(data["game_id"], "SCUS-94426")
        self.assertEqual(len(tracks), 19)
        self.assertEqual([track["display_name"] for track in tracks], EXPECTED_NAMES)
        self.assertEqual([track["bigfile_entry_index_0based"] for track in tracks], EXPECTED_LEV_INDICES)
        self.assertEqual(len({track["track_id"] for track in tracks}), 19)
        self.assertEqual(len({track["bigfile_entry_index_0based"] for track in tracks}), 19)
        self.assertEqual(len({track["vrm_entry_index_0based"] for track in tracks}), 19)
        for track in tracks:
            self.assertEqual(track["vrm_entry_index_0based"], track["bigfile_entry_index_0based"] - 1)
            self.assertEqual(track["game_level_id"], track["logical_track_index_candidate"])

    def test_schema_excludes_unknown_mapping_status(self):
        schema = self.load_json(SCHEMA_PATH)
        track_schema = schema["properties"]["tracks"]["items"]
        allowed = track_schema["properties"]["mapping_status"]["enum"]
        self.assertEqual(allowed, ["inferred", "runtime-confirmed", "rejected"])
        self.assertNotIn("unverified-by-guess", allowed)

    def test_slot_145_is_battle_only_and_never_a_race_candidate(self):
        data = self.load_json(MANIFEST_PATH)
        battle = next(track for track in data["tracks"] if track["bigfile_entry_index_0based"] == 145)
        self.assertEqual(battle["vrm_entry_index_0based"], 144)
        self.assertEqual(battle["logical_track_index_candidate"], 18)
        self.assertEqual(battle["game_level_id"], 18)
        self.assertEqual(battle["mode"], "battle")
        self.assertTrue(all(track["mode"] == "race" for track in data["tracks"] if track is not battle))

    def test_mapping_remains_inferred_and_runtime_unverified(self):
        data = self.load_json(MANIFEST_PATH)
        self.assertFalse(data["mapping"]["runtime_verified"])
        self.assertTrue(all(track["mapping_status"] == "inferred" for track in data["tracks"]))

    def test_manifest_contains_only_safe_relative_paths_and_sha256_values(self):
        data = self.load_json(MANIFEST_PATH)
        for track in data["tracks"]:
            for path in track["bigfile_paths"].values():
                parsed = PurePosixPath(path)
                self.assertFalse(parsed.is_absolute())
                self.assertNotIn("..", parsed.parts)
            for kind in ("lev", "vrm"):
                file_info = track[kind]
                package_path = PurePosixPath(file_info["package_path"])
                self.assertFalse(package_path.is_absolute())
                self.assertNotIn("..", package_path.parts)
                self.assertRegex(file_info["sha256"], re.compile(r"^[0-9a-f]{64}$"))
                self.assertRegex(file_info["base_sha256"], re.compile(r"^[0-9a-f]{64}$"))

    def test_no_machine_specific_absolute_paths_are_committed_in_metadata(self):
        for path in (PROFILE_PATH, MANIFEST_PATH, SCHEMA_PATH):
            data = self.load_json(path)

            def visit(value):
                if isinstance(value, dict):
                    for child in value.values():
                        visit(child)
                elif isinstance(value, list):
                    for child in value:
                        visit(child)
                elif isinstance(value, str):
                    self.assertFalse(re.match(r"^[A-Za-z]:[\\/]", value), value)
                    self.assertNotIn("C:\\Users\\", value)

            visit(data)


if __name__ == "__main__":
    unittest.main()
