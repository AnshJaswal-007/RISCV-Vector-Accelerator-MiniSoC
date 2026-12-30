# Fast Direct-Operand-Bank MMIO Architecture (`Phase 5B.3`)

## Overview
`rtl/optimized/vector_accel_mmio_fast.v` wraps the unmodified Phase 5B.2
`vector_unified_alu_opt` (four parallel 32-bit lanes with per-lane iterative
FP32 dividers) inside a backward-compatible PicoRV32 native valid/ready MMIO
controller (`0x4000_0000`–`0x4000_00FF`).

`rtl/optimized/mini_soc_top_fast.v` instantiates the unmodified PicoRV32
(`RV32I`), `mini_soc_ram` (`16 KiB`), debug signature register (`0x5000_0000`),
and `vector_accel_mmio_fast`.

## Address Map (`0x4000_0000` + offset)

| Offset | Name | Access | Description |
| --- | --- | --- | --- |
| `0x00`–`0x0C` | `OP_W0..W3` | R/W | Legacy 128-bit staging register (isolated from fast banks) |
| `0x10` | `OPCODE` | R/W | Legacy opcode `[3:0]` (clears `DONE` on write; unused by `FAST_EXEC`) |
| `0x14` | `CMD` | W (R=0) | Legacy commands: `1=LOAD_A`, `2=LOAD_B`, `4=EXEC`, `8=CLEAR_STATUS` |
| `0x18` | `STATUS` | R | Bit 0 = `DONE`, Bit 1 = sticky `PROTO_ERR` |
| `0x20`–`0x2C` | `RES_W0..W3` | R | Atomic 128-bit result snapshot (word 0 = `[31:0]`) |
| `0x30` | `FLAGS` | R | `[3:0]=Overflow`, `[7:4]=Exception`, `[11:8]=Underflow` |
| `0x80`–`0x8C` | `FAST_A_W0..W3` | R/W | Direct operand-A staging bank; sets `fast_a_mask_q[i]` |
| `0x90`–`0x9C` | `FAST_B_W0..W3` | R/W | Direct operand-B staging bank; sets `fast_b_mask_q[i]` |
| `0xA0` | `FAST_EXEC` | W (R=0) | `[3:0]=opcode`, `[31:4]=0`; launches internal `LOAD_A→LOAD_B→EXEC` |
| Other | Reserved | R=0 / err | Sets sticky `PROTO_ERR=1`; snapshots untouched |

Offsets `0x80`–`0xA0` were previously reserved; an audit confirmed zero
conflicts with archived Phase 4C–5B.2 negative-access tests (`0x1C`, `0x34`,
`0xFC`). All remaining reserved offsets retain their original error behavior.

## Fresh-Word Mask and Bank-Isolation Rules
- `fast_a_q[127:0]` and `fast_b_q[127:0]` are independent of legacy `staging_q`.
- Each full-word aligned write to `FAST_A_Wi`/`FAST_B_Wi` updates its 32-bit
  word and sets bit `i` of `fast_a_mask_q`/`fast_b_mask_q` without starting
  execution or modifying snapshots.
- `FAST_EXEC` is accepted **only** when aligned, `mem_wstrb == 4'b1111`,
  `mem_wdata[31:4] == 28'd0`, `fast_a_mask_q == 4'b1111`, and
  `fast_b_mask_q == 4'b1111`.
- Rejected `FAST_EXEC` sets sticky `PROTO_ERR=1`, acknowledges immediately,
  does not dispatch execution, and **preserves** both result/flag snapshots
  and any validly staged fresh operand words/masks.
- Accepted `FAST_EXEC` latches `fast_op_q`, clears both fresh-word masks so
  subsequent calls cannot silently reuse stale operands, and drives internal
  `ST_FAST_LOAD_A → ST_FAST_LOAD_B → ST_EXEC_REQ → ST_EXEC_WAIT → ST_RESP`.
- Active-high synchronous `rst` clears both banks, masks, `fast_op_q`,
  `fast_mode_q`, legacy registers, snapshots, and status flags.

## Verified Blocking Transaction Latency
Measured directly from rising-edge timestamps in VCD (`10 ns` clock period,
from `ST_IDLE` sampling edge to `mem_ready=1`; no-gap back-to-back adds +1):

| Transaction | Elapsed Periods | Inclusive Rising Edges |
| --- | --- | --- |
| Ordinary R/W, `CLEAR_STATUS`, rejected `FAST_EXEC` | `0` | `1` |
| Legacy `LOAD_A` / `LOAD_B` | `1` | `2` |
| Legacy `EXEC` (non-FDIV / spec-FDIV / fin-or-mix-FDIV) | `3` / `5` / `33` | `4` / `6` / `34` |
| `FAST_EXEC` (non-FDIV / spec-FDIV / fin-or-mix-FDIV) | `5` / `7` / `35` | `6` / `8` / `36` |

## Limitations
- Single-outstanding blocking MMIO transaction (no DMA, no posted execution,
  no custom RISC-V instructions).
- Generic Yosys cell counts are structural metrics only — not silicon area,
  timing (`MHz`/`ns`), or power.
