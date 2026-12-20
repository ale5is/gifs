#!/usr/bin/env python3
"""Generate the PS1 C track registry from the shared track manifest."""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path, PurePosixPath


ROOT = Path(__file__).resolve().parents[2]
MANIFEST = ROOT / "mods" / "Levels" / "PS1_TrackROM" / "tracks.manifest.json"
LRPG2_MANIFEST = ROOT / "tools" / "lrpg2_tracks" / "tracks.manifest.json"
OUTPUT = ROOT / "decompile" / "General" / "AltMods" / "Gasmoxian" / "custom_tracks_registry.h"
SYMBOL_RE = re.compile(r"^GASMOXIAN_TRACK_[A-Z0-9_]+$")
HASH_RE = re.compile(r"^[0-9a-f]{64}$")
LRPG2_ID_RE = re.compile(r"^lrpg2-([0-9]{2})$")


def _safe_relative(value: object, field: str) -> str:
    if not isinstance(value, str) or not value or "\\" in value:
        raise ValueError(f"{field} must be a non-empty POSIX relative path")
    path = PurePosixPath(value)
    if path.is_absolute() or any(part in ("", ".", "..") for part in path.parts):
        raise ValueError(f"{field} is not a safe relative path: {value!r}")
    return value


def load_lrpg2_tracks(path: Path = LRPG2_MANIFEST) -> list[dict]:
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict) or data.get("schema_version") != 1:
        raise ValueError("unsupported LRGP2 track manifest schema")
    if data.get("game_id") != "SCUS-94426" or data.get("source_bigfile_entry_count") != 608:
        raise ValueError("LRGP2 manifest does not target the pinned NTSC-U retail BIGFILE")
    if data.get("target_profile_id") != "gasmoxian-lgp-612":
        raise ValueError("LRGP2 manifest does not target the personalized Gasmoxian image")
    tracks = data.get("tracks")
    if not isinstance(tracks, list) or len(tracks) != 19:
        raise ValueError("LRGP2 manifest must contain the 18 race tracks and one battle map")

    registry_tracks: list[dict] = []
    battle_count = 0
    seen_slots: set[int] = set()
    for ordinal, track in enumerate(tracks):
        if not isinstance(track, dict):
            raise ValueError(f"LRGP2 track {ordinal} must be an object")
        track_id = track.get("track_id")
        if not isinstance(track_id, str):
            raise ValueError(f"LRPG2 track {ordinal} has an invalid track ID")
        match = LRPG2_ID_RE.fullmatch(track_id)
        if match is None or int(match.group(1)) != ordinal:
            raise ValueError(f"LRGP2 track order/ID mismatch at record {ordinal}")
        logical_index = track.get("logical_track_index_candidate")
        level_id = track.get("game_level_id")
        if not isinstance(logical_index, int) or isinstance(logical_index, bool) or logical_index != ordinal:
            raise ValueError(f"LRPG2 logical index mismatch at record {ordinal}")
        if not isinstance(level_id, int) or isinstance(level_id, bool) or level_id != ordinal:
            raise ValueError(f"LRPG2 game-level ID candidate mismatch at record {ordinal}")
        mode = track.get("mode")
        if mode not in ("race", "battle"):
            raise ValueError(f"LRPG2 record {ordinal} has an invalid track mode")
        if mode == "battle" and (ordinal != 18 or level_id != 18):
            raise ValueError("only LRGP2 record 18 may be a battle map")
        if mode == "race" and not 0 <= level_id <= 17:
            raise ValueError(f"LRPG2 record {ordinal} is not a supported race track")
        status = track.get("mapping_status")
        if status not in ("inferred", "runtime-confirmed"):
            raise ValueError(f"LRPG2 record {ordinal} has invalid mapping status")
        name = track.get("display_name")
        if not isinstance(name, str) or not name or '"' in name or "\\" in name or not name.isascii():
            raise ValueError(f"LRPG2 record {ordinal} has an invalid C display name")

        lev_index = track.get("bigfile_entry_index_0based")
        vrm_index = track.get("vrm_entry_index_0based")
        expected_lev = 1 + (ordinal * 8)
        if lev_index != expected_lev or vrm_index != expected_lev - 1:
            raise ValueError(f"LRPG2 record {ordinal} must use retail VRM/LEV entries {expected_lev - 1}/{expected_lev}")
        for slot in (lev_index, vrm_index):
            if not isinstance(slot, int) or isinstance(slot, bool) or not 0 <= slot < 608:
                raise ValueError(f"LRPG2 record {ordinal} has an invalid retail BIGFILE index")
            if slot in seen_slots:
                raise ValueError(f"duplicate LRGP2 retail BIGFILE slot {slot}")
            seen_slots.add(slot)

        for kind in ("lev", "vrm"):
            info = track.get(kind)
            if not isinstance(info, dict):
                raise ValueError(f"LRPG2 record {ordinal} is missing {kind.upper()} metadata")
            package_path = _safe_relative(info.get("package_path"), f"LRGP2 {kind} package path")
            if not package_path.startswith("tracks/"):
                raise ValueError(f"LRGP2 {kind.upper()} package path must be under tracks/")
            size = info.get("size")
            digest = info.get("sha256")
            if not isinstance(size, int) or isinstance(size, bool) or size <= 0:
                raise ValueError(f"LRGP2 {kind.upper()} size is invalid at record {ordinal}")
            if kind == "lev" and size > 0x00200000:
                raise ValueError(f"LRGP2 LEV at record {ordinal} exceeds the custom loader's 2 MiB limit")
            if not isinstance(digest, str) or not HASH_RE.fullmatch(digest):
                raise ValueError(f"LRGP2 {kind.upper()} SHA-256 is invalid at record {ordinal}")

        if mode == "battle":
            battle_count += 1

        symbol = f"GASMOXIAN_TRACK_LRPG2_{ordinal:02d}"
        registry_tracks.append(
            {
                "symbol": symbol,
                "level_id": level_id,
                "display_name": name,
                "lev_bigfile_index": lev_index,
                "vrm_bigfile_index": vrm_index,
                "mode": mode,
                "lev_size": track["lev"]["size"],
                "vrm_size": track["vrm"]["size"],
                "mapping_status": status,
            }
        )

    if len(registry_tracks) != 19 or battle_count != 1:
        raise ValueError("LRGP2 registry requires exactly 18 race tracks and one battle map")
    return registry_tracks


