#!/usr/bin/env python3
"""
Generate deterministic directed + randomized 4-lane vector test suites for
Phase 4E.1 bare-metal C firmware by importing unified_golden unchanged from
tb/gen_unified_alu_vectors.py.

Outputs:
  - firmware/tests/vec_suite_int.h   (opcodes 4..8, 10..15; 8 vectors/opcode = 88)
  - firmware/tests/vec_suite_fp.h    (opcodes 0..3, 9;      8 vectors/opcode = 40)
  - tb/soc/c_expected_int.hex        (independent scoreboard for tb_mini_soc_c)
  - tb/soc/c_expected_fp.hex         (independent scoreboard for tb_mini_soc_c)

Scoreboard hex format per line (matches EXEC order in C firmware):
  <op:1hex> <res_128b:32hex> <flags_32b:8hex>
"""

import random
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tb"))
from gen_unified_alu_vectors import unified_golden  # noqa: E402

MASK32 = 0xFFFFFFFF


def eval_vec4(op, a_words, b_words):
    res_words = []
    ovf = 0
    exc = 0
    unf = 0
    for lane in range(4):
        r, e, o, u = unified_golden(op, a_words[lane], b_words[lane])
        res_words.append(r & MASK32)
        ovf |= (o & 1) << lane
        exc |= (e & 1) << lane
        unf |= (u & 1) << lane
    flags = (unf << 8) | (exc << 4) | ovf
    return res_words, flags


def pack128_hex(words):
    return f"{words[3]:08x}{words[2]:08x}{words[1]:08x}{words[0]:08x}"


def rand_int_word(rng):
    b = rng.randrange(6)
    if b == 0:
        return rng.choice([0x00000000, 0x00000001, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFF])
    return rng.getrandbits(32)


def rand_fp_word(rng):
    b = rng.randrange(12)
    if b == 0:
        return (rng.randrange(2) << 31) | rng.randrange(1, 1 << 23)  # subnormal
    if b == 1:
        return rng.choice([
            0x00000000, 0x80000000, 0x7F800000, 0xFF800000,
            0x7FC00000, 0xFFC00005, 0x7F800001, 0xFF800007,
        ])
    if b == 2:
        return (rng.randrange(2) << 31) | (rng.randint(126, 160) << 23) | rng.randrange(1 << 23)
    if b == 3:
        return (rng.randrange(2) << 31) | (rng.randint(1, 10) << 23) | rng.randrange(1 << 23)
    if b == 4:
        return (rng.randrange(2) << 31) | (rng.randint(245, 254) << 23) | rng.randrange(1 << 23)
    return rng.getrandbits(32)


