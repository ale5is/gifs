# CTR PS1 asynchronous queue release ordering

## Context

The LRPG2 image is structurally valid but DuckStation does not reach the Gasmoxian selector. Live GDB from the rebuilt image shows StateZero complete (`B0070019`, `OnlineCTR.IsBootedPS1=1`) and the main loader waiting at stage 7 with a VRAM read in progress for BIGFILE entry 539, while the LEV and RAW entries 540–541 are queued.

Static comparison found that `LOAD_A21_ReadFileASyncCallback` releases `queueReady=1` immediately after the internal VRAM callback. `LOAD_A19_VramFileCallback` sets `frameWhenLoadingFinished`, while `LOAD_A37_NextQueuedFile` expects to retain the current queue slot until the frame delta is greater than two, then invoke the queued callback, clear the marker, perform MEMPACK cleanup, and release the queue. Releasing early allows the next queued slot to overwrite `data.currSlot` before that gate.

This is a separate PS1 loader prerequisite, not an LRPG2 asset mapping change. Worker-1 confirmed the race and that it predates LRPG2. Worker-2 independently reviewed the callback semantics and found the proposed state transition correct.

## Scope

- Modify only the PS1 async completion queue-release condition in `LOAD_A21_ReadFileASyncCallback.c`.
- Add structural source-contract coverage to `test_ps1_load_guards.py` and `test_ps1_cd_read_callback.ps1`.
- Do not change `CdReadSync` polling, chunk sizing, allocator sizes, stage7 loading, track mappings, menu behavior, or GClient/GServer.
- Do not promote any of the 19 LRPG2 mappings based on this fix.

## Required behavior

1. `queueReady=3` remains set while the internal read callback runs.
2. If the callback did not set `frameWhenLoadingFinished`, release `queueReady=1` immediately (RAW/DRAM paths).
3. If the callback set `frameWhenLoadingFinished`, retain `queueReady=3` until A37 observes a frame delta greater than two.
4. The A37 gate invokes the queued callback, clears the frame marker, performs `MEMPACK_PopState` when required, and only then sets `queueReady=1`.
5. Disk-error retry behavior remains unchanged.

## Validation

- Focused Python source-contract tests pass.
- PowerShell PS1 async callback contract passes.
- Full launcher Python suite passes.
- `py_compile`, registry check, and `git diff --check` pass.
- A PS1 executable rebuild and DuckStation runtime proof are still required. The local checkout lacks the external `tools/mod-builder/main.py` expected by `rebuild_PS1/build.bat` and has no MIPS cross-compiler in PATH or the extracted launcher Toolchain; do not claim a PS1 build.
- Runtime acceptance: rebuild the executable, boot retail and Gasmoxian controls, confirm the VRAM 539 read completes, verify queueReady stays at 3 through the two-frame window, then verify entries 540/541 complete without premature callback or MEMPACK release. Continue to the menu and individual track tests only after this prerequisite passes.

## Current status

- [x] Live GDB evidence captured for the active stage7 queue state.
- [x] Source-level queue-release fix implemented.
- [x] Focused and full static tests pass.
- [ ] Rebuild PS1 executable with a real MIPS toolchain.
- [ ] Re-run DuckStation and verify the queue state transition at runtime.
- [ ] Continue LRPG2 menu and per-track runtime proof.
