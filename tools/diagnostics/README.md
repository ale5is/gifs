# CTR runtime diagnostics

## BIOS GPUSTAT bit-31 wait

Use `capture_bios_gpustat_wait.py` only with a **fresh, isolated DuckStation
process** booted from reset on the run231 image. Do not attach it to an existing
DuckStation session, a user's normal profile, PID 7768, or any other protected
emulator process.

1. Copy the DuckStation portable executable/resources and BIOS into a unique
   temporary profile. Keep its `settings.ini` and GDB server settings private
   to that profile.
2. Enable the GDB server on port `19003`; do not reuse a port owned by another
   process. Boot from reset, not fastboot.
3. Start the capture from this repository root:

   ```powershell
   python tools/diagnostics/capture_bios_gpustat_wait.py --port 19003
   ```

4. The script stops at the relocated BIOS branch `0x80059D58`, records `t0`
   and the initial GPUSTAT sample in `v1`, then distinguishes the skipped path
   (`0x80059D9C`) from the bit-31 wait (`0x80059D84`). If the wait is taken, it
   captures the first loop test at `0x80059D94`, including `t4` (the GPUSTAT
   sample) and `t6` (the masked difference).
5. The CPU is left paused. While paused, record the DuckStation GPU Debugger
   Timing pane: current scanline, vertical total, current field, interlace,
   VBlank/display state. Also preserve the isolated log and the exact BIN hash.

The script deliberately avoids reading GPUSTAT through GDB at the branch and
loop-entry breakpoints: `GPU::ReadRegister(4)` synchronizes pending CRTC time,
so an extra debugger read there could advance the field before the BIOS's own
sample. It reads the MMIO register only after the first loop-test instruction
has already sampled it. It does not enable native CPU tracing, which previously
grew to multiple gigabytes. It never resumes the emulator after the final
snapshot; temporary breakpoints are removed and the CPU remains paused.

This capture resolves the BIOS caller's `t0` branch and the actual CPU-side
GPUSTAT sample. It does not, by itself, prove CRTC progression; the GPU Timing
pane and GP1(05h)/GP1(07h)/GP1(08h) write history are still required to
distinguish a permanent-VBlank configuration from a stalled CRTC event. Note
that GP1(06h) is the horizontal display range; GP1(07h) is the vertical range
whose equal Y1/Y2 values are the current permanent-VBlank candidate.
