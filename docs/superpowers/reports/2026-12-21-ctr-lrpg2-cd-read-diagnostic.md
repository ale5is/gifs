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
