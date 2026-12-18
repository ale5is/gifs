import os
import shutil
import subprocess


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


def build(plugin_path: str, game_path: str, game_version: str) -> None:
    source_folder = os.path.join(game_path, "bigfile")
    file_list = os.path.join(game_path, "bigfile.txt")
    if not os.path.isdir(source_folder) or not os.path.isfile(file_list):
        raise FileNotFoundError("The working disc copy is missing bigfile/ or bigfile.txt.")

    # bigtool resolves paths from the current working directory. The toolchain
    # extracts into build/<disc>/, so mirror the archive folder temporarily.
    working_folder = os.path.join(os.getcwd(), "bigfile")
    if os.path.exists(working_folder):
        shutil.rmtree(working_folder)
    shutil.copytree(source_folder, working_folder)
    try:
        subprocess.run([_bigtool(plugin_path), file_list], check=True)
    finally:
        if os.path.isdir(working_folder):
            shutil.rmtree(working_folder)

    rebuilt_bigfile = os.path.join(game_path, "BIGFILE.BIG")
    if not os.path.isfile(rebuilt_bigfile) or os.path.getsize(rebuilt_bigfile) == 0:
        raise RuntimeError("CTR-tools did not rebuild BIGFILE.BIG; ISO creation is cancelled.")
