#!/usr/bin/env python3
"""
Generate independently calculated cycle-by-cycle verification vectors for
rtl/vector_unified_alu.v (Phase 3F.2) by importing unified_golden unchanged
from tb/gen_unified_alu_vectors.py.

Each vector line represents one stimulus/check step:
  <cat:1hex> <rst:1hex> <ce:1hex> <sel:1hex> <op:1hex> <no_clk:1hex>
  <operand:32hex> <exp_a:32hex> <exp_b:32hex> <exp_out:32hex>
  <exc:1hex> <ovf:1hex> <unf:1hex>

Categories:
  0 = Directed (async reset incl. FDIV 0/0->qNaN, reset priority, A/B load,
                all 16 opcodes with distinct 4-lane values, per-lane flags,
                special FP values across lanes, no stale flags)
  1 = Regression (original iCE=0 B-register corruption & op sweep while iCE=0)
  2 = Reproducible randomized vector-level sequence (600 cycles = 2,400 lane evals)
"""

import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gen_unified_alu_vectors import unified_golden

MASK32 = 0xFFFFFFFF
MASK128 = (1 << 128) - 1


def pack4(l3, l2, l1, l0):
    return ((l3 & MASK32) << 96) | ((l2 & MASK32) << 64) | ((l1 & MASK32) << 32) | (l0 & MASK32)


def eval_vec(op, va, vb):
    out = 0
    exc = 0
    ovf = 0
    unf = 0
    for lane in range(4):
        a = (va >> (lane * 32)) & MASK32
        b = (vb >> (lane * 32)) & MASK32
        r, e, o, u = unified_golden(op, a, b)
        out |= (r & MASK32) << (lane * 32)
        exc |= (e & 1) << lane
        ovf |= (o & 1) << lane
        unf |= (u & 1) << lane
    return out, exc, ovf, unf


