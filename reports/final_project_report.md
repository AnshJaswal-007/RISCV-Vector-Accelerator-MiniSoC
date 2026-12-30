# Design, Verification and Optimization of a RISC-V Mini-SoC with a Four-Lane Integer and Floating-Point Vector Accelerator

*Technical Project Report — Phases 1 through 6 (Architecture C Freeze)*

*(Note: Author name, faculty supervisor, institution, funding, and approval signatures are intentionally omitted.)*

---

## 1. Abstract

This report presents the design, simulation-based verification, hardware/software co-optimization, and SkyWater 130 nm (`sky130_fd_sc_hd`) standard-cell technology mapping of a four-lane (128-bit) SIMD integer and IEEE-754 binary32 vector accelerator integrated with an unmodified PicoRV32 `RV32I` processor inside a lightweight Mini-SoC. Inspired by *"Vector Accelerator Unit for Caravel"* (*IEEE Embedded Systems Letters*, vol. 16, no. 1, 2024, DOI: `10.1109/LES.2023.3267341`), the project first characterized and reproduced functional bugs in the untouched upstream reference RTL, then built clean Verilog-2001 arithmetic and control modules validated against independent Python exact-arithmetic golden models. Two targeted optimizations were evaluated independently: (1) replacing four unrolled combinational FP32 dividers with four independent 26-cycle iterative restoring dividers (`fp32_div_iterative`), reducing divider generic cells by **76.55%** (`10,701 → 2,509`) and SKY130 mapped standard-cell area by **74.48%** (`67,813.789 → 17,302.845 µm²`), and (2) combining software-driver optimization with direct-operand-bank Fast MMIO (`0x80–0xA0`), reducing MMIO traffic from **18** to **15** (checked) or **14** (result-only) transactions per 4-lane vector. Relative to the RV32I processor's software multiplication baseline at `N = 256`, `MUL_LO` achieves **15.937×** (checked) / **16.444×** (result-only) and `DOT` (with CPU-side modulo-2³² reduction) achieves **16.905×** / **17.481×**, while low-arithmetic-intensity `ADD` and `XOR` honestly remain slower than scalar RV32I (**0.744×** / **0.768×**). Thirteen modules mapped cleanly onto `sky130_fd_sc_hd__tt_025C_1v80.lib` with zero unmapped cells and zero latches, and seven mapped-netlist gate-level simulations passed **13,236** vectors with zero `X`/`Z` errors. Place-and-route, static timing analysis (STA), GDSII, DRC, LVS, `Fmax`, power measurements, FPGA implementation, and fabricated silicon remain outside the completed scope due to host resource and toolchain constraints.

## 2. Introduction

Embedded RISC-V microcontrollers implementing the base `RV32I` integer instruction set omit hardware multiplication, division, and floating-point support to minimize complexity. When workloads perform parallel integer or single-precision floating-point arithmetic, software emulation routines incur high cycle counts. Pairing a simple `RV32I` core with a dedicated four-lane vector accelerator offers a practical hardware/software co-design vehicle for studying arithmetic architectures, bus communication overhead, area/latency trade-offs, and reproducible verification.

## 3. Problem Statement

