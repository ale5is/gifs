#!/usr/bin/env python3
"""Capture the SCPH-5501 BIOS GPUSTAT wait without a multi-GB CPU trace.

Run only against a fresh, isolated DuckStation session booted from reset with
the GDB server enabled. The script leaves the emulated CPU paused and removes
its temporary breakpoints before exiting. It does not resume the emulator.
"""

from __future__ import annotations

import argparse
import json
import socket
import sys
from typing import Any


BIOS_BRANCH = 0x80059D58  # relocated BFC41D58: beq t0, zero, after_wait
BIOS_LOOP = 0x80059D84    # relocated BFC41D84: lw t4, 0(a1)
BIOS_TEST = 0x80059D94    # relocated BFC41D94: beq t6, zero, BIOS_LOOP
BIOS_AFTER = 0x80059D9C   # relocated BFC41D9C: first instruction after wait
GPUSTAT_GDB = 0xBF801814  # KSEG1 alias used by the existing GDB MMIO probes


def packet(payload: bytes) -> bytes:
    return b"$" + payload + b"#" + f"{sum(payload) & 0xFF:02x}".encode("ascii")


def receive_packet(sock: socket.socket, timeout: float) -> bytes:
    sock.settimeout(timeout)
    while True:
        char = sock.recv(1)
        if not char:
            raise ConnectionError("DuckStation closed the GDB connection")
        if char == b"$":
            break

    payload = bytearray()
    while True:
        char = sock.recv(1)
        if not char:
            raise ConnectionError("DuckStation closed a partial GDB packet")
        if char == b"#":
            break
        payload.extend(char)

    checksum = sock.recv(2)
    if len(checksum) != 2:
        raise ConnectionError("Incomplete GDB checksum")
    expected = f"{sum(payload) & 0xFF:02x}".encode("ascii")
    if checksum.lower() != expected:
        sock.sendall(b"-")
        raise ValueError(f"GDB checksum mismatch: expected {expected!r}, got {checksum!r}")
    sock.sendall(b"+")
    return bytes(payload)


def command(sock: socket.socket, payload: bytes, timeout: float = 10.0) -> bytes:
    sock.sendall(packet(payload))
    return receive_packet(sock, timeout)


def register(sock: socket.socket, number: int) -> int:
    raw = command(sock, f"p{number:x}".encode("ascii"))
    if not raw or raw == b"E01":
        raise RuntimeError(f"Could not read RSP register p{number:x}: {raw!r}")
    return int.from_bytes(bytes.fromhex(raw.decode("ascii")), "little")


def memory_u32(sock: socket.socket, address: int) -> int:
    raw = command(sock, f"m{address:08x},4".encode("ascii"))
    if len(raw) != 8:
        raise RuntimeError(f"Could not read 4 bytes at 0x{address:08X}: {raw!r}")
    return int.from_bytes(bytes.fromhex(raw.decode("ascii")), "little")


def breakpoint(sock: socket.socket, address: int, enabled: bool) -> None:
    operation = b"Z1" if enabled else b"z1"
    result = command(sock, operation + f",{address:08x},4".encode("ascii"))
    if result != b"OK":
        raise RuntimeError(f"Breakpoint {'set' if enabled else 'clear'} failed at 0x{address:08X}: {result!r}")


def snapshot(sock: socket.socket, stage: str) -> dict[str, Any]:
    # RSP register numbers are hexadecimal: p8=t0, p3=v1, p2=v0, p25=PC.
    regs = {
        "pc": register(sock, 0x25),
        "t0": register(sock, 8),
        "t1": register(sock, 9),
        "t2": register(sock, 10),
        "t3": register(sock, 11),
        "t4": register(sock, 12),
        "t5": register(sock, 13),
        "t6": register(sock, 14),
        "v0": register(sock, 2),
        "v1": register(sock, 3),
        "a0": register(sock, 4),
        "a1": register(sock, 5),
        "status": register(sock, 0x20),
        "cause": register(sock, 0x24),
    }
    # Do not read the MMIO register at the branch or loop-entry breakpoints:
    # DuckStation synchronizes the CRTC on GPUSTAT reads, which could advance
    # the field before the BIOS executes its own sample. At the loop-test
    # breakpoint, the BIOS has already sampled t4 and computed t6.
    if stage == "first_loop_test":
        regs["gpustat_after_cpu_sample"] = memory_u32(sock, GPUSTAT_GDB)
    regs["stage"] = stage
    return regs


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=19003)
    parser.add_argument("--timeout", type=float, default=180.0)
    args = parser.parse_args()

    addresses = (BIOS_BRANCH, BIOS_LOOP, BIOS_TEST, BIOS_AFTER)
    installed: list[int] = []
    try:
        with socket.create_connection((args.host, args.port), timeout=5.0) as sock:
            sock.settimeout(5.0)
            paused = False
            try:
                print("GDB stop status:", command(sock, b"?").decode("ascii", errors="replace"))
                for address in addresses:
                    breakpoint(sock, address, True)
                    installed.append(address)

                paused = False
                stop = command(sock, b"c", args.timeout)
                paused = True
                print("First stop:", stop.decode("ascii", errors="replace"))
                first = snapshot(sock, "first_stop")
                print(json.dumps(first, indent=2, sort_keys=True))

                if first["pc"] == BIOS_BRANCH and first["t0"] != 0:
                    paused = False
                    stop = command(sock, b"c", args.timeout)
                    paused = True
                    print("Wait-path stop:", stop.decode("ascii", errors="replace"))
                    second = snapshot(sock, "wait_path_stop")
                    print(json.dumps(second, indent=2, sort_keys=True))

                    if second["pc"] == BIOS_LOOP:
                        paused = False
                        stop = command(sock, b"c", args.timeout)
                        paused = True
                        print("First loop-test stop:", stop.decode("ascii", errors="replace"))
                        third = snapshot(sock, "first_loop_test")
                        print(json.dumps(third, indent=2, sort_keys=True))
                elif first["pc"] == BIOS_LOOP:
                    # The debugger may attach after the CPU has already entered
                    # the loop, so the first stop can be the loop-entry address.
                    paused = False
                    stop = command(sock, b"c", args.timeout)
                    paused = True
                    print("First loop-test stop:", stop.decode("ascii", errors="replace"))
                    second = snapshot(sock, "first_loop_test")
                    print(json.dumps(second, indent=2, sort_keys=True))
                elif first["pc"] == BIOS_TEST:
                    # Attached between the load/xor/and and the branch.
                    second = snapshot(sock, "first_loop_test")
                    print(json.dumps(second, indent=2, sort_keys=True))
                elif first["pc"] == BIOS_BRANCH:
                    print("t0 is zero: BIOS skips the bit-31 wait on this path.")

                print("CPU remains paused; no continue command is sent after the final snapshot.")
            finally:
                if not paused:
                    try:
                        sock.sendall(b"\x03")
                        receive_packet(sock, 5.0)
                        paused = True
                    except Exception:
                        pass
                for address in reversed(installed):
                    try:
                        breakpoint(sock, address, False)
                    except Exception as exc:  # preserve the evidence even if cleanup fails
                        print(f"WARNING: could not clear breakpoint 0x{address:08X}: {exc}", file=sys.stderr)
    except Exception as exc:
        print(f"Capture failed: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
