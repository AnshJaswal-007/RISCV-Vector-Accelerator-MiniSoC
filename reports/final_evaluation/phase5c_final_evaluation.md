# Phase 5C — Final Comparative Evaluation, Audit & Architecture Freeze

## 1. Executive Summary

This report consolidates and independently audits all verified functional,
structural, latency, and benchmark results across Phases 1 through 5B.3 for
three independently preserved PicoRV32 Mini-SoC vector accelerator
architectures. **All functional RTL, firmware, golden vectors, testbenches,
archived CSVs/logs/VCDs, and both upstream repositories remain strictly frozen
and unmodified.**

`make final-eval` exited with code **`0`**, validating:
- Both upstream repositories clean at exact pinned commits.
- **`117` frozen project artifacts** recorded in [`artifact_integrity.sha256`](artifact_integrity.sha256) (verified via `sha256sum -c`).
- **`12` synthesis records** audited directly from archived Yosys 0.33 `.stat.txt`/`.yosys.log`/`.ltp.txt` files.
- **`96` benchmark rows** (`16` Phase 4E.2 + `80` Phase 5B.3) audited for raw trial medians, CPE, speedup vs own CPU median, cycle reduction, and exact suite-level MMIO counts.
- **`27` verification-evidence entries** covering every completed phase and reset-aborted transaction invariant.
- **`8` valid pure-SVG research figures** generated using only the Python 3.12 standard library.

---

## 2. Three Preserved Architectures

| Feature | Architecture A — Original (`4C`/`4D`) | Architecture B — Iterative Opt (`5B.2`) | Architecture C — Fast-MMIO (`5B.3`) |
| --- | --- | --- | --- |
| Top modules | `unified_alu.v`, `vector_unified_alu.v`, `vector_accel_mmio.v`, `mini_soc_top.v` | `unified_alu_opt.v`, `vector_unified_alu_opt.v`, `vector_accel_mmio_opt.v`, `mini_soc_top_opt.v` | `vector_accel_mmio_fast.v`, `mini_soc_top_fast.v` (reuses `vector_unified_alu_opt.v`) |
| FP32 Divider | 4× unrolled combinational `fp32_div.v` | 4× independent `fp32_div_iterative.v` | 4× independent `fp32_div_iterative.v` |
| SIMD / Opcodes | 4× 32-bit lanes (128-bit), opcodes `0..15` | 4× 32-bit lanes (128-bit), opcodes `0..15` | 4× 32-bit lanes (128-bit), opcodes `0..15` |
| MMIO Interface | Legacy `0x00..0x30` (18 tx/vec) | Legacy `0x00..0x30` (18 orig / 17+ swopt / 16+ res) | Legacy + direct A/B banks `0x80..0x9C`, masks, `FAST_EXEC` `0xA0` (15 chk / 14 res) |
| Reset Strategy | Async-reset accel + sync SoC | Unified active-high sync reset | Unified active-high sync reset |
| CPU / Memory | PicoRV32 `RV32I` (no M-ext, no C/IRQ/PCPI), `16 KiB` RAM (`0x0000_0000..3FFF`), Accel `0x4000_0000..00FF`, Debug sig `0x5000_0000` | Identical | Identical |

**Opcode Map (identical across A, B, C):** `0=FADD`, `1=FMUL`, `2=FDIV`, `3=FSUB`, `4=OR`, `5=AND`, `6=XOR`, `7=SLL`, `8=SRA`, `9=FCVT` (FP32→signed INT32, RTZ), `10=NOT`, `11=ADD` (Overflow=unsigned carry), `12=SUB`, `13=MUL_HI`, `14=MUL_LO`, `15=RESERVED` (returns zero & zero flags). FP32 arithmetic uses RNE, canonical qNaN `32'h7FC00000`, merged `Exception` (invalid/sNaN/div-by-zero), and tininess-after-rounding `Underflow`.

**Note on Caravel wrapper:** [`rtl/caravel/user_project_wrapper.v`](../../rtl/caravel/user_project_wrapper.v) is a **standalone** Caravel-compatible LA+GPIO wrapper (Wishbone unsupported, tied to zero) — distinct from the PicoRV32 Mini-SoC. No full Caravel processor integration is claimed.

---

## 3. Uniform Synthesis Comparison (Yosys 0.33)

Source: [`final_synthesis_comparison.csv`](final_synthesis_comparison.csv) — all `techmap` runs executed identical pass order (`hierarchy -check -top TOP; proc; opt; check -assert; fsm; opt; memory; opt; techmap; opt; stat; check -assert`).

