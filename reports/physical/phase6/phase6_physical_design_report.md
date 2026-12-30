# Phase 6 Report — Resource-Constrained SKY130 Technology-Mapped Synthesis, GLS & Physical Implementation Feasibility

**Date:** `2026-12-30`  
**Project:** `~/VLSI_Projects/04_Research_Mini_SoC`  
**Frozen Architecture:** Architecture C (`mini_soc_top_fast`, `vector_accel_mmio_fast`, `vector_unified_alu_opt`, `unified_alu_opt`, `fp32_div_iterative`, unmodified PicoRV32 `RV32I`, `16 KiB` RAM)

---

## 1. Executive Summary

Under the user-approved **Route C + SKY130 HD behavioral Verilog** plan (zero `sudo`, Docker, Nix, or system-package installations on a `2.8 GiB` WSL machine), Phase 6 achieved:

1. **Genuine SKY130 HD technology-mapped synthesis (`13 / 13 PASS`):** Every Priority 0–4 module — including `fp32_div`, `fp32_div_iterative`, `unified_alu`, `unified_alu_opt`, `vector_unified_alu_opt`, and **all three MMIO top architectures (Arch A, B, and C)** — mapped cleanly onto the official SkyWater `sky130_fd_sc_hd__tt_025C_1v80.lib` (`1.80 V`, `25 °C`, Apache-2.0) with **`0` unmapped cells, `0` latches, and `0` `check -assert` problems**.
2. **SKY130 mapped-netlist gate-level simulation (GLS) (`7 / 7 PASS`):** Simulated mapped netlists directly against the pinned official `google/skywater-pdk-libs-sky130_fd_sc_hd` functional Verilog models (`4` UDPs, `69` base/sized cells) and existing independent golden vectors — **`0` arithmetic mismatches and `0` unexpected X/Z**:
   - `counter4` (Phase 6A validation): **`20 / 20 PASS`**
   - `fp32_to_int32`: **`2,559 / 2,559 PASS`**
   - `fp32_add_sub`: **`2,094 / 2,094 PASS`**
   - `fp32_mul`: **`2,574 / 2,574 PASS`**
   - `fp32_div_iterative`: **`2,571 / 2,571 PASS`** (`18 s`, full Phase 3E sweep)
   - `fp32_div` (combinational): **`128 / 128 PASS`** (subset; `24.5 s` — full `2,571` estimated `~490 s` in `iverilog`)
   - `unified_alu_opt`: **`3,290 / 3,290 PASS`** (`16 / 16` opcodes, `op_cov=0xFFFF`, `17 s`)
