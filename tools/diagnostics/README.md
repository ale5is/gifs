# CTR runtime diagnostics

## BIOS GPUSTAT bit-31 wait

Use either capture helper only with a **fresh, isolated DuckStation process**
using the run231 image. The BIOS capture must boot from reset. The separate
game-only capture may use `-fastboot` only for a narrow early-VSync sample;
DuckStation patches the BIOS shell entry in that mode, so it is not suitable
for validating normal BIOS exception-vector installation or full stage7 boot.
Use a full BIOS boot (no `-fastboot`) for those investigations. Do not attach to an existing
DuckStation session, a user's normal profile, PID 7768, or any other protected
emulator process.

1. Copy the DuckStation portable executable/resources and BIOS into a unique
   temporary profile. Keep its `settings.ini` and GDB server settings private
   to that profile.
2. Enable the GDB server on port `19003`; do not reuse a port owned by another
   process. For the BIOS capture, boot from reset, not fastboot.
3. Start the capture from this repository root. On the Windows analysis PC,
   use the PowerShell implementation (no Python installation is required):

   ```powershell
   powershell.exe -NoProfile -File tools/diagnostics/capture_bios_gpustat_wait.ps1 -Port 19003
   ```

   The equivalent Python implementation is available for other environments:

   ```powershell
   python tools/diagnostics/capture_bios_gpustat_wait.py --port 19003
   ```

   For a separate game-only pass (for example, when booting with DuckStation
   `-fastboot`), use `-GameVsyncOnly`. This arms the game's initial sample,
   interlace gate, precheck, loop sample, and loop test; it sets the return
   breakpoint only after reaching one of those sites, so an already-passed
   `0x80075474` does not cause an immediate stale stop:

   ```powershell
   powershell.exe -NoProfile -File tools/diagnostics/capture_bios_gpustat_wait.ps1 -Port 19003 -GameVsyncOnly
   ```

   To ignore early 240p calls and wait for an interlaced VSync path (bit 22
   set), add `-RequireInterlace`. For a stage7 reproduction, use this with a
   normal BIOS boot, not `-fastboot`:

   ```powershell
   powershell.exe -NoProfile -File tools/diagnostics/capture_bios_gpustat_wait.ps1 -Port 19003 -GameVsyncOnly -RequireInterlace
   ```

4. Both implementations record calls to the BIOS GPU queue helper `0xBFC03F8C` (`a0` is
   the queued command word), then stops at the relocated BIOS branch
   `0x80059D58`, records `t0` and the initial GPUSTAT sample in `v1`, executes
   that branch, and confirms the actual destination. If the wait is taken, it
   captures the first loop test at `0x80059D94`, including `t4` (the GPUSTAT
   value sampled by the CPU) and `t6` (the masked difference), then executes
   the branch and confirms whether it loops to `0x80059D84` or exits to
   `0x80059D9C`. The queue history shows which GPU command words were submitted
   through the BIOS helper.
   The PowerShell implementation then continues to the game's separate VSync
   path if the BIOS branch reaches `0x80059D9C`: it captures the initial
   GPUSTAT sample in `s0` at `0x80075418`, the interlace-bit-22 gate at
   `0x80075434`, the first bit-31 precheck at `0x80075454`, the raw loop sample
   in `v0` at `0x80075460`, and the masked bit-31 difference at `0x8007546C`.
   The branch then reaches `0x80075460` for another iteration or
   `0x80075474` to continue. The loop is entered only when bit 22 is set and
   the precheck has not already observed a field change. The return address
   `ra` identifies the caller.
   The Python implementation currently stops after the BIOS branch capture.
5. The CPU is left paused. While paused, record the DuckStation GPU Debugger
   Timing pane: current scanline, vertical total, current field, interlace,
   VBlank/display state. Also preserve the isolated log and the exact BIN hash.

Both scripts deliberately avoid reading GPUSTAT through GDB: `GPU::ReadRegister(4)`
synchronizes pending CRTC time, so an extra debugger read could advance the
field before the CPU's own sample. They rely only on the CPU-side register
values (`v1`/`t4`/`t6` for BIOS and `s0`/`v0` for game VSync).
Neither implementation enables native CPU tracing, which previously
grew to multiple gigabytes. It never resumes the emulator after the final
snapshot; temporary breakpoints are removed and the CPU remains paused. If a
timeout prevents confirming the pause, the scripts leave breakpoints untouched
and report the cleanup limitation rather than changing a possibly running CPU.

This capture resolves the BIOS caller's `t0` branch and the actual CPU-side
GPUSTAT sample. It does not, by itself, prove CRTC progression; the GPU Timing
pane and GP1(05h)/GP1(07h)/GP1(08h) write history are still required to
distinguish a permanent-VBlank configuration from a stalled CRTC event. Note
that GP1(06h) is the horizontal display range; GP1(07h) is the vertical range
whose equal Y1/Y2 values are the current permanent-VBlank candidate.
