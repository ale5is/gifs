import json
import hashlib
import importlib
import re
import struct
import sys
import tempfile
import unittest
from pathlib import Path, PurePosixPath
from unittest import mock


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

sys.path.insert(0, str(ROOT))


def _make_lev_bytes(trailing=b""):
    level_data_size = 0x6C + (8 * 12)
    level_data = bytearray(level_data_size)
    struct.pack_into("<I", level_data, 0, 0x81)
    struct.pack_into("<I", level_data, 0x68, 0x85)
    for index in range(8):
        struct.pack_into("<hhh", level_data, 0x6C + (index * 12), index * 10, index * 20, index * 30)
    pointer_map = struct.pack("<III", 8, 0, 0x68)
    return struct.pack("<I", level_data_size) + bytes(level_data) + pointer_map + trailing


def _make_vrm_bytes(first_flags=2, first_width=384):
    def tim_page(width, height, x, y, flags=2):
        block_size = 12 + (width * height * 2)
        header = b"\x10\x00\x00\x00" + struct.pack("<I", flags)
        image_header = struct.pack("<IHHHH", block_size, x, y, width, height)
        return header + image_header + (b"\x00" * (width * height * 2))

    first = tim_page(first_width, 256, 512, 0, first_flags)
    second = tim_page(512, 256, 512, 256)
    return struct.pack("<II", 0x20, len(first)) + first + struct.pack("<I", len(second)) + second + (b"\x00" * 4)


def _fixture_track(lev_bytes=None, vrm_bytes=None):
    lev_bytes = _make_lev_bytes() if lev_bytes is None else lev_bytes
    vrm_bytes = _make_vrm_bytes() if vrm_bytes is None else vrm_bytes
    return {
        "track_id": "lrpg2-00",
        "logical_track_index_candidate": 0,
        "display_name": "FIXTURE TRACK",
        "bigfile_entry_index_0based": 1,
        "vrm_entry_index_0based": 0,
        "game_level_id": 0,
        "mode": "race",
        "bigfile_paths": {
            "lev": "levels/tracks/fixture/1P/data.lev",
            "vrm": "levels/tracks/fixture/1P/data.vrm",
        },
        "lev": {
            "size": len(lev_bytes),
            "sha256": hashlib.sha256(lev_bytes).hexdigest(),
            "base_size": len(lev_bytes),
            "base_sha256": hashlib.sha256(lev_bytes).hexdigest(),
            "package_path": "tracks/fixture/data.lev",
        },
        "vrm": {
            "size": len(vrm_bytes),
            "sha256": hashlib.sha256(vrm_bytes).hexdigest(),
            "base_size": len(vrm_bytes),
            "base_sha256": hashlib.sha256(vrm_bytes).hexdigest(),
            "package_path": "tracks/fixture/data.vrm",
        },
        "mapping_status": "inferred",
        "validation": {
            "parser": "CTRFramework.dll",
            "lev_parse": "OK",
            "vertices": 1,
            "quad_blocks": 1,
            "vis_nodes": 1,
            "pickups": 0,
            "water_animations": 0,
            "restart_points": 8,
            "vrm_parse": "OK",
            "tim_count": 2,
            "tim_layout": [
                {"width": 384, "height": 256, "bpp": 16},
                {"width": 512, "height": 256, "bpp": 16},
            ]
        },
        "evidence": ["synthetic test fixture", "not a runtime mapping"],
    }


def _fixture_profile_and_manifest(track, source_bytes, patch_bytes, patched_bytes):
    profile = {
        "profile_id": "fixture-profile",
        "game_id": "SCUS-94426",
        "source": {
            "base_disc_sha256": hashlib.sha256(source_bytes).hexdigest(),
            "patch_sha256": hashlib.sha256(patch_bytes).hexdigest(),
            "patched_disc_sha256": hashlib.sha256(patched_bytes).hexdigest(),
            "bigfile_entry_count": 2,
        },
    }
    manifest = {
        "schema_version": 1,
        "profile_id": "fixture-profile",
        "target_profile_id": "fixture-target",
        "game_id": "SCUS-94426",
        "source_bigfile_entry_count": 2,
        "mapping": {
            "slot_basis": "zero-based BIGFILE entry index for LEV; VRM is the preceding entry",
            "slot_stride": 8,
            "slot_entry": "VRM entry immediately precedes the matching LEV entry",
            "track_id_mapping": "fixture logical index mapping",
            "name_mapping": "fixture names are not runtime mappings",
            "normalization": "synthetic fixture",
            "runtime_verified": False,
        },
        "tracks": [track],
    }
    return profile, manifest


