# Research Paper Comparison & Attribution

## 1. Reference Research Paper

- **Title:** *"Vector Accelerator Unit for Caravel"*
- **Publication:** *IEEE Embedded Systems Letters*, vol. 16, no. 1, 2024
- **DOI:** `10.1109/LES.2023.3267341`
- **Local reference PDF metadata:** Verified from `docs/reference/Vector_Accelerator_Unit_for_Caravel.pdf` (`/Subject: IEEE Embedded Systems Letters;2024;16;1;10.1109/LES.2023.3267341`). *(Author names are intentionally omitted rather than inferred because they are not exposed in the PDF metadata dictionary.)*
- **Upstream reference repository:** `https://github.com/Baungarten-CINVESTAV/vector_accelerator_unit_for_caravel.git`, commit `ec8196fc709a9a4744e3ed1dd65c2c6ab7187fbb`, Apache License 2.0 (preserved unmodified under `reference_upstream/`).

## 2. Original Caravel Vector Accelerator Architecture

The original paper addressed adding 4-lane parallel integer and floating-point computation to the **Efabless Caravel** user-project template (`caravel-lite` `mpw-8a`) whose management RISC-V processor lacks hardware multiplication, division, and floating-point support:

- **Four-ALU concept:** Four 32-bit ALU instances operating on packed 128-bit operand registers (`A`, `B`) with a shared 4-bit opcode (SIMD execution).
- **Communication interface:** 128-bit operand input and result output via Caravel **Logic Analyzer (LA)** probes (`la_data_in[127:0]`, `la_data_out[127:0]`), with opcode, clock, reset, enable, operand-select, and flag signals mapped to **GPIO** pins (`io_in`, `io_out`).
- **Published evaluation context:** Targeted the full Caravel chip template with OpenLane RTL-to-GDSII flow (`18.02%` reported user-project area in the upstream README).
- **Observed upstream RTL limitations (verified locally in Phases 1 & 3A):**
  - Implicit wires in `Addition_Subtraction.v:43,44,67` causing elaboration errors under `` `default_nettype none ``.
  - `iCE=0` bug in `Top_Module_4_ALU` overwriting register `B` with register `A`.
  - Integer ALU mismatches (reproduced `14/68` failures in Phase 1).
  - Floating-point bugs including exact-cancellation handling, multiplier zero detection, broken FP-to-integer conversion, and disabled division (`33` reproduced bugs, `12` specification diffs, and `3` unexpected failures across `80` Phase 3A tests).
  - Fixed GPIO 0–4 collision on flag outputs and undriven Wishbone/interrupt outputs in the wrapper.

## 3. Side-by-Side Comparison

| Dimension | Original Paper / Upstream Reference | This Project (`04_Research_Mini_SoC`) |
| --- | --- | --- |
| **Processor** | Caravel management core (VexRiscv, `mpw-8a`) | Unmodified YosysHQ **PicoRV32** (`RV32I`, no M/C/IRQ/PCPI) |
| **System Wrapper** | Caravel `user_project_wrapper` (LA + GPIO) | Custom **PicoRV32 Mini-SoC** (`16 KiB` RAM + MMIO) + separate standalone Caravel-compatible wrapper (`Phase 4B`) |
| **Bus / Interface** | LA (`128b`) + external GPIO pins | Native PicoRV32 valid/ready MMIO (`0x4000_0000–00FF`), legacy + fast operand banks (`0x80–0xA0`) |
| **ALU Lanes** | 4 × 32-bit (128-bit SIMD) | 4 × 32-bit (128-bit SIMD), preserved |
| **FP32 Division** | Disabled in upstream ALU | Working restoring divider: combinational (`fp32_div`) **and** 26-cycle iterative (`fp32_div_iterative`) |
| **Arithmetic Verification** | Upstream Caravel DV (sparse checkout locally) | Independent Python exact-rational golden models (`fractions.Fraction`), directed + randomized tests |
| **Firmware** | Missing in local sparse checkout | Complete bare-metal RV32I assembly smoke + C driver (`vector_accel`, `vector_accel_fast`) + 16-op suites |
| **Optimization Evaluation** | Single published design | Controlled comparison across Arch A (orig), Arch B (iterative div), Arch C (fast MMIO), and SW-only vs HW vs flag policy |
| **Synthesis / Physical** | Full Caravel OpenLane RTL-to-GDSII | Yosys `0.33` generic + SKY130 HD Liberty mapping + functional GLS (PnR/GDSII/DRC/LVS/STA blocked on `2.8 GiB` WSL) |

## 4. Why Direct Metric Comparisons Are Invalid

1. **Performance:** Our speedup numbers (`15.937×–17.481×` for `MUL_LO`/`DOT` at `N=256`, `0.744×–0.768×` for `ADD`/`XOR`) are measured against an **RV32I PicoRV32 software `__mulsi3` baseline** over a blocking 32-bit MMIO bus. They must **not** be directly compared against Caravel VexRiscv cycle counts or physical wall-clock times.
2. **Area:** All reported `µm²` reductions (`-74.48%` divider, `-18.25%` final fast-MMIO accelerator) compare **this project's own SKY130 mapped standard-cell area** (`tt_025C_1v80`, pre-layout) against this project's own Arch A baseline — **not** against the paper's published post-PnR Caravel chip area percentage (`18.02%`).

## 5. Attribution: Reused Upstream vs Project Contributions

- **Reused upstream (unmodified):**
  - `reference_upstream/` — *"Vector Accelerator Unit for Caravel"* reference RTL (Apache-2.0, kept strictly read-only).
  - `third_party/picorv32/` — YosysHQ PicoRV32 processor core (ISC License, unmodified).
  - Official SkyWater `sky130_fd_sc_hd` Liberty and functional Verilog models (Apache-2.0).
- **Newly developed in this project:**
  - All enhanced arithmetic, unified, vector, Caravel-wrapper, MMIO, iterative-divider, fast-MMIO, and Mini-SoC Verilog-2001 modules (`rtl/`, `rtl/optimized/`, `rtl/soc/`, `rtl/caravel/`).
  - All Python golden models, vector generators, self-checking testbenches, and scoreboards (`tb/`, `physical/phase6/validation/`).
  - All bare-metal RV32I assembly/C startup code, drivers, verification suites, and `rdcycle` benchmarks (`firmware/`).
  - All evaluation scripts, SVG diagrams, SKY130 synthesis/GLS runners, SHA-256 manifests, and technical reports (`scripts/`, `physical/phase6/`, `reports/`, `docs/`, `portfolio/`).

This work is a rigorous educational research and engineering re-implementation/optimization study inspired by the cited IEEE paper; it makes **no** claim of academic novelty or of being the first work of its kind.