The open-source upstream reference implementation of *"Vector Accelerator Unit for Caravel"* provides an instructive 4-lane architecture, but local baseline testing uncovered multiple functional and integration defects: undeclared implicit wires incompatible with `` `default_nettype none ``, operand-B register corruption when `iCE = 0`, integer ALU mismatches, floating-point cancellation/zero-detection/conversion defects, disabled division, and GPIO pin collisions on fixed Caravel pins `0–4`. Furthermore, full Caravel/OpenLane RTL-to-GDSII flows exceed the memory budget of the available `2.8 GiB` WSL workstation.

## 4. Research Motivation

A rigorous engineering study requires: (a) reproducing baseline defects honestly rather than masking them, (b) building clean synthesizable RTL against independent mathematical references, (c) integrating with a real RISC-V CPU executing compiled C firmware, (d) isolating software-only, hardware-interface, and arithmetic optimization gains, and (e) validating technology-mapped netlists with real standard-cell libraries while reporting tool limitations transparently.

## 5. Literature / Reference Paper Discussion

The primary inspiration is *"Vector Accelerator Unit for Caravel"* (*IEEE Embedded Systems Letters*, vol. 16, no. 1, 2024, DOI: `10.1109/LES.2023.3267341`; upstream repository `Baungarten-CINVESTAV/vector_accelerator_unit_for_caravel` @ `ec8196fc709a9a4744e3ed1dd65c2c6ab7187fbb`, Apache-2.0). The original design targeted Efabless Caravel (`mpw-8a`) using Logic Analyzer (LA) probes for 128-bit data transfer and GPIOs for control/flags. A detailed methodological comparison is provided in [`docs/research_paper_comparison.md`](../docs/research_paper_comparison.md). Because the processor (`PicoRV32` vs Caravel `VexRiscv`), bus (`MMIO` vs LA+GPIO), and evaluation stage (pre-layout cell area vs full-chip post-PnR percentage) differ, direct numerical comparison against the paper's published performance or chip-area figures is invalid and avoided.

## 6. Project Objectives

1. Characterize the untouched upstream integer, control, and FP32 RTL.
2. Implement clean, synthesizable Verilog-2001 arithmetic and 4-lane SIMD modules with independent Python golden models.
3. Verify a standalone Caravel-compatible wrapper (`Phase 4B`) fixing pin collisions and tie-offs.
4. Build a PicoRV32 `RV32I` Mini-SoC (`16 KiB` RAM, MMIO, bare-metal assembly/C firmware, `rdcycle` benchmarks).
5. Optimize divider area/depth via an iterative restoring architecture and optimize end-to-end overhead via software-driver and fast-MMIO co-design.
6. Perform reproducible comparative evaluation, SKY130 HD technology mapping, and functional gate-level simulation (GLS).

## 7. System Architecture

Three architectures are independently preserved:
- **Architecture A (`vector_accel_mmio`, `mini_soc_top`):** Original enhanced combinational FP32 dividers + legacy MMIO (`0x00–0x30`).
- **Architecture B (`vector_accel_mmio_opt`, `mini_soc_top_opt`):** Four independent `fp32_div_iterative` instances + legacy MMIO (`0x00–0x30`).
- **Architecture C (`vector_accel_mmio_fast`, `mini_soc_top_fast`, frozen final):** Architecture B datapath + direct A/B operand banks (`0x80–0x9C`), fresh-word masks, and combined `FAST_EXEC` (`0xA0`).

*Figures:* [`diag_a_mini_soc.svg`](../docs/diagrams/diag_a_mini_soc.svg) and [`diag_b_vector_accel.svg`](../docs/diagrams/diag_b_vector_accel.svg).

## 8. Integer Arithmetic Implementation

`rtl/integer_alu.v` implements purely combinational Verilog-2001 operations matching the original opcode map: `OR (4)`, `AND (5)`, `XOR (6)`, `SLL (7)`, `SRA (8)`, `NOT (10)`, `ADD (11)`, `SUB (12)`, unsigned `MUL_HI (13)`, and unsigned `MUL_LO (14)`. Shifts use `B[4:0]`; `SUB` wraps modulo 2³²; `MUL_HI`/`MUL_LO` use an explicit 64-bit unsigned product; `ADD` defines `Overflow` as unsigned carry-out (not signed overflow); unused flags and unsupported opcodes output zero.

## 9. Floating-Point Arithmetic Implementation

All FP32 modules avoid `real`/`shortreal` and use explicit synthesizable combinational or FSM Verilog-2001:
- **`rtl/fp32_add_sub.v` (`FADD=0`, `FSUB=3`):** Shared adder/subtractor with alignment, sticky bit, normalization, GRS bits, RNE rounding, signed-zero cancellation, and subnormals.
- **`rtl/fp32_mul.v` (`FMUL=1`):** XOR sign, signed exponent adjustment, 24×24→48-bit unsigned multiply, single final RNE rounding step, and tininess-after-rounding `Underflow`.
- **`rtl/fp32_to_int32.v` (`FCVT=9`):** Round-toward-zero (RTZ) FP32-to-signed-INT32 conversion; returns `32'h80000000` and `Exception=1` for `NaN`, `±Inf`, or out-of-range inputs (`-2³¹` is valid with `Exception=0`).
- **`rtl/fp32_div.v` (`FDIV=2`):** Combinational 26-stage unrolled restoring division with remainder-derived sticky bit and RNE rounding.

