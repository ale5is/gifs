#!/usr/bin/env python3
"""Extract only the root files needed to verify a CTR BIN without a full ISO dump."""
from __future__ import annotations
import os
import struct
import sys

ROOT_FILES = ("BIGFILE.BIG", "SYSTEM.CNF", "SCUS_944.26", "GASMODSC.BIN")
USER_DATA_SIZE = 2048

def main() -> int:
    if len(sys.argv) != 3:
        raise SystemExit("usage: Extract-CtrIsoRootFiles.py INPUT.BIN OUTPUT_DIRECTORY")
    source_path, output_directory = sys.argv[1:]
    os.makedirs(output_directory, exist_ok=True)
    with open(source_path, "rb") as source:
        sector_size = data_offset = None
        pvd = b""
        for candidate_size, candidate_offset in ((2352, 24), (2352, 16), (2048, 0)):
            source.seek(16 * candidate_size + candidate_offset)
            candidate = source.read(USER_DATA_SIZE)
            if len(candidate) == USER_DATA_SIZE and candidate[0] == 1 and candidate[1:6] == b"CD001" and candidate[6] == 1:
                sector_size, data_offset, pvd = candidate_size, candidate_offset, candidate
                break
        if sector_size is None:
            raise RuntimeError("Could not locate an ISO9660 primary volume descriptor in the BIN.")
        def read_sector(lba: int) -> bytes:
            source.seek(lba * sector_size + data_offset)
            data = source.read(USER_DATA_SIZE)
            if len(data) != USER_DATA_SIZE:
                raise RuntimeError(f"Truncated ISO sector at LBA {lba}.")
            return data
        root_record = pvd[156:190]
        if len(root_record) < 34 or root_record[0] < 34:
            raise RuntimeError("Invalid ISO9660 root directory record.")
        root_extent = struct.unpack_from("<I", root_record, 2)[0]
        root_size = struct.unpack_from("<I", root_record, 10)[0]
        root_data = b"".join(read_sector(root_extent + offset) for offset in range((root_size + USER_DATA_SIZE - 1) // USER_DATA_SIZE))[:root_size]
        found: dict[str, tuple[int, int]] = {}
        position = 0
        while position < len(root_data):
            record_length = root_data[position]
            if record_length == 0:
                position = ((position // USER_DATA_SIZE) + 1) * USER_DATA_SIZE
                continue
            record = root_data[position : position + record_length]
            if len(record) < 34 or record_length < 34:
                raise RuntimeError(f"Invalid ISO9660 directory record at byte {position}.")
            name_length = record[32]
            raw_name = record[33 : 33 + name_length].decode("ascii", errors="replace")
            name = raw_name.split(";", 1)[0].upper()
            if name in ROOT_FILES:
                found[name] = (struct.unpack_from("<I", record, 2)[0], struct.unpack_from("<I", record, 10)[0])
            position += record_length
        missing = sorted(set(ROOT_FILES) - set(found))
        if missing:
            raise RuntimeError("Required ISO root files are missing: " + ", ".join(missing))
        for name in ROOT_FILES:
            extent, size = found[name]
            destination = os.path.join(output_directory, name)
            remaining = size
            lba = extent
            with open(destination, "wb") as output:
                while remaining:
                    sector = read_sector(lba)
                    count = min(USER_DATA_SIZE, remaining)
                    output.write(sector[:count])
                    remaining -= count
                    lba += 1
            actual_size = os.path.getsize(destination)
            if actual_size != size:
                raise RuntimeError(f"Extracted {name} size mismatch: {actual_size} != {size}.")
            print(f"{name}: {size} bytes")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
