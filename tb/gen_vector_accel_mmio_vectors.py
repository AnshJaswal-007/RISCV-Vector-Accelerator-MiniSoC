#!/usr/bin/env python3
"""
Generate independently calculated 4-lane vector test cases for Phase 4C
(rtl/vector_accel_mmio.v) by reusing unified_golden from
tb/gen_unified_alu_vectors.py without modifying any prior files.

Format per line:
  <cat:1hex> <op:1hex> <a:32hex> <b:32hex> <exp_res:32hex> <exp_flags:3hex>
where exp_flags = (unf << 8) | (exc << 4) | ovf.
"""

import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gen_unified_alu_vectors import unified_golden

MASK32 = 0xFFFFFFFF


def pack4(l3, l2, l1, l0):
    return ((l3 & MASK32) << 96) | ((l2 & MASK32) << 64) | ((l1 & MASK32) << 32) | (l0 & MASK32)


def eval_vec(op, va, vb):
    out = 0
    ovf = 0
    exc = 0
    unf = 0
    for lane in range(4):
        a = (va >> (lane * 32)) & MASK32
        b = (vb >> (lane * 32)) & MASK32
        r, e, o, u = unified_golden(op, a, b)
        out |= (r & MASK32) << (lane * 32)
        ovf |= (o & 1) << lane
        exc |= (e & 1) << lane
        unf |= (u & 1) << lane
    flags = (unf << 8) | (exc << 4) | ovf
    return out, flags


def build_vectors():
    cases = []  # (cat, op, va, vb)

    # Category 0: Directed covering all 16 opcodes with distinct 4-lane values
    INT_A = pack4(0x80000000, 0x12345678, 0x0000000A, 0xFFFFFFFF)
    INT_B = pack4(0x00000001, 0x0000000F, 0x00000019, 0x00000001)
    for op in [4, 5, 6, 10, 11, 12, 13, 14, 15]:
        cases.append((0, op, INT_A, INT_B))

    # Distinct 4-lane shifts (0, 1, 16, 31)
    cases.append((0, 7, pack4(0x80000000, 0x0000ABCD, 0x80000001, 0x12345678), pack4(31, 16, 1, 0)))
    cases.append((0, 8, pack4(0x80000000, 0x7FFF0000, 0x80000001, 0xF0000001), pack4(31, 16, 1, 0)))

    # FP ops with distinct per-lane normal / special / flag behavior
    # Lane3=sNaN, Lane2=2^100, Lane1=1.0, Lane0=1.5
    FP_A = pack4(0x7F800001, 0x71800000, 0x3F800000, 0x3FC00000)
    FP_B = pack4(0x3F800000, 0x71800000, 0x00000000, 0x40100000)
    for op in [0, 1, 2, 3, 9]:
        cases.append((0, op, FP_A, FP_B))

    # Category 1: Phase 1/3A regressions (exact cancel, pow2 mul, subn, FCVT, div/0, ovf/unf)
    cases.append((1, 0, pack4(0x7F7FFFFF, 0x00400000, 0x3F800001, 0x40500000),
                        pack4(0x7F7FFFFF, 0x00400000, 0x33800000, 0xC0500000)))
    cases.append((1, 3, pack4(0x00D9C7DD, 0x00A355E6, 0x3F800000, 0x3F800000),
                        pack4(0x00D9C7DD, 0x0098724E, 0x33800000, 0x3F800000)))
    cases.append((1, 1, pack4(0x00000001, 0x00800000, 0x7F000000, 0x3F800000),
                        pack4(0x3F000000, 0x3F000000, 0x40400000, 0x3F800000)))
    cases.append((1, 1, pack4(0x3FFFFFFE, 0x3F800001, 0x40000000, 0x006CE3EE),
                        pack4(0x3F800001, 0x3FC00000, 0x40000000, 0x3F000000)))
    cases.append((1, 2, pack4(0x00000000, 0x3F800000, 0x3F800000, 0x40C00000),
                        pack4(0x00000000, 0x00000000, 0x40400000, 0x40000000)))
    cases.append((1, 9, pack4(0xCF000001, 0xCF000000, 0x4F000000, 0x4EFFFFFF),
                        pack4(0x7F800001, 0x7F800000, 0x7FC00000, 0xFF800000)))
    cases.append((1, 11, pack4(0xFFFFFFFF, 0x00000000, 0x80000000, 0x7FFFFFFF),
                         pack4(0x00000001, 0x00000000, 0x80000000, 0x00000001)))
    cases.append((1, 12, pack4(0x12345678, 0x00000001, 0x00000000, 0x0000000A),
                         pack4(0x9ABCDEF0, 0x80000000, 0x00000001, 0x00000019)))

    # Category 2: 200 reproducible randomized vector ops (800 lane evaluations)
    rng = random.Random(0x20260403)

    def rand_lane():
        b = rng.randrange(12)
        if b == 0:
            return (rng.randrange(2) << 31) | rng.randrange(1, 1 << 23)
        if b == 1:
            return rng.choice([
                0x00000000, 0x80000000, 0x7F800000, 0xFF800000,
                0x7FC00000, 0xFFC00005, 0x7F800001, 0xFF800007
            ])
        if b == 2:
            return (rng.randrange(2) << 31) | (rng.randint(126, 160) << 23) | rng.randrange(1 << 23)
        if b == 3:
            return (rng.randrange(2) << 31) | (rng.randint(1, 10) << 23) | rng.randrange(1 << 23)
        if b == 4:
            return (rng.randrange(2) << 31) | (rng.randint(245, 254) << 23) | rng.randrange(1 << 23)
        return rng.getrandbits(32)

    for i in range(200):
        op = i % 16 if i < 64 else rng.randrange(16)
        va = pack4(rand_lane(), rand_lane(), rand_lane(), rand_lane())
        vb = pack4(rand_lane(), rand_lane(), rand_lane(), rand_lane())
        cases.append((2, op, va, vb))

    return cases


def main():
    out_path = Path("tb/vector_accel_mmio_vectors.hex")
    cases = build_vectors()
    with out_path.open("w", encoding="ascii") as f:
        for cat, op, va, vb in cases:
            out, flags = eval_vec(op, va, vb)
            f.write(f"{cat:x} {op:x} {va:032x} {vb:032x} {out:032x} {flags:03x}\n")
    counts = {0: 0, 1: 0, 2: 0}
    for cat, _, _, _ in cases:
        counts[cat] += 1
    print(f"Wrote {len(cases)} MMIO vector ops to {out_path} (directed={counts[0]}, regression={counts[1]}, random={counts[2]})")


if __name__ == "__main__":
    main()
