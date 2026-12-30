# LinkedIn Project Entry & Completion Post

*(Draft only — not published.)*

## 1. Concise LinkedIn Project Entry
**Title:** RISC-V Mini-SoC with Four-Lane Integer & FP32 Vector Accelerator  
**Summary:** Designed, verified, and optimized a 4-lane (128-bit) SIMD integer and IEEE-754 binary32 vector accelerator integrated with an unmodified PicoRV32 `RV32I` core (inspired by *IEEE ESL*, DOI: `10.1109/LES.2023.3267341`). Implemented an iterative restoring FP32 divider (`-74.48%` SKY130 `tt_025C_1v80` pre-layout mapped cell area vs combinational baseline), fast direct-operand-bank MMIO (`18 → 15/14` transactions/vector), bare-metal C drivers, Python exact-rational golden verification, and functional SKY130 gate-level simulation (`13,236` passing vectors across `7` suites; `fp32_div` 128-vector subset). All results are simulation and pre-layout technology-mapping based (no PnR/STA/GDSII/FPGA/silicon).

## 2. Completion Post Draft
I just wrapped up a multi-phase VLSI research and engineering project: **Design, Verification and Optimization of a RISC-V Mini-SoC with a Four-Lane Integer and Floating-Point Vector Accelerator**, inspired by *"Vector Accelerator Unit for Caravel"* (*IEEE Embedded Systems Letters*, 2024, DOI: `10.1109/LES.2023.3267341`).

What I built and measured (all simulation & pre-layout technology-mapping results):
- Rebuilt clean Verilog-2001 arithmetic units (integer ALU, FP32 add/sub, mul, RTZ converter, combinational & iterative dividers) after reproducing defects in the untouched upstream reference RTL.
- Integrated 4 parallel 32-bit lanes with an unmodified YosysHQ PicoRV32 (`RV32I`, no M-extension), `16 KiB` RAM, a native valid/ready bus decoder, and bare-metal C drivers.
- **Iterative FP32 divider optimization:** `-76.55%` generic Yosys cells and **`-74.48%` SKY130 HD mapped cell area** (`67,813.8 → 17,302.8 µm²`, `tt_025C_1v80`), with independent lane completion tracking for mixed-latency `FDIV` vectors.
- **Software + Fast-MMIO optimization:** Isolated SW-only inlining/opcode hoisting from direct A/B operand-bank hardware (`0x80–0xA0`), cutting MMIO traffic from `18 → 15` (checked) / `14` (result-only) txs/vector. At `N = 256`, `MUL_LO` reached **15.94×–16.44×** and `DOT` (with CPU-side reduction) reached **16.91×–17.48×** vs the `RV32I` software multiply baseline — while low-intensity `ADD`/`XOR` stayed honestly below break-even (`0.74×–0.77×`) due to MMIO overhead.
- **Verification & SKY130 GLS:** `13/13` modules mapped onto official `sky130_fd_sc_hd` Liberty with `0` unmapped cells/latches, and `7/7` mapped-netlist gate-level simulations passed `13,236` vectors (`0` X/Z).

Important scope note: Due to local `2.8 GiB` WSL limits, STA, PnR, GDSII, DRC/LVS, FPGA prototyping, and fabricated silicon were not performed; IEEE-754 support is a documented subset (RNE/RTZ, merged `Exception`).

Next on my learning roadmap: full OpenLane 2 / LibreLane PnR on a higher-RAM environment and FPGA prototyping. Always glad to connect with engineers working in RTL design, verification, and computer architecture!

#VLSI #RISCV #RTLDesign #Verilog #ComputerArchitecture #SKY130 #Yosys #EmbeddedSystems #DigitalDesign

## 3. Recommended Technical Keywords
Verilog-2001, RISC-V, RV32I, PicoRV32, SIMD Vector Accelerator, IEEE-754 Binary32, Iterative Divider, MMIO, Hardware-Software Co-Design, Yosys, SKY130, Gate-Level Simulation, Icarus Verilog, Verilator, GTKWave, Functional Verification

## 4. Suggested Visuals for Post / Portfolio
1. `docs/diagrams/diag_a_mini_soc.svg` — Clean block diagram of Architecture C.
2. `reports/physical/phase6/figures/fig2_sky130_divider_area.svg` — Combinational vs iterative divider area comparison.
3. `reports/final_evaluation/figures/fig4_speedup_vs_length.svg` — Honest speedup curve showing `1.0×` break-even line (`ADD`/`XOR` below `1×`, `MUL_LO`/`DOT` above `15×`).
4. `reports/final_evaluation/figures/fig6_isolated_improvements.svg` — SW-only vs fast-MMIO HW vs `FLAGS`-omission breakdown.
5. One GTKWave screenshot of Case A (`sim/fast/soc_fast_exec.vcd`, `56700–57100 ns`).
