# Verification Guide — Phases 1 through 6

All functional verification in this project is **simulation-based** (Icarus Verilog `12.0`, Verilator `5.020` lint, Yosys `0.33` structural checks). **No** formal equivalence checking, exhaustive `2^64` proof, or hardware silicon verification is claimed.

## 1. Verification Methodology

- **Independent golden models:** Python exact-arithmetic scripts (using integer arithmetic and `fractions.Fraction` for IEEE-754 binary32) generate `.hex` expected vectors outside the DUT.
- **Directed + reproducible randomized tests:** Fixed PRNG seeds cover boundary cases (zero, signed zero, subnormals, rounding ties, carry, overflow, underflow, `NaN`/`sNaN`, `±Inf`, INT32 range boundaries, shifts `0`/`31`, reserved opcode `15`, and baseline regressions).
- **Clock-race-free sampling:** Testbench stimulus is driven on `negedge clk` (away from the active `posedge clk` sampling edge) and checked after register updates.
- **Protocol-qualified X/Z monitoring:** Selected externally visible ports, handshakes, and key internal state/register signals are checked for `X`/`Z` after reset and qualified by valid protocol signals (e.g., `mem_instr` qualified by `mem_valid === 1'b1`). Internal wires are **not** all monitored continuously across delta cycles.
- **Reset-aborted transaction accounting:** Every accepted/dispatched transaction is tracked against completed + reset-aborted counts:
  - Phase 5B.1 (`fp32_div_iterative`): `2,779` accepted = `2,773` completed + `6` reset-aborted.
  - Phase 5B.2 (`vector_accel_mmio_opt`): `227` dispatched = `226` completed + `1` reset-aborted.
  - Phase 5B.3 (`vector_accel_mmio_fast`): `455` accepted = `453` completed + `2` reset-aborted.
- **Negative CPU tests:** Dedicated RV32I binaries verify unmapped bus errors (`0x6000_0000` → `bus_err=1`, `0xBAD0B001`), illegal instructions (`trap=1`), misaligned loads (`trap=1`), and deliberately corrupted expected values (`0xBAD0E001`).

## 2. Complete Verified Counts (From Archived Logs)

| Phase | Target | Test Type | Checks | Passed | Failed | X/Z | Status |
| --- | --- | --- | ---: | ---: | ---: | ---: | --- |
| 1 | Upstream `ALU` (int) | Baseline char | `68` | `54` | `14` | N/A | `BUGS_REPRODUCED` |
| 1 | Upstream `Top_Module_4_ALU` | Baseline char | `26` | `21` | `5` | N/A | `BUGS_REPRODUCED` |
| 3A | Upstream `ALU` (FP32) | Baseline char | `80` | `32` | `48` | N/A | `BUGS_REPRODUCED` |
| 2A | `integer_alu` | Directed + rand | `1,688` | `1,688` | `0` | N/A | PASS |
| 2B | `vector_integer_alu` | Directed + rand | `576` | `576` | `0` | `0` | PASS |
| 3B | `fp32_add_sub` | Directed + rand | `2,094` | `2,094` | `0` | `0` | PASS |
| 3C | `fp32_mul` | Directed + rand | `2,574` | `2,574` | `0` | `0` | PASS |
| 3D | `fp32_to_int32` | Directed + rand | `2,559` | `2,559` | `0` | `0` | PASS |
| 3E | `fp32_div` (comb) | Directed + rand | `2,571` | `2,571` | `0` | `0` | PASS |
| 3F.1 | `unified_alu` | Directed + rand | `3,290` | `3,290` | `0` | `0` | PASS |
| 3F.2 | `vector_unified_alu` | Directed + rand | `652` | `652` | `0` | `0` | PASS |
| 4B | `user_project_wrapper` | Standalone LA+GPIO | `652` | `652` | `0` | `0` | PASS |
| 4C | `vector_accel_mmio` (orig) | Bus proto + vec | `4,388` | `4,388` | `0` | `0` | PASS |
| 4D | `mini_soc_top` (asm) | Pos smoke / neg guard | `4` / `4` | `4` / `0` | `0` / `4` | `0` | PASS / `EXPECTED_FAIL` |
| 4E.1 | `mini_soc_top` (C) | INT / FP / 4 neg | `88` / `40` / `4` | `88` / `40` / `4` | `0` | `0` | PASS |
| 4E.2 | `mini_soc_top` (bench) | 16 int + 2 demos | `18` | `18` | `0` | `0` | PASS |
| 5B.1 | `fp32_div_iterative` | Arith + proto + diff | `6,105` | `6,105` | `0` | `0` | PASS |
| 5B.2 | `unified_alu_opt` | Arith + proto | `6,709` | `6,709` | `0` | `0` | PASS |
| 5B.2 | `vector_unified_alu_opt` | Arith + proto | `1,357` | `1,357` | `0` | `0` | PASS |
| 5B.2 | `vector_accel_mmio_opt` | Bus proto + vec | `488` | `488` | `0` | `0` | PASS |
| 5B.2 | `mini_soc_top_opt` | Smoke/C/neg/demo | `8` | `8` | `0` | `0` | PASS |
| 5B.3 | `vector_accel_mmio_fast` | Bus proto + vec (×2) | `950` | `950` | `0` | `0` | PASS |
| 5B.3 | `mini_soc_top_fast` | Smoke/leg+fast C/neg | `9` | `9` | `0` | `0` | PASS |
| 5B.3 | Phase 5B.3 benchmarks | Configs B, C, D, E | `80` | `80` | `0` | `0` | PASS |

*(Heterogeneous vector, protocol, firmware, and benchmark counts are intentionally not summed into a single coverage percentage.)*

## 3. Phase 6 SKY130 Technology-Mapped Verification & GLS

- **Structural checks:** **`13 / 13`** SKY130 HD technology-mapped modules passed `check -assert` (`0` unmapped cells, `0` inferred latches, `0` problems).
- **Mapped-netlist functional GLS (`7 / 7 PASS`, `13,236` total vectors, `0` X/Z):**
  - `counter4`: `20 / 20`
  - `fp32_to_int32`: `2,559 / 2,559`
  - `fp32_add_sub`: `2,094 / 2,094`
  - `fp32_mul`: `2,574 / 2,574`
  - `fp32_div_iterative`: `2,571 / 2,571`
  - `fp32_div` (combinational): `128 / 128` (**subset**; full `2,571` estimated `~490 s` in `iverilog`)
  - `unified_alu_opt`: `3,290 / 3,290` (`16 / 16` opcodes, `op_cov=0xFFFF`)
- **Not GLS-verified in Phase 6:** `integer_alu`, `unified_alu`, `vector_unified_alu_opt`, `vector_accel_mmio*`, and `mini_soc_top_fast`.

### Documented Initial `fp32_div_iterative` GLS Testbench Bug & Fix
The first run of `tb_gls_fp32_div_iter.v` timed out on `0 / 2,571` vectors because it stepped `@(posedge clk); #1;` **before** polling `while (req_ready !== 1'b1)`. That first clock edge accepted the request and lowered `req_ready` to `0`, so the testbench waited through the entire division until the circuit returned to idle and missed `resp_valid`. Moving `while (req_ready !== 1'b1) @(negedge clk);` **before** the accepting `@(posedge clk)` (and passing `-DUNIT_DELAY=#0`) resolved the handshake bug without modifying RTL, golden comparisons, or X/Z checks, yielding `2,571 / 2,571 PASS`.

Sources: `reports/final_evaluation/verification_evidence.csv` and `reports/physical/phase6/verification_evidence.csv`.
