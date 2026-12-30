#!/usr/bin/env python3
"""
Generate independently calculated IEEE-754 binary32 (RNE) multiplication vectors
using Python exact rational arithmetic (fractions.Fraction).

NO floating-point arithmetic is used in the golden model.

Chosen Phase 3C flag policy (matches Phase 3B):
  - Canonical quiet NaN : 0x7FC00000
  - Exception           : 1 for signaling NaN (sNaN) or invalid op (Inf * 0 / 0 * Inf)
  - Overflow            : 1 for finite arithmetic overflow (rounds to +/-Inf)
  - Underflow           : 1 for tiny inexact results AFTER rounding
                          (|unbounded_rounded_value| < 2^-126 AND inexact)
"""

import random
from fractions import Fraction
from pathlib import Path

QNAN = 0x7FC00000
PINF = 0x7F800000
NINF = 0xFF800000
PZERO = 0x00000000
NZERO = 0x80000000


def unpack_f32(bits: int):
    bits &= 0xFFFFFFFF
    sign = (bits >> 31) & 1
    exp = (bits >> 23) & 0xFF
    mant = bits & 0x7FFFFF
    is_zero = (exp == 0) and (mant == 0)
    is_sub = (exp == 0) and (mant != 0)
    is_inf = (exp == 0xFF) and (mant == 0)
    is_nan = (exp == 0xFF) and (mant != 0)
    is_snan = is_nan and (((mant >> 22) & 1) == 0)
    return sign, exp, mant, is_zero, is_sub, is_inf, is_nan, is_snan


def f32_to_fraction(bits: int) -> Fraction:
    sign, exp, mant, is_zero, is_sub, is_inf, is_nan, _ = unpack_f32(bits)
    if is_inf or is_nan:
        raise ValueError("Cannot convert Inf/NaN to Fraction")
    if is_zero:
        return Fraction(0)
    if is_sub:
        val = Fraction(mant, 1 << 149)
    else:
        sig = (1 << 23) | mant
        shift = exp - 150
        if shift >= 0:
            val = Fraction(sig << shift, 1)
        else:
            val = Fraction(sig, 1 << (-shift))
    return -val if sign else val


def round_div_rne(num: int, den: int):
    q, r = divmod(num, den)
    inexact = (r != 0)
    twice_r = r << 1
    if twice_r > den or (twice_r == den and (q & 1) == 1):
        q += 1
    return q, inexact


def pack_fraction_rne(val: Fraction, zero_sign: int = 0):
    if val == 0:
        return (zero_sign << 31), 0, 0

    sign = 1 if val < 0 else 0
    aval = -val if sign else val

    n = aval.numerator
    d = aval.denominator
    e = n.bit_length() - d.bit_length()
    if e >= 0:
        if n < (d << e):
            e -= 1
        elif n >= (d << (e + 1)):
            e += 1
    else:
        if (n << (-e)) < d:
            e -= 1
        elif (n << (-e - 1)) >= d:
            e += 1

    def is_tiny_after_rounding():
        if e >= -126:
            return False
        shift_u = 23 - e
        if shift_u >= 0:
            q_u, _ = round_div_rne(n << shift_u, d)
        else:
            q_u, _ = round_div_rne(n, d << (-shift_u))
        eff_e = e + 1 if q_u >= (1 << 24) else e
        return eff_e < -126

    if e < -126:
        q, inexact = round_div_rne(n << 149, d)
        tiny_after = is_tiny_after_rounding()
        if q >= (1 << 23):
            return (sign << 31) | 0x00800000, 0, (1 if (tiny_after and inexact) else 0)
        return (sign << 31) | q, 0, (1 if (tiny_after and inexact) else 0)

    shift = 23 - e
    if shift >= 0:
        q, inexact = round_div_rne(n << shift, d)
    else:
        q, inexact = round_div_rne(n, d << (-shift))

    exp_unb = e
    if q >= (1 << 24):
        q >>= 1
        exp_unb += 1

    if exp_unb > 127:
        return (sign << 31) | 0x7F800000, 1, 0

    biased_exp = exp_unb + 127
    mant = q & 0x7FFFFF
    return (sign << 31) | (biased_exp << 23) | mant, 0, 0


def fp32_mul_golden(a: int, b: int):
    sa, ea, ma, za, suba, infa, nana, snana = unpack_f32(a)
    sb, eb, mb, zb, subb, infb, nanb, snanb = unpack_f32(b)
    rsign = sa ^ sb

    # NaN handling
    if nana or nanb:
        return QNAN, (1 if (snana or snanb) else 0), 0, 0

    # Inf * 0 invalid
    if (infa and zb) or (infb and za):
        return QNAN, 1, 0, 0

    # Inf * finite_nonzero or Inf * Inf
    if infa or infb:
        return (rsign << 31) | 0x7F800000, 0, 0, 0

    # Zero * finite
    if za or zb:
        return (rsign << 31), 0, 0, 0

    va = f32_to_fraction(a)
    vb = f32_to_fraction(b)
    res = va * vb
    bits, ovf, unf = pack_fraction_rne(res, zero_sign=rsign)
    return bits, 0, ovf, unf


