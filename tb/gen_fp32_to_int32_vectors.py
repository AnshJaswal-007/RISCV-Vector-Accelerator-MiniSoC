#!/usr/bin/env python3
"""
Generate independently calculated FP32-to-signed-INT32 (RTZ) test vectors
using Python exact rational arithmetic (fractions.Fraction).

NO floating-point arithmetic is used in the golden model.

Chosen Phase 3D specification (NOT full IEEE-754 / RISC-V compliance):
  - Rounding mode       : Truncation toward zero (RTZ)
  - Output format       : Signed 32-bit two's-complement integer [-2^31, 2^31 - 1]
  - Invalid conversion  : NaN, +/-Inf, or truncated result outside [-2^31, 2^31 - 1]
                          returns 0x80000000 and Exception = 1
  - Valid conversions   : including exact -2147483648 (0xCF000000), return Exception = 0
  - Overflow / Underflow: always 0
"""

import random
from fractions import Fraction
from pathlib import Path

INT32_MIN = -(1 << 31)
INT32_MAX = (1 << 31) - 1
INVALID_OUT = 0x80000000


def unpack_f32(bits: int):
    bits &= 0xFFFFFFFF
    sign = (bits >> 31) & 1
    exp = (bits >> 23) & 0xFF
    mant = bits & 0x7FFFFF
    is_zero = (exp == 0) and (mant == 0)
    is_sub = (exp == 0) and (mant != 0)
    is_inf = (exp == 0xFF) and (mant == 0)
    is_nan = (exp == 0xFF) and (mant != 0)
    return sign, exp, mant, is_zero, is_sub, is_inf, is_nan