def _fake_extract_tool_runner(track, lev_bytes, vrm_bytes, patched_bytes, entries=None, bigtool_executable="fake-bigtool"):
    entries = entries or [track["bigfile_paths"]["vrm"], track["bigfile_paths"]["lev"]]

    def fake_run(args, cwd, check, capture_output, text):
        args = [str(item) for item in args]
        if args[0] == "fake-xdelta":
            Path(args[-1]).write_bytes(patched_bytes)
        elif args[0] == "fake-dumpsxiso":
            disc_root = Path(args[args.index("-x") + 1])
            xml_path = Path(args[args.index("-s") + 1])
            disc_root.mkdir(parents=True, exist_ok=True)
            (disc_root / "BIGFILE.BIG").write_bytes(b"fake-bigfile")
            xml_path.write_text("<disc />", encoding="utf-8")
        elif args[0] == str(bigtool_executable):
            bigfile_root = Path(cwd)
            files_root = bigfile_root / "bigfile"
            for kind, data in (("vrm", vrm_bytes), ("lev", lev_bytes)):
                relative = track["bigfile_paths"][kind]
                output = files_root / Path(relative)
                output.parent.mkdir(parents=True, exist_ok=True)
                output.write_bytes(data)
            (bigfile_root / "bigfile.txt").write_text("\n".join(entries) + "\n", encoding="utf-8")
        else:
            raise AssertionError(f"Unexpected tool command: {args}")
        return mock.Mock(returncode=0, stdout="", stderr="")

    return fake_run


