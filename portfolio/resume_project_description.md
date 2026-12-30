# Resume Project Entry

## A. Project Title
**Design, Verification and Optimization of a RISC-V Mini-SoC with a Four-Lane Integer and Floating-Point Vector Accelerator**

## B. Two-Line Overview
Designed, verified, and optimized a 4-lane (128-bit) SIMD integer and IEEE-754 binary32 vector accelerator integrated with an unmodified PicoRV32 `RV32I` CPU in a `16 KiB` RAM Mini-SoC, inspired by *IEEE ESL* (DOI: `10.1109/LES.2023.3267341`). Achieved reproducible SKY130 HD standard-cell mapping, gate-level functional verification, and isolated hardware/software benchmarking.

## C. Three Technically Accurate Resume Bullets
- **RTL Design & Area Optimization:** Replaced four unrolled combinational FP32 dividers with independent 26-cycle iterative restoring dividers (`fp32_div_iterative`) with mixed-latency completion tracking, reducing divider generic cells by **76.55%** (`10,701 → 2,509`) and SKY130 HD (`tt_025C_1v80`) pre-layout mapped cell area by **74.48%** (`67,813.8 → 17,302.8 µm²`), and reducing total 4-lane fast-MMIO accelerator mapped cell area by **18.25%** (`660,554.8 → 539,974.1 µm²`).
- **RISC-V Hardware/Software Co-Design:** Integrated the accelerator with PicoRV32 (`RV32I`, no M-extension) via a custom valid/ready MMIO bus decoder, bare-metal C drivers, and direct operand banks (`0x80–0xA0`), cutting bus traffic from **18 → 15** (checked) / **14** (result-only) transactions per 4-lane vector and reaching **15.94×–16.44×** (`MUL_LO`) and **16.91×–17.48×** (`DOT`, CPU-side reduction) simulation cycle speedups at `N = 256` versus the `RV32I` software multiplication baseline (while honestly reporting `ADD`/`XOR` at `0.74×–0.77×`).
- **Verification & Gate-Level Simulation:** Built self-checking Verilog-2001 testbenches against independent Python exact-rational (`fractions.Fraction`) golden models, CPU negative-trap suites, and SKY130 HD mapped-netlist gate-level simulations (**13/13** modules cleanly mapped, **7/7** GLS suites passing **13,236** vectors with `0` `X`/`Z` errors; `fp32_div` verified on a 128-vector subset).

## D. Internship Form Description (Extended)
Inspired by *"Vector Accelerator Unit for Caravel"* (*IEEE Embedded Systems Letters*, 2024, DOI: `10.1109/LES.2023.3267341`), I characterized defects in the untouched upstream reference RTL, then engineered a clean Verilog-2001 4-lane (128-bit) SIMD integer and IEEE-754 binary32 vector accelerator supporting 16 opcodes (integer arithmetic/logic/shifts, FP32 add/sub/mul/div with RNE rounding, and RTZ FP32-to-INT32 conversion). I integrated the accelerator with an unmodified YosysHQ PicoRV32 `RV32I` core, `16 KiB` RAM, and native valid/ready bus decoder, wrote freestanding RV32I assembly and C drivers, and benchmarked `ADD`, `XOR`, `MUL_LO`, and `DOT` using `rdcycle`. Using Yosys `0.33`, I quantified an iterative restoring FP32 divider (`-74.48%` SKY130 mapped cell area), separated software-only inlining/hoisting gains from fast direct-operand-bank MMIO gains, and validated mapped netlists via functional gate-level simulation with Icarus Verilog and official `sky130_fd_sc_hd` models. All results are simulation and pre-layout technology-mapping metrics (no STA, PnR, GDSII, FPGA, or fabricated silicon).

## E. Demonstrated Technical Skills
- Verilog RTL design (Verilog-2001)
- Digital computer architecture
- RISC-V (`RV32I`)
- Functional verification (directed, randomized, protocol, negative tests)
- SIMD / vector processing
- Floating-point arithmetic (IEEE-754 binary32 subset: RNE, RTZ, subnormals, special values)
- Fixed-width integer arithmetic
- MMIO interfaces & native valid/ready bus decoding
- Embedded C (freestanding)
- RISC-V assembly
- Python golden-model verification (`fractions.Fraction`, stdlib automation)
- Yosys synthesis (`0.33`) & technology mapping (`sky130_fd_sc_hd`)
- Gate-level functional simulation (`iverilog`)
- GTKWave waveform debugging
- Linux / WSL2, GNU Make, Git, SHA-256 reproducibility