3. **Highest Physical-Design Milestone Reached:** **Genuine SKY130 standard-cell technology mapping + mapped-netlist functional GLS** (pre-layout, pre-STA, pre-PnR).
4. **Honest Tool Blockers Documented:** STA (`opensta`/`openroad`), floorplanning, placement, CTS, routing, GDSII, DRC (`magic`/`klayout`), and LVS (`netgen`) are **`BLOCKED`** because OpenLane 2 (`8 GiB` RAM minimum, `~5–6 GB` download, `~20 GB` disk) and OpenROAD/OpenSTA are not installed or available in Ubuntu 24.04 default apt.
5. **Full Mini-SoC (`mini_soc_top_fast`) Deferred:** `rtl/soc/mini_soc_ram.v` uses simulation-only `$readmemh` initialization inside `` `ifndef SYNTHESIS `` and has no SKY130 SRAM macro available; it was **not** flattened into flip-flops or gates.

---

## 2. Headline SKY130 HD Results (`tt_025C_1v80`, `1.80 V`, `25 °C`)

Source: [`technology_mapped_synthesis.csv`](technology_mapped_synthesis.csv) (`+strash;dretime;map` uniform ABC script across all 13 modules; Yosys `0.33` + `yosys-abc`; Liberty SHA-256 `ec0e1067a35c8bf20b11e58d1e8ac53326067e4dac84a125cc1b917a3518d0d9`).

| Priority | Module | Std Cells | Comb | Seq (FF) | Mapped Cell Area (µm²) | Delta vs Baseline | Peak Mem (MB) | Wall (s) | Unmapped / Latch |
| --- | --- | ---: | ---: | ---: | ---: | --- | ---: | ---: | --- |
| P0_val | `counter4` | `29` | `25` | `4` | `188.931` | — | `38.15` | `0.90` | `0` / `0` |
| P1 | `fp32_div` (comb) | `13,507` | `13,507` | `0` | `67,813.789` | baseline | `82.89` | `6.76` | `0` / `0` |
| P1 | **`fp32_div_iterative`** | **`2,911`** | `2,714` | `197` | **`17,302.845`** | **`-74.48%` area** (`-50,510.9 µm²`) / `-78.45%` cells | `46.40` | `2.54` | `0` / `0` |
| P2 | `fp32_to_int32` | `1,107` | `1,107` | `0` | `5,537.811` | — | `40.55` | `1.30` | `0` / `0` |
| P2 | `fp32_add_sub` | `2,569` | `2,569` | `0` | `12,613.347` | — | `44.54` | `2.13` | `0` / `0` |
| P2 | `fp32_mul` | `7,504` | `7,504` | `0` | `40,194.800` | — | `58.89` | `3.90` | `0` / `0` |
| P2 | `integer_alu` | `12,934` | `12,934` | `0` | `68,080.294` | — | `76.79` | `4.36` | `0` / `0` |
| P3 | `unified_alu` (Arch A) | `29,641` | `29,641` | `0` | `159,340.320` | baseline | `232.87` | `19.81` | `0` / `0` |
| P3 | **`unified_alu_opt`** (Arch B) | **`22,161`** | `21,922` | `239` | **`123,748.685`** | **`-22.34%` area** (`-35,591.6 µm²`) | `174.77` | `15.84` | `0` / `0` |
| P4 | `vector_unified_alu_opt` | `91,187` | `89,684` | `1,503` | `512,780.547` | — | `674.77` | `62.13` | `0` / `0` |
| P4_cmp | `vector_accel_mmio` (Arch A) | `121,253` | `120,686` | `567` | **`660,554.774`** | baseline | `875.97` | `87.04` | `0` / `0` |
| P4_cmp | **`vector_accel_mmio_opt`** (Arch B) | **`92,576`** | `90,761` | `1,815` | **`526,319.782`** | **`-20.32%` area** (`-134,235.0 µm²`) | `709.09` | `64.11` | `0` / `0` |
| P4 | **`vector_accel_mmio_fast`** (Arch C) | **`94,375`** | `92,291` | `2,084` | **`539,974.128`** | **`-18.25%`** vs A; **`+2.59%`** (`+13,654.3 µm²`) vs B | `720.78` | `67.31` | `0` / `0` |

> **Important area qualification:** All `µm²` values above are **pre-layout standard-cell area only** (sum of Liberty cell areas). They exclude wire routing, clock tree buffers, tapcells, filler cells, power-delivery network (PDN), SRAM macro, and I/O padring.

### Generic Cells (Phase 5C) vs SKY130 Mapped Area (Phase 6)
- `fp32_div → fp32_div_iterative`: `-76.55%` generic cells (`10,701 → 2,509`) vs **`-74.48%` SKY130 mapped cell area** (`67,813.8 → 17,302.8 µm²`).
- `vector_accel_mmio → vector_accel_mmio_opt`: `-26.29%` generic cells vs **`-20.32%` SKY130 mapped cell area** (reflecting the true silicon cost of `1,248` added sequential flip-flops relative to multi-input combinational cells!).
- `vector_accel_mmio_opt → vector_accel_mmio_fast`: `+1.52%` generic cells vs **`+2.59%` SKY130 mapped cell area** (`+13,654.3 µm²`, driven by `+269` FFs for the direct A/B banks and fresh masks).

### Documented Experimental Failures / Timeouts Preserved
- **Initial `abc -D 10000` run:** Successfully mapped `counter4` (`138.883 µm²`), `fp32_div_iterative` (`13,993.421 µm²`), `fp32_to_int32` (`4,245.322 µm²`), `fp32_add_sub` (`8,100.269 µm²`), `fp32_mul` (`28,731.306 µm²`), `integer_alu` (`43,355.331 µm²`), and `unified_alu_opt` (`99,236.426 µm²`), **but timed out after `420 s`** inside ABC on the 477-level unrolled `fp32_div` cone (and was halted on `unified_alu`). Preserved as evidence in `reports/physical/phase6/logs/fp32_div.abc_D10000_timeout.log` and `unified_alu.abc_D10000_stopped.log`. Switching to the uniform script `+strash;dretime;map` completed all 13 modules cleanly with apples-to-apples comparability.
- **Note on `yosys_warnings = 234`:** Every SKY130 synthesis log reports `234` Liberty reader warnings (`skipping sequential/complex cell ...` inside `sky130_fd_sc_hd__tt_025C_1v80.lib` — normal Yosys `read_liberty` behavior for cells not used by ABC). `check -assert` reported **`0` problems** on every single module.
- **Note on `seq_area_um2 = 0.000` in CSV:** Yosys's `stat -liberty` line `"of which used for sequential elements"` only prints when Yosys recognizes internal `$_DFF*` cells; after `dfflibmap`, flip-flops are SKY130 Liberty instances (`sky130_fd_sc_hd__dfxtp_1` / `dfrtp_1`), so `seq_cells` (`4`, `197`, `239`, `1,503`, `1,815`, `2,084`, `567`) gives the exact flip-flop counts.

---

## 3. Final Module-by-Module Physical-Design Status Table

Source: [`physical_design_results.csv`](physical_design_results.csv).

| Module | Tech Map | GLS Sim | STA | Floorplan | Placement | CTS | Routing | GDSII | DRC | LVS |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `counter4` | **PASS** | **PASS** (`20/20`) | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| `fp32_div_iterative` | **PASS** | **PASS** (`2571/2571`) | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| `fp32_div` | **PASS** | **PASS** (`128/128` subset) | BLOCKED | BLOCKED | BLOCKED | N/A | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| `fp32_to_int32` | **PASS** | **PASS** (`2559/2559`) | BLOCKED | BLOCKED | BLOCKED | N/A | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| `fp32_add_sub` | **PASS** | **PASS** (`2094/2094`) | BLOCKED | BLOCKED | BLOCKED | N/A | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| `fp32_mul` | **PASS** | **PASS** (`2574/2574`) | BLOCKED | BLOCKED | BLOCKED | N/A | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| `integer_alu` | **PASS** | NOT RUN | BLOCKED | BLOCKED | BLOCKED | N/A | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| `unified_alu_opt` | **PASS** | **PASS** (`3290/3290`) | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| `unified_alu` | **PASS** | NOT RUN | BLOCKED | BLOCKED | BLOCKED | N/A | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| `vector_unified_alu_opt` | **PASS** | NOT RUN | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| `vector_accel_mmio_fast` | **PASS** | NOT RUN | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| `vector_accel_mmio_opt` | **PASS** | NOT RUN | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| `vector_accel_mmio` | **PASS** | NOT RUN | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| `mini_soc_top_fast` | NOT RUN | NOT RUN | NOT RUN | NOT RUN | NOT RUN | NOT RUN | NOT RUN | NOT RUN | NOT RUN | NOT RUN |

---

## 4. Full Mini-SoC Physical Restriction (`mini_soc_top_fast`)

- `rtl/soc/mini_soc_ram.v` implements a `4,096 × 32-bit` (`16 KiB`) synchronous RAM using `$readmemh` inside `` `ifndef SYNTHESIS ``.
- A manufactured ASIC **cannot** be initialized via `$readmemh` and requires either a genuine **SKY130 SRAM macro** (e.g., OpenRAM `sky130_sram_2kbyte` / `16kbyte` — unavailable here) plus a firmware bootloader/SPI/flash interface.
- Flattening `16 KiB` RAM into flip-flops would distort area/power and exceed the `2.8 GiB` WSL host budget; therefore full-SoC physical implementation is properly deferred.

