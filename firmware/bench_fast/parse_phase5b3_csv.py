#!/usr/bin/env python3
"""Parse Phase 5B.3 simulation logs and generate:
  reports/benchmark/phase5b3/benchmark_results.csv

Compares Config B (5B.2 HW + original driver), Config C checked & result-only
(5B.2 HW + sw-only optimized driver), Config D checked (5B.3 fast HW + 15-tx
fast driver), and Config E result-only (5B.3 fast HW + 14-tx fast driver)
against both Config A (CPU-only RV32I) and the archived Phase 4E.2 baseline.
"""

import csv
import re
from pathlib import Path

KERN_NAMES = {0: "ADD", 1: "XOR", 2: "MUL_LO", 3: "DOT"}

RUNS = [
    ("B_5B2_ORIG",        "legacy_orig_checked",    "5B.2", "checked",     "cfgB_add_xor.run.log",    "ADD_XOR"),
    ("B_5B2_ORIG",        "legacy_orig_checked",    "5B.2", "checked",     "cfgB_mul_dot.run.log",    "MUL_DOT"),
    ("C_5B2_SWOPT_CHK",   "legacy_swopt_checked",   "5B.2", "checked",     "cfgC_chk_add_xor.run.log","ADD_XOR"),
    ("C_5B2_SWOPT_CHK",   "legacy_swopt_checked",   "5B.2", "checked",     "cfgC_chk_mul_dot.run.log","MUL_DOT"),
    ("E_5B2_SWOPT_RES",   "legacy_swopt_res_only",  "5B.2", "result_only", "cfgC_res_add_xor.run.log","ADD_XOR"),
    ("E_5B2_SWOPT_RES",   "legacy_swopt_res_only",  "5B.2", "result_only", "cfgC_res_mul_dot.run.log","MUL_DOT"),
    ("D_5B3_FAST_CHK",    "fast_checked",           "5B.3", "checked",     "cfgD_chk_add_xor.run.log","ADD_XOR"),
    ("D_5B3_FAST_CHK",    "fast_checked",           "5B.3", "checked",     "cfgD_chk_mul_dot.run.log","MUL_DOT"),
    ("E_5B3_FAST_RES",    "fast_res_only",          "5B.3", "result_only", "cfgE_res_add_xor.run.log","ADD_XOR"),
    ("E_5B3_FAST_RES",    "fast_res_only",          "5B.3", "result_only", "cfgE_res_mul_dot.run.log","MUL_DOT"),
]

# Expected per-vector MMIO (writes, reads) plus any hoisted opcode writes per kernel call
def mmio_breakdown(cfg, execs, calls=12):
    if cfg == "B_5B2_ORIG":
        return execs * 12, execs * 6, execs * 18
    if cfg == "C_5B2_SWOPT_CHK":
        return execs * 11 + calls, execs * 6, execs * 17 + calls
    if cfg == "E_5B2_SWOPT_RES":
        return execs * 11 + calls, execs * 5, execs * 16 + calls
    if cfg == "D_5B3_FAST_CHK":
        return execs * 9, execs * 6, execs * 15
    if cfg == "E_5B3_FAST_RES":
        return execs * 9, execs * 5, execs * 14
    return 0, 0, 0