| Arch | Module | Flow | Total Cells | Comb Cells | FFs | Latches | Flat `ltp` | Child `integer_alu` | CPU (s) | Peak MB |
| --- | --- | --- | ---: | ---: | ---: | ---: | --- | ---: | ---: | ---: |
| A | `fp32_div` | techmap | `10,701` | `10,701` | `0` | `0` | `477` (flat) | N/A | `6.65` | `83.68` |
| B | `fp32_div_iterative` | techmap | `2,509` | `2,312` | `197` | `0` | `53` (flat) | N/A | `2.01` | `34.55` |
| A | `unified_alu` | techmap | `28,366` | `28,366` | `0` | `0` | `486` (flat) | `8,302` | `21.14` | `190.35` |
| B | `unified_alu_opt` | techmap | `20,462` | `20,223` | `239` | `0` | `137` (flat) | `8,302` | `11.41` | `153.75` |
| A | `vector_unified_alu` | techmap | `113,723` | `113,467` | `256` | `0` | N/A (hier.) | `8,302` | `14.59` | `190.82` |
| B | `vector_unified_alu_opt` | techmap | `85,933` | `84,430` | `1,503` | `0` | N/A (hier.) | **`8,913`** | `11.64` | `160.23` |
| A | `vector_accel_mmio` | techmap | `114,780` | `114,213` | `567` | `0` | N/A (hier.) | `8,239` | `15.31` | `194.35` |
| B | `vector_accel_mmio_opt` | techmap | **`84,599`** | `82,784` | `1,815` | `0` | N/A (hier.) | `8,239` | `12.55` | `166.89` |
| C | `vector_accel_mmio_fast` | techmap | **`85,886`** | `83,802` | `2,084` | `0` | N/A (hier.) | `8,239` | `13.22` | `170.94` |
| A | `mini_soc_top` | coarse | `3,265` | — | — | `0` | — | `24` (coarse) | `2.57` | `43.88` |
| B | `mini_soc_top_opt` | coarse | `3,422` | — | — | `0` | — | `24` (coarse) | `2.70` | `44.50` |
| C | `mini_soc_top_fast` | coarse | `3,523` | — | — | `0` | — | `24` (coarse) | `3.73` | `45.68` |

- **Verified SoC invariants:** `mini_soc_top_opt` and `mini_soc_top_fast` each contain exactly **`4` `fp32_div_iterative`**, **`0` `fp32_div`**, **`1` accelerator**, and **`2` preserved memories** (`132,096` bits total: `16 KiB` RAM + `32×32` `cpuregs`), with `0` check problems.
- **Child-module mapping discrepancy documented transparently:** Across identical Yosys 0.33 command flows, `integer_alu` mapped to `8,302` cells (`unified_alu`, `vector_unified_alu`, `unified_alu_opt`), `8,239` cells (`vector_accel_mmio`, `vector_accel_mmio_opt`, `vector_accel_mmio_fast`), and `8,913` cells (`vector_unified_alu_opt`, `+674` cells/lane × `4 = +2,696` cells). Non-verbose Yosys logs do **not** establish why `techmap`/`maccmap` differed, so no internal cause is invented.
- **Log-vs-prior-CSV timing discrepancy resolved:** Earlier CSVs listed slightly different wall/user CPU times (`vector_accel_mmio_opt`: `13.13 s` vs final log `12.55 s`; `vector_accel_mmio_fast`: `13.18 s` / `170.85 MB` vs final log `13.22 s` / `170.94 MB`). `final_synthesis_comparison.csv` reads **directly** from the final archived `.yosys.log` lines.

---

## 4. VCD-Verified Latency Summary

Source: [`final_latency_comparison.csv`](final_latency_comparison.csv) (`10 ns` simulation clock; zero pre/post-NBA `global_cycle` offset).

| Module | Operation | Elapsed Periods (`accept → valid`) | Inclusive Rising Edges | Handshake (no BP) | Initiation Interval |
| --- | --- | ---: | ---: | ---: | --- |
| `fp32_div_iterative` | Special / Finite FDIV | `1` / `29` | `2` / `30` | `2` / `30` | `3..35` |
| `unified_alu_opt` | Non-FDIV / Special / Finite | `0` / `2` / `30` | `1` / `3` / `31` | `1` / `3` / `31` | `2` / `4` / `32` |
| `vector_unified_alu_opt` | Non-FDIV / All-spec / Fin-or-mix | `1` / `3` / `31` | `2` / `4` / `32` | `2` / `4` / `32` | `3` / `5` / `33` |
| `vector_accel_mmio_opt` | R/W / LOAD / EXEC (NF/Spec/Fin) | `0` / `1` / `3` / `5` / `33` | `1` / `2` / `4` / `6` / `34` | `1` / `2` / `4` / `6` / `34` | `+1` (no-gap) |
| `vector_accel_mmio_fast` | Reject / `FAST_EXEC` (NF/Spec*/Fin) | `0` / `5` / `7*` / `35` | `1` / `6` / `8*` / `36` | `1` / `6` / `8*` / `36` | `+1` (no-gap) |

