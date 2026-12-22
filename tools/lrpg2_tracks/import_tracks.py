#!/usr/bin/env python3
"""Verify and extract the audited LRGP2 LEV/VRM source pairs."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path, PurePosixPath


ROOT = Path(__file__).resolve().parents[2]
MANIFEST_PATH = ROOT / "tools" / "lrpg2_tracks" / "tracks.manifest.json"
PROFILES_PATH = ROOT / "tools" / "lrpg2_tracks" / "source_profiles.json"
SHA256_RE = re.compile(r"^[0-9a-f]{64}$")
GENERIC_BIGFILE_ENTRY_RE = re.compile(r"^file_[0-9]{4}\.bin$", re.IGNORECASE)
EXPECTED_LEV_INDICES = tuple(range(1, 146, 8))
EXPECTED_TIM_LAYOUT = (
    {"width": 384, "height": 256, "bpp": 16},
    {"width": 512, "height": 256, "bpp": 16},
)


@dataclass(frozen=True)
class ToolPaths:
    xdelta: Path
    dumpsxiso: Path | None
    bigtool: Path
    mkpsxiso: Path | None = None
    python: Path | None = None
    source_bigtool: Path | None = None


def _run_dumpsxiso(image_path: Path, disc_root: Path, xml_path: Path, work_dir: Path, tools: ToolPaths) -> None:
    """Extract a PS1 image with dumpsxiso.exe or the launcher's pydumpsxiso module."""
    if tools.dumpsxiso is not None:
        command = [str(tools.dumpsxiso), "-x", str(disc_root), "-s", str(xml_path), str(image_path)]
    elif tools.python is not None:
        command = [
            str(tools.python),
            "-c",
            "import sys, pydumpsxiso; pydumpsxiso.run(sys.argv[1], sys.argv[2], sys.argv[3])",
            str(image_path),
            str(disc_root),
            str(xml_path),
        ]
    else:
        raise ValueError("disc extraction requires --dumpsxiso or --python with pydumpsxiso available")
    subprocess.run(command, cwd=work_dir, check=True, capture_output=True, text=True)


def _require_dumpsxiso_backend(tools: ToolPaths) -> None:
    if tools.dumpsxiso is None and tools.python is None:
        raise ValueError("disc extraction requires --dumpsxiso or --python with pydumpsxiso available")


@dataclass(frozen=True)
class ExtractedSource:
    work_dir: Path
    patched_disc_path: Path
    disc_root: Path
    bigfile_root: Path
    assets_root: Path
    bigfile_entries: tuple[str, ...]


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with Path(path).open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def safe_relative_path(value: str) -> PurePosixPath:
    if not isinstance(value, str) or not value:
        raise ValueError("relative path must be a non-empty string")
    if "\\" in value or ":" in value or value.startswith("//"):
        raise ValueError(f"unsafe relative path: {value!r}")
    raw_parts = value.split("/")
    if any(part in ("", ".", "..") for part in raw_parts):
        raise ValueError(f"unsafe relative path: {value!r}")
    path = PurePosixPath(value)
    if path.is_absolute():
        raise ValueError(f"absolute path is not allowed: {value!r}")
    return path


def _is_sha256(value: object) -> bool:
    return isinstance(value, str) and SHA256_RE.fullmatch(value) is not None


def validate_manifest(manifest: dict, require_complete: bool = True) -> dict:
    if not isinstance(manifest, dict):
        raise ValueError("track manifest root must be an object")
    if manifest.get("schema_version") != 1:
        raise ValueError("unsupported track manifest schema version")
    if manifest.get("game_id") != "SCUS-94426":
        raise ValueError("track manifest is not for NTSC-U SCUS-94426")
    if not isinstance(manifest.get("profile_id"), str) or not manifest["profile_id"]:
        raise ValueError("track manifest profile_id is required")
    if not isinstance(manifest.get("target_profile_id"), str) or not manifest["target_profile_id"]:
        raise ValueError("track manifest target_profile_id is required")
    entry_count = manifest.get("source_bigfile_entry_count")
    if not isinstance(entry_count, int) or entry_count < 2:
        raise ValueError("source BIGFILE entry count must be at least two")
    if require_complete and entry_count != 608:
        raise ValueError("the pinned LRGP2 source profile must contain exactly 608 BIGFILE entries")

    mapping = manifest.get("mapping")
    if not isinstance(mapping, dict) or not isinstance(mapping.get("runtime_verified"), bool):
        raise ValueError("mapping must declare a boolean runtime_verified state")
    if mapping.get("slot_basis") != "zero-based BIGFILE entry index for LEV; VRM is the preceding entry":
        raise ValueError("manifest slot basis is not the audited LEV/VRM index convention")
    if mapping.get("slot_stride") != 8 or mapping.get("slot_entry") != "VRM entry immediately precedes the matching LEV entry":
        raise ValueError("manifest does not declare the audited eight-entry slot stride")
    for key in ("track_id_mapping", "name_mapping", "normalization"):
        if not isinstance(mapping.get(key), str) or not mapping[key]:
            raise ValueError(f"manifest mapping metadata is missing {key}")
    tracks = manifest.get("tracks")
    if not isinstance(tracks, list) or not tracks:
        raise ValueError("track manifest must contain track records")
    if require_complete and len(tracks) != 19:
        raise ValueError("the pinned LRGP2 manifest must contain exactly 19 tracks")

    seen_ids: set[str] = set()
    seen_lev: set[int] = set()
    seen_vrm: set[int] = set()
    for ordinal, track in enumerate(tracks):
        if not isinstance(track, dict):
            raise ValueError(f"track record {ordinal} must be an object")
        track_id = track.get("track_id")
        if not isinstance(track_id, str) or re.fullmatch(r"lrpg2-[0-9]{2}", track_id) is None or track_id in seen_ids:
            raise ValueError(f"duplicate or invalid track_id at record {ordinal}")
        if not isinstance(track.get("display_name"), str) or not track["display_name"].strip():
            raise ValueError(f"track {track_id} has no display name")
        logical_index = track.get("logical_track_index_candidate")
        if not isinstance(logical_index, int) or isinstance(logical_index, bool) or logical_index != ordinal:
            raise ValueError(f"track order/logical index mismatch at record {ordinal}")
        lev_index = track.get("bigfile_entry_index_0based")
        vrm_index = track.get("vrm_entry_index_0based")
        if not isinstance(lev_index, int) or isinstance(lev_index, bool) or not isinstance(vrm_index, int) or isinstance(vrm_index, bool):
            raise ValueError(f"track {track_id} BIGFILE indices must be integers")
        if lev_index in seen_lev:
            raise ValueError(f"duplicate LEV index {lev_index}")
        if vrm_index in seen_vrm:
            raise ValueError(f"duplicate VRM index {vrm_index}")
        expected_lev = 1 + (ordinal * 8)
        if lev_index != expected_lev:
            raise ValueError(f"unexpected LEV index at record {ordinal}: expected {expected_lev}")
        if vrm_index != lev_index - 1:
            raise ValueError("VRM index must immediately precede the LEV index")
        if lev_index >= entry_count or vrm_index >= entry_count:
            raise ValueError(f"track {track_id} BIGFILE index is outside the source BIGFILE")

        game_level_id = track.get("game_level_id")
        if not isinstance(game_level_id, int) or isinstance(game_level_id, bool) or game_level_id != ordinal:
            raise ValueError(f"game-level candidate mismatch at record {ordinal}")
        expected_mode = "battle" if ordinal == 18 else "race"
        if track.get("mode") != expected_mode:
            raise ValueError(f"track {track_id} must be classified as {expected_mode}")
        status = track.get("mapping_status")
        if status not in ("inferred", "runtime-confirmed", "rejected"):
            raise ValueError(f"invalid mapping_status for {track_id}")
        if status == "rejected":
            raise ValueError(f"rejected mapping cannot be imported: {track_id}")

        paths = track.get("bigfile_paths")
        if not isinstance(paths, dict) or set(paths) != {"lev", "vrm"}:
            raise ValueError(f"track {track_id} must have LEV and VRM source paths")
        for source_path in paths.values():
            if not isinstance(source_path, str) or not source_path.startswith("levels/"):
                raise ValueError(f"track {track_id} source path must be under levels/")
            safe_relative_path(source_path)
        for kind in ("lev", "vrm"):
            file_info = track.get(kind)
            if not isinstance(file_info, dict):
                raise ValueError(f"track {track_id} is missing {kind} metadata")
            if not isinstance(file_info.get("size"), int) or isinstance(file_info["size"], bool) or file_info["size"] <= 0:
                raise ValueError(f"track {track_id} has invalid {kind} size")
            if not isinstance(file_info.get("base_size"), int) or isinstance(file_info["base_size"], bool) or file_info["base_size"] <= 0:
                raise ValueError(f"track {track_id} has invalid base {kind} size")
            if not _is_sha256(file_info.get("sha256")) or not _is_sha256(file_info.get("base_sha256")):
                raise ValueError(f"track {track_id} has invalid {kind} SHA-256")
            package_path = file_info.get("package_path")
            if not isinstance(package_path, str) or not package_path.startswith("tracks/"):
                raise ValueError(f"track {track_id} package path must be under tracks/")
            safe_relative_path(package_path)
        validation = track.get("validation")
        if not isinstance(validation, dict) or validation.get("lev_parse") != "OK" or validation.get("vrm_parse") != "OK":
            raise ValueError(f"track {track_id} is missing successful parser validation")
        if validation.get("tim_count") != 2 or validation.get("tim_layout") != list(EXPECTED_TIM_LAYOUT):
            raise ValueError(f"track {track_id} has an unexpected VRM TIM layout")
        if not isinstance(track.get("evidence"), list) or len(track["evidence"]) < 2 or any(not isinstance(item, str) or not item for item in track["evidence"]):
            raise ValueError(f"track {track_id} is missing mapping evidence")
        seen_ids.add(track_id)
        seen_lev.add(lev_index)
        seen_vrm.add(vrm_index)

    if require_complete and tuple(track["bigfile_entry_index_0based"] for track in tracks) != EXPECTED_LEV_INDICES:
        raise ValueError("LRGP2 LEV index allowlist does not match the audited 19 slots")
    runtime_confirmed = any(track["mapping_status"] == "runtime-confirmed" for track in tracks)
    if mapping["runtime_verified"] != runtime_confirmed:
        raise ValueError("runtime_verified must agree with the track mapping statuses")
    return manifest