---

## 5. Generated Figures (`reports/physical/phase6/figures/`)

1. [`fig1_sky130_area_comparison.svg`](figures/fig1_sky130_area_comparison.svg) — SKY130 HD mapped cell area (`µm²`): Arch A vs B vs C.
2. [`fig2_sky130_divider_area.svg`](figures/fig2_sky130_divider_area.svg) — `fp32_div` vs `fp32_div_iterative` area & cell count.
3. [`fig3_sky130_module_breakdown.svg`](figures/fig3_sky130_module_breakdown.svg) — Arithmetic module area breakdown (`µm²`).
4. [`fig4_generic_vs_sky130_cells.svg`](figures/fig4_generic_vs_sky130_cells.svg) — Generic Yosys cells vs SKY130 HD mapped standard cells.

---

## 6. Companion Deliverables & Integrity Gate

- [`environment_audit.md`](environment_audit.md)
- [`toolchain_versions.md`](toolchain_versions.md)
- [`technology_mapped_synthesis.csv`](technology_mapped_synthesis.csv)
- [`timing_comparison.csv`](timing_comparison.csv)
- [`physical_design_results.csv`](physical_design_results.csv)
- [`verification_evidence.csv`](verification_evidence.csv)
- [`reproducibility.md`](reproducibility.md)
- [`phase6_artifact_integrity.sha256`](phase6_artifact_integrity.sha256)
- [`physical/phase6/Makefile.phase6`](../../../physical/phase6/Makefile.phase6)
- `physical/phase6/netlists/*.sky130.mapped.v` (`13` real SKY130 netlists)

**Note on manual screenshots:** Because PnR/DEF/ODB/GDSII tools are unavailable, no layout screenshot instructions are requested. All GLS tests ran cleanly without VCD generation; exact reproduction commands are listed in [`reproducibility.md`](reproducibility.md).

**No Phase 7 (FPGA) or Phase 8 (documentation/publishing) started.** Stopping for independent user and ChatGPT review.