def build_vectors():
    vectors = []  # (cat, a, b)
    # cat: 0=directed, 1=phase3a_regression, 2=random

    def add(cat, a, b):
        vectors.append((cat, a & 0xFFFFFFFF, b & 0xFFFFFFFF))

    # --- Category 1: ALL 23 Phase 3A FMUL baseline vectors ---
    add(1, 0x3F800000, 0x3F800000)  # 1.0 * 1.0
    add(1, 0x40000000, 0x40000000)  # 2.0 * 2.0
    add(1, 0x40800000, 0x3F000000)  # 4.0 * 0.5
    add(1, 0x41000000, 0x41800000)  # 8.0 * 16.0
    add(1, 0x3FC00000, 0x40200000)  # 1.5 * 2.5
    add(1, 0xC0000000, 0x40400000)  # -2.0 * 3.0
    add(1, 0xC0000000, 0xC0400000)  # -2.0 * -3.0
    add(1, 0x00000000, 0x40A00000)  # +0.0 * 5.0
    add(1, 0x80000000, 0x40A00000)  # -0.0 * 5.0
    add(1, 0x3F800001, 0x3F800001)  # small mantissa product
    add(1, 0x3F800001, 0x3FC00000)  # tie-to-even (g=1, st=0, odd LSB)
    add(1, 0x3FFFFFFE, 0x3F800001)  # mantissa rounding carry into exp
    add(1, 0x71800000, 0x71800000)  # 2^100 * 2^100 overflow
    add(1, 0x61021AB1, 0x61021AB1)  # 1.5e20 * 1.5e20 overflow
    add(1, 0x7F000000, 0x40400000)  # exp==255 overflow edge
    add(1, 0x1639B0E6, 0x1639B0E6)  # 1.5e-25 * 1.5e-25 underflow
    add(1, 0x0D800000, 0x0D800000)  # 2^-100 * 2^-100 underflow
    add(1, 0x00000001, 0x40000000)  # min_subn * 2.0
    add(1, 0x00000001, 0x3F800000)  # min_subn * 1.0
    add(1, 0x006CE3EE, 0x3F000000)  # 1e-38 * 0.5
    add(1, 0x7F800000, 0x40000000)  # +Inf * 2.0
    add(1, 0x7F800000, 0x00000000)  # +Inf * +0.0
    add(1, 0x7FC00000, 0x3F800000)  # qNaN * 1.0

    # --- Category 0: Directed edge & boundary cases ---
    # Signed zeros
    add(0, PZERO, PZERO)
    add(0, PZERO, NZERO)
    add(0, NZERO, PZERO)
    add(0, NZERO, NZERO)
    add(0, PZERO, 0xBF800000)
    add(0, NZERO, 0xBF800000)

    # Powers of two & sign combos
    add(0, 0x3F800000, 0xBF800000)  # 1.0 * -1.0
    add(0, 0xBF800000, 0xBF800000)  # -1.0 * -1.0
    add(0, 0x00800000, 0x7E800000)  # 2^-126 * 2^126 = 1.0
    add(0, 0x00800000, 0x7F000000)  # 2^-126 * 2^127 = 2.0
    add(0, 0x00000001, 0x7F000000)  # 2^-149 * 2^127 = 2^-22
    add(0, 0x00000001, 0x7F7FFFFF)  # min_subn * FLT_MAX
    add(0, 0x7F7FFFFF, 0x3F800000)  # FLT_MAX * 1.0
    add(0, 0x7F7FFFFF, 0x3FFFFFFF)  # overflow

    # Rounding ties & carry
    add(0, 0x3F800000, 0x3FC00000)  # exact 1.5
    add(0, 0x3F800001, 0x3FC00000)  # tie odd up
    add(0, 0x3F800002, 0x3FC00000)  # tie even down
    add(0, 0x3FFFFFFF, 0x3F800001)  # norm=1 carry check
    add(0, 0x7F7FFFFF, 0x3F800001)  # FLT_MAX * (1 + 2^-23) -> overflow

    # Subnormal exact vs inexact / tininess-after-rounding boundaries
    add(0, 0x00800000, 0x3F000000)  # 2^-126 * 0.5 = 2^-127 (EXACT subnormal -> Underflow=0!)
    add(0, 0x00000002, 0x3F000000)  # 2*min_subn * 0.5 = min_subn (EXACT -> Underflow=0!)
    add(0, 0x00000001, 0x3F000000)  # min_subn * 0.5 -> 0 (inexact tiny -> Underflow=1!)
    add(0, 0x00000003, 0x3F000000)  # 3*min_subn * 0.5 -> 2*min_subn (tie even up, Underflow=1)
    add(0, 0x00000005, 0x3F000000)  # 5*min_subn * 0.5 -> 2*min_subn (tie even down, Underflow=1)
    add(0, 0x007FFFFF, 0x3F800000)  # max_subn * 1.0 (exact subnormal -> Underflow=0)
    add(0, 0x007FFFFF, 0x3F800001)  # max_subn * (1 + 2^-23) -> rounds to 0x00800000 (NOT tiny after rounding!)
    add(0, 0x00800000, 0x3F7FFFFF)  # 2^-126 * (1 - 2^-24) -> subnormal-to-normal rounding edge!
    add(0, 0x00400000, 0x40000000)  # 2^-127 * 2.0 = 2^-126 (exact normal -> Underflow=0)
    add(0, 0x00000001, 0x00000001)  # min_subn^2 -> +0.0 (Underflow=1)
    add(0, 0x80000001, 0x00000001)  # -min_subn^2 -> -0.0 (Underflow=1)
    add(0, 0x00000001, 0x4C000000)  # 2^-149 * 2^25 = 2^-124 (exact normal)
    add(0, 0x007FFFFF, 0x40000000)  # max_subn * 2.0 (exact normal)

    # Double-rounding check: exp_norm = 0, sub_shift = 1, bit 24 = 1, bit 23 = 0, bits 22:0 = 1
    add(0, 0x00FFFFFE, 0x3F000000)  # (2^-125 - 2^-148) * 0.5 exact
    add(0, 0x01000001, 0x3E800001)  # sub_shift=1 sticky test
    add(0, 0x00800001, 0x3F000001)  # near 2^-127 rounding

    # Overflow
    add(0, 0xFF000000, 0x40400000)  # -Inf overflow
    add(0, 0x7F7FFFFF, 0x40000000)  # FLT_MAX * 2.0
    add(0, 0xFF7FFFFF, 0xC0000000)  # -FLT_MAX * -2.0 -> +Inf

    # Inf, qNaN, sNaN
    add(0, PINF, PINF)
    add(0, PINF, NINF)
    add(0, NINF, NINF)
    add(0, NINF, PZERO)
    add(0, NZERO, PINF)
    add(0, NZERO, NINF)
    add(0, 0x7FC00000, 0x7FC00000)
    add(0, 0x3F800000, 0x7FC12345)
    add(0, 0xFFC00005, 0x40000000)
    add(0, 0x7F800001, 0x3F800000)  # sNaN * 1.0
    add(0, 0x3F800000, 0xFF800001)  # 1.0 * -sNaN
    add(0, 0x7F800001, 0x7FC00000)  # sNaN * qNaN
    add(0, 0x7F800001, PZERO)       # sNaN * 0

    # --- Category 2: 2,500 reproducible randomized vectors ---
    rng = random.Random(0x20260303)

    def rand_val():
        b = rng.randrange(12)
        if b in (0, 1):
            # subnormal
            return (rng.randrange(2) << 31) | rng.randrange(1, 1 << 23)
        elif b == 2:
            # very small normal (exp 1..15)
            return (rng.randrange(2) << 31) | (rng.randint(1, 15) << 23) | rng.randrange(1 << 23)
        elif b == 3:
            # near sqrt(FLT_MIN) (exp 60..68) for subnormal/underflow stress
            return (rng.randrange(2) << 31) | (rng.randint(60, 68) << 23) | rng.randrange(1 << 23)
        elif b == 4:
            # near sqrt(FLT_MAX) (exp 188..196) for overflow stress
            return (rng.randrange(2) << 31) | (rng.randint(188, 196) << 23) | rng.randrange(1 << 23)
        elif b == 5:
            # specials
            return rng.choice([PZERO, NZERO, PINF, NINF, 0x7FC00000, 0xFFC00005, 0x7F800001, 0xFF800007])
        else:
            return rng.getrandbits(32)

    for _ in range(2500):
        add(2, rand_val(), rand_val())

    return vectors


def main():
    out_path = Path("tb/fp32_mul_vectors.hex")
    vectors = build_vectors()
    with out_path.open("w", encoding="ascii") as f:
        for cat, a, b in vectors:
            exp_res, exc, ovf, unf = fp32_mul_golden(a, b)
            f.write(f"{cat:x} {a:08x} {b:08x} {exp_res:08x} {exc:x} {ovf:x} {unf:x}\n")
    counts = {0: 0, 1: 0, 2: 0}
    for cat, _, _ in vectors:
        counts[cat] += 1
    print(f"Wrote {len(vectors)} vectors to {out_path} (directed={counts[0]}, regression3A={counts[1]}, random={counts[2]})")


if __name__ == "__main__":
    main()
