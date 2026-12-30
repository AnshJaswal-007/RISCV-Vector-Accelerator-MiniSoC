#!/usr/bin/env python3
"""Generate 5 accurate pure-SVG architecture diagrams for Phase 8 docs.

Every module name, port name, register offset, FSM state, and bit width is
copied directly from the frozen project RTL:
  - rtl/optimized/mini_soc_top_fast.v
  - rtl/optimized/vector_accel_mmio_fast.v
  - rtl/optimized/vector_unified_alu_opt.v
  - rtl/optimized/unified_alu_opt.v
  - rtl/fp32_div_iterative.v
  - rtl/soc/mini_soc_ram.v
"""

from __future__ import annotations

from pathlib import Path
from typing import List

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "docs" / "diagrams"

FONT = 'font-family="DejaVu Sans, Arial, Helvetica, sans-serif"'
MONO = 'font-family="DejaVu Sans Mono, monospace"'
C = {
    "navy": "#1B365D", "blue": "#2E6DA4", "teal": "#2A9D8F",
    "amber": "#D9822B", "red": "#C44536", "slate": "#5C6B73",
    "purple": "#6C5B7B", "green": "#3A7D44", "bg": "#F6F8FA",
    "text": "#1F2933", "grid": "#D0D7DE", "white": "#FFFFFF",
}


def hdr(w: int, h: int, title: str, sub: str) -> List[str]:
    return [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">',
        '<defs><marker id="arr" markerWidth="8" markerHeight="6" refX="7" refY="3" orient="auto">'
        f'<polygon points="0 0, 8 3, 0 6" fill="{C["navy"]}"/></marker>'
        '<marker id="arrT" markerWidth="8" markerHeight="6" refX="7" refY="3" orient="auto">'
        f'<polygon points="0 0, 8 3, 0 6" fill="{C["teal"]}"/></marker></defs>',
        f'<rect width="{w}" height="{h}" fill="{C["white"]}"/>',
        f'<text x="{w/2:.1f}" y="28" text-anchor="middle" {FONT} font-size="16.5" font-weight="bold" fill="{C["text"]}">{title}</text>',
        f'<text x="{w/2:.1f}" y="47" text-anchor="middle" {FONT} font-size="10.8" fill="{C["slate"]}">{sub}</text>',
    ]


def box(lines: List[str], x: float, y: float, w: float, h: float, title: str, body: List[str], stroke: str, fill: str = "#FFFFFF") -> None:
    lines.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="6" fill="{fill}" stroke="{stroke}" stroke-width="2"/>')
    lines.append(f'<text x="{x+w/2:.1f}" y="{y+20}" text-anchor="middle" {FONT} font-size="11.5" font-weight="bold" fill="{stroke}">{title}</text>')
    for i, ln in enumerate(body):
        lines.append(f'<text x="{x+w/2:.1f}" y="{y+36+i*14}" text-anchor="middle" {MONO} font-size="9.2" fill="{C["text"]}">{ln}</text>')


