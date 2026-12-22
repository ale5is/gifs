# LRPG2 CD-read stall diagnostic

Date: 2026-12-21

## Scope and image

- Reproduced with the isolated DuckStation portable profile and the rebuilt run225 LRPG2 image.
- Output BIN SHA-256: `363d96c22682016920e1d955446b2e6c93ce4f5099f87f74926a127e99d0ae7f`.
- The target is NTSC-U USA Retail. Use `symbols/syms926.txt`, not the JpnRetail `syms1111.txt`, for `sdata` addresses.

## Correct USA Retail runtime addresses

| Field | Address |
|---|---:|
| `sdata_static` | `0x8008CF6C` |
| `queueReady` | `0x8008D0A0` |
| `queueLength` | `0x8008D0A2` |
| `load_inProgress` | `0x8008D0A4` |
| `frameWhenLoadingFinished` | `0x8008D0A8` |
| `mainGameState` | `0x8008D0F4` |
| `Loading.stage` | `0x8008D0F8` |
| `ReadFileAsyncCallbackFuncPtr` | `0x8008D85C` |
| current `LoadQueueSlot` | `0x80083A3C` |
| queued slots | `0x80096344` |

The earlier probe of `0x800904A0` used a JpnRetail-derived address and is not evidence about the USA queue. Disregard the earlier interpretation that the queue had drained.

## Observed stage-7 state

At the captured stage-7 snapshot:

- `mainGameState = 3`, `Loading.stage = 7`.
- `queueReady = 0`, `queueLength = 2`, `load_inProgress = 1`, `frameWhenLoadingFinished = 0`.
- Current slot: subfile index `539`, type `LT_VRAM`, size `0x38038` bytes, destination `0x801E9248`, callback field null (the shared async callback is held separately in `sdata`).
- Queued slot 0: subfile `540`, type `LT_DRAM`, callback `0x80020D58`.
- Queued slot 1: subfile `541`, type `LT_RAW`, destination `0x801DD248`, callback `0x80020D7C`.
- `ReadFileAsyncCallbackFuncPtr = 0x800210D0`.

## CD poll observations

The USA symbol map places `CdReadSync` at `0x800770AC`. Breakpointing it showed that earlier queued files were progressing; the returned remaining-sector count decreased over successive polls. For current subfile `539`, the observed `CdReadSync(1)` return values included `64, 59, 54, ... 24, 19` (five sectors per poll). After the last observed value `19`, no further `CdReadSync` entry was observed during the next 15-second wait. A subsequent memory snapshot still showed subfile `539` active with `queueReady=0`, `queueLength=2`, and `load_inProgress=1`.

This establishes that the read had progressed into its first 64-sector chunk, but the callback/completion transition was not observed. It does **not** establish whether the CD subsystem stopped delivering progress, whether a later callback path ran, or whether another fault interrupted the loader.

The A21 queue-release fix is downstream of successful read completion. Since the captured read had not reached its callback, this run does not runtime-validate that fix either way.

## Exception-vector observations and limitations

- A breakpoint at `0x80000080` first stopped on a normal hardware interrupt (`Cause = 0x00000400`, exception code 0).
- The RAM vector stub at `0x80000080` jumps to the handler at low address `0x000027D0`.
- After allowing untraced execution, later snapshots showed the CPU at `0x80000080` with `Cause = 0x20040028` (reserved-instruction exception code 10, CE=2). A separate handler-side capture observed a fault at `0x000027EC`; that address is inside the exception handler and is a secondary handler failure, **not a verified original game fault PC**.
- The target XML omits CP0 EPC. A temporary MFC0 scratch probe can read EPC, but safely resuming the BIOS handler after that probe has not yet been demonstrated. Do not report the secondary handler PC as the original fault.

## Conclusion and next diagnostic

The reproducible blocker is still stage 7 with the 539 VRAM read pending and two queued files. The next run should instrument the CD completion path without replacing the interrupted PC or disturbing the BIOS exception context: capture `CdReadSync` return transitions and the A21 callback, then use DuckStation's native CPU trace/debugger or a non-invasive exception-context capture to obtain the first faulting instruction. No mapping can be runtime-verified until the selector is reached.

## Run225 first non-interrupt exception — fresh isolated process

The fresh run225 reproduction used the copied portable profile and image SHA-256 `8866F0C0002662C322694978688AC4F1410743A3EDF4CF827478158EB931E5A1`; it did not touch the separate pre-existing DuckStation process. The stage-7 state remained `queueReady=0`, `queueLength=2`, `load_inProgress=1`, current VRAM subfile 539, pending subfiles 540/541.

