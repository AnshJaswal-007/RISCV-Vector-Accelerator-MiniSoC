# Optimized Four-Lane Vector Accelerator & Mini-SoC Architecture (Phase 5B.2)

This document specifies the separate optimized hierarchy that integrates the
verified Phase 5B.1 iterative FP32 divider (`rtl/fp32_div_iterative.v`) across
four parallel 32-bit lanes while preserving baseline RTL, all 16 opcodes, exact
arithmetic/flag policies, and complete MMIO software compatibility.

> **Scope disclaimer:** Baseline RTL and upstream repositories remain
> unmodified. Generic Yosys cell counts and `ltp` depths are structural metrics
> only — no claims of physical silicon area, propagation delay, Fmax, or power
> are made.

## 1. Hierarchy

```mermaid
flowchart TB
    SOC["mini_soc_top_opt (rtl/optimized/mini_soc_top_opt.v)"]
    CPU["picorv32 (unmodified RV32I)"]
    RAM["mini_soc_ram (16 KiB, unmodified)"]
    MMIO["vector_accel_mmio_opt (rtl/optimized/vector_accel_mmio_opt.v)"]
    VEC["vector_unified_alu_opt (rtl/optimized/vector_unified_alu_opt.v)"]
    L0["gen_lane[0..3].u_alu (unified_alu_opt)"]
    DIV["fp32_div_iterative (Phase 5B.1, 1 per lane)"]
    COMB["integer_alu + fp32_add_sub + fp32_mul + fp32_to_int32"]

    SOC --> CPU
    SOC --> RAM
    SOC --> MMIO
    MMIO --> VEC
    VEC -->|"4 parallel lanes"| L0
    L0 --> DIV
    L0 --> COMB
```

| File | Role | Reset Strategy |
| --- | --- | --- |
| `rtl/optimized/unified_alu_opt.v` | Single-lane valid/ready ALU replacing `fp32_div` with `fp32_div_iterative` | Active-high sync `rst` |
| `rtl/optimized/vector_unified_alu_opt.v` | 4-lane SIMD wrapper with per-lane buffers & `done_mask_q` aggregation | Active-high sync `rst` |
| `rtl/optimized/vector_accel_mmio_opt.v` | Software-compatible PicoRV32 native valid/ready MMIO wrapper | Active-high sync `rst` |
| `rtl/optimized/mini_soc_top_opt.v` | Optimized Mini-SoC (`picorv32` + `mini_soc_ram` + `vector_accel_mmio_opt`) | Unified active-high sync `rst` (`resetn = ~rst` for PicoRV32) |

Because every sequential module in the optimized SoC uses active-high
synchronous reset (matching PicoRV32 and `mini_soc_ram`), the baseline
`SYNCASYNCNET` Verilator warning is **eliminated** in `mini_soc_top_opt`.

## 2. Single-Lane Handshake & FSM (`unified_alu_opt`)

- **Interface:** `clk`, `rst`, `req_valid`, `req_ready`, `a_operand[31:0]`,
  `b_operand[31:0]`, `Operation[3:0]`, `resp_valid`, `resp_ready`,
  `ALU_Output[31:0]`, `Exception`, `Overflow`, `Underflow`.
- **Single outstanding transaction:** `req_ready = (state_q == ST_IDLE) && div_req_ready`.
- **Operand isolation:** Active combinational units receive operands only on
  `accept_fire = !rst && req_valid && req_ready` when selected by `Operation`.
- **Opcode 2 (`FDIV`):** Dispatches exactly one request to `fp32_div_iterative`
  on the acceptance clock edge, transitions `ST_IDLE -> ST_WAIT_DIV`, and holds
  `div_resp_ready = 1` until `div_resp_valid && (op_latched_q == OP_FDIV)`.
- **Non-`FDIV` opcodes (`0,1,3..15`):** Captures the selected combinational
  result/flags immediately on acceptance (`ST_IDLE -> ST_RESP`) without invoking
  the iterative divider.
- **Backpressure:** `ALU_Output`, `Exception`, `Overflow`, and `Underflow` stay
  strictly stable while `resp_valid && !resp_ready`.

