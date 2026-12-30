#!/usr/bin/env python3
"""
Parse BENCH_ROW lines from Phase 4E.2 simulation logs and generate
reports/benchmark/benchmark_results.csv.
"""

import csv
import sys
from pathlib import Path

KERN_NAMES = {
    0: "ADD",
    1: "XOR",
    2: "MUL_LO",
    3: "DOT",
    4: "DSP_DOT_DEMO",
    5: "FP32_VEC_DEMO",
}

def main():
    root = Path(__file__).resolve().parent.parent.parent
    log_files = [
        root / "reports/benchmark/bench_add_xor.run.log",
        root / "reports/benchmark/bench_mul_dot.run.log",
        root / "reports/benchmark/bench_demo_apps.run.log",
    ]
    out_csv = root / "reports/benchmark/benchmark_results.csv"
    out_csv.parent.mkdir(parents=True, exist_ok=True)

    rows = []
    for lf in log_files:
        for line in lf.read_text(encoding="ascii").splitlines():
            if not line.startswith("BENCH_ROW "):
                continue
            parts = dict(tok.split("=", 1) for tok in line.split()[1:])
            kid = int(parts["kern"])
            n = int(parts["n"])
            c0, c1, c2 = int(parts["c0"]), int(parts["c1"]), int(parts["c2"])
            a0, a1, a2 = int(parts["a0"]), int(parts["a1"]), int(parts["a2"])
            cmed, amed = int(parts["cmed"]), int(parts["amed"])
            passed = int(parts["pass"])
            execs = int(parts["execs"])
            order_flags = int(parts["ord"])
            suite = parts["suite"]
            # Exact MMIO counts per vaccel_execute(): 12 writes + 6 reads = 18 txs/EXEC
            mmio_w = execs * 12
            mmio_r = execs * 6
            mmio_total = mmio_w + mmio_r

            if kid == 5:
                # FP32 demo is correctness-only; no speedup claim
                rows.append({
                    "suite": suite, "kernel": KERN_NAMES[kid], "length": n,
                    "cpu_t0": "", "cpu_t1": "", "cpu_t2": "", "cpu_median": "",
                    "acc_t0": "", "acc_t1": "", "acc_t2": "", "acc_median": "",
                    "cpu_cpe": "", "acc_cpe": "", "speedup": "N/A (correctness-only)",
                    "acc_execs": execs, "mmio_writes": mmio_w, "mmio_reads": mmio_r,
                    "mmio_total": mmio_total, "order_flags": order_flags,
                    "result": "PASS" if passed else "FAIL",
                })
            else:
                cpu_cpe = cmed / n
                acc_cpe = amed / n
                speedup = cmed / amed if amed > 0 else 0.0
                rows.append({
                    "suite": suite, "kernel": KERN_NAMES[kid], "length": n,
                    "cpu_t0": c0, "cpu_t1": c1, "cpu_t2": c2, "cpu_median": cmed,
                    "acc_t0": a0, "acc_t1": a1, "acc_t2": a2, "acc_median": amed,
                    "cpu_cpe": f"{cpu_cpe:.2f}", "acc_cpe": f"{acc_cpe:.2f}",
                    "speedup": f"{speedup:.3f}",
                    "acc_execs": execs, "mmio_writes": mmio_w, "mmio_reads": mmio_r,
                    "mmio_total": mmio_total, "order_flags": order_flags,
                    "result": "PASS" if passed else "FAIL",
                })

    fieldnames = [
        "suite", "kernel", "length",
        "cpu_t0", "cpu_t1", "cpu_t2", "cpu_median",
        "acc_t0", "acc_t1", "acc_t2", "acc_median",
        "cpu_cpe", "acc_cpe", "speedup",
        "acc_execs", "mmio_writes", "mmio_reads", "mmio_total",
        "order_flags", "result",
    ]
    with out_csv.open("w", newline="", encoding="ascii") as f:
        w = csv.DictWriter(f, fieldnames=fieldnames)
        w.writeheader()
        w.writerows(rows)

    print(f"Wrote {len(rows)} benchmark rows -> {out_csv}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
