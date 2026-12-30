#!/usr/bin/env python3
"""Generate pure-SVG Phase 6 SKY130 HD comparison figures from validated CSVs.
Zero external packages required (Python 3 stdlib only).
"""

from __future__ import annotations

import csv
from pathlib import Path
from typing import Dict, List

ROOT = Path(__file__).resolve().parent.parent.parent.parent
SYNTH_CSV = ROOT / "reports" / "physical" / "phase6" / "technology_mapped_synthesis.csv"
GEN_CSV = ROOT / "reports" / "final_evaluation" / "final_synthesis_comparison.csv"
FIG_DIR = ROOT / "reports" / "physical" / "phase6" / "figures"

FONT = 'font-family="DejaVu Sans, Arial, Helvetica, sans-serif"'
PAL = {
    "navy": "#1B365D", "blue": "#2E6DA4", "teal": "#2A9D8F",
    "amber": "#E09F3E", "red": "#C44536", "slate": "#5C6B73",
    "grid": "#DCE1E7", "text": "#1F2933", "purple": "#6C5B7B",
}


def header(w: int, h: int, title: str, subtitle: str) -> List[str]:
    return [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">',
        f'<rect width="{w}" height="{h}" fill="#FFFFFF"/>',
        f'<text x="{w/2:.1f}" y="28" text-anchor="middle" {FONT} font-size="17" font-weight="bold" fill="{PAL["text"]}">{title}</text>',
        f'<text x="{w/2:.1f}" y="48" text-anchor="middle" {FONT} font-size="11" fill="{PAL["slate"]}">{subtitle}</text>',
    ]


def save(name: str, lines: List[str]) -> None:
    lines.append("</svg>")
    (FIG_DIR / name).write_text("\n".join(lines) + "\n", encoding="utf-8")


def fig1_arch_area(by: Dict[str, Dict[str, str]]) -> None:
    items = [
        ("Arch A: Original\nvector_accel_mmio", by["vector_accel_mmio"], PAL["red"]),
        ("Arch B: Iterative Opt\nvector_accel_mmio_opt", by["vector_accel_mmio_opt"], PAL["teal"]),
        ("Arch C: Fast-MMIO\nvector_accel_mmio_fast", by["vector_accel_mmio_fast"], PAL["blue"]),
    ]
    w, h = 760, 410
    lines = header(w, h, "SKY130 HD Mapped Standard-Cell Area — Arch A vs B vs C",
                   "sky130_fd_sc_hd__tt_025C_1v80 (1.80 V, 25 C) | Yosys 0.33 + ABC (+strash;dretime;map) | Pre-PnR cell area")
    x0, y0, pw, ph, ymax = 100, 82, 590, 235, 750000.0
    for tk in [0, 150000, 300000, 450000, 600000, 750000]:
        y = y0 + ph - (tk / ymax) * ph
        lines.append(f'<line x1="{x0}" y1="{y:.1f}" x2="{x0+pw}" y2="{y:.1f}" stroke="{PAL["grid"]}"/>')
        lines.append(f'<text x="{x0-10}" y="{y+4:.1f}" text-anchor="end" {FONT} font-size="10.5" fill="{PAL["slate"]}">{tk/1000:.0f}k µm²</text>')
    lines.append(f'<line x1="{x0}" y1="{y0}" x2="{x0}" y2="{y0+ph}" stroke="{PAL["text"]}"/>')
    lines.append(f'<line x1="{x0}" y1="{y0+ph}" x2="{x0+pw}" y2="{y0+ph}" stroke="{PAL["text"]}"/>')
    base_a = float(by["vector_accel_mmio"]["mapped_area_um2"])
    step, bw = pw / 3, 112
    for i, (lbl, r, col) in enumerate(items):
        area = float(r["mapped_area_um2"])
        cells = int(r["total_std_cells"])
        ffs = int(r["seq_cells"])
        cx = x0 + step * (i + 0.5)
        bh = (area / ymax) * ph
        byy = y0 + ph - bh
        lines.append(f'<rect x="{cx-bw/2:.1f}" y="{byy:.1f}" width="{bw}" height="{bh:.1f}" fill="{col}"/>')
        pct = "" if i == 0 else f" ({100*(area-base_a)/base_a:+.2f}%)"
        lines.append(f'<text x="{cx:.1f}" y="{byy-19:.1f}" text-anchor="middle" {FONT} font-size="11" font-weight="bold" fill="{PAL["text"]}">{area/1000:.1f}k µm²{pct}</text>')
        lines.append(f'<text x="{cx:.1f}" y="{byy-5:.1f}" text-anchor="middle" {FONT} font-size="9.5" fill="{PAL["slate"]}">{cells:,} cells | {ffs:,} FF</text>')
        for li, part in enumerate(lbl.split("\n")):
            lines.append(f'<text x="{cx:.1f}" y="{y0+ph+19+li*14}" text-anchor="middle" {FONT} font-size="10.5" fill="{PAL["text"]}">{part}</text>')
    lines.append(f'<text x="{w/2:.1f}" y="390" text-anchor="middle" {FONT} font-size="10" fill="{PAL["slate"]}">Note: Standard-cell area only (excludes wire routing, fillers, tapcells, PDN, SRAM macro, and I/O pads). 0 unmapped cells, 0 latches.</text>')
    save("fig1_sky130_area_comparison.svg", lines)


