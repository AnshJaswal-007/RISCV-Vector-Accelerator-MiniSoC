#!/usr/bin/env python3
"""
Generate independently calculated verification vectors for rtl/unified_alu.v
(Phase 3F.1) by importing the existing exact-rational golden models for FP32
operations without modifying them, plus an exact integer model.

Categories:
  0 = Directed (all 16 opcodes, integer<->FP switching, special FP values,
                flag selection, transitions from invalid/overflow/underflow
                ops to ordinary/reserved ops, FCVT valid/invalid, reserved op 15)
  1 = Baseline regression cases (Phase 1 integer + Phase 3A FP)
  2 = Reproducible randomized interleaved operations (3,200 vectors: 200/opcode)
"""

import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from gen_fp32_add_sub_vectors import fp32_add_sub_golden
from gen_fp32_mul_vectors import fp32_mul_golden
from gen_fp32_div_vectors import fp32_div_golden
from gen_fp32_to_int32_vectors import fp32_to_int32_golden


def int_alu_golden(op: int, a: int, b: int):
    a &= 0xFFFFFFFF
    b &= 0xFFFFFFFF
    sh = b & 0x1F
    if op == 4:
        return a | b, 0, 0, 0
    if op == 5:
        return a & b, 0, 0, 0
    if op == 6:
        return a ^ b, 0, 0, 0
    if op == 7:
        return (a << sh) & 0xFFFFFFFF, 0, 0, 0
    if op == 8:
        sa = a - 0x100000000 if (a & 0x80000000) else a
        return (sa >> sh) & 0xFFFFFFFF, 0, 0, 0
    if op == 10:
        return (~a) & 0xFFFFFFFF, 0, 0, 0
    if op == 11:
        s = a + b
        return s & 0xFFFFFFFF, 0, (s >> 32) & 1, 0
    if op == 12:
        return (a - b) & 0xFFFFFFFF, 0, 0, 0
    if op == 13:
        return ((a * b) >> 32) & 0xFFFFFFFF, 0, 0, 0
    if op == 14:
        return (a * b) & 0xFFFFFFFF, 0, 0, 0
    return 0, 0, 0, 0


def unified_golden(op: int, a: int, b: int):
    a &= 0xFFFFFFFF
    b &= 0xFFFFFFFF
    if op == 0:
        return fp32_add_sub_golden(a, b, 0)
    if op == 1:
        return fp32_mul_golden(a, b)
    if op == 2:
        return fp32_div_golden(a, b)
    if op == 3:
        return fp32_add_sub_golden(a, b, 1)
    if op == 9:
        return fp32_to_int32_golden(a)
    if op == 15:
        return 0, 0, 0, 0
    return int_alu_golden(op, a, b)


