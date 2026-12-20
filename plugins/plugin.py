import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path


BASE_BIGFILE_ENTRY_COUNT = 608
RETAIL_BIGFILE_MANIFEST = ".ctr-gasmoxian-retail-bigfile.json"
# The PS1 buildList intentionally patches these retail overlays. The four
# LGP replacement records are also allowed to differ; all other retail
# BIGFILE entries must remain byte-identical.
RETAIL_BIGFILE_PATCHED_INDICES = frozenset({24, 25, 32, 33, 230, 232})

# (retail BIGFILE index, local source filename, retail BIGFILE path, SHA256)
# CTR's 1P order is VRM then LEV. Keep the retail paths and indices unchanged.
LGP_REPLACEMENT_ENTRIES = (
    (24, "hastyhedges.vrm", "levels\\tracks\\island1\\1P\\data.vrm", "6dc4dfbce2ba1f380ec80fc1ef97aa7f0d0980885888a4e780ac0f7825c11cbb"),
    (25, "hastyhedges.lev", "levels\\tracks\\island1\\1P\\data.lev", "cb3f11a9e457e92cd118d28661923291e65c980b0f757a164ff71aa4425add0a"),
    (32, "wumpaworld.vrm", "levels\\tracks\\temple1\\1P\\data.vrm", "161262f9ebc8b306e3d8fd83eeb66d427e438a9efe7e1fda672142a806651ea5"),
    (33, "wumpaworld.lev", "levels\\tracks\\temple1\\1P\\data.lev", "a0d91706532b52ea177505b5e5d575f3270b78621caeaf7871e885cc80bda647"),
)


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
    for _, filename, _, expected_hash in LGP_REPLACEMENT_ENTRIES:
        source = track_root / filename
        if not source.is_file():
            raise FileNotFoundError(f"Required LGP replacement asset is missing: {source}")
        actual_hash = _sha256(source)
        if actual_hash != expected_hash:
            raise RuntimeError(f"LGP replacement asset SHA256 mismatch for {filename}: {actual_hash}")
        sources.append(source)
    return tuple(sources)


def _bigfile_entry_path(root: Path, entry: str) -> Path:
    return root.joinpath(*entry.replace("/", "\\").split("\\"))


def _ensure_lgp_replacement_entries(game_path: str, plugin_path: str) -> list[str]:
    game_root = Path(game_path)
    bigfile_root = game_root / "bigfile"
    file_list = game_root / "bigfile.txt"
    if not bigfile_root.is_dir() or not file_list.is_file():
        raise FileNotFoundError("CTR BIGFILE extraction did not produce bigfile/ and bigfile.txt.")

    sources = _track_sources(plugin_path)
    lines = [line.strip() for line in file_list.read_text(encoding="utf-8-sig").splitlines() if line.strip()]
    if len(lines) != BASE_BIGFILE_ENTRY_COUNT:
        raise RuntimeError(f"Replacement experiment requires exactly {BASE_BIGFILE_ENTRY_COUNT} retail entries; found {len(lines)}.")

    for source, (index, filename, relative_path, expected_hash) in zip(sources, LGP_REPLACEMENT_ENTRIES):
        if lines[index].lower() != relative_path.lower():
            raise RuntimeError(
                f"Retail BIGFILE index {index} is {lines[index]!r}, expected {relative_path!r}; refusing to replace an unknown slot."
            )
        destination = _bigfile_entry_path(bigfile_root, relative_path)
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, destination)
        if _sha256(destination) != expected_hash:
            raise RuntimeError(f"LGP replacement copy verification failed: {filename}")

    file_list.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return lines