def fig2_divider(by: Dict[str, Dict[str, str]]) -> None:
    d_c, d_i = by["fp32_div"], by["fp32_div_iterative"]
    w, h = 760, 390
    lines = header(w, h, "SKY130 HD FP32 Divider Comparison: Combinational vs Iterative",
                   "Same tt_025C_1v80 Liberty &amp; identical ABC (+strash;dretime;map) | Pre-layout mapped cell metrics")
    panels = [
        ("Mapped Standard-Cell Area (µm²)", 95, 75000.0, [
            ("fp32_div\n(comb)", float(d_c["mapped_area_um2"]), PAL["red"]),
            ("fp32_div_iter\n(197 FFs)", float(d_i["mapped_area_um2"]), PAL["teal"]),
        ], f"{100*(float(d_i['mapped_area_um2'])-float(d_c['mapped_area_um2']))/float(d_c['mapped_area_um2']):.2f}%", "µm²"),
        ("Mapped Standard-Cell Count", 445, 16000.0, [
            ("fp32_div\n(comb)", float(d_c["total_std_cells"]), PAL["red"]),
            ("fp32_div_iter\n(197 FFs)", float(d_i["total_std_cells"]), PAL["teal"]),
        ], f"{100*(int(d_i['total_std_cells'])-int(d_c['total_std_cells']))/int(d_c['total_std_cells']):.2f}%", "cells"),
    ]
    pw, ph, y0 = 250, 215, 92
    for ptitle, x0, ymax, bars, pct, unit in panels:
        lines.append(f'<text x="{x0+pw/2:.1f}" y="{y0-12}" text-anchor="middle" {FONT} font-size="12.5" font-weight="bold" fill="{PAL["text"]}">{ptitle}</text>')
        for k in range(5):
            tv = ymax * k / 4
            yy = y0 + ph - (tv / ymax) * ph
            lines.append(f'<line x1="{x0}" y1="{yy:.1f}" x2="{x0+pw}" y2="{yy:.1f}" stroke="{PAL["grid"]}"/>')
            lines.append(f'<text x="{x0-8}" y="{yy+4:.1f}" text-anchor="end" {FONT} font-size="9.5" fill="{PAL["slate"]}">{tv:,.0f}</text>')
        lines.append(f'<line x1="{x0}" y1="{y0}" x2="{x0}" y2="{y0+ph}" stroke="{PAL["text"]}"/>')
        lines.append(f'<line x1="{x0}" y1="{y0+ph}" x2="{x0+pw}" y2="{y0+ph}" stroke="{PAL["text"]}"/>')
        for i, (lbl, val, col) in enumerate(bars):
            cx = x0 + (i + 0.5) * pw / 2
            bh = (val / ymax) * ph
            byy = y0 + ph - bh
            lines.append(f'<rect x="{cx-36:.1f}" y="{byy:.1f}" width="72" height="{bh:.1f}" fill="{col}"/>')
            txt = f"{val:,.0f}" + (f" ({pct})" if i == 1 else "")
            lines.append(f'<text x="{cx:.1f}" y="{byy-7:.1f}" text-anchor="middle" {FONT} font-size="10.5" font-weight="bold" fill="{PAL["text"]}">{txt}</text>')
            for li, part in enumerate(lbl.split("\n")):
                lines.append(f'<text x="{cx:.1f}" y="{y0+ph+17+li*13}" text-anchor="middle" {FONT} font-size="10" fill="{PAL["text"]}">{part}</text>')
    lines.append(f'<text x="{w/2:.1f}" y="368" text-anchor="middle" {FONT} font-size="10" fill="{PAL["slate"]}">Trade-off: iterative divider saves 50,510.9 µm²/lane (-74.48%) while finite FDIV requires 29 elapsed cycles (special: 1 cycle).</text>')
    save("fig2_sky130_divider_area.svg", lines)


