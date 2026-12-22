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
BIOS_GPU_QUEUE = 0xBFC03F8C  # BIOS helper enqueues the GPU command word supplied in a0


def packet(payload: bytes) -> bytes:
    return b"$" + payload + b"#" + f"{sum(payload) & 0xFF:02x}".encode("ascii")


def recv_exact(sock: socket.socket, count: int) -> bytes:
    data = bytearray()
    while len(data) < count:
        chunk = sock.recv(count - len(data))
        if not chunk:
            raise ConnectionError("DuckStation closed the GDB connection")
        data.extend(chunk)
    return bytes(data)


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

    checksum = recv_exact(sock, 2)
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
    # Never read GPUSTAT through GDB: that MMIO read synchronizes pending CRTC
    # time. CPU-side samples are already in v1 (initial), t4 (current), and t6
    # (masked difference).
    regs["stage"] = stage
    return regs


def continue_until(
    sock: socket.socket,
    targets: set[int],
    timeout: float,
    max_queue_hits: int,
    state: dict[str, bool],
) -> tuple[bytes, int, list[dict[str, int]], bool]:
    """Continue through BIOS GP1 queue submissions until a requested PC stops."""
    queue_writes: list[dict[str, int]] = []
    while True:
        state["running"] = True
        state["paused"] = False
        stop = command(sock, b"c", timeout)
        state["running"] = False
        state["paused"] = True
        pc = register(sock, 0x25)
        if pc in targets:
            return stop, pc, queue_writes, False
        if pc != BIOS_GPU_QUEUE:
            return stop, pc, queue_writes, True
        value = register(sock, 4)
        queue_writes.append(
            {
                "pc": pc,
                "a0": value,
                "opcode": (value >> 24) & 0xFF,
                "parameter": value & 0x00FFFFFF,
                "ra": register(sock, 0x1F),
            }
        )
        if len(queue_writes) >= max_queue_hits:
            return stop, pc, queue_writes, True


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=19003)
    parser.add_argument("--timeout", type=float, default=180.0)
    parser.add_argument("--max-queue-hits", type=int, default=512)
    args = parser.parse_args()
    if args.max_queue_hits < 1:
        parser.error("--max-queue-hits must be at least 1")

    addresses = (BIOS_GPU_QUEUE, BIOS_BRANCH, BIOS_LOOP, BIOS_TEST, BIOS_AFTER)
    installed: list[int] = []
    state = {"running": False, "paused": False}
    all_queue_writes: list[dict[str, int]] = []
    try:
        with socket.create_connection((args.host, args.port), timeout=5.0) as sock:
            sock.settimeout(5.0)
            try:
                print("GDB stop status:", command(sock, b"?").decode("ascii", errors="replace"))
                for address in addresses:
                    breakpoint(sock, address, True)
                    installed.append(address)

                stop, first_pc, queue_writes, stopped_unexpectedly = continue_until(
                    sock, {BIOS_BRANCH, BIOS_LOOP, BIOS_TEST, BIOS_AFTER}, args.timeout, args.max_queue_hits, state
                )
                print("First stop:", stop.decode("ascii", errors="replace"))
                all_queue_writes.extend(queue_writes)
                if stopped_unexpectedly:
                    raise RuntimeError(f"Unexpected/limited stop at 0x{first_pc:08X}; partial queue history is shown above")
                first = snapshot(sock, "first_stop")
                first["pc"] = first_pc
                print(json.dumps(first, indent=2, sort_keys=True))

                if first["pc"] == BIOS_BRANCH and first["t0"] != 0:
                    stop, next_pc, more_queue_writes, stopped_unexpectedly = continue_until(
                        sock, {BIOS_LOOP, BIOS_TEST, BIOS_AFTER}, args.timeout, args.max_queue_hits, state
                    )
                    print("Wait-path stop:", stop.decode("ascii", errors="replace"))
                    all_queue_writes.extend(more_queue_writes)
                    if stopped_unexpectedly:
                        raise RuntimeError(f"Unexpected/limited stop at 0x{next_pc:08X}; partial queue history is shown above")
                    second = snapshot(sock, "wait_path_stop")
                    second["pc"] = next_pc
                    print(json.dumps(second, indent=2, sort_keys=True))

                    if second["pc"] == BIOS_LOOP:
                        stop, next_pc, more_queue_writes, stopped_unexpectedly = continue_until(
                            sock, {BIOS_TEST, BIOS_AFTER}, args.timeout, args.max_queue_hits, state
                        )
                        print("First loop-test stop:", stop.decode("ascii", errors="replace"))
                        all_queue_writes.extend(more_queue_writes)
                        if stopped_unexpectedly:
                            raise RuntimeError(f"Unexpected/limited stop at 0x{next_pc:08X}; partial queue history is shown above")
                        third = snapshot(sock, "first_loop_test")
                        third["pc"] = next_pc
                        print(json.dumps(third, indent=2, sort_keys=True))
                        if next_pc == BIOS_TEST:
                            stop, branch_pc, more_queue_writes, stopped_unexpectedly = continue_until(
                                sock, {BIOS_LOOP, BIOS_AFTER}, args.timeout, args.max_queue_hits, state
                            )
                            all_queue_writes.extend(more_queue_writes)
                            if stopped_unexpectedly:
                                raise RuntimeError(f"Unexpected/limited stop at 0x{branch_pc:08X}; partial queue history is shown above")
                            print("Executed loop branch:", stop.decode("ascii", errors="replace"))
                            print(json.dumps(snapshot(sock, "branch_result"), indent=2, sort_keys=True))
                    elif second["pc"] == BIOS_TEST:
                        third = snapshot(sock, "first_loop_test")
                        print(json.dumps(third, indent=2, sort_keys=True))
                        stop, next_pc, more_queue_writes, stopped_unexpectedly = continue_until(
                            sock, {BIOS_LOOP, BIOS_AFTER}, args.timeout, args.max_queue_hits, state
                        )
                        all_queue_writes.extend(more_queue_writes)
                        if stopped_unexpectedly:
                            raise RuntimeError(f"Unexpected/limited stop at 0x{next_pc:08X}; partial queue history is shown above")
                        print("Executed loop branch:", stop.decode("ascii", errors="replace"))
                        print(json.dumps(snapshot(sock, "branch_result"), indent=2, sort_keys=True))
                elif first["pc"] == BIOS_BRANCH:
                    # Execute the t0==0 branch and confirm the actual destination.
                    stop, next_pc, more_queue_writes, stopped_unexpectedly = continue_until(
                        sock, {BIOS_AFTER}, args.timeout, args.max_queue_hits, state
                    )
                    all_queue_writes.extend(more_queue_writes)
                    if stopped_unexpectedly:
                        raise RuntimeError(f"Unexpected/limited stop at 0x{next_pc:08X}; partial queue history is shown above")
                    print("Executed t0==0 branch:", stop.decode("ascii", errors="replace"))
                    print(json.dumps(snapshot(sock, "branch_result"), indent=2, sort_keys=True))
                elif first["pc"] == BIOS_LOOP:
                    # The debugger may attach after the CPU has already entered
                    # the loop, so the first stop can be the loop-entry address.
                    stop, next_pc, more_queue_writes, stopped_unexpectedly = continue_until(
                        sock, {BIOS_TEST, BIOS_AFTER}, args.timeout, args.max_queue_hits, state
                    )
                    print("First loop-test stop:", stop.decode("ascii", errors="replace"))
                    all_queue_writes.extend(more_queue_writes)
                    if stopped_unexpectedly:
                        raise RuntimeError(f"Unexpected/limited stop at 0x{next_pc:08X}; partial queue history is shown above")
                    second = snapshot(sock, "first_loop_test")
                    second["pc"] = next_pc
                    print(json.dumps(second, indent=2, sort_keys=True))
                    if next_pc == BIOS_TEST:
                        stop, branch_pc, more_queue_writes, stopped_unexpectedly = continue_until(
                            sock, {BIOS_LOOP, BIOS_AFTER}, args.timeout, args.max_queue_hits, state
                        )
                        all_queue_writes.extend(more_queue_writes)
                        if stopped_unexpectedly:
                            raise RuntimeError(f"Unexpected/limited stop at 0x{branch_pc:08X}; partial queue history is shown above")
                        print("Executed loop branch:", stop.decode("ascii", errors="replace"))
                        print(json.dumps(snapshot(sock, "branch_result"), indent=2, sort_keys=True))
                elif first["pc"] == BIOS_TEST:
                    # Attached between the load/xor/and and the branch.
                    second = snapshot(sock, "first_loop_test")
                    print(json.dumps(second, indent=2, sort_keys=True))
                    stop, branch_pc, more_queue_writes, stopped_unexpectedly = continue_until(
                        sock, {BIOS_LOOP, BIOS_AFTER}, args.timeout, args.max_queue_hits, state
                    )
                    all_queue_writes.extend(more_queue_writes)
                    if stopped_unexpectedly:
                        raise RuntimeError(f"Unexpected/limited stop at 0x{branch_pc:08X}; partial queue history is shown above")
                    print("Executed loop branch:", stop.decode("ascii", errors="replace"))
                    print(json.dumps(snapshot(sock, "branch_result"), indent=2, sort_keys=True))

                print("CPU remains paused; no continue command is sent after the final snapshot.")
                print("All BIOS GP1 queue submissions:")
                print(json.dumps(all_queue_writes, indent=2, sort_keys=True))
            finally:
                if state["running"] or (installed and not state["paused"]):
                    try:
                        sock.sendall(b"\x03")
                        receive_packet(sock, 5.0)
                        state["running"] = False
                        state["paused"] = True
                    except Exception:
                        print("WARNING: could not confirm the emulator paused; leaving temporary breakpoints in place", file=sys.stderr)
                if all_queue_writes:
                    print("Captured BIOS GPU queue submissions (including partial captures):")
                    print(json.dumps(all_queue_writes, indent=2, sort_keys=True))
                if state["paused"]:
                    for address in reversed(installed):
                        try:
                            breakpoint(sock, address, False)
                        except Exception as exc:  # preserve the evidence even if cleanup fails
                            print(f"WARNING: could not clear breakpoint 0x{address:08X}: {exc}", file=sys.stderr)
                elif installed:
                    print("WARNING: CPU pause was not confirmed; temporary breakpoints were not changed", file=sys.stderr)
    except Exception as exc:
        print(f"Capture failed: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
