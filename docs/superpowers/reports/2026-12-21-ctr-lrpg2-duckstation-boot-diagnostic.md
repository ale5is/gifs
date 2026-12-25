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

- `OnlineCTR.IsBootedPS1=1` is set by `octr_entryHook` (`hooks.c:50`); `GASMOXIAN_MAIN_DIAG=0xB0070010` is written after that hook returns (`MainMain.c:724`); `GASMOXIAN_MAIN_DIAG=0xB0070019` is a later marker after the initial synchronous `shared.vrm` load (`MainMain.c:952-954`), not a StateZero marker.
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

## Run225 rebuild and current runtime status — 2026-12-21

The register snapshot and image hashes above belong to the earlier pre-run225 image. They must not be reused as the state of the new build.

- GitHub Actions run `50927856741` (#225), commit `d4ccc51`, compiled/linked the MIPS PS1 code, built GClient/GServer and published the Windows x64 launcher package.
- The source fix for the VRAM callback queue gate is included in this package. While `frameWhenLoadingFinished` is nonzero, the callback leaves `queueReady=3`; `LOAD_A37_NextQueuedFile` releases it to `1` after the existing two-frame gate. This is now compiled, but its runtime effect still requires GDB confirmation.
- Base Gasmoxian+LGP image: 610,127,616 bytes, SHA256 `2F53DA9AD76FB77E81A5061F567E26526CB150CF3E6FE1C9A6EE7A915560B048`. Verification: 606 retail entries unchanged, overlays 230/232 rebuilt, four LGP assets appended at 608-611; original retail BIN hash remained unchanged.
- Second-stage LRPG2 image: 617,992,704 bytes, SHA256 `8866F0C0002662C322694978688AC4F1410743A3EDF4CF827478158EB931E5A1`. Verification: 612 entries, 38 LRPG2 replacements, 574 non-target entries unchanged, and protected LGP entries 608-611 unchanged.
- The run225 module is 576,812 bytes, SHA256 `627D26B7665A3AAF140E77A08251031063A41AE4938AB333F2202F31AF874A38`, matching the target module pin in `source_profiles.json`.
- Local validation: 110/110 Python tests and seven PowerShell contract tests passed.
- A DuckStation 0.1.13282 process has been opened on `CTR-LRGP2-Gasmoxian-run225.cue` with the SCPH-5501 BIOS, 8 MiB RAM, 4x overclock, shared-memory export and GDB server port 19000. No new GDB snapshot, visible selector, track-load result or completed race has been recorded here yet. The run225 process was left untouched while this report was updated.

The run225 import report still marks all 19 LRPG2 display-name/payload mappings as `inferred`. At the time run225 was built, the launcher constructor still produced only the LGP intermediate image; the second stage was invoked separately. The source integration described below was added after this run and has not yet been built or runtime-tested.

## Launcher integration correction — source changes pending end-to-end test

The default build path now accepts a user-supplied `NEWUPDATE.xdelta`, validates it against `source_profiles.json` before preparing the toolchain, verifies the 21-track `GASMODSC.BIN` hash, and invokes `tools/lrpg2_tracks/import_tracks.py build` after the existing Gasmoxian+LGP base verification. It publishes only the LRPG2 BIN/CUE plus a copied import report; the patch itself is never packaged or redistributed.

The WinForms launcher now has a patch picker and persists its path. `Get-VerifiedBuildResult` rejects old LGP-only `last-build.json` records and validates the import report hash, source/patch/module/output hashes, 612-entry count, 38 replacements, 574 non-target entries, and protected LGP slots 608-611 before PLAY. The builder clears stale `last-build.json` before every attempt so a missing/wrong patch cannot leave an old result playable.

The new PowerShell contract test covers UI forwarding, early patch validation, importer argument wiring, report verification, and the PLAY gate. Remaining validation: run all local suites, test missing/wrong patch fail-closed in an isolated `LOCALAPPDATA`, then execute a full launcher build with the real local patch and compare its final BIN hash with run225. This source change does not alter the already-running run225 DuckStation process or its old launcher package.

The earlier `Cause=0x3000042C` / `PC=0x80000080` observation belongs to the older image and is not evidence that the run225 queue fix failed. Capture fresh registers and queue state from the run225 process before drawing that conclusion.

## Run225 first-exception capture — fresh isolated reproduction

This capture used a **new DuckStation process** on a copied portable profile and the existing run225 image (`CTR-LRGP2-Gasmoxian.bin`, SHA-256 `8866F0C0002662C322694978688AC4F1410743A3EDF4CF827478158EB931E5A1`). It did not attach to or stop the separate pre-existing DuckStation PID 7768. The original DuckStation profile and log were not changed.

At the first non-interrupt exception after the stage-7 read had progressed to 19 sectors remaining:

- `mainGameState=3`, `Loading.stage=7`, `queueReady=0`, `queueLength=2`, `load_inProgress=1`.
- Current slot: BIGFILE subfile 539, `LT_VRAM`, size `0x38038`, destination `0x801E9248`; queued subfiles 540 (`LT_DRAM`) and 541 (`LT_RAW`).
- A temporary MIPS `MFC0` probe captured the actual CP0 state before the exception handler ran: `EPC=0x80000114`, `Cause=0x3000042C`, `BadVAddr=0`, `Status=0x40000404`. `ExcCode=11` (Coprocessor Unusable), `CE=3`, branch-delay bit clear.
- GPR context included `RA=0x80077568`, `SP=0x8008BF88`, `GP=0x8008CF6C`, `FP=0x801FFFF0`. The saved return address and code around `0x80077520` show a call to `ReturnFromException` at `0x80080520`; this is consistent with an interrupt/exception-return path, but does not identify who supplied the bad EPC.
- The first memory read at EPC returned `0xCCCCCCCC`; a later read after the GDB connection had closed and emulation resumed returned different bytes. Treat the instruction bytes as unstable; the MFC0 EPC/Cause values are the reliable part of this capture.

The GDB target XML still omits EPC, but the scratch probe now reads it successfully. The probe saves/restores `t0`, `t1`, PC, and its two scratch ranges; it does not write CP0 state and leaves the emulated CPU paused. This removes the previous limitation that only the secondary handler PC was visible. The first fault is now located, but its control-flow origin remains unresolved; do not call it a confirmed CD callback bug or a confirmed bad function pointer yet.

## Run226 direct LRPG2 import result

The run226 launcher build first reached the importer but exposed a missing .NET dependency: `bigtool-source.exe` threw `FileNotFoundException` for `CTRFramework, Version=1.0.0.0` because the launcher copied the legacy executable without its companion assembly. After placing the pinned `CTRFramework.dll` beside the legacy executable, the importer completed against the real retail BIN, `NEWUPDATE.xdelta`, and verified Gasmoxian+LGP base image.

- Target input BIN: 610,127,616 bytes, SHA-256 `5E6BA1EC972BF4637A0C23382CD5E343DD25D8B93EA85D6B4DF5020E6BB054DB`.
- Output BIN: 617,992,704 bytes, SHA-256 `F4866BBCB5A61A8CC991E7F14C6D5EE474B17D2D88F4B623D097A5EB3450B63E`.
- Output CUE SHA-256: `ABB57FD9AF38E514B5BEAF000FE28F0138DFA9A1B417B2CF1D7F448AE7AFB1B5`.
- Source profile and tool pins all matched, including legacy `CTRFramework.dll` SHA-256 `607279E05013383E838C2B97B45791822A57E2AC40C66A30B432B696A06E61E9`.
- Import verification: 612 BIGFILE entries, 38 approved replacements, 574 non-target entries unchanged, protected LGP entries 608–611 preserved. Retail BIN and `NEWUPDATE.xdelta` hashes remained unchanged.
- All 19 track payload mappings remain `inferred`; report status remains `not-tested-in-DuckStation`.

The builder source now pins/copies/verifies the legacy framework DLL and releases the verified base extraction trees and official-patch intermediate before the importer creates its own source/target trees. Local tests pass; the updated full launcher package still needs CI and a full build run.

## Run226 direct-import image: fresh runtime exception capture

The `F4866BBCB5A61A8CC991E7F14C6D5EE474B17D2D88F4B623D097A5EB3450B63E` direct-import image was launched in the copied trace profile. It reached the same stage-7 pending-load state and reproduced a non-interrupt exception at the vector:

- `PC=0x80000080`, `EPC=0x80000094`, `Cause=0x3000042C`, `BadVAddr=0`, `Status=0x40000400`.
- `ExcCode=11`, `CE=3`, branch-delay clear; both cached and uncached reads at EPC while paused returned `0xCCCCCCCC`.
- `RA=0x80077568`, `SP=0x8008BF88`, `GP=0x8008CF6C`, `FP=0x801FFFF0`.
- `Loading.stage=7`, `mainGameState=3`, queue length 2, current slot 539 (`LT_VRAM`, size `0x38038`, destination `0x801E9248`), callback pointer `0x800210D0`.

This is a second independent image with the same COP3/CE3 exception signature, although its EPC differs from run225 (`0x80000114`). The two EPCs are both in the low-RAM exception-vector region. That strengthens the suspicion of an exception/return-context failure, but does not prove whether the vector stub, saved context, or the code that prepares the return frame is at fault. No track selector or successful track load was observed.

## Run227 long-path regression and short-work-root verification

The run227 full builder got through base BIGFILE verification and cleanup, then the legacy source extractor did not create `source-bigtool\bigfile.txt`; the Python import failed with `FileNotFoundError`. The same importer, source/target tools, DLL, BIN and patch succeeded when staging under a short same-volume work root. This is a Windows legacy-tool path-length issue: the importer previously staged under the deeply nested `gameRoot\build\.lrpg2-output.staging-*` path.

- Run227 target input SHA-256: `68FDE851236C5849FBE2FBAE7613645EE164DEF62FA5267053F8D85286C7D092`.
- Short-work-root output BIN SHA-256: `969509AA354DF8AE896CEE8811BC4E29187DED4765143849114D5B443BD39C78`.
- 612 entries, 38 replacements, 574 unchanged non-target entries; module SHA-256 remains `627D26B7665A3Aaf140E77A08251031063A41AE4938AB333F2202F31AF874A38`.
- `runtime_status` remains `not-tested-in-DuckStation` for this output.

The importer now accepts `--work-root`, checks that it shares the output filesystem, and stages there. The launcher selects a unique short folder under `%TEMP%` (or `%LOCALAPPDATA%` on a different drive), passes it to the importer, and removes it afterward. Local validation now passes 115 Python tests, PowerShell launcher contract/parse checks, Python compilation, registry check, and `git diff --check`. The full run228 package build is the next verification.
## 2026-12-21 address correction

The runtime image is NTSC-U USA Retail. The correct symbol map for `sdata` is `symbols/syms926.txt`; the earlier use of JpnRetail addresses from `syms1111.txt` produced a misleading queue sample. The correct USA queue fields are at `0x8008D0A0` (`queueReady`), `0x8008D0A2` (`queueLength`), and `0x8008D0A4` (`load_inProgress`). The corrected stage-7 state is `queueReady=0`, `queueLength=2`, `load_inProgress=1`, with current VRAM subfile 539 and queued subfiles 540/541. See `2026-12-21-ctr-lrpg2-cd-read-diagnostic.md` for the complete corrected snapshot and `CdReadSync` observations.

## Run231 CI build and run230 trace audit — 2026-12-22

GitHub Actions run `50968313457` (#231), commit `37e91fce424cd0aec581aebc71234b5422fbdc91`, completed successfully: `build`, `compile-ps1`, and `package-launcher` all succeeded. The build job ran 115 Python tests and the PowerShell source-contract tests; the PS1 compile job emitted all 15 required sections and `module-memory.json`; the package job published the launcher. Artifact IDs: launcher `17509162175`, PS1 sections `17508468875`, local host `17508214371`. The launcher artifact contains the corrected `Convert-Lrpg2CueForPublication` helper and regression test, but no generated game CUE (the CUE is created later by the user's image build). A real generated CUE still must be checked after rebuilding the image from this artifact.

The run230 portable DuckStation process is a debugger session for the run227 reference image, not a new image built from run231. Its import report identifies BIN SHA-256 `969509AA...` and module SHA-256 `627D26B7665A3AAF140E77A08251031063A41AE4938AB333F2202F31AF874A38`, the same module build documented for CI #225. Therefore this image already contains the A21 VRAM queue-gate fix: a successful VRAM callback leaves `queueReady=3` while `frameWhenLoadingFinished` is nonzero; A37 releases the queue only after the two-frame gate and MEMPACK cleanup. The observed `queueReady=0` snapshot is the first VRAM read still pending, before that callback. The separate frame-gate race cannot explain this pre-callback stall.

The run230 helper `gdb_first_noninterrupt.py` is not a valid CP0 classifier: its Python decimal register numbers 25 and 24 are formatted as RSP `p19` and `p18` (GPRs), not PC/Cause. `gdb_first_vector_regs.py` also uses shifted indices. RSP register numbers are hexadecimal; literal `p25`/`p24` address indices `0x25`/`0x24` (PC/Cause in the target's 32/35/36/37 register map), while `gdb_cp0_snapshot.py` formats decimal 32/35/36/37 correctly. This invalidates only the two named helper scripts, not the earlier commands that sent literal `p25` and `p24`.

No `cpu_log.txt` or CPU trace file exists in the run230 portable tree. Its CPU Debugger window is open, but the native trace was not enabled from reset. DuckStation 0.1.13282 source confirms the control is `Debug` → `Trace` (shortcut `Ctrl+T`); `DebuggerWindow::onTraceTriggered` calls `CPU::StartTrace`, which writes `EmuFolders::DataRoot/cpu_log.txt` and opens it in truncate mode. Stop it with the same control as soon as the first exception breakpoint pauses the core; the debugger warns that this file can grow to several gigabytes. A fresh isolated Boot and Debug session must enable CPU Trace before resuming the first BIOS instruction to capture the exact instruction/EPC path. Do not infer the run230 faulting instruction from the vector PC, RA, or secondary `0xCCCCCCCC` handler reads.

## Run231 image rebuild and independent BIGFILE verification — 2026-12-22

Using only the launcher artifact `17509162175` from successful CI run #231, the end-user builder was executed in isolated roots (`C:\lrpg2-r231-20261222-a7f34c9d\localappdata`, `temp`, and `output`). The packaged build-info identifies workflow `50968313457` and source commit `37e91fc`; all 15 compiled PS1 section objects matched their recorded sizes and SHA-256 values. The base/final `GASMODSC.BIN` is 576,812 bytes with SHA-256 `627D26B7665A3AAF140E77A08251031063A41AE4938AB333F2202F31AF874A38`.

- Fresh Gasmoxian+LGP base input: 610,127,616 bytes, SHA-256 `B93877F64E95DE9A80861B2F995815F86CF4D1DBCE642CC26B8C94A6B2104DB4`.
- Final `CTR-Gasmoxian-LRPG2.bin`: 617,992,704 bytes, SHA-256 `5D30A97B228258FF21B3C6AC4C24C6ABD0518818C34D983A1F9147D83F38E5B4`.
- Final `CTR-Gasmoxian-LRPG2.cue`: 87 bytes, SHA-256 `63C7E84C4E34FE9E58359699643FB3E68164F7C389EED6842F567A76D56BECC2`; exact directive is `FILE "CTR-Gasmoxian-LRPG2.bin" BINARY` (no empty target).
- Import report: 12,913 bytes, SHA-256 `3D2B69C899AA4379F1D02D4C9873BB935E7E9A70E16E3E5199521D7607281435`.
- Target image has 612 BIGFILE entries, 38 approved LRPG2 replacements, 574 non-target entries unchanged, and protected LGP entries 608–611 retained. Independent re-extraction compared all 612 indexes: every replacement matched the manifest and differed from the base; all 574 other entries matched path/order/size/hash; all four protected LGP payload hashes matched their pinned profile values.
- Source clean retail BIN remained 605,698,800 bytes with SHA-256 `F780BF2331476AABFC00772FA758B12DD95EBFBC907968132CBD3CDD4E2C07C0`; `NEWUPDATE.xdelta` remained 37,662,906 bytes with SHA-256 `917ABDF79AE8EDEAE3DBE26FE85EDC8E3AE60E360D2118E44A9616F0A7140500`.

The report retains `runtime_status=not-tested-in-DuckStation`; all 19 mappings remain `inferred`. This completes the run231 build/CUE/integrity gate, not runtime compatibility. No PS1 compilation was performed locally, no original BIN/patch was modified, and no DuckStation process was launched by the image-build worker.

## Run231 BIOS syscall and GPUSTAT wait-loop trace — 2026-12-22

A fresh isolated DuckStation 0.1.13282 profile had `GameList.Paths` set to `C:\lrpg2-r231-20261222-a7f34c9d\output\CTR-Gasmoxian-LRPG2`, so this debugger session was configured for the run231 rebuilt image. CPU tracing was enabled before continuing execution. The first BIOS trace ends at `BFC0D960` (`addiu a0,zero,1`) followed by `BFC0D964: syscall`; the CPU trace records `Cause=0x20`, `EPC=0xBFC0D964`, and the exception vector at `0x80000080`. The vector jumps to the installed handler at `0x00000C80`, which saves the exception context and dispatches the syscall. The trace returns through `BFC0D968: jr ra` to `BFC072C8`. Therefore this initial Syscall exception is an intentional BIOS syscall path, not evidence of a fatal vector fault.

The later sustained wait is not a CD-ROM poll. `include/psn00bsdk/include/hwregs_c.h` defines `GPU_GP1` as `IOBASE | 0x1814` (`0x1F801814`) and `CD_STAT` as `IOBASE | 0x1800` (`0x1F801800`). The CPU trace's first `0x80059D84` occurrence is at byte offset `1,601,230,762` in `cpu_log.txt`. The surrounding instructions load `a1=0x1F801814`, set the mask `v0=0x80000000`, sample GPUSTAT into `v1=0x14CE220A`, then repeatedly execute:

- `0x80059D84: lw t4,0(a1)`
- `0x80059D8C: xor t5,v1,t4`
- `0x80059D90: and t6,t5,v0`
- `0x80059D94: beq t6,zero,0x80059D84`

The sampled GPUSTAT value has bit 19 (480-line mode) set, bit 22 (vertical interlace) set, bit 23 (display disabled) set, and bit 31 clear. The trace repeats the same bit-31 polling loop through its 8,818,790,343-byte end; it does not show a changing field bit. GPUSTAT bit 31 is the even/odd field indicator; PSX-SPX documents that it changes per frame in 480-line mode and per scanline in 240-line mode, and is zero during VBlank. This is consistent with a GPU field/VSync wait, not a CD read wait. A similar BIOS loop is documented in the emulator field notes at https://emudocs.layle.dev/PSX/BIOS/; the register mapping and bit definitions are also documented at https://psx-spx.consoledev.net/psx-spx.pdf#page=30.

This narrows the runtime blocker: after the expected BIOS syscall path, execution reaches a GPUSTAT bit-31 wait while the sampled status remains `0x14CE220A`. It does **not** yet prove why the field bit fails to change. The display-disabled state may be relevant, but a causal conclusion requires tracing the GP1(08h) display-mode writes and checking GPUSTAT/field transitions against DuckStation's GPU timing. The game did not reach the track selector, and no track mapping is promoted from `inferred`.

The native trace grew to 8.8 GB. After extracting the relevant first/last evidence, tracing was stopped, the run231 CPU was paused, and only the run231 DuckStation debugger and its unused run231 GClient test process were closed. The isolated run231 DuckStation temp profile (including the 8.8 GB and 214 MB raw trace logs and copied executable/DLLs) was removed. Earlier run76 and run230 processes were left untouched. The untracked `.run227-screen-20261222.png` and pre-existing README/report edits were preserved.

## Independent ROM-only verification of the first Syscall — 2026-12-22

The local 524,288-byte `ps-30a.bin` was hashed independently of DuckStation/GDB: SHA-256 `11052B6499E466BBF0A709B1F9CB6834A9418E66680387912451E971CF8A1FEF`. This exactly matches the catalogued North-American SCPH-5501/SCPH-7003 v3.0A BIOS (`ps-30a.bin`, 1996-11-18). The ROM contains the version string `System ROM Version 3.0` at offset `0x7FF32` and `11/18/96 A` at `0x7FF49`.

At ROM offset `0xD960` (mapped at `0xBFC0D960`) the bytes are `01 00 04 24 0C 00 00 00 08 00 E0 03 00 00 00 00`, which decode as:

- `0xBFC0D960: addiu a0,zero,1`
- `0xBFC0D964: syscall`
- `0xBFC0D968: jr ra`
- `0xBFC0D96C: nop`

Thus `EPC=0xBFC0D964` with `Cause.ExcCode=8` (`Cause=0x20`) is exactly the instruction present in this known-good BIOS routine. It is not, by itself, evidence of a CPU fault or a corrupt BIOS. The exception vector at `0x80000080` is RAM-installed state, not these ROM bytes. The run231 trace shows a valid installed handler and a return to `0xBFC072C8`; it does not retroactively prove that run230's earlier `0x88888888...0xCCCCCCCC` RAM snapshot was valid. The run230 vector-fill observation remains a separate unresolved boot-state discrepancy.

Independent hash/catalog cross-check: https://mednafen.github.io/documentation/psx.html (North-American `scph5501.bin` SHA-256) and https://biosdb.github.io/The-Bios-Database/m/sony.html (SCPH-5501/5503/7003 v3.0, NTSC-U/C).

## Expected exception-vector initialization and SYS(01h) meaning — 2026-12-22

The ROM bytes at `BFC0D964` are not merely an arbitrary `syscall`: immediately before the instruction the BIOS sets `a0=1`. PSX BIOS documents identify `SYS(01h)` as `EnterCriticalSection()`, which disables interrupt-enable bits; it is a normal kernel service. `Cause=0x20` is the expected System Call exception code, and `PC=0x80000080` is the architectural exception-vector entry, not the original faulting instruction.

The run231 vector words are `3C1A0000 275A0C80 03400008 00000000`: `lui k0,0; addiu k0,k0,0x0C80; jr k0; nop`. This is the four-instruction trampoline to the BIOS kernel exception handler at RAM `0x00000C80`. Exact run231 BIOS-ROM disassembly confirms the C(07h) path: `Main` calls the C(07h) wrapper at `BFC0DB20` from callsite `BFC0685C`; the wrapper dispatches through the C vector at `0xC0`. The installer at `BFC109B0` copies four words from relocated RAM `0x00000F0C` to `0x80000080` and `0x80000000`. The source template is stored in BIOS ROM at `BFC10A0C`; because kernel part 2 is relocated from `BFC10000` to RAM base `0x00000500`, that template appears at RAM `0x00000F0C`. The PSXRev reconstruction of BIOS `Main` places `InstallExceptionHandlers()` after kernel/table initialization and before device drivers, `LoadRunShell`, executable loading, and the later `EnterCriticalSection()` call. Thus by the BIOS `SYS(01h)` at `BFC0D964`, the vector should already be installed; a post-initialization vector should not contain the `0x88888888...0xCCCCCCCC` fill pattern.

This refines the run230 interpretation: the Syscall itself is expected (`SYS(01h)`), but a genuine fill-pattern read of `0x80000080` at `BFC0D964` would be abnormal because C(07h) should already have run. If the run230 snapshot is accurate and from the normal BIOS `Main` path, the remaining explanations are that C(07h) failed to copy the template, a later write corrupted the vector, or the memory snapshot was stale/misread. The run230 launch mode is not recorded in its `settings.ini`, so a boot shortcut cannot be excluded. The run231 trace proves the normal installed trampoline exists in a later session; it does not resolve the run230 discrepancy. A decisive comparison needs the vector/source bytes at C(07h) entry and exit, at `BFC0D964`, and a watchpoint for any subsequent writes to `0x80000080..0x8000008F`.

References: https://psx.wiki/system/bios/syscalls/ (SYS(01h), Cause code and behavior); https://psx.wiki/system/bios/boot (boot order and “Set error handler”); https://psx-spx.consoledev.net/psx-spx.pdf#page=805 (C(07h) installs the four-opcode vector).

## Project-side vector overwrite audit — 2026-12-22

The decompiled `MainMain()` path calls `EnterCriticalSection()` after `DECOMP_Timer_Init()` and before registering `DrawSyncCallback()` (`decompile/General/MAIN/MainMain.c`, around line 802). That is consistent with the BIOS `SYS(01h)` wrapper observed at `BFC0D964`; it is an ordinary early main-initialization critical section. The BIOS boot sequence's error-handler installation occurs before the boot executable is launched, so the exception trampoline should already be present by this game call.

A source-level search across `decompile`, `include`, `mods`, `rebuild_PS1`, and `tools` found no explicit `0x80000080` / exception-vector write or call to `InstallExceptionHandlers`. This does not exclude an indirect bulk clear/copy or a binary-only write, but there is no obvious source patch deliberately replacing the vector. The run231 vector's four words match the expected trampoline to the BIOS kernel handler at `0xC80`.

Current conclusion: the `SYS(01h)` exception is normal; the run230 `0x88888888...0xCCCCCCCC` vector snapshot, if taken at the same `MainMain()` call and read correctly, is abnormal. The remaining discriminant is temporal: prove whether run230's snapshot was before/after BIOS C(07h), and whether any game/module bulk memory operation subsequently overlaps physical RAM `0x00000080..0x0000008F`. No source change is justified until that distinction is established.

## BIOS A(72h) caller nuance — 2026-12-22

The run231 trace also showed an A0-vector dispatch with `R9=0x72` immediately before the BIOS wrapper at `BFC072B8` executes `SYS(01h)`. The BIOS function table maps `A(72h)` to `_96_remove()` (removal of the ISO-9660 CD-ROM filesystem driver); it is a distinct possible source of the internal critical-section syscall. The project has one explicit `_96_remove(); _96_init();` sequence in `MainKillGame_LaunchSpyro2()` before `LoadExec()` (`decompile/General/MAIN/MainKillGame_LaunchSpyro2.c:26-29`), but that path is only used when launching Spyro 2 and is not proven to be active in the CTR run. Therefore the EPC and `a0=1` identify `SYS(01h)` but do not uniquely identify `MainMain.c:802` as its caller. Keep both call paths distinct until the caller/RA chain is proven.

References: https://psx.wiki/system/bios/a-functions/ (A(72h) `_96_remove`); https://psx-spx.consoledev.net/dev/ps1/kernelbios/cdrom-functions/ (A(72h) and `_96_remove` behavior).

## DuckStation 0.1.13282 GPU timing source audit — 2026-12-22

The exact local emulator binary used for the run230/231 investigations is now pinned, rather than relying on the UI label alone:

- Product/File version: `0.1.13282`.
- Embedded `gasmoxian-duckstation-version.txt`: `9630c98`.
- Executable SHA-256: `3872C1B8BA0BE8E010B5380A8AFD1AD1E34340386EB0BF827D01E5E30A6379D9` (11,887,104 bytes).
- The corresponding upstream source can be inspected at `https://github.com/stenzek/duckstation/tree/9630c98`.

The source confirms that the BIOS wait should be driven by CRTC timing, not by display presentation:

- `GPU::ReadRegister(4)` checks `IsCRTCScanlinePending()` and calls `SynchronizeCRTC()` before returning `GPUSTAT.bits` (`src/core/gpu.cpp:1128-1145`).
- `GPU::CRTCTickEvent` advances `current_tick_in_scanline` and `current_scanline` from elapsed system ticks, updates VBlank transitions, and updates bit 31 (`src/core/gpu.cpp:1982-2121`). In interleaved 480i, bit 31 is computed from the active display field/VRAM row parity; while VBlank it is forced to the display-start row parity (`src/core/gpu.cpp:2106-2118`).
- `GPU::SetCRTCVBlank` updates the VBlank IRQ and switches the display field; it does not gate or stop the CRTC (`src/core/gpu.cpp:1934-1968`).
- GP1(03h) `SetDisplayDisable` synchronizes the CRTC and changes only `GPUSTAT.display_disable` (`src/core/gpu.cpp:2380-2393`). `IsDisplayDisabled()` controls whether the display is presented (`src/core/gpu.cpp:1789`); it is not a condition that disables `CRTCTickEvent` or the scanline counter.
- `GPUSTATReg::InInterleaved480iMode()` is exactly bits 19 and 22 together (`src/core/gpu_types.h:200-204`). The run231 sample `0x14CE220A` has both set, so this code path applies.

Consequently, **display-disable by itself is not a supported explanation for a permanently zero bit 31 in this DuckStation build**. The source does not show display-disable freezing CRTC time. A more specific source-level candidate is `GP1(07h)` programming equal vertical start/end lines (`Y1 == Y2`): in `CRTCTickEvent`, both `reached_start` and `reached_end` then become true together, but the strict `start_line < end_line` / `end_line < start_line` checks prevent the `SetCRTCVBlank(false)` transition. Since reset begins in VBlank, this can leave `in_vblank=true` indefinitely. Both Y values zero also map to the same `wrap_line`. In 480i, GPUSTAT bit 31 then remains equal to the display-start Y parity throughout VBlank; for even Y it remains zero. This is a concrete emulator-code path that matches the observed status, but **the run231 `GP1(07h)` value and CRTC `in_vblank` state were not preserved**, so it is not yet attributed to this run. Command mapping matters: GP1(06h) sets the horizontal display range; GP1(07h) sets the vertical display range.

The BIOS ROM contains a valid initial range and a later dynamic display-range helper, but the latter is not proven to emit an equal range:

- Early BIOS setup queues `GP1(06h)=0x06C60260` (horizontal X1=`0x260`, X2=`0xC60`) and `GP1(07h)=0x07040010` (vertical Y1=`0x010`, Y2=`0x100`) via `BFC03F8C`. This initial vertical range is non-empty and does not trigger the equal-range path.
- The relocated boot-menu shell contains a dynamic display-range helper at ROM `BFC3751C..BFC3772C`. Corrected full decode: `Y1` comes from the signed descriptor halfword at `+0x0A`, adjusted/clamped to 0..311; `Y2` is based on `Y1 + height`, where height is the signed halfword at `+0x0E` (zero defaults to 240), then clamped to `[Y1,311]`. The helper submits the GP1(07h) word through an indirect GPU queue callback at `*( *(0x8007928C) + 0x10 )`. **It produces `Y1 == Y2` only when the effective height is negative/zero after clamping, or when Y1 itself clamps to 311**; the earlier claim that it always emits equal values was incorrect and is superseded.
- No direct J/JAL call to this helper exists in the 512 KiB BIOS ROM, and the runtime callback/dispatch table is not statically initialized in the scanned ROM. Its caller, descriptor values, and execution before `BFC41D84` are not proven. The permanent-VBlank explanation is therefore only a candidate, not a demonstrated run231 cause.

The capture helper also breaks at `BFC03F8C` and records each queued GPU command word from `a0` up to the BIOS wait. A fresh-from-reset capture is still needed: the controlled run232 session below attached after BIOS initialization, so its queue history was empty.

## Run232 controlled BIOS branch capture — 2026-12-22

An isolated DuckStation 0.1.13282 (`9630c98`, executable SHA-256 `3872C1B8BA0BE8E010B5380A8AFD1AD1E34340386EB0BF827D01E5E30A6379D9`) profile booted the exact run231 CUE and SCPH-5501 v3.0A BIOS. The GDB server was isolated on `127.0.0.1:19003` (DuckStation PID 6760); no other emulator process was attached to or changed.

The bounded capture stopped at relocated BIOS branch `0x80059D58` with `t0=0` and `v1=0x14802000`, then executed the branch and confirmed destination `0x80059D9C`. `v1=0x14802000` is a 240-line, non-interlaced GPUSTAT sample (bit 19=0, bit 22=0); this boot therefore **skips the BIOS bit-31 wait**. The CPU was left paused and temporary breakpoints were removed.

This differs from the old trace sample `v1=0x14CE220A`, which has bits 19 and 22 set (480-line interlace) and was recorded inside the `0x80059D84` wait. The old trace's `t0` and process/session identity are unavailable. The evidence now supports a mode/caller-dependent BIOS wait: it was not taken in this 240p run232 boot, while the earlier 480i trace entered it. It does not establish a BIOS stall in the current run231 image boot.

The queue-history list was empty because DuckStation's `StartPaused` stopped this run only after the BIOS system boot had already initialized; the log records `System booted` before the GDB client connected. Thus the actual GP1(07h) command history before `0x80059D58` remains unknown. A reset while the GDB client holds the breakpoints is required to capture it from the beginning.

The ROM branch correction adds one required item to that capture: recover `t0` at `0xBFC41D58` and trace its caller/stack source. The current CPU trace confirms the nonzero branch was taken, but does not establish why the caller requested the wait.

A fresh decisive capture must record, from the same process and boot: GP1(00h) reset writes; GP1(05h) display start address (including Y); GP1(06h) horizontal display range; GP1(07h) vertical display range; GP1(08h) mode writes; GP1(03h) display-disable writes; then at the BIOS polling loop, `t0`, GPUSTAT, CRTC scanline/field/VBlank state, and whether the CRTC timing event continues to advance. The GPU debugger's Timing pane exposes current scanline, field, interlace and display output; use it while the CPU is paused at the loop. DuckStation's CPU-overclock code scales CRTC line timing and preserves beam position when the clock changes; there is no current evidence that 4x alone freezes bit 31, so a 1x A/B is secondary to obtaining GP1(05h/07h) and VBlank state.

The bounded GDB helpers are available at `tools/diagnostics/capture_bios_gpustat_wait.py` (BIOS branch/loop) and `tools/diagnostics/capture_bios_gpustat_wait.ps1` (BIOS plus game VSync gate/loop); usage and safety requirements are in `tools/diagnostics/README.md`. They use CPU-side samples only, avoid GPUSTAT MMIO reads through GDB, remove temporary breakpoints, and leave the CPU paused. They do not enable the multi-gigabyte native CPU trace.

This audit is static source evidence only. No DuckStation process was attached to, resumed, or stopped; no emulator profile or user settings were changed.

## Run231 GPUSTAT/VSync cross-check — 2026-12-22

The exact run231 final BIN SHA-256 is `5D30A97B228258FF21B3C6AC4C24C6ABD0518818C34D983A1F9147D83F38E5B4`, matching the build report. The ISO is MODE2/2352: file data must be extracted as 2048 user bytes per sector while skipping the 304-byte raw-sector overhead. An initial contiguous raw-sector read was invalid and its apparent hash mismatch was discarded.

Correct sector-wise extraction gives:

- `SCUS_944.26`: 521,448 bytes, SHA-256 `7D06A9D3824098FF76569DEB52A4B1290FDEAEA924ED0CF0E1A4D5702563D4A9`.
- `GASMODSC.BIN`: 576,812 bytes, SHA-256 `627D26B7665A3AAF140E77A08251031063A41AE4938AB333F2202F31AF874A38`, matching the run231 PS1-sections artifact.
- At `0x80059D84`, the actual executable words are `00441023 A4E2002A 94E2003A 00031D03 00431023 A4E2003A 3C028009 8C42D2AC`. The symbol map places this PC inside `VehEmitter_DriverMain` (start `0x80059A18`), not in a GPU wait routine. The artifact's `mainc` section LMA is `0x800779D4` and the `GASMODSC` module base is `0x80700000`, so neither compiled section overlaps this PC.
- The lone `lw t4,0(a1)` instruction in `SCUS_944.26` is at `0x80057BC8`, inside `Vector_BakeMatrixTable` (start `0x80057884`); it is followed by GTE/COP2 operations, not the reported GPUSTAT loop.

**The exact run231 executable contains a mode-gated GPUSTAT field-toggle loop at `0x8007545C`.** Instruction-level decoding of `SCUS_944.26` shows the initial sample into `s0` at `0x80075414`, tests interlace bit 22 at `0x8007542C-0x80075434`, performs an initial bit-31 precheck at `0x80075448-0x80075454`, then loads mask `0x80000000` into `a0` and enters the loop:

```text
0x80075414  lw   s0, 0(v0)        ; initial GPUSTAT sample
0x8007542C  lui  v0, 0x0040       ; interlace bit 22 mask
0x80075430  and  v0, s0, v0
0x80075434  beq  v0, zero, 0x80075474 ; non-interlaced: skip field wait
0x80075448  lw   v0, 0(v1)        ; first current GPUSTAT sample
0x80075450  xor  v0, s0, v0
0x80075454  bltz v0, 0x80075474  ; bit 31 already changed: skip loop
0x80075458  lui  a0, 0x8000       ; bit 31 mask (delay slot)
0x8007545C  lw   v0, 0(v1)        ; repeated current GPUSTAT sample
0x80075460  nop
0x80075464  xor  v0, s0, v0
0x80075468  and  v0, v0, a0       ; isolate bit 31
0x8007546C  beq  v0, zero, 0x8007545C
0x80075470  nop                  ; delay slot
0x80075474  ...                  ; continuation when wait is skipped/complete
```

The game loop is entered only when GPUSTAT bit 22 indicates interlace and the first current-vs-initial sample has not already observed a bit-31 change. In 240p/non-interlaced mode, it branches directly to `0x80075474`; in 480i it may poll bit 31. Symbol boundaries are inconsistent (`syms926.txt` labels `VSync` at `0x80075350`, while `syms1020.txt` labels it at `0x80075468`, inside this control-flow block), so use the exact instruction addresses above rather than either symbol start. The exact `t4/t5/t6` sequence attributed to the trace also appears byte-for-byte in the verified SCPH-5501 BIOS ROM (`ps-30a.bin`, SHA-256 `11052B6499E466BBF0A709B1F9CB6834A9418E66680387912451E971CF8A1FEF`) at ROM offset `0x41D84`, mapped to CPU ROM address `0xBFC41D84`:

```text
BFC41D84  lw   t4, 0(a1)
BFC41D88  nop
BFC41D8C  xor  t5, v1, t4
BFC41D90  and  t6, t5, v0
BFC41D94  beq  t6, zero, 0xBFC41D84
BFC41D98  nop
```

The preceding BIOS instructions load the GPUSTAT pointer from kernel global `0x80079CBC`, take the initial sample into `v1`, and later set mask `0x80000000`. Important correction from the ROM words at offsets `0x41D4C..0x41D7C`: the `and v0,v1,0x00080000` at `0xBFC41D54` computes bit 19, but the following branch at `0xBFC41D58` tests **`t0`**, not `v0`. The loop is therefore conditional on the caller-supplied `t0` being nonzero; the trace proves that branch was taken but did not record `t0`, so its source/value still needs to be recovered. If the branch is taken, the code samples GPUSTAT, compares bit 31 against the initial sample, and enters the polling loop only if that bit has not changed. The trace's reported `a1=0x1F801814`, `v0=0x80000000`, and `v1=0x14CE220A` match the loop. That sample has bit 19=1 (480-line mode), bit 22=1 (interlace), bit 23=1 (display disabled), and bit 31=0. In 480-line interlace, GPUSTAT bit 31 changes each field and is zero during VBlank; the BIOS helper waits for it to change. The previous sentence claiming bit 19 itself gates entry was incorrect and is superseded. The PSX-SPX GPU reference documents this behavior at https://psx-spx.consoledev.net/graphicsprocessingunitgpu/ and https://psx-spx.consoledev.net/psx-spx.pdf#page=30.

The PC mapping is explained by BIOS shell relocation, not an accidental game overwrite: the BIOS ROM map identifies `0xBFC18000` as intro/boot-menu code/data decompressed and relocated to RAM; `LoadRunShell` copies `0x67FF0` bytes from `0xBFC18000` to `0x80030000`, flushes cache, and jumps to `0x80030000`. Therefore `0x80030000 + (0xBFC41D84 - 0xBFC18000) = 0x80059D84` exactly. The trace PC is the relocated BIOS shell routine. Source: https://github.com/emu-russia/psxrev/blob/master/wiki_eng/bios.md; BIOS ROM map: https://psx.wiki/system/bios/.

The run231 `SCUS_944.26` PS-X EXE header is `t_addr=0x80010000`, `t_size=0x7D800`, ending at `0x8008D800`, so the game executable overwrites `0x80059D84` when loaded. A sustained trace at the BIOS shell loop is therefore pre-game; the GDB snapshot at `B0070019` / `Loading.stage=7` is a later post-game state and must not be merged into the same timeline unless the BIOS loop was shown to exit and the trace continued. The raw trace is gone, so we cannot establish whether these were separate boots or one trace that later proceeded after the BIOS shell wait returned.

The sample's bit 23=1 (display disabled) is consistent with the pre-game BIOS shell running before `SetDispMask(1)` in `MainMain.c:742` enables the game display. This further separates the BIOS-shell trace from the post-game GDB snapshot at `B0070019`; the original trace/process identity is no longer available to prove whether they were separate boots. `B0070019` is after the initial synchronous `shared.vrm` load; it is not a StateZero marker.

The BIOS main sequence runs `LoadRunShell` before reading `SYSTEM.CNF` and loading the executable; if the shell never returns from this GPUSTAT wait, CTR is never loaded. This makes the trace a pre-game boot-shell stall, not a CTR asset/CD queue failure.

The BIOS trace PC mapping is now resolved: `0x80059D84` is the BIOS shell routine relocated to RAM, and its register sequence matches the BIOS ROM helper. The game executable has a separate, mode-gated bit-31 wait in the render/VSync path at `0x8007545C`; it is reachable during stage7 only if the active display mode is interlaced and the precheck has not already observed a field change. Do not conflate the pre-game BIOS-shell wait with this later game wait. The remaining unknowns are why bit 31 failed to toggle in the old 480i BIOS-shell trace and whether stage7 switches the game into an interlaced mode.

## Run232 fastboot game-VSync sample — 2026-12-22

In a separate isolated fastboot process (DuckStation PID 9200, same run231 CUE and SCPH-5501 BIOS), the first game-side capture stopped at `0x80075474`. The saved initial GPUSTAT sample in `s0` was `0x14002000`: bit 22=0 (non-interlaced) and bit 31=0. This is consistent with the branch at `0x80075434` skipping the bit-31 loop in this early 240p game frame. The earlier capture version did not have a breakpoint at the gate itself, so the branch decision is inferred from the exact instruction sequence and `s0`, not claimed as a directly recorded branch event. This was not a stage7 track-loading capture; it establishes only that the early fastboot game path is non-interlaced and skips the wait.

## Run232 fastboot exception-vector stop — 2026-12-22

A later isolated fastboot session (DuckStation PID 1936, GDB port `19003`) ran the updated `-GameVsyncOnly -RequireInterlace` capture. It observed non-interlaced VSync calls with `s0=0x14002000` and `s0=0x5204260A` (bit 22 clear), then did not observe an interlaced call. After interrupting the bounded wait, the GDB snapshot showed the CPU at `PC=0x80000080`, the normal RAM exception vector. One sample had `Cause=0x20000428` (ExcCode 10, Reserved Instruction), `Status=0x40000400`, and `BadVAddr=0xDDDDDDDD`; a later sample remained at the same PC with `Cause=0x28040020` (ExcCode 8, Syscall), `Status=0x00040040`, and the same BadVAddr fill value. The changing Cause values with a stable vector PC indicate repeated exception/vector activity, not a GPUSTAT wait.

The 128-byte RAM region at `0x80000080` begins `68801FFF 9C800775 0000000C 16000000 ...`, followed by `88888888`/`CCCCCCCC`-style fill. The first two words use opcodes `0x1A` and `0x27` (not valid R3000/MIPS-I instructions); the third word is `syscall`. This is not a valid R3000 exception-handler prologue if executed as code. The BIOS ROM bytes at `0xBFC00080` begin `003C0800 00350834 003C011F 00AC2810`, which differ from the RAM vector; this does not establish what should have populated RAM, but rules out a simple byte-for-byte copy from that ROM offset. The game EXE text starts at `0x80010000` and the BIOS shell relocation starts at `0x80030000`, so neither declared load range directly overlaps `0x80000080`.

The DuckStation 0.1.13282 GDB target description (`src/core/gdb_server.cpp` at commit `9630c98`) exposes only the MIPS-I GPRs, Status, LO/HI, BadVAddr, Cause, and PC; EPC is not included, and register slots beyond PC are unavailable. Therefore the original exception EPC cannot be recovered from this GDB endpoint. We cannot yet identify the instruction that first caused the exception or who last wrote the RAM vector. This run never reached stage7, so the stage7 VSync/VRAM-queue hypothesis remains a separate, untested path for this run231 image.

This PID 1936 session was launched with DuckStation `-fastboot`, which patches the BIOS shell entry point to return early rather than running the full shell. Its invalid vector snapshot must not be conflated with the run230 normal/unknown-mode trace or the separate run231 native trace that observed the valid C(07h) trampoline. It is evidence about this fastboot session only; a full-BIOS capture is required to determine whether the vector becomes invalid after normal C(07h) installation.
The GDB marker semantics also matter. `OnlineCTR.IsBootedPS1=1` is set in `octr_entryHook` (`hooks.c:50`); `B0070010` is written after the entry hook returns (`MainMain.c:724`); `B0070019` is written after the initial synchronous `shared.vrm` load (`MainMain.c:952-954`). Therefore the run231 snapshot at `B0070019` proves the entry hook and initial shared-VRAM setup returned; it is not a StateZero marker. The snapshot later showing `mainGameState=3` and `Loading.stage=7` means the loader reached stage 7 after those early VSync calls succeeded.

The stage7 async VRAM path is compatible with a later VSync stall: `LOAD_A19_VramFileCallback` performs `LoadImage` and records `frameWhenLoadingFinished`, while `LOAD_A37_NextQueuedFile` waits for the `frameTimer_VsyncCallback` delta to exceed two frames before releasing the current queue slot. If frame/VSync progress stops, the VRAM slot can remain pending and block the following LEV/RAW entries. This is a plausible connection to the reported stage7 queue state, not proof that the runtime was executing `VSync` at the time of the trace.

The stage7 loading-screen path gives this mode-gated loop a concrete caller. `MainRaceTrack_RequestLoad` starts the checkered-flag transition (`MainRaceTrack_RequestLoad.c:8-14`); `RaceFlag_BeginTransition` sets `renderFlags |= 0x1000` (`RaceFlag_t06_BeginTransition.c:25-26`); `LOAD_A47_LevelFile` preserves that bit and can start the transition (`LOAD_A47_LevelFile.c:15-24`); and `LOAD_A45_TenStages` preserves/starts it during stage loading (`LOAD_A45_TenStages.c:89, 969-980`). `MainFrame_RenderFrame` calls `RenderVSYNC` every frame (`MainFrame_RenderFrame.c:410`), and `RenderVSYNC` calls `VSync(0)` whenever `renderFlags & 0x1000` is set (`MainFrame_RenderFrame.c:1759-1765`). The stage7 path can therefore reach the mode gate, but the bit-31 loop itself runs only in interlaced mode when the precheck has not seen a transition. `B0070019` proves the earlier synchronous shared-VRM load and its `VSync(2)` returned; it does not rule out a later interlaced `VSync(0)` stall.

The queue connection is also concrete: `MainDrawCb_Vsync` increments `frameTimer_VsyncCallback` (`MainDrawCb_Vsync.c:7-12`); `LOAD_A19_VramFileCallback` snapshots that timer after `LoadImage` (`LOAD_A19_VramFileCallback.c:35`); and `LOAD_A37_NextQueuedFile` waits for a delta greater than two frames before releasing the current slot (`LOAD_A37_NextQueuedFile.c:127-147`). A blocked main render in `VSync(0)` can therefore leave the stage7 VRAM slot and following LEV/RAW entries pending. This matches the reported state but is not yet proof of the exact runtime PC or of why GPUSTAT bit 31 stopped changing.
Do not change the A21 VRAM queue gate or CD-read logic based on the BIOS-shell wait: it is a pre-game GPUSTAT field wait. The later stage7 game path has a separate mode-gated `VSync` wait at `0x8007545C-0x8007546C`, entered only in interlaced mode when the initial bit-31 precheck has not changed. A decisive follow-up needs a bounded fresh trace with the exact loaded CUE path and BIN hash, process/session identity, full PC, raw instruction bytes, and sampled GPUSTAT bit-31 values. Preserve the trace and stop it promptly.