def load_manifest() -> dict:
    data = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    return validate_manifest(data, require_complete=True)


def load_profile(profile_id: str = "ctr-ntsc-u-newupdate") -> dict:
    data = json.loads(PROFILES_PATH.read_text(encoding="utf-8"))
    if not isinstance(data, dict) or data.get("schema_version") != 1:
        raise ValueError("unsupported source profile schema")
    profiles = data.get("profiles")
    if not isinstance(profiles, list):
        raise ValueError("source profiles must contain a profiles array")
    matches = [profile for profile in profiles if isinstance(profile, dict) and profile.get("profile_id") == profile_id]
    if len(matches) != 1:
        raise ValueError(f"expected exactly one source profile named {profile_id!r}")
    profile = matches[0]
    if profile.get("game_id") != "SCUS-94426" or profile.get("region") != "NTSC-U":
        raise ValueError("source profile is not the NTSC-U SCUS-94426 build")
    source = profile.get("source")
    target = profile.get("target")
    if not isinstance(source, dict) or not isinstance(target, dict):
        raise ValueError("source and target profiles must be separate objects")
    for key in ("base_disc_sha256", "patch_sha256", "patched_disc_sha256", "client_sha256", "overlay_sha256"):
        if not _is_sha256(source.get(key)) and not (isinstance(source.get(key), str) and re.fullmatch(r"[0-9A-F]{64}", source[key])):
            raise ValueError(f"source profile has an invalid {key}")
    framework_hash = source.get("bigtool_framework_sha256")
    if framework_hash is not None and not _is_sha256(framework_hash) and not (
        isinstance(framework_hash, str) and re.fullmatch(r"[0-9A-F]{64}", framework_hash)
    ):
        raise ValueError("source profile has an invalid legacy bigtool CTRFramework.dll SHA-256")
    if source.get("bigfile_entry_count") != 608:
        raise ValueError("source profile must describe the 608-entry retail BIGFILE")
    if target.get("profile_id") != "gasmoxian-lgp-612" or target.get("bigfile_entry_count") != 612:
        raise ValueError("target profile must describe the separate 612-entry Gasmoxian image")
    module_hash = target.get("gasmoxian_module_sha256")
    if module_hash is not None and not _is_sha256(module_hash):
        raise ValueError("target Gasmoxian module SHA-256 must be null or a valid SHA-256")
    protected = target.get("protected_entries")
    if not isinstance(protected, list) or any(not isinstance(item, dict) for item in protected) or [item.get("index") for item in protected] != [608, 609, 610, 611]:
        raise ValueError("target profile must protect BIGFILE entries 608–611")
    expected_protected = [
        ("lev", "Hasty Hedges"),
        ("vrm", "Hasty Hedges"),
        ("lev", "Wumpa World"),
        ("vrm", "Wumpa World"),
    ]
    for item, (expected_kind, expected_track) in zip(protected, expected_protected):
        if not isinstance(item, dict) or item.get("kind") != expected_kind or item.get("track") != expected_track:
            raise ValueError(f"invalid protected target entry metadata at index {item.get('index')}")
        if not _is_sha256(item.get("sha256")):
            raise ValueError(f"invalid protected entry SHA-256 at index {item.get('index')}")
    if target.get("destination_entries_are_index_addressed") is not True:
        raise ValueError("target profile must use index-addressed BIGFILE entries")
    if target.get("bigtool_generic_entry_names") is not True:
        raise ValueError("target profile must declare generic bigtool entry names")
    return profile