class Lrpg2ImporterUnitTests(unittest.TestCase):
    @staticmethod
    def importer():
        importlib.invalidate_caches()
        return importlib.import_module("tools.lrpg2_tracks.import_tracks")

    def test_pydumpsxiso_adapter_uses_launcher_python_without_external_executable(self):
        importer = self.importer()
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            image = root / "input.bin"
            disc = root / "disc"
            xml = root / "disc.xml"
            python = root / "python.exe"
            tools = importer.ToolPaths(Path("xdelta"), None, Path("bigtool"), python=python)
            with mock.patch.object(importer.subprocess, "run") as run_mock:
                importer._run_dumpsxiso(image, disc, xml, root, tools)
            args = run_mock.call_args.args[0]
            self.assertEqual(args[0], str(python))
            self.assertEqual(args[1], "-c")
            self.assertIn("pydumpsxiso.run(sys.argv[1], sys.argv[2], sys.argv[3])", args[2])
            self.assertEqual(args[3:], [str(image), str(disc), str(xml)])
            self.assertEqual(run_mock.call_args.kwargs["cwd"], root)

    def test_dumpsxiso_adapter_requires_one_extraction_backend(self):
        importer = self.importer()
        tools = importer.ToolPaths(Path("xdelta"), None, Path("bigtool"))
        with self.assertRaisesRegex(ValueError, "requires --dumpsxiso or --python"):
            importer._run_dumpsxiso(Path("input.bin"), Path("disc"), Path("disc.xml"), Path.cwd(), tools)

    def test_safe_relative_path_accepts_manifest_paths_and_rejects_unsafe_paths(self):
        importer = self.importer()
        self.assertEqual(importer.safe_relative_path("levels/tracks/test/1P/data.lev").as_posix(), "levels/tracks/test/1P/data.lev")
        for value in ("/absolute/file.lev", "C:/absolute/file.lev", "levels/../file.lev", "levels/./file.lev", r"levels\tracks\data.lev"):
            with self.subTest(value=value), self.assertRaises(ValueError):
                importer.safe_relative_path(value)

    def test_verify_source_accepts_exact_hashes_and_rejects_a_mismatched_patch(self):
        importer = self.importer()
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source_bin = root / "retail.bin"
            patch = root / "NEWUPDATE.xdelta"
            source_bin.write_bytes(b"retail-source")
            patch.write_bytes(b"patch-bytes")
            profile = {
                "source": {
                    "base_disc_sha256": hashlib.sha256(b"retail-source").hexdigest(),
                    "patch_sha256": hashlib.sha256(b"patch-bytes").hexdigest(),
                    "patched_disc_sha256": hashlib.sha256(b"patched-disc").hexdigest(),
                    "bigfile_entry_count": 2,
                }
            }
            result = importer.verify_source(source_bin, patch, profile)
            self.assertEqual(result["source_bin_sha256"], profile["source"]["base_disc_sha256"])
            patch.write_bytes(b"wrong-patch")
            with self.assertRaisesRegex(ValueError, "patch SHA-256"):
                importer.verify_source(source_bin, patch, profile)
            patch.write_bytes(b"patch-bytes")
            source_bin.write_bytes(b"wrong-source")
            with self.assertRaisesRegex(ValueError, "source BIN SHA-256"):
                importer.verify_source(source_bin, patch, profile)

    def test_lev_validator_accepts_embedded_pointer_map_and_trailing_data(self):
        importer = self.importer()
        result = importer.validate_lev_bytes(_make_lev_bytes(b"TRAILING-DATA"))
        self.assertEqual(result["pointer_map_entries"], 2)
        self.assertEqual(result["spawn_points"], 8)
        self.assertEqual(result["trailing_bytes"], len(b"TRAILING-DATA"))

    def test_lev_validator_rejects_external_pointer_map(self):
        importer = self.importer()
        data = bytearray(_make_lev_bytes())
        first_word = struct.unpack_from("<I", data, 0)[0]
        struct.pack_into("<I", data, 0, first_word | 0x80000000)
        with self.assertRaisesRegex(ValueError, "external pointer map"):
            importer.validate_lev_bytes(bytes(data))

    def test_lev_validator_rejects_invalid_pointer_map_length(self):
        importer = self.importer()
        data = bytearray(_make_lev_bytes())
        level_data_size = struct.unpack_from("<I", data, 0)[0]
        pointer_map_offset = 4 + level_data_size
        struct.pack_into("<I", data, pointer_map_offset, 2)
        with self.assertRaisesRegex(ValueError, "divisible by four"):
            importer.validate_lev_bytes(bytes(data))

    def test_lev_validator_rejects_misaligned_pointer_map_offset(self):
        importer = self.importer()
        data = bytearray(_make_lev_bytes())
        struct.pack_into("<I", data, 0, struct.unpack_from("<I", data, 0)[0] + 1)
        with self.assertRaisesRegex(ValueError, "pointer-map offset.*aligned"):
            importer.validate_lev_bytes(bytes(data))

    def test_lev_validator_rejects_duplicate_pointer_slots(self):
        importer = self.importer()
        data = bytearray(_make_lev_bytes())
        level_data_size = struct.unpack_from("<I", data, 0)[0]
        pointer_map_offset = 4 + level_data_size
        struct.pack_into("<I", data, pointer_map_offset + 8, 0)
        with self.assertRaisesRegex(ValueError, "duplicate slot"):
            importer.validate_lev_bytes(bytes(data))

    def test_lev_validator_accepts_zero_and_rejects_out_of_range_pointer_values(self):
        importer = self.importer()
        zero_target = bytearray(_make_lev_bytes())
        struct.pack_into("<I", zero_target, 4, 0)
        importer.validate_lev_bytes(bytes(zero_target))

        out_of_range_target = bytearray(_make_lev_bytes())
        level_data_size = struct.unpack_from("<I", out_of_range_target, 0)[0]
        struct.pack_into("<I", out_of_range_target, 4, level_data_size)
        with self.assertRaisesRegex(ValueError, "target.*outside"):
            importer.validate_lev_bytes(bytes(out_of_range_target))

    def test_lev_validator_allows_unaligned_pointer_targets(self):
        importer = self.importer()
        data = bytearray(_make_lev_bytes())
        struct.pack_into("<I", data, 4, 0x81)
        result = importer.validate_lev_bytes(bytes(data))
        self.assertEqual(result["pointer_map_entries"], 2)

    def test_lev_validator_rejects_pointer_slot_overlapping_driver_spawn(self):
        importer = self.importer()
        data = bytearray(_make_lev_bytes())
        level_data_size = struct.unpack_from("<I", data, 0)[0]
        pointer_map_offset = 4 + level_data_size
        struct.pack_into("<I", data, pointer_map_offset + 8, 0x6C)
        with self.assertRaisesRegex(ValueError, "overlaps DriverSpawn"):
            importer.validate_lev_bytes(bytes(data))

        duplicate_spawn = bytearray(_make_lev_bytes())
        first = duplicate_spawn[4 + 0x6C:4 + 0x6C + 6]
        duplicate_spawn[4 + 0x6C + 12:4 + 0x6C + 18] = first
        with self.assertRaisesRegex(ValueError, "distinct DriverSpawn"):
            importer.validate_lev_bytes(bytes(duplicate_spawn))

    def test_vrm_validator_accepts_two_audited_16bpp_tim_pages(self):
        importer = self.importer()
        result = importer.validate_vrm_bytes(_make_vrm_bytes())
        self.assertEqual(result["tim_count"], 2)
        self.assertEqual(result["tim_layout"], [
            {"width": 384, "height": 256, "bpp": 16},
            {"width": 512, "height": 256, "bpp": 16},
        ])
        self.assertEqual(result["trailing_bytes"], 4)

    def test_vrm_validator_rejects_wrong_flags_or_page_dimensions(self):
        importer = self.importer()
        with self.assertRaisesRegex(ValueError, "16bpp"):
            importer.validate_vrm_bytes(_make_vrm_bytes(first_flags=1))
        wrong_expected_layout = [
            {"width": 400, "height": 256, "bpp": 16},
            {"width": 512, "height": 256, "bpp": 16},
        ]
        with self.assertRaisesRegex(ValueError, "manifest parser metadata"):
            importer.validate_vrm_bytes(_make_vrm_bytes(), expected_layout=wrong_expected_layout)
        bad_block = bytearray(_make_vrm_bytes())
        struct.pack_into("<I", bad_block, 16, 1)
        with self.assertRaisesRegex(ValueError, "TIM block size"):
            importer.validate_vrm_bytes(bytes(bad_block))

    def test_vrm_validator_rejects_invalid_tim1_and_tim2_length_markers(self):
        importer = self.importer()
        bad_tim1_marker = bytearray(_make_vrm_bytes())
        struct.pack_into("<I", bad_tim1_marker, 4, 0x00030015)
        with self.assertRaisesRegex(ValueError, "TIM1 length marker"):
            importer.validate_vrm_bytes(bytes(bad_tim1_marker))

        bad_tim2_marker = bytearray(_make_vrm_bytes())
        first_end = 8 + struct.unpack_from("<I", bad_tim2_marker, 4)[0]
        struct.pack_into("<I", bad_tim2_marker, first_end, 0x00040015)
        with self.assertRaisesRegex(ValueError, "TIM2 length marker"):
            importer.validate_vrm_bytes(bytes(bad_tim2_marker))

    def test_vrm_validator_requires_zero_terminator_and_exact_eof(self):
        importer = self.importer()
        bad_terminator = bytearray(_make_vrm_bytes())
        struct.pack_into("<I", bad_terminator, len(bad_terminator) - 4, 1)
        with self.assertRaisesRegex(ValueError, "zero terminator and EOF"):
            importer.validate_vrm_bytes(bytes(bad_terminator))

        with_trailing_data = _make_vrm_bytes() + b"extra"
        with self.assertRaisesRegex(ValueError, "zero terminator and EOF"):
            importer.validate_vrm_bytes(with_trailing_data)

    def test_validate_track_pair_checks_size_hash_and_structure(self):
        importer = self.importer()
        track = _fixture_track()
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            for kind in ("lev", "vrm"):
                path = root / track[kind]["package_path"]
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(_make_lev_bytes() if kind == "lev" else _make_vrm_bytes())
            result = importer.validate_track_pair(track, root)
            self.assertEqual(result["lev"]["spawn_points"], 8)
            self.assertEqual(result["vrm"]["tim_count"], 2)
            (root / track["lev"]["package_path"]).write_bytes(b"wrong")
            with self.assertRaisesRegex(ValueError, "LEV size/hash"):
                importer.validate_track_pair(track, root)
            (root / track["lev"]["package_path"]).unlink()
            with self.assertRaises(FileNotFoundError):
                importer.validate_track_pair(track, root)

    def test_extract_source_refuses_nonempty_work_directory(self):
        importer = self.importer()
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source_bin = root / "source.bin"
            patch = root / "patch.xdelta"
            source_bin.write_bytes(b"source")
            patch.write_bytes(b"patch")
            work = root / "work"
            work.mkdir()
            (work / "keep.txt").write_text("do not overwrite", encoding="utf-8")
            with self.assertRaisesRegex(FileExistsError, "non-empty"):
                importer.extract_source(source_bin, patch, work, importer.ToolPaths(Path("xdelta"), Path("dumpsxiso"), Path("bigtool")), {}, {})

    def test_extract_source_runs_tools_and_copies_only_manifest_pairs(self):
        importer = self.importer()
        lev_bytes = _make_lev_bytes()
        vrm_bytes = _make_vrm_bytes()
        track = _fixture_track(lev_bytes, vrm_bytes)
        source_bytes = b"retail-source"
        patch_bytes = b"patch-bytes"
        patched_bytes = b"patched-disc"
        profile, manifest = _fixture_profile_and_manifest(track, source_bytes, patch_bytes, patched_bytes)
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source_bin = root / "source.bin"
            patch = root / "patch.xdelta"
            source_bin.write_bytes(source_bytes)
            patch.write_bytes(patch_bytes)
            work = root / "work"
            calls = []

            tools = importer.ToolPaths(Path("fake-xdelta"), Path("fake-dumpsxiso"), Path("fake-bigtool"))
            fake_run = _fake_extract_tool_runner(track, lev_bytes, vrm_bytes, patched_bytes)
            with mock.patch.object(importer.subprocess, "run", side_effect=fake_run) as run_mock:
                result = importer.extract_source(source_bin, patch, work, tools, profile, manifest)
            self.assertEqual(run_mock.call_count, 3)
            self.assertEqual(len(result.bigfile_entries), 2)
            self.assertTrue((result.assets_root / track["lev"]["package_path"]).is_file())
            self.assertTrue((result.assets_root / track["vrm"]["package_path"]).is_file())
            self.assertTrue(result.patched_disc_path.is_file())

            compact_work = root / "compact-work"
            compact_tools = importer.ToolPaths(Path("fake-xdelta"), Path("fake-dumpsxiso"), Path("fake-bigtool"))
            with mock.patch.object(importer.subprocess, "run", side_effect=_fake_extract_tool_runner(track, lev_bytes, vrm_bytes, patched_bytes)):
                compact_result = importer.extract_source(
                    source_bin, patch, compact_work, compact_tools, profile, manifest, keep_patched_disc=False
                )
            self.assertFalse(compact_result.patched_disc_path.exists())

    def test_extract_source_uses_pinned_legacy_bigtool_separate_from_target_tool(self):
        importer = self.importer()
        lev_bytes = _make_lev_bytes()
        vrm_bytes = _make_vrm_bytes()
        track = _fixture_track(lev_bytes, vrm_bytes)
        source_bytes, patch_bytes, patched_bytes = b"retail-source", b"patch-bytes", b"patched-disc"
        profile, manifest = _fixture_profile_and_manifest(track, source_bytes, patch_bytes, patched_bytes)
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source_bin = root / "source.bin"
            patch = root / "patch.xdelta"
            source_bigtool = root / "bigtool-source.exe"
            source_framework = root / "CTRFramework.dll"
            source_bigtool_bytes = b"pinned-legacy-source-bigtool"
            source_framework_bytes = b"pinned-legacy-CTRFramework-assembly"
            source_bin.write_bytes(source_bytes)
            patch.write_bytes(patch_bytes)
            source_bigtool.write_bytes(source_bigtool_bytes)
            source_framework.write_bytes(source_framework_bytes)
            profile["source"]["bigtool_sha256"] = hashlib.sha256(source_bigtool_bytes).hexdigest()
            profile["source"]["bigtool_framework_sha256"] = hashlib.sha256(source_framework_bytes).hexdigest()
            tools = importer.ToolPaths(
                Path("fake-xdelta"),
                Path("fake-dumpsxiso"),
                Path("fake-target-bigtool"),
                source_bigtool=source_bigtool,
            )
            fake_run = _fake_extract_tool_runner(
                track, lev_bytes, vrm_bytes, patched_bytes, bigtool_executable=source_bigtool
            )
            with mock.patch.object(importer.subprocess, "run", side_effect=fake_run) as run_mock:
                result = importer.extract_source(source_bin, patch, root / "work", tools, profile, manifest)
            self.assertEqual(run_mock.call_count, 3)
            self.assertEqual(run_mock.call_args_list[2].args[0][0], str(source_bigtool))
            self.assertEqual(len(result.bigfile_entries), 2)

    def test_extract_source_rejects_missing_pinned_legacy_bigtool_framework(self):
        importer = self.importer()
        track = _fixture_track()
        profile, manifest = _fixture_profile_and_manifest(track, b"retail", b"patch", b"patched")
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source_bin = root / "source.bin"
            patch = root / "patch.xdelta"
            source_bigtool = root / "bigtool-source.exe"
            source_bin.write_bytes(b"retail")
            patch.write_bytes(b"patch")
            source_bigtool.write_bytes(b"legacy-bigtool")
            profile["source"]["bigtool_sha256"] = hashlib.sha256(b"legacy-bigtool").hexdigest()
            profile["source"]["bigtool_framework_sha256"] = hashlib.sha256(b"CTRFramework.dll").hexdigest()
            tools = importer.ToolPaths(
                Path("fake-xdelta"), Path("fake-dumpsxiso"), Path("fake-target-bigtool"), source_bigtool=source_bigtool
            )
            with self.assertRaisesRegex(ValueError, "requires its pinned adjacent CTRFramework.dll"):
                importer.extract_source(source_bin, patch, root / "work", tools, profile, manifest)

    def test_extract_source_rejects_unpinned_legacy_bigtool(self):
        importer = self.importer()
        track = _fixture_track()
        profile, manifest = _fixture_profile_and_manifest(track, b"retail", b"patch", b"patched")
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source_bin = root / "source.bin"
            patch = root / "patch.xdelta"
            source_bigtool = root / "bigtool-source.exe"
            source_bin.write_bytes(b"retail")
            patch.write_bytes(b"patch")
            source_bigtool.write_bytes(b"wrong-bigtool")
            profile["source"]["bigtool_sha256"] = hashlib.sha256(b"expected-bigtool").hexdigest()
            tools = importer.ToolPaths(
                Path("fake-xdelta"), Path("fake-dumpsxiso"), Path("fake-target-bigtool"), source_bigtool=source_bigtool
            )
            with self.assertRaisesRegex(ValueError, "pinned legacy CTR-tools bigtool"):
                importer.extract_source(source_bin, patch, root / "work", tools, profile, manifest)

    def test_extract_source_rejects_wrong_source_path_and_entry_count(self):
        importer = self.importer()
        lev_bytes = _make_lev_bytes()
        vrm_bytes = _make_vrm_bytes()
        track = _fixture_track(lev_bytes, vrm_bytes)
        source_bytes, patch_bytes, patched_bytes = b"retail", b"patch", b"patched"
        profile, manifest = _fixture_profile_and_manifest(track, source_bytes, patch_bytes, patched_bytes)
        tools = importer.ToolPaths(Path("fake-xdelta"), Path("fake-dumpsxiso"), Path("fake-bigtool"))
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source_bin = root / "source.bin"
            patch = root / "patch.xdelta"
            source_bin.write_bytes(source_bytes)
            patch.write_bytes(patch_bytes)
            wrong_paths = ["levels/tracks/wrong/1P/data.vrm", track["bigfile_paths"]["lev"]]
            with mock.patch.object(importer.subprocess, "run", side_effect=_fake_extract_tool_runner(track, lev_bytes, vrm_bytes, patched_bytes, wrong_paths)):
                with self.assertRaisesRegex(ValueError, "source BIGFILE path mismatch"):
                    importer.extract_source(source_bin, patch, root / "wrong-path", tools, profile, manifest)

            too_many_entries = [track["bigfile_paths"]["vrm"], track["bigfile_paths"]["lev"], "levels/unused.bin"]
            with mock.patch.object(importer.subprocess, "run", side_effect=_fake_extract_tool_runner(track, lev_bytes, vrm_bytes, patched_bytes, too_many_entries)):
                with self.assertRaisesRegex(ValueError, "entry count mismatch"):
                    importer.extract_source(source_bin, patch, root / "wrong-count", tools, profile, manifest)

    def test_replace_track_slots_replaces_only_manifest_entries_and_protects_lgp(self):
        importer = self.importer()
        track = _fixture_track()
        lev_bytes = _make_lev_bytes(b"LRGP2")
        vrm_bytes = _make_vrm_bytes()
        track["lev"].update(size=len(lev_bytes), sha256=hashlib.sha256(lev_bytes).hexdigest())
        track["vrm"].update(size=len(vrm_bytes), sha256=hashlib.sha256(vrm_bytes).hexdigest())
        source_manifest = _fixture_profile_and_manifest(track, b"retail", b"patch", b"patched")[1]
        target_profile = {
            "profile_id": "fixture-target",
            "bigfile_entry_count": 4,
            "protected_entries": [
                {"index": 2, "kind": "lev", "track": "Fixture LGP", "sha256": hashlib.sha256(b"lgp-lev").hexdigest()},
                {"index": 3, "kind": "vrm", "track": "Fixture LGP", "sha256": hashlib.sha256(b"lgp-vrm").hexdigest()},
            ],
        }
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            target = root / "target"
            bigfile = target / "bigfile"
            assets = root / "assets"
            bigfile.mkdir(parents=True)
            (assets / track["lev"]["package_path"]).parent.mkdir(parents=True)
            (assets / track["lev"]["package_path"]).write_bytes(lev_bytes)
            (assets / track["vrm"]["package_path"]).write_bytes(vrm_bytes)
            entries = [f"file_{index:04}.bin" for index in range(4)]
            (target / "bigfile.txt").write_text("\n".join(entries) + "\n", encoding="utf-8")
            original = [b"retail-vrm", b"retail-lev", b"lgp-lev", b"lgp-vrm"]
            for index, data in enumerate(original):
                (bigfile / entries[index]).write_bytes(data)

            before = root / "before"
            before.mkdir()
            (before / "bigfile.txt").write_text("\n".join(entries) + "\n", encoding="utf-8")
            (before / "bigfile").mkdir()
            for index, data in enumerate(original):
                (before / "bigfile" / entries[index]).write_bytes(data)

            report = importer.replace_track_slots(target, source_manifest, assets, target_profile)
            self.assertEqual(report["replaced_entries"], [0, 1])
            self.assertEqual((bigfile / entries[0]).read_bytes(), vrm_bytes)
            self.assertEqual((bigfile / entries[1]).read_bytes(), lev_bytes)
            self.assertEqual((bigfile / entries[2]).read_bytes(), b"lgp-lev")
            self.assertEqual((bigfile / entries[3]).read_bytes(), b"lgp-vrm")
            importer.verify_protected_entries(before, target, target_profile["protected_entries"])

    def test_replace_track_slots_rejects_wrong_target_count_or_lgp_hash(self):
        importer = self.importer()
        track = _fixture_track()
        profile, manifest = _fixture_profile_and_manifest(track, b"retail", b"patch", b"patched")
        target_profile = {
            "profile_id": "fixture-target",
            "bigfile_entry_count": 4,
            "protected_entries": [
                {"index": 2, "kind": "lev", "track": "Fixture LGP", "sha256": hashlib.sha256(b"lgp-lev").hexdigest()},
                {"index": 3, "kind": "vrm", "track": "Fixture LGP", "sha256": hashlib.sha256(b"lgp-vrm").hexdigest()},
            ],
        }
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            target = root / "target"
            bigfile = target / "bigfile"
            bigfile.mkdir(parents=True)
            entries = [f"file_{index:04}.bin" for index in range(3)]
            (target / "bigfile.txt").write_text("\n".join(entries) + "\n", encoding="utf-8")
            for index, data in enumerate((b"retail-vrm", b"retail-lev", b"wrong-lgp")):
                (bigfile / entries[index]).write_bytes(data)
            with self.assertRaisesRegex(ValueError, "entry count mismatch"):
                importer.replace_track_slots(target, manifest, root, target_profile)

            entries.append("file_0003.bin")
            (target / "bigfile.txt").write_text("\n".join(entries) + "\n", encoding="utf-8")
            (bigfile / entries[3]).write_bytes(b"lgp-vrm")
            with self.assertRaisesRegex(ValueError, "protected BIGFILE entry 2"):
                importer.replace_track_slots(target, manifest, root, target_profile)

    def test_verify_protected_entries_rejects_changed_lgp_bytes_and_reordered_slots(self):
        importer = self.importer()
        protected = [{"index": 0, "sha256": hashlib.sha256(b"protected").hexdigest()}]
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            before = root / "before"
            after = root / "after"
            for directory in (before, after):
                (directory / "bigfile").mkdir(parents=True)
                (directory / "bigfile.txt").write_text("file_0000.bin\n", encoding="utf-8")
                (directory / "bigfile" / "file_0000.bin").write_bytes(b"protected")
            importer.verify_protected_entries(before, after, protected)
            (after / "bigfile" / "file_0000.bin").write_bytes(b"modified")
            with self.assertRaisesRegex(ValueError, "protected BIGFILE entry 0 changed"):
                importer.verify_protected_entries(before, after, protected)

    def test_snapshot_verifies_every_non_replaced_bigfile_entry_and_slot_order(self):
        importer = self.importer()
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            before = root / "before"
            after = root / "after"
            for directory in (before, after):
                (directory / "bigfile").mkdir(parents=True)
                (directory / "bigfile.txt").write_text("file_0000.bin\nfile_0001.bin\nfile_0002.bin\n", encoding="utf-8")
            for index, data in enumerate((b"retail-0", b"retail-1", b"retail-2")):
                (before / "bigfile" / f"file_{index:04}.bin").write_bytes(data)
                (after / "bigfile" / f"file_{index:04}.bin").write_bytes(data)
            snapshot = importer.snapshot_bigfile_entries(before)
            (after / "bigfile" / "file_0001.bin").write_bytes(b"replacement")
            importer.verify_unchanged_entries(snapshot, after, {1})
            (after / "bigfile" / "file_0002.bin").write_bytes(b"unexpected-change")
            with self.assertRaisesRegex(ValueError, "unapproved BIGFILE entry 2 changed"):
                importer.verify_unchanged_entries(snapshot, after, {1})

    def test_snapshot_records_missing_zero_byte_entries_without_hash(self):
        importer = self.importer()
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "bigfile").mkdir()
            (root / "bigfile.txt").write_text("file_0000.bin\n", encoding="utf-8")
            snapshot = importer.snapshot_bigfile_entries(root)
            self.assertEqual(snapshot["entries"], [{"index": 0, "path": "file_0000.bin", "size": 0, "sha256": None}])

    def test_target_gasmoxian_module_hash_is_pinned_and_verified(self):
        importer = self.importer()
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            module = root / "GASMODSC.BIN"
            module.write_bytes(b"mode-aware-gasmoxian-module")
            digest = hashlib.sha256(module.read_bytes()).hexdigest()
            self.assertEqual(
                importer.verify_gasmoxian_module(root, {"gasmoxian_module_sha256": digest}),
                digest,
            )
            with self.assertRaisesRegex(ValueError, "Gasmoxian module SHA-256 mismatch"):
                importer.verify_gasmoxian_module(root, {"gasmoxian_module_sha256": "0" * 64})
            with self.assertRaisesRegex(ValueError, "must pin the Gasmoxian module"):
                importer.verify_gasmoxian_module(root, {})

    def test_source_profile_pins_the_mode_aware_module(self):
        importer = self.importer()
        profile = importer.load_profile()
        module_hash = profile["target"]["gasmoxian_module_sha256"]
        self.assertEqual(module_hash, "627d26b7665a3aaf140e77a08251031063a41ae4938ab333f2202f31af874a38")
        self.assertEqual(profile["source"]["bigtool_sha256"], "A79EF7E7E27E0B99A0C40FD692E795E8E9A3455A424EEA2C495EA4855F7BB0F3")
        self.assertEqual(profile["source"]["bigtool_framework_sha256"], "607279E05013383E838C2B97B45791822A57E2AC40C66A30B432B696A06E61E9")
        self.assertEqual(profile["target"]["bigtool_sha256"], "31A3958FBB99E3E5812F16DFBE5549A30882313D1CD00BBE9023F7DB3F56ACF5")

    def test_ci_build_info_checks_the_pinned_gasmoxian_module_hash(self):
        workflow = (ROOT / ".github" / "workflows" / "build-gasmoxian-local-host.yml").read_text(encoding="utf-8")
        self.assertIn("gasmoxian_module_sha256 = $module.sha256.ToLowerInvariant()", workflow)
        self.assertIn("$targetProfiles[0].target.gasmoxian_module_sha256", workflow)
        self.assertIn("$module.sha256.ToLowerInvariant()", workflow)

    def test_ps1_ci_build_pins_date_and_time_macros_for_reproducibility(self):
        workflow = (ROOT / ".github" / "workflows" / "build-gasmoxian-local-host.yml").read_text(encoding="utf-8")
        self.assertIn("export SOURCE_DATE_EPOCH=1797811200", workflow)

    def test_build_refuses_to_use_a_target_until_mode_aware_module_hash_is_pinned(self):
        importer = self.importer()
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source = root / "source.bin"
            patch = root / "source.xdelta"
            target = root / "target.bin"
            mkpsxiso = root / "mkpsxiso.exe"
            for path in (source, patch, target, mkpsxiso):
                path.write_bytes(b"fixture")
            output = root / "output"
            tools = importer.ToolPaths(Path("xdelta"), Path("dumpsxiso"), Path("bigtool"), mkpsxiso)
            profile = importer.load_profile()
            profile["target"]["gasmoxian_module_sha256"] = None
            with self.assertRaisesRegex(ValueError, "no pinned mode-aware Gasmoxian module"):
                importer.build_image(
                    source,
                    patch,
                    target,
                    output,
                    tools,
                    profile=profile,
                    manifest=importer.load_manifest(),
                )
            self.assertFalse(output.exists())

    def test_resolve_build_work_root_keeps_staging_short_and_on_output_volume(self):
        importer = self.importer()
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            output = root / "a" / "very" / "long" / "launcher" / "build" / "lrpg2-output"
            short_work = root / "lrpg2-work"
            resolved = importer.resolve_build_work_root(output, short_work)
            self.assertEqual(resolved, short_work.resolve())
            self.assertTrue(resolved.is_dir())
            self.assertLess(len(str(resolved)), len(str(output.parent)))

    def test_build_image_refuses_existing_output_directory_before_running_tools(self):
        importer = self.importer()
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source = root / "retail.bin"
            patch = root / "patch.xdelta"
            target = root / "gasmoxian.bin"
            assets = root / "assets"
            output = root / "existing-output"
            for path in (source, patch, target):
                path.write_bytes(b"unchanged")
            output.mkdir()
            sentinel = output / "keep.txt"
            sentinel.write_text("do not replace", encoding="utf-8")
            tools = importer.ToolPaths(Path("xdelta"), Path("dumpsxiso"), Path("bigtool"))
            with mock.patch.object(importer.subprocess, "run") as run_mock:
                with self.assertRaisesRegex(FileExistsError, "output directory already exists"):
                    importer.build_image(source, patch, target, output, tools)
            run_mock.assert_not_called()
            self.assertEqual(sentinel.read_text(encoding="utf-8"), "do not replace")

    def test_build_image_rejects_unpinned_target_bigtool_before_running_tools(self):
        importer = self.importer()
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source = root / "retail.bin"
            patch = root / "patch.xdelta"
            target = root / "gasmoxian.bin"
            source_bigtool = root / "legacy-bigtool.exe"
            for path in (source, patch, target, source_bigtool):
                path.write_bytes(b"fixture")
            mkpsxiso = root / "mkpsxiso.exe"
            mkpsxiso.write_bytes(b"fake-mkpsxiso")
            profile = importer.load_profile()
            profile["source"]["bigtool_sha256"] = None
            profile["source"]["bigtool_framework_sha256"] = None
            tools = importer.ToolPaths(
                Path("xdelta"), Path("dumpsxiso"), root / "missing-target-bigtool.exe",
                mkpsxiso, python=Path("python.exe"), source_bigtool=source_bigtool
            )
            with mock.patch.object(importer.subprocess, "run") as run_mock:
                with self.assertRaisesRegex(ValueError, "pinned CTR-tools target bigtool"):
                    importer.build_image(source, patch, target, root / "output", tools, profile=profile)
            run_mock.assert_not_called()

    def test_build_image_rejects_using_the_same_file_as_source_and_target(self):
        importer = self.importer()
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source = root / "same.bin"
            source.write_bytes(b"same-image")
            patch = root / "patch.xdelta"
            patch.write_bytes(b"patch")
            tools = importer.ToolPaths(Path("xdelta"), Path("dumpsxiso"), Path("bigtool"))
            with self.assertRaisesRegex(ValueError, "source BIN and target BIN must be different files"):
                importer.build_image(source, patch, source, root / "output", tools)

    def test_load_manifest_rejects_duplicate_slots_and_wrong_vrm_adjacency(self):
        importer = self.importer()
        data = importer.load_manifest()
        duplicate = json.loads(json.dumps(data))
        duplicate["tracks"][1]["bigfile_entry_index_0based"] = duplicate["tracks"][0]["bigfile_entry_index_0based"]
        with self.assertRaisesRegex(ValueError, "duplicate LEV index"):
            importer.validate_manifest(duplicate)
        wrong_pair = json.loads(json.dumps(data))
        wrong_pair["tracks"][0]["vrm_entry_index_0based"] = 4
        with self.assertRaisesRegex(ValueError, "VRM index must immediately precede"):
            importer.validate_manifest(wrong_pair)
        invalid_status = json.loads(json.dumps(data))
        invalid_status["tracks"][0]["mapping_status"] = "guess"
        with self.assertRaisesRegex(ValueError, "invalid mapping_status"):
            importer.validate_manifest(invalid_status)
        invalid_mode = json.loads(json.dumps(data))
        invalid_mode["tracks"][0]["mode"] = "battle"
        with self.assertRaisesRegex(ValueError, "must be classified as race"):
            importer.validate_manifest(invalid_mode)
        unsafe_path = json.loads(json.dumps(data))
        unsafe_path["tracks"][0]["bigfile_paths"]["lev"] = "levels/../escape.lev"
        with self.assertRaisesRegex(ValueError, "unsafe relative path"):
            importer.validate_manifest(unsafe_path)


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