def build_int_suite(rng):
    cases = []  # (op, [a0..a3], [b0..b3])

    def add(op, a, b):
        cases.append((op, [x & MASK32 for x in a], [x & MASK32 for x in b]))

    # OR (4)
    add(4, [0xFFFFFFFF, 0x0000000A, 0x12345678, 0x80000000], [0x00000001, 0x00000019, 0x0000000F, 0x00000001])
    add(4, [0x00000000, 0x55555555, 0xF0F0F0F0, 0xAAAAAAAA], [0x00000000, 0xAAAAAAAA, 0x0F0F0F0F, 0x00000000])
    add(4, [0x80000000, 0x00000001, 0x00010000, 0x00000100], [0x7FFFFFFF, 0xFFFFFFFE, 0xFFFEFFFF, 0xFFFFFEFF])
    add(4, [0xDEADBEEF, 0xCAFEBABE, 0x01234567, 0x89ABCDEF], [0x00000000, 0xFFFFFFFF, 0x89ABCDEF, 0x01234567])

    # AND (5)
    add(5, [0xFFFFFFFF, 0x0000000A, 0x12345678, 0x80000000], [0x00000001, 0x00000019, 0x0000000F, 0x00000001])
    add(5, [0x00000000, 0x55555555, 0xF0F0F0F0, 0xAAAAAAAA], [0xFFFFFFFF, 0xAAAAAAAA, 0x0F0F0F0F, 0xFFFFFFFF])
    add(5, [0x80000001, 0x7FFFFFFE, 0x00FF00FF, 0xFF00FF00], [0x80000001, 0x7FFFFFFE, 0x0F0F0F0F, 0xF0F0F0F0])
    add(5, [0xDEADBEEF, 0xCAFEBABE, 0x01234567, 0x89ABCDEF], [0xFFFF0000, 0x0000FFFF, 0xF0F0F0F0, 0x0F0F0F0F])

    # XOR (6)
    add(6, [0xFFFFFFFF, 0x0000000A, 0x12345678, 0x80000000], [0x00000001, 0x00000019, 0x0000000F, 0x00000001])
    add(6, [0x55555555, 0x12345678, 0x00000000, 0xFFFFFFFF], [0xAAAAAAAA, 0x12345678, 0xFFFFFFFF, 0xFFFFFFFF])
    add(6, [0x80000000, 0x7FFFFFFF, 0xA5A5A5A5, 0x5A5A5A5A], [0x7FFFFFFF, 0x80000000, 0xA5A5A5A5, 0xA5A5A5A5])
    add(6, [0xDEADBEEF, 0xCAFEBABE, 0x01234567, 0x89ABCDEF], [0x11111111, 0x22222222, 0x33333333, 0x44444444])

    # SLL (7): variable shifts 0, 1, 15, 16, 31, and masked B[4:0] >= 32
    add(7, [0x12345678, 0x80000001, 0x0000ABCD, 0x00000001], [0, 1, 16, 31])
    add(7, [0xFFFFFFFF, 0x00000005, 0x80000000, 0x00010001], [4, 3, 1, 15])
    add(7, [0x12345678, 0x00000001, 0xDEADBEEF, 0x80000001], [32, 33, 48, 63])
    add(7, [0x00000000, 0x0000FFFF, 0xFFFF0000, 0x80000000], [31, 17, 16, 0xFFFFFFE1])

    # SRA (8): sign extension, shift 0, 1, 16, 31, and masked B[4:0] >= 32
    add(8, [0xF0000001, 0x80000001, 0x7FFF0000, 0x80000000], [0, 1, 16, 31])
    add(8, [0x000000F0, 0x80000000, 0xFFFFFFFF, 0x7FFFFFFF], [4, 4, 31, 31])
    add(8, [0x80000000, 0x80000000, 0x7FFFFFFF, 0xF0F0F0F0], [32, 33, 47, 63])
    add(8, [0x00000000, 0xC0000000, 0x40000000, 0x80000001], [31, 30, 30, 0xFFFFFFF0])

    # NOT (10): operand B ignored
    add(10, [0x420151EC, 0x00000000, 0xFFFFFFFF, 0x80000000], [0x4242147B, 0xFFFFFFFF, 0x00000000, 0x12345678])
    add(10, [0x55555555, 0xAAAAAAAA, 0x0F0F0F0F, 0xF0F0F0F0], [0x11111111, 0x22222222, 0x33333333, 0x44444444])
    add(10, [0x7FFFFFFF, 0x00000001, 0xFFFFFFFE, 0x12345678], [0xFFFFFFFF, 0xDEADBEEF, 0xCAFEBABE, 0x00000000])
    add(10, [0xDEADBEEF, 0xCAFEBABE, 0x0000FFFF, 0xFFFF0000], [0x00000001, 0x00000002, 0x00000003, 0x00000004])

    # ADD (11): unsigned carry-out flag patterns (0001, 1010, 0101, 1111)
    add(11, [0xFFFFFFFF, 0x0000000A, 0x12345678, 0x80000000], [0x00000001, 0x00000019, 0x0000000F, 0x00000001])
    add(11, [0x7FFFFFFF, 0x80000000, 0x00000000, 0xFFFFFFFF], [0x00000001, 0x80000000, 0x00000000, 0x00000001])
    add(11, [0xFFFFFFFF, 0x00000000, 0xFFFFFFFF, 0x00000000], [0x00000001, 0x00000000, 0x00000001, 0x00000000])
    add(11, [0xFFFFFFFF, 0x80000000, 0xFFFF0000, 0xC0000000], [0xFFFFFFFF, 0x80000000, 0x00010000, 0x40000000])

    # SUB (12): modulo-2^32 wrapping (Phase 1 regressions)
    add(12, [10, 0, 1, 0x12345678], [25, 1, 0x80000000, 0x9ABCDEF0])
    add(12, [0x80000000, 0x7FFFFFFF, 0xFFFFFFFF, 0x00000000], [1, 0xFFFFFFFF, 0xFFFFFFFF, 0x80000000])
    add(12, [0x00000005, 0x00000005, 0xDEADBEEF, 0x00000001], [0x00000005, 0x00000006, 0x00000001, 0xFFFFFFFF])
    add(12, [0xFFFFFFFF, 0x00000000, 0x80000000, 0x7FFFFFFF], [0x00000001, 0x00000000, 0x80000000, 0x80000000])

    # MUL_HI (13): unsigned upper 32 bits of 64-bit product
    add(13, [0xFFFFFFFF, 0x80000000, 0x12345678, 0x00000000], [0xFFFFFFFF, 0x00000002, 0x9ABCDEF0, 0xFFFFFFFF])
    add(13, [0x80000000, 0x00010000, 0xFFFFFFFF, 0x00000001], [0x80000000, 0x00010000, 0x00000002, 0xFFFFFFFF])
    add(13, [0xDEADBEEF, 0xCAFEBABE, 0x7FFFFFFF, 0xFFFF0000], [0x12345678, 0x87654321, 0x7FFFFFFF, 0x00010000])
    add(13, [0xFFFFFFFF, 0x40000000, 0x0000FFFF, 0xF0000000], [0x80000000, 0x00000004, 0x0000FFFF, 0x00000010])

    # MUL_LO (14): unsigned lower 32 bits of 64-bit product
    add(14, [0xFFFFFFFF, 0x80000000, 0x12345678, 0x00000000], [0xFFFFFFFF, 0x00000002, 0x9ABCDEF0, 0xFFFFFFFF])
    add(14, [0x80000000, 0x00010000, 0xFFFFFFFF, 0x00000001], [0x80000000, 0x00010000, 0x00000002, 0xFFFFFFFF])
    add(14, [0xDEADBEEF, 0xCAFEBABE, 0x7FFFFFFF, 0xFFFF0000], [0x12345678, 0x87654321, 0x7FFFFFFF, 0x00010000])
    add(14, [0x00000003, 0x00000007, 0xFFFFFFFF, 0x00001234], [0x00000005, 0x00000009, 0x00000001, 0x00005678])

    # RESERVED (15): must return zero result and zero flags even with special inputs
    add(15, [0x7F800001, 0x7F7FFFFF, 0xFFFFFFFF, 0xCF000001], [0x3F800000, 0x7F7FFFFF, 0x00000001, 0x00000000])
    add(15, [0x00000000, 0x80000000, 0x7FC00000, 0xFF800000], [0x00000000, 0x80000000, 0x7FC00000, 0x7F800000])
    add(15, [0xDEADBEEF, 0xCAFEBABE, 0x01234567, 0x89ABCDEF], [0xFEDCBA98, 0x76543210, 0x55555555, 0xAAAAAAAA])
    add(15, [0x3FC00000, 0x40000000, 0x3F800000, 0x00000001], [0x40100000, 0x40000000, 0x00000000, 0x3F000000])

    # 4 reproducible randomized 4-lane vectors per integer/reserved opcode
    for op in [4, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15]:
        for _ in range(4):
            a = [rand_int_word(rng) for _ in range(4)]
            b = [rand_int_word(rng) for _ in range(4)]
            add(op, a, b)

    return cases