def load_manifest(path: Path = MANIFEST) -> dict:
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError("track manifest root must be an object")
    if data.get("schema_version") != 1 or data.get("game") != "CTR-NTSC-U-SCUS-94426":
        raise ValueError("unsupported track manifest schema or game profile")
    base_count = data.get("base_bigfile_entry_count")
    tracks = data.get("tracks")
    if not isinstance(base_count, int) or base_count != 608:
        raise ValueError("Gasmoxian NTSC-U requires exactly 608 retail BIGFILE entries")
    if not isinstance(tracks, list) or not tracks:
        raise ValueError("track manifest must contain at least one track")

    ids: set[int] = set()
    symbols: set[str] = set()
    slots: set[int] = set()
    paths: set[str] = set()
    filenames: set[str] = set()
    for index, track in enumerate(tracks):
        if not isinstance(track, dict):
            raise ValueError(f"track {index} must be an object")
        symbol = track.get("symbol")
        level_id = track.get("level_id")
        if not isinstance(symbol, str) or not SYMBOL_RE.fullmatch(symbol) or symbol in symbols:
            raise ValueError(f"track {index} has an invalid or duplicate C symbol")
        if not isinstance(level_id, int) or not 0 <= level_id <= 31 or level_id in ids:
            raise ValueError(f"track {index} has an invalid or duplicate 5-bit game level ID")
        mode = track.get("mode")
        if mode not in ("race", "battle"):
            raise ValueError(f"track {index} has an invalid custom track mode")
        name = track.get("display_name")
        if not isinstance(name, str) or not name or '"' in name or "\\" in name:
            raise ValueError(f"track {index} has an invalid display name")
        lev_index = track.get("lev_bigfile_index")
        vrm_index = track.get("vrm_bigfile_index")
        expected_lev = base_count + (index * 2)
        if lev_index != expected_lev or vrm_index != expected_lev + 1:
            raise ValueError(f"track {index} must occupy the next contiguous LEV/VRM pair {expected_lev}/{expected_lev + 1}")
        for slot in (lev_index, vrm_index):
            if slot in slots:
                raise ValueError(f"duplicate BIGFILE slot {slot}")
            slots.add(slot)
        for file_field, path_field, hash_field in (
            ("lev_file", "lev_bigfile_path", "lev_sha256"),
            ("vrm_file", "vrm_bigfile_path", "vrm_sha256"),
        ):
            filename = track.get(file_field)
            if not isinstance(filename, str) or not filename or Path(filename).name != filename or filename in filenames:
                raise ValueError(f"track {index} has an invalid or duplicate {file_field}")
            relative_path = _safe_relative(track.get(path_field), path_field)
            digest = track.get(hash_field)
            if not isinstance(digest, str) or not HASH_RE.fullmatch(digest):
                raise ValueError(f"track {index} has an invalid {hash_field}")
            if relative_path in paths:
                raise ValueError(f"duplicate BIGFILE path {relative_path}")
            filenames.add(filename)
            paths.add(relative_path)
        ids.add(level_id)
        symbols.add(symbol)
    # The appended LGP entries and LRGP2's retail replacements are two distinct
    # storage schemes. Merge only their C registry records; the BIGFILE
    # packager continues to consume the original two-track manifest unchanged.
    if Path(path).resolve() == MANIFEST.resolve():
        lrpg2_tracks = load_lrpg2_tracks()
        all_tracks = lrpg2_tracks + tracks
        all_ids: set[int] = set()
        all_slots: set[int] = set()
        for track in all_tracks:
            if track["level_id"] in all_ids:
                raise ValueError(f"duplicate Gasmoxian custom track level ID {track['level_id']}")
            all_ids.add(track["level_id"])
            for slot in (track["lev_bigfile_index"], track["vrm_bigfile_index"]):
                if slot in all_slots:
                    raise ValueError(f"duplicate Gasmoxian custom track BIGFILE slot {slot}")
                all_slots.add(slot)
        data = dict(data)
        data["tracks"] = all_tracks
    return data


