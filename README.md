# Design, Verification and Optimization of a RISC-V Mini-SoC with a Four-Lane Integer and Floating-Point Vector Accelerator

A reproducible RTL design, verification, hardware/software co-optimization, and SKY130 standard-cell technology-mapping research project built around an unmodified PicoRV32 `RV32I` processor and a custom 4-lane (128-bit) SIMD integer and IEEE-754 binary32 vector accelerator.

> **Scope notice:** All functional, timing-cycle, and area results in this repository come from **RTL simulation**, **Yosys 0.33 generic and SKY130 technology-mapped synthesis**, and **selected mapped-netlist gate-level simulations**. There is **no** fabricated silicon, FPGA implementation, static timing analysis (STA) sign-off, verified `Fmax`, physical power measurement, placed-and-routed layout, GDSII, DRC, LVS, full Caravel processor integration, or complete IEEE-754 compliance claim.

![Architecture C Mini-SoC](docs/diagrams/diag_a_mini_soc.svg)

## Validated Headline Results

| Category | Metric | Baseline | Final (Arch C) | Change | Notes |
| --- | --- | ---: | ---: | ---: | --- |
| Generic Synthesis (Yosys 0.33) | `fp32_div` → `fp32_div_iterative` | `10,701` cells | `2,509` cells | **`-76.55%`** | Generic cells only (`197` FFs added) |
| Generic Synthesis (Yosys 0.33) | `vector_accel_mmio` → `vector_accel_mmio_fast` | `114,780` cells | `85,886` cells | **`-25.17%`** | Generic cells only (`2,084` FFs) |
| SKY130 HD (`tt_025C_1v80`, `1.80 V`, `25 °C`) | `fp32_div` → `fp32_div_iterative` | `13,507` cells / `67,813.789 µm²` | `2,911` cells / `17,302.845 µm²` | **`-78.45%` cells / `-74.48%` area** | Pre-layout mapped cell area only |
| SKY130 HD (`tt_025C_1v80`, `1.80 V`, `25 °C`) | `vector_accel_mmio` → `vector_accel_mmio_fast` | `121,253` cells / `660,554.774 µm²` | `94,375` cells / `539,974.128 µm²` | **`-22.17%` cells / `-18.25%` area** | Pre-layout mapped cell area only |
| Performance (`N=256`, sim cycles) | `MUL_LO` speedup vs RV32I sw-mul | `7.163×` (Arch B orig drv) | **`15.937×`** chk / **`16.444×`** res-only | `2.225×` / `2.296×` vs B | RV32I CPU has **no M-extension** |
| Performance (`N=256`, sim cycles) | `DOT` speedup vs RV32I sw-mul | `7.325×` (Arch B orig drv) | **`16.905×`** chk / **`17.481×`** res-only | `2.308×` / `2.386×` vs B | **CPU-side** modulo-2³² reduction |
| Performance (`N=256`, sim cycles) | `ADD` / `XOR` speedup vs scalar RV32I | `0.334×` (Arch B orig drv) | **`0.744×`** chk / **`0.768×`** res-only | `< 1.0×` (slower) | MMIO overhead dominates |
| MMIO Traffic | Transactions / 4-lane vector | `18` (`12 W + 6 R`) | **`15`** chk / **`14`** res-only | `-3` / `-4` tx/vec | Direct A/B banks + `FAST_EXEC` |
| Gate-Level Simulation (SKY130) | Structural + functional GLS | — | **`13/13` map / `7/7` GLS (`13,236` vec)** | `0` fail, `0` X/Z | `fp32_div`: `128`-vec subset |

---

## 1. Problem Statement & Research Inspiration