def build_vectors():
    vectors = []  # (cat, op, a, b)

    def add(cat, op, a, b):
        vectors.append((cat, op & 0xF, a & 0xFFFFFFFF, b & 0xFFFFFFFF))

    # --- Category 1: Baseline regression cases (Phase 1 int + Phase 3A FP) ---
    # Phase 1 integer regressions
    add(1, 7, 0x12345678, 0)           # SLL by 0
    add(1, 7, 0x00000005, 3)           # SLL by 3
    add(1, 7, 0x00000001, 31)          # SLL by 31
    add(1, 7, 0xFFFFFFFF, 4)           # SLL by 4
    add(1, 8, 0x80000000, 1)           # SRA neg by 1
    add(1, 8, 0x12345678, 0)           # SRA by 0
    add(1, 8, 0x000000F0, 4)           # SRA pos by 4
    add(1, 8, 0x80000000, 4)           # SRA neg by 4
    add(1, 8, 0x80000000, 31)          # SRA neg by 31
    add(1, 12, 10, 25)                 # SUB 10 - 25 = -15
    add(1, 12, 0, 1)                   # SUB 0 - 1 = -1
    add(1, 12, 1, 0x80000000)          # SUB 1 - 0x80000000
    add(1, 12, 0x12345678, 0x9ABCDEF0) # SUB nontrivial
    add(1, 10, 0x420151EC, 0x4242147B) # orig ALU_Tb.sv vec (~a)

    # Phase 3A FP regressions
    add(1, 0, 0x3FC00000, 0x40100000)  # 1.5 + 2.25
    add(1, 0, 0x40500000, 0xC0500000)  # exact cancel
    add(1, 0, 0x3F800000, 0x33C00000)  # RNE round up
    add(1, 0, 0x3F800001, 0x33800000)  # RNE tie odd up
    add(1, 0, 0x7F7FFFFF, 0x7F7FFFFF)  # FLT_MAX + FLT_MAX
    add(1, 0, 0x00400000, 0x00400000)  # subn + subn -> normal
    add(1, 3, 0x3F800000, 0x3F800000)  # 1.0 - 1.0
    add(1, 3, 0x00D9C7DD, 0x00D9C7DD)  # small cancel
    add(1, 3, 0x00A355E6, 0x0098724E)  # small near cancel
    add(1, 3, 0x3F800000, 0x33800000)  # 1.0 - 2^-24
    add(1, 1, 0x3F800000, 0x3F800000)  # 1.0 * 1.0
    add(1, 1, 0x40000000, 0x40000000)  # 2.0 * 2.0
    add(1, 1, 0x3F800001, 0x3FC00000)  # mul tie-to-even
    add(1, 1, 0x3FFFFFFE, 0x3F800001)  # mul mant carry
    add(1, 1, 0x71800000, 0x71800000)  # 2^100 * 2^100
    add(1, 1, 0x7F000000, 0x40400000)  # exp==255 edge
    add(1, 1, 0x00000001, 0x40000000)  # min_subn * 2
    add(1, 1, 0x006CE3EE, 0x3F000000)  # 1e-38 * 0.5
    add(1, 2, 0x40C00000, 0x40000000)  # 6.0 / 2.0
    add(1, 2, 0xC0C00000, 0x40000000)  # -6.0 / 2.0
    add(1, 2, 0x3F800000, 0x40400000)  # 1.0 / 3.0
    add(1, 2, 0x3F800000, 0x00000000)  # 1.0 / 0.0
    add(1, 2, 0x00000000, 0x00000000)  # 0.0 / 0.0
    add(1, 9, 0x40600000, 0)           # 3.5 -> 3
    add(1, 9, 0xC0600000, 0)           # -3.5 -> -3
    add(1, 9, 0x4EFFFFFF, 0)           # valid max FP32 < 2^31
    add(1, 9, 0x4F000000, 0)           # +2^31 invalid
    add(1, 9, 0xCF000000, 0)           # -2^31 valid
    add(1, 9, 0xCF000001, 0)           # < -2^31 invalid

    # --- Category 0: Directed opcode sweep, switching & stale-flag checks ---
    # Sequence intentionally interleaves invalid/overflow/underflow ops with
    # ordinary ops and reserved opcode 15 using the SAME operands!
    # Stale-flag sequence 1: FDIV 1/0 (Exc=1) -> FADD 1.5+2.25 (0) -> RSVD (0)
    add(0, 2, 0x3F800000, 0x00000000)  # Exc=1
    add(0, 0, 0x3F800000, 0x00000000)  # SAME operands! Exc must be 0
    add(0, 15, 0x3F800000, 0x00000000) # Reserved -> 0, flags=0

    # Stale-flag sequence 2: FMUL overflow (Ovf=1) -> INT ADD no carry (Ovf=0) -> INT SUB
    add(0, 1, 0x71800000, 0x71800000)  # Ovf=1
    add(0, 11, 0x71800000, 0x71800000) # SAME operands! Ovf=0 (no unsigned carry)
    add(0, 12, 0x71800000, 0x71800000) # 0, flags=0

    # Stale-flag sequence 3: FMUL underflow (Unf=1) -> FCVT valid (0) -> OR -> RSVD
    add(0, 1, 0x00000001, 0x3F000000)  # Unf=1
    add(0, 9, 0x00000001, 0x3F000000)  # subn -> 0, Unf=0, Exc=0
    add(0, 4, 0x00000001, 0x3F000000)  # OR, flags=0
    add(0, 15, 0xFFFFFFFF, 0xFFFFFFFF) # RSVD -> 0, flags=0

    # Stale-flag sequence 4: FCVT invalid (Exc=1) -> INT ADD carry (Ovf=1, Exc=0) -> XOR
    add(0, 9, 0x7FC00000, 0x80000000)  # qNaN -> 0x80000000, Exc=1
    add(0, 11, 0x80000000, 0x80000000) # carry out -> Ovf=1, Exc=0
    add(0, 6, 0x80000000, 0x80000000)  # XOR -> 0, flags=0

    # Stale-flag sequence 5: FADD sNaN (Exc=1) -> FSUB same -> FDIV same -> AND
    add(0, 0, 0x7F800001, 0x3F800000)  # sNaN -> qNaN, Exc=1
    add(0, 3, 0x7F800001, 0x3F800000)  # sNaN -> qNaN, Exc=1
    add(0, 2, 0x7F800001, 0x3F800000)  # sNaN -> qNaN, Exc=1
    add(0, 5, 0x7F800001, 0x3F800000)  # AND -> 0x3F800000, flags=0

    # Stale-flag sequence 6: FCVT ignores operand B (even if B is sNaN)
    add(0, 9, 0x40600000, 0x7F800001)  # 3.5 -> 3, Exc=0 (B ignored!)
    add(0, 9, 0x40600000, 0x7F800000)  # 3.5 -> 3, Exc=0 (B ignored!)

    # Stale-flag sequence 7: FDIV Inf/Inf, 0/0, -1/+0, +1/-0, Inf/2, 2/Inf
    add(0, 2, 0x7F800000, 0xFF800000)
    add(0, 2, 0x00000000, 0x80000000)
    add(0, 2, 0xBF800000, 0x00000000)
    add(0, 2, 0x3F800000, 0x80000000)
    add(0, 2, 0x7F800000, 0x40000000)
    add(0, 2, 0x40000000, 0x7F800000)

    # All 16 opcodes with one fixed pair (quick sanity sweep across 0..15)
    for op in range(16):
        add(0, op, 0x3FC00000, 0x40100000)

    # INT MUL HI/LO and FADD/FSUB overflow switching
    add(0, 13, 0x12345678, 0x9ABCDEF0)
    add(0, 14, 0x12345678, 0x9ABCDEF0)
    add(0, 11, 0xFFFFFFFF, 0x00000001) # Ovf=1
    add(0, 12, 0x00000000, 0x00000001) # Ovf=0
    add(0, 3,  0xFF7FFFFF, 0x7F7FFFFF) # FSUB overflow (-Inf, Ovf=1)
    add(0, 15, 0xFF7FFFFF, 0x7F7FFFFF) # RSVD -> 0, flags=0

    # --- Category 2: 3,200 reproducible randomized interleaved vectors ---
    rng = random.Random(0x20260306)

    def rand_val():
        b = rng.randrange(10)
        if b == 0:
            return (rng.randrange(2) << 31) | rng.randrange(1, 1 << 23)
        if b == 1:
            return rng.choice([
                0x00000000, 0x80000000, 0x7F800000, 0xFF800000,
                0x7FC00000, 0xFFC00005, 0x7F800001, 0xFF800007
            ])
        if b == 2:
            return (rng.randrange(2) << 31) | (rng.randint(126, 160) << 23) | rng.randrange(1 << 23)
        return rng.getrandbits(32)

    ops = [op for op in range(16) for _ in range(200)]
    rng.shuffle(ops)
    for op in ops:
        add(2, op, rand_val(), rand_val())

    return vectors


def main():
    out_path = Path("tb/unified_alu_vectors.hex")
    vectors = build_vectors()
    with out_path.open("w", encoding="ascii") as f:
        for cat, op, a, b in vectors:
            exp_res, exc, ovf, unf = unified_golden(op, a, b)
            f.write(f"{cat:x} {op:x} {a:08x} {b:08x} {exp_res:08x} {exc:x} {ovf:x} {unf:x}\n")
    counts = {0: 0, 1: 0, 2: 0}
    for cat, _, _, _ in vectors:
        counts[cat] += 1
    print(f"Wrote {len(vectors)} vectors to {out_path} (directed={counts[0]}, regression={counts[1]}, random={counts[2]})")


if __name__ == "__main__":
    main()