def build_fp_suite(rng):
    cases = []

    def add(op, a, b):
        cases.append((op, [x & MASK32 for x in a], [x & MASK32 for x in b]))

    # FADD (0): normal, cancel, RNE tie, sNaN, overflow, subnormal->normal, signed zero, Inf
    add(0, [0x3FC00000, 0x3F800001, 0x40500000, 0x7F800001], [0x40100000, 0x33800000, 0xC0500000, 0x3F800000])
    add(0, [0x7F7FFFFF, 0x00400000, 0x80000000, 0x3F800000], [0x7F7FFFFF, 0x00400000, 0x80000000, 0x33C00000])
    add(0, [0x7F800000, 0x7F800000, 0x7FC00000, 0x00000001], [0xFF800000, 0x3F800000, 0x3F800000, 0x80000001])
    add(0, [0x3F800000, 0xC0000000, 0x4B800000, 0xFF7FFFFF], [0x33800000, 0x3F800000, 0x3F800000, 0xFF7FFFFF])

    # FMUL (1): 1*1, 2*2, RNE tie/carry, exact tiny (Unf=0), inexact tiny (Unf=1), Ovf, 0*Inf, sNaN
    add(1, [0x3F800000, 0x40000000, 0x3F800001, 0x3FFFFFFE], [0x3F800000, 0x40000000, 0x3FC00000, 0x3F800001])
    add(1, [0x00800000, 0x00000001, 0x71800000, 0x7F800001], [0x3F000000, 0x3F000000, 0x71800000, 0x3F800000])
    add(1, [0x00000000, 0x80000000, 0x7F000000, 0x006CE3EE], [0x7F800000, 0x3F800000, 0x40400000, 0x3F000000])
    add(1, [0x00000001, 0xBF800000, 0x7F800000, 0x7FC00000], [0x40000000, 0xBF800000, 0xFF800000, 0x40000000])

    # FDIV (2): exact, recurring, div-by-0, 0/0, Inf/Inf, Ovf, Unf, sNaN, subnormal
    add(2, [0x40C00000, 0xC0C00000, 0x3F800000, 0x3F800000], [0x40000000, 0x40000000, 0x40400000, 0x00000000])
    add(2, [0x00000000, 0x7F800000, 0xBF800000, 0x7F800001], [0x00000000, 0xFF800000, 0x00000000, 0x3F800000])
    add(2, [0x00800000, 0x00000001, 0x7F000000, 0x3F800000], [0x40000000, 0x40000000, 0x3F000000, 0x7F800000])
    add(2, [0x3F800000, 0x7F800000, 0x00000000, 0x40A00000], [0x80000000, 0x40000000, 0x80000000, 0x40000000])

    # FSUB (3): cancel, near cancel, 1-2^-24, -FLT_MAX-FLT_MAX, Inf-Inf, sNaN, signed zeros
    add(3, [0x3F800000, 0x00D9C7DD, 0x00A355E6, 0x3F800000], [0x3F800000, 0x00D9C7DD, 0x0098724E, 0x33800000])
    add(3, [0xFF7FFFFF, 0x7F800000, 0x7F800001, 0x00000000], [0x7F7FFFFF, 0x7F800000, 0x3F800000, 0x00000000])
    add(3, [0x80000000, 0x3FC00000, 0x00800000, 0x7F7FFFFF], [0x00000000, 0x40100000, 0x007FFFFF, 0xFF7FFFFF])
    add(3, [0x3F800001, 0xBF800000, 0x7FC00000, 0x00000001], [0x33800000, 0xBF800000, 0x3F800000, 0x00000002])

    # FCVT (9): 3.5, -3.5, INT32 boundaries, subnormal, zeros, Inf, qNaN, sNaN, B ignored
    add(9, [0x40600000, 0xC0600000, 0x3F000000, 0xBF000000], [0x7F800001, 0x7F800000, 0x7FC00000, 0xFF800000])
    add(9, [0x4EFFFFFF, 0x4F000000, 0xCF000000, 0xCF000001], [0x00000000, 0x11111111, 0x22222222, 0x33333333])
    add(9, [0x00000000, 0x80000000, 0x00000001, 0x007FFFFF], [0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF])
    add(9, [0x7F800000, 0xFF800000, 0x7FC00000, 0x7F800001], [0x00000000, 0x00000000, 0x00000000, 0x00000000])

    # 4 reproducible randomized 4-lane vectors per FP opcode
    for op in [0, 1, 2, 3, 9]:
        for _ in range(4):
            a = [rand_fp_word(rng) for _ in range(4)]
            b = [rand_fp_word(rng) for _ in range(4)]
            add(op, a, b)

    return cases