def main():
    root = Path(__file__).resolve().parent.parent.parent
    log_dir = root / "reports/benchmark/phase5b3"
    orig_csv = root / "reports/benchmark/benchmark_results.csv"
    out_csv = log_dir / "benchmark_results.csv"

    orig_acc = {}
    with orig_csv.open(encoding="ascii") as f:
        for r in csv.DictReader(f):
            if r["kernel"] in KERN_NAMES.values():
                orig_acc[(r["kernel"], int(r["length"]))] = int(r["acc_median"])

    cfgb_acc = {}
    raw_rows = []
    suite_totals = {}

    for cfg, drv, hw, flag_pol, fname, fam in RUNS:
        p = log_dir / fname
        if not p.exists():
            raise FileNotFoundError(f"Missing log: {p}")
        text = p.read_text(encoding="ascii")
        m = re.search(r"fetches=(\d+)\s+ram_rw=(\d+)/(\d+)\s+mmio_rw=(\d+)/(\d+)", text)
        fetches = int(m.group(1)) if m else 0
        ram_r   = int(m.group(2)) if m else 0
        ram_w   = int(m.group(3)) if m else 0
        tot_mr  = int(m.group(4)) if m else 0
        tot_mw  = int(m.group(5)) if m else 0
        suite_totals[(cfg, fam)] = (fetches, ram_r, ram_w, tot_mr, tot_mw)

        for line in text.splitlines():
            if not line.startswith("BENCH_ROW "):
                continue
            parts = dict(tok.split("=", 1) for tok in line.split()[1:])
            kname = KERN_NAMES[int(parts["kern"])]
            n = int(parts["n"])
            c0, c1, c2 = int(parts["c0"]), int(parts["c1"]), int(parts["c2"])
            a0, a1, a2 = int(parts["a0"]), int(parts["a1"]), int(parts["a2"])
            cmed, amed = int(parts["cmed"]), int(parts["amed"])
            execs = int(parts["execs"])
            passed = int(parts["pass"])
            ord_f = int(parts["ord"])
            if cfg == "B_5B2_ORIG":
                cfgb_acc[(kname, n)] = amed
            # Per-trial MMIO counts (execs = n/4; 1 hoisted opcode write per swopt call)
            mw, mr, mt = mmio_breakdown(cfg, execs, calls=1)
            raw_rows.append({
                "config": cfg, "hw": hw, "driver": drv, "flag_policy": flag_pol,
                "kernel": kname, "length": n,
                "cpu_t0": c0, "cpu_t1": c1, "cpu_t2": c2, "cpu_median": cmed,
                "acc_t0": a0, "acc_t1": a1, "acc_t2": a2, "acc_median": amed,
                "cpu_cpe": f"{cmed / n:.2f}", "acc_cpe": f"{amed / n:.2f}",
                "speedup_vs_cpu": f"{cmed / amed:.3f}",
                "acc_execs": execs,
                "est_mmio_w_per_vec_total": mw, "est_mmio_r_per_vec_total": mr, "est_mmio_total_1trial": mt,
                "suite_total_fetches": fetches, "suite_total_ram_r": ram_r, "suite_total_ram_w": ram_w,
                "suite_meas_mmio_r": tot_mr, "suite_meas_mmio_w": tot_mw, "suite_meas_mmio_total": tot_mr + tot_mw,
                "order_flags": ord_f, "result": "PASS" if passed else "FAIL",
                "_fam": fam,
            })

    # Verify measured suite MMIO totals against model (exact match for 3 trials x 8 entries)
    for (cfg, fam), (fetches, ram_r, ram_w, tot_mr, tot_mw) in suite_totals.items():
        # 510 total execs across 3 trials x (1+4+16+64) x 2 kernels; 24 calls total
        emw, emr, emt = mmio_breakdown(cfg, 510, calls=24)
        if tot_mw != emw or tot_mr != emr:
            print(f"[WARN] MMIO mismatch {cfg}/{fam}: measured W={tot_mw} R={tot_mr}, model W={emw} R={emr}")
        else:
            print(f"[OK]   MMIO exact    {cfg:16s} {fam:7s}: W={tot_mw:4d} R={tot_mr:4d} TOTAL={tot_mw+tot_mr:4d} fetches={fetches} ram_r={ram_r} ram_w={ram_w}")

    out_rows = []
    for r in raw_rows:
        k, n = r["kernel"], r["length"]
        b_med = cfgb_acc[(k, n)]
        o_med = orig_acc[(k, n)]
        r["improv_vs_cfgB"] = f"{b_med / r['acc_median']:.3f}"
        r["improv_vs_4e2"]  = f"{o_med / r['acc_median']:.3f}"
        r.pop("_fam")
        out_rows.append(r)

    fields = [
        "config", "hw", "driver", "flag_policy", "kernel", "length",
        "cpu_t0", "cpu_t1", "cpu_t2", "cpu_median",
        "acc_t0", "acc_t1", "acc_t2", "acc_median",
        "cpu_cpe", "acc_cpe", "speedup_vs_cpu", "improv_vs_cfgB", "improv_vs_4e2",
        "acc_execs", "est_mmio_w_per_vec_total", "est_mmio_r_per_vec_total", "est_mmio_total_1trial",
        "suite_total_fetches", "suite_total_ram_r", "suite_total_ram_w",
        "suite_meas_mmio_r", "suite_meas_mmio_w", "suite_meas_mmio_total",
        "order_flags", "result",
    ]
    with out_csv.open("w", newline="", encoding="ascii") as f:
        w = csv.DictWriter(f, fieldnames=fields)
        w.writeheader()
        w.writerows(out_rows)
    print(f"Wrote {len(out_rows)} rows -> {out_csv}")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
