# Optimized C Driver Guide (`vector_accel_fast`) — Phase 5B.3

`firmware/driver/vector_accel_fast.h` and `firmware/driver/vector_accel_fast.c`
provide two independently measurable software tiers while leaving the original
verified driver (`firmware/driver/vector_accel.{h,c}`) completely unmodified.

## Tier Summary

| Tier | Prefix | Hardware Target | Opcode Handling | MMIO Txs / 4-Lane Vector (Checked) | MMIO Txs / 4-Lane Vector (Result-Only) |
| --- | --- | --- | --- | --- | --- |
| Original (baseline) | `vaccel_` | Phase 4E.2 / 5B.2 / 5B.3 | Written per vector | 18 (12 W + 6 R) | N/A |
| Software-only legacy | `vaccel_swopt_` | Phase 5B.2 or 5B.3 | Hoisted outside batch loop | 17 (+1 W/call) (11 W + 6 R) | 16 (+1 W/call) (11 W + 5 R) |
| Fast direct-bank | `vaccel_fast_` | Phase 5B.3 only (`0x80..0xA0`) | Embedded in `FAST_EXEC` | 15 (9 W + 6 R) | 14 (9 W + 5 R) |

## API Reference

### Register Extensions
- `VACCEL_REG_FAST_A_W0..W3` = `0x4000_0080..0x4000_008C`
- `VACCEL_REG_FAST_B_W0..W3` = `0x4000_0090..0x4000_009C`
- `VACCEL_REG_FAST_EXEC`     = `0x4000_00A0` (write `[3:0]=opcode, [31:4]=0`; read returns `0`)

### Inline Helpers (`vector_accel_fast.h`)
- `vaccel_fast_write_a(const uint32_t a[4])`
- `vaccel_fast_write_b(const uint32_t b[4])`
- `vaccel_fast_read_res(uint32_t out[4])`
- `vaccel_check_blocking_status(uint32_t *status_out)` — checks `STATUS.PROTO_ERR` **before** `STATUS.DONE`, returning `VACCEL_ERR_PROTOCOL`, `VACCEL_ERR_TIMEOUT`, or `VACCEL_OK`.
- `vaccel_inline_decode_flags(uint32_t raw, vaccel_flags_t *decoded)`
- `vaccel_fast_exec_inline(...)` — 15 MMIO transactions (checked + decoded flags).
- `vaccel_fast_exec_result_only_inline(...)` — 14 MMIO transactions (omits `FLAGS` read only; still checks `STATUS.PROTO_ERR` and `STATUS.DONE`).

### Software-Only Legacy Functions (`vaccel_swopt_*`)
- `vaccel_swopt_execute(opcode, op_a, op_b, result)`
- `vaccel_swopt_batch_checked(opcode, a, b, out, n)`
- `vaccel_swopt_batch_result_only(opcode, a, b, out, n)`
- `vaccel_swopt_dot_checked(a, b, n, dot_out)`
- `vaccel_swopt_dot_result_only(a, b, n, dot_out)`

### Fast Direct-Bank Functions (`vaccel_fast_*`)
- `vaccel_fast_execute(opcode, op_a, op_b, result)`
- `vaccel_fast_execute_result_only(opcode, op_a, op_b, out)`
- `vaccel_fast_batch_checked(opcode, a, b, out, n)`
- `vaccel_fast_batch_result_only(opcode, a, b, out, n)`
- `vaccel_fast_dot_checked(a, b, n, dot_out)`
- `vaccel_fast_dot_result_only(a, b, n, dot_out)`

## Safety and Error Policy
- **Checked benchmark batch helpers vs full single-vector checked API:**
  - **Full single-vector checked API** (`vaccel_execute`, `vaccel_swopt_execute`, `vaccel_fast_execute`, `vaccel_fast_exec_inline`): validates arguments, runs the vector operation, checks `STATUS.PROTO_ERR` before `STATUS.DONE`, reads all four result words, reads `FLAGS` (`0x4000_0030`), and **decodes and returns** both `result->status_raw` and `result->flags` (`raw`, `ovf`, `exc`, `unf`).
  - **Checked benchmark batch helpers** (`vaccel_swopt_batch_checked`, `vaccel_swopt_dot_checked`, `vaccel_fast_batch_checked`, `vaccel_fast_dot_checked`): preserve identical MMIO read traffic per 4-lane vector (`1` `STATUS` + `4` `RES` + `1` `FLAGS` = `6` reads) by checking `STATUS.PROTO_ERR` and `STATUS.DONE` and reading `FLAGS` (`0x4000_0030`), then **discarding the `FLAGS` value** (`(void)raw_flg;`) when the benchmark workload does not consume arithmetic flags.
  - **Result-only helpers** (`vaccel_swopt_batch_result_only`, `vaccel_swopt_dot_result_only`, `vaccel_fast_execute_result_only`, `vaccel_fast_exec_result_only_inline`, `vaccel_fast_batch_result_only`, `vaccel_fast_dot_result_only`): explicitly omit **only** the `FLAGS` register read (`0x4000_0030`) when requested by the caller (e.g., modulo-2³² integer kernels that do not consume carry/exception/underflow flags). `STATUS.PROTO_ERR` and `STATUS.DONE` are still checked after every execution.
- **Raw IEEE-754 bits:** All FP32 operands and results are passed as `uint32_t`.
- **Argument validation before MMIO:** Null pointers, `opcode > 15` (opcode `15` remains valid for reserved-opcode testing), and non-multiple-of-4 batch lengths return `VACCEL_ERR_BAD_ARG` without issuing any MMIO transaction.
- **Separate error domains:** Arithmetic `Exception` (`FLAGS[7:4]`) never sets `STATUS.PROTO_ERR`, and MMIO protocol errors never overwrite result or flag snapshots.
- **Blocking `EXEC` caveat:** Because `EXEC`/`FAST_EXEC` stall the PicoRV32 native valid/ready bus until all four lanes complete, a software polling loop cannot rescue a permanently hung hardware bus. Deadlock freedom is verified via RTL protocol checks and simulation watchdogs.
- **No hardware reduction:** `*_dot_*` helpers perform parallel 4-lane `MUL_LO` on the accelerator and accumulate the 4 products modulo 2³² on PicoRV32.