| Layer / Operation | Elapsed (`accept → resp_valid`) | Incl. Edges (`resp_valid`) | Elapsed to Completed Handshake |
| --- | ---: | ---: | ---: |
| `fp32_div_iterative` — special (`NaN/Inf/0`) | `1` | `2` | `2` |
| `fp32_div_iterative` — finite | `29` | `30` | `30` |
| `unified_alu_opt` — non-`FDIV` | `0` | `1` | `1` |
| `unified_alu_opt` — special `FDIV` | `2` | `3` | `3` |
| `unified_alu_opt` — finite `FDIV` | `30` | `31` | `31` |
| `vector_unified_alu_opt` — non-`FDIV` | `1` | `2` | `2` |
| `vector_unified_alu_opt` — all-special `FDIV` | `3` | `4` | `4` |
| `vector_unified_alu_opt` — finite / mixed `FDIV` | `31` | `32` | `32` |

## 3. Four-Lane Mixed-Latency Aggregation (`vector_unified_alu_opt`)

- Four independent `unified_alu_opt` lanes are instantiated via a Verilog-2001
  `generate` loop (`gen_lane[0..3].u_alu`), mapped to `[31:0]`, `[63:32]`,
  `[95:64]`, and `[127:96]`.
- `a_operand_Q` and `b_operand_Q` (128-bit each) update only when
  `state_q == ST_IDLE && !exec_valid && iCE`, preventing operand mutation from
  corrupting an active execution.
- `lane_op = (state_q == ST_IDLE) ? Operation : op_latched_q` freezes the
  shared SIMD opcode for the entire transaction.
- **Independent lane capture:** In `ST_WAIT_LANES`, `lane_resp_ready = ~done_mask_q`.
  Whenever one or more lanes assert `resp_valid` (even simultaneously),
  `lane_complete_fire = lane_resp_valid & lane_resp_ready` merges their results
  and flags into `res_buf_q0..3`, `exc_buf_q`, `ovf_buf_q`, `unf_buf_q`, and
  computes `next_done_mask = done_mask_q | lane_complete_fire` combinationally.
- **Atomic vector publication:** Only when `next_done_mask == 4'b1111` are all
  four 32-bit result words and all 12 flag bits registered into `ALU_Output`,
  `Exception`, `Overflow`, and `Underflow` simultaneously with `resp_valid <= 1`.
- Early-completing special-case `FDIV` lanes (`NaN`, `Inf`, `0`, div-by-zero)
  are buffered safely while finite-division lanes finish.

## 4. MMIO Compatibility & Blocking `EXEC` Timing (`vector_accel_mmio_opt`)

Exact register map (`0x4000_0000`–`0x4000_00FF`), commands (`1=LOAD_A`,
`2=LOAD_B`, `4=EXEC`, `8=CLEAR_STATUS`), `STATUS` (`bit 0=DONE`, `bit 1=PROTO_ERR`),
`FLAGS` (`[3:0]=OVF`, `[7:4]=EXC`, `[11:8]=UNF`), and invalid-access policies
match Phase 4C `vector_accel_mmio.v` verbatim. Existing RV32I assembly and bare-metal
C driver (`firmware/driver/vector_accel.{h,c}`) require **zero modifications**.

| Transaction (from `ST_IDLE` sampling edge) | Elapsed to `mem_ready=1` | Incl. Edges to `mem_ready=1` (`tb cy`, gap) | Elapsed to Master Handshake | `tb cy` Back-to-Back (No Gap) |
| --- | ---: | ---: | ---: | ---: |
| Ordinary R/W, `CLEAR_STATUS`, invalid in-range | `0` | `1` | `1` | `2` |
| Valid `LOAD_A` / `LOAD_B` | `1` | `2` | `2` | `3` |
| Blocking `EXEC` (non-`FDIV`) | `3` | `4` | `4` | `5` |
| Blocking `EXEC` (all-special `FDIV`) | `5` | `6` | `6` | `7` |
| Blocking `EXEC` (finite / mixed `FDIV`) | `33` | `34` | `34` | `35` |

During blocking `EXEC`, `mem_ready` and `STATUS.DONE` stay LOW until all four
lanes complete atomically and the 128-bit snapshot + flags are captured.

## 5. Reset Assumptions & Limitations

- All optimized modules assume synchronous active-high `rst` held for at least
  one rising clock edge before valid transactions begin.
- `mini_soc_ram` uses `$readmemh` for simulation initialization only; a physical
  boot ROM or loader is required for FPGA/ASIC deployment.
- No DMA, interrupts, non-blocking `EXEC`, or new MMIO registers are added in
  Phase 5B.2.