*\*Derived (`+2` cycles for `ST_FAST_LOAD_A→B` over legacy all-special `FDIV`).* Early special-case lanes finish sooner than finite lanes (26 restoring iterations) and are buffered independently inside `vector_unified_alu_opt.done_mask_q` until all 4 lanes finish atomically.

---

## 5. Final Benchmark Comparison (`N = 256` & Trade-Offs)

Source: [`final_performance_comparison.csv`](final_performance_comparison.csv) (`96` audited rows). Flag policy terminology:
- **Policy A (`decoded`):** `STATUS` checked + `FLAGS` read, decoded & returned (`A_4E2_ORIG`, `B_5B2_ORIG`).
- **Policy B (`read/discard`):** `STATUS` checked + `FLAGS` read and discarded in batch benchmark (`C_5B2_SWOPT_CHK`, `D_5B3_FAST_CHK`).
- **Policy C (`omitted`):** `STATUS` checked + `FLAGS` read intentionally omitted (`E_5B2_SWOPT_RES`, `E_5B3_FAST_RES`).

| Kernel (`N=256`) | Config | Policy | Own CPU Median | ACC Median | ACC CPE | Speedup (Own CPU) | vs `4E.2` | vs `B` | Tx/Vec |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `ADD` | `A_4E2_ORIG` | A | `11,325` | `33,796` | `132.02` | `0.335×` | `1.000×` | — | `18.00` |
| `ADD` | `B_5B2_ORIG` | A | `11,325` | `33,924` | `132.52` | `0.334×` | `0.996×` | `1.000×` | `18.00` |
| `ADD` | `C_5B2_SWOPT_CHK` | B | `11,339` | `16,096` | `62.88` | `0.704×` | `2.100×` | `2.108×` | `17.02` |
| `ADD` | `E_5B2_SWOPT_RES` | C | `11,339` | `15,626` | `61.04` | `0.726×` | `2.163×` | `2.171×` | `16.02` |
| `ADD` | `D_5B3_FAST_CHK` | B | `11,339` | `15,241` | `59.54` | `0.744×` | `2.217×` | `2.226×` | `15.00` |
| `ADD` | `E_5B3_FAST_RES` | C | `11,339` | `14,771` | `57.70` | `0.768×` | `2.288×` | `2.297×` | `14.00` |
| `XOR` | `D_5B3_FAST_CHK` | B | `11,346` | `15,241` | `59.54` | `0.744×` | `2.217×` | `2.226×` | `15.00` |
| `XOR` | `E_5B3_FAST_RES` | C | `11,346` | `14,771` | `57.70` | `0.768×` | `2.288×` | `2.297×` | `14.00` |
| `MUL_LO` | `B_5B2_ORIG` | A | `242,844` | `33,902` | `132.43` | `7.163×` | `0.996×` | `1.000×` | `18.00` |
| `MUL_LO` | `C_5B2_SWOPT_CHK` | B | `242,844` | `16,093` | `62.86` | `15.090×` | `2.099×` | `2.107×` | `17.02` |
| `MUL_LO` | `D_5B3_FAST_CHK` | B | `242,844` | `15,238` | `59.52` | **`15.937×`** | `2.216×` | `2.225×` | `15.00` |
| `MUL_LO` | `E_5B3_FAST_RES` | C | `242,844` | `14,768` | `57.69` | **`16.444×`** | `2.287×` | `2.296×` | `14.00` |
| `DOT` | `B_5B2_ORIG` | A | `241,049` | `32,907` | `128.54` | `7.325×` | `0.996×` | `1.000×` | `18.00` |
| `DOT` | `C_5B2_SWOPT_CHK` | B | `241,049` | `15,114` | `59.04` | `15.949×` | `2.169×` | `2.177×` | `17.02` |
| `DOT` | `D_5B3_FAST_CHK` | B | `241,049` | `14,259` | `55.70` | **`16.905×`** | `2.299×` | `2.308×` | `15.00` |
| `DOT` | `E_5B3_FAST_RES` | C | `241,049` | `13,789` | `53.86` | **`17.481×`** | `2.377×` | `2.386×` | `14.00` |

