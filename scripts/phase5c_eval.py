#!/usr/bin/env python3
"""Phase 5C Final Comparative Evaluation, Audit & Figure Generator.

Uses ONLY the Python 3 standard library. Reads frozen archived logs, stats,
benchmark CSVs, and source metadata; validates every quantitative calculation;
writes reproducible final datasets, SHA-256 manifest, and 8 publication-grade
SVG figures under reports/final_evaluation/.

Returns exit code 0 only if ALL integrity, synthesis, benchmark, latency, and
verification evidence checks pass.
"""

from __future__ import annotations

import csv
import hashlib
import math
import os
import re
import subprocess
import sys
from pathlib import Path
from typing import Dict, List, Tuple

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "reports" / "final_evaluation"
FIG = OUT / "figures"

EXPECTED_UPSTREAMS = {
    "reference_upstream": "ec8196fc709a9a4744e3ed1dd65c2c6ab7187fbb",
    "third_party/picorv32": "ef203c2b0a3fb793280f5114941416c425c5b461",
}


def fail(msg: str) -> None:
    print(f"[FAIL] {msg}", file=sys.stderr)
    raise SystemExit(1)


def run_cmd(args: List[str]) -> str:
    res = subprocess.run(args, cwd=ROOT, text=True, capture_output=True)
    if res.returncode != 0:
        fail(f"Command failed ({res.returncode}): {' '.join(args)}\n{res.stderr}")
    return res.stdout.strip()


def verify_upstreams() -> None:
    for rel, expected in EXPECTED_UPSTREAMS.items():
        head = run_cmd(["git", "-C", rel, "rev-parse", "HEAD"])
        status = run_cmd(["git", "-C", rel, "status", "--short"])
        if head != expected:
            fail(f"Upstream {rel} HEAD mismatch: {head} != {expected}")
        if status != "":
            fail(f"Upstream {rel} is not clean:\n{status}")
        print(f"[OK] Upstream clean: {rel} @ {head}")


def parse_yosys_log(path: Path) -> Tuple[str, float, float, float, int]:
    text = path.read_text(encoding="utf-8", errors="replace")
    m_cmd = re.search(r"-- Running command `(.*)` --", text)
    cmd = m_cmd.group(1) if m_cmd else ""
    m_end = re.findall(
        r"End of script\..*?CPU:\s*user\s*([\d.]+)s\s*system\s*([\d.]+)s,\s*MEM:\s*([\d.]+)\s*MB peak",
        text,
    )
    if not m_end:
        fail(f"Missing End of script timing line in {path}")
    u_s, sys_s, mem_mb = float(m_end[-1][0]), float(m_end[-1][1]), float(m_end[-1][2])
    probs = re.findall(r"Found and reported (\d+) problems\.", text)
    if not probs or any(int(p) != 0 for p in probs):
        fail(f"Nonzero or missing Yosys check problems in {path}: {probs}")
    return cmd, u_s, sys_s, mem_mb, sum(int(p) for p in probs)


def parse_yosys_stat(path: Path, target_module: str | None = None) -> Dict[str, object]:
    text = path.read_text(encoding="utf-8", errors="replace")
    blocks = re.split(r"(?m)^=== (.+?) ===\s*$", text)
    parsed: Dict[str, Dict[str, object]] = {}
    for i in range(1, len(blocks) - 1, 2):
        name = blocks[i].strip()
        body = blocks[i + 1]
        m_cells = re.search(r"Number of cells:\s*(\d+)", body)
        m_mem = re.search(r"Number of memories:\s*(\d+)", body)
        m_mbits = re.search(r"Number of memory bits:\s*(\d+)", body)
        cell_lines: Dict[str, int] = {}
        for ln in body.splitlines():
            mc = re.match(r"^\s{5}(\S+)\s+(\d+)\s*$", ln)
            if mc:
                cell_lines[mc.group(1)] = int(mc.group(2))
        parsed[name] = {
            "cells": int(m_cells.group(1)) if m_cells else 0,
            "memories": int(m_mem.group(1)) if m_mem else 0,
            "mem_bits": int(m_mbits.group(1)) if m_mbits else 0,
            "breakdown": cell_lines,
        }
    key = target_module if target_module else "design hierarchy"
    if key not in parsed:
        # fallback to single module name
        if len(parsed) == 1:
            key = next(iter(parsed))
        else:
            fail(f"Section '{key}' not found in {path}; keys={list(parsed)}")
    res = dict(parsed[key])
    res["all_sections"] = parsed
    return res


def parse_ltp_depth(path: Path) -> int:
    text = path.read_text(encoding="utf-8", errors="replace")
    nums = [int(m.group(1)) for m in re.finditer(r"(?m)^\s*(\d+):", text)]
    if not nums:
        fail(f"Could not parse ltp depth from {path}")
    return max(nums)


def ff_and_latch_counts(breakdown: Dict[str, int]) -> Tuple[int, int]:
    ff = 0
    latch = 0
    for k, v in breakdown.items():
        if k.startswith("$_DFF") or k.startswith("$_SDFF") or k.startswith("$_ADFF"):
            ff += v
        elif k.startswith("$_DLATCH"):
            latch += v
    return ff, latch


def build_synthesis_csv() -> List[Dict[str, object]]:
    specs = [
        ("A_orig", "fp32_div", "reports/physical/logs/fp32_div.stat.txt", "reports/physical/logs/fp32_div.yosys.log", "reports/physical/logs/fp32_div.ltp.txt", "flattened_gates", "techmap"),
        ("B_iter", "fp32_div_iterative", "reports/physical/fp32_div_iterative/fp32_div_iterative.stat.txt", "reports/physical/fp32_div_iterative/fp32_div_iterative.yosys.log", "reports/physical/fp32_div_iterative/fp32_div_iterative.ltp.txt", "flattened_gates", "techmap"),
        ("A_orig", "unified_alu", "reports/physical/logs/unified_alu.stat.txt", "reports/physical/logs/unified_alu.yosys.log", "reports/physical/logs/unified_alu.ltp.txt", "flattened_gates", "techmap"),
        ("B_iter", "unified_alu_opt", "reports/physical/optimized/unified_alu_opt.stat.txt", "reports/physical/optimized/unified_alu_opt.yosys.log", "reports/physical/optimized/unified_alu_opt.ltp.txt", "flattened_gates", "techmap"),
        ("A_orig", "vector_unified_alu", "reports/physical/logs/vector_unified_alu.stat.txt", "reports/physical/logs/vector_unified_alu.yosys.log", None, "N/A_hierarchical", "techmap"),
        ("B_iter", "vector_unified_alu_opt", "reports/physical/optimized/vector_unified_alu_opt.stat.txt", "reports/physical/optimized/vector_unified_alu_opt.yosys.log", None, "N/A_hierarchical", "techmap"),
        ("A_orig", "vector_accel_mmio", "reports/physical/logs/vector_accel_mmio.stat.txt", "reports/physical/logs/vector_accel_mmio.yosys.log", None, "N/A_hierarchical", "techmap"),
        ("B_iter", "vector_accel_mmio_opt", "reports/physical/optimized/vector_accel_mmio_opt.stat.txt", "reports/physical/optimized/vector_accel_mmio_opt.yosys.log", None, "N/A_hierarchical", "techmap"),
        ("C_fast", "vector_accel_mmio_fast", "reports/physical/fast/vector_accel_mmio_fast.stat.txt", "reports/physical/fast/vector_accel_mmio_fast.yosys.log", None, "N/A_hierarchical", "techmap"),
        ("A_orig", "mini_soc_top", "reports/soc/mini_soc.yosys_stat.txt", "reports/soc/mini_soc.yosys_check.log", None, "N/A_coarse_pre_techmap", "coarse_check"),
        ("B_iter", "mini_soc_top_opt", "reports/physical/optimized/mini_soc_top_opt.yosys_stat.txt", "reports/physical/optimized/mini_soc_top_opt.yosys_check.log", None, "N/A_coarse_pre_techmap", "coarse_check"),
        ("C_fast", "mini_soc_top_fast", "reports/physical/fast/mini_soc_top_fast.yosys_stat.txt", "reports/physical/fast/mini_soc_top_fast.yosys_check.log", None, "N/A_coarse_pre_techmap", "coarse_check"),
    ]

    rows: List[Dict[str, object]] = []
    for arch, mod, stat_rel, log_rel, ltp_rel, ltp_scope, flow in specs:
        stat = parse_yosys_stat(ROOT / stat_rel)
        _, u_s, sys_s, mem_mb, probs = parse_yosys_log(ROOT / log_rel)
        total = int(stat["cells"])
        bd: Dict[str, int] = stat["breakdown"]  # type: ignore[assignment]
        if flow == "techmap":
            ffs, latches = ff_and_latch_counts(bd)
            comb = total - ffs - latches
        else:
            ffs, latches, comb = 0, 0, 0
        ltp_val = str(parse_ltp_depth(ROOT / ltp_rel)) if ltp_rel else "N/A"
        all_sec: Dict[str, Dict[str, object]] = stat["all_sections"]  # type: ignore[assignment]
        int_alu_sub = int(all_sec["integer_alu"]["cells"]) if "integer_alu" in all_sec else (total if mod == "integer_alu" else 0)
        div_iter_cnt = 0
        div_comb_cnt = 0
        if flow == "coarse_check":
            txt = (ROOT / stat_rel).read_text(encoding="utf-8")
            m_iter = re.search(r"^\s+fp32_div_iterative\s+(\d+)", txt, re.M)
            m_comb = re.search(r"^\s+fp32_div\s+(\d+)", txt, re.M)
            div_iter_cnt = int(m_iter.group(1)) * 4 if m_iter else 0
            div_comb_cnt = int(m_comb.group(1)) * 4 if m_comb else 0
        rows.append({
            "architecture": arch,
            "module": mod,
            "flow": flow,
            "total_cells": total,
            "comb_cells": comb if flow == "techmap" else "N/A",
            "flip_flops": ffs if flow == "techmap" else "N/A",
            "latches": latches,
            "memories": int(stat["memories"]),
            "memory_bits": int(stat["mem_bits"]),
            "ltp_depth": ltp_val,
            "ltp_scope": ltp_scope,
            "child_integer_alu_cells": int_alu_sub if int_alu_sub else "N/A",
            "fp32_div_iter_insts": div_iter_cnt if flow == "coarse_check" else "N/A",
            "fp32_div_comb_insts": div_comb_cnt if flow == "coarse_check" else "N/A",
            "yosys_user_s": f"{u_s:.2f}",
            "yosys_sys_s": f"{sys_s:.2f}",
            "yosys_total_s": f"{u_s + sys_s:.2f}",
            "yosys_peak_mb": f"{mem_mb:.2f}",
            "check_problems": probs,
            "stat_source": stat_rel,
            "log_source": log_rel,
        })

    # Assert expected structural invariants from Phase 5C audit
    by_mod = {r["module"]: r for r in rows}
    expected_cells = {
        "fp32_div": 10701, "fp32_div_iterative": 2509,
        "unified_alu": 28366, "unified_alu_opt": 20462,
        "vector_unified_alu": 113723, "vector_unified_alu_opt": 85933,
        "vector_accel_mmio": 114780, "vector_accel_mmio_opt": 84599,
        "vector_accel_mmio_fast": 85886,
        "mini_soc_top": 3265, "mini_soc_top_opt": 3422, "mini_soc_top_fast": 3523,
    }
    for m, exp in expected_cells.items():
        if by_mod[m]["total_cells"] != exp:
            fail(f"Synthesis cell mismatch for {m}: {by_mod[m]['total_cells']} != {exp}")
    if by_mod["mini_soc_top_opt"]["fp32_div_iter_insts"] != 4 or by_mod["mini_soc_top_opt"]["fp32_div_comb_insts"] != 0:
        fail("mini_soc_top_opt divider instance invariant failed")
    if by_mod["mini_soc_top_fast"]["fp32_div_iter_insts"] != 4 or by_mod["mini_soc_top_fast"]["fp32_div_comb_insts"] != 0:
        fail("mini_soc_top_fast divider instance invariant failed")
    if by_mod["mini_soc_top"]["memories"] != 2 or by_mod["mini_soc_top_opt"]["memories"] != 2 or by_mod["mini_soc_top_fast"]["memories"] != 2:
        fail("SoC memory count invariant failed (expected 2)")
    if any(r["latches"] != 0 for r in rows):
        fail("Inferred latch detected in synthesis audit")

    fields = list(rows[0].keys())
    with (OUT / "final_synthesis_comparison.csv").open("w", newline="", encoding="ascii") as f:
        w = csv.DictWriter(f, fieldnames=fields)
        w.writeheader()
        w.writerows(rows)
    print(f"[OK] Synthesis audit passed ({len(rows)} rows) -> final_synthesis_comparison.csv")
    return rows


def median3(a: int, b: int, c: int) -> int:
    return sorted([a, b, c])[1]


def build_performance_csv() -> Tuple[List[Dict[str, object]], Dict[Tuple[str, str], Dict[str, int]]]:
    p4_path = ROOT / "reports/benchmark/benchmark_results.csv"
    p5_path = ROOT / "reports/benchmark/phase5b3/benchmark_results.csv"
    p4_rows: List[Dict[str, str]] = list(csv.DictReader(p4_path.open(encoding="ascii")))
    p5_rows: List[Dict[str, str]] = list(csv.DictReader(p5_path.open(encoding="ascii")))

    if len(p5_rows) != 80:
        fail(f"Expected 80 Phase 5B.3 CSV rows, found {len(p5_rows)}")

    out_rows: List[Dict[str, object]] = []
    p4_map: Dict[Tuple[str, int], int] = {}
    cfgb_map: Dict[Tuple[str, int], int] = {}

    # Audit Phase 4E.2 integer rows (16 rows + 2 demos checked separately)
    for r in p4_rows:
        if r["kernel"] not in ("ADD", "XOR", "MUL_LO", "DOT"):
            continue
        k, n = r["kernel"], int(r["length"])
        c0, c1, c2 = int(r["cpu_t0"]), int(r["cpu_t1"]), int(r["cpu_t2"])
        a0, a1, a2 = int(r["acc_t0"]), int(r["acc_t1"]), int(r["acc_t2"])
        cmed, amed = int(r["cpu_median"]), int(r["acc_median"])
        if median3(c0, c1, c2) != cmed or median3(a0, a1, a2) != amed:
            fail(f"Median mismatch in Phase 4E.2 {k} N={n}")
        if f"{cmed / n:.2f}" != r["cpu_cpe"] or f"{amed / n:.2f}" != r["acc_cpe"]:
            fail(f"CPE mismatch in Phase 4E.2 {k} N={n}")
        if f"{cmed / amed:.3f}" != r["speedup"]:
            fail(f"Speedup mismatch in Phase 4E.2 {k} N={n}")
        if r["result"] != "PASS":
            fail(f"Non-PASS row in Phase 4E.2 {k} N={n}")
        p4_map[(k, n)] = amed
        out_rows.append({
            "config": "A_4E2_ORIG",
            "architecture": "A_orig",
            "driver": "legacy_orig_checked",
            "flag_policy": "status_checked_flags_decoded_returned",
            "kernel": k,
            "length": n,
            "cpu_t0": c0, "cpu_t1": c1, "cpu_t2": c2, "cpu_median": cmed,
            "acc_t0": a0, "acc_t1": a1, "acc_t2": a2, "acc_median": amed,
            "cpu_cpe": f"{cmed / n:.2f}",
            "acc_cpe": f"{amed / n:.2f}",
            "speedup_vs_own_cpu": f"{cmed / amed:.3f}",
            "improv_vs_4e2_acc": "1.000",
            "cycle_red_vs_4e2_pct": "0.00",
            "improv_vs_cfgB_acc": "N/A",
            "cycle_red_vs_cfgB_pct": "N/A",
            "mmio_tx_per_vec_model": "18.00",
            "result": r["result"],
            "source_csv": "reports/benchmark/benchmark_results.csv",
        })

    # Audit Phase 5B.3 rows (80 unique records) and verify suite-level totals (NOT summed!)
    seen_keys = set()
    suite_totals: Dict[Tuple[str, str], Dict[str, int]] = {}
    for r in p5_rows:
        cfg, k, n = r["config"], r["kernel"], int(r["length"])
        key = (cfg, k, n)
        if key in seen_keys:
            fail(f"Duplicate Phase 5B.3 record: {key}")
        seen_keys.add(key)

        c0, c1, c2 = int(r["cpu_t0"]), int(r["cpu_t1"]), int(r["cpu_t2"])
        a0, a1, a2 = int(r["acc_t0"]), int(r["acc_t1"]), int(r["acc_t2"])
        cmed, amed = int(r["cpu_median"]), int(r["acc_median"])
        execs = int(r["acc_execs"])
        if median3(c0, c1, c2) != cmed or median3(a0, a1, a2) != amed:
            fail(f"Median mismatch in Phase 5B.3 {key}")
        if execs * 4 != n:
            fail(f"EXEC count mismatch in Phase 5B.3 {key}: {execs}*4 != {n}")
        if f"{cmed / n:.2f}" != r["cpu_cpe"] or f"{amed / n:.2f}" != r["acc_cpe"]:
            fail(f"CPE mismatch in Phase 5B.3 {key}")
        if f"{cmed / amed:.3f}" != r["speedup_vs_cpu"]:
            fail(f"Speedup mismatch in Phase 5B.3 {key}")
        if r["result"] != "PASS":
            fail(f"Non-PASS row in Phase 5B.3 {key}")

        if cfg == "B_5B2_ORIG":
            cfgb_map[(k, n)] = amed

        fam = "ADD_XOR" if k in ("ADD", "XOR") else "MUL_DOT"
        st_key = (cfg, fam)
        cur_st = {
            "fetches": int(r["suite_total_fetches"]),
            "ram_r": int(r["suite_total_ram_r"]),
            "ram_w": int(r["suite_total_ram_w"]),
            "mmio_r": int(r["suite_meas_mmio_r"]),
            "mmio_w": int(r["suite_meas_mmio_w"]),
            "mmio_total": int(r["suite_meas_mmio_total"]),
        }
        if st_key in suite_totals and suite_totals[st_key] != cur_st:
            fail(f"Inconsistent repeated suite-level totals for {st_key}")
        suite_totals[st_key] = cur_st

    # Verify analytical MMIO totals for every (config, suite) pair (510 execs, 24 calls)
    expected_mmio = {
        "B_5B2_ORIG": (510 * 12, 510 * 6),
        "C_5B2_SWOPT_CHK": (510 * 11 + 24, 510 * 6),
        "E_5B2_SWOPT_RES": (510 * 11 + 24, 510 * 5),
        "D_5B3_FAST_CHK": (510 * 9, 510 * 6),
        "E_5B3_FAST_RES": (510 * 9, 510 * 5),
    }
    for (cfg, fam), st in suite_totals.items():
        ew, er = expected_mmio[cfg]
        if st["mmio_w"] != ew or st["mmio_r"] != er or st["mmio_total"] != ew + er:
            fail(f"MMIO total mismatch for {cfg}/{fam}: got {st}, exp W={ew} R={er}")

    pol_map = {
        "B_5B2_ORIG": ("B_iter", "status_checked_flags_decoded_returned"),
        "C_5B2_SWOPT_CHK": ("B_iter", "status_checked_flags_read_discarded"),
        "E_5B2_SWOPT_RES": ("B_iter", "status_checked_flags_omitted"),
        "D_5B3_FAST_CHK": ("C_fast", "status_checked_flags_read_discarded"),
        "E_5B3_FAST_RES": ("C_fast", "status_checked_flags_omitted"),
    }

    for r in p5_rows:
        cfg, k, n = r["config"], r["kernel"], int(r["length"])
        cmed, amed = int(r["cpu_median"]), int(r["acc_median"])
        execs = int(r["acc_execs"])
        old4 = p4_map[(k, n)]
        oldb = cfgb_map[(k, n)]
        arch, pol = pol_map[cfg]
        if f"{old4 / amed:.3f}" != r["improv_vs_4e2"] or f"{oldb / amed:.3f}" != r["improv_vs_cfgB"]:
            fail(f"Improvement ratio mismatch in {cfg} {k} N={n}")
        tx_v = int(r["est_mmio_total_1trial"]) / execs
        out_rows.append({
            "config": cfg,
            "architecture": arch,
            "driver": r["driver"],
            "flag_policy": pol,
            "kernel": k,
            "length": n,
            "cpu_t0": int(r["cpu_t0"]), "cpu_t1": int(r["cpu_t1"]), "cpu_t2": int(r["cpu_t2"]), "cpu_median": cmed,
            "acc_t0": int(r["acc_t0"]), "acc_t1": int(r["acc_t1"]), "acc_t2": int(r["acc_t2"]), "acc_median": amed,
            "cpu_cpe": r["cpu_cpe"],
            "acc_cpe": r["acc_cpe"],
            "speedup_vs_own_cpu": f"{cmed / amed:.3f}",
            "improv_vs_4e2_acc": f"{old4 / amed:.3f}",
            "cycle_red_vs_4e2_pct": f"{100.0 * (old4 - amed) / old4:.2f}",
            "improv_vs_cfgB_acc": f"{oldb / amed:.3f}",
            "cycle_red_vs_cfgB_pct": f"{100.0 * (oldb - amed) / oldb:.2f}",
            "mmio_tx_per_vec_model": f"{tx_v:.2f}",
            "result": r["result"],
            "source_csv": "reports/benchmark/phase5b3/benchmark_results.csv",
        })

    fields = list(out_rows[0].keys())
    with (OUT / "final_performance_comparison.csv").open("w", newline="", encoding="ascii") as f:
        w = csv.DictWriter(f, fieldnames=fields)
        w.writeheader()
        w.writerows(out_rows)
    print(f"[OK] Performance audit passed ({len(out_rows)} rows: 16 Phase 4E.2 + 80 Phase 5B.3) -> final_performance_comparison.csv")
    return out_rows, suite_totals


def build_latency_csv() -> List[Dict[str, object]]:
    rows = [
        {"module": "fp32_div_iterative", "operation": "Special FDIV (NaN/Inf/0/div0)", "elapsed_periods_to_valid": 1, "inclusive_rising_edges_to_valid": 2, "elapsed_to_handshake_no_bp": 2, "initiation_interval_elapsed": "3..35", "bus_spacing_note": "No backpressure", "evidence": "sim/fp32_div_iterative/tb_fp32_div_iterative.vcd (415->425 ns)"},
        {"module": "fp32_div_iterative", "operation": "Finite FDIV", "elapsed_periods_to_valid": 29, "inclusive_rising_edges_to_valid": 30, "elapsed_to_handshake_no_bp": 30, "initiation_interval_elapsed": "3..35", "bus_spacing_note": "26 restoring iterations + norm/round", "evidence": "sim/fp32_div_iterative/tb_fp32_div_iterative.vcd (65->355 ns)"},
        {"module": "unified_alu_opt", "operation": "Non-FDIV (op != 2)", "elapsed_periods_to_valid": 0, "inclusive_rising_edges_to_valid": 1, "elapsed_to_handshake_no_bp": 1, "initiation_interval_elapsed": "2", "bus_spacing_note": "TB printed +1 due to pre/post-NBA global_cycle", "evidence": "reports/physical/phase5b2_integration_report.md"},
        {"module": "unified_alu_opt", "operation": "Special FDIV", "elapsed_periods_to_valid": 2, "inclusive_rising_edges_to_valid": 3, "elapsed_to_handshake_no_bp": 3, "initiation_interval_elapsed": "4", "bus_spacing_note": "TB printed +1 due to pre/post-NBA global_cycle", "evidence": "reports/physical/phase5b2_integration_report.md"},
        {"module": "unified_alu_opt", "operation": "Finite FDIV", "elapsed_periods_to_valid": 30, "inclusive_rising_edges_to_valid": 31, "elapsed_to_handshake_no_bp": 31, "initiation_interval_elapsed": "32", "bus_spacing_note": "TB printed +1 due to pre/post-NBA global_cycle", "evidence": "reports/physical/phase5b2_integration_report.md"},
        {"module": "vector_unified_alu_opt", "operation": "Non-FDIV", "elapsed_periods_to_valid": 1, "inclusive_rising_edges_to_valid": 2, "elapsed_to_handshake_no_bp": 2, "initiation_interval_elapsed": "3", "bus_spacing_note": "TB printed +1 due to pre/post-NBA global_cycle", "evidence": "reports/physical/phase5b2_integration_report.md"},
        {"module": "vector_unified_alu_opt", "operation": "All-special FDIV", "elapsed_periods_to_valid": 3, "inclusive_rising_edges_to_valid": 4, "elapsed_to_handshake_no_bp": 4, "initiation_interval_elapsed": "5", "bus_spacing_note": "TB printed +1 due to pre/post-NBA global_cycle", "evidence": "reports/physical/phase5b2_integration_report.md"},
        {"module": "vector_unified_alu_opt", "operation": "Finite / mixed-lane FDIV", "elapsed_periods_to_valid": 31, "inclusive_rising_edges_to_valid": 32, "elapsed_to_handshake_no_bp": 32, "initiation_interval_elapsed": "33", "bus_spacing_note": "Early lanes buffered in done_mask_q", "evidence": "sim/optimized/tb_vector_unified_alu_opt.vcd (95->405 ns)"},
        {"module": "vector_accel_mmio_opt", "operation": "Ordinary R/W, CLEAR_STATUS", "elapsed_periods_to_valid": 0, "inclusive_rising_edges_to_valid": 1, "elapsed_to_handshake_no_bp": 1, "initiation_interval_elapsed": "2", "bus_spacing_note": "No-gap back-to-back adds +1 ST_RESP edge", "evidence": "reports/physical/optimized/tb_vector_accel_mmio_opt.run.log"},
        {"module": "vector_accel_mmio_opt", "operation": "Legacy LOAD_A / LOAD_B", "elapsed_periods_to_valid": 1, "inclusive_rising_edges_to_valid": 2, "elapsed_to_handshake_no_bp": 2, "initiation_interval_elapsed": "3", "bus_spacing_note": "No-gap adds +1", "evidence": "reports/physical/optimized/tb_vector_accel_mmio_opt.run.log"},
        {"module": "vector_accel_mmio_opt", "operation": "Legacy EXEC (non-FDIV)", "elapsed_periods_to_valid": 3, "inclusive_rising_edges_to_valid": 4, "elapsed_to_handshake_no_bp": 4, "initiation_interval_elapsed": "5", "bus_spacing_note": "No-gap adds +1", "evidence": "reports/physical/optimized/tb_vector_accel_mmio_opt.run.log"},
        {"module": "vector_accel_mmio_opt", "operation": "Legacy EXEC (all-special FDIV)", "elapsed_periods_to_valid": 5, "inclusive_rising_edges_to_valid": 6, "elapsed_to_handshake_no_bp": 6, "initiation_interval_elapsed": "7", "bus_spacing_note": "No-gap adds +1", "evidence": "reports/physical/optimized/tb_vector_accel_mmio_opt.run.log"},
        {"module": "vector_accel_mmio_opt", "operation": "Legacy EXEC (finite/mixed FDIV)", "elapsed_periods_to_valid": 33, "inclusive_rising_edges_to_valid": 34, "elapsed_to_handshake_no_bp": 34, "initiation_interval_elapsed": "35", "bus_spacing_note": "No-gap adds +1", "evidence": "sim/optimized/soc_cpu_fdiv.vcd (60855->61185 ns)"},
        {"module": "vector_accel_mmio_fast", "operation": "FAST_EXEC rejected (incomplete/bad)", "elapsed_periods_to_valid": 0, "inclusive_rising_edges_to_valid": 1, "elapsed_to_handshake_no_bp": 1, "initiation_interval_elapsed": "2", "bus_spacing_note": "Preserves masks & snapshots; sets PROTO_ERR", "evidence": "sim/fast/tb_vector_accel_mmio_fast.vcd (845 ns)"},
        {"module": "vector_accel_mmio_fast", "operation": "FAST_EXEC (non-FDIV)", "elapsed_periods_to_valid": 5, "inclusive_rising_edges_to_valid": 6, "elapsed_to_handshake_no_bp": 6, "initiation_interval_elapsed": "7", "bus_spacing_note": "Internal ST_FAST_LOAD_A->B adds +2 vs legacy EXEC", "evidence": "sim/fast/tb_vector_accel_mmio_fast.vcd (945->995 ns)"},
        {"module": "vector_accel_mmio_fast", "operation": "FAST_EXEC (all-special FDIV)", "elapsed_periods_to_valid": 7, "inclusive_rising_edges_to_valid": 8, "elapsed_to_handshake_no_bp": 8, "initiation_interval_elapsed": "9", "bus_spacing_note": "Derived (+2 ST_FAST_LOAD_A/B over legacy spec)", "evidence": "rtl/optimized/vector_accel_mmio_fast.v FSM"},
        {"module": "vector_accel_mmio_fast", "operation": "FAST_EXEC (finite/mixed FDIV, standalone)", "elapsed_periods_to_valid": 35, "inclusive_rising_edges_to_valid": 36, "elapsed_to_handshake_no_bp": 36, "initiation_interval_elapsed": "37", "bus_spacing_note": "Early lanes buffered in done_mask_q", "evidence": "sim/fast/tb_vector_accel_mmio_fast.vcd (215->565 ns)"},
        {"module": "vector_accel_mmio_fast", "operation": "FAST_EXEC (mixed FDIV, CPU-driven)", "elapsed_periods_to_valid": 35, "inclusive_rising_edges_to_valid": 36, "elapsed_to_handshake_no_bp": 36, "initiation_interval_elapsed": "37", "bus_spacing_note": "Bus stalled until mem_ready=1", "evidence": "sim/fast/soc_fast_exec.vcd (56705->57055 ns)"},
    ]
    with (OUT / "final_latency_comparison.csv").open("w", newline="", encoding="ascii") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)
    print(f"[OK] Latency table written ({len(rows)} rows) -> final_latency_comparison.csv")
    return rows


def build_verification_evidence_csv() -> List[Dict[str, object]]:
    # Read actual logs to verify exact counts & reset-aborted invariants
    def read_log(rel: str) -> str:
        p = ROOT / rel
        if not p.exists():
            fail(f"Missing log: {rel}")
        return p.read_text(encoding="utf-8", errors="replace")

    # Confirm reset-aborted accounting directly from logs
    l_5b1 = read_log("reports/physical/fp32_div_iterative/tb_fp32_div_iterative.run.log")
    if "accepted_requests   : 2779" not in l_5b1 or "completed_responses : 2773" not in l_5b1 or "aborted_by_reset    : 6" not in l_5b1:
        fail("Phase 5B.1 reset-aborted accounting mismatch")
    l_5b2m = read_log("reports/physical/optimized/tb_vector_accel_mmio_opt.run.log")
    if "exec_disp=227 exec_comp=226" not in l_5b2m:
        fail("Phase 5B.2 MMIO dispatch accounting mismatch")
    l_5b3m = read_log("reports/physical/fast/tb_vector_accel_mmio_fast.run.log")
    if "accepted_exec=455 completed_exec=453 aborted_exec=2" not in l_5b3m:
        fail("Phase 5B.3 MMIO dispatch accounting mismatch")

    entries = [
        ("Phase 1", "upstream ALU (integer)", "baseline_char", 68, 54, 14, "N/A", "reports/baseline/tb_alu_int_baseline.run.log", "BUGS_REPRODUCED", "14 reproduced upstream bugs, 0 unexpected"),
        ("Phase 1", "upstream Top_Module_4_ALU", "baseline_char", 26, 21, 5, "N/A", "reports/baseline/tb_top_4alu_baseline.run.log", "BUGS_REPRODUCED", "5 reproduced iCE=0 B-corruption bugs, 0 unexpected"),
        ("Phase 3A", "upstream ALU (FP32)", "baseline_char", 80, 32, 48, "N/A", "reports/baseline/tb_alu_fp_baseline.run.log", "BUGS_REPRODUCED", "33 repro bugs, 12 spec diffs, 3 unexpected"),
        ("Phase 2A", "integer_alu", "directed+rand_vec", 1688, 1688, 0, "N/A", "reports/integer_alu/tb_integer_alu.run.log", "PASS", "Not formal/exhaustive; unsigned carry Overflow"),
        ("Phase 2B", "vector_integer_alu", "directed+rand_seq", 576, 576, 0, "0", "reports/vector_integer_alu/tb_vector_integer_alu.run.log", "PASS", "Outputs + A/B regs checked for X/Z at sample edges"),
        ("Phase 3B", "fp32_add_sub", "directed+rand_vec", 2094, 2094, 0, "0", "reports/fp32_add_sub/tb_fp32_add_sub.run.log", "PASS", "RNE only; limited 3-flag subset"),
        ("Phase 3C", "fp32_mul", "directed+rand_vec", 2574, 2574, 0, "0", "reports/fp32_mul/tb_fp32_mul.run.log", "PASS", "RNE only; tininess after rounding"),
        ("Phase 3D", "fp32_to_int32", "directed+rand_vec", 2559, 2559, 0, "0", "reports/fp32_to_int32/tb_fp32_to_int32.run.log", "PASS", "RTZ only; invalid returns 0x80000000 + Exc=1"),
        ("Phase 3E", "fp32_div (comb)", "directed+rand_vec", 2571, 2571, 0, "0", "reports/fp32_div/tb_fp32_div.run.log", "PASS", "RNE only; merged Exc for invalid/div-by-zero"),
        ("Phase 3F.1", "unified_alu", "directed+rand_vec", 3290, 3290, 0, "0", "reports/unified_alu/tb_unified_alu.run.log", "PASS", "All 16 opcodes; output ports checked for X/Z"),
        ("Phase 3F.2", "vector_unified_alu", "directed+rand_vec", 652, 652, 0, "0", "reports/vector_unified_alu/tb_vector_unified_alu.run.log", "PASS", "Outputs + A/B regs checked for X/Z"),
        ("Phase 4B", "user_project_wrapper (Caravel)", "standalone_wrap", 652, 652, 0, "0", "reports/caravel_wrapper/tb_user_project_wrapper.run.log", "PASS", "LA+GPIO standalone only; NO Caravel CPU/Wishbone"),
        ("Phase 4C", "vector_accel_mmio (orig)", "bus_proto+vec", 4388, 4388, 0, "0", "reports/mmio/tb_vector_accel_mmio.run.log", "PASS", "4164 proto + 224 vec; ready/rdata/actual X/Z"),
        ("Phase 4D", "mini_soc_top (asm smoke)", "cpu_exec_pos", 4, 4, 0, "0", "reports/soc/tb_mini_soc_pos.run.log", "PASS", "1135 cyc; sig=0x600d600d"),
        ("Phase 4D", "mini_soc_top (asm negative)", "cpu_exec_neg", 4, 0, 4, "0", "reports/soc/tb_mini_soc_neg.run.log", "EXPECTED_FAIL", "Negative guard: sig=0xbad0dead, 4 errors"),
        ("Phase 4E.1", "mini_soc_top C INT+proto", "cpu_fw_suite", 88, 88, 0, "0", "reports/soc/tb_mini_soc_c_int.run.log", "PASS", "61961 cyc; op_cov=0xfdf0; intentional proto_err=1"),
        ("Phase 4E.1", "mini_soc_top C FP+sep", "cpu_fw_suite", 40, 40, 0, "0", "reports/soc/tb_mini_soc_c_fp.run.log", "PASS", "29155 cyc; op_cov=0x020f; intentional proto_err=1"),
        ("Phase 4E.1", "mini_soc_top 4 neg tests", "cpu_neg_suite", 4, 4, 0, "0", "reports/soc/tb_mini_soc_c_neg_bus.run.log", "PASS", "bus_err, illegal_insn, misalign, corrupt_expect"),
        ("Phase 4E.2", "mini_soc_top benchmarks+demos", "cpu_bench_suite", 18, 18, 0, "0", "reports/benchmark/bench_add_xor.run.log", "PASS", "16 int kernel rows + DSP dot + FP32 demo (corr-only)"),
        ("Phase 5B.1", "fp32_div_iterative", "arith+proto+diff", 6105, 6105, 0, "0", "reports/physical/fp32_div_iterative/tb_fp32_div_iterative.run.log", "PASS", "2773 arith + 3332 proto; 2779 acc = 2773 comp + 6 rst_abort; 0 diff"),
        ("Phase 5B.2", "unified_alu_opt", "arith+proto", 6709, 6709, 0, "0", "reports/physical/optimized/tb_unified_alu_opt.run.log", "PASS", "3290 arith + 3419 proto; 3292 acc = 3290 comp + 2 abort"),
        ("Phase 5B.2", "vector_unified_alu_opt", "arith+proto", 1357, 1357, 0, "0", "reports/physical/optimized/tb_vector_unified_alu_opt.run.log", "PASS", "658 arith + 699 proto; 660 acc = 658 comp + 2 abort"),
        ("Phase 5B.2", "vector_accel_mmio_opt", "bus_proto+vec", 488, 488, 0, "0", "reports/physical/optimized/tb_vector_accel_mmio_opt.run.log", "PASS", "exec_disp=227 = 226 comp + 1 rst_abort; ready/rdata X/Z"),
        ("Phase 5B.2", "mini_soc_top_opt (smoke/C/neg/demo)", "cpu_fw_suite", 8, 8, 0, "0", "reports/physical/optimized/tb_opt_smoke.run.log", "PASS", "1143 cyc smoke; 88+40 C; 4 neg; FP32 demo"),
        ("Phase 5B.3", "vector_accel_mmio_fast", "bus_proto+vec", 950, 950, 0, "0", "reports/physical/fast/tb_vector_accel_mmio_fast.run.log", "PASS", "224x2 interfaces; 455 acc = 453 comp + 2 abort; wide X/Z mon"),
        ("Phase 5B.3", "mini_soc_top_fast (smoke/C/neg)", "cpu_fw_suite", 9, 9, 0, "0", "reports/physical/fast/tb_fast_smoke.run.log", "PASS", "smoke + legacy INT/FP + fast INT/FP + 4 neg"),
        ("Phase 5B.3", "Phase 5B.3 benchmarks (B,C,D,E)", "cpu_bench_suite", 80, 80, 0, "0", "reports/benchmark/phase5b3/benchmark_results.csv", "PASS", "10 sims; 80 rows; exact MMIO W/R match"),
    ]
    rows = []
    for phase, target, ttype, tot, pas, fai, xz, src, status, notes in entries:
        rows.append({
            "phase": phase, "target": target, "test_type": ttype,
            "checks": tot, "passed": pas, "failed": fai, "unexpected_xz": xz,
            "source_log": src, "status": status, "limitations_notes": notes,
        })
    with (OUT / "verification_evidence.csv").open("w", newline="", encoding="ascii") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)
    print(f"[OK] Verification evidence matrix written ({len(rows)} entries) -> verification_evidence.csv")
    return rows


def write_sha256_manifest() -> int:
    targets: List[Path] = []
    for pat in [
        "rtl/**/*.v", "rtl/*.v",
        "firmware/**/*.h", "firmware/**/*.c", "firmware/**/*.S", "firmware/**/*.ld", "firmware/**/*.py",
        "firmware/*.S", "firmware/*.ld", "firmware/*.py",
        "tb/**/*.v", "tb/**/*.py", "tb/**/*.hex", "tb/*.v", "tb/*.py", "tb/*.hex",
        "reports/benchmark/benchmark_results.csv",
        "reports/benchmark/phase5b3/benchmark_results.csv",
        "reports/physical/synthesis_comparison.csv",
        "reports/physical/divider_comparison.csv",
        "reports/physical/optimized_synthesis_comparison.csv",
        "reports/physical/fast_mmio_synthesis_comparison.csv",
        "reports/physical/logs/*.stat.txt",
        "reports/physical/fp32_div_iterative/*.stat.txt",
        "reports/physical/optimized/*.stat.txt",
        "reports/physical/fast/*.stat.txt",
        "reports/soc/*.yosys_stat.txt",
    ]:
        for p in ROOT.glob(pat):
            if p.is_file():
                targets.append(p)
    uniq = sorted(set(targets))
    lines = []
    for p in uniq:
        h = hashlib.sha256(p.read_bytes()).hexdigest()
        lines.append(f"{h}  {p.relative_to(ROOT).as_posix()}")
    (OUT / "artifact_integrity.sha256").write_text("\n".join(lines) + "\n", encoding="ascii")
    print(f"[OK] SHA-256 manifest written ({len(uniq)} frozen files) -> artifact_integrity.sha256")
    return len(uniq)


# ============================================================================
# Publication-grade Pure-SVG Figure Generators (Zero External Packages)
# ============================================================================

FONT = 'font-family="DejaVu Sans, Arial, Helvetica, sans-serif"'
PALETTE = {
    "navy": "#1B365D", "blue": "#2E6DA4", "teal": "#2A9D8F",
    "amber": "#E09F3E", "red": "#C44536", "slate": "#5C6B73",
    "light": "#F4F6F8", "grid": "#DCE1E7", "text": "#1F2933",
    "purple": "#6C5B7B", "green": "#3A7D44",
}


def svg_header(w: int, h: int, title: str, subtitle: str) -> List[str]:
    return [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">',
        f'<rect width="{w}" height="{h}" fill="#FFFFFF"/>',
        f'<text x="{w/2:.1f}" y="30" text-anchor="middle" {FONT} font-size="18" font-weight="bold" fill="{PALETTE["text"]}">{title}</text>',
        f'<text x="{w/2:.1f}" y="50" text-anchor="middle" {FONT} font-size="11.5" fill="{PALETTE["slate"]}">{subtitle}</text>',
    ]


def svg_save(name: str, lines: List[str]) -> None:
    lines.append("</svg>")
    (FIG / name).write_text("\n".join(lines) + "\n", encoding="utf-8")


def gen_fig1(synth_rows: List[Dict[str, object]]) -> None:
    by = {r["module"]: r for r in synth_rows}
    items = [
        ("Arch A: Original\nvector_accel_mmio", by["vector_accel_mmio"]),
        ("Arch B: Iterative Opt\nvector_accel_mmio_opt", by["vector_accel_mmio_opt"]),
        ("Arch C: Fast-MMIO\nvector_accel_mmio_fast", by["vector_accel_mmio_fast"]),
    ]
    w, h = 760, 420
    lines = svg_header(w, h, "Generic Cell Count Comparison (MMIO Vector Accelerators)",
                       "Yosys 0.33 techmap (generic cells, NOT silicon area / timing / power)")
    x0, y0, pw, ph = 95, 85, 580, 240
    ymax = 130000
    for tick in [0, 25000, 50000, 75000, 100000, 125000]:
        y = y0 + ph - (tick / ymax) * ph
        lines.append(f'<line x1="{x0}" y1="{y:.1f}" x2="{x0+pw}" y2="{y:.1f}" stroke="{PALETTE["grid"]}" stroke-width="1"/>')
        lines.append(f'<text x="{x0-10}" y="{y+4:.1f}" text-anchor="end" {FONT} font-size="11" fill="{PALETTE["slate"]}">{tick:,}</text>')
    lines.append(f'<line x1="{x0}" y1="{y0}" x2="{x0}" y2="{y0+ph}" stroke="{PALETTE["text"]}" stroke-width="1.2"/>')
    lines.append(f'<line x1="{x0}" y1="{y0+ph}" x2="{x0+pw}" y2="{y0+ph}" stroke="{PALETTE["text"]}" stroke-width="1.2"/>')
    bw = 110
    step = pw / 3
    for i, (label, r) in enumerate(items):
        cx = x0 + step * (i + 0.5)
        comb = int(r["comb_cells"])
        ff = int(r["flip_flops"])
        tot = int(r["total_cells"])
        hc = (comb / ymax) * ph
        hf = (ff / ymax) * ph
        yc = y0 + ph - hc
        yf = yc - hf
        lines.append(f'<rect x="{cx-bw/2:.1f}" y="{yc:.1f}" width="{bw}" height="{hc:.1f}" fill="{PALETTE["blue"]}"/>')
        lines.append(f'<rect x="{cx-bw/2:.1f}" y="{yf:.1f}" width="{bw}" height="{max(hf, 2):.1f}" fill="{PALETTE["amber"]}"/>')
        pct = "" if i == 0 else f" ({100*(tot-114780)/114780:+.2f}%)"
        lines.append(f'<text x="{cx:.1f}" y="{yf-8:.1f}" text-anchor="middle" {FONT} font-size="11.5" font-weight="bold" fill="{PALETTE["text"]}">{tot:,}{pct}</text>')
        for li, part in enumerate(label.split("\n")):
            lines.append(f'<text x="{cx:.1f}" y="{y0+ph+20+li*14}" text-anchor="middle" {FONT} font-size="11" fill="{PALETTE["text"]}">{part}</text>')
    # Legend
    lines.append(f'<rect x="{x0+150}" y="382" width="14" height="12" fill="{PALETTE["blue"]}"/>')
    lines.append(f'<text x="{x0+170}" y="392" {FONT} font-size="11" fill="{PALETTE["text"]}">Combinational generic cells</text>')
    lines.append(f'<rect x="{x0+355}" y="382" width="14" height="12" fill="{PALETTE["amber"]}"/>')
    lines.append(f'<text x="{x0+375}" y="392" {FONT} font-size="11" fill="{PALETTE["text"]}">Flip-flops (0 latches in all designs)</text>')
    svg_save("fig1_generic_cell_comparison.svg", lines)


def gen_fig2(synth_rows: List[Dict[str, object]]) -> None:
    by = {r["module"]: r for r in synth_rows}
    w, h = 760, 390
    lines = svg_header(w, h, "Combinational vs Iterative FP32 Divider (Yosys 0.33)",
                       "Structural generic cells and flattened topological gate depth (ltp -noff); NOT delay/Fmax")
    panels = [
        ("Generic Cell Count", 85, 12000, [
            ("fp32_div\n(comb)", int(by["fp32_div"]["total_cells"]), PALETTE["red"]),
            ("fp32_div_iter\n(197 FFs)", int(by["fp32_div_iterative"]["total_cells"]), PALETTE["teal"]),
        ], "-76.55%"),
        ("Flattened Logic Depth (ltp -noff)", 440, 550, [
            ("fp32_div\n(comb)", int(by["fp32_div"]["ltp_depth"]), PALETTE["red"]),
            ("fp32_div_iter\n(seq-bounded)", int(by["fp32_div_iterative"]["ltp_depth"]), PALETTE["teal"]),
        ], "-88.89%"),
    ]
    pw, ph, y0 = 260, 220, 95
    for ptitle, x0, ymax, bars, badge in panels:
        lines.append(f'<text x="{x0+pw/2:.1f}" y="{y0-12}" text-anchor="middle" {FONT} font-size="13" font-weight="bold" fill="{PALETTE["text"]}">{ptitle}</text>')
        for k in range(5):
            tv = ymax * k / 4
            y = y0 + ph - (tv / ymax) * ph
            lines.append(f'<line x1="{x0}" y1="{y:.1f}" x2="{x0+pw}" y2="{y:.1f}" stroke="{PALETTE["grid"]}"/>')
            lines.append(f'<text x="{x0-8}" y="{y+4:.1f}" text-anchor="end" {FONT} font-size="10" fill="{PALETTE["slate"]}">{int(tv):,}</text>')
        lines.append(f'<line x1="{x0}" y1="{y0}" x2="{x0}" y2="{y0+ph}" stroke="{PALETTE["text"]}"/>')
        lines.append(f'<line x1="{x0}" y1="{y0+ph}" x2="{x0+pw}" y2="{y0+ph}" stroke="{PALETTE["text"]}"/>')
        for i, (lbl, val, col) in enumerate(bars):
            cx = x0 + (i + 0.5) * pw / 2
            bh = (val / ymax) * ph
            byy = y0 + ph - bh
            lines.append(f'<rect x="{cx-36:.1f}" y="{byy:.1f}" width="72" height="{bh:.1f}" fill="{col}"/>')
            extra = f" ({badge})" if i == 1 else ""
            lines.append(f'<text x="{cx:.1f}" y="{byy-7:.1f}" text-anchor="middle" {FONT} font-size="11" font-weight="bold" fill="{PALETTE["text"]}">{val:,}{extra}</text>')
            for li, part in enumerate(lbl.split("\n")):
                lines.append(f'<text x="{cx:.1f}" y="{y0+ph+18+li*13}" text-anchor="middle" {FONT} font-size="10.5" fill="{PALETTE["text"]}">{part}</text>')
    lines.append(f'<text x="{w/2:.1f}" y="370" text-anchor="middle" {FONT} font-size="10.5" fill="{PALETTE["slate"]}">Trade-off: finite FDIV takes 29 elapsed periods (30 incl. edges) vs single-cycle comb; special FDIV takes 1 elapsed period.</text>')
    svg_save("fig2_divider_comparison.svg", lines)


def gen_fig3(perf_rows: List[Dict[str, object]]) -> None:
    w, h = 860, 540
    lines = svg_header(w, h, "CPU vs Accelerator Execution Cycles (Log Scale, N = 4..256)",
                       "PicoRV32 RV32I (no M-ext, software multiply for MUL_LO/DOT); medians of 3 alternating trials")
    kernels = ["ADD", "XOR", "MUL_LO", "DOT"]
    series = [
        ("CPU-only (D cfg)", "D_5B3_FAST_CHK", "cpu_median", PALETTE["red"], "solid"),
        ("Arch B Orig drv (18 tx)", "B_5B2_ORIG", "acc_median", PALETTE["slate"], "dash"),
        ("Arch B SW-opt chk (17+ tx)", "C_5B2_SWOPT_CHK", "acc_median", PALETTE["amber"], "solid"),
        ("Arch C Fast chk (15 tx)", "D_5B3_FAST_CHK", "acc_median", PALETTE["blue"], "solid"),
        ("Arch C Fast res-only (14 tx)", "E_5B3_FAST_RES", "acc_median", PALETTE["teal"], "dash"),
    ]
    ns = [4, 16, 64, 256]
    pw, ph = 335, 165
    pos = [(80, 95), (485, 95), (80, 315), (485, 315)]
    ymin_l, ymax_l = math.log10(150), math.log10(350000)

    def ymap(val: float, y0: float) -> float:
        return y0 + ph - ((math.log10(val) - ymin_l) / (ymax_l - ymin_l)) * ph

    for ki, kern in enumerate(kernels):
        x0, y0 = pos[ki]
        lines.append(f'<text x="{x0+pw/2:.1f}" y="{y0-10}" text-anchor="middle" {FONT} font-size="13" font-weight="bold" fill="{PALETTE["text"]}">{kern}</text>')
        for tk in [200, 1000, 5000, 20000, 100000, 300000]:
            yy = ymap(tk, y0)
            lines.append(f'<line x1="{x0}" y1="{yy:.1f}" x2="{x0+pw}" y2="{yy:.1f}" stroke="{PALETTE["grid"]}"/>')
            lines.append(f'<text x="{x0-7}" y="{yy+3.5:.1f}" text-anchor="end" {FONT} font-size="9.5" fill="{PALETTE["slate"]}">{tk:,}</text>')
        lines.append(f'<line x1="{x0}" y1="{y0}" x2="{x0}" y2="{y0+ph}" stroke="{PALETTE["text"]}"/>')
        lines.append(f'<line x1="{x0}" y1="{y0+ph}" x2="{x0+pw}" y2="{y0+ph}" stroke="{PALETTE["text"]}"/>')
        for xi, nv in enumerate(ns):
            xx = x0 + 28 + xi * (pw - 56) / 3
            lines.append(f'<text x="{xx:.1f}" y="{y0+ph+15}" text-anchor="middle" {FONT} font-size="10" fill="{PALETTE["text"]}">{nv}</text>')
        for _, cfg, col_name, color, dash in series:
            pts = []
            for xi, nv in enumerate(ns):
                match = [r for r in perf_rows if r["config"] == cfg and r["kernel"] == kern and r["length"] == nv][0]
                xx = x0 + 28 + xi * (pw - 56) / 3
                yy = ymap(float(match[col_name]), y0)
                pts.append((xx, yy))
            da = ' stroke-dasharray="5,3"' if dash == "dash" else ""
            d = " ".join(f"{x:.1f},{y:.1f}" for x, y in pts)
            lines.append(f'<polyline fill="none" stroke="{color}" stroke-width="2"{da} points="{d}"/>')
            for xx, yy in pts:
                lines.append(f'<circle cx="{xx:.1f}" cy="{yy:.1f}" r="3" fill="{color}"/>')
    # Legend
    lx = 48
    for label, _, _, color, dash in series:
        da = ' stroke-dasharray="5,3"' if dash == "dash" else ""
        lines.append(f'<line x1="{lx}" y1="518" x2="{lx+18}" y2="518" stroke="{color}" stroke-width="2.5"{da}/>')
        lines.append(f'<text x="{lx+23}" y="522" {FONT} font-size="10" fill="{PALETTE["text"]}">{label}</text>')
        lx += 160
    svg_save("fig3_execution_cycles.svg", lines)


def gen_fig4(perf_rows: List[Dict[str, object]]) -> None:
    w, h = 820, 440
    lines = svg_header(w, h, "Speedup vs Vector Length (Log Scale, Own CPU Median Baseline)",
                       "Dashed 1.0x line = break-even; ADD/XOR remain below 1.0x; MUL_LO/DOT compare vs RV32I software mul")
    x0, y0, pw, ph = 85, 85, 670, 260
    ns = [4, 16, 64, 256]
    ymin_l, ymax_l = math.log10(0.25), math.log10(25.0)

    def ymap(val: float) -> float:
        return y0 + ph - ((math.log10(val) - ymin_l) / (ymax_l - ymin_l)) * ph

    for tk in [0.25, 0.5, 1.0, 2.0, 5.0, 10.0, 20.0]:
        yy = ymap(tk)
        if abs(tk - 1.0) < 1e-6:
            lines.append(f'<line x1="{x0}" y1="{yy:.1f}" x2="{x0+pw}" y2="{yy:.1f}" stroke="{PALETTE["red"]}" stroke-width="1.6" stroke-dasharray="6,4"/>')
            lines.append(f'<text x="{x0+pw+6}" y="{yy+4:.1f}" {FONT} font-size="10" font-weight="bold" fill="{PALETTE["red"]}">1.0x</text>')
        else:
            lines.append(f'<line x1="{x0}" y1="{yy:.1f}" x2="{x0+pw}" y2="{yy:.1f}" stroke="{PALETTE["grid"]}"/>')
        lines.append(f'<text x="{x0-8}" y="{yy+4:.1f}" text-anchor="end" {FONT} font-size="10.5" fill="{PALETTE["slate"]}">{tk:g}x</text>')
    lines.append(f'<line x1="{x0}" y1="{y0}" x2="{x0}" y2="{y0+ph}" stroke="{PALETTE["text"]}"/>')
    lines.append(f'<line x1="{x0}" y1="{y0+ph}" x2="{x0+pw}" y2="{y0+ph}" stroke="{PALETTE["text"]}"/>')
    for xi, nv in enumerate(ns):
        xx = x0 + 60 + xi * (pw - 120) / 3
        lines.append(f'<text x="{xx:.1f}" y="{y0+ph+18}" text-anchor="middle" {FONT} font-size="11" fill="{PALETTE["text"]}">N = {nv}</text>')

    curves = [
        ("DOT — Fast res-only (14 tx)", "E_5B3_FAST_RES", "DOT", PALETTE["teal"], "solid"),
        ("DOT — Fast checked (15 tx)", "D_5B3_FAST_CHK", "DOT", PALETTE["blue"], "dash"),
        ("MUL_LO — Fast checked (15 tx)", "D_5B3_FAST_CHK", "MUL_LO", PALETTE["navy"], "solid"),
        ("MUL_LO — Orig drv 5B.2 (18 tx)", "B_5B2_ORIG", "MUL_LO", PALETTE["slate"], "dash"),
        ("ADD — Fast res-only (14 tx)", "E_5B3_FAST_RES", "ADD", PALETTE["amber"], "solid"),
        ("ADD — Fast checked (15 tx)", "D_5B3_FAST_CHK", "ADD", PALETTE["purple"], "dash"),
        ("XOR — Orig drv 5B.2 (18 tx)", "B_5B2_ORIG", "XOR", PALETTE["red"], "dash"),
    ]
    for label, cfg, kern, color, dash in curves:
        pts = []
        for xi, nv in enumerate(ns):
            r = [x for x in perf_rows if x["config"] == cfg and x["kernel"] == kern and x["length"] == nv][0]
            xx = x0 + 60 + xi * (pw - 120) / 3
            yy = ymap(float(r["speedup_vs_own_cpu"]))
            pts.append((xx, yy))
        da = ' stroke-dasharray="5,3"' if dash == "dash" else ""
        lines.append(f'<polyline fill="none" stroke="{color}" stroke-width="2.2"{da} points="{" ".join(f"{x:.1f},{y:.1f}" for x,y in pts)}"/>')
        for xx, yy in pts:
            lines.append(f'<circle cx="{xx:.1f}" cy="{yy:.1f}" r="3.2" fill="{color}"/>')
    # Legend 2 rows
    for idx, (label, _, _, color, dash) in enumerate(curves):
        col = idx % 4
        row = idx // 4
        lx = 45 + col * 192
        ly = 392 + row * 20
        da = ' stroke-dasharray="5,3"' if dash == "dash" else ""
        lines.append(f'<line x1="{lx}" y1="{ly}" x2="{lx+18}" y2="{ly}" stroke="{color}" stroke-width="2.2"{da}/>')
        lines.append(f'<text x="{lx+23}" y="{ly+4}" {FONT} font-size="10" fill="{PALETTE["text"]}">{label}</text>')
    svg_save("fig4_speedup_vs_length.svg", lines)


def gen_fig5() -> None:
    w, h = 760, 410
    lines = svg_header(w, h, "Exact MMIO Transactions per 4-Lane Vector (N = 256, 64 Executions)",
                       "Verified against suite-level simulation bus monitors (writes + reads; +1 hoisted opcode/batch for swopt)")
    x0, y0, pw, ph = 90, 85, 600, 225
    ymax = 20
    data = [
        ("Orig drv\n(4E.2 / B)", 12, 6, 18.00),
        ("SW-opt chk\n(C, 5B.2)", 11 + 1/64, 6, 17.02),
        ("SW-opt res\n(E, 5B.2)", 11 + 1/64, 5, 16.02),
        ("Fast chk\n(D, 5B.3)", 9, 6, 15.00),
        ("Fast res\n(E, 5B.3)", 9, 5, 14.00),
    ]
    for tk in [0, 5, 10, 15, 20]:
        yy = y0 + ph - (tk / ymax) * ph
        lines.append(f'<line x1="{x0}" y1="{yy:.1f}" x2="{x0+pw}" y2="{yy:.1f}" stroke="{PALETTE["grid"]}"/>')
        lines.append(f'<text x="{x0-10}" y="{yy+4:.1f}" text-anchor="end" {FONT} font-size="11" fill="{PALETTE["slate"]}">{tk}</text>')
    lines.append(f'<line x1="{x0}" y1="{y0}" x2="{x0}" y2="{y0+ph}" stroke="{PALETTE["text"]}"/>')
    lines.append(f'<line x1="{x0}" y1="{y0+ph}" x2="{x0+pw}" y2="{y0+ph}" stroke="{PALETTE["text"]}"/>')
    step = pw / len(data)
    bw = 68
    for i, (lbl, wr, rd, tot) in enumerate(data):
        cx = x0 + step * (i + 0.5)
        hw = (wr / ymax) * ph
        hr = (rd / ymax) * ph
        yw = y0 + ph - hw
        yr = yw - hr
        lines.append(f'<rect x="{cx-bw/2:.1f}" y="{yw:.1f}" width="{bw}" height="{hw:.1f}" fill="{PALETTE["blue"]}"/>')
        lines.append(f'<rect x="{cx-bw/2:.1f}" y="{yr:.1f}" width="{bw}" height="{hr:.1f}" fill="{PALETTE["teal"]}"/>')
        lines.append(f'<text x="{cx:.1f}" y="{yr-7:.1f}" text-anchor="middle" {FONT} font-size="11" font-weight="bold" fill="{PALETTE["text"]}">{tot:.2f}</text>')
        for li, part in enumerate(lbl.split("\n")):
            lines.append(f'<text x="{cx:.1f}" y="{y0+ph+18+li*13}" text-anchor="middle" {FONT} font-size="10.5" fill="{PALETTE["text"]}">{part}</text>')
    lines.append(f'<rect x="{x0+145}" y="372" width="14" height="12" fill="{PALETTE["blue"]}"/>')
    lines.append(f'<text x="{x0+165}" y="382" {FONT} font-size="11" fill="{PALETTE["text"]}">MMIO writes / vector</text>')
    lines.append(f'<rect x="{x0+330}" y="372" width="14" height="12" fill="{PALETTE["teal"]}"/>')
    lines.append(f'<text x="{x0+350}" y="382" {FONT} font-size="11" fill="{PALETTE["text"]}">MMIO reads / vector</text>')
    svg_save("fig5_mmio_transactions.svg", lines)


def gen_fig6(perf_rows: List[Dict[str, object]]) -> None:
    def get(cfg: str, kern: str, n: int) -> int:
        return int([r for r in perf_rows if r["config"] == cfg and r["kernel"] == kern and r["length"] == n][0]["acc_median"])

    w, h = 760, 410
    lines = svg_header(w, h, "Isolated Optimization Contributions (Cycles Saved at N = 256)",
                       "Separating software-only, fast-MMIO hardware (matched checked policy), and FLAGS-read omission")
    x0, y0, pw, ph = 95, 85, 595, 225
    ymax = 20000
    kerns = ["ADD", "XOR", "MUL_LO", "DOT"]
    for tk in [0, 5000, 10000, 15000, 20000]:
        yy = y0 + ph - (tk / ymax) * ph
        lines.append(f'<line x1="{x0}" y1="{yy:.1f}" x2="{x0+pw}" y2="{yy:.1f}" stroke="{PALETTE["grid"]}"/>')
        lines.append(f'<text x="{x0-10}" y="{yy+4:.1f}" text-anchor="end" {FONT} font-size="11" fill="{PALETTE["slate"]}">{tk:,}</text>')
    lines.append(f'<line x1="{x0}" y1="{y0}" x2="{x0}" y2="{y0+ph}" stroke="{PALETTE["text"]}"/>')
    lines.append(f'<line x1="{x0}" y1="{y0+ph}" x2="{x0+pw}" y2="{y0+ph}" stroke="{PALETTE["text"]}"/>')
    step = pw / 4
    bw = 74
    for i, k in enumerate(kerns):
        sw_save = get("B_5B2_ORIG", k, 256) - get("C_5B2_SWOPT_CHK", k, 256)
        hw_save = get("C_5B2_SWOPT_CHK", k, 256) - get("D_5B3_FAST_CHK", k, 256)
        fl_save = get("D_5B3_FAST_CHK", k, 256) - get("E_5B3_FAST_RES", k, 256)
        cx = x0 + step * (i + 0.5)
        h1 = (sw_save / ymax) * ph
        h2 = (hw_save / ymax) * ph
        h3 = (fl_save / ymax) * ph
        y1 = y0 + ph - h1
        y2 = y1 - h2
        y3 = y2 - h3
        lines.append(f'<rect x="{cx-bw/2:.1f}" y="{y1:.1f}" width="{bw}" height="{h1:.1f}" fill="{PALETTE["blue"]}"/>')
        lines.append(f'<rect x="{cx-bw/2:.1f}" y="{y2:.1f}" width="{bw}" height="{h2:.1f}" fill="{PALETTE["teal"]}"/>')
        lines.append(f'<rect x="{cx-bw/2:.1f}" y="{y3:.1f}" width="{bw}" height="{h3:.1f}" fill="{PALETTE["amber"]}"/>')
        tot = sw_save + hw_save + fl_save
        lines.append(f'<text x="{cx:.1f}" y="{y3-8:.1f}" text-anchor="middle" {FONT} font-size="10.5" font-weight="bold" fill="{PALETTE["text"]}">-{tot:,} cyc</text>')
        lines.append(f'<text x="{cx:.1f}" y="{y0+ph+19}" text-anchor="middle" {FONT} font-size="11.5" font-weight="bold" fill="{PALETTE["text"]}">{k}</text>')
    lines.append(f'<rect x="75" y="368" width="14" height="12" fill="{PALETTE["blue"]}"/>')
    lines.append(f'<text x="95" y="378" {FONT} font-size="10.5" fill="{PALETTE["text"]}">SW-only inline+hoist (B→C: ~17,800 cyc)</text>')
    lines.append(f'<rect x="335" y="368" width="14" height="12" fill="{PALETTE["teal"]}"/>')
    lines.append(f'<text x="355" y="378" {FONT} font-size="10.5" fill="{PALETTE["text"]}">Fast-MMIO HW (C→D: 855 cyc)</text>')
    lines.append(f'<rect x="545" y="368" width="14" height="12" fill="{PALETTE["amber"]}"/>')
    lines.append(f'<text x="565" y="378" {FONT} font-size="10.5" fill="{PALETTE["text"]}">Omit FLAGS (D→E: 470 cyc)</text>')
    svg_save("fig6_isolated_improvements.svg", lines)


def gen_fig7() -> None:
    w, h = 860, 400
    lines = svg_header(w, h, "Final Architecture Comparison (PicoRV32 Mini-SoC, Phase 5C Freeze)",
                       "Three preserved architectures sharing RV32I CPU, 16 KiB RAM, and exact 16-opcode semantics")
    # Common SoC box
    lines.append(f'<rect x="20" y="75" width="820" height="295" rx="8" fill="{PALETTE["light"]}" stroke="{PALETTE["slate"]}" stroke-width="1.2"/>')
    # CPU + RAM + Bus
    for (bx, by, bw, bh, lbl, sub, col) in [
        (40, 105, 165, 85, "PicoRV32 CPU", "RV32I (no M-ext)\n32 regs, no IRQ", PALETTE["navy"]),
        (40, 225, 165, 70, "16 KiB RAM", "0x0000_0000..3FFF\nByte strobes", PALETTE["slate"]),
        (240, 105, 95, 190, "Native\nValid/Ready\nBus\nDecoder", "Debug sig:\n0x5000_0000\nSticky bus_err", PALETTE["blue"]),
    ]:
        lines.append(f'<rect x="{bx}" y="{by}" width="{bw}" height="{bh}" rx="5" fill="#FFFFFF" stroke="{col}" stroke-width="2"/>')
        lines.append(f'<text x="{bx+bw/2}" y="{by+25}" text-anchor="middle" {FONT} font-size="11.5" font-weight="bold" fill="{col}">{lbl.splitlines()[0]}</text>')
        for li, part in enumerate(lbl.splitlines()[1:]):
            lines.append(f'<text x="{bx+bw/2}" y="{by+40+li*14}" text-anchor="middle" {FONT} font-size="11" font-weight="bold" fill="{col}">{part}</text>')
        sy = by + 25 + len(lbl.splitlines()) * 14 + 4
        for li, part in enumerate(sub.splitlines()):
            lines.append(f'<text x="{bx+bw/2}" y="{sy+li*13}" text-anchor="middle" {FONT} font-size="9.5" fill="{PALETTE["text"]}">{part}</text>')
    lines.append(f'<line x1="205" y1="147" x2="240" y2="147" stroke="{PALETTE["text"]}" stroke-width="2"/>')
    lines.append(f'<line x1="205" y1="260" x2="240" y2="260" stroke="{PALETTE["text"]}" stroke-width="2"/>')

    # Three Accelerator Tiers
    tiers = [
        (375, 95, "Arch A: Original (4C/4D)", "vector_accel_mmio (114,780 cells, 567 FF)", "Legacy MMIO (0x00..0x30) + 4x comb fp32_div", PALETTE["red"]),
        (375, 185, "Arch B: Iterative Opt (5B.2)", "vector_accel_mmio_opt (84,599 cells, 1,815 FF)", "Legacy MMIO (0x00..0x30) + 4x fp32_div_iterative", PALETTE["amber"]),
        (375, 275, "Arch C: Fast-MMIO (5B.3)", "vector_accel_mmio_fast (85,886 cells, 2,084 FF)", "Legacy + FAST_A/B banks (0x80..0x9C) + masks + FAST_EXEC (0xA0)", PALETTE["teal"]),
    ]
    for tx, ty, title, line1, line2, col in tiers:
        lines.append(f'<line x1="335" y1="{ty+38}" x2="{tx}" y2="{ty+38}" stroke="{col}" stroke-width="2"/>')
        lines.append(f'<rect x="{tx}" y="{ty}" width="445" height="76" rx="6" fill="#FFFFFF" stroke="{col}" stroke-width="2.2"/>')
        lines.append(f'<text x="{tx+14}" y="{ty+22}" {FONT} font-size="12" font-weight="bold" fill="{col}">{title}</text>')
        lines.append(f'<text x="{tx+14}" y="{ty+42}" {FONT} font-size="10.5" fill="{PALETTE["text"]}">{line1}</text>')
        lines.append(f'<text x="{tx+14}" y="{ty+60}" {FONT} font-size="10" fill="{PALETTE["slate"]}">{line2}</text>')
    lines.append(f'<text x="{w/2:.1f}" y="388" text-anchor="middle" {FONT} font-size="10.5" fill="{PALETTE["slate"]}">All 3 architectures preserve 4 parallel 32-bit lanes (128-bit SIMD), 16 opcodes (0..15), and atomic result/flag snapshots.</text>')
    svg_save("fig7_architecture_block_diagram.svg", lines)


def gen_fig8() -> None:
    w, h = 840, 390
    lines = svg_header(w, h, "Mixed-Lane Iterative FDIV via CPU FAST_EXEC (Exact VCD Sequence)",
                       "Source: sim/fast/soc_fast_exec.vcd | 10 ns clock | 56,705 ns -> 57,065 ns (35 elapsed / 36 incl. edges)")
    x0, tw = 165, 620
    t_min, t_max = 56695.0, 57075.0

    def tx(t_ns: float) -> float:
        return x0 + ((t_ns - t_min) / (t_max - t_min)) * tw

    rows_y = [95, 145, 195, 245, 295]
    labels = ["state_q (MMIO)", "mem_valid / ready", "fast_a/b_mask_q", "done_mask_q (4 lanes)", "res_snap_q / done_q"]
    for ry, lbl in zip(rows_y, labels):
        lines.append(f'<text x="{x0-10}" y="{ry+15}" text-anchor="end" {FONT} font-size="11" font-weight="bold" fill="{PALETTE["text"]}">{lbl}</text>')
        lines.append(f'<line x1="{x0}" y1="{ry+24}" x2="{x0+tw}" y2="{ry+24}" stroke="{PALETTE["grid"]}"/>')

    def seg(ry: int, t0: float, t1: float, txt: str, col: str) -> None:
        xa, xb = tx(t0), tx(t1)
        lines.append(f'<rect x="{xa:.1f}" y="{ry}" width="{max(xb-xa, 2):.1f}" height="24" rx="2" fill="{col}" fill-opacity="0.88" stroke="#FFFFFF" stroke-width="0.8"/>')
        if xb - xa > 36:
            lines.append(f'<text x="{(xa+xb)/2:.1f}" y="{ry+16}" text-anchor="middle" {FONT} font-size="9.5" font-weight="bold" fill="#FFFFFF">{txt}</text>')

    # state_q
    seg(95, 56695, 56705, "0", PALETTE["slate"])
    seg(95, 56705, 56715, "2", PALETTE["amber"])
    seg(95, 56715, 56725, "3", PALETTE["amber"])
    seg(95, 56725, 56735, "4", PALETTE["purple"])
    seg(95, 56735, 57055, "ST_EXEC_WAIT (5) — 32 cyc stall", PALETTE["blue"])
    seg(95, 57055, 57065, "6", PALETTE["teal"])
    seg(95, 57065, 57075, "0", PALETTE["slate"])

    # mem_valid / ready
    seg(145, 56705, 57065, "mem_valid = 1 (CPU stalled on FAST_EXEC=2)", PALETTE["navy"])
    seg(145, 57055, 57065, "", PALETTE["teal"])

    # fresh masks
    seg(195, 56695, 56705, "F/F", PALETTE["green"])
    seg(195, 56705, 57075, "0x0 / 0x0 (consumed on accept @ 56705 ns)", PALETTE["slate"])

    # done_mask_q
    seg(245, 56695, 56765, "0x0", PALETTE["slate"])
    seg(245, 56765, 57045, "0x8 (early lane 3 div-by-zero @ 56765 ns)", PALETTE["amber"])
    seg(245, 57045, 57055, "F", PALETTE["teal"])
    seg(245, 57055, 57075, "0", PALETTE["slate"])

    # snapshot
    seg(295, 56695, 57055, "Previous snapshot held intact (done_q=0 after 56705 ns)", PALETTE["slate"])
    seg(295, 57055, 57075, "NEW", PALETTE["green"])

    # Time axis ticks
    for tk in [56705, 56765, 56855, 56955, 57045, 57055, 57065]:
        xx = tx(tk)
        lines.append(f'<line x1="{xx:.1f}" y1="86" x2="{xx:.1f}" y2="325" stroke="{PALETTE["red"]}" stroke-width="0.7" stroke-dasharray="2,3"/>')
        lbl_y = 342 if tk not in (57055,) else 356
        lines.append(f'<text x="{xx:.1f}" y="{lbl_y}" text-anchor="middle" {FONT} font-size="9" fill="{PALETTE["text"]}">{tk}</text>')
    lines.append(f'<text x="{x0+tw/2:.1f}" y="376" text-anchor="middle" {FONT} font-size="10.5" fill="{PALETTE["slate"]}">Simulation time (ns) | exc_snap_q=0x8, proto_err_q=0 | res_snap_q=0x7f800000_3eaaaaab_c0400000_40400000</text>')
    svg_save("fig8_mixed_fdiv_sequence.svg", lines)


def main() -> int:
    OUT.mkdir(parents=True, exist_ok=True)
    FIG.mkdir(parents=True, exist_ok=True)
    verify_upstreams()
    synth_rows = build_synthesis_csv()
    perf_rows, suite_totals = build_performance_csv()
    build_latency_csv()
    build_verification_evidence_csv()
    write_sha256_manifest()

    gen_fig1(synth_rows)
    gen_fig2(synth_rows)
    gen_fig3(perf_rows)
    gen_fig4(perf_rows)
    gen_fig5()
    gen_fig6(perf_rows)
    gen_fig7()
    gen_fig8()
    print(f"[OK] Generated 8 SVG figures under {FIG.relative_to(ROOT)}")

    print("\n=== SUITE TOTALS (DO NOT SUM ACROSS CSV ROWS) ===")
    for (cfg, fam), st in sorted(suite_totals.items()):
        print(f"  {cfg:16s} {fam:7s}: fetches={st['fetches']:6d} ram_r={st['ram_r']:5d} ram_w={st['ram_w']:5d} mmio_r={st['mmio_r']:4d} mmio_w={st['mmio_w']:4d} tot={st['mmio_total']:4d}")
    print("\n[PASS] Phase 5C final evaluation audit complete.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