def write_outputs(cases, header_path, guard_name, array_name, count_name, sb_hex_path):
    header_path.parent.mkdir(parents=True, exist_ok=True)
    sb_hex_path.parent.mkdir(parents=True, exist_ok=True)

    lines = [
        f"/* Auto-generated by firmware/gen_c_test_vectors.py -- DO NOT EDIT MANUALLY. */",
        f"/* Expected values computed independently by tb/gen_unified_alu_vectors.py. */",
        f"#ifndef {guard_name}",
        f"#define {guard_name}",
        "",
        "#include <stdint.h>",
        '#include "test_common.h"',
        "",
        f"#define {count_name} ((uint32_t){len(cases)}U)",
        "",
        f"static const vaccel_vec_case_t {array_name}[{len(cases)}] = {{",
    ]

    sb_lines = []
    for idx, (op, a, b) in enumerate(cases):
        res, flags = eval_vec4(op, a, b)
        a_str = ", ".join(f"0x{w:08X}U" for w in a)
        b_str = ", ".join(f"0x{w:08X}U" for w in b)
        r_str = ", ".join(f"0x{w:08X}U" for w in res)
        lines.append(
            f"    {{ {op:2d}U, 0x{flags:04X}U, {{ {a_str} }}, {{ {b_str} }}, {{ {r_str} }} }},"
        )
        sb_lines.append(f"{op:x} {pack128_hex(res)} {flags:08x}")

    lines.extend([
        "};",
        "",
        f"#endif /* {guard_name} */",
        "",
    ])

    header_path.write_text("\n".join(lines), encoding="ascii")
    sb_hex_path.write_text("\n".join(sb_lines) + "\n", encoding="ascii")
    print(f"Wrote {len(cases)} 4-lane vectors -> {header_path} and {sb_hex_path}")


def main():
    rng = random.Random(0x202604E1)
    int_cases = build_int_suite(rng)
    fp_cases = build_fp_suite(rng)

    write_outputs(
        int_cases,
        ROOT / "firmware/tests/vec_suite_int.h",
        "VEC_SUITE_INT_H",
        "g_int_cases",
        "INT_CASE_COUNT",
        ROOT / "tb/soc/c_expected_int.hex",
    )
    write_outputs(
        fp_cases,
        ROOT / "firmware/tests/vec_suite_fp.h",
        "VEC_SUITE_FP_H",
        "g_fp_cases",
        "FP_CASE_COUNT",
        ROOT / "tb/soc/c_expected_fp.hex",
    )


if __name__ == "__main__":
    main()