**Key Trade-Offs (A–K):**
- **Software vs hardware attribution:** Inline volatile access + opcode hoisting + reduced call overhead (`B → C`) accounts for **`~17,800` cycles saved (`2.11×`–`2.18×`)** at `N=256`. Fast-MMIO hardware (`C → D`, matched policy B) adds **`855` cycles (`+5.6%`)**. Omitting `FLAGS` (`D → E`) saves exactly **`470` cycles** identically on both Arch B and Arch C.
- **Crossover:** At `N=4`, `D_5B3_FAST_CHK` (`562` cyc) is `27` cycles slower than `C_5B2_SWOPT_CHK` (`535` cyc) due to `ST_FAST_LOAD_A→B` and register spill; crossover is reached by **`N=16`** (`1,261 < 1,276`).
- **Low-intensity workloads (`ADD`/`XOR`):** Remain **`< 1.0×` vs scalar RV32I** (`0.744×`/`0.768×`) because single-word valid/ready MMIO transfer costs `57.7–59.5` cycles/element vs `44.3` for scalar CPU `ADD`/`XOR`.
- **CSV note:** Suite-level columns (`suite_total_fetches`, `suite_total_ram_r/w`, `suite_meas_mmio_r/w/total`) repeat per suite in `reports/benchmark/phase5b3/benchmark_results.csv` and **must not be summed across rows**.

---

## 6. Verification Evidence Matrix Summary

Full 27-entry matrix: [`verification_evidence.csv`](verification_evidence.csv).

- **All Phase 2A–5B.3 tests PASS with `0` failures and `0` unexpected X/Z** (heterogeneous vector, protocol, firmware, and benchmark counts are intentionally **not** summed into a single coverage percentage).
- **Reset-aborted transaction accounting (verified from logs):**
  - Phase 5B.1 `fp32_div_iterative`: `2,779` accepted = `2,773` completed + `6` reset-aborted (`0` diff vs comb).
  - Phase 5B.2 `vector_accel_mmio_opt`: `227` dispatched = `226` completed + `1` reset-aborted (lines 335–339).
  - Phase 5B.3 `vector_accel_mmio_fast`: `455` accepted = `453` completed + `2` reset-aborted.
- **Baselines (`reference_upstream`) intentionally reproduce documented upstream bugs:** Phase 1 ALU (`54/68`, `14` repro bugs), `Top_Module_4_ALU` (`21/26`, `5` repro `iCE=0` bugs), Phase 3A FP (`32/80`, `33` repro, `12` spec diffs, `3` unexpected).

---

## 7. Generated Research Figures (`reports/final_evaluation/figures/`)

1. [`fig1_generic_cell_comparison.svg`](figures/fig1_generic_cell_comparison.svg) — Generic cell counts & FF breakdown across Arch A, B, C.
2. [`fig2_divider_comparison.svg`](figures/fig2_divider_comparison.svg) — Combinational vs iterative FP32 divider cells & flat `ltp`.
3. [`fig3_execution_cycles.svg`](figures/fig3_execution_cycles.svg) — CPU vs accelerator cycles (`log` scale, `N=4..256`).
4. [`fig4_speedup_vs_length.svg`](figures/fig4_speedup_vs_length.svg) — Speedup vs vector length with `1.0×` break-even line.
5. [`fig5_mmio_transactions.svg`](figures/fig5_mmio_transactions.svg) — Exact MMIO write/read counts per 4-lane vector.
6. [`fig6_isolated_improvements.svg`](figures/fig6_isolated_improvements.svg) — Isolated SW-only, fast-MMIO HW, and `FLAGS`-omission savings.
7. [`fig7_architecture_block_diagram.svg`](figures/fig7_architecture_block_diagram.svg) — PicoRV32 Mini-SoC comparing Arch A, B, and C.
8. [`fig8_mixed_fdiv_sequence.svg`](figures/fig8_mixed_fdiv_sequence.svg) — Exact VCD timing sequence of CPU-driven mixed `FDIV` via `FAST_EXEC`.

---

## 8. Companion Deliverables & Freeze Status

- [`claims_and_limitations.md`](claims_and_limitations.md)
- [`reproducibility.md`](reproducibility.md)
- [`artifact_integrity.sha256`](artifact_integrity.sha256)
- [`scripts/phase5c_eval.py`](../../scripts/phase5c_eval.py)

**Architecture freeze confirmed.** No Phase 6 started, no software installed, no OpenLane/FPGA/ASIC run, and nothing published or pushed to GitHub. Stopping for independent user review.