def fig3_modules(by: Dict[str, Dict[str, str]]) -> None:
    order = [
        ("fp32_to_int32", PAL["purple"]),
        ("fp32_add_sub", PAL["amber"]),
        ("fp32_div_iterative", PAL["teal"]),
        ("fp32_mul", PAL["blue"]),
        ("fp32_div", PAL["red"]),
        ("integer_alu", PAL["navy"]),
        ("unified_alu_opt", PAL["teal"]),
        ("unified_alu", PAL["red"]),
    ]
    w, h = 800, 420
    lines = header(w, h, "SKY130 HD Mapped Standard-Cell Area by Arithmetic Module",
                   "Uniform Yosys 0.33 + ABC (+strash;dretime;map) | tt_025C_1v80 | Pre-layout cell area (µm²)")
    x0, y0, pw, ph, ymax = 165, 76, 560, 285, 180000.0
    for tk in [0, 45000, 90000, 135000, 180000]:
        xx = x0 + (tk / ymax) * pw
        lines.append(f'<line x1="{xx:.1f}" y1="{y0}" x2="{xx:.1f}" y2="{y0+ph}" stroke="{PAL["grid"]}"/>')
        lines.append(f'<text x="{xx:.1f}" y="{y0+ph+16}" text-anchor="middle" {FONT} font-size="10" fill="{PAL["slate"]}">{tk/1000:.0f}k µm²</text>')
    lines.append(f'<line x1="{x0}" y1="{y0}" x2="{x0}" y2="{y0+ph}" stroke="{PAL["text"]}"/>')
    lines.append(f'<line x1="{x0}" y1="{y0+ph}" x2="{x0+pw}" y2="{y0+ph}" stroke="{PAL["text"]}"/>')
    step = ph / len(order)
    for i, (m, col) in enumerate(order):
        area = float(by[m]["mapped_area_um2"])
        cells = int(by[m]["total_std_cells"])
        cy = y0 + i * step + step * 0.5
        bh = step * 0.62
        bw = (area / ymax) * pw
        lines.append(f'<text x="{x0-10}" y="{cy+4:.1f}" text-anchor="end" {FONT} font-size="11" font-weight="bold" fill="{PAL["text"]}">{m}</text>')
        lines.append(f'<rect x="{x0}" y="{cy-bh/2:.1f}" width="{bw:.1f}" height="{bh:.1f}" fill="{col}"/>')
        lines.append(f'<text x="{x0+bw+6:.1f}" y="{cy+4:.1f}" {FONT} font-size="10" fill="{PAL["text"]}">{area:,.1f} µm² ({cells:,} cells)</text>')
    lines.append(f'<text x="{w/2:.1f}" y="402" text-anchor="middle" {FONT} font-size="10" fill="{PAL["slate"]}">Note: unified_alu_opt saves 35,591.6 µm² (-22.34%) vs unified_alu; fp32_mul + integer_alu dominate remaining lane area.</text>')
    save("fig3_sky130_module_breakdown.svg", lines)


