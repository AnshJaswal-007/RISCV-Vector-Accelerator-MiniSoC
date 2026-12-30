# Claims-to-Evidence Table & Project Limitations — Phase 5C

Every quantitative claim in the Phase 5C evaluation is traced directly to its
archived source file, measurement methodology, baseline, and qualification.

## 1. Claims-to-Evidence Matrix

| Quantitative Claim | Exact Metric | Comparison Baseline | Workload / Scope | Source Artifact | Methodology & Qualification |
| --- | --- | --- | --- | --- | --- |
| Standalone divider cell reduction | **`-76.55%`** (`10,701 → 2,509` cells) | `fp32_div` (comb) | Standalone divider | `reports/final_evaluation/final_synthesis_comparison.csv` | Yosys 0.33 `techmap`; adds `197` FFs (`0` latches). Generic cells only, NOT silicon area. |
| Standalone divider logic-depth reduction | **`-88.89%`** (`477 → 53` levels) | `fp32_div` (comb) | Standalone divider | `reports/physical/logs/fp32_div.ltp.txt`, `reports/physical/fp32_div_iterative/fp32_div_iterative.ltp.txt` | Flattened `ltp -noff` (sequential-bounded in iterative). NOT propagation delay or `Fmax`. |
| Single-lane unified ALU cell & depth reduction | **`-27.86%`** (`28,366 → 20,462` cells); **`-71.81%`** `ltp` (`486 → 137`) | `unified_alu` (Arch A) | Single 32-bit lane | `reports/final_evaluation/final_synthesis_comparison.csv` | Flattened `ltp -noff`; new critical topological path runs through `fp32_add_sub`, not divider. |
| Iterative-opt MMIO cell reduction | **`-26.29%`** (`114,780 → 84,599` cells; `+1,248` FFs) | `vector_accel_mmio` (Arch A) | 4-lane + legacy MMIO | `reports/physical/optimized/vector_accel_mmio_opt.stat.txt` | Yosys 0.33 hierarchical `techmap`; `0` latches. Child `integer_alu = 8,239` in both MMIO runs. |
| Fast-MMIO incremental cost vs Arch B | **`+1.52%`** (`+1,287` cells; `84,599 → 85,886`; `+269` FFs) | `vector_accel_mmio_opt` (Arch B) | 4-lane + direct banks | `reports/physical/fast/vector_accel_mmio_fast.stat.txt` | `+269` FFs = `256` A/B banks + `8` fresh masks + `4` `fast_op_q` + `1` `fast_mode_q`. |
| Final fast-MMIO cell reduction vs Arch A | **`-25.17%`** (`114,780 → 85,886` cells) | `vector_accel_mmio` (Arch A) | 4-lane + fast MMIO | `reports/final_evaluation/final_synthesis_comparison.csv` | Generic cells only; NOT physical area or power. |
| Iterative divider latency | Special: **`1`** elapsed (`2` incl.); Finite: **`29`** elapsed (`30` incl.) | Single-cycle comb `fp32_div` | Standalone `fp32_div_iterative` | `sim/fp32_div_iterative/tb_fp32_div_iterative.vcd` | Direct VCD rising-edge timestamps (`10 ns` clk); excludes backpressure. |
| Fast-MMIO `FAST_EXEC` latency | Non-FDIV: **`5`** elap. (`6` incl.); Mix/Fin FDIV: **`35`** elap. (`36` incl.) | Legacy `EXEC` (`3` / `33` elap.) | `vector_accel_mmio_fast` | `sim/fast/soc_fast_exec.vcd`, `sim/fast/tb_vector_accel_mmio_fast.vcd` | `+2` internal cycles (`ST_FAST_LOAD_A→B`); no-gap back-to-back adds `+1` `ST_RESP`. |
| Software-only speedup (`B → C`) | **`2.107×`–`2.177×`** (`-52.53%` to `-54.07%` cycles) | `B_5B2_ORIG` (18 tx/v) | `ADD/XOR/MUL_LO/DOT`, `N=256` | `reports/final_evaluation/final_performance_comparison.csv` | Same Arch B hardware; driven by inline volatile access, fewer calls, opcode hoisting, & discarded `FLAGS` decode. |
| Fast-MMIO HW gain (`C → D`, matched policy) | **`1.056×`–`1.060×`** (`-855` cyc, `16,096 → 15,241` ADD/XOR) | `C_5B2_SWOPT_CHK` (17.02 tx/v) | `ADD/XOR/MUL_LO/DOT`, `N=256` | `reports/final_evaluation/final_performance_comparison.csv` | Both check `STATUS` & read/discard `FLAGS`; isolates `0x80..0xA0` direct-bank HW gain (`-2` tx/v). |
| `FLAGS`-read omission (`D → E`) | **`-470` cyc** (`7.34` cyc/vec, identical on 5B.2 & 5B.3) | `D_5B3_FAST_CHK` / `C_5B2_SWOPT_CHK` | All 4 kernels, `N=256` | `reports/final_evaluation/final_performance_comparison.csv` | Intentionally omits `FLAGS` (`0x4000_0030`) read only; `STATUS` still checked. |
| End-to-end `MUL_LO` speedup vs CPU | **`15.937×`** checked / **`16.444×`** res-only (`N=256`) | Own RV32I CPU median (`242,844` cyc) | `MUL_LO`, `N=256` | `reports/final_evaluation/final_performance_comparison.csv` | **CPU uses software `__mulsi3` (M-extension disabled)**; do NOT generalize to RV32IM. |
| End-to-end `DOT` speedup vs CPU | **`16.905×`** checked / **`17.481×`** res-only (`N=256`) | Own RV32I CPU median (`241,049` cyc) | `DOT`, `N=256` | `reports/final_evaluation/final_performance_comparison.csv` | **CPU-side modulo-2³² reduction** + RV32I software mul baseline; NO hardware reduction unit. |
| Low-intensity `ADD` / `XOR` vs CPU | **`0.744×`** checked / **`0.768×`** res-only (`N=256`) | Own RV32I CPU median (`11,339` / `11,346`) | `ADD`, `XOR`, `N=256` | `reports/final_evaluation/final_performance_comparison.csv` | Honestly **slower than scalar RV32I** due to single-word MMIO transfer overhead. |
| Exact MMIO transactions per suite | `B=9,180`, `C_chk=8,694`, `C_res=8,184`, `D_chk=7,650`, `E_res=7,140` | Analytical formula | `510` execs / `24` calls | `reports/benchmark/phase5b3/*.run.log` | Exact bus-monitor match across all 10 suites; **do NOT sum repeated suite CSV columns**. |
| `N=4` legacy vs fast crossover | `C_chk=535` vs `D_chk=562` (`+27` cyc slower at `N=4`) | `C_5B2_SWOPT_CHK` | `ADD/XOR`, `N=4` / `N=16` | `reports/final_evaluation/final_performance_comparison.csv` | Crossover occurs by **`N=16`** (`1,261 < 1,276` cycles). |