def verify_source(source_bin: Path, patch_path: Path, profile: dict | None = None) -> dict:
    profile = load_profile() if profile is None else profile
    source = profile.get("source")
    if not isinstance(source, dict):
        raise ValueError("source profile is missing its source object")
    source_bin = Path(source_bin)
    patch_path = Path(patch_path)
    if not source_bin.is_file():
        raise FileNotFoundError(f"source BIN does not exist: {source_bin}")
    if not patch_path.is_file():
        raise FileNotFoundError(f"source patch does not exist: {patch_path}")
    source_hash = sha256_file(source_bin)
    patch_hash = sha256_file(patch_path)
    if source_hash.lower() != source["base_disc_sha256"].lower():
        raise ValueError(f"source BIN SHA-256 mismatch: expected {source['base_disc_sha256']}, got {source_hash}")
    if patch_hash.lower() != source["patch_sha256"].lower():
        raise ValueError(f"patch SHA-256 mismatch: expected {source['patch_sha256']}, got {patch_hash}")
    return {
        "source_bin_sha256": source_hash,
        "patch_sha256": patch_hash,
        "expected_patched_disc_sha256": source["patched_disc_sha256"],
    }


def validate_lev_bytes(data: bytes) -> dict:
    minimum_size = 4 + 0x6C + (8 * 12) + 4 + 4
    if not isinstance(data, (bytes, bytearray)) or len(data) < minimum_size:
        raise ValueError("LEV is too small for its header, pointer map and eight DriverSpawn records")
    first_word = struct.unpack_from("<I", data, 0)[0]
    if first_word & 0x80000000:
        raise ValueError("LEV uses an external pointer map; embedded maps are required")
    level_data_size = first_word & 0x7FFFFFFF
    if level_data_size % 4:
        raise ValueError("LEV pointer-map offset must be four-byte aligned")
    if level_data_size < 0x6C + (8 * 12):
        raise ValueError("LEV level-data section is too small for DriverSpawn records")
    pointer_map_offset = 4 + level_data_size
    if pointer_map_offset + 4 > len(data):
        raise ValueError("LEV pointer-map header is outside the file")
    pointer_map_bytes = struct.unpack_from("<I", data, pointer_map_offset)[0]
    if pointer_map_bytes <= 0 or pointer_map_bytes % 4:
        raise ValueError("LEV pointer-map byte length must be positive and divisible by four")
    pointer_map_end = pointer_map_offset + 4 + pointer_map_bytes
    if pointer_map_end > len(data):
        raise ValueError("LEV pointer map extends beyond EOF")
    pointer_count = pointer_map_bytes // 4
    pointer_slots: set[int] = set()
    spawn_start = 0x6C
    spawn_end_in_level = spawn_start + (8 * 12)
    for index in range(pointer_count):
        slot = struct.unpack_from("<I", data, pointer_map_offset + 4 + (index * 4))[0]
        if slot % 4 or slot > level_data_size - 4:
            raise ValueError(f"LEV pointer slot {slot:#x} is unaligned or outside level data")
        if slot in pointer_slots:
            raise ValueError(f"LEV pointer map contains duplicate slot {slot:#x}")
        pointer_slots.add(slot)
        if slot < spawn_end_in_level and slot + 4 > spawn_start:
            raise ValueError(f"LEV pointer slot {slot:#x} overlaps DriverSpawn records")
        target = struct.unpack_from("<I", data, 4 + slot)[0]
        if target >= level_data_size:
            raise ValueError(f"LEV pointer target {target:#x} is outside level data")

    spawn_offset = 4 + spawn_start
    spawn_end = 4 + spawn_end_in_level
    if spawn_end > 4 + level_data_size:
        raise ValueError("LEV DriverSpawn records extend beyond level data")
    spawn_positions = tuple(
        struct.unpack_from("<hhh", data, spawn_offset + (index * 12))
        for index in range(8)
    )
    if len(set(spawn_positions)) != 8:
        raise ValueError("LEV must contain eight distinct DriverSpawn positions")
    return {
        "level_data_size": level_data_size,
        "pointer_map_entries": pointer_count,
        "pointer_map_bytes": pointer_map_bytes,
        "spawn_points": len(set(spawn_positions)),
        "trailing_bytes": len(data) - pointer_map_end,
    }


def _parse_tim_page(data: bytes, offset: int) -> tuple[dict, int]:
    if offset + 20 > len(data) or data[offset:offset + 4] != b"\x10\x00\x00\x00":
        raise ValueError(f"VRM TIM magic missing at offset {offset:#x}")
    flags = struct.unpack_from("<I", data, offset + 4)[0]
    if flags != 2:
        raise ValueError(f"VRM TIM page at {offset:#x} is not 16bpp (flags={flags:#x})")
    block_size = struct.unpack_from("<I", data, offset + 8)[0]
    x, y, width, height = struct.unpack_from("<HHHH", data, offset + 12)
    expected_block_size = 12 + (width * height * 2)
    if width <= 0 or height <= 0 or block_size != expected_block_size:
        raise ValueError(f"VRM TIM block size mismatch at {offset:#x}")
    end = offset + 8 + block_size
    if end > len(data):
        raise ValueError(f"VRM TIM page at {offset:#x} extends beyond EOF")
    return {
        "width": width,
        "height": height,
        "bpp": 16,
        "x": x,
        "y": y,
        "offset": offset,
        "block_size": block_size,
    }, end


def validate_vrm_bytes(data: bytes, expected_layout: list[dict] | None = None) -> dict:
    if not isinstance(data, (bytes, bytearray)) or len(data) < 64:
        raise ValueError("VRM is too small to contain its two TIM pages")
    if len(data) < 8 or struct.unpack_from("<I", data, 0)[0] != 0x20:
        raise ValueError("VRM header size marker is invalid")
    first_size_marker = struct.unpack_from("<I", data, 4)[0]
    if first_size_marker != 0x00030014:
        raise ValueError("VRM TIM1 length marker is invalid")
    first_page, first_end = _parse_tim_page(data, 8)
    if first_size_marker != first_end - 8:
        raise ValueError("VRM TIM1 length marker does not match its page size")
    if first_end + 4 > len(data) or struct.unpack_from("<I", data, first_end)[0] != 0x00040014:
        raise ValueError("VRM TIM2 length marker is invalid")
    second_size_marker = struct.unpack_from("<I", data, first_end)[0]
    second_offset = first_end + 4
    second_page, second_end = _parse_tim_page(data, second_offset)
    if second_size_marker != second_end - second_offset:
        raise ValueError("VRM TIM2 length marker does not match its page size")
    pages = [first_page, second_page]
    layout = [{"width": page["width"], "height": page["height"], "bpp": page["bpp"]} for page in pages]
    if layout != list(EXPECTED_TIM_LAYOUT):
        raise ValueError(f"VRM TIM layout mismatch: expected {list(EXPECTED_TIM_LAYOUT)}, got {layout}")
    if first_page["x"] != 512 or first_page["y"] != 0 or second_page["x"] != 512 or second_page["y"] != 256:
        raise ValueError("VRM TIM pages are not at the audited VRAM coordinates")
    trailing_bytes = len(data) - second_end
    if trailing_bytes != 4 or struct.unpack_from("<I", data, second_end)[0] != 0:
        raise ValueError("VRM must end with a zero terminator and EOF")
    if expected_layout is not None and layout != expected_layout:
        raise ValueError("VRM TIM layout does not match manifest parser metadata")
    return {"tim_count": 2, "tim_layout": layout, "trailing_bytes": trailing_bytes, "pages": pages}


