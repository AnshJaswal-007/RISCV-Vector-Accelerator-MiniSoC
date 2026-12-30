#!/usr/bin/env python3
"""
Generate independently calculated IEEE-754 binary32 (RNE) add/sub test vectors
using Python exact rational arithmetic (fractions.Fraction).

NO floating-point arithmetic (float, struct.pack('f'), etc.) is used for the
golden calculation itself; every finite operand is decoded to an exact Fraction
and rounded back to binary32 with exact round-to-nearest, ties-to-even (RNE).

Chosen Phase 3B flag policy (documented in reports/fp32_add_sub/):
  - Canonical quiet NaN : 0x7FC00000
  - Exception           : 1 for invalid ops (Inf - Inf / +Inf + -Inf) and sNaN inputs
  - Overflow            : 1 for finite arithmetic overflow (rounds to +/-Inf)
  - Underflow           : 1 for tiny inexact results AFTER rounding
                          (|exact_rounded_unbounded| < 2^-126 AND inexact)
"""

import random
from fractions import Fraction
from pathlib import Path

QNAN = 0x7FC00000
PINF = 0x7F800000
NINF = 0xFF800000
PZERO = 0x00000000
NZERO = 0x80000000

TWO_POW_M126 = Fraction(1, 1 << 126)
TWO_POW_M149 = Fraction(1, 1 << 149)
TWO_POW_128 = Fraction(1 << 128)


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
        shift = exp - 150  # sig * 2^(exp - 127 - 23)
        if shift >= 0:
            val = Fraction(sig << shift, 1)
        else:
            val = Fraction(sig, 1 << (-shift))
    return -val if sign else val


def round_div_rne(num: int, den: int):
    """Return (rounded_quotient, inexact) for num >= 0, den > 0 using RNE."""
    q, r = divmod(num, den)
    inexact = (r != 0)
    twice_r = r << 1
    if twice_r > den or (twice_r == den and (q & 1) == 1):
        q += 1
    return q, inexact


def pack_fraction_rne(val: Fraction, zero_sign: int = 0):
    """
    Pack an exact Fraction into IEEE-754 binary32 (RNE).
    Returns (bits, overflow, underflow).
    Underflow follows IEEE-754 tininess-after-rounding AND inexact.
    """
    if val == 0:
        return (zero_sign << 31), 0, 0

    sign = 1 if val < 0 else 0
    aval = -val if sign else val

    # Find unbiased exponent e such that 2^e <= aval < 2^(e+1)
    # Using exact integer bit_length on numerator/denominator
    n = aval.numerator
    d = aval.denominator
    e = n.bit_length() - d.bit_length()
    # Adjust by at most 1 so that 2^e <= n/d < 2^(e+1)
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

    # Helper: compute normal-rounded exponent to test tininess-after-rounding
    def is_tiny_after_rounding():
        if e >= -126:
            return False
        # Unbounded rounding at precision 24 bits: scale by 2^(23 - e)
        shift_u = 23 - e
        if shift_u >= 0:
            q_u, _ = round_div_rne(n << shift_u, d)
        else:
            q_u, _ = round_div_rne(n, d << (-shift_u))
        # If q_u == 2^24, exponent bumps to e + 1
        eff_e = e + 1 if q_u >= (1 << 24) else e
        return eff_e < -126

    # Subnormal range (biased exp == 0, LSB = 2^-149)
    if e < -126:
        q, inexact = round_div_rne(n << 149, d)
        tiny_after = is_tiny_after_rounding()
        if q >= (1 << 23):
            # Rounded up to smallest normal 2^-126 (0x00800000)
            return (sign << 31) | 0x00800000, 0, (1 if (tiny_after and inexact) else 0)
        return (sign << 31) | q, 0, (1 if (tiny_after and inexact) else 0)

    # Normal range (scale by 2^(23 - e))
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


def fp32_add_sub_golden(a: int, b: int, sub: int):
    sa, ea, ma, za, suba, infa, nana, snana = unpack_f32(a)
    sb_raw, eb, mb, zb, subb, infb, nanb, snanb = unpack_f32(b)
    sb = sb_raw ^ (sub & 1)

    # NaN handling: canonical qNaN, Exception=1 if either is signaling NaN
    if nana or nanb:
        return QNAN, (1 if (snana or snanb) else 0), 0, 0

    # Infinity handling
    if infa and infb:
        if sa != sb:
            return QNAN, 1, 0, 0
        return (sa << 31) | 0x7F800000, 0, 0, 0
    if infa:
        return (sa << 31) | 0x7F800000, 0, 0, 0
    if infb:
        return (sb << 31) | 0x7F800000, 0, 0, 0

    # Both zero
    if za and zb:
        zsign = 1 if (sa and sb) else 0
        return (zsign << 31), 0, 0, 0

    # One zero
    if za:
        return (sb << 31) | (b & 0x7FFFFFFF), 0, 0, 0
    if zb:
        return (sa << 31) | (a & 0x7FFFFFFF), 0, 0, 0

    # Exact rational arithmetic
    va = f32_to_fraction(a)
    vb = f32_to_fraction(b)
    res = (va - vb) if (sub & 1) else (va + vb)
    bits, ovf, unf = pack_fraction_rne(res, zero_sign=0)
    return bits, 0, ovf, unf