def render_header(data: dict) -> str:
    tracks = data["tracks"]
    lines = [
        "#ifndef GASMOXIAN_CUSTOM_TRACKS_REGISTRY_H",
        "#define GASMOXIAN_CUSTOM_TRACKS_REGISTRY_H",
        "",
        "// Generated from the Gasmoxian append and LRGP2 retail-replacement manifests.",
        "// Do not edit this file directly; run tools/gasmoxian_tracks/generate_registry.py.",
        "// LRGP2 IDs 0-17 are race tracks; ID 18 is a battle map with mode-aware loading.",
    ]
    for track in tracks:
        lines.append(f"#define {track['symbol']} 0x{track['level_id']:02X}")
    lines.extend(["", "#define GASMOXIAN_CUSTOM_TRACK_LIST(X) \\"])
    for index, track in enumerate(tracks):
        suffix = " \\" if index < len(tracks) - 1 else ""
        mode = "GASMOXIAN_TRACK_MODE_BATTLE" if track["mode"] == "battle" else "GASMOXIAN_TRACK_MODE_RACE"
        lines.append(
            f"\tX({track['symbol']}, {track['lev_bigfile_index']}, "
            f"{track['vrm_bigfile_index']}, \"{track['display_name']}\", {mode}){suffix}"
        )
    lines.extend(["", "#endif", ""])
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="fail if the generated C header is stale")
    args = parser.parse_args()
    try:
        generated = render_header(load_manifest())
    except (OSError, json.JSONDecodeError, ValueError) as error:
        print(f"track registry: {error}", file=sys.stderr)
        return 2
    if args.check:
        if not OUTPUT.is_file() or OUTPUT.read_text(encoding="utf-8") != generated:
            print(f"track registry header is stale: {OUTPUT}", file=sys.stderr)
            return 1
        print("Gasmoxian track registry is up to date.")
        return 0
    OUTPUT.write_text(generated, encoding="utf-8", newline="\n")
    print(f"Generated {OUTPUT.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
