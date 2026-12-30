#!/usr/bin/env python3
"""
Convert a flat little-endian raw binary image into a 32-bit word hex file
suitable for Verilog $readmemh (zero-padded to total_words).
"""

import struct
import sys
from pathlib import Path


def main():
    if len(sys.argv) != 4:
        print(f"Usage: {sys.argv[0]} <input.bin> <output.hex> <total_words>", file=sys.stderr)
        return 1

    in_path = Path(sys.argv[1])
    out_path = Path(sys.argv[2])
    total_words = int(sys.argv[3])

    data = in_path.read_bytes()
    max_bytes = total_words * 4
    if len(data) > max_bytes:
        print(f"ERROR: firmware size {len(data)} bytes exceeds RAM capacity {max_bytes} bytes", file=sys.stderr)
        return 1

    # Pad to multiple of 4 bytes first, then unpack as little-endian uint32
    rem = len(data) % 4
    if rem != 0:
        data += b"\x00" * (4 - rem)

    words = [w[0] for w in struct.iter_unpack("<I", data)]
    words.extend([0] * (total_words - len(words)))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    with out_path.open("w", encoding="ascii") as f:
        for w in words:
            f.write(f"{w:08x}\n")

    print(f"Converted {in_path} ({len(in_path.read_bytes())} bytes) -> {out_path} ({total_words} words, LE)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