def _capture_retail_bigfile_manifest(game_path: str) -> None:
    game_root = Path(game_path)
    bigfile_root = game_root / "bigfile"
    file_list = game_root / "bigfile.txt"
    if not bigfile_root.is_dir() or not file_list.is_file():
        raise FileNotFoundError("Cannot snapshot retail BIGFILE entries without bigfile/ and bigfile.txt.")

    lines = [line.strip() for line in file_list.read_text(encoding="utf-8-sig").splitlines() if line.strip()]
    if len(lines) != BASE_BIGFILE_ENTRY_COUNT:
        raise RuntimeError(f"Retail BIGFILE has {len(lines)} entries; expected exactly {BASE_BIGFILE_ENTRY_COUNT}.")

    entries = []
    for index, relative_path in enumerate(lines):
        source = _bigfile_entry_path(bigfile_root, relative_path)
        if source.is_file() and source.stat().st_size > 0:
            size = source.stat().st_size
            digest = _sha256(source)
        else:
            size = 0
            digest = None
        entries.append({"index": index, "path": relative_path, "size": size, "sha256": digest})

    manifest = {"entry_count": BASE_BIGFILE_ENTRY_COUNT, "entries": entries}
    (game_root / RETAIL_BIGFILE_MANIFEST).write_text(
        json.dumps(manifest, indent=2) + "\n", encoding="utf-8"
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
        # These indices are intentionally rebuilt: 24/25 and 32/33 are the
        # two 1P LGP pairs; 230/232 are the PS1 overlays patched by buildList.
        if index in RETAIL_BIGFILE_PATCHED_INDICES:
            continue

        extracted = _bigfile_entry_path(verify_folder, lines[index])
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
        if len(lines) != BASE_BIGFILE_ENTRY_COUNT:
            raise RuntimeError(f"Rebuilt BIGFILE has {len(lines)} entries; expected {BASE_BIGFILE_ENTRY_COUNT}.")
        _verify_retail_bigfile_manifest(game_path, verify_root, lines)

        exact_paths = all(lines[index].lower() == path.lower() for (index, _, path, _) in LGP_REPLACEMENT_ENTRIES)
        generic_paths = all(lines[index].lower() == f"file_{index:04}.bin" for index, _, _, _ in LGP_REPLACEMENT_ENTRIES)
        if not exact_paths and not generic_paths:
            raise RuntimeError("Rebuilt BIGFILE changed the retail index order for the LGP replacement slots.")

        for index, filename, _, expected_hash in LGP_REPLACEMENT_ENTRIES:
            extracted = _bigfile_entry_path(verify_folder, lines[index])
            if not extracted.is_file() or _sha256(extracted) != expected_hash:
                raise RuntimeError(f"Rebuilt BIGFILE failed the LGP replacement content check at index {index}: {filename}")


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

    subprocess.run([_bigtool(plugin_path), os.path.basename(bigfile)], check=True, cwd=game_path)
    extracted_folder = os.path.join(game_path, "bigfile")
    file_list = os.path.join(game_path, "bigfile.txt")
    if not os.path.isdir(extracted_folder) or not os.path.isfile(file_list):
        raise RuntimeError("CTR-tools did not produce the BIGFILE file list and extracted folder.")
    if game_version.lower() not in ("ntsc-u", "usa", "us"):
        raise RuntimeError(f"LGP replacement experiment is only mapped for NTSC-U (build 926), not {game_version}.")
    _capture_retail_bigfile_manifest(game_path)
    lines = _ensure_lgp_replacement_entries(game_path, plugin_path)
    if len(lines) != BASE_BIGFILE_ENTRY_COUNT:
        raise RuntimeError("LGP replacement changed the retail BIGFILE entry count.")


def build(plugin_path: str, game_path: str, game_version: str) -> None:
    file_list = os.path.join(game_path, "bigfile.txt")
    if not os.path.isdir(os.path.join(game_path, "bigfile")) or not os.path.isfile(file_list):
        raise FileNotFoundError("The working disc copy is missing bigfile/ or bigfile.txt.")
    if game_version.lower() not in ("ntsc-u", "usa", "us"):
        raise RuntimeError(f"LGP replacement experiment is only mapped for NTSC-U (build 926), not {game_version}.")

    lines = _ensure_lgp_replacement_entries(game_path, plugin_path)
    if len(lines) != BASE_BIGFILE_ENTRY_COUNT:
        raise RuntimeError("LGP replacement must preserve all 608 retail BIGFILE records.")
    subprocess.run([_bigtool(plugin_path), os.path.basename(file_list)], check=True, cwd=game_path)
    _verify_rebuilt_bigfile(_bigtool(plugin_path), game_path)