def trunc_toward_zero(val: Fraction) -> int:
    if val >= 0:
        return val.numerator // val.denominator
    return -((-val.numerator) // val.denominator)


def fp32_to_int32_golden(bits: int):
    sign, exp, mant, is_zero, is_sub, is_inf, is_nan = unpack_f32(bits)

    if is_inf or is_nan:
        return INVALID_OUT, 1, 0, 0

    if is_zero:
        return 0, 0, 0, 0

    if is_sub:
        val = Fraction(mant, 1 << 149)
    else:
        sig = (1 << 23) | mant
        shift = exp - 150
        if shift >= 0:
            val = Fraction(sig << shift, 1)
        else:
            val = Fraction(sig, 1 << (-shift))
    if sign:
        val = -val

    t = trunc_toward_zero(val)
    if t < INT32_MIN or t > INT32_MAX:
        return INVALID_OUT, 1, 0, 0
    return t & 0xFFFFFFFF, 0, 0, 0


def build_vectors():
    vectors = []  # (cat, a)
    # cat: 0=directed, 1=phase3a_regression, 2=random

    def add(cat, a):
        vectors.append((cat, a & 0xFFFFFFFF))

    # --- Category 1: ALL 16 Phase 3A FCVT baseline vectors ---
    add(1, 0x40600000)  # 3.5
    add(1, 0xC0600000)  # -3.5
    add(1, 0x3F800000)  # 1.0
    add(1, 0xBF800000)  # -1.0
    add(1, 0x00000000)  # +0.0
    add(1, 0x80000000)  # -0.0
    add(1, 0x3F000000)  # 0.5
    add(1, 0xBF000000)  # -0.5
    add(1, 0x3F666666)  # ~0.9
    add(1, 0xBF666666)  # ~-0.9
    add(1, 0x4B000001)  # 8388609.0 (exp=150)
    add(1, 0x4EFFFFFF)  # 2147483520.0 (largest positive FP32 < 2^31)
    add(1, 0x00000001)  # min subnormal
    add(1, 0x7F800000)  # +Inf
    add(1, 0xFF800000)  # -Inf
    add(1, 0x7FC00000)  # qNaN

    # --- Category 0: Directed boundary & corner cases ---
    # Required exact boundaries
    add(0, 0x4EFFFFFF)  # largest positive FP32 < 2^31 (valid)
    add(0, 0x4F000000)  # +2^31 (invalid)
    add(0, 0x4F000001)  # > +2^31 (invalid)
    add(0, 0xCF000000)  # -2^31 (EXACT INT32_MIN, VALID!)
    add(0, 0xCF000001)  # < -2^31 (invalid)
    add(0, 0xCEFFFFFF)  # -2147483520.0 (valid)

    # Just below 1.0 and just above 1.0
    add(0, 0x3F7FFFFF)  # 0.99999994 -> 0
    add(0, 0xBF7FFFFF)  # -0.99999994 -> 0
    add(0, 0x3F800001)  # 1.0000001 -> 1
    add(0, 0xBF800001)  # -1.0000001 -> -1
    add(0, 0x3FFFFFFF)  # 1.9999999 -> 1
    add(0, 0xBFFFFFFF)  # -1.9999999 -> -1

    # Exact powers of two & fractions across exponent range
    add(0, 0x40000000)  # 2.0
    add(0, 0xC0000000)  # -2.0
    add(0, 0x40400000)  # 3.0
    add(0, 0xC0400000)  # -3.0
    add(0, 0x407FFFFF)  # 3.9999998 -> 3
    add(0, 0xC07FFFFF)  # -3.9999998 -> -3
    add(0, 0x42F6E979)  # ~123.456 -> 123
    add(0, 0xC2F6E979)  # ~-123.456 -> -123
    add(0, 0x4AFFFFFF)  # exp=149 (right shift 1)
    add(0, 0xCAFFFFFF)  # exp=149 negative
    add(0, 0x4B000000)  # 2^23 exact (exp=150, shift 0)
    add(0, 0xCB000000)  # -2^23 exact
    add(0, 0x4B7FFFFF)  # 2^24 - 1 (exp=150)
    add(0, 0xCB7FFFFF)  # -(2^24 - 1)
    add(0, 0x4B800000)  # 2^24 (exp=151, left shift 1)
    add(0, 0xCB800000)  # -2^24
    add(0, 0x4E800000)  # 2^30 (exp=157, left shift 7)
    add(0, 0xCE800000)  # -2^30

    # Large overflow floats
    add(0, 0x4F800000)  # +2^32 (invalid)
    add(0, 0xCF800000)  # -2^32 (invalid)
    add(0, 0x7F7FFFFF)  # +FLT_MAX (invalid)
    add(0, 0xFF7FFFFF)  # -FLT_MAX (invalid)

    # Subnormals & signed zeros
    add(0, 0x007FFFFF)  # +max subnormal -> 0
    add(0, 0x807FFFFF)  # -max subnormal -> 0
    add(0, 0x80000001)  # -min subnormal -> 0
    add(0, 0x00800000)  # +min normal -> 0
    add(0, 0x80800000)  # -min normal -> 0

    # NaN variants
    add(0, 0x7FC12345)  # +qNaN payload
    add(0, 0xFFC00001)  # -qNaN payload
    add(0, 0x7F800001)  # +sNaN
    add(0, 0xFF800001)  # -sNaN

    # --- Category 2: 2,500 reproducible randomized vectors ---
    rng = random.Random(0x20260304)
    for _ in range(2500):
        bucket = rng.randrange(10)
        if bucket in (0, 1, 2):
            # In-range integers & fractions (exp 126..157)
            s = rng.randrange(2)
            e = rng.randint(126, 157)
            m = rng.randrange(1 << 23)
            add(2, (s << 31) | (e << 23) | m)
        elif bucket == 3:
            # Right on the INT32 overflow boundary (exp 157..160)
            s = rng.randrange(2)
            e = rng.randint(157, 160)
            m = rng.choice([0, 1, 0x7FFFFE, 0x7FFFFF, rng.randrange(1 << 23)])
            add(2, (s << 31) | (e << 23) | m)
        elif bucket == 4:
            # Subnormals and tiny normals
            s = rng.randrange(2)
            e = rng.choice([0, 1, 100, 125, 126])
            m = rng.randrange(1, 1 << 23)
            add(2, (s << 31) | (e << 23) | m)
        elif bucket == 5:
            # Specials
            add(2, rng.choice([
                0x00000000, 0x80000000, 0x7F800000, 0xFF800000,
                0x7FC00000, 0xFFC00005, 0x7F800001, 0xFF800007
            ]))
        else:
            add(2, rng.getrandbits(32))

    return vectors


def main():
    out_path = Path("tb/fp32_to_int32_vectors.hex")
    vectors = build_vectors()
    with out_path.open("w", encoding="ascii") as f:
        for cat, a in vectors:
            exp_res, exc, ovf, unf = fp32_to_int32_golden(a)
            f.write(f"{cat:x} {a:08x} {exp_res:08x} {exc:x} {ovf:x} {unf:x}\n")
    counts = {0: 0, 1: 0, 2: 0}
    for cat, _ in vectors:
        counts[cat] += 1
    print(f"Wrote {len(vectors)} vectors to {out_path} (directed={counts[0]}, regression3A={counts[1]}, random={counts[2]})")


if __name__ == "__main__":
    main()
