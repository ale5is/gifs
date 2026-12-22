# LRGP2 track import

This is a local-only importer for the 19 LEV/VRM pairs reconstructed from the
pinned NTSC-U `NEWUPDATE.xdelta`. It reuses the Gasmoxian custom loader and
registry; it does not replace the Gasmoxian executable or `GASMODSC.BIN` with
LRGP2 code.

## Relationship to the original CTR-ModSDK / Gasmoxian patch

The upstream `mods/Levels/PS1_TrackROM` example is a coordinated PS1 patch, not
a file-copy recipe. Its `buildList.txt` replaces `LOAD_TenStages`, supplies a
test LEV/VRM pair, changes incompatible LEV instance/render paths, adds battle
hooks, and replaces overlay-230 menu functions. Its test payload uses fixed
BIGFILE entries 221/222 and a fixed RAM address; neither is reusable for this
project because those BIGFILE entries are retail overlays and the fixed
address is not safe for the Gasmoxian runtime.

The existing Gasmoxian port already has a registry-driven loader and menu for
Hasty Hedges/Wumpa World (level IDs 20/21, BIGFILE entries 608–611). The merged
registry now also maps LRGP2 IDs 0–17 to 18 race tracks and ID 18 to its battle
map. Race/battle mode is explicit in the C registry: race tracks use the
synchronized Time Trial path; the battle map keeps `BATTLE_MODE` and four
battle spawn positions. The LRGP2 payloads replace 19 existing retail LEV/VRM
pairs; they do not append BIGFILE entries or shift the existing LGP entries.

`tools/gasmoxian_tracks/generate_registry.py` combines the original appended
LGP manifest and this LRGP2 manifest into `custom_tracks_registry.h`. The
loader, menu and mode-specific runtime hooks all consume that same registry.
The battle map is not treated as a race, and the existing IDs 20/21 and entries
608–611 remain unchanged.

## Build a local image

Required inputs:

- The clean NTSC-U `SCUS-94426` BIN matching the pinned source hash.
- Its matching `NEWUPDATE.xdelta`.
- A separate personalized Gasmoxian BIN with 612 BIGFILE entries and the
  pinned Hasty Hedges/Wumpa World hashes at entries 608–611, built with the
  mode-aware registry generated from both manifests. `source_profiles.json`
  pins the `GASMODSC.BIN` SHA-256 produced by the mode-aware CI build; the
  builder refuses target images carrying an older module.
- XDelta3, two CTR-tools `bigtool` executables, and mkpsxiso. The LRPG2 source
  BIGFILE requires the pinned legacy tool (`source.bigtool_sha256`); the
  pinned legacy `CTRFramework.dll` assembly must be in the same directory as
  `bigtool-source.exe` (`source.bigtool_framework_sha256`). The personalized
  Gasmoxian target uses the pinned CTR-tools r14 tool
  (`target.bigtool_sha256`). The launcher package preserves the legacy binary
  and its companion assembly as `tools/lrpg2_tracks/bin/bigtool-source.exe` and
  `tools/lrpg2_tracks/bin/CTRFramework.dll` before installing r14 over the
  normal plugin path. Disc extraction can use either `dumpsxiso.exe` or the
  launcher's bundled Python plus its `pydumpsxiso` extension.

First verify and extract the source pairs:

```powershell
python tools/lrpg2_tracks/import_tracks.py verify `
  --source-bin "<retail-ctr.bin>" `
  --patch "<NEWUPDATE.xdelta>"

python tools/lrpg2_tracks/import_tracks.py extract `
  --source-bin "<retail-ctr.bin>" `
  --patch "<NEWUPDATE.xdelta>" `
  --work-dir "<new-empty-work-directory>" `
  --xdelta "<xdelta3.exe>" `
  --python "<launcher-python.exe>" `
  --source-bigtool "<legacy-bigtool.exe>" `
  --bigtool "<bigtool.exe>"
```

Then build into a new output directory:

```powershell
python tools/lrpg2_tracks/import_tracks.py build `
  --source-bin "<retail-ctr.bin>" `
  --patch "<NEWUPDATE.xdelta>" `
  --target-bin "<personalized-gasmoxian.bin>" `
  --output-dir "<new-output-directory>" `
  --xdelta "<xdelta3.exe>" `
  --python "<launcher-python.exe>" `
  --source-bigtool "<legacy-bigtool.exe>" `
  --bigtool "<bigtool.exe>" `
  --mkpsxiso "<mkpsxiso.exe>"
```

The builder refuses an existing output directory and refuses identical source
and target BIN paths. It reconstructs the source in scratch space, validates
all 19 pairs, extracts the separate target, snapshots its 612 entries, replaces
only the manifest's 38 approved slots, rebuilds BIGFILE, repacks BIN/CUE, then
re-extracts the finished image. It compares every non-replaced BIGFILE entry
by index and hash, checks all 38 replacement hashes, and checks the four
protected LGP entries. It also verifies that the input BINs and patch did not
change. The output directory contains only the BIN, CUE, and `import-report.json`;
copyrighted track assets and temporary disc files are not included.
Use `--work-root` for a short temporary directory on the same filesystem as
`--output-dir`; this keeps the legacy Windows bigtool's intermediate paths
below MAX_PATH. The launcher creates and removes a unique work root per build.

## Mapping status

The source pair hashes, embedded LEV pointer maps, eight distinct spawn
positions, and two-page 16-bpp VRM TIM layouts are validated. Static game code
maps LEV entries `1, 9, ..., 137` to race IDs `0–17`; entry `145` maps to battle
ID 18 and is kept in `BATTLE_MODE`. The display-name-to-payload mapping remains
`inferred` until each race and the battle map are visibly selected and loaded
in DuckStation. Do not promote a mapping or claim a completed race from parser
or BIGFILE verification alone.