def build_sequence():
    # Golden shadow registers
    reg_a = 0
    reg_b = 0
    rows = []

    def step(cat, rst, ce, sel, op, operand, no_clk=0):
        nonlocal reg_a, reg_b
        operand &= MASK128
        if rst:
            reg_a = 0
            reg_b = 0
        elif (not no_clk) and ce:
            if sel:
                reg_a = operand
            else:
                reg_b = operand
        out, exc, ovf, unf = eval_vec(op, reg_a, reg_b)
        rows.append((cat, rst, ce, sel, op, no_clk, operand, reg_a, reg_b, out, exc, ovf, unf))

    POISON1 = 0xDEAD_BEEF_CAFE_BABE_1111_2222_3333_4444
    POISON2 = 0x0F0F_F0F0_A5A5_5A5A_7654_3210_89AB_CDEF

    # Distinct integer vectors {Lane3, Lane2, Lane1, Lane0}
    INT_A = pack4(0x80000000, 0x12345678, 0x0000000A, 0xFFFFFFFF)
    INT_B = pack4(0x00000001, 0x0000000F, 0x00000019, 0x00000001)

    # Distinct FP32 vectors triggering different special behaviors per lane:
    #   Lane 0: normal finite (1.5, 2.25)
    #   Lane 1: power-of-2 / exact cancel / div-by-zero (1.0, 1.0) or (1.0, 0.0)
    #   Lane 2: overflow / underflow stress
    #   Lane 3: sNaN / Inf / negative
    FP_A = pack4(0x7F800001, 0x71800000, 0x3F800000, 0x3FC00000) # sNaN, 2^100, 1.0, 1.5
    FP_B = pack4(0x3F800000, 0x71800000, 0x00000000, 0x40100000) # 1.0,  2^100, +0.0, 2.25

    # --- 1. Asynchronous reset (no clock edge) & reset output semantics ---
    step(0, 1, 0, 0, 4, 0, no_clk=1)          # initial async reset -> OR(0,0)=0, flags=0
    step(0, 1, 0, 0, 2, 0, no_clk=1)          # reset + FDIV -> 0/0 = 4x qNaN, Exc=1111!

    # Load non-zero, then async reset with iCE=1 and NO clock edge
    step(0, 0, 1, 1, 4, INT_A)
    step(0, 0, 1, 0, 4, INT_B)
    step(0, 1, 1, 1, 2, POISON1, no_clk=1)    # clears A,B immediately; FDIV -> qNaN, Exc=1111
    step(0, 1, 1, 1, 11, POISON1)             # reset priority over iCE=1 (sel=1) on clk edge
    step(0, 1, 1, 0, 11, POISON2)             # reset priority over iCE=1 (sel=0) on clk edge
    step(0, 0, 0, 1, 11, POISON1)             # release reset with iCE=0 -> holds 0

    # --- 2. Original iCE=0 B-register corruption regression ---
    step(1, 0, 1, 1, 6, INT_A)                # load A only (B stays 0)
    step(1, 0, 0, 0, 6, POISON1)              # hold: B must stay 0 (not become A)
    step(1, 0, 1, 0, 6, INT_B)                # load B (A stays INT_A)
    step(1, 0, 0, 1, 6, POISON1)              # hold clk1 sel=1 -> XOR intact
    step(1, 0, 0, 0, 11, POISON2)             # hold clk2 sel=0 -> ADD ovf=0001 (not 1001!)
    step(1, 0, 0, 1, 12, POISON1)             # hold clk3 sel=1 -> SUB lane1 = FFFFFFF1

    # --- 3. Sweep all 16 opcodes while iCE=0 on distinct integer operands ---
    for op in range(16):
        step(1, 0, 0, op & 1, op, POISON1 if (op & 1) else POISON2)

    # --- 4. Distinct 4-lane SLL and SRA shift isolation ---
    step(0, 0, 1, 1, 7, pack4(0x80000000, 0x0000ABCD, 0x80000001, 0x12345678))
    step(0, 0, 1, 0, 7, pack4(31, 16, 1, 0))
    step(0, 0, 0, 0, 8, POISON1)              # same operands, SRA (no stale flags, no cross-lane)
    step(0, 0, 1, 1, 8, pack4(0x80000000, 0x7FFF0000, 0x80000001, 0xF0000001))
    step(0, 0, 1, 0, 8, pack4(31, 16, 1, 0))

    # --- 5. Independent per-lane FP flags (normal, Inf, sNaN, overflow, underflow, div/0) ---
    step(0, 0, 1, 1, 0, FP_A)
    step(0, 0, 1, 0, 0, FP_B)                 # FADD: lane3 sNaN(Exc=1), others normal
    step(0, 0, 0, 0, 1, POISON1)              # FMUL: lane3 sNaN(Exc=1), lane2 2^200(Ovf=1), lane1 0(ok), lane0 ok
    step(0, 0, 0, 0, 2, POISON2)              # FDIV: lane3 sNaN(Exc=1), lane2 1.0(ok), lane1 1/0(Inf,Exc=1,Ovf=0), lane0 ok
    step(0, 0, 0, 0, 3, POISON1)              # FSUB: lane3 sNaN(Exc=1), others ok
    step(0, 0, 0, 0, 9, POISON2)              # FCVT: lane3 sNaN(Exc=1), lane2 >INT_MAX(Exc=1), lane1 1, lane0 1
    step(0, 0, 0, 0, 15, POISON1)             # RSVD: all 0, all flags 0 (no stale flags!)

    # Per-lane underflow / overflow / exact-tiny / normal mix in FMUL
    step(0, 0, 1, 1, 1, pack4(0x00000001, 0x00800000, 0x71800000, 0x40000000)) # min_subn, 2^-126, 2^100, 2.0
    step(0, 0, 1, 0, 1, pack4(0x3F000000, 0x3F000000, 0x71800000, 0x40000000)) # 0.5, 0.5, 2^100, 2.0
    # Expected flags: Lane3 Unf=1, Lane2 exact 2^-127 Unf=0, Lane1 Ovf=1, Lane0 4.0 ok

    # Per-lane FCVT boundary vector: {CF000001(inv), CF000000(-2^31 ok), 4F000000(inv), 4EFFFFFF(ok)}
    step(0, 0, 1, 1, 9, pack4(0xCF000001, 0xCF000000, 0x4F000000, 0x4EFFFFFF))
    step(0, 0, 1, 0, 9, pack4(0x7F800001, 0x7F800000, 0x7FC00000, 0xFF800000)) # B ignored!
    # Expected Exc = 4'b1010

    # Switch to integer ADD on same registers to confirm no stale Exc and independent carry
    step(0, 0, 0, 0, 11, POISON1)
    # Switch to reserved opcode 15 -> all zeros, all flags zero
    step(0, 0, 0, 0, 15, POISON2)

    # Per-lane carry patterns on INT ADD: ovf = 1010 and 0101
    step(0, 0, 1, 1, 11, pack4(0xFFFFFFFF, 0x00000000, 0x80000000, 0x7FFFFFFF))
    step(0, 0, 1, 0, 11, pack4(0x00000001, 0x00000000, 0x80000000, 0x00000001))
    step(0, 0, 1, 1, 11, pack4(0x00000000, 0xFFFFFFFF, 0x00000000, 0xFFFFFFFF))
    step(0, 0, 1, 0, 11, pack4(0x00000000, 0x00000001, 0x00000000, 0x00000001))

    # --- 6. 600 reproducible randomized vector-level cycles (2,400 lane evals) ---
    rng = random.Random(0x20260307)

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

    for _ in range(600):
        rst = 1 if (rng.randrange(32) == 0) else 0
        ce = rng.randrange(2)
        sel = rng.randrange(2)
        op = rng.randrange(16)
        opd = pack4(rand_lane(), rand_lane(), rand_lane(), rand_lane())
        step(2, rst, ce, sel, op, opd, no_clk=0)

    return rows


def main():
    out_path = Path("tb/vector_unified_alu_vectors.hex")
    rows = build_sequence()
    with out_path.open("w", encoding="ascii") as f:
        for cat, rst, ce, sel, op, no_clk, opd, ea, eb, eo, ex, ov, un in rows:
            f.write(
                f"{cat:x} {rst:x} {ce:x} {sel:x} {op:x} {no_clk:x} "
                f"{opd:032x} {ea:032x} {eb:032x} {eo:032x} {ex:x} {ov:x} {un:x}\n"
            )
    counts = {0: 0, 1: 0, 2: 0}
    for r in rows:
        counts[r[0]] += 1
    print(f"Wrote {len(rows)} vector steps to {out_path} (directed={counts[0]}, regression={counts[1]}, random={counts[2]})")


if __name__ == "__main__":
    main()
