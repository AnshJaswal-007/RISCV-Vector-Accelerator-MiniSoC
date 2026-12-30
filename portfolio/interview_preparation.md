# Interview Preparation Guide (B.Tech ECE — VLSI)

> **Honesty tip:** You do **not** need to claim you wrote every single line unaided. Be transparent about using the IEEE reference repository as inspiration, reusing unmodified PicoRV32, and using AI-assisted iterative engineering while explaining **why** each architectural decision, testbench check, and optimization was made.

## A. 20-Second Non-Technical Explanation
"I built a small computer processor in simulation and attached a math helper unit that crunches four numbers at the same time instead of one by one. Then I shrank the hardest math block — decimal division — by three-quarters by reusing one small circuit across multiple steps, and streamlined how the software talks to it."

## B. 60-Second Technical Explanation
"Inspired by the IEEE ESL paper *Vector Accelerator Unit for Caravel*, I rebuilt and verified a 4-lane, 128-bit SIMD integer and FP32 vector accelerator in Verilog-2001 and integrated it with an unmodified PicoRV32 `RV32I` core and `16 KiB` RAM. First I reproduced bugs in the upstream reference RTL, then verified clean arithmetic units against Python exact-rational golden models. To reduce area, I replaced four unrolled combinational FP32 dividers with four independent 26-cycle iterative restoring dividers with per-lane completion buffering (`-74.48%` SKY130 `tt_025C_1v80` pre-layout mapped cell area). To reduce communication overhead, I combined inline C drivers and opcode hoisting with direct-operand-bank Fast MMIO (`18 → 15/14` transactions/vector), achieving `15.9×–17.5×` simulation speedups for `MUL_LO`/`DOT` against `RV32I` software multiply, while `ADD`/`XOR` stayed below `1×` due to MMIO overhead. Finally, I ran SKY130 technology mapping (`13/13` clean) and functional gate-level simulation (`13,236` vectors, `0` X/Z)."

## C. 3-Minute Detailed Walkthrough
1. **Baseline (Phases 1 & 3A):** Kept `reference_upstream/` untouched and wrote self-checking testbenches exposing integer bugs, `iCE=0` register-B corruption, implicit wires, FP cancellation/zero/conversion bugs, and disabled division.
2. **Modular RTL & Verification (Phases 2A–3F.2):** Built synthesizable `integer_alu`, `fp32_add_sub`, `fp32_mul`, `fp32_to_int32`, `fp32_div`, unified single-lane ALU, and 4-lane SIMD wrapper. Verified every module against Python `fractions.Fraction` golden vectors.
3. **SoC & Firmware (Phases 4B–4E.2):** Built a standalone Caravel-compatible wrapper (fixing GPIO 0–4 collision), then a PicoRV32 `RV32I` Mini-SoC (`0x0000_0000` RAM, `0x4000_0000` accel, `0x5000_0000` debug signature). Wrote bare-metal assembly smoke and C verification suites covering all 16 opcodes plus 4 negative tests, and benchmarked with `rdcycle`.
4. **Optimizations (Phases 5B.1–5B.3):**
   - *Area:* 26-cycle restoring `fp32_div_iterative` (`-76.55%` generic cells, `-74.48%` SKY130 mapped cell area, `ltp 477 → 53`) with `done_mask_q` handling mixed-latency lanes atomically.
   - *Latency/Overhead:* Isolated SW-only inlining/hoisting (`2.11×–2.18×`) from fast direct-bank MMIO (`+5.6%` further at `N=256`, `18 → 15/14` txs) and `FLAGS`-read omission (`-470` cycles on both platforms).
5. **Evaluation & SKY130 (Phases 5C & 6):** Locked SHA-256 manifests, audited 96 benchmark rows, mapped 13 modules to `sky130_fd_sc_hd__tt_025C_1v80.lib`, verified 7 GLS suites (`13,236` vectors), and honestly documented blockers (no OpenROAD/OpenSTA/Magic/Netgen on `2.8 GiB` WSL; no SRAM macro; no FPGA/silicon).

## D. Paper Contribution vs Project Contribution
- **Paper / Upstream:** Original Caravel 4-ALU SIMD concept, LA+GPIO wrapper concept, opcode mapping, OpenLane Caravel flow.
- **This Project:** Bug reproduction, rewritten synthesizable integer & FP32 RTL (incl. working division), independent Python golden verification, standalone corrected Caravel wrapper, PicoRV32 Mini-SoC, bare-metal C drivers & benchmarks, iterative FP32 divider + mixed-latency lane tracker, fast direct-bank MMIO, SKY130 mapping, and functional GLS.

## E. 42 Technical Interview Questions & Clear Answers

