# CTR LRPG2 DuckStation boot diagnostic — 2026-12-21

## Scope and outcome

This report records runtime checks for the locally generated `CTR-LRGP2-Gasmoxian.bin`. The image passes structural/import verification, but **no Gasmoxian menu, track selector, track load, or gameplay was reached**. All 19 display-name-to-payload mappings remain `inferred`.

The clean retail disc boots in the same DuckStation environment. Existing pre-LRPG2 Gasmoxian images and the isolated official XDELTA output also fail to reach the menu, so the observed failure is not isolated to the 38 LRPG2 BIGFILE replacements. The exact Gasmoxian startup root cause is still unknown.

## Reproducible environment

- DuckStation: `0.1-13173-gada626051` (`duckstation-qt-x64-ReleaseLTCG.exe`).
- Console/BIOS: NTSC-U, `SCPH-5501` BIOS.
- Host: AMD Ryzen 5 5600G, AMD Radeon(TM) Graphics, D3D11 hardware renderer.
- Profile copied into a temporary portable directory: 8 MiB PS1 RAM, 4x CPU overclock, shared-memory export enabled. A separate control attempt disabled overclock only in that disposable copy.
- The original `%LOCALAPPDATA%\DuckStation\settings.ini`, game profile, and original log were not edited. Each temporary DuckStation process was stopped; temporary portable copies were removed or scheduled for cleanup after the final process exited.

## Control and target results

| Disc | Launch conditions | Observed result |
|---|---|---|
| Clean retail `CTR - Crash Team Racing (USA).cue` | Same NTSC-U BIOS and 8 MiB/4x profile | Reached the visible `Sony Computer Entertainment America Presents` screen. Retail BIN SHA-256 matches the pinned source hash `F780BF2331476AABFC00772FA758B12DD95EBFBC907968132CBD3CDD4E2C07C0`. |
| Existing `CTR-Gasmoxian-LGP-Replace.cue` | No fastboot; 8 MiB/4x | Brief PlayStation logo fragment, then black screen; no Gasmoxian selector. |
| Existing `CTR-Gasmoxian-LGP.cue` | No fastboot; 8 MiB; overclock disabled in the disposable copy | Black screen; no selector or gameplay. |
| New `CTR-LRGP2-Gasmoxian.cue` | Fastboot; 8 MiB/4x | Black screen. The short captured log excerpt repeatedly reports `UnknownReadHandler` invalid word reads at `0xFFFF8888`, `0xFFFF888C`, and `0xFFFF88C8`, with `PC=0x80000080`. |
| New `CTR-LRGP2-Gasmoxian.cue` | No fastboot; 8 MiB/4x | PlayStation logo appeared, then black screen after approximately 28 seconds; no selector or gameplay. |
| New `CTR-LRGP2-Gasmoxian.cue` | No fastboot; 8 MiB; overclock disabled in the disposable copy | Black screen; disabling the 4x overclock did not change the result. |
| Isolated official XDELTA output `reference\CTR-Gasmoxian-Official.cue` | No fastboot; same BIOS and isolated profile | Black screen; no selector or gameplay. GDB Cause `0x80000428` decodes as Reserved Instruction (ExcCode 10) in a branch delay slot; boot diagnostic words at `0x8000C3F0..0x8000C3FC` remained zero. |

Local visual evidence is retained under the ignored plan workspace `.superpowers/sdd/2026-12-20-ctr-lrpg2-track-importer/`:

- `duckstation-retail-control.png`
- `duckstation-old-gasmoxian-control.png`
- `duckstation-old-gasmoxian-no-fastboot.png`
- `duckstation-old-gasmoxian-no-fastboot-later.png`
- `duckstation-gasmoxian-lgp-control.png`
- `duckstation-custom-no-fastboot.png`
- `duckstation-custom-no-fastboot-later.png`
- `duckstation-custom-no-overclock.png`
- `duckstation-official-patch-control.png`
- `duckstation-run3-log-excerpt.txt`

The original DuckStation log was preserved; only a bounded excerpt from the isolated run was retained in the plan workspace. The runaway temporary log was removed to recover disk space.

