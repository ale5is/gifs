# LGP track port: source comparison and compatibility audit

## Scope

This project does **not** convert the complete Lolo Racing GP ROM into a Gasmoxian ROM. It ports two selected LGP 1P track asset pairs into the official Gasmoxian NTSC-U base:

- Hasty Hedges: 'island1/1P/data.lev' + 'data.vrm'
- Wumpa World: 'temple1/1P/data.lev' + 'data.vrm'

The LGP image is used as an asset source only. Its executable, audio, menu, and other track changes are not copied over the Gasmoxian image.

## What the full LGP patch actually changes

The pinned Lolo Racing GP XDELTA was applied to the verified NTSC-U original in a temporary directory. The output matched the pinned image size and SHA256. Both the LGP image and the official Gasmoxian image were then extracted with pydumpsxiso; their BIGFILEs were extracted with CTR-tools bigtool.

The comparison found:

- Both BIGFILEs contain 608 entries.
- 62 BIGFILE entries differ between the LGP image and the official Gasmoxian image.
- 33 of the 41 non-BIGFILE disc files differ.
- The differences include SCUS_944.26, sounds/kart.hwl, test.str, spyro2/demo2.str, XA segments, and many BIGFILE resources/overlays.
- The LGP image contains ALL.BIN; the official Gasmoxian image instead contains GASMODSC.BIN.

Therefore, using the LGP BIN as the base would replace or conflict with Gasmoxian's own executable/module, audio and network code. This port deliberately extracts only the four required LGP track assets and keeps the official Gasmoxian base.

## Asset structure verified

The selected LEVs are the actual LGP 1P variants, not generic Time Trial/AI variants. Each contains eight distinct Level.DriverSpawn positions. The records start at file offset 0x70 (4 + Level.DriverSpawn offset 0x6C) and are 12 bytes each.

Both files use an embedded PSX pointer map:

| LEV | File bytes | Level data bytes | Pointer-map bytes | Pointer entries | Distinct spawns |
|---|---:|---:|---:|---:|---:|
| Hasty Hedges | 1,154,660 | 1,054,996 | 99,656 | 24,914 | 8 |
| Wumpa World | 1,194,264 | 1,091,088 | 103,168 | 25,792 | 8 |

Every pointer-map entry is aligned and falls inside the LEV data range. The loader uses the normal DRAM queue and LOAD_DramFileCallback/LOAD_RunPtrMap path, so the embedded relocation table is applied before the LEV callback opens the loading gate. The custom loader queues the matching VRM and LEV from appended BIGFILE slots 609/608 or 611/610.

The extraction script now validates:

1. Pinned image, BIGFILE and asset SHA256/size.
2. LEV embedded-pointer-map flag and exact pointer-map extent.
3. Four-byte alignment and bounds of every relocation entry.
4. Eight unique spawn positions in the LEV header.

The hashes remain the primary provenance check; structural validation catches a wrong format or truncated/corrupt file even if a future source changes.

The previously tested image was not a valid LGP 1P build: its extracted BIGFILE entries 608-611 did not match the pinned LGP asset hashes, and all eight DriverSpawn positions in both extracted LEVs were (0,0,0). That image is retained only as debugging evidence and must not be used for another runtime test.

The current packager therefore verifies the **re-extracted final ISO**, not only the staging files: SYSTEM.CNF, SCUS_944.26, GASMODSC.BIN and BIGFILE.BIG must match the prepared disc tree; overlays 230/232 must match their prepared rebuilt bytes and differ from the official base; entries 608-611 must match the four pinned LGP 1P hashes.

## Reference implementation comparison

CTR-ModSDK's public mods/Levels/PS1_TrackROM sample is a coordinated patch, not merely a BIGFILE append. Its build list replaces LOAD_TenStages and also includes custom-track support such as driver-MPK selection, clip-buffer sizing, model lookup, and menu/overlay integration. Its clip_buffer.c returns 0x4000 for custom tracks.

This project already has its own Gasmoxian loader/menu/online-driver path and does not reuse the sample's single-track menu or its overlay slots 221/222. It appends resources after the 608 retail entries, preserving the retail 221-224 overlay slots. The sample's clip-buffer behavior was missing, however: the retail MainDB_GetClipSize default is 3000 words, while the sample reserves 0x4000 words for custom maps. MainDB_GetClipSize now returns 0x4000 only for Gasmoxian custom level IDs 20/21 and preserves all retail values for every other level.

At runtime, MainInit_JitPoolsNew allocates MainDB_GetClipSize(...) << 2 bytes per player. The custom-map setting therefore reserves 64 KiB per online player instead of the retail 12 KiB default. This is a compatibility allocation, not a graphics-quality or resolution reduction.

## Current loading path

1. Gasmoxian maps IDs 20/21 to appended LEV/VRM pairs 608/609 and 610/611.
2. Stage 6 enqueues VRM and LEV without a blocking VSync loop.
3. The DRAM callback applies the embedded PSX pointer map and publishes ptrLEV_DuringLoading.
4. Stage 7 validates the LEV pointer, assigns gGT->level1, and initializes Gasmoxian track state.
5. The eight DriverSpawn entries remain distinct for the eight online drivers.
6. The custom LEV destination is allocated from MEMPACK using the BIGFILE entry size, rounded to a CD sector and padded by one 64-sector chunk. This prevents the later eight-player JIT pools from overwriting a fixed address inside the heap. The allocation remains owned by the current level bookmark and is reclaimed by the next stage-0 PopToState.
7. JIT/clip buffers are initialized for the custom map; stage 8 restores the normal dynamic PrimMem allocation.

The PS1 build uses DuckStation's 8 MiB RAM configuration for the external Gasmoxian module, extended PrimMem region and eight-player runtime. Custom LEVs are no longer loaded at a hard-coded address.

## Tools and intended responsibilities

| Tool | Responsibility in this port |
|---|---|
| Lolo Racing GP full XDELTA | Reproducible source image for the exact 1P LEV/VRM assets |
| pydumpsxiso / pymkpsxiso | Extract/rebuild PS1 disc filesystem and BIN/CUE |
| CTR-tools bigtool | Extract/rebuild BIGFILE entries |
| CTR-ModSDK build tooling | Compile PS1 code/overlays and build-list sections |
| CrashTeamEditor | Author/edit LEV geometry, collision/BSP, checkpoints, spawns and route data |
| Blender / OBJ | Create or modify source geometry before LEV authoring |
| CTR-tools VRM/VRAM utilities | Prepare and inspect the VRM/TIM texture payloads |
| mkpsxiso | Rebuild the final disc image from the validated XML/filesystem |

The current LGP port consumes existing LEV/VRM files; it does not yet provide an end-to-end Blender-to-LEV map-authoring pipeline. A future original map must be validated for LEV structure, pointer map, eight spawn positions, checkpoints/restart points, collision/BSP, texture references and VRM before being added to BIGFILE.

## Verification status

The source-image comparison and LEV structural inspection are static checks. Python source tests and a successful MIPS link do not prove that the game reaches the Gasmoxian selector or that a race completes. Runtime validation remains separate and must include both custom maps and at least two clients.