Canonical quiet NaN is `32'h7FC00000`, and `Exception` merges invalid operations, signaling NaN, and divide-by-zero (`fin nz / 0` yields signed `±Inf`, `Exception=1`, `Overflow=0`). **Full IEEE-754 compliance is not claimed.**

## 10. Vector Accelerator Architecture

Four parallel 32-bit `unified_alu` / `unified_alu_opt` lanes are instantiated via a Verilog-2001 `generate` loop, mapped to `[31:0]`, `[63:32]`, `[95:64]`, and `[127:96]`. All four lanes share one 4-bit SIMD opcode (`0–15`; `15` is reserved returning zero). In `vector_unified_alu_opt.v`, independent per-lane completion tracking (`done_mask_q[3:0]`, `res_buf_q0..3`, `exc/ovf/unf_buf_q`) buffers early-completing special-case `FDIV` lanes until all four lanes finish and publishes the 128-bit result and 12 flag bits atomically.

## 11. MMIO Interface Design

The peripheral occupies `0x4000_0000–0x4000_00FF` using PicoRV32's native valid/ready interface. Legacy offsets (`0x00–0x30`) remain fully backward-compatible across Architectures A, B, and C. Invalid in-range accesses (reserved offsets, unaligned/partial writes, RO writes, invalid commands) return deterministically without altering datapath snapshots and assert sticky `STATUS.PROTO_ERR` (strictly separate from arithmetic `FLAGS[7:4]`).

## 12. RISC-V Processor Integration

Unmodified YosysHQ `picorv32` (`ef203c2b0a3fb793280f5114941416c425c5b461`, ISC License) is configured for `RV32I` with `32` registers, `ENABLE_COUNTERS=1` (`rdcycle`), `CATCH_ILLINSN=1`, `CATCH_MISALIGN=1`, and **disabled** M-extension (`ENABLE_MUL=0`, `ENABLE_DIV=0`), compressed ISA, interrupts, and PCPI. Reset address is `0x0000_0000` and stack top is `0x0000_4000`.

## 13. RAM and Memory Map

