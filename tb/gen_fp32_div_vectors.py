#!/usr/bin/env python3
"""
Generate independently calculated IEEE-754 binary32 (RNE) division test vectors
using Python exact rational arithmetic (fractions.Fraction).

NO floating-point arithmetic is used in the golden model.

Chosen Phase 3E flag policy:
  - Canonical quiet NaN : 0x7FC00000
  - Exception           : 1 for signaling NaN (sNaN), 0/0, Inf/Inf, or
                          finite nonzero / 0 (merged invalid/div-by-zero flag)
  - Finite nonzero / 0  : returns signed Infinity (+/-Inf), Overflow = 0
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


def fp32_div_golden(a: int, b: int):
    sa, ea, ma, za, suba, infa, nana, snana = unpack_f32(a)
    sb, eb, mb, zb, subb, infb, nanb, snanb = unpack_f32(b)
    rsign = sa ^ sb

    # NaN handling
    if nana or nanb:
        return QNAN, (1 if (snana or snanb) else 0), 0, 0

    # Inf / Inf or 0 / 0 -> invalid
    if (infa and infb) or (za and zb):
        return QNAN, 1, 0, 0

    # Inf / finite -> signed Inf (no Exception, no Overflow)
    if infa:
        return (rsign << 31) | 0x7F800000, 0, 0, 0

    # finite / Inf -> signed zero
    if infb:
        return (rsign << 31), 0, 0, 0

    # finite nonzero / 0 -> signed Inf, Exception = 1, Overflow = 0
    if zb:
        return (rsign << 31) | 0x7F800000, 1, 0, 0

    # 0 / finite nonzero -> signed zero
    if za:
        return (rsign << 31), 0, 0, 0

    va = f32_to_fraction(a)
    vb = f32_to_fraction(b)
    res = va / vb
    bits, ovf, unf = pack_fraction_rne(res, zero_sign=rsign)
    return bits, 0, ovf, unf


def build_vectors():
    vectors = []  # (cat, a, b)
    # cat: 0=directed, 1=phase3a_regression, 2=random

    def add(cat, a, b):
        vectors.append((cat, a & 0xFFFFFFFF, b & 0xFFFFFFFF))

    # --- Category 1: ALL 6 Phase 3A FDIV baseline vectors ---
    add(1, 0x40C00000, 0x40000000)  # 6.0 / 2.0
    add(1, 0xC0C00000, 0x40000000)  # -6.0 / 2.0
    add(1, 0x3F800000, 0x40400000)  # 1.0 / 3.0
    add(1, 0x00000000, 0x40000000)  # 0.0 / 2.0
    add(1, 0x3F800000, 0x00000000)  # 1.0 / 0.0
    add(1, 0x00000000, 0x00000000)  # 0.0 / 0.0

    # --- Category 0: Directed edge & boundary cases ---
    # Exact divisions & sign combos
    add(0, 0x3F800000, 0x3F800000)  # 1.0 / 1.0
    add(0, 0x40000000, 0x40000000)  # 2.0 / 2.0
    add(0, 0xC0C00000, 0xC0000000)  # -6.0 / -2.0 = 3.0
    add(0, 0x40C00000, 0xC0000000)  # 6.0 / -2.0 = -3.0
    add(0, 0x3FC00000, 0x40000000)  # 1.5 / 2.0 = 0.75
    add(0, 0x3F800000, 0x40000000)  # 1.0 / 2.0 = 0.5
    add(0, 0x40E00000, 0x40000000)  # 7.0 / 2.0 = 3.5

    # Recurring binary quotients
    add(0, 0x40000000, 0x40400000)  # 2.0 / 3.0
    add(0, 0x3F800000, 0x40A00000)  # 1.0 / 5.0
    add(0, 0x3F800000, 0x40E00000)  # 1.0 / 7.0
    add(0, 0x3F800000, 0x41200000)  # 1.0 / 10.0
    add(0, 0x3F800000, 0x40C00000)  # 1.0 / 6.0
    add(0, 0xBF800000, 0x40400000)  # -1.0 / 3.0

    # Rounding / halfway boundaries
    add(0, 0x3FFFFFFF, 0x3F800000)  # exact
    add(0, 0x3F800000, 0x3F800001)  # just below 1.0
    add(0, 0x3F800001, 0x3F800002)  # close to 1.0
    add(0, 0x3F800000, 0x3FFFFFFF)  # just above 0.5
    add(0, 0x00800000, 0x40000000)  # 2^-126 / 2 = 2^-127 (exact subnormal, Unf=0)
    add(0, 0x00800000, 0x40800000)  # 2^-126 / 4 = 2^-128 (exact subnormal, Unf=0)
    add(0, 0x00000002, 0x40000000)  # 2*min_subn / 2 = min_subn (exact, Unf=0)
    add(0, 0x00000001, 0x40000000)  # min_subn / 2 -> 0 (tiny inexact, Unf=1)
    add(0, 0x00000003, 0x40000000)  # 3*min_subn / 2 -> 2*min_subn (tie even up, Unf=1)
    add(0, 0x00000005, 0x40000000)  # 5*min_subn / 2 -> 2*min_subn (tie even down, Unf=1)
    add(0, 0x00000001, 0x40400000)  # min_subn / 3 -> 0 (Unf=1)
    add(0, 0x00800000, 0x3F800001)  # 2^-126 / (1 + 2^-23) -> subnormal rounding edge
    add(0, 0x007FFFFF, 0x3F800000)  # max_subn / 1.0 (exact subnormal, Unf=0)
    add(0, 0x007FFFFF, 0x3F000000)  # max_subn / 0.5 (subnormal -> normal)
    add(0, 0x00000001, 0x00000001)  # min_subn / min_subn = 1.0
    add(0, 0x00000001, 0x00000002)  # min_subn / (2*min_subn) = 0.5
    add(0, 0x00000001, 0x007FFFFF)  # min_subn / max_subn
    add(0, 0x007FFFFF, 0x00000001)  # max_subn / min_subn
    add(0, 0x00000001, 0x7F7FFFFF)  # min_subn / FLT_MAX -> underflow to +0.0
    add(0, 0x80000001, 0x7F7FFFFF)  # -min_subn / FLT_MAX -> underflow to -0.0
    add(0, 0x7F7FFFFF, 0x00000001)  # FLT_MAX / min_subn -> overflow to +Inf
    add(0, 0xFF7FFFFF, 0x00000001)  # -FLT_MAX / min_subn -> overflow to -Inf

    # Overflow
    add(0, 0x7F7FFFFF, 0x3F000000)  # FLT_MAX / 0.5 -> +Inf, Ovf=1
    add(0, 0x7F000000, 0x3EAAAAAA)  # near exp=255 overflow
    add(0, 0x71800000, 0x0D800000)  # 2^100 / 2^-100 -> +Inf, Ovf=1
    add(0, 0x0D800000, 0x71800000)  # 2^-100 / 2^100 -> 0, Unf=1

    # Subnormal-to-normal boundary (tininess after rounding check)
    add(0, 0x007FFFFF, 0x3F7FFFFF)  # max_subn / (1 - 2^-24) -> rounds to 0x00800000!

    # Division by signed zero
    add(0, 0x3F800000, NZERO)       # 1.0 / -0.0 = -Inf, Exc=1, Ovf=0
    add(0, 0xBF800000, PZERO)       # -1.0 / +0.0 = -Inf, Exc=1, Ovf=0
    add(0, 0xBF800000, NZERO)       # -1.0 / -0.0 = +Inf, Exc=1, Ovf=0
    add(0, PZERO, NZERO)            # +0.0 / -0.0 = qNaN, Exc=1
    add(0, NZERO, PZERO)            # -0.0 / +0.0 = qNaN, Exc=1
    add(0, NZERO, NZERO)            # -0.0 / -0.0 = qNaN, Exc=1
    add(0, NZERO, 0x40000000)       # -0.0 / 2.0 = -0.0
    add(0, PZERO, 0xC0000000)       # +0.0 / -2.0 = -0.0
    add(0, NZERO, 0xC0000000)       # -0.0 / -2.0 = +0.0

    # Infinity & NaN combinations
    add(0, PINF, 0x40000000)        # +Inf / 2.0 = +Inf
    add(0, PINF, 0xC0000000)        # +Inf / -2.0 = -Inf
    add(0, NINF, PZERO)             # -Inf / +0.0 = -Inf
    add(0, 0x40000000, PINF)        # 2.0 / +Inf = +0.0
    add(0, 0xC0000000, PINF)        # -2.0 / +Inf = -0.0
    add(0, 0x40000000, NINF)        # 2.0 / -Inf = -0.0
    add(0, PZERO, PINF)             # +0.0 / +Inf = +0.0
    add(0, PINF, PINF)              # +Inf / +Inf = qNaN, Exc=1
    add(0, PINF, NINF)              # +Inf / -Inf = qNaN, Exc=1
    add(0, NINF, NINF)              # -Inf / -Inf = qNaN, Exc=1
    add(0, 0x7FC00000, 0x3F800000)  # qNaN / 1.0
    add(0, 0x3F800000, 0x7FC12345)  # 1.0 / qNaN
    add(0, 0x7F800001, 0x3F800000)  # sNaN / 1.0
    add(0, 0x3F800000, 0xFF800001)  # 1.0 / -sNaN
    add(0, 0x7F800001, 0x7FC00000)  # sNaN / qNaN
    add(0, 0x7F800001, PZERO)       # sNaN / 0

    # --- Category 2: 2,500 reproducible randomized vectors ---
    rng = random.Random(0x20260305)

    def rand_val():
        b = rng.randrange(12)
        if b in (0, 1):
            return (rng.randrange(2) << 31) | rng.randrange(1, 1 << 23)
        elif b == 2:
            return (rng.randrange(2) << 31) | (rng.randint(1, 15) << 23) | rng.randrange(1 << 23)
        elif b == 3:
            return (rng.randrange(2) << 31) | (rng.randint(240, 254) << 23) | rng.randrange(1 << 23)
        elif b == 4:
            return rng.choice([PZERO, NZERO, PINF, NINF, 0x7FC00000, 0xFFC00005, 0x7F800001, 0xFF800007])
        else:
            return rng.getrandbits(32)

    for _ in range(2500):
        add(2, rand_val(), rand_val())

    return vectors


def main():
    out_path = Path("tb/fp32_div_vectors.hex")
    vectors = build_vectors()
    with out_path.open("w", encoding="ascii") as f:
        for cat, a, b in vectors:
            exp_res, exc, ovf, unf = fp32_div_golden(a, b)
            f.write(f"{cat:x} {a:08x} {b:08x} {exp_res:08x} {exc:x} {ovf:x} {unf:x}\n")
    counts = {0: 0, 1: 0, 2: 0}
    for cat, _, _ in vectors:
        counts[cat] += 1
    print(f"Wrote {len(vectors)} vectors to {out_path} (directed={counts[0]}, regression3A={counts[1]}, random={counts[2]})")


if __name__ == "__main__":
    main()
