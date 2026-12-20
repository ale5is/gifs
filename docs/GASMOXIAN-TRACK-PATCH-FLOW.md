# Gasmoxian custom-track patch flow

This note records the source-backed procedure used by the original CTR-ModSDK
`PS1_TrackROM` example and how this repository adapts it for Gasmoxian online
play. It is deliberately specific to NTSC-U build 926.

## 1. What the original CTR-ModSDK patch does

The reference is `gasmoxian-upstream/mods/Levels/PS1_TrackROM` at the local
upstream checkout (`2772606`, branch `gasmoxian`). Its `buildList.txt`:

1. Replaces `LOAD_TenStages` in the executable with a custom loader.
2. Places one test LEV and VRM at BIGFILE indices 221 and 222, using the
   address `0x8009f6fc` for the test LEV.
3. Patches `LevInstDef_UnPack`, `UI_Map_DrawRawIcon`, and
   `RenderBucket_QueueLevInstances` because the test level's data/instances
   are not compatible with those retail paths.
4. Adds battle hooks and replaces two overlay-230 menu functions.

`LOAD_TenStages.c` intercepts the test level ID in stage 6, enqueues VRAM and
LEV resources, then stage 7 installs the resulting `Level*` and continues
normal initialization. This is a coordinated loader + resource + overlay
patch, not a file-copy-only operation. The sample is a raw one-track tester;
its fixed address and use of 221/222 must not be copied into Gasmoxian because
221/222 are retail resources in this project's image.

## 2. How this Gasmoxian port adapts that procedure

The project preserves the 608 retail BIGFILE entries and appends the two LGP
tracks as a pair of LEV/VRM records:

| Game level ID | Track | LEV entry | VRM entry |
|---:|---|---:|---:|
| 20 (`0x14`) | Hasty Hedges | 608 | 609 |
| 21 (`0x15`) | Wumpa World | 610 | 611 |

The LRGP2 import is a separate replacement layer over the same personalized
image. It maps 18 race IDs (0–17) to the existing retail pairs
`VRM/LEV = 0/1, 8/9, ..., 136/137`, and battle ID 18 to `VRM/LEV = 144/145`.
These are replacements in the 608-entry retail region, not new BIGFILE
entries. The LGP pairs at 608–611 remain protected and unchanged.

The implementation is split across these layers:

1. **Source assets:** `mods/Levels/PS1_TrackROM/Download-LgpTracks.ps1`
   verifies the clean NTSC-U BIN, full Lolo Racing GP XDELTA, reconstructed
   source image, BIGFILE and each 1P LEV/VRM asset. It checks embedded PSX
   relocation maps and eight distinct `DriverSpawn` positions. The proprietary
   patch and extracted assets remain local.
2. **BIGFILE patch:** `plugins/plugin.py` extracts the 608-entry retail
   BIGFILE, snapshots the retail entry hashes, appends the four LEV/VRM paths,
   rebuilds it, re-extracts the result and verifies indices 608–611. It also
   checks retail entries remain byte-identical except the intentionally rebuilt
   overlays 230 and 232.
3. **PS1 build:** `rebuild_PS1/main.c` includes the Gasmoxian-aware
   `mods/Levels/PS1_TrackROM/src/LOAD_TenStages.c`. `rebuild_PS1/buildList.txt`
   links the main executable and the separate `GASMODSC.BIN` module. The
   loader looks up all 21 custom records in stage 6, queues VRM before LEV,
   and allocates the LEV buffer from MEMPACK using the BIGFILE entry's actual
   size plus the asynchronous CD pump's extra chunk. It does not use the
   sample's fixed `0x80200000` destination.
4. **Level runtime:** the LEV callback applies its embedded pointer map before
   stage 7 publishes the level. The custom path keeps the normal asynchronous
   CD queue pump and the project-specific memory/PrimMem safeguards. Custom
   race levels receive the race clip/JIT path and eight distinct online spawn
   positions; the battle record retains `BATTLE_MODE` and four battle spawns.
5. **Menu:** `menu.c` renders the custom names in the existing three-page,
   eight-rows-per-page selector. The selected numeric level ID is retained in
   the shared lobby state.
6. **Network:** GClient sends that level ID in `CG_TRACK`; GServer records and
   broadcasts the same ID. Every participant therefore needs the same image
   and the same track package. The existing protocol carries the selected ID;
   it does not transfer track assets.

## 3. Registry contract implemented here

The registry is generated from two manifests with distinct storage contracts:

