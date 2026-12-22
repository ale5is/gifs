# CTR run230 BIOS exception-vector static audit — 2026-12-22

## Scope

Read-only analysis of the reported first vector event. No GDB commands were sent, no DuckStation process was controlled, and no source or game image was modified. Protected DuckStation PID 7768 was left untouched.

## Evidence and interpretation

- The isolated run230 BIOS file `ps-30a.bin` is 524,288 bytes with SHA-256 `11052B6499E466BBF0A709B1F9CB6834A9418E66680387912451E971CF8A1FEF`.
- Offline little-endian MIPS decoding at BIOS address `0xBFC0D960` gives:

  ```text
  BFC0D960: 24040001  addiu a0, zero, 1
  BFC0D964: 0000000C  syscall
  BFC0D968: 03E00008  jr ra
  BFC0D96C: 00000000  nop
  ```

- `Cause=0x20` means `ExcCode=8` (Syscall). The EPC points exactly at that BIOS `syscall` instruction. This is consistent with the PS1 BIOS `EnterCriticalSection` service, not an illegal/random instruction.
- The project has matching source-level callers. `decompile/General/MAIN/MainMain.c:802-804` calls `EnterCriticalSection()`, registers `DrawSyncCallback`, then calls `ExitCriticalSection()`. `decompile/General/HOWL/h70_Smart_EnterCriticalSection.c:18-23` calls the same BIOS routine on the transition into a critical section. `decompile/DecompUnitTester/src/main.c:43-50` independently shows the syscall convention: `a0=1` followed by `syscall` for entering a critical section; lines 54-60 use `a0=2` for leaving it.
- `Status=0` has BEV (bit 22) clear, so the CPU uses the RAM exception vector at `0x80000080`, matching the reported vector PC. The reported `0x88888888...cccccccc` contents are not a valid handler. The immediate anomaly is therefore the unavailable/uninitialized RAM exception vector when a normal BIOS syscall is made; the syscall itself is not evidence of a bad game instruction.

## Source-side exclusions

- `decompile/General/psyq_start.c:18-32` clears BSS at `0x8008D668..0x8009F6FC`; lines 34-45 clear the external stack region at `0x807FF800..0x807FFF00`. Neither range overlaps `0x80000080`.
- The PS1 build entry in `rebuild_PS1/buildList.txt` starts the game text at `0x800123E0`; the Gasmoxian module is loaded at `0x80700000`.
- A repository search found no explicit source reference that writes to `0x80000080` or installs a replacement exception vector. This does not rule out an indirect write, a precompiled routine, or BIOS/emulator initialization behavior.
- The captured EPC does not identify which `EnterCriticalSection` caller was active. The `MainMain.c` call is a concrete candidate, not a proven call site for this particular event.

## Trace availability

The run230 portable tree contains the BIOS and GDB helper scripts but no native `cpu_log.txt`. A separate run231 trace tree was briefly observed with `cpu_log.txt` (8,818,790,343 bytes) and `cpu_log_bios.txt` (213,961,402 bytes); after its DuckStation process exited, that tree was no longer present. A targeted read-only search of the temp and project workspaces found no retained copies. No conclusions below rely on those unavailable logs.

## Conclusion and next investigation

The first reported vector event is a normal BIOS syscall (`EnterCriticalSection`-style, `a0=1`) routed to RAM because BEV is clear. The RAM exception vector being uninitialized is the actual anomaly. Current source does not show the game's startup BSS/stack clearing overwriting that address, and no explicit vector writer was found. This does not yet establish whether the BIOS failed to install the RAM vector, another routine cleared/overwrote it, or the capture occurred before the expected initialization step.

Keep this finding separate from the stage-7 CD read stall: the available evidence does not prove that the syscall/vector event caused the pending VRAM read or the earlier `CdReadSync(1)` stall. Do not change the A21 queue gate, track mappings, or loader source based on this finding alone. The next useful static step is to locate the BIOS startup path that clears BEV and installs/copies the RAM exception handler, then compare that ordering with the captured first syscall.