def arrow(lines: List[str], x1: float, y1: float, x2: float, y2: float, label: str = "", lx: float = 0, ly: float = 0, color: str = "navy", mid: str = "arr") -> None:
    lines.append(f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="{C[color]}" stroke-width="1.8" marker-end="url(#{mid})"/>')
    if label:
        lines.append(f'<text x="{lx}" y="{ly}" text-anchor="middle" {MONO} font-size="8.6" fill="{C["slate"]}">{label}</text>')


def save(name: str, lines: List[str]) -> None:
    lines.append("</svg>")
    (OUT / name).write_text("\n".join(lines) + "\n", encoding="utf-8")


def diag_a_mini_soc() -> None:
    w, h = 920, 440
    L = hdr(w, h, "A. Complete Architecture C Mini-SoC (mini_soc_top_fast)",
            "rtl/optimized/mini_soc_top_fast.v | Single clk, unified active-high synchronous rst (resetn = ~rst for PicoRV32)")
    L.append(f'<rect x="18" y="64" width="884" height="346" rx="8" fill="{C["bg"]}" stroke="{C["grid"]}" stroke-width="1.4"/>')
    L.append(f'<text x="32" y="84" {MONO} font-size="10" font-weight="bold" fill="{C["slate"]}">mini_soc_top_fast (ports: clk, rst -&gt; trap, bus_err, debug_sig[31:0], debug_sig_valid)</text>')

    box(L, 38, 128, 210, 145, "u_cpu : picorv32", [
        "RV32I (32 regs, no M/C/IRQ)",
        "ENABLE_COUNTERS = 1",
        "CATCH_ILLINSN = 1",
        "CATCH_MISALIGN = 1",
        "PROGADDR_RESET = 0x0000_0000",
        "STACKADDR      = 0x0000_4000",
        "resetn = ~rst | trap -> out",
    ], C["navy"])

    box(L, 305, 118, 175, 225, "Bus Decoder (comb)", [
        "Native valid/ready bus",
        "sel_ram:",
        "  0x0000_0000..0x0000_3FFF",
        "  aligned (addr[1:0]==00)",
        "sel_accel (!mem_instr):",
        "  0x4000_0000..0x4000_00FF",
        "sel_dbg (!mem_instr):",
        "  0x5000_0000 (wstrb 0/F)",
        "sel_bus_err:",
        "  complement of above",
        "mem_ready = OR(all 4)",
        "mem_rdata = active mux",
    ], C["blue"])

    arrow(L, 248, 175, 305, 175, "mem_valid,addr", 276, 166)
    arrow(L, 248, 198, 305, 198, "wdata,wstrb,instr", 276, 213)
    arrow(L, 305, 232, 248, 232, "mem_ready,rdata", 276, 247, "teal", "arrT")

    box(L, 550, 96, 330, 68, "u_ram : mini_soc_ram (16 KiB)", [
        "4096 x 32-bit | mem_wstrb[3:0] byte writes",
        "$readmemh init (`ifndef SYNTHESIS only)",
    ], C["slate"])

    box(L, 550, 178, 330, 82, "u_accel : vector_accel_mmio_fast", [
        "Legacy 0x00..0x30 + Fast banks 0x80..0xA0",
        "Wraps vector_unified_alu_opt (4x 32b lanes)",
        "Data-only (instr fetch denied -&gt; bus_err)",
    ], C["teal"])

    box(L, 550, 274, 330, 56, "Debug Signature Reg (0x5000_0000)", [
        "dbg_sig_q[31:0], dbg_ready_q, dbg_valid_q",
    ], C["purple"])

    box(L, 550, 342, 330, 52, "Bus Error Responder (sel_bus_err)", [
        "err_ready_q (1 cyc), rdata=0, sticky bus_err_q",
    ], C["red"])

    arrow(L, 480, 130, 550, 130, "sel_ram", 515, 123)
    arrow(L, 480, 218, 550, 218, "sel_accel", 515, 211)
    arrow(L, 480, 302, 550, 302, "sel_dbg", 515, 295)
    arrow(L, 480, 330, 550, 368, "sel_bus_err", 512, 362)

    L.append(f'<text x="38" y="395" {FONT} font-size="9.8" fill="{C["slate"]}">Note: Unmodified upstream PicoRV32 (YosysHQ, ISC license). No DMA, interrupts, PCPI, or hardware M-extension.</text>')
    save("diag_a_mini_soc.svg", L)


def diag_b_vector_accel() -> None:
    w, h = 920, 445
    L = hdr(w, h, "B. Four-Lane Vector Accelerator (vector_accel_mmio_fast + vector_unified_alu_opt)",
            "128-bit SIMD | 4 parallel unified_alu_opt lanes (1 fp32_div_iterative per lane; 0 legacy fp32_div)")

    box(L, 28, 78, 225, 175, "Fast &amp; Legacy MMIO Regs", [
        "Legacy 0x00..0x0C: staging_q",
        "Legacy 0x10: opcode_q[3:0]",
        "Legacy 0x14: CMD (1/2/4/8)",
        "Fast 0x80..0x8C: fast_a_q",
        "Fast 0x90..0x9C: fast_b_q",
        "Masks: fast_a/b_mask_q[3:0]",
        "Fast 0xA0: FAST_EXEC -&gt; fast_op_q",
        "0x18: STATUS {proto_err_q,done_q}",
    ], C["blue"])

    box(L, 28, 275, 225, 128, "MMIO FSM (state_q[2:0])", [
        "0: ST_IDLE      4: ST_EXEC_REQ",
        "1: ST_LOAD      5: ST_EXEC_WAIT",
        "2: ST_FAST_LD_A 6: ST_RESP",
        "3: ST_FAST_LD_B",
        "Generates: alu_ce_q, alu_sel_q",
        "vec_exec_valid, vec_resp_ready",
    ], C["amber"])

    box(L, 290, 78, 215, 325, "vector_unified_alu_opt", [
        "a_operand_Q[127:0]",
        "b_operand_Q[127:0]",
        "op_latched_q[3:0]",
        "",
        "FSM (state_q):",
        "  ST_IDLE",
        "  ST_WAIT_LANES",
        "  ST_RESP",
        "",
        "Lane Aggregation:",
        "  done_mask_q[3:0]",
        "  res_buf_q0..3[31:0]",
        "  exc_buf_q[3:0]",
        "  ovf_buf_q[3:0]",
        "  unf_buf_q[3:0]",
        "",
        "Atomic publish when",
        "next_done_mask == 4'b1111",
    ], C["teal"])

    for i, bits in enumerate(["[31:0]", "[63:32]", "[95:64]", "[127:96]"]):
        ly = 78 + i * 83
        box(L, 545, ly, 210, 74, f"gen_lane[{i}].u_alu", [
            f"unified_alu_opt | {bits}",
            "int + fadd/sub + fmul + fcvt",
            "fp32_div_iterative (26 iter)",
        ], C["navy"])
        arrow(L, 505, ly + 37, 545, ly + 37)

    box(L, 785, 118, 115, 240, "Snapshots", [
        "0x20..0x2C:",
        "res_snap_q",
        "  [127:0]",
        "",
        "0x30 FLAGS:",
        "[3:0]   ovf",
        "[7:4]   exc",
        "[11:8]  unf",
        "[31:12] 0",
        "",
        "Held until",
        "next EXEC",
        "or rst",
    ], C["green"])

    arrow(L, 253, 165, 290, 165, "vec_op", 271, 155)
    arrow(L, 253, 338, 290, 338, "exec", 271, 329)
    for i in range(4):
        arrow(L, 755, 115 + i * 83, 785, 170 + i * 44, "", 0, 0, "teal", "arrT")

    L.append(f'<text x="{w/2:.1f}" y="428" text-anchor="middle" {FONT} font-size="9.8" fill="{C["slate"]}">All 4 lanes share 1 SIMD opcode (0..15) per EXEC; per-lane FDIV finishes independently into done_mask_q and publishes atomically.</text>')
    save("diag_b_vector_accel.svg", L)


def diag_c_iter_divider() -> None:
    w, h = 900, 370
    L = hdr(w, h, "C. Iterative IEEE-754 Binary32 Divider (fp32_div_iterative)",
            "rtl/fp32_div_iterative.v | Reuses 1 restoring compare-subtract-shift stage (26 cycles) | 2,911 SKY130 cells (197 FFs)")

    box(L, 28, 92, 130, 150, "ST_IDLE (0)", [
        "req_ready = 1",
        "resp_valid = 0",
        "On req_valid:",
        "latch a_reg,",
        "b_reg (32b)",
    ], C["slate"])

    box(L, 185, 92, 145, 150, "ST_CLASSIFY (1)", [
        "Unpack s/e/m",
        "NaN, Inf, 0,",
        "div-by-zero?",
        "Special -> ST_RESP",
        "(1 elap / 2 incl.)",
    ], C["amber"])

    box(L, 357, 92, 145, 150, "ST_NORM (2)", [
        "calc_lzc24() norm",
        "Subnormal adjust",
        "Pre-norm [1, 2)",
        "b_norm_q, rem_q",
        "iter_q = 25",
    ], C["blue"])

    box(L, 529, 92, 145, 150, "ST_DIV (3)", [
        "1 restoring stage",
        "Compare-sub-shift",
        "26 cycles total",
        "(iter_q: 25 -&gt; 0)",
        "sticky_q = |rem",
    ], C["teal"])

    box(L, 701, 92, 165, 72, "ST_ROUND (4)", [
        "Single-step RNE",
        "Ovf / Unf (tininess)",
    ], C["purple"])

    box(L, 701, 185, 165, 72, "ST_RESP (5)", [
        "resp_valid = 1",
        "Hold until resp_ready",
    ], C["green"])

    arrow(L, 158, 167, 185, 167)
    arrow(L, 330, 167, 357, 167, "finite nz", 343, 156)
    arrow(L, 502, 167, 529, 167)
    arrow(L, 674, 128, 701, 128)
    arrow(L, 783, 164, 783, 185)
    # Special bypass arrow
    L.append(f'<path d="M 257 242 L 257 292 L 783 292 L 783 257" fill="none" stroke="{C["amber"]}" stroke-width="1.8" stroke-dasharray="5,3" marker-end="url(#arr)"/>')
    L.append(f'<text x="520" y="286" text-anchor="middle" {MONO} font-size="9" fill="{C["amber"]}">Special-case bypass (NaN, Inf, 0, fin/0 -&gt; 1 elap. period)</text>')
    # Self-loop on ST_DIV
    L.append(f'<path d="M 575 92 C 575 64, 628 64, 628 92" fill="none" stroke="{C["teal"]}" stroke-width="1.8" marker-end="url(#arrT)"/>')
    L.append(f'<text x="601" y="64" text-anchor="middle" {MONO} font-size="8.6" fill="{C["teal"]}">iter_q &gt; 0</text>')
    # Return ST_RESP -> ST_IDLE
    L.append(f'<path d="M 783 257 L 783 324 L 93 324 L 93 242" fill="none" stroke="{C["green"]}" stroke-width="1.6" marker-end="url(#arr)"/>')
    L.append(f'<text x="438" y="340" text-anchor="middle" {MONO} font-size="9" fill="{C["green"]}">resp_valid &amp;&amp; resp_ready -&gt; ST_IDLE</text>')
    L.append(f'<text x="{w/2:.1f}" y="359" text-anchor="middle" {FONT} font-size="9.5" fill="{C["slate"]}">Finite latency: 29 elapsed periods (30 incl. edges) to resp_valid | Canonical qNaN=0x7FC0_0000 | Active-high sync rst aborts cleanly.</text>')
    save("diag_c_iter_divider.svg", L)


def diag_d_fast_mmio_flow() -> None:
    w, h = 880, 320
    L = hdr(w, h, "D. Fast MMIO Direct-Operand-Bank Data Flow (vector_accel_mmio_fast)",
            "15 MMIO txs/vector (checked) or 14 txs/vector (result-only) vs 18 txs/vector (legacy original driver)")

    steps = [
        (24, 95, 138, 120, "1. Write Bank A", ["0x80..0x8C", "FAST_A_W0..W3", "Sets mask_a[3:0]", "(4 writes)"], C["blue"]),
        (182, 95, 138, 120, "2. Write Bank B", ["0x90..0x9C", "FAST_B_W0..W3", "Sets mask_b[3:0]", "(4 writes)"], C["blue"]),
        (340, 95, 165, 120, "3. Write FAST_EXEC", ["0xA0: [3:0]=op,", "[31:4]=0 (1 write)", "Checks masks==F", "Clears masks on OK"], C["amber"]),
        (525, 95, 165, 120, "4. Internal Auto-Run", ["ST_FAST_LOAD_A", "-&gt; ST_FAST_LOAD_B", "-&gt; ST_EXEC_REQ", "-&gt; ST_EXEC_WAIT"], C["teal"]),
        (710, 95, 146, 120, "5. Read Results", ["0x18 STATUS (1R)", "0x20..2C RES (4R)", "0x30 FLAGS (1R*)", "*omit=res-only"], C["green"]),
    ]
    for x, y, bw, bh, t, b, col in steps:
        box(L, x, y, bw, bh, t, b, col)
    arrow(L, 162, 155, 182, 155)
    arrow(L, 320, 155, 340, 155)
    arrow(L, 505, 155, 525, 155)
    arrow(L, 690, 155, 710, 155)

    # Reject branch
    box(L, 315, 244, 290, 52, "Reject Path (bad upper bits / mask != 4'b1111)", [
        "PROTO_ERR=1 | 0 exec | masks &amp; snapshots preserved",
    ], C["red"])
    L.append(f'<line x1="422" y1="215" x2="422" y2="244" stroke="{C["red"]}" stroke-width="1.8" marker-end="url(#arr)"/>')
    L.append(f'<text x="456" y="234" {MONO} font-size="8.6" fill="{C["red"]}">invalid</text>')
    save("diag_d_fast_mmio_flow.svg", L)


def diag_e_hw_sw_sequence() -> None:
    w, h = 880, 380
    L = hdr(w, h, "E. Hardware-Software Execution Sequence (Fast Checked Call)",
            "C Driver (vector_accel_fast.c) -> PicoRV32 -> vector_accel_mmio_fast -> vector_unified_alu_opt")

    actors = [
        (100, "C Firmware\n(vaccel_fast_*)", C["navy"]),
        (300, "PicoRV32\n(u_cpu, RV32I)", C["blue"]),
        (520, "Fast MMIO\n(u_accel)", C["teal"]),
        (745, "4-Lane Vec ALU\n(4x div_iter)", C["amber"]),
    ]
    for ax, albl, col in actors:
        L.append(f'<rect x="{ax-68}" y="68" width="136" height="40" rx="5" fill="#FFFFFF" stroke="{col}" stroke-width="2"/>')
        for li, part in enumerate(albl.split("\n")):
            L.append(f'<text x="{ax}" y="{85+li*13}" text-anchor="middle" {FONT} font-size="10.2" font-weight="bold" fill="{col}">{part}</text>')
        L.append(f'<line x1="{ax}" y1="108" x2="{ax}" y2="352" stroke="{C["grid"]}" stroke-width="1.5" stroke-dasharray="4,3"/>')

    msgs = [
        (132, 100, 300, "Validate args (null/op&lt;=15)"),
        (158, 300, 520, "4x SW FAST_A_W0..3 (0x80..8C)"),
        (184, 300, 520, "4x SW FAST_B_W0..3 (0x90..9C)"),
        (210, 300, 520, "SW FAST_EXEC=op (0xA0) [CPU stalls]"),
        (238, 520, 745, "LOAD_A -&gt; LOAD_B -&gt; exec_valid"),
        (266, 745, 520, "resp_valid (all 4 lanes atomic)"),
        (292, 520, 300, "mem_ready=1 (snap + DONE=1)"),
        (318, 300, 520, "LW STATUS (PROTO_ERR then DONE)"),
        (344, 300, 520, "4x LW RES_W0..3 + 1x LW FLAGS*"),
    ]
    for yy, x1, x2, txt in msgs:
        col = "teal" if x2 < x1 else "navy"
        mid = "arrT" if x2 < x1 else "arr"
        arrow(L, x1, yy, x2, yy, txt, (x1 + x2) / 2, yy - 5, col, mid)

    L.append(f'<text x="{w/2:.1f}" y="370" text-anchor="middle" {FONT} font-size="9.5" fill="{C["slate"]}">*Full single-vector API decodes/returns FLAGS; checked batch helpers read/discard FLAGS; result-only helpers omit FLAGS read.</text>')
    save("diag_e_hw_sw_sequence.svg", L)


def main() -> int:
    OUT.mkdir(parents=True, exist_ok=True)
    diag_a_mini_soc()
    diag_b_vector_accel()
    diag_c_iter_divider()
    diag_d_fast_mmio_flow()
    diag_e_hw_sw_sequence()
    print("[OK] Generated 5 Phase 8 architecture SVG diagrams under docs/diagrams/")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