- `mods/Levels/PS1_TrackROM/tracks.manifest.json` describes the appended LGP
  tracks at entries 608–611.
- `tools/lrpg2_tracks/tracks.manifest.json` describes the 19 LRGP2 retail-slot
  replacements, their source hashes, candidate game IDs and race/battle mode.

Run `python tools/gasmoxian_tracks/generate_registry.py` after changing either
manifest; it generates `decompile/General/AltMods/Gasmoxian/custom_tracks_registry.h`.
CI runs the generator in `--check` mode and fails if the checked-in C header is
stale. `plugins/plugin.py` continues to consume the appended LGP manifest;
`tools/lrpg2_tracks/import_tracks.py` consumes the LRGP2 manifest.

`custom_tracks.h` builds its lookup table from the generated registry. Both
`menu.c` and the PS1 loader call `GASMOXIAN_FindCustomTrack()` instead of
maintaining separate `if/else` and offset calculations. `GASMOXIAN_IS_CUSTOM_TRACK()`
identifies all custom payloads; `GASMOXIAN_IS_CUSTOM_RACE_TRACK()` and
`GASMOXIAN_IS_CUSTOM_BATTLE_TRACK()` preserve mode-specific runtime behavior.
`states.c` selects `TIME_TRIAL` for custom race IDs and `BATTLE_MODE` for ID 18;
`hooks.c` keeps four battle spawn positions; `battle_runtime.c` applies its
time-trial hooks only to race tracks. This keeps the menu, loader, game mode and
spawn logic on one registry contract.

When a further track is approved, its change must be coordinated across:

1. A verified LEV/VRM pair and source provenance.
2. One manifest entry with a unique supported game ID, display name, explicit
   race/battle mode, BIGFILE indices, paths and verified hashes.
3. Regenerate `custom_tracks_registry.h`; the generator rejects duplicate IDs,
   paths and filenames, invalid hashes, and non-contiguous LEV/VRM append slots.
4. The correct packager consumes the manifest: the LGP packager appends its
   pair; the LRGP2 importer replaces its explicitly approved retail pair. No
   second Python list needs to be edited.
5. Runtime compatibility checks: pointer-map format, geometry/collision,
   navigation/checkpoints, texture references, spawn count, memory and clip
   buffer requirements.
6. Menu display and the online protocol's selected ID range. Do not advertise
   an ID until the loader and all clients can load the same payload.
7. Build-list/CI compilation, BIGFILE re-extraction, DuckStation load tests and
   a completed multi-client race.

The registry does not allocate IDs or BIGFILE slots automatically. Never
re-purpose retail overlays 221–224, shift existing BIGFILE entries, or change
IDs 20/21 and entries 608–611 as a side effect of adding another track.

## 4. LRGP2 source replacement and mode-aware registration

The approved LRGP2 design replaces 19 existing retail LEV/VRM pairs in a
personalized output image; it does not append 19 BIGFILE entries. The C
registry exposes 18 race candidates as IDs 0–17 and the Nitro Court battle map
as ID 18 with an explicit battle mode. IDs 20/21 and entries 608–611 remain the
existing Hasty/Wumpa LGP tracks. The source patch and extracted payloads are
separate local inputs and are not part of the LGP append-only package.

`tools/lrpg2_tracks/import_tracks.py build` implements the local packaging
sequence: hash-check retail BIN and source patch; reconstruct/extract all 19
source pairs; extract the separate personalized 612-entry Gasmoxian image;
snapshot its ordered entries; replace only the 38 manifest slots; rebuild
BIGFILE; repack BIN/CUE; then re-extract and compare every non-replaced entry,
all 38 replacement hashes, and protected entries 608–611. The clean source BIN,
source patch, and personalized target BIN are checked unchanged before the new
output directory is published. The display-name/payload mapping is still
inferred until runtime selection tests pass. See `tools/lrpg2_tracks/README.md`
for the exact command line and mapping caveats.

The target profile must pin `GASMODSC.BIN` by SHA-256. Its hash remains null
until CI compiles the mode-aware registry into the launcher module; the data
importer fails closed rather than accepting the older module.

## 5. Validation gates

- Python registry tests ensure IDs/names/LEV/VRM indices and the packager's
  entry order agree.
- BIGFILE tests prove appending is idempotent and retail records are protected.
- The PS1 workflow must compile/link both `mainc.bin` and `GASMODSC.bin` and
  enforce the module memory limit.
- Runtime is only proven when DuckStation visibly selects and loads each
  intended track; online support additionally requires two clients to select
  the same track and complete a race.