## Image integrity remains independently verified

- Output BIN: 617,992,704 bytes.
- Output BIN SHA-256: `363d96c22682016920e1d955446b2e6c93ce4f5099f87f74926a127e99d0ae7f`.
- Output CUE SHA-256: `abb57fd9af38e514b5beaf000fe28f0138dfa9a1b417b2cf1d7f448ae7afb1b5`.
- Target `GASMODSC.BIN` SHA-256: `2219acfc9735e0212f21febf20e1f1bb777aa892ffcc48d93cea3f0399d48470`.
- 612 BIGFILE entries; 38 approved LRGP2 payload entries replaced; 574 non-target entries verified unchanged; protected entries 608–611 verified.

These checks prove package integrity, not runtime compatibility.

## Diagnosis status

**Observed:** the clean retail disc reaches its boot logo in the same emulator/BIOS environment; multiple existing Gasmoxian-modified images, the isolated official XDELTA output, and the new LRPG2 image fail before the Gasmoxian menu. The failure persists without fastboot and without the 4x overclock. The official XDELTA control fails independently of our rebuilt BIGFILE/overlay image path.

### Live GDB state from the new 612-entry image

- `OnlineCTR.IsBootedPS1=1`; `GASMOXIAN_MAIN_DIAG=0xB0070019`: StateZero completed and the external module entry hook ran.
- `mainGameState=3`, `Loading.stage=7`, `gGT->levelID=0x26` (38).
- `load_inProgress=1`, `queueReady=0`, `queueLength=2`.
- `data.currSlot`: `LT_VRAM`, BIGFILE entry 539, size `0x38038` (113 sectors), destination `0x801E9248`; `ReadFileAsyncCallbackFuncPtr=0x800210D0`.
- Pending queue entries: 540 (`LT_DRAM`, LEV callback) and 541 (`LT_RAW`). `GASMOXIAN_STAGE7_DIAG` remained `0x01000002`, the stage-0 JIT marker; case 7 had not started.
- CP0: `PC=0x80000080` (exception vector), `Cause=0x3000042C` (ExcCode 11, Coprocessor Unusable, CE=3), `BadVAddr=0`. The GDB target does not expose EPC, so the exact offending instruction is not yet known. The `0xFFFF8888` reads are secondary exception-handler noise, not `BadVAddr`.

The isolated official XDELTA control instead reported `Cause=0x80000428` (ExcCode 10, Reserved Instruction, branch-delay bit set) before writing any Gasmoxian boot diagnostic markers. This is a separate failure signature and reinforces that the official patch itself also fails in this emulator test; it does not identify the faulting instruction.

### Confirmed loader race and local source fix

Static comparison against the retail/upstream queue pump found that `LOAD_A21_ReadFileASyncCallback` set `queueReady=1` immediately after a VRAM callback, while `LOAD_A37_NextQueuedFile` still needed to wait until `frameWhenLoadingFinished` was more than two frames old. This could start the next LEV slot early, overwrite `data.currSlot`, and let the old VRAM frame gate invoke the new slot callback and `MEMPACK_PopState` before its read completed. The same early-release implementation exists in older Gasmoxian builds, so this race predates LRPG2.

The local source fix now leaves `queueReady=3` while `frameWhenLoadingFinished` is nonzero; the existing two-frame gate in `LOAD_A37_NextQueuedFile` releases it to 1. Files without a frame gate still release immediately. This is a source-level fix with static-contract coverage, not yet a rebuilt or runtime-verified binary. It does not prove the first pending VRAM read or the separate COP3/Reserved-Instruction faults are resolved.

PSYQ LibRef 4.7 documents `CdReadSync(1)` as returning sectors remaining, 0 on completion, and -1 on error; the current polling condition matches that contract. The first async read live remaining value and the exact EPC/instruction remain unavailable.

Do not alter the LRPG2 slot mapping, promote any inferred mapping, or claim compatibility until the async read/exception path is traced, the official patch control is understood, and the menu plus individual track loads are visibly verified.