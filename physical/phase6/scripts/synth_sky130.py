#!/usr/bin/env python3
"""Phase 6B: Reproducible SKY130 HD technology-mapped Yosys synthesis runner.

Runs ONE module at a time (memory-safe for 2.8 GiB WSL RAM) with explicit
per-module timeout, using the genuine SkyWater 130nm HD Liberty library:
  physical/phase6/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib

Never modifies frozen RTL. Never substitutes toy cells.lib.
"""

from __future__ import annotations

import csv
import hashlib
import re
import subprocess
import sys
import time
from pathlib import Path
from typing import Dict, List, Tuple

ROOT = Path(__file__).resolve().parent.parent.parent.parent
P6 = ROOT / "physical" / "phase6"
NETLIST_DIR = P6 / "netlists"
LOG_DIR = ROOT / "reports" / "physical" / "phase6" / "logs"
OUT_CSV = ROOT / "reports" / "physical" / "phase6" / "technology_mapped_synthesis.csv"
LIB_PATH = P6 / "pdk" / "sky130_fd_sc_hd__tt_025C_1v80.lib"

# Priority-ordered target list (frozen RTL paths unmodified!)
TARGETS: List[Tuple[str, str, List[str], int]] = [
    # (priority, top_module, source_files, timeout_s)
    ("P0_val", "counter4", ["physical/phase6/validation/counter4.v"], 120),
    ("P1", "fp32_div_iterative", ["rtl/fp32_div_iterative.v"], 300),
    ("P1", "fp32_div", ["rtl/fp32_div.v"], 420),
    ("P2", "fp32_to_int32", ["rtl/fp32_to_int32.v"], 180),
    ("P2", "fp32_add_sub", ["rtl/fp32_add_sub.v"], 240),
    ("P2", "fp32_mul", ["rtl/fp32_mul.v"], 300),
    ("P2", "integer_alu", ["rtl/integer_alu.v"], 360),
    ("P3", "unified_alu_opt", [
        "rtl/integer_alu.v", "rtl/fp32_add_sub.v", "rtl/fp32_mul.v",
        "rtl/fp32_to_int32.v", "rtl/fp32_div_iterative.v",
        "rtl/optimized/unified_alu_opt.v",
    ], 480),
    ("P3", "unified_alu", [
        "rtl/integer_alu.v", "rtl/fp32_add_sub.v", "rtl/fp32_mul.v",
        "rtl/fp32_div.v", "rtl/fp32_to_int32.v",
        "rtl/unified_alu.v",
    ], 600),
    ("P4", "vector_unified_alu_opt", [
        "rtl/integer_alu.v", "rtl/fp32_add_sub.v", "rtl/fp32_mul.v",
        "rtl/fp32_to_int32.v", "rtl/fp32_div_iterative.v",
        "rtl/optimized/unified_alu_opt.v",
        "rtl/optimized/vector_unified_alu_opt.v",
    ], 600),
    ("P4", "vector_accel_mmio_fast", [
        "rtl/integer_alu.v", "rtl/fp32_add_sub.v", "rtl/fp32_mul.v",
        "rtl/fp32_to_int32.v", "rtl/fp32_div_iterative.v",
        "rtl/optimized/unified_alu_opt.v",
        "rtl/optimized/vector_unified_alu_opt.v",
        "rtl/optimized/vector_accel_mmio_fast.v",
    ], 600),
]