def _package_file_path(assets_root: Path, package_path: str) -> Path:
    relative = safe_relative_path(package_path)
    return Path(assets_root).joinpath(*relative.parts)


def validate_track_pair(track: dict, assets_root: Path) -> dict:
    results = {}
    for kind in ("lev", "vrm"):
        file_info = track[kind]
        path = _package_file_path(assets_root, file_info["package_path"])
        if not path.is_file():
            raise FileNotFoundError(f"{kind.upper()} asset is missing for {track['track_id']}: {path}")
        actual_size = path.stat().st_size
        actual_hash = sha256_file(path)
        if actual_size != file_info["size"] or actual_hash.lower() != file_info["sha256"].lower():
            raise ValueError(
                f"{kind.upper()} size/hash mismatch for {track['track_id']}: "
                f"expected {file_info['size']} bytes/{file_info['sha256']}, got {actual_size}/{actual_hash}"
            )
        data = path.read_bytes()
        if kind == "lev":
            results[kind] = validate_lev_bytes(data)
        else:
            expected_layout = track.get("validation", {}).get("tim_layout")
            results[kind] = validate_vrm_bytes(data, expected_layout)
    return results


def _read_bigfile_entries(path: Path) -> tuple[str, ...]:
    raw = Path(path).read_bytes()
    try:
        text = raw.decode("utf-8-sig")
    except UnicodeDecodeError:
        text = raw.decode("cp1252")
    entries = tuple(line.strip() for line in text.splitlines())
    if not entries or any(not entry for entry in entries):
        raise ValueError("bigtool bigfile.txt contains empty or missing entries")
    return entries


def _normalize_bigfile_path(value: str) -> str:
    normalized = value.replace("\\", "/")
    return safe_relative_path(normalized).as_posix().casefold()


def _entry_file_for_index(bigfile_root: Path, index: int, entry: str) -> Path:
    path = _entry_path_without_check(bigfile_root, entry)
    if not path.is_file():
        raise FileNotFoundError(f"bigtool did not extract BIGFILE entry {index}: {entry}")
    return path


def _entry_path_without_check(bigfile_root: Path, entry: str) -> Path:
    if GENERIC_BIGFILE_ENTRY_RE.fullmatch(entry):
        relative = PurePosixPath(entry)
    else:
        relative = safe_relative_path(entry.replace("\\", "/"))
    return Path(bigfile_root) / "bigfile" / Path(*relative.parts)


def _optional_entry_hash(path: Path) -> tuple[int, str | None]:
    path = Path(path)
    if not path.is_file() or path.stat().st_size == 0:
        return 0, None
    return path.stat().st_size, sha256_file(path)


def snapshot_bigfile_entries(bigfile_root: Path) -> dict:
    """Capture ordered BIGFILE entry paths, sizes and hashes before replacement."""
    bigfile_root = Path(bigfile_root)
    entries = _read_bigfile_entries(bigfile_root / "bigfile.txt")
    snapshot = []
    for index, entry in enumerate(entries):
        path = _entry_path_without_check(bigfile_root, entry)
        size, digest = _optional_entry_hash(path)
        snapshot.append({"index": index, "path": entry, "size": size, "sha256": digest})
    return {"entry_count": len(entries), "entries": snapshot}


def verify_unchanged_entries(snapshot: dict, after_root: Path, replaced_indices: set[int]) -> None:
    """Compare every non-replaced entry against a pre-build BIGFILE snapshot."""
    if not isinstance(snapshot, dict) or not isinstance(snapshot.get("entries"), list):
        raise ValueError("BIGFILE snapshot is malformed")
    expected_entries = snapshot["entries"]
    if snapshot.get("entry_count") != len(expected_entries):
        raise ValueError("BIGFILE snapshot entry count is inconsistent")
    actual_entries = _read_bigfile_entries(Path(after_root) / "bigfile.txt")
    if len(actual_entries) != len(expected_entries):
        raise ValueError(
            f"rebuilt BIGFILE entry count changed: expected {len(expected_entries)}, got {len(actual_entries)}"
        )
    replaced = set(replaced_indices)
    for index, expected in enumerate(expected_entries):
        if not isinstance(expected, dict) or expected.get("index") != index:
            raise ValueError(f"BIGFILE snapshot has invalid entry metadata at index {index}")
        actual_path = actual_entries[index]
        if not isinstance(expected.get("path"), str) or actual_path.casefold() != expected["path"].casefold():
            raise ValueError(f"BIGFILE entry {index} path or order changed")
        if index in replaced:
            continue
        actual_file = _entry_path_without_check(after_root, actual_path)
        actual_size, actual_hash = _optional_entry_hash(actual_file)
        if actual_size != expected.get("size") or actual_hash != expected.get("sha256"):
            raise ValueError(f"unapproved BIGFILE entry {index} changed")


def verify_protected_entries(before_root: Path, after_root: Path, protected_entries: list[dict]) -> None:
    """Verify protected BIGFILE records retain their index, path and exact bytes."""
    before_root = Path(before_root)
    after_root = Path(after_root)
    before_entries = _read_bigfile_entries(before_root / "bigfile.txt")
    after_entries = _read_bigfile_entries(after_root / "bigfile.txt")
    if len(before_entries) != len(after_entries):
        raise ValueError(
            f"BIGFILE entry count changed: before {len(before_entries)}, after {len(after_entries)}"
        )

    seen: set[int] = set()
    for expected in protected_entries:
        index = expected.get("index")
        if not isinstance(index, int) or isinstance(index, bool) or index < 0 or index >= len(before_entries):
            raise ValueError(f"invalid protected BIGFILE entry index: {index!r}")
        if index in seen:
            raise ValueError(f"duplicate protected BIGFILE entry index: {index}")
        seen.add(index)
        if before_entries[index].casefold() != after_entries[index].casefold():
            raise ValueError(f"protected BIGFILE entry {index} changed path or order")
        before_file = _entry_file_for_index(before_root, index, before_entries[index])
        after_file = _entry_file_for_index(after_root, index, after_entries[index])
        before_size, before_hash = _optional_entry_hash(before_file)
        after_size, after_hash = _optional_entry_hash(after_file)
        expected_hash = expected.get("sha256")
        if not _is_sha256(expected_hash):
            raise ValueError(f"invalid protected BIGFILE entry {index} SHA-256")
        if before_hash != expected_hash or after_hash != expected_hash or before_size != after_size:
            raise ValueError(f"protected BIGFILE entry {index} changed or does not match its pinned SHA-256")