Embedded `RV32I` microcontrollers lack both hardware multiplication/division and floating-point SIMD acceleration. This project is inspired by the IEEE research paper **"Vector Accelerator Unit for Caravel"** (*IEEE Embedded Systems Letters*, vol. 16, no. 1, 2024, DOI: [`10.1109/LES.2023.3267341`](https://doi.org/10.1109/LES.2023.3267341)) and its open-source reference repository ([`Baungarten-CINVESTAV/vector_accelerator_unit_for_caravel`](https://github.com/Baungarten-CINVESTAV/vector_accelerator_unit_for_caravel), Apache-2.0, pinned commit `ec8196fc709a9a4744e3ed1dd65c2c6ab7187fbb`).

Because the upstream implementation exhibited verified RTL bugs (integer/FP arithmetic bugs, disabled division, and `iCE=0` operand-register corruption) and depended on legacy Caravel/OpenLane infrastructure exceeding a `2.8 GiB` WSL laptop environment, this project systematically rebuilt, verified, integrated, optimized, benchmarked, and SKY130-mapped the accelerator inside a self-contained **PicoRV32 Mini-SoC** while keeping the upstream reference completely untouched. See [`docs/research_paper_comparison.md`](docs/research_paper_comparison.md).

## 2. Objectives & Main Contributions

- **Baseline characterization (Phases 1 & 3A):** Reproduced and documented upstream integer, register-control, and FP32 bugs with self-checking testbenches.
- **Clean synthesizable RTL (Phases 2A–3F.2):** Built modular Verilog-2001 units (`integer_alu`, `fp32_add_sub`, `fp32_mul`, `fp32_to_int32`, `fp32_div`, `unified_alu`, `vector_integer_alu`, `vector_unified_alu`) with independent Python exact-arithmetic golden models.
- **Standalone Caravel wrapper (Phase 4B):** Verified a corrected LA+GPIO `user_project_wrapper.v` (non-colliding flag pins `20–31`, Wishbone tied off).
- **PicoRV32 Mini-SoC & bare-metal C ecosystem (Phases 4C–4E.2):** Built `vector_accel_mmio`, integrated unmodified YosysHQ `picorv32` (`RV32I`) with `16 KiB` RAM and a native valid/ready bus decoder, wrote freestanding RV32I assembly/C drivers, and benchmarked `ADD`, `XOR`, `MUL_LO`, and `DOT` using `rdcycle`.
- **Iterative FP32 divider optimization (Phases 5B.1–5B.2):** Replaced four unrolled combinational dividers with four independent 26-iteration restoring dividers (`fp32_div_iterative`), adding mixed-latency lane completion tracking (`done_mask_q`) and atomic vector publication.
- **Software & Fast-MMIO optimization (Phase 5B.3):** Separated software-only driver optimization (`vaccel_swopt_*` with inline volatile helpers and hoisted opcode) from fast direct-operand-bank hardware (`0x80`–`0xA0`, fresh-word masks, `FAST_EXEC`).
- **Final evaluation & SKY130 mapping (Phases 5C & 6):** Audited all metrics with SHA-256 manifests and mapped 13 modules onto official `sky130_fd_sc_hd__tt_025C_1v80.lib` with 7 passing mapped-netlist gate-level simulations.

## 3. Final System Architecture (Architecture C)

Three architectures are preserved independently in the repository:
- **Arch A — Original (`4C`/`4D`):** `vector_accel_mmio` + 4× combinational `fp32_div` (`114,780` generic cells / `660,554.774 µm²` SKY130 cell area).
- **Arch B — Iterative Opt (`5B.2`):** `vector_accel_mmio_opt` + 4× `fp32_div_iterative` (`84,599` generic cells / `526,319.782 µm²` SKY130 cell area).
- **Arch C — Fast-MMIO (`5B.3`, frozen final):** `vector_accel_mmio_fast` + 4× `fp32_div_iterative` + direct A/B operand banks + fresh-word masks + `FAST_EXEC` (`85,886` generic cells / `539,974.128 µm²` SKY130 cell area).

![Four-Lane Vector Accelerator](docs/diagrams/diag_b_vector_accel.svg)

## 4. Supported Operations (16-Opcode Map)

| Opcode | Name | Unit | Semantics & Flag Policy |
| ---: | --- | --- | --- |
| `0` | `FADD` | `fp32_add_sub` | Binary32 add, RNE, signed zero, subnormals, qNaN `0x7FC00000` |
| `1` | `FMUL` | `fp32_mul` | Binary32 multiply, single rounding step (RNE), tininess-after-rounding `Underflow` |
| `2` | `FDIV` | `fp32_div` / `fp32_div_iterative` | Binary32 restoring division, RNE, merged invalid/div-by-zero `Exception` |
| `3` | `FSUB` | `fp32_add_sub` | Binary32 subtract (shared instance with `FADD`) |
| `4` | `OR` | `integer_alu` | Bitwise OR |
| `5` | `AND` | `integer_alu` | Bitwise AND |
| `6` | `XOR` | `integer_alu` | Bitwise XOR |
| `7` | `SLL` | `integer_alu` | Logical left shift by `B[4:0]` |
| `8` | `SRA` | `integer_alu` | Arithmetic right shift by `B[4:0]` |
| `9` | `FCVT` | `fp32_to_int32` | FP32 operand A → signed INT32 (RTZ); invalid/out-of-range → `0x80000000` + `EXC=1` |
| `10` | `NOT` | `integer_alu` | Bitwise NOT of operand A |
| `11` | `ADD` | `integer_alu` | 32-bit unsigned add; `Overflow` = unsigned carry-out (not signed overflow) |
| `12` | `SUB` | `integer_alu` | Modulo-2³² subtraction |
| `13` | `MUL_HI` | `integer_alu` | Unsigned 32×32→64 multiply high word |
| `14` | `MUL_LO` | `integer_alu` | Unsigned 32×32→64 multiply low word |
| `15` | `RESERVED` | — | Returns `0` result and `0` flags |

## 5. PicoRV32 Integration, Memory Map & MMIO

- **Processor:** Unmodified YosysHQ `picorv32` (`RV32I`, `ENABLE_REGS_16_31=1`, `ENABLE_COUNTERS=1`, `CATCH_ILLINSN=1`, `CATCH_MISALIGN=1`, `ENABLE_MUL=0`, `ENABLE_DIV=0`, `COMPRESSED_ISA=0`, `ENABLE_IRQ=0`, `ENABLE_PCPI=0`).
- **System Memory Map:**
  - `0x0000_0000`–`0x0000_3FFF`: `16 KiB` synchronous RAM (`mini_soc_ram`, byte write strobes, `$readmemh` simulation init only).
  - `0x4000_0000`–`0x4000_00FF`: `vector_accel_mmio_fast` (data-only; instruction fetches trigger `bus_err`).
  - `0x5000_0000`: Debug signature register (`0x600D600D` = PASS).
  - Unmapped/invalid: 1-cycle bus-error responder (`mem_rdata=0`, sticky `bus_err`).
- **Accelerator Registers (`0x4000_0000` + offset):** Legacy `0x00–0x0C` (`OP_W0..3`), `0x10` (`OPCODE`), `0x14` (`CMD`: `1/2/4/8`), `0x18` (`STATUS`: bit 0 `DONE`, bit 1 sticky `PROTO_ERR`), `0x20–0x2C` (`RES_W0..3`), `0x30` (`FLAGS`: `[3:0]` OVF, `[7:4]` EXC, `[11:8]` UNF); Fast extensions `0x80–0x8C` (`FAST_A_W0..3`), `0x90–0x9C` (`FAST_B_W0..3`), `0xA0` (`FAST_EXEC`). See [`docs/programming_guide.md`](docs/programming_guide.md).

## 6. Optimizations: Iterative Divider & Fast MMIO

- **Iterative FP32 divider (`fp32_div_iterative`):** Reuses one restoring compare-subtract-shift stage over 26 cycles (`29` elapsed periods / `30` incl. edges for finite `FDIV`; `1` elapsed / `2` incl. for special cases), cutting divider generic cells by **`76.55%`** and SKY130 mapped cell area by **`74.48%`**. See [`docs/diagrams/diag_c_iter_divider.svg`](docs/diagrams/diag_c_iter_divider.svg).
- **Software-only vs Fast-MMIO separation (`Phase 5B.3`):**
  - Software-only inlining + opcode hoisting (`B → C`, unchanged Arch B HW): **`2.107×`–`2.177×`** fewer cycles at `N=256`.
  - Fast-MMIO direct-bank hardware (`C → D`, matched checked/discard policy): **`-855` cycles (`+5.6%`)** at `N=256`, crossing over by `N=16` (`N=4` is `+27` cycles slower).
  - Omitting `FLAGS` read (`D → E`, explicit result-only helpers): **`-470` cycles** identically on both Arch B and Arch C.
  - Note on flag policies: full single-vector APIs decode & return `FLAGS`; checked benchmark batch helpers read & discard `FLAGS`; result-only helpers omit only the `FLAGS` read while still checking `STATUS.PROTO_ERR` and `STATUS.DONE`.

## 7. Verification & Synthesis Summary

- **RTL & SoC Verification:** All Phase 2A–5B.3 directed, randomized, protocol, negative-trap, assembly smoke, and C firmware suites pass with `0` failures and `0` unexpected X/Z on monitored signals. Reset-aborted transaction invariants confirmed: `2,779=2,773+6` (`5B.1`), `227=226+1` (`5B.2`), `455=453+2` (`5B.3`). See [`docs/verification_guide.md`](docs/verification_guide.md).
- **SKY130 HD Technology Mapping & GLS (Phase 6):** All `13/13` mapped modules passed `check -assert` with `0` unmapped cells and `0` latches; `7/7` GLS suites passed (`13,236` total vectors, `0` X/Z: `counter4` `20`, `fp32_to_int32` `2,559`, `fp32_add_sub` `2,094`, `fp32_mul` `2,574`, `fp32_div_iterative` `2,571`, `fp32_div` `128`-vec subset, `unified_alu_opt` `3,290`).

## 8. Repository Structure

```text
rtl/                 Frozen Verilog-2001 arithmetic, vector, MMIO, Caravel wrapper, SoC RTL
rtl/optimized/       Phase 5B.2 & 5B.3 optimized ALUs, fast MMIO, and Mini-SoC tops
firmware/            Bare-metal RV32I startup, linker scripts, drivers, tests, benchmarks
tb/                  Self-checking testbenches & independent Python golden vector generators
docs/                Architecture docs, guides, diagrams, and paper comparison
physical/phase6/     SKY130 mapping scripts, netlists, GLS testbenches, standalone Makefile
reports/             Verification logs, benchmark CSVs, Phase 5C & Phase 6 reports/manifests
portfolio/           Resume, LinkedIn, interview prep, and live simulation demo guides
scripts/             Phase 5C evaluation and Phase 8 diagram generation scripts
# External dependencies (NOT bundled — fetch per THIRD_PARTY_NOTICES.md):
reference_upstream/  Upstream Caravel vector accelerator reference (Apache-2.0)
third_party/picorv32 Unmodified YosysHQ PicoRV32 core (ISC License)
```

## 9. Required Tools & Quick Reproduction

Verified toolchain: `iverilog 12.0` (`vvp`), `verilator 5.020`, `yosys 0.33` (`yosys-abc`), `riscv64-unknown-elf-gcc 13.2.0`, `python3 3.12.3` (stdlib only), `gtkwave`, GNU `make`, `git`.

```bash
# Standalone arithmetic & accelerator simulation (no external clones needed):
make int-alu
make vec-unified

# Full Mini-SoC / baseline / final-eval targets require fetching pinned external
# dependencies first (see THIRD_PARTY_NOTICES.md):
#   reference_upstream/   @ ec8196fc709a9a4744e3ed1dd65c2c6ab7187fbb
#   third_party/picorv32/ @ ef203c2b0a3fb793280f5114941416c425c5b461
make soc-smoke
make final-eval

# Phase 6 SKY130 mapping & GLS require placing SKY130 PDK files (see THIRD_PARTY_NOTICES.md):
make -f physical/phase6/Makefile.phase6 synth-sky130
make -f physical/phase6/Makefile.phase6 gls
```

> **Manifest note:** `reports/final_evaluation/artifact_integrity.sha256` and `reports/physical/phase6/phase6_artifact_integrity.sha256` are archived cryptographic records from the original full research workspace (before 5 Markdown files had local host paths converted to portable links and raw logs/PDK binaries were excluded; see [`STAGING_NOTES.md`](STAGING_NOTES.md)). They are not expected to pass verbatim in this lightweight publication copy.

Full step-by-step instructions: [`docs/reproduction_guide.md`](docs/reproduction_guide.md).  
Complete academic report: [`reports/final_project_report.md`](reports/final_project_report.md).

## 10. Known Limitations & Future Work

- **No physical PnR/sign-off:** STA (`opensta`/`openroad`), placement, CTS, routing, GDSII, DRC (`magic`/`klayout`), and LVS (`netgen`) were blocked on the `2.8 GiB` WSL host; no `Fmax`, physical power, or die area claims are made.
- **No FPGA or silicon:** Phase 7 (FPGA prototyping) is deferred; full `mini_soc_top_fast` ASIC implementation requires an SRAM macro and firmware boot loader rather than `$readmemh`.
- **Standalone Caravel wrapper only:** Full Caravel management-SoC co-simulation was not performed.
- **Arithmetic & benchmark scope:** Partial IEEE-754 subset (RNE/RTZ, merged `Exception`); `MUL_LO`/`DOT` speedups compare against RV32I software `__mulsi3` (no M-extension); `DOT` sums on CPU; `ADD`/`XOR` remain `< 1.0×` due to blocking single-word MMIO overhead.
- **Future work:** Full OpenLane 2 / LibreLane PnR on a `≥ 8–16 GiB` RAM host, OpenRAM SRAM macro + SPI boot loader, FPGA prototyping, posted/DMA MMIO transfers, and hardware dot-product reduction.

## 11. Research References & Upstream Attribution

1. *"Vector Accelerator Unit for Caravel"*, IEEE Embedded Systems Letters, vol. 16, no. 1, 2024, DOI: `10.1109/LES.2023.3267341`. Reference repository: `https://github.com/Baungarten-CINVESTAV/vector_accelerator_unit_for_caravel.git` @ `ec8196fc709a9a4744e3ed1dd65c2c6ab7187fbb` (Apache-2.0).
2. YosysHQ **PicoRV32**: `https://github.com/YosysHQ/picorv32` @ `ef203c2b0a3fb793280f5114941416c425c5b461` (ISC License).
3. SkyWater **SKY130 HD** Liberty (`sky130_fd_sc_hd__tt_025C_1v80.lib`): `The-OpenROAD-Project/OpenROAD-flow-scripts` @ `a0a81e028a051e8df9f52c947c507ae03c3646b9` (Apache-2.0).
4. SkyWater **SKY130 HD** functional Verilog models: `google/skywater-pdk-libs-sky130_fd_sc_hd` @ `ac7fb61f06e6470b94e8afdf7c25268f62fbd7b1` (Apache-2.0).

## 12. License

Original contributions authored for this project (RTL, firmware, testbenches, scripts, SVG diagrams, and documentation) are licensed under the **Apache License, Version 2.0** — see [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE).

- This license applies **only** to original contributions that the author has the rights to license.
- **Third-party and upstream-derived files are NOT relicensed** and remain under their respective upstream licenses and copyright notices — see [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md):
  - `rtl/caravel/user_defines.v` and `rtl/caravel/user_project_wrapper.v` — modified from Efabless Corporation Caravel templates (Apache-2.0).
  - `reference_upstream/` (not bundled) — Apache License 2.0.
  - `third_party/picorv32/` (not bundled) — ISC License (`Copyright 2015 - 2021 Claire Xenia Wolf`).
  - SkyWater SKY130 HD Liberty & Verilog models (not bundled) — Apache License 2.0.
- The copyrighted IEEE reference paper PDF (`DOI: 10.1109/LES.2023.3267341`) is excluded from this repository.