# ABC target delay constraint (10000 ps = 10 ns) for reproducible timing-aware mapping
ABC_DELAY_PS = 10000


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def parse_stat_liberty(stat_text: str, top: str) -> Dict[str, object]:
    m_cells = re.search(r"=== " + re.escape(top) + r" ===.*?Number of cells:\s*(\d+)", stat_text, re.S)
    if not m_cells:
        return {"total_cells": -1, "comb_cells": -1, "seq_cells": -1, "latches": -1,
                "unmapped_cells": -1, "area_um2": -1.0, "seq_area_pct": -1.0, "abc_ok": False}

    block = stat_text.split(f"=== {top} ===", 1)[1]
    if "===" in block:
        block = block.split("===", 1)[0]

    total = 0
    comb = 0
    seq = 0
    latch = 0
    unmapped = 0
    for ln in block.splitlines():
        mc = re.match(r"^\s{5}(\S+)\s+(\d+)\s*$", ln)
        if not mc:
            continue
        cname, cnt = mc.group(1), int(mc.group(2))
        total += cnt
        if cname.startswith("sky130_fd_sc_hd__df"):
            seq += cnt
        elif cname.startswith("sky130_fd_sc_hd__dl"):
            latch += cnt
        elif cname.startswith("sky130_fd_sc_hd__"):
            comb += cnt
        else:
            unmapped += cnt

    # Note: stat reports area for top module when flattened!
    m_area = re.search(r"Chip area for module '\\" + re.escape(top) + r"':\s*([\d.]+)", stat_text)
    if not m_area:
        m_area = re.search(r"Chip area for top module '\\" + re.escape(top) + r"':\s*([\d.]+)", stat_text)
    m_seq_pct = re.search(r"of which used for sequential elements:\s*([\d.]+)", stat_text)

    return {
        "total_cells": total,
        "comb_cells": comb,
        "seq_cells": seq,
        "latches": latch,
        "unmapped_cells": unmapped,
        "area_um2": float(m_area.group(1)) if m_area else -1.0,
        "seq_area_um2": float(m_seq_pct.group(1)) if m_seq_pct else 0.0,
    }


def run_one(priority: str, top: str, srcs: List[str], timeout_s: int, lib_hash: str) -> Dict[str, object]:
    stat_file = LOG_DIR / f"{top}.sky130.stat.txt"
    log_file = LOG_DIR / f"{top}.sky130.yosys.log"
    netlist_file = NETLIST_DIR / f"{top}.sky130.mapped.v"
    ys_file = P6 / "scripts" / f"{top}.ys"

    # Flatten BEFORE dfflibmap/abc so Yosys computes true whole-module mapped area
    # and eliminates cross-boundary unmapped residuals (never done for mini_soc_top_fast!).
    ys_script = "\n".join([
        f"read_liberty -lib {LIB_PATH.relative_to(ROOT)}",
        f"read_verilog {' '.join(srcs)}",
        f"hierarchy -check -top {top}",
        "proc; opt; check -assert",
        "fsm; opt",
        "memory; opt",
        "flatten; opt",
        "techmap; opt",
        f"dfflibmap -liberty {LIB_PATH.relative_to(ROOT)}",
        f"abc -D {ABC_DELAY_PS} -liberty {LIB_PATH.relative_to(ROOT)}",
        "clean -purge",
        "check -assert",
        f"tee -o {stat_file.relative_to(ROOT)} stat -liberty {LIB_PATH.relative_to(ROOT)}",
        f"write_verilog -noattr -noexpr -nohex {netlist_file.relative_to(ROOT)}",
    ]) + "\n"
    ys_file.write_text(ys_script, encoding="ascii")

    t0 = time.monotonic()
    rc = -1
    status = "FAIL"
    note = ""
    try:
        proc = subprocess.run(
            ["yosys", "-l", str(log_file), "-s", str(ys_file)],
            cwd=ROOT, timeout=timeout_s, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True,
        )
        rc = proc.returncode
        if rc == 0:
            status = "PASS"
        elif rc == -9 or rc == 137:
            status = "FAIL_OOM"
            note = "Killed by OS/OOM"
        else:
            status = "FAIL"
            note = (proc.stderr or "").strip().splitlines()[-1][:120] if proc.stderr else f"rc={rc}"
    except subprocess.TimeoutExpired:
        status = "FAIL_TIMEOUT"
        note = f"Timed out after {timeout_s}s"
    wall_s = time.monotonic() - t0

    log_txt = log_file.read_text(encoding="utf-8", errors="replace") if log_file.exists() else ""
    stat_txt = stat_file.read_text(encoding="utf-8", errors="replace") if stat_file.exists() else ""

    m_end = re.findall(r"CPU:\s*user\s*([\d.]+)s\s*system\s*([\d.]+)s,\s*MEM:\s*([\d.]+)\s*MB peak", log_txt)
    cpu_s = f"{float(m_end[-1][0]) + float(m_end[-1][1]):.2f}" if m_end else "N/A"
    peak_mb = f"{float(m_end[-1][2]):.2f}" if m_end else "N/A"
    warns = len(re.findall(r"(?i)^Warning:", log_txt, re.M))
    probs = re.findall(r"Found and reported (\d+) problems\.", log_txt)
    prob_sum = sum(int(x) for x in probs) if probs else -1

    parsed = parse_stat_liberty(stat_txt, top) if status == "PASS" and stat_txt else {}
    if status == "PASS":
        if parsed.get("unmapped_cells", 1) != 0:
            note = f"unmapped={parsed.get('unmapped_cells')}"
        if parsed.get("latches", 1) != 0:
            note = (note + " " if note else "") + f"latches={parsed.get('latches')}"

    row = {
        "priority": priority,
        "module": top,
        "status": status,
        "exit_code": rc,
        "pdk": "sky130A (sky130_fd_sc_hd)",
        "corner": "tt_025C_1v80",
        "vdd_v": "1.80",
        "temp_c": "25",
        "abc_delay_target_ps": ABC_DELAY_PS,
        "lib_sha256_prefix": lib_hash[:16],
        "total_std_cells": parsed.get("total_cells", "N/A"),
        "comb_cells": parsed.get("comb_cells", "N/A"),
        "seq_cells": parsed.get("seq_cells", "N/A"),
        "latches": parsed.get("latches", "N/A"),
        "unmapped_cells": parsed.get("unmapped_cells", "N/A"),
        "mapped_area_um2": f"{parsed['area_um2']:.3f}" if "area_um2" in parsed and parsed["area_um2"] >= 0 else "N/A",
        "seq_area_um2": f"{parsed['seq_area_um2']:.3f}" if "seq_area_um2" in parsed else "N/A",
        "check_problems": prob_sum if prob_sum >= 0 else "N/A",
        "yosys_warnings": warns,
        "wall_s": f"{wall_s:.2f}",
        "yosys_cpu_s": cpu_s,
        "peak_mem_mb": peak_mb,
        "stat_log": str(stat_file.relative_to(ROOT)) if stat_file.exists() else "N/A",
        "yosys_log": str(log_file.relative_to(ROOT)) if log_file.exists() else "N/A",
        "netlist": str(netlist_file.relative_to(ROOT)) if netlist_file.exists() else "N/A",
        "notes": note,
    }
    print(f"[{status:12s}] {priority:6s} {top:24s} cells={str(row['total_std_cells']):>7s} area={str(row['mapped_area_um2']):>12s} um2  seq={str(row['seq_cells']):>5s}  unmap={str(row['unmapped_cells']):>3s}  mem={str(row['peak_mem_mb']):>7s} MB  t={row['wall_s']}s  {note}")
    return row