def verify_gasmoxian_module(disc_root: Path, target_profile: dict) -> str:
    expected = target_profile.get("gasmoxian_module_sha256") if isinstance(target_profile, dict) else None
    if not _is_sha256(expected):
        raise ValueError("target profile must pin the Gasmoxian module SHA-256")
    module_path = Path(disc_root) / "GASMODSC.BIN"
    if not module_path.is_file():
        raise FileNotFoundError("target disc is missing GASMODSC.BIN")
    actual = sha256_file(module_path)
    if actual.lower() != expected.lower():
        raise ValueError(
            f"Gasmoxian module SHA-256 mismatch: expected {expected}, got {actual}; "
            "rebuild the target image with the current mode-aware registry"
        )
    return actual


def verify_source_bigtool_bundle(source_bigtool: Path, source_profile: dict) -> tuple[str, str | None]:
    """Verify the legacy bigtool executable and its adjacent CTRFramework assembly."""
    source_bigtool = Path(source_bigtool)
    expected_executable = source_profile.get("bigtool_sha256")
    actual_executable = sha256_file(source_bigtool) if source_bigtool.is_file() else None
    if expected_executable is not None:
        if not SHA256_RE.fullmatch(str(expected_executable).lower()):
            raise ValueError("source profile has an invalid source bigtool SHA-256")
        if actual_executable is None or actual_executable.lower() != str(expected_executable).lower():
            raise ValueError(
                "source BIGFILE requires the pinned legacy CTR-tools bigtool; "
                f"expected {expected_executable}, got {actual_executable or 'missing'}"
            )

    expected_framework = source_profile.get("bigtool_framework_sha256")
    actual_framework = None
    if expected_framework is not None:
        if not SHA256_RE.fullmatch(str(expected_framework).lower()):
            raise ValueError("source profile has an invalid legacy bigtool CTRFramework.dll SHA-256")
        framework_path = source_bigtool.with_name("CTRFramework.dll")
        actual_framework = sha256_file(framework_path) if framework_path.is_file() else None
        if actual_framework is None or actual_framework.lower() != str(expected_framework).lower():
            raise ValueError(
                "source BIGFILE legacy bigtool requires its pinned adjacent CTRFramework.dll; "
                f"expected {expected_framework}, got {actual_framework or 'missing'}"
            )
    return actual_executable or "", actual_framework


def resolve_build_work_root(output_dir: Path, work_root: Path | None) -> Path:
    """Choose a short staging root on the same filesystem as the published output."""
    output_dir = Path(output_dir).resolve()
    output_dir.parent.mkdir(parents=True, exist_ok=True)
    root = output_dir.parent if work_root is None else Path(work_root).resolve()
    root.mkdir(parents=True, exist_ok=True)
    if os.stat(root).st_dev != os.stat(output_dir.parent).st_dev:
        raise ValueError("LRPG2 work root must be on the same filesystem as the output directory")
    return root


def replace_track_slots(
    target_root: Path,
    manifest: dict,
    track_assets: Path,
    target_profile: dict,
) -> dict:
    """Replace only the manifest's existing LEV/VRM slots in an extracted target BIGFILE."""
    target_root = Path(target_root)
    track_assets = Path(track_assets)
    if not isinstance(target_profile, dict):
        raise ValueError("target profile must be an object")
    target_id = target_profile.get("profile_id")
    require_complete = target_id == "gasmoxian-lgp-612"
    manifest = validate_manifest(manifest, require_complete=require_complete)
    if manifest.get("target_profile_id") != target_id:
        raise ValueError("track manifest target profile does not match the extracted target BIGFILE")
    expected_count = target_profile.get("bigfile_entry_count")
    entries_path = target_root / "bigfile.txt"
    bigfile_root = target_root / "bigfile"
    if not entries_path.is_file() or not bigfile_root.is_dir():
        raise FileNotFoundError("target extraction must contain bigfile.txt and bigfile/")
    entries = _read_bigfile_entries(entries_path)
    if not isinstance(expected_count, int) or isinstance(expected_count, bool) or len(entries) != expected_count:
        raise ValueError(f"target BIGFILE entry count mismatch: expected {expected_count}, got {len(entries)}")

    protected = target_profile.get("protected_entries")
    if not isinstance(protected, list) or not protected:
        raise ValueError("target profile must pin protected BIGFILE entries")
    protected_indices: set[int] = set()
    protected_before = []
    for item in protected:
        if not isinstance(item, dict):
            raise ValueError("protected BIGFILE entry metadata must be an object")
        index = item.get("index")
        if not isinstance(index, int) or isinstance(index, bool) or index < 0 or index >= len(entries):
            raise ValueError(f"invalid protected BIGFILE entry index: {index!r}")
        if index in protected_indices:
            raise ValueError(f"duplicate protected BIGFILE entry index: {index}")
        protected_indices.add(index)
        if not _is_sha256(item.get("sha256")):
            raise ValueError(f"invalid protected BIGFILE entry {index} SHA-256")
        protected_file = _entry_file_for_index(target_root, index, entries[index])
        size, digest = _optional_entry_hash(protected_file)
        if digest != item["sha256"]:
            raise ValueError(f"protected BIGFILE entry {index} does not match its pinned SHA-256")
        protected_before.append({"index": index, "path": entries[index], "size": size, "sha256": digest})

    replacements: dict[int, tuple[dict, str, Path]] = {}
    for track in manifest["tracks"]:
        for kind, index_key in (("vrm", "vrm_entry_index_0based"), ("lev", "bigfile_entry_index_0based")):
            index = track[index_key]
            if index in protected_indices:
                raise ValueError(f"track {track['track_id']} attempts to replace protected BIGFILE entry {index}")
            if index < 0 or index >= len(entries):
                raise ValueError(f"track {track['track_id']} BIGFILE index {index} is outside the target image")
            if index in replacements:
                raise ValueError(f"duplicate target BIGFILE replacement index {index}")
            source = _package_file_path(track_assets, track[kind]["package_path"])
            if not source.is_file():
                raise FileNotFoundError(f"{kind.upper()} asset is missing for {track['track_id']}: {source}")
            validate_track_pair(track, track_assets)
            replacements[index] = (track, kind, source)

    with tempfile.TemporaryDirectory(prefix="lrpg2-slot-stage-", dir=target_root) as temporary:
        staging = Path(temporary)
        staged: dict[int, Path] = {}
        for index, (_, kind, source) in replacements.items():
            staged_path = staging / f"file_{index:04d}.bin"
            shutil.copy2(source, staged_path)
            expected = replacements[index][0][kind]
            if staged_path.stat().st_size != expected["size"] or sha256_file(staged_path).lower() != expected["sha256"].lower():
                raise ValueError(f"staged {kind.upper()} asset failed size/hash verification for BIGFILE entry {index}")
            staged[index] = staged_path

        for index, staged_path in staged.items():
            destination = _entry_file_for_index(target_root, index, entries[index])
            os.replace(staged_path, destination)

    for item in protected_before:
        current = _entry_file_for_index(target_root, item["index"], entries[item["index"]])
        size, digest = _optional_entry_hash(current)
        if size != item["size"] or digest != item["sha256"]:
            raise ValueError(f"protected BIGFILE entry {item['index']} changed during replacement")

    return {
        "target_profile_id": target_id,
        "target_entry_count": len(entries),
        "replaced_entries": sorted(replacements),
        "protected_entries": sorted(protected_indices),
        "replacements": [
            {
                "index": index,
                "track_id": track["track_id"],
                "kind": kind,
                "path": entries[index],
                "size": track[kind]["size"],
                "sha256": track[kind]["sha256"],
            }
            for index, (track, kind, _) in sorted(replacements.items())
        ],
    }