def build_vectors():
    vectors = []  # (cat, a, b, sub, tag)
    # cat: 0=directed, 1=regression(Phase3A), 2=random

    def add(cat, a, b, sub, tag):
        vectors.append((cat, a & 0xFFFFFFFF, b & 0xFFFFFFFF, sub & 1, tag))

    # --- Phase 3A regression failures (FADD/FSUB) ---
    add(1, 0x40500000, 0xC0500000, 0, "REG_FADD_exact_cancel")
    add(1, 0x3F800000, 0x33C00000, 0, "REG_FADD_rne_round_up")
    add(1, 0x3F800001, 0x33800000, 0, "REG_FADD_rne_tie_odd_up")
    add(1, 0x3F7FFFFF, 0x33800000, 0, "REG_FADD_carry_to_1p0")
    add(1, 0x7F7FFFFF, 0x7F7FFFFF, 0, "REG_FADD_fltmax_plus_fltmax")
    add(1, 0x00400000, 0x00400000, 0, "REG_FADD_subn_to_norm")
    add(1, 0x7F800000, 0x3F800000, 0, "REG_FADD_pinf_plus_1")
    add(1, 0xFF800000, 0x3F800000, 0, "REG_FADD_ninf_plus_1")
    add(1, 0x7F800000, 0xFF800000, 0, "REG_FADD_pinf_plus_ninf")
    add(1, 0x7FC00000, 0x3F800000, 0, "REG_FADD_qnan_plus_1")
    add(1, 0x3F800000, 0x3F800000, 1, "REG_FSUB_1p0_minus_1p0")
    add(1, 0x3FC00000, 0x3FC00000, 1, "REG_FSUB_1p5_minus_1p5")
    add(1, 0x00D9C7DD, 0x00D9C7DD, 1, "REG_FSUB_small_cancel")
    add(1, 0x00A355E6, 0x0098724E, 1, "REG_FSUB_small_near_cancel")
    add(1, 0x3F800000, 0x33800000, 1, "REG_FSUB_1p0_minus_2m24")
    add(1, 0x7F800000, 0x7F800000, 1, "REG_FSUB_pinf_minus_pinf")
    add(1, 0x7FC00000, 0x3F800000, 1, "REG_FSUB_qnan_minus_1")

    # --- Directed tests ---
    # Basic & signs
    add(0, 0x3FC00000, 0x40100000, 0, "DIR_1p5_p_2p25")
    add(0, 0x3FC00000, 0x3FC00000, 0, "DIR_1p5_p_1p5")
    add(0, 0xBFC00000, 0x40100000, 0, "DIR_m1p5_p_2p25")
    add(0, 0x3FC00000, 0xC0100000, 0, "DIR_1p5_p_m2p25")
    add(0, 0xBFC00000, 0xC0100000, 0, "DIR_m1p5_p_m2p25")
    add(0, 0xC0400000, 0x40000000, 1, "DIR_m3_m_2")
    add(0, 0x40000000, 0xC0400000, 1, "DIR_2_m_m3")
    add(0, 0x3FC00000, 0x3FA00000, 1, "DIR_1p5_m_1p25")
    add(0, 0x3F800002, 0x3F800000, 1, "DIR_near_cancel_22")

    # Signed zeros
    add(0, PZERO, PZERO, 0, "DIR_pz_p_pz")
    add(0, NZERO, NZERO, 0, "DIR_nz_p_nz")
    add(0, PZERO, NZERO, 0, "DIR_pz_p_nz")
    add(0, NZERO, PZERO, 0, "DIR_nz_p_pz")
    add(0, PZERO, PZERO, 1, "DIR_pz_m_pz")
    add(0, NZERO, NZERO, 1, "DIR_nz_m_nz")
    add(0, PZERO, NZERO, 1, "DIR_pz_m_nz")
    add(0, NZERO, PZERO, 1, "DIR_nz_m_pz")
    add(0, PZERO, 0x3F800000, 0, "DIR_pz_p_1")
    add(0, NZERO, 0xBF800000, 0, "DIR_nz_p_m1")
    add(0, PZERO, 0x3F800000, 1, "DIR_pz_m_1")
    add(0, 0x3F800000, NZERO, 0, "DIR_1_p_nz")
    add(0, 0xBF800000, NZERO, 0, "DIR_m1_p_nz")
    add(0, 0x3F800000, 0x3F800000, 1, "DIR_1_m_1_eq_pz")
    add(0, 0xBF800000, 0xBF800000, 1, "DIR_m1_m_m1_eq_pz")

    # Alignment & rounding ties (RNE)
    add(0, 0x3F800000, 0x33800000, 0, "DIR_tie_even_down")
    add(0, 0x3F800001, 0x33800000, 0, "DIR_tie_odd_up")
    add(0, 0x3F800000, 0x33800001, 0, "DIR_above_half_sticky")
    add(0, 0x3F800000, 0x337FFFFF, 0, "DIR_below_half_down")
    add(0, 0x3F800000, 0x32800000, 0, "DIR_diff26_half_down")
    add(0, 0x3F800000, 0x32FFFFFF, 0, "DIR_diff26_sticky_up")
    add(0, 0x3F800000, 0x31800000, 0, "DIR_diff28_tiny_drop")
    add(0, 0x4CBEBC20, 0x3F800000, 0, "DIR_1e8_p_1")
    add(0, 0x42C80000, 0x3E800000, 0, "DIR_100_p_0p25")
    add(0, 0x3F7FFFFF, 0x33400000, 0, "DIR_sub_tie_to_1p0")
    add(0, 0x3F800000, 0x33000001, 1, "DIR_sub_sticky_borrow")
    add(0, 0x3F800000, 0x33400000, 1, "DIR_sub_tie_even_stay")
    add(0, 0x3F800001, 0x33400000, 1, "DIR_sub_tie_odd_borrow")
    add(0, 0x3F800000, 0x00000001, 1, "DIR_1_m_minsubn")
    add(0, 0x3FFFFFFF, 0x33800000, 0, "DIR_carry_round_to_2p0")
    add(0, 0x3FFFFFFF, 0x34000000, 0, "DIR_carry_to_2p0_add")
    add(0, 0xBF7FFFFF, 0xB3800000, 0, "DIR_neg_carry_to_m1p0")

    # Overflow
    add(0, 0x7F7FFFFF, 0x73800000, 0, "DIR_ovf_exp254_tie")
    add(0, 0x7F7FFFFF, 0x73C00000, 0, "DIR_ovf_exp254_up")
    add(0, 0x7F7FFFFF, 0x737FFFFF, 0, "DIR_no_ovf_exp254_below")
    add(0, 0xFF7FFFFF, 0xFF7FFFFF, 0, "DIR_ovf_neg_fltmax")
    add(0, 0xFF7FFFFF, 0x7F7FFFFF, 1, "DIR_ovf_neg_sub_pos")

    # Subnormal inputs & outputs & underflow
    add(0, 0x00000001, 0x00000001, 0, "DIR_minsub_p_minsub")
    add(0, 0x00000001, 0x00000001, 1, "DIR_minsub_m_minsub")
    add(0, 0x007FFFFF, 0x00000001, 0, "DIR_maxsub_p_minsub_norm")
    add(0, 0x00800000, 0x00000001, 1, "DIR_minnorm_m_minsub_sub")
    add(0, 0x00800000, 0x00400000, 1, "DIR_minnorm_m_halfsub")
    add(0, 0x00800000, 0x00800000, 1, "DIR_minnorm_cancel")
    add(0, 0x007FFFFF, 0x007FFFFF, 0, "DIR_maxsub_p_maxsub")
    add(0, 0x00800001, 0x00000002, 1, "DIR_norm_to_sub_exact")
    add(0, 0x00000001, 0x80000001, 0, "DIR_sub_cancel_sign")
    add(0, 0x00800000, 0x00000001, 0, "DIR_minnorm_p_minsub")
    add(0, 0x007FFFFF, 0x807FFFFF, 0, "DIR_maxsub_cancel")
    add(0, 0x01000000, 0x00800001, 1, "DIR_exp2_sub_norm_to_sub")
    # Subnormal exact vs inexact / tiny-after-rounding boundary
    add(0, 0x00800000, 0x33800000, 1, "DIR_tiny_check_1")
    add(0, 0x007FFFFF, 0x00000000, 0, "DIR_maxsub_p_zero")
    add(0, 0x00000001, 0x00000000, 0, "DIR_minsub_p_zero")

    # Inf and NaN
    add(0, PINF, PINF, 0, "DIR_pinf_p_pinf")
    add(0, NINF, NINF, 0, "DIR_ninf_p_ninf")
    add(0, PINF, NINF, 0, "DIR_pinf_p_ninf")
    add(0, NINF, PINF, 0, "DIR_ninf_p_pinf")
    add(0, PINF, PINF, 1, "DIR_pinf_m_pinf")
    add(0, PINF, NINF, 1, "DIR_pinf_m_ninf")
    add(0, 0x3F800000, PINF, 0, "DIR_1_p_pinf")
    add(0, 0x3F800000, PINF, 1, "DIR_1_m_pinf")
    add(0, 0x3F800000, NINF, 1, "DIR_1_m_ninf")
    add(0, 0x7FC00000, 0x3F800000, 0, "DIR_qnan_a")
    add(0, 0x3F800000, 0x7FC12345, 1, "DIR_qnan_b_payload")
    add(0, 0xFFC00001, 0x3F800000, 0, "DIR_neg_qnan")
    add(0, 0x7F800001, 0x3F800000, 0, "DIR_snan_a")
    add(0, 0x3F800000, 0xFF800001, 1, "DIR_snan_b")
    add(0, 0x7F800001, 0x7FC00000, 0, "DIR_snan_and_qnan")
    add(0, 0x7FBFFFFF, PINF, 0, "DIR_snan_and_inf")

    # --- Reproducible randomized vectors (2,000 cases) ---
    rng = random.Random(0x20260302)

    def rand_special_or_normal():
        bucket = rng.randrange(10)
        if bucket == 0:
            # subnormal
            s = rng.randrange(2)
            m = rng.randrange(1, 1 << 23)
            return (s << 31) | m
        elif bucket == 1:
            # small exponents near subnormal boundary (exp 1..4)
            s = rng.randrange(2)
            e = rng.randint(1, 4)
            m = rng.randrange(1 << 23)
            return (s << 31) | (e << 23) | m
        elif bucket == 2:
            # large exponents near overflow (exp 250..254)
            s = rng.randrange(2)
            e = rng.randint(250, 254)
            m = rng.randrange(1 << 23)
            return (s << 31) | (e << 23) | m
        elif bucket == 3:
            # specials
            return rng.choice([
                PZERO, NZERO, PINF, NINF,
                0x7FC00000, 0xFFC00005, 0x7F800001, 0xFF800007
            ])
        else:
            # general random normal (any 32-bit pattern)
            return rng.getrandbits(32)

    for i in range(1500):
        a = rand_special_or_normal()
        b = rand_special_or_normal()
        sub = rng.randrange(2)
        add(2, a, b, sub, f"RAND_{i}")

    # Extra 500 close-exponent pairs to heavily stress alignment, cancellation, RNE
    for i in range(500):
        s_a = rng.randrange(2)
        s_b = rng.randrange(2)
        e_a = rng.randint(1, 254)
        delta = rng.randint(-30, 30)
        e_b = max(0, min(254, e_a + delta))
        m_a = rng.randrange(1 << 23)
        # 25% chance exact same mantissa for cancellation stress
        m_b = m_a if (rng.randrange(4) == 0) else rng.randrange(1 << 23)
        a = (s_a << 31) | (e_a << 23) | m_a
        b = (s_b << 31) | (e_b << 23) | m_b
        sub = rng.randrange(2)
        add(2, a, b, sub, f"RAND_CLOSE_{i}")

    return vectors


def main():
    out_path = Path("tb/fp32_add_sub_vectors.hex")
    vectors = build_vectors()
    # Format per line: <cat:1hex> <sub:1hex> <a:8hex> <b:8hex> <exp_res:8hex> <exc:1hex> <ovf:1hex> <unf:1hex>
    with out_path.open("w", encoding="ascii") as f:
        for cat, a, b, sub, _ in vectors:
            exp_res, exc, ovf, unf = fp32_add_sub_golden(a, b, sub)
            f.write(f"{cat:x} {sub:x} {a:08x} {b:08x} {exp_res:08x} {exc:x} {ovf:x} {unf:x}\n")
    counts = {0: 0, 1: 0, 2: 0}
    for cat, _, _, _, _ in vectors:
        counts[cat] += 1
    print(f"Wrote {len(vectors)} vectors to {out_path} (directed={counts[0]}, regression={counts[1]}, random={counts[2]})")


if __name__ == "__main__":
    main()