def main() -> int:
    if not LIB_PATH.exists() or LIB_PATH.stat().st_size < 1_000_000:
        print(f"[FAIL] Missing or invalid Liberty file: {LIB_PATH}", file=sys.stderr)
        return 1
    NETLIST_DIR.mkdir(parents=True, exist_ok=True)
    LOG_DIR.mkdir(parents=True, exist_ok=True)
    OUT_CSV.parent.mkdir(parents=True, exist_ok=True)

    lib_hash = sha256_file(LIB_PATH)
    print(f"Using SKY130 Liberty: {LIB_PATH.relative_to(ROOT)} ({LIB_PATH.stat().st_size:,} bytes, sha256={lib_hash[:16]}...)")

    only = set(sys.argv[1:])
    rows = []
    for prio, top, srcs, tmo in TARGETS:
        if only and top not in only:
            continue
        rows.append(run_one(prio, top, srcs, tmo, lib_hash))

    fields = list(rows[0].keys())
    with OUT_CSV.open("w", newline="", encoding="ascii") as f:
        w = csv.DictWriter(f, fieldnames=fields)
        w.writeheader()
        w.writerows(rows)
    print(f"\nWrote {len(rows)} rows -> {OUT_CSV.relative_to(ROOT)}")
    return 0 if all(r["status"] == "PASS" for r in rows) else 2


if __name__ == "__main__":
    raise SystemExit(main())