## 2. Explicit Project Limitations

1. **Simulation and generic synthesis only:** All results come from Icarus Verilog 12.0 RTL simulation, Verilator 5.020 linting, and Yosys 0.33 generic `techmap` / coarse checks.
2. **No physical implementation metrics:** No standard-cell Liberty library or PDK (e.g., SKY130) is installed; therefore **no** technology-mapped silicon area (`µm²`), static timing signoff (`STA`), measured propagation delay (`ns`), physical clock frequency (`MHz`/`Fmax`), or dynamic/leakage power/energy claims are made.
3. **No FPGA or ASIC hardware execution:** No bitstream, board run, OpenLane flow, GDSII, or silicon tape-out has been performed.
4. **No full Caravel processor integration:** `rtl/caravel/user_project_wrapper.v` is a **standalone** Caravel-compatible LA+GPIO wrapper (Wishbone unsupported and tied to zero). The RISC-V processor simulations use the independently built **PicoRV32 Mini-SoC**.
5. **FP32 subset & flag-policy limitations:** Only round-to-nearest-ties-to-even (RNE) for arithmetic and round-toward-zero (RTZ) for `fp32_to_int32` are implemented. Canonical quiet NaN is `32'h7FC00000`, `Exception` merges invalid/sNaN/divide-by-zero, `Underflow` uses tininess-after-rounding, and `fp32_to_int32` returns `32'h80000000` with `Exception=1` on invalid/out-of-range inputs. **No claim of full IEEE-754 or RISC-V FP compliance.**
6. **No exhaustive or formal verification:** All verification is simulation-based (directed + reproducible randomized vectors + bus/protocol assertions); no formal equivalence checking or exhaustive `2^64` proof was executed.
7. **Reference CPU configuration:** PicoRV32 is configured as **RV32I without M-extension** (`ENABLE_MUL=0`, `ENABLE_DIV=0`). `MUL_LO` and `DOT` speedups measure hardware parallel multiplication against software `__mulsi3`, not against an RV32IM core.
8. **No hardware dot-product reduction:** `DOT` accelerates only the 4-lane `MUL_LO` stage; modulo-2³² summation executes on PicoRV32.
9. **FP32 application demo is correctness-only:** No software IEEE-754 FP32 baseline was benchmarked, so no FP32 speedup is claimed.
10. **Blocking MMIO interface:** Both legacy `EXEC` and `FAST_EXEC` stall the PicoRV32 native valid/ready bus until all 4 lanes complete; no DMA, interrupts, posted execution, or custom ISA instructions exist.
11. **Variable multicycle division latency:** Finite `FDIV` requires `29` elapsed periods inside the divider (`35` elapsed inside `FAST_EXEC`), while special cases finish in `1` period (`7` derived inside `FAST_EXEC`).
12. **Low-arithmetic-intensity overhead:** Single-word 32-bit MMIO transfer of 12 data words + command + status keeps `ADD` and `XOR` below `1.0×` vs scalar RV32I (`0.744×` checked, `0.768×` result-only).
13. **Minor binary code-layout delta:** Newly compiled `C`/`D`/`E` `ADD`/`XOR` binaries measure `+14` cycles higher on the CPU-only path than the unmodified Phase 4E.2 `bench_add_xor.hex` (`B_5B2_ORIG`). Every speedup uses its own configuration's measured `cpu_median`.
14. **X/Z monitoring scope:** Testbenches monitor top-level outputs, handshakes, and key selected internal state/register signals at clock edges/sample points — **not** every internal wire continuously across delta cycles.

## 3. Attribution & Authorship

| Component | Origin / Attribution |
| --- | --- |
| `reference_upstream/` (`ec8196fc709a9a4744e3ed1dd65c2c6ab7187fbb`) | Original authors' RTL from *"Vector Accelerator Unit for Caravel"*, IEEE Embedded Systems Letters, DOI: `10.1109/LES.2023.3267341` (preserved unmodified). |
| `third_party/picorv32/` (`ef203c2b0a3fb793280f5114941416c425c5b461`) | YosysHQ PicoRV32 RISC-V core, ISC License (preserved unmodified). |
| `rtl/*.v`, `rtl/optimized/*.v`, `rtl/soc/*.v`, `rtl/caravel/*.v`, `firmware/*`, `tb/*`, `scripts/*`, `docs/*`, `reports/*` | Project contributions developed, verified, and audited across Phases 1–5C. |