The first non-interrupt exception was captured before the exception handler could overwrite CP0 state:

- `EPC=0x80000114`
- `Cause=0x3000042C` — ExcCode 11 (Coprocessor Unusable), CE=3, branch-delay clear
- `BadVAddr=0`, `Status=0x40000404`
- GPR context: `RA=0x80077568`, `SP=0x8008BF88`, `GP=0x8008CF6C`, `FP=0x801FFFF0`

The GDB target XML does not expose EPC. A temporary MIPS probe (`MFC0` of EPC/Cause/BadVAddr/Status) successfully captured the CP0 values while saving/restoring `t0`, `t1`, PC, and the scratch memory ranges. It did not write CP0 state and left the CPU paused. The first EPC memory read returned `0xCCCCCCCC`, but a later read after the debugger disconnected and emulation resumed returned different bytes; the instruction bytes are therefore not treated as stable evidence. The EPC/Cause capture itself is reliable.

The saved return address and code at `0x80077520..0x80077568` show a call to `ReturnFromException` at `0x80080520`. This places the observed context in an exception/interrupt-return path, but does not yet prove whether the invalid EPC came from a corrupted return frame, a callback, or an earlier control-flow error. The next step is to capture the EPC before the CD interrupt/return path and trace the saved return frame; the `CdReadSync(1)` result of 19 sectors remaining remains the last observed progress value.

## Run226 import verification (separate from runtime)

The updated direct importer completed after supplying the pinned legacy `CTRFramework.dll` beside `bigtool-source.exe`. Output BIN SHA-256 `F4866BBCB5A61A8CC991E7F14C6D5EE474B17D2D88F4B623D097A5EB3450B63E`, size 617,992,704 bytes; CUE SHA-256 `ABB57FD9AF38E514B5BEAF000FE28F0138DFA9A1B417B2CF1D7F448AE7AFB1B5`. It verified 612 entries, 38 replacements, 574 unchanged non-target entries, and protected LGP entries 608–611. All 19 mappings remain inferred and the report says `not-tested-in-DuckStation`; this is not a runtime pass.

## Run226 runtime capture on the direct-import image

The run226 direct-import image (`F4866BBCB5A61A8CC991E7F14C6D5EE474B17D2D88F4B623D097A5EB3450B63E`) was tested in a fresh copied DuckStation profile. It reached the same stage-7 queue state and then stopped at `PC=0x80000080` with `EPC=0x80000094`, `Cause=0x3000042C`, `BadVAddr=0`, `Status=0x40000400`. This is `ExcCode=11` / `CE=3`, branch-delay clear. While the CPU was still paused, both cached and uncached reads at EPC returned `0xCCCCCCCC`. The handler-side registers again included `RA=0x80077568`, `SP=0x8008BF88`, `GP=0x8008CF6C`, `FP=0x801FFFF0`. Queue length was 2; current slot 539 was `LT_VRAM` (`0x38038` bytes, destination `0x801E9248`); callback pointer was `0x800210D0`.

This differs from run225's EPC (`0x80000114`) but repeats the COP3/CE3 failure in the low-RAM vector region. It is not yet clear whether the original fault is in the exception-vector stub, the saved interrupt context, or the return-frame preparation. The selector and a successful track load were not reached.

## Run227 path-length failure and direct importer pass

The full run227 builder passed base BIGFILE verification and removed the extracted disc intermediates, but the importer failed because the legacy extractor did not create `source-bigtool\bigfile.txt` under its deeply nested staging path. Running the same importer against the same source/target files and tools with a short work root succeeded. This isolates the second integration blocker to the legacy tool's Windows path handling rather than the source DLL or BIGFILE contents.

- Run227 target input SHA-256: `68FDE851236C5849FBE2FBAE7613645EE164DEF62FA5267053F8D85286C7D092`.
- Short-work-root output BIN SHA-256: `969509AA354DF8AE896CEE8811BC4E29187DED4765143849114D5B443BD39C78`.
- 612 entries / 38 replacements / 574 unchanged non-target entries; target module SHA-256 `627D26B7665A3AAF140E77A08251031063A41AE4938AB333F2202F31AF874A38`.
- Report remains `not-tested-in-DuckStation`; this output has not yet been run in the emulator.

The importer now stages with `--work-root` on the same filesystem as its final output. The launcher supplies a unique short `%TEMP%` directory and removes it after the attempt. Local tests pass (115 Python tests plus PowerShell contract/parse, Python compile, registry and diff checks); CI #228 and a full builder run remain pending.
