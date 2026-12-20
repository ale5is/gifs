import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path


RETAIL_BIGFILE_MANIFEST = ".ctr-gasmoxian-retail-bigfile.json"
# The PS1 buildList intentionally patches these retail overlays. All other
# retail BIGFILE records must remain byte-identical during custom-track insertion.
RETAIL_BIGFILE_PATCHED_INDICES = frozenset({230, 232})


def _load_track_package_manifest() -> tuple[int, tuple[tuple[str, str, str], ...]]:
    project_root = Path(__file__).resolve().parent.parent
    manifest_path = project_root / "mods" / "Levels" / "PS1_TrackROM" / "tracks.manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    if manifest.get("schema_version") != 1 or manifest.get("game") != "CTR-NTSC-U-SCUS-94426":
        raise RuntimeError(f"Unsupported Gasmoxian track manifest: {manifest_path}")
    base_count = manifest.get("base_bigfile_entry_count")
    tracks = manifest.get("tracks")
    if not isinstance(base_count, int) or base_count != 608 or not isinstance(tracks, list) or not tracks:
        raise RuntimeError(f"Invalid Gasmoxian track manifest: {manifest_path}")

    entries = []
    for index, track in enumerate(tracks):
        if not isinstance(track, dict):
            raise RuntimeError(f"Track manifest entry {index} is not an object.")
        expected_lev = base_count + (index * 2)
        if (
            track.get("lev_bigfile_index") != expected_lev
            or track.get("vrm_bigfile_index") != expected_lev + 1
        ):
            raise RuntimeError(f"Track {track.get('symbol', index)} has invalid appended BIGFILE indices.")
        for file_key, path_key, hash_key in (
            ("lev_file", "lev_bigfile_path", "lev_sha256"),
            ("vrm_file", "vrm_bigfile_path", "vrm_sha256"),
        ):
            filename = track.get(file_key)
            relative_path = track.get(path_key)
            digest = track.get(hash_key)
            if (
                not isinstance(filename, str)
                or Path(filename).name != filename
                or not isinstance(relative_path, str)
                or not relative_path
                or not isinstance(digest, str)
                or len(digest) != 64
                or any(character not in "0123456789abcdef" for character in digest)
                or any(part in ("", ".", "..") for part in relative_path.split("/"))
                or relative_path.startswith("/")
                or "\\" in relative_path
            ):
                raise RuntimeError(f"Track {track.get('symbol', index)} has invalid {file_key}/{path_key}/{hash_key} data.")
            entries.append((filename, relative_path.replace("/", "\\"), digest))
    return base_count, tuple(entries)


BASE_BIGFILE_ENTRY_COUNT, CUSTOM_TRACK_ENTRIES = _load_track_package_manifest()


def _sha256(path: Path) -> str:
    import hashlib

    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _track_sources(plugin_path: str) -> tuple[Path, ...]:
    project_root = Path(plugin_path).resolve().parent
    track_root = project_root / "mods" / "Levels" / "PS1_TrackROM" / "src" / "tracks"
    sources = []
    for filename, _, expected_hash in CUSTOM_TRACK_ENTRIES:
        source = track_root / filename
        if not source.is_file():
            raise FileNotFoundError(f"Required custom track asset is missing: {source}")
        actual_hash = _sha256(source)
        if actual_hash != expected_hash:
            raise RuntimeError(f"Custom track asset SHA256 mismatch for {filename}: {actual_hash}")
        sources.append(source)
    return tuple(sources)


def _ensure_custom_track_entries(game_path: str, plugin_path: str) -> list[str]:
    game_root = Path(game_path)
    bigfile_root = game_root / "bigfile"
    file_list = game_root / "bigfile.txt"
    if not bigfile_root.is_dir() or not file_list.is_file():
        raise FileNotFoundError("CTR BIGFILE extraction did not produce bigfile/ and bigfile.txt.")

    sources = _track_sources(plugin_path)
    lines = [line.strip() for line in file_list.read_text(encoding="utf-8-sig").splitlines() if line.strip()]
    expected_paths = [entry[1] for entry in CUSTOM_TRACK_ENTRIES]
    present = [index for index, line in enumerate(lines) if line.lower() in {path.lower() for path in expected_paths}]
    if present:
        if present != list(range(BASE_BIGFILE_ENTRY_COUNT, BASE_BIGFILE_ENTRY_COUNT + len(expected_paths))):
            raise RuntimeError("Custom track BIGFILE entries already exist outside the reserved appended slots; refusing to shift retail indices.")
        if [lines[index].lower() for index in present] != [path.lower() for path in expected_paths]:
            raise RuntimeError("Custom track BIGFILE entries are not in the required LEV/VRM order.")
    else:
        if len(lines) != BASE_BIGFILE_ENTRY_COUNT:
            raise RuntimeError(f"Unexpected NTSC-U BIGFILE entry count: expected {BASE_BIGFILE_ENTRY_COUNT}, found {len(lines)}.")
        lines.extend(expected_paths)

    for source, (_, relative_path, _) in zip(sources, CUSTOM_TRACK_ENTRIES):
        destination = bigfile_root.joinpath(*relative_path.split("\\"))
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, destination)
        if _sha256(destination) != _sha256(source):
            raise RuntimeError(f"Custom track asset copy verification failed: {relative_path}")

    file_list.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return lines


def _bigfile_entry_path(root: Path, entry: str) -> Path:
    return root.joinpath(*entry.replace("/", "\\").split("\\"))


def _capture_retail_bigfile_manifest(game_path: str) -> None:
    game_root = Path(game_path)
    bigfile_root = game_root / "bigfile"
    file_list = game_root / "bigfile.txt"
    if not bigfile_root.is_dir() or not file_list.is_file():
        raise FileNotFoundError("Cannot snapshot retail BIGFILE entries without bigfile/ and bigfile.txt.")

    lines = [line.strip() for line in file_list.read_text(encoding="utf-8-sig").splitlines() if line.strip()]
    if len(lines) < BASE_BIGFILE_ENTRY_COUNT:
        raise RuntimeError(f"Retail BIGFILE has only {len(lines)} entries; expected at least {BASE_BIGFILE_ENTRY_COUNT}.")

    entries = []
    for index, relative_path in enumerate(lines[:BASE_BIGFILE_ENTRY_COUNT]):
        source = _bigfile_entry_path(bigfile_root, relative_path)
        if source.is_file() and source.stat().st_size > 0:
            size = source.stat().st_size
            digest = _sha256(source)
        else:
            # bigtool represents zero-byte BIGFILE entries as missing files.
            size = 0
            digest = None
        entries.append({"index": index, "path": relative_path, "size": size, "sha256": digest})

    manifest = {
        "entry_count": BASE_BIGFILE_ENTRY_COUNT,
        "entries": entries,
    }
    (game_root / RETAIL_BIGFILE_MANIFEST).write_text(
        json.dumps(manifest, indent=2) + "\n",
        encoding="utf-8",
    )


def _verify_retail_bigfile_manifest(game_path: str, verify_root: Path, lines: list[str]) -> None:
    game_root = Path(game_path)
    manifest_path = game_root / RETAIL_BIGFILE_MANIFEST
    if not manifest_path.is_file():
        raise RuntimeError("Retail BIGFILE manifest is missing; refusing to accept an unverified rebuild.")

    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    entries = manifest.get("entries")
    if manifest.get("entry_count") != BASE_BIGFILE_ENTRY_COUNT or not isinstance(entries, list) or len(entries) != BASE_BIGFILE_ENTRY_COUNT:
        raise RuntimeError("Retail BIGFILE manifest is malformed or has the wrong entry count.")

    verify_folder = verify_root / "bigfile"
    for index, expected in enumerate(entries):
        expected_path = expected.get("path")
        if not isinstance(expected_path, str) or expected.get("index") != index:
            raise RuntimeError(f"Retail BIGFILE manifest has an invalid entry at index {index}.")
        # bigtool keeps the retail entry order but may rename every extracted
        # entry to file_XXXX.bin when the expanded BIGFILE signature is unknown.
        # The game addresses these records by index, so compare their bytes at
        # that index rather than relying on extraction-only filenames.
        extracted = _bigfile_entry_path(verify_folder, lines[index])
        if index in RETAIL_BIGFILE_PATCHED_INDICES:
            if expected.get("size", 0) > 0 and (not extracted.is_file() or extracted.stat().st_size == 0):
                raise RuntimeError(f"Patched retail overlay {index} is missing after BIGFILE rebuild: {expected_path}.")
            continue

        if extracted.is_file() and extracted.stat().st_size > 0:
            actual_size = extracted.stat().st_size
            actual_hash = _sha256(extracted)
        else:
            actual_size = 0
            actual_hash = None

        if actual_size != expected.get("size") or actual_hash != expected.get("sha256"):
            raise RuntimeError(f"Rebuilt retail BIGFILE entry {index} changed: {expected_path}.")


def _verify_rebuilt_bigfile(bigtool: str, game_path: str) -> None:
    game_root = Path(game_path)
    bigfile = game_root / "BIGFILE.BIG"
    if not bigfile.is_file() or bigfile.stat().st_size == 0:
        raise RuntimeError("CTR-tools did not rebuild BIGFILE.BIG; ISO creation is cancelled.")

    with tempfile.TemporaryDirectory(prefix="ctr-bigfile-verify-", dir=game_root) as temporary:
        verify_root = Path(temporary)
        shutil.copy2(bigfile, verify_root / "BIGFILE.BIG")
        subprocess.run([bigtool, "BIGFILE.BIG"], check=True, cwd=str(verify_root))
        verify_list = verify_root / "bigfile.txt"
        verify_folder = verify_root / "bigfile"
        if not verify_list.is_file() or not verify_folder.is_dir():
            raise RuntimeError("Re-extracting the rebuilt BIGFILE did not produce its entry list and files.")
        lines = [line.strip() for line in verify_list.read_text(encoding="utf-8-sig").splitlines() if line.strip()]
        expected_paths = [entry[1] for entry in CUSTOM_TRACK_ENTRIES]
        expected_tail = list(range(BASE_BIGFILE_ENTRY_COUNT, BASE_BIGFILE_ENTRY_COUNT + len(expected_paths)))
        if len(lines) != BASE_BIGFILE_ENTRY_COUNT + len(expected_paths):
            raise RuntimeError(f"Rebuilt BIGFILE has {len(lines)} entries; expected {BASE_BIGFILE_ENTRY_COUNT + len(expected_paths)}.")
        _verify_retail_bigfile_manifest(game_path, verify_root, lines)
        if [lines[index].lower() for index in expected_tail] == [path.lower() for path in expected_paths]:
            extracted_paths = [verify_folder.joinpath(*path.split("\\")) for path in expected_paths]
        elif [lines[index].lower() for index in expected_tail] == [f"file_{index:04}.bin" for index in expected_tail]:
            # CTR-tools cannot identify the modified BIGFILE signature and
            # therefore names extracted entries generically. The index order
            # is still authoritative; verify the exact bytes at the appended slots.
            extracted_paths = [verify_folder / f"file_{index:04}.bin" for index in expected_tail]
        else:
            raise RuntimeError(
                f"Rebuilt BIGFILE does not preserve custom track slots at indices "
                f"{BASE_BIGFILE_ENTRY_COUNT}-{BASE_BIGFILE_ENTRY_COUNT + len(expected_paths) - 1}."
            )
        for extracted, (_, _, expected_hash) in zip(extracted_paths, CUSTOM_TRACK_ENTRIES):
            if not extracted.is_file() or _sha256(extracted) != expected_hash:
                raise RuntimeError(f"Rebuilt BIGFILE failed the custom track content check: {extracted.name}")


def _bigtool(plugin_path: str) -> str:
    executable = os.path.join(plugin_path, "ctr-tools", "bigtool.exe")
    if not os.path.isfile(executable):
        raise FileNotFoundError(
            "CTR-tools bigtool.exe was not found. Put the x64 CTR-tools release in plugins/ctr-tools."
        )
    return executable


def extract(plugin_path: str, game_path: str, game_version: str) -> None:
    bigfile = os.path.join(game_path, "BIGFILE.BIG")
    if not os.path.isfile(bigfile):
        raise FileNotFoundError(f"The extracted game is missing {bigfile}")

    # bigtool resolves the input filename against its current directory and
    # ignores the directory portion of an absolute argument on Windows.
    subprocess.run([_bigtool(plugin_path), os.path.basename(bigfile)], check=True, cwd=game_path)

    extracted_folder = os.path.join(game_path, "bigfile")
    file_list = os.path.join(game_path, "bigfile.txt")
    if not os.path.isdir(extracted_folder) or not os.path.isfile(file_list):
        raise RuntimeError("CTR-tools did not produce the BIGFILE file list and extracted folder.")
    if game_version.lower() not in ("ntsc-u", "usa", "us"):
        raise RuntimeError(f"Custom Gasmoxian tracks are only mapped for NTSC-U (build 926), not {game_version}.")
    _capture_retail_bigfile_manifest(game_path)
    lines = _ensure_custom_track_entries(game_path, plugin_path)
    if len(lines) != BASE_BIGFILE_ENTRY_COUNT + len(CUSTOM_TRACK_ENTRIES):
        raise RuntimeError("Custom track BIGFILE insertion produced an unexpected entry count.")


def build(plugin_path: str, game_path: str, game_version: str) -> None:
    file_list = os.path.join(game_path, "bigfile.txt")
    if not os.path.isdir(os.path.join(game_path, "bigfile")) or not os.path.isfile(file_list):
        raise FileNotFoundError("The working disc copy is missing bigfile/ or bigfile.txt.")
    if game_version.lower() not in ("ntsc-u", "usa", "us"):
        raise RuntimeError(f"Custom Gasmoxian tracks are only mapped for NTSC-U (build 926), not {game_version}.")

    # bigtool resolves both the list and bigfile/ paths from cwd. Build in the
    # extracted disc folder so it writes the BIGFILE.BIG that the packager uses.
    lines = _ensure_custom_track_entries(game_path, plugin_path)
    if len(lines) != BASE_BIGFILE_ENTRY_COUNT + len(CUSTOM_TRACK_ENTRIES):
        raise RuntimeError("Custom track BIGFILE insertion produced an unexpected entry count.")
    subprocess.run([_bigtool(plugin_path), os.path.basename(file_list)], check=True, cwd=game_path)

    _verify_rebuilt_bigfile(_bigtool(plugin_path), game_path)
