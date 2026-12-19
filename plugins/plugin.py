import os
import shutil
import subprocess
import tempfile
from pathlib import Path


BASE_BIGFILE_ENTRY_COUNT = 608
CUSTOM_TRACK_ENTRIES = (
    ("hastyhedges.lev", "levels\\tracks\\gasmoxian\\hastyhedges\\data.lev", "35604e3c299ad6dbb8e67eba43a659646a3cefc4ff80ba0005cd2074704edc51"),
    ("hastyhedges.vrm", "levels\\tracks\\gasmoxian\\hastyhedges\\data.vrm", "d58a44cb6e32d7a924ab55767b65006954d87fe0a0264dce2cbe7299c397afb8"),
    ("wumpaworld.lev", "levels\\tracks\\gasmoxian\\wumpaworld\\data.lev", "bbab52f2c65c9c1ad7b697e168013fd849d7fe6ae8f0911ae361999f7c37a132"),
    ("wumpaworld.vrm", "levels\\tracks\\gasmoxian\\wumpaworld\\data.vrm", "27fe7959a7798c42ead15015a78c9a38f3212507a154f66bec9bc79b79c11ca9"),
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
        if [lines[index].lower() for index in expected_tail] == [path.lower() for path in expected_paths]:
            extracted_paths = [verify_folder.joinpath(*path.split("\\")) for path in expected_paths]
        elif [lines[index].lower() for index in expected_tail] == [f"file_{index:04}.bin" for index in expected_tail]:
            # CTR-tools cannot identify the modified BIGFILE signature and
            # therefore names extracted entries generically. The index order
            # is still authoritative; verify the exact bytes at 608-611.
            extracted_paths = [verify_folder / f"file_{index:04}.bin" for index in expected_tail]
        else:
            raise RuntimeError("Rebuilt BIGFILE does not preserve the four custom track slots at indices 608-611.")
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