`mini_soc_ram.v` implements `16 KiB` (`4,096 × 32-bit`) synchronous RAM with byte write strobes (`mem_wstrb[3:0]`) and simulation-only `$readmemh` initialization inside `` `ifndef SYNTHESIS ``. The mutually exclusive bus decoder maps: `0x0000_0000–0x0000_3FFF` (RAM), `0x4000_0000–0x4000_00FF` (accelerator, `!mem_instr`), `0x5000_0000` (debug signature, `!mem_instr`), and all remaining addresses to a 1-cycle bus-error responder (`mem_rdata=0`, sticky `bus_err`).

## 14. Embedded Firmware

Bare-metal RV32I firmware compiles with `riscv64-unknown-elf-gcc 13.2.0` (`-march=rv32i -mabi=ilp32 -ffreestanding -nostdlib -nostartfiles -fno-builtin -O2`). Drivers preserve raw `uint32_t` IEEE-754 bit patterns and distinguish three flag-handling policies: (A) full single-vector checked APIs (decode and return `FLAGS`), (B) checked benchmark batch helpers (check `STATUS`, read and discard `FLAGS`), and (C) explicit result-only batch helpers (check `STATUS`, omit `FLAGS` read).

## 15. Verification Methodology

Verification combines unit-level directed/randomized RTL tests against independent Python exact-rational golden models, lane-independence and protocol-error tests, reset-aborted transaction accounting (`2,779=2,773+6` in 5B.1, `227=226+1` in 5B.2, `455=453+2` in 5B.3), four negative CPU tests (bus error, illegal instruction, misaligned load, corrupted expectation), assembly smoke tests, full 16-opcode C firmware suites with independent scoreboards, and SKY130 mapped-netlist GLS. All `X`/`Z` checks are qualified by reset and protocol validity on selected monitored signals. Full counts: [`docs/verification_guide.md`](../docs/verification_guide.md).

## 16. Iterative Divider Optimization

`rtl/fp32_div_iterative.v` replaces the 26-stage unrolled restoring array with a 6-state FSM (`ST_IDLE`, `ST_CLASSIFY`, `ST_NORM`, `ST_DIV`, `ST_ROUND`, `ST_RESP`) reusing a single compare-subtract-shift stage. Special cases (`NaN`, `±Inf`, `0`, div-by-zero) bypass `ST_NORM`/`ST_DIV` and finish in `1` elapsed clock period (`2` incl. rising edges); finite divisions take `29` elapsed periods (`30` incl. edges). See [`diag_c_iter_divider.svg`](../docs/diagrams/diag_c_iter_divider.svg).

## 17. Fast MMIO Optimization

`rtl/optimized/vector_accel_mmio_fast.v` adds isolated `fast_a_q[127:0]` (`0x80–0x8C`), `fast_b_q[127:0]` (`0x90–0x9C`), 4-bit fresh-word masks (`fast_a_mask_q`, `fast_b_mask_q`), and `FAST_EXEC` (`0xA0`, `[3:0]=opcode`, `[31:4]=0`). Accepted `FAST_EXEC` consumes both masks and runs internal `ST_FAST_LOAD_A → ST_FAST_LOAD_B → ST_EXEC_REQ → ST_EXEC_WAIT → ST_RESP`. Rejected `FAST_EXEC` sets sticky `PROTO_ERR` while preserving snapshots and valid fresh masks. See [`diag_d_fast_mmio_flow.svg`](../docs/diagrams/diag_d_fast_mmio_flow.svg) and [`diag_e_hw_sw_sequence.svg`](../docs/diagrams/diag_e_hw_sw_sequence.svg).

## 18. Performance Benchmarking

Measured using PicoRV32 `rdcycle` with compiler barriers across `N = 4, 16, 64, 256` (3 alternating trials, median reported; each configuration uses its own measured `cpu_median`). Source: `reports/final_evaluation/final_performance_comparison.csv`.

| Kernel (`N=256`) | `B_5B2_ORIG` (18 tx/v) | `C_5B2_SWOPT_CHK` (17.02 tx/v) | `D_5B3_FAST_CHK` (15 tx/v) | `E_5B3_FAST_RES` (14 tx/v) | Own CPU Median (C/D/E) |
| --- | ---: | ---: | ---: | ---: | ---: |
| `ADD` | `33,924` (`0.334×`) | `16,096` (`0.704×`) | `15,241` (`0.744×`) | `14,771` (`0.768×`) | `11,339` |
| `XOR` | `33,924` (`0.334×`) | `16,096` (`0.705×`) | `15,241` (`0.744×`) | `14,771` (`0.768×`) | `11,346` |
| `MUL_LO` | `33,902` (`7.163×`) | `16,093` (`15.090×`) | `15,238` (`15.937×`) | `14,768` (`16.444×`) | `242,844` |
| `DOT` (CPU red.) | `32,907` (`7.325×`) | `15,114` (`15.949×`) | `14,259` (`16.905×`) | `13,789` (`17.481×`) | `241,049` |

*(Figures: [`fig3_execution_cycles.svg`](final_evaluation/figures/fig3_execution_cycles.svg), [`fig4_speedup_vs_length.svg`](final_evaluation/figures/fig4_speedup_vs_length.svg), [`fig5_mmio_transactions.svg`](final_evaluation/figures/fig5_mmio_transactions.svg), [`fig6_isolated_improvements.svg`](final_evaluation/figures/fig6_isolated_improvements.svg).)*

## 19. Generic Synthesis Evaluation (Yosys 0.33)

Generic `techmap` (NOT physical area/timing/power; source: `reports/final_evaluation/final_synthesis_comparison.csv`):
- `fp32_div` → `fp32_div_iterative`: `10,701 → 2,509` cells (**`-76.55%`**); flat `ltp`: `477 → 53` (**`-88.89%`**).
- `unified_alu` → `unified_alu_opt`: `28,366 → 20,462` cells (**`-27.86%`**); flat `ltp`: `486 → 137` (**`-71.81%`**).
- `vector_accel_mmio` (A) → `_opt` (B) → `_fast` (C): `114,780 → 84,599 (-26.29%) → 85,886 (-25.17% vs A, +1.52% vs B)`.
- All three SoC coarse checks preserve `2` memories (`132,096` bits) with `0` check problems (`4× fp32_div_iterative` in B and C, `0× fp32_div`).

## 20. SKY130 Technology-Mapped Synthesis (Phase 6)

Mapped uniformly with `yosys 0.33` + `yosys-abc` (`+strash;dretime;map`) onto official `sky130_fd_sc_hd__tt_025C_1v80.lib` (`1.80 V`, `25 °C`, SHA-256 `ec0e1067a35c8bf20b11e58d1e8ac53326067e4dac84a125cc1b917a3518d0d9`). All `13/13` modules passed `check -assert` with `0` unmapped cells and `0` latches. **Values are pre-layout standard-cell area only — NOT final physical die area.**

| Module | Std Cells | FFs | Mapped Cell Area (µm²) | Change vs Baseline |
| --- | ---: | ---: | ---: | --- |
| `fp32_div` (comb) | `13,507` | `0` | `67,813.789` | baseline |
| `fp32_div_iterative` | `2,911` | `197` | `17,302.845` | **`-78.45%` cells / `-74.48%` area** |
| `unified_alu` | `29,641` | `0` | `159,340.320` | baseline |
| `unified_alu_opt` | `22,161` | `239` | `123,748.685` | **`-25.24%` cells / `-22.34%` area** |
| `vector_accel_mmio` (A) | `121,253` | `567` | `660,554.774` | baseline |
| `vector_accel_mmio_opt` (B) | `92,576` | `1,815` | `526,319.782` | **`-23.65%` cells / `-20.32%` area** |
| `vector_accel_mmio_fast` (C) | `94,375` | `2,084` | `539,974.128` | **`-22.17%` cells / `-18.25%` area** (`+2.59%` vs B) |

*(Figures: [`fig1_sky130_area_comparison.svg`](physical/phase6/figures/fig1_sky130_area_comparison.svg), [`fig2_sky130_divider_area.svg`](physical/phase6/figures/fig2_sky130_divider_area.svg), [`fig3_sky130_module_breakdown.svg`](physical/phase6/figures/fig3_sky130_module_breakdown.svg), [`fig4_generic_vs_sky130_cells.svg`](physical/phase6/figures/fig4_generic_vs_sky130_cells.svg).)*

## 21. Gate-Level Functional Simulation (GLS)

Verified `7/7` mapped-netlist suites (`13,236` vectors, `0` X/Z) using official `google/skywater-pdk-libs-sky130_fd_sc_hd` behavioral Verilog models (`4` UDPs, `69` unique sized cells, `0` missing, `0` placeholders): `counter4` (`20`), `fp32_to_int32` (`2,559`), `fp32_add_sub` (`2,094`), `fp32_mul` (`2,574`), `fp32_div_iterative` (`2,571`), `fp32_div` (`128`-vector subset), and `unified_alu_opt` (`3,290`, all 16 opcodes). The complete vector accelerator and Mini-SoC were not gate-level functionally simulated in Phase 6.

## 22. Comparative Evaluation

Separating optimizations clearly shows:
1. **Arithmetic optimization (`A → B`):** Eliminates `134,235.0 µm²` (`-20.32%`) of SKY130 cell area across four lanes while adding `≤ 1.0%` cycle overhead on the full FP32 verification suite (MMIO dominates).
2. **Software-only optimization (`B → C`):** Delivers the largest runtime gain (`2.107×–2.177×` faster at `N=256`, `-24.8%` `ADD_XOR` instruction fetches) on unchanged hardware.
3. **Fast-MMIO hardware (`C → D`, matched flag policy):** Saves a further `855` cycles (`+5.6%`) at `N=256` at a `+13,654.3 µm²` (`+2.59%`) cell-area cost; crossover vs legacy `C` occurs by `N=16`.
4. **`FLAGS`-read omission (`D → E`):** Saves exactly `470` cycles at `N=256` identically on both Arch B and Arch C.

## 23. Engineering Trade-Offs

Iterative division trades single-cycle latency for a 74.48% smaller cell area and much shallower combinational cone (`ltp 477 → 53`), which is favorable in a software-MMIO-bound SoC. Fast direct banks trade `+269` flip-flops for simpler firmware and lower bus traffic, paying off for `N ≥ 16`.

## 24. Limitations

- No ASIC placement/routing, GDSII, DRC, LVS, STA, verified `Fmax`, physical power/energy, or fabricated silicon (`openroad`/`sta`/`magic`/`netgen`/`klayout` unavailable on the `2.8 GiB` WSL host).
- Phase 7 FPGA prototyping deferred; full Caravel integration not performed (standalone wrapper only).
- Partial IEEE-754 compliance (RNE/RTZ only, merged `Exception`); simulation-based (non-formal, non-exhaustive) verification.
- `MUL_LO`/`DOT` speedups compare against `RV32I` software `__mulsi3` (no M-extension); `DOT` reduces on CPU; `ADD`/`XOR` remain `< 1.0×` vs scalar CPU; MMIO is blocking.
- Full SoC ASIC implementation requires an SRAM macro and boot loader rather than `$readmemh`.

## 25. Future Work

Full OpenLane 2 / LibreLane PnR and OpenSTA timing sign-off on a `≥ 8–16 GiB` RAM machine; OpenRAM SRAM macro + SPI/flash boot integration; FPGA prototyping; posted/DMA MMIO transfers; and optional hardware dot-product reduction.

## 26. Conclusion

This project successfully designed, verified, benchmarked, optimized, and SKY130-mapped a four-lane integer and FP32 vector accelerator integrated into a PicoRV32 `RV32I` Mini-SoC, achieving substantial divider area reductions (`-74.48%` SKY130 mapped cell area), clear hardware/software optimization attribution, and honest accounting of every architectural and toolchain limitation.

## 27. References

1. *"Vector Accelerator Unit for Caravel"*, *IEEE Embedded Systems Letters*, vol. 16, no. 1, 2024, DOI: `10.1109/LES.2023.3267341`. Upstream repo: `Baungarten-CINVESTAV/vector_accelerator_unit_for_caravel` @ `ec8196fc709a9a4744e3ed1dd65c2c6ab7187fbb` (Apache-2.0).
2. YosysHQ **PicoRV32**: `https://github.com/YosysHQ/picorv32` @ `ef203c2b0a3fb793280f5114941416c425c5b461` (ISC License).
3. SkyWater **SKY130 HD Liberty** (`sky130_fd_sc_hd__tt_025C_1v80.lib`): `The-OpenROAD-Project/OpenROAD-flow-scripts` @ `a0a81e028a051e8df9f52c947c507ae03c3646b9` (Apache-2.0).
4. SkyWater **SKY130 HD Verilog models**: `google/skywater-pdk-libs-sky130_fd_sc_hd` @ `ac7fb61f06e6470b94e8afdf7c25268f62fbd7b1` (Apache-2.0).

## 28. Reproducibility Appendix

See [`docs/reproduction_guide.md`](../docs/reproduction_guide.md) and integrity manifests:
- Phase 5C: `reports/final_evaluation/artifact_integrity.sha256` (`117` files, self-hash `b5537821ac111ec79cfce6966608ad00bf1fa2335366db6056c5f9088d44cea0`).
- Phase 6: `reports/physical/phase6/phase6_artifact_integrity.sha256` (`110` files, self-hash `36c8ca5ea605704432a1c9b2488d089cea0cf38b347e9e6eaec6b11b3a9603a0`).