1. **What is an SoC?** A System-on-Chip puts a processor, memory, bus interconnect, and peripherals together on one chip (here simulated in RTL as PicoRV32 + `16 KiB` RAM + vector accelerator + debug register).
2. **What does RV32I mean?** The 32-bit base RISC-V integer instruction set: 32 registers (`x0`–`x31`), basic load/store/branch/ALU ops, and **no** hardware multiply/divide (`M`) or floating-point (`F`).
3. **Why did you use PicoRV32 instead of full Caravel?** Full Caravel DV + OpenLane requires heavy dependencies and `≥ 8 GiB` RAM, while our WSL environment has `2.8 GiB`. PicoRV32 lets us run real C firmware end-to-end cleanly.
4. **What is an ALU?** An Arithmetic Logic Unit performs math (`ADD`, `SUB`, `MUL`) and bitwise logic (`AND`, `OR`, `XOR`, `NOT`, shifts) on operand inputs selected by an opcode.
5. **Scalar vs vector processing?** Scalar executes one operation on one pair of numbers per instruction; vector executes one operation across multiple data pairs simultaneously.
6. **What is SIMD?** Single Instruction, Multiple Data — our accelerator broadcasts one 4-bit opcode to 4 parallel 32-bit lanes packed in 128-bit registers.
7. **Why Verilog-2001?** Widely supported across Icarus Verilog, Verilator, Yosys, and open-source ASIC tools, encouraging explicit synthesizable coding without simulation-only constructs.
8. **Combinational vs sequential logic?** Combinational output depends only on current inputs (no clock/memory, e.g., `integer_alu`); sequential logic stores state in flip-flops updated on clock edges (e.g., `fp32_div_iterative` FSM, operand registers).
9. **What is an inferred latch and why avoid it?** A latch occurs when a combinational `always` block fails to assign a signal on all branches. It complicates timing and synthesis; we confirmed `0` latches in every Yosys report.
10. **What is an FSM?** A Finite State Machine transitions between discrete states on clock edges (e.g., our divider's 6 states: `IDLE`, `CLASSIFY`, `NORM`, `DIV`, `ROUND`, `RESP`).
11. **Why unify on synchronous active-high reset?** In Phase 5B.2/5B.3, matching PicoRV32 and RAM's synchronous reset eliminated Verilator's `SYNCASYNCNET` warning and simplified reset timing behavior across modules.
12. **How does a valid/ready handshake work?** A transfer occurs on a rising clock edge **only** when both master `valid` and slave `ready` are `1`, enabling safe stalling and backpressure without losing data.
13. **What is MMIO?** Memory-Mapped I/O maps hardware peripheral registers into normal memory addresses (`0x4000_0000`–`0x4000_00FF`) so standard CPU `lw`/`sw` instructions control the accelerator.
14. **Why deny instruction fetches to MMIO addresses?** Using `!mem_instr` prevents the CPU from accidentally executing register data as instructions; illegal fetches trigger `bus_err`.
15. **What is a register map?** A documented table matching byte offsets (`0x00`, `0x10`, `0x80`, `0xA0`, etc.) to their bit fields, reset values, and read/write permissions.
16. **How is IEEE-754 binary32 structured?** 1 sign bit `[31]`, 8 biased exponent bits `[30:23]` (bias `127`), and 23 fraction bits `[22:0]` (with implicit leading `1` for normals, `0` for subnormals).
17. **What are guard, round, and sticky bits?** Three extra bits below the LSB used during alignment/division to round accurately without losing trailing nonzero bits (sticky = OR of all shifted-out/remainder bits).
18. **What is round-to-nearest ties-to-even (RNE)?** Rounds to the nearest representable value; exact halfway ties pick the result with LSB `0`, reducing statistical bias. We also use RTZ (truncate toward zero) for `fp32_to_int32`.
19. **What are NaN, sNaN, and Infinity?** `Inf` represents overflow or finite nonzero divided by zero; `NaN` represents undefined results (`0/0`, `Inf-Inf`). Signaling `NaN` (`sNaN`) also raises `Exception`; we return canonical quiet NaN `0x7FC00000`.
20. **How does your `Exception` flag differ from full IEEE-754?** We expose 3 flags (`Overflow`, `Exception`, `Underflow`), merging invalid operations, `sNaN`, and divide-by-zero into `Exception` — so we explicitly do **not** claim full IEEE-754 compliance.
21. **Why is `Overflow` in `integer_alu` unsigned carry-out?** Per our Phase 2A specification, `ADD` reports the 33rd carry-out bit as `Overflow` (documented as unsigned carry, not signed two's-complement overflow).
22. **How does an iterative restoring divider work?** It shifts the remainder left, tries subtracting the divisor, sets quotient bit `1` if non-negative (or restores remainder and sets `0` otherwise), repeating 26 times using one hardware stage.
23. **What is the area-vs-latency trade-off of `fp32_div_iterative`?** It cuts SKY130 cell area by `74.48%` (`67.8k → 17.3k µm²`) and generic logic depth from `477 → 53`, at the cost of `29` elapsed cycles for finite divisions (`1` for special cases).
24. **Latency vs throughput vs initiation interval?** Latency = time from input acceptance to output valid (`29` elap. cycles); initiation interval (II) = minimum cycles between starting consecutive requests (`3..35` cycles); throughput = completed ops per cycle (`1/II`).
25. **How do mixed-latency lanes work in `vector_unified_alu_opt`?** Special-case `FDIV` lanes finish early and store their result/flags into buffers tracked by `done_mask_q[3:0]`; the vector publishes atomically only when `next_done_mask == 4'b1111`.
26. **What is a golden model?** An independent software implementation (Python `fractions.Fraction`) computing exact expected outputs separately from the Verilog DUT.
27. **What is a scoreboard?** Verification logic checking DUT outputs/snapshots against golden expected values automatically on every transaction.
28. **What are `X` and `Z` in Verilog simulation?** `X` = unknown/uninitialized/contention; `Z` = high-impedance/undriven. We check outputs and key registers for `X`/`Z` after reset and fail immediately if detected.
29. **Why test negative cases (illegal insn, bus error, bad `FAST_EXEC`)?** To prove the system detects and isolates errors deterministically (`trap`, `bus_err`, sticky `PROTO_ERR`) and cannot give a false `PASS`.
30. **Why separate `PROTO_ERR` from arithmetic `Exception`?** Dividing `1.0 / 0.0` is a valid bus command with an arithmetic exception (`FLAGS.EXC=1`), **not** a broken bus transaction (`STATUS.PROTO_ERR=0`).
31. **What are fresh-word masks in Fast MMIO?** Two 4-bit registers (`fast_a_mask_q`, `fast_b_mask_q`) tracking which words of banks A and B have been freshly written since the last accepted `FAST_EXEC`, preventing stale operand reuse.
32. **What is synthesis?** Converting behavioral RTL into a structural netlist of logic gates and flip-flops using a tool like Yosys.
33. **Generic Yosys cells vs technology-mapped cells?** Generic cells (`$_AND_`, `$_MUX_`, `$_SDFFE_`) are abstract placeholders; technology-mapped cells (`sky130_fd_sc_hd__nand2_1`, `dfxtp_1`) come from a real foundry Liberty library with actual cell areas.
34. **What is a Liberty (`.lib`) file?** A standard timing, power, and area characterization file for a standard-cell library at a given PVT corner (ours: `tt_025C_1v80` = typical, `25 °C`, `1.80 V`).
35. **Is `mapped_area_um2` equal to final chip die area?** No — it is only the sum of standard-cell areas pre-layout, excluding wire routing, clock tree buffers, tapcells, fillers, power grid, SRAM macro, and I/O pads.
36. **What is Gate-Level Simulation (GLS)?** Simulating the synthesized standard-cell netlist using cell behavioral models (`sky130_fd_sc_hd_gls.v`) to confirm synthesis preserved functional equivalence (`13,236` vectors passed, `0` X/Z).
37. **Why was STA blocked in Phase 6?** OpenSTA/OpenROAD are not in Ubuntu 24.04 apt, and compiling them or running OpenLane 2 (`≥ 8 GiB` RAM) exceeded our `2.8 GiB` WSL machine. Without STA, we cannot report verified `Fmax`.
38. **How did you benchmark fairly?** Identical deterministic arrays, identical `-O2 -march=rv32i -mabi=ilp32` flags, `rdcycle` with compiler barriers, 3 alternating trials per kernel/length, reporting median and each config's **own** CPU baseline.
39. **Why are `ADD` and `XOR` slower on the accelerator (`0.74×–0.77×`)?** Moving 12 data words + command + status over a single-word blocking MMIO bus takes `~58–60` cycles/element, whereas scalar `RV32I` computes `ADD`/`XOR` in `~44` cycles/element.
40. **Why are `MUL_LO` and `DOT` much faster (`15.9×–17.5×`)?** Because PicoRV32 lacks the `M` extension and emulates 32-bit multiply in software (`~949` cyc/elem), whereas the accelerator executes 4 parallel hardware multiplies per `FAST_EXEC`.
41. **What would happen on an `RV32IM` CPU?** The software multiply baseline would drop dramatically, so the speedup would be much smaller (and needs direct measurement before making any claim).
42. **What are the next steps for FPGA or ASIC?** For FPGA: add a boot loader/BRAM init and run Vivado/nextpnr. For ASIC: move to a `≥ 8–16 GiB` host with OpenLane 2/LibreLane, add a real SRAM macro (replacing `$readmemh`) + SPI boot loader, run OpenSTA, PnR, GDSII, DRC, and LVS.