def fig4_generic_vs_sky130(by_sky: Dict[str, Dict[str, str]], by_gen: Dict[str, Dict[str, str]]) -> None:
    mods = ["fp32_div_iterative", "fp32_div", "unified_alu_opt", "unified_alu", "vector_accel_mmio_opt", "vector_accel_mmio_fast", "vector_accel_mmio"]
    w, h = 840, 410
    lines = header(w, h, "Generic Yosys Cells vs SKY130 HD Mapped Standard Cells",
                   "Demonstrates why generic cell counts (Phase 5C) are distinct from real technology-mapped cell counts")
    x0, y0, pw, ph, ymax = 85, 80, 710, 235, 130000.0
    for tk in [0, 25000, 50000, 75000, 100000, 125000]:
        yy = y0 + ph - (tk / ymax) * ph
        lines.append(f'<line x1="{x0}" y1="{yy:.1f}" x2="{x0+pw}" y2="{yy:.1f}" stroke="{PAL["grid"]}"/>')
        lines.append(f'<text x="{x0-8}" y="{yy+4:.1f}" text-anchor="end" {FONT} font-size="10" fill="{PAL["slate"]}">{tk:,}</text>')
    lines.append(f'<line x1="{x0}" y1="{y0}" x2="{x0}" y2="{y0+ph}" stroke="{PAL["text"]}"/>')
    lines.append(f'<line x1="{x0}" y1="{y0+ph}" x2="{x0+pw}" y2="{y0+ph}" stroke="{PAL["text"]}"/>')
    step = pw / len(mods)
    bw = 30
    short_names = {
        "fp32_div_iterative": "div_iter",
        "fp32_div": "fp32_div",
        "unified_alu_opt": "uni_opt",
        "unified_alu": "uni_orig",
        "vector_accel_mmio_opt": "mmio_opt",
        "vector_accel_mmio_fast": "mmio_fast",
        "vector_accel_mmio": "mmio_orig",
    }
    for i, m in enumerate(mods):
        g = int(by_gen[m]["total_cells"])
        s = int(by_sky[m]["total_std_cells"])
        cx = x0 + (i + 0.5) * step
        hg, hs = (g / ymax) * ph, (s / ymax) * ph
        lines.append(f'<rect x="{cx-bw-2:.1f}" y="{y0+ph-hg:.1f}" width="{bw}" height="{hg:.1f}" fill="{PAL["slate"]}"/>')
        lines.append(f'<rect x="{cx+2:.1f}" y="{y0+ph-hs:.1f}" width="{bw}" height="{hs:.1f}" fill="{PAL["blue"]}"/>')
        lines.append(f'<text x="{cx:.1f}" y="{y0+ph+17}" text-anchor="middle" {FONT} font-size="10" font-weight="bold" fill="{PAL["text"]}">{short_names[m]}</text>')
    lines.append(f'<rect x="210" y="362" width="14" height="12" fill="{PAL["slate"]}"/>')
    lines.append(f'<text x="230" y="372" {FONT} font-size="11" fill="{PAL["text"]}">Phase 5C generic Yosys cells</text>')
    lines.append(f'<rect x="445" y="362" width="14" height="12" fill="{PAL["blue"]}"/>')
    lines.append(f'<text x="465" y="372" {FONT} font-size="11" fill="{PAL["text"]}">Phase 6 SKY130 HD mapped cells (tt_025C_1v80)</text>')
    lines.append(f'<text x="{w/2:.1f}" y="394" text-anchor="middle" {FONT} font-size="10" fill="{PAL["slate"]}">SKY130 multi-input cells (AOI/OAI/NAND/NOR) differ in count and area; use µm² from Liberty for area comparisons.</text>')
    save("fig4_generic_vs_sky130_cells.svg", lines)


def main() -> int:
    FIG_DIR.mkdir(parents=True, exist_ok=True)
    by_sky = {r["module"]: r for r in csv.DictReader(SYNTH_CSV.open(encoding="ascii"))}
    by_gen = {r["module"]: r for r in csv.DictReader(GEN_CSV.open(encoding="ascii"))}
    fig1_arch_area(by_sky)
    fig2_divider(by_sky)
    fig3_modules(by_sky)
    fig4_generic_vs_sky130(by_sky, by_gen)
    print(f"[OK] Generated 4 pure-SVG Phase 6 figures under {FIG_DIR.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