def build_image(
    source_bin: Path,
    patch_path: Path,
    target_bin: Path,
    output_dir: Path,
    tools: ToolPaths,
    profile: dict | None = None,
    manifest: dict | None = None,
    work_root: Path | None = None,
) -> dict:
    """Build and independently verify a new Gasmoxian BIN/CUE with in-place track replacements."""
    source_bin = Path(source_bin).resolve()
    patch_path = Path(patch_path).resolve()
    target_bin = Path(target_bin).resolve()
    output_dir = Path(output_dir).resolve()
    if output_dir.exists():
        raise FileExistsError(f"output directory already exists; refusing to overwrite: {output_dir}")
    if source_bin == target_bin:
        raise ValueError("source BIN and target BIN must be different files")
    if not source_bin.is_file() or not target_bin.is_file():
        raise FileNotFoundError("both source BIN and personalized target BIN must exist")
    if tools.mkpsxiso is None:
        raise ValueError("mkpsxiso executable is required to build the output BIN/CUE")
    if not Path(tools.mkpsxiso).is_file():
        raise FileNotFoundError(f"mkpsxiso executable does not exist: {tools.mkpsxiso}")
    _require_dumpsxiso_backend(tools)

    profile = load_profile() if profile is None else profile
    manifest = load_manifest() if manifest is None else validate_manifest(manifest, require_complete=False)
    target_profile = profile.get("target") if isinstance(profile, dict) else None
    if not isinstance(target_profile, dict) or not _is_sha256(target_profile.get("gasmoxian_module_sha256")):
        raise ValueError(
            "target profile has no pinned mode-aware Gasmoxian module SHA-256; "
            "build the updated launcher module and pin its hash before importing tracks"
        )
    if manifest.get("profile_id") != profile.get("profile_id"):
        raise ValueError("track manifest source profile does not match the selected source profile")
    if manifest.get("target_profile_id") != profile.get("target", {}).get("profile_id"):
        raise ValueError("track manifest target profile does not match the selected target profile")

    source_bigtool = Path(tools.source_bigtool or tools.bigtool)
    source_bigtool_hash, source_bigtool_framework_hash = verify_source_bigtool_bundle(
        source_bigtool, profile.get("source", {})
    )
    target_bigtool_hash = sha256_file(tools.bigtool) if Path(tools.bigtool).is_file() else None
    expected_target_bigtool_hash = target_profile.get("bigtool_sha256")
    if expected_target_bigtool_hash is not None:
        if not SHA256_RE.fullmatch(str(expected_target_bigtool_hash).lower()):
            raise ValueError("target profile has an invalid target bigtool SHA-256")
        if target_bigtool_hash is None or target_bigtool_hash.lower() != str(expected_target_bigtool_hash).lower():
            raise ValueError(
                "target BIGFILE requires the pinned CTR-tools target bigtool; "
                f"expected {expected_target_bigtool_hash}, got {target_bigtool_hash or 'missing'}"
            )

    source_hash_before = sha256_file(source_bin)
    patch_hash_before = sha256_file(patch_path)
    target_hash_before = sha256_file(target_bin)
    verify_source(source_bin, patch_path, profile)

    staging_root = resolve_build_work_root(output_dir, work_root)
    staging = Path(tempfile.mkdtemp(prefix="lrpg2-", dir=staging_root))
    published = False
    try:
        work_root = staging / "work"
        work_root.mkdir()
        source_result = extract_source(
            source_bin,
            patch_path,
            work_root / "source",
            tools,
            profile,
            manifest,
            keep_patched_disc=False,
        )
        # The validated package pairs are the only source-side payloads needed
        # after extraction. Drop the large, reproducible intermediate images.
        shutil.rmtree(source_result.disc_root, ignore_errors=True)
        shutil.rmtree(source_result.bigfile_root, ignore_errors=True)
        source_result.patched_disc_path.unlink(missing_ok=True)
        (source_result.work_dir / "source-disc.xml").unlink(missing_ok=True)

        target_work = work_root / "target"
        target_work.mkdir()
        target_disc = target_work / "disc"
        target_xml = target_work / "disc.xml"
        _run_dumpsxiso(target_bin, target_disc, target_xml, target_work, tools)
        if not target_xml.is_file() or not (target_disc / "SCUS_944.26").is_file():
            raise ValueError("target image is not a complete NTSC-U SCUS-94426 disc")
        target_module_hash = verify_gasmoxian_module(target_disc, profile["target"])
        target_bigfile = _find_bigfile(target_disc)
        target_bigtool = target_work / "bigtool"
        target_bigtool.mkdir()
        shutil.copy2(target_bigfile, target_bigtool / "BIGFILE.BIG")
        subprocess.run(
            [str(tools.bigtool), "BIGFILE.BIG"],
            cwd=target_bigtool,
            check=True,
            capture_output=True,
            text=True,
        )
        (target_disc / "BIGFILE.BIG").unlink(missing_ok=True)

        snapshot = snapshot_bigfile_entries(target_bigtool)
        target_profile = profile["target"]
        if snapshot["entry_count"] != target_profile["bigfile_entry_count"]:
            raise ValueError(
                f"target BIGFILE entry count mismatch: expected {target_profile['bigfile_entry_count']}, "
                f"got {snapshot['entry_count']}"
            )
        replacement_report = replace_track_slots(
            target_bigtool,
            manifest,
            source_result.assets_root,
            target_profile,
        )
        replaced_indices = set(replacement_report["replaced_entries"])
        subprocess.run(
            [str(tools.bigtool), "bigfile.txt"],
            cwd=target_bigtool,
            check=True,
            capture_output=True,
            text=True,
        )
        rebuilt_bigfile = target_bigtool / "BIGFILE.BIG"
        if not rebuilt_bigfile.is_file() or rebuilt_bigfile.stat().st_size == 0:
            raise ValueError("CTR-tools did not rebuild BIGFILE.BIG")
        shutil.copy2(rebuilt_bigfile, target_disc / "BIGFILE.BIG")
        # The immutable entry snapshot is in memory now; the extracted files
        # and duplicate BIGFILE are no longer needed for repacking/verification.
        shutil.rmtree(target_bigtool, ignore_errors=True)

        output_bin = staging / "CTR-LRGP2-Gasmoxian.bin"
        output_cue = staging / "CTR-LRGP2-Gasmoxian.cue"
        subprocess.run(
            [
                str(tools.mkpsxiso), "-y", "-o", str(output_bin), "-c", str(output_cue), str(target_xml)
            ],
            cwd=target_work,
            check=True,
            capture_output=True,
            text=True,
        )
        if not output_bin.is_file() or output_bin.stat().st_size < 100 * 1024 * 1024 or not output_cue.is_file():
            raise ValueError("mkpsxiso did not produce a complete BIN/CUE pair")
        # mkpsxiso has consumed target_disc and target_xml. The final ISO is
        # independently re-extracted below, so release this second full disc
        # tree before allocating the verification copy.
        shutil.rmtree(target_work, ignore_errors=True)

        verify_work = work_root / "verify"
        verify_work.mkdir()
        verify_disc = verify_work / "disc"
        verify_xml = verify_work / "disc.xml"
        _run_dumpsxiso(output_bin, verify_disc, verify_xml, verify_work, tools)
        verify_bigfile = _find_bigfile(verify_disc)
        verify_bigtool = verify_work / "bigtool"
        verify_bigtool.mkdir()
        shutil.copy2(verify_bigfile, verify_bigtool / "BIGFILE.BIG")
        subprocess.run(
            [str(tools.bigtool), "BIGFILE.BIG"],
            cwd=verify_bigtool,
            check=True,
            capture_output=True,
            text=True,
        )
        (verify_disc / "BIGFILE.BIG").unlink(missing_ok=True)
        (verify_bigtool / "BIGFILE.BIG").unlink(missing_ok=True)
        verify_unchanged_entries(snapshot, verify_bigtool, replaced_indices)
        final_entries = _read_bigfile_entries(verify_bigtool / "bigfile.txt")
        verified_replacements = []
        for track in manifest["tracks"]:
            validate_track_pair(track, source_result.assets_root)
            for kind, index_key in (("vrm", "vrm_entry_index_0based"), ("lev", "bigfile_entry_index_0based")):
                index = track[index_key]
                path = _entry_path_without_check(verify_bigtool, final_entries[index])
                size, digest = _optional_entry_hash(path)
                if size != track[kind]["size"] or digest != track[kind]["sha256"]:
                    raise ValueError(f"rebuilt BIGFILE entry {index} failed {kind.upper()} verification")
                verified_replacements.append(index)

        protected_verified = []
        for item in target_profile["protected_entries"]:
            index = item["index"]
            path = _entry_path_without_check(verify_bigtool, final_entries[index])
            size, digest = _optional_entry_hash(path)
            if not digest or digest.lower() != item["sha256"].lower():
                raise ValueError(f"protected Gasmoxian LGP entry {index} failed final verification")
            protected_verified.append(index)

        if sha256_file(source_bin) != source_hash_before:
            raise ValueError("source BIN changed during build; output is not published")
        if sha256_file(patch_path) != patch_hash_before:
            raise ValueError("source patch changed during build; output is not published")
        if sha256_file(target_bin) != target_hash_before:
            raise ValueError("personalized target BIN changed during build; output is not published")

        report = {
            "schema_version": 1,
            "game_id": manifest["game_id"],
            "source_profile_id": profile["profile_id"],
            "target_profile_id": target_profile["profile_id"],
            "source_base_sha256": source_hash_before,
            "source_patch_sha256": patch_hash_before,
            "reconstructed_source_sha256": profile["source"]["patched_disc_sha256"],
            "target_input_sha256": target_hash_before,
            "target_module_sha256": target_module_hash,
            "source_bigtool_sha256": source_bigtool_hash,
            "source_bigtool_framework_sha256": source_bigtool_framework_hash,
            "target_bigtool_sha256": target_bigtool_hash,
            "output_bin": output_bin.name,
            "output_cue": output_cue.name,
            "output_bin_sha256": sha256_file(output_bin),
            "output_cue_sha256": sha256_file(output_cue),
            "output_bin_size": output_bin.stat().st_size,
            "bigfile_entry_count": len(final_entries),
            "replaced_entry_count": len(verified_replacements),
            "replaced_entries": sorted(verified_replacements),
            "unchanged_non_target_entries_verified": len(final_entries) - len(verified_replacements),
            "protected_entries_verified": sorted(protected_verified),
            "tracks": [
                {
                    "track_id": track["track_id"],
                    "display_name": track["display_name"],
                    "game_level_id_candidate": track["game_level_id"],
                    "mode": track["mode"],
                    "mapping_status": track["mapping_status"],
                    "lev_sha256": track["lev"]["sha256"],
                    "vrm_sha256": track["vrm"]["sha256"],
                }
                for track in manifest["tracks"]
            ],
            "runtime_status": "not-tested-in-DuckStation",
        }
        (staging / "import-report.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
        shutil.rmtree(work_root, ignore_errors=True)
        os.replace(staging, output_dir)
        published = True
        report["output_dir"] = str(output_dir)
        return report
    finally:
        if not published and staging.exists():
            shutil.rmtree(staging, ignore_errors=True)


def _find_bigfile(disc_root: Path) -> Path:
    matches = [path for path in Path(disc_root).rglob("*") if path.is_file() and path.name.casefold() == "bigfile.big"]
    if len(matches) != 1:
        raise FileNotFoundError(f"expected one extracted BIGFILE.BIG, found {len(matches)}")
    return matches[0]


def extract_source(
    source_bin: Path,
    patch_path: Path,
    work_dir: Path,
    tools: ToolPaths,
    profile: dict | None = None,
    manifest: dict | None = None,
    keep_patched_disc: bool = True,
) -> ExtractedSource:
    _require_dumpsxiso_backend(tools)
    work_dir = Path(work_dir)
    if work_dir.exists() and any(work_dir.iterdir()):
        raise FileExistsError(f"work directory must be new or empty; refusing non-empty directory: {work_dir}")

    profile = load_profile() if profile is None else profile
    manifest = load_manifest() if manifest is None else validate_manifest(manifest, require_complete=False)
    if "profile_id" in profile and manifest.get("profile_id") != profile["profile_id"]:
        raise ValueError("track manifest source profile does not match the selected source profile")
    if "game_id" in profile and manifest.get("game_id") != profile["game_id"]:
        raise ValueError("track manifest game ID does not match the selected source profile")
    source = profile.get("source")
    if not isinstance(source, dict):
        raise ValueError("source profile is missing its source object")
    if manifest.get("source_bigfile_entry_count") != source.get("bigfile_entry_count"):
        raise ValueError("manifest/source profile BIGFILE entry counts disagree")
    if isinstance(profile.get("target"), dict) and manifest.get("target_profile_id") != profile["target"].get("profile_id"):
        raise ValueError("track manifest target profile does not match the selected source profile")

    source_bigtool = Path(tools.source_bigtool or tools.bigtool)
    verify_source_bigtool_bundle(source_bigtool, source)

    verify_source(source_bin, patch_path, profile)
    work_dir.mkdir(parents=True, exist_ok=True)
    patched_disc_path = work_dir / "patched-source.bin"
    subprocess.run(
        [str(tools.xdelta), "-d", "-s", str(Path(source_bin)), str(Path(patch_path)), str(patched_disc_path)],
        cwd=work_dir,
        check=True,
        capture_output=True,
        text=True,
    )
    patched_hash = sha256_file(patched_disc_path)
    if patched_hash.lower() != source["patched_disc_sha256"].lower():
        raise ValueError(
            f"reconstructed source BIN SHA-256 mismatch: expected {source['patched_disc_sha256']}, got {patched_hash}"
        )

    disc_root = work_dir / "source-disc"
    disc_xml = work_dir / "source-disc.xml"
    _run_dumpsxiso(patched_disc_path, disc_root, disc_xml, work_dir, tools)
    source_bigfile = _find_bigfile(disc_root)
    if not keep_patched_disc:
        patched_disc_path.unlink(missing_ok=True)

    bigfile_root = work_dir / "source-bigtool"
    bigfile_root.mkdir()
    shutil.copy2(source_bigfile, bigfile_root / "BIGFILE.BIG")
    subprocess.run(
        [str(source_bigtool), "BIGFILE.BIG"],
        cwd=bigfile_root,
        check=True,
        capture_output=True,
        text=True,
    )
    entries = _read_bigfile_entries(bigfile_root / "bigfile.txt")
    if len(entries) != source["bigfile_entry_count"]:
        raise ValueError(
            f"source BIGFILE entry count mismatch: expected {source['bigfile_entry_count']}, got {len(entries)}"
        )

    assets_root = work_dir / "assets"
    for track in manifest["tracks"]:
        for kind, index_key in (("vrm", "vrm_entry_index_0based"), ("lev", "bigfile_entry_index_0based")):
            index = track[index_key]
            entry = entries[index]
            expected_path = _normalize_bigfile_path(track["bigfile_paths"][kind])
            if _normalize_bigfile_path(entry) != expected_path:
                raise ValueError(
                    f"source BIGFILE path mismatch at index {index}: expected {track['bigfile_paths'][kind]!r}, got {entry!r}"
                )
            source_file = _entry_file_for_index(bigfile_root, index, entry)
            destination = _package_file_path(assets_root, track[kind]["package_path"])
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source_file, destination)
        validate_track_pair(track, assets_root)

    return ExtractedSource(
        work_dir=work_dir,
        patched_disc_path=patched_disc_path,
        disc_root=disc_root,
        bigfile_root=bigfile_root,
        assets_root=assets_root,
        bigfile_entries=entries,
    )


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    subparsers = parser.add_subparsers(dest="command", required=True)
    verify_parser = subparsers.add_parser("verify", help="verify the clean source BIN and NEWUPDATE.xdelta hashes")
    verify_parser.add_argument("--source-bin", required=True, type=Path)
    verify_parser.add_argument("--patch", required=True, type=Path)
    verify_parser.add_argument("--profile-id", default="ctr-ntsc-u-newupdate")

    extract_parser = subparsers.add_parser("extract", help="reconstruct the source image and extract only the 19 track pairs")
    extract_parser.add_argument("--source-bin", required=True, type=Path)
    extract_parser.add_argument("--patch", required=True, type=Path)
    extract_parser.add_argument("--work-dir", required=True, type=Path)
    extract_parser.add_argument("--xdelta", required=True, type=Path)
    extract_parser.add_argument("--dumpsxiso", type=Path)
    extract_parser.add_argument("--python", type=Path, help="Python executable with the pydumpsxiso extension available")
    extract_parser.add_argument("--bigtool", required=True, type=Path)
    extract_parser.add_argument("--source-bigtool", type=Path, help="legacy CTR-tools bigtool used only to extract the LRPG2 source BIGFILE")
    extract_parser.add_argument("--profile-id", default="ctr-ntsc-u-newupdate")

    build_parser = subparsers.add_parser("build", help="replace the 19 audited slots in a separate Gasmoxian BIN and verify a new BIN/CUE")
    build_parser.add_argument("--source-bin", required=True, type=Path)
    build_parser.add_argument("--patch", required=True, type=Path)
    build_parser.add_argument("--target-bin", required=True, type=Path)
    build_parser.add_argument("--output-dir", required=True, type=Path)
    build_parser.add_argument("--xdelta", required=True, type=Path)
    build_parser.add_argument("--dumpsxiso", type=Path)
    build_parser.add_argument("--python", type=Path, help="Python executable with the pydumpsxiso extension available")
    build_parser.add_argument("--bigtool", required=True, type=Path)
    build_parser.add_argument("--source-bigtool", type=Path, help="legacy CTR-tools bigtool used only to extract the LRPG2 source BIGFILE")
    build_parser.add_argument("--mkpsxiso", required=True, type=Path)
    build_parser.add_argument("--work-root", type=Path, help="short temporary staging directory on the same volume as --output-dir")
    build_parser.add_argument("--profile-id", default="ctr-ntsc-u-newupdate")

    args = parser.parse_args(argv)
    try:
        profile = load_profile(args.profile_id)
        if args.command == "verify":
            result = verify_source(args.source_bin, args.patch, profile)
            print(json.dumps(result, indent=2))
            return 0
        manifest = load_manifest()
        if args.command == "extract":
            tools = ToolPaths(args.xdelta, args.dumpsxiso, args.bigtool, python=args.python, source_bigtool=args.source_bigtool)
            result = extract_source(args.source_bin, args.patch, args.work_dir, tools, profile, manifest)
            summary = {
                "patched_disc_sha256": sha256_file(result.patched_disc_path),
                "source_bigfile_entries": len(result.bigfile_entries),
                "track_pairs": len(manifest["tracks"]),
                "source_bigtool_sha256": sha256_file(args.source_bigtool or args.bigtool)
                if Path(args.source_bigtool or args.bigtool).is_file()
                else None,
                "source_bigtool_framework_sha256": sha256_file(
                    Path(args.source_bigtool or args.bigtool).with_name("CTRFramework.dll")
                )
                if Path(args.source_bigtool or args.bigtool).with_name("CTRFramework.dll").is_file()
                else None,
                "assets_root": str(result.assets_root),
                "work_dir": str(result.work_dir),
            }
            print(json.dumps(summary, indent=2))
            return 0
        tools = ToolPaths(args.xdelta, args.dumpsxiso, args.bigtool, args.mkpsxiso, args.python, args.source_bigtool)
        result = build_image(
            args.source_bin,
            args.patch,
            args.target_bin,
            args.output_dir,
            tools,
            profile,
            manifest,
            args.work_root,
        )
        print(json.dumps(result, indent=2))
        return 0
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"lrpg2 track import: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
