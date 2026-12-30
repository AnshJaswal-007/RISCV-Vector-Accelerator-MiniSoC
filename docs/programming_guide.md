# Programming & Driver Guide (PicoRV32 Mini-SoC)

This guide documents only the **existing verified registers, opcodes, and driver APIs** implemented in `rtl/optimized/vector_accel_mmio_fast.v`, `firmware/driver/vector_accel.{h,c}`, and `firmware/driver/vector_accel_fast.{h,c}`.

## 1. System Memory Map

| Address Range | Size | Target | Notes |
| --- | --- | --- | --- |
| `0x0000_0000` – `0x0000_3FFF` | `16 KiB` | `mini_soc_ram` | Code, data, stack (`sp` starts at `0x0000_4000`); byte/halfword/word R/W |
| `0x4000_0000` – `0x4000_00FF` | `256 B` | `vector_accel_mmio_fast` | Data-only aligned 32-bit R (`0000`) / W (`1111`); instr fetch triggers `bus_err` |
| `0x5000_0000` | `4 B` | Debug signature reg | Aligned 32-bit R/W; firmware writes `0x600D600D` on pass |
| Unmapped / invalid | — | Bus error responder | 1-cycle ack, `mem_rdata=0`, sticky `bus_err` |

## 2. Accelerator Register Map (`VACCEL_BASE_ADDR = 0x4000_0000`)

| Offset | Name | Access | Bits / Function |
| --- | --- | --- | --- |
| `0x00`–`0x0C` | `OP_W0..W3` | R/W | Legacy staging words (`W0` = lane 0 `[31:0]`, `W3` = lane 3 `[127:96]`) |
| `0x10` | `OPCODE` | R/W | `[3:0]` selects legacy `Operation`; clears `STATUS.DONE` on write |
| `0x14` | `CMD` | W (`R=0`) | `1=LOAD_A`, `2=LOAD_B`, `4=EXEC`, `8=CLEAR_STATUS` |
| `0x18` | `STATUS` | RO | Bit 0: `DONE` (`0x1`); Bit 1: sticky `PROTO_ERR` (`0x2`) |
| `0x20`–`0x2C` | `RES_W0..W3` | RO | Captured 128-bit atomic result snapshot (held until next `EXEC` or `rst`) |
| `0x30` | `FLAGS` | RO | `[3:0]=OVF`, `[7:4]=EXC`, `[11:8]=UNF`, `[31:12]=0` |
| `0x80`–`0x8C` | `FAST_A_W0..W3` | R/W | Direct A operand bank; sets `fast_a_mask_q[i]` |
| `0x90`–`0x9C` | `FAST_B_W0..W3` | R/W | Direct B operand bank; sets `fast_b_mask_q[i]` |
| `0xA0` | `FAST_EXEC` | W (`R=0`) | `[3:0]=opcode`, `[31:4]=0`; requires both fresh masks `== 4'b1111` |
| Other | Reserved | `R=0` / err | Sets sticky `PROTO_ERR=1`; preserves snapshots |

## 3. Error Domains & Flag Policies

- **Protocol error (`STATUS.PROTO_ERR`, bit 1):** Sticky hardware error for reserved offsets, unaligned/partial writes, RO writes, invalid `CMD`, nonzero upper bits in `FAST_EXEC`, or `FAST_EXEC` issued before all 8 bank words are written. Never alters result/flag snapshots or valid fresh-word masks. Cleared only by `CLEAR_STATUS (8)` or `rst`.
- **Arithmetic Exception (`FLAGS[7:4]`):** Per-lane IEEE-754/conversion exception bitmap. **Does not** set `STATUS.PROTO_ERR`.
- **Blocking `EXEC` / `FAST_EXEC`:** Both commands stall PicoRV32 (`mem_ready=0`) until all 4 lanes finish atomically. Software polling (`vaccel_wait_done`, `vaccel_check_blocking_status`) checks `PROTO_ERR` **before** `DONE` on every read, but cannot rescue a permanently hung bus (deadlock freedom is enforced by RTL verification and simulation watchdogs).
- **Three driver flag policies:**
  1. **Full single-vector checked API** (`vaccel_execute`, `vaccel_swopt_execute`, `vaccel_fast_execute`): reads, **decodes, and returns** `FLAGS`.
  2. **Checked benchmark batch helpers** (`vaccel_*_batch_checked`, `vaccel_*_dot_checked`): checks `STATUS`, reads `FLAGS`, then **discards `FLAGS`**.
  3. **Result-only helpers** (`vaccel_*_result_only`): checks `STATUS`, intentionally omits `FLAGS` read (`0x30`).

## 4. Verified C Usage Examples

### Full Single-Vector Checked Fast Call (`15` MMIO txs)
```c
#include "vector_accel_fast.h"

/* Raw IEEE-754 binary32 bits: {1.5, 2.0, 3.0, -4.0} / {2.0, 3.0, 0.0, 2.0} */
static const uint32_t a[4] = { 0x3FC00000U, 0x40000000U, 0x40400000U, 0xC0800000U };
static const uint32_t b[4] = { 0x40000000U, 0x40400000U, 0x00000000U, 0x40000000U };
vaccel_result_t res;

int32_t rc = vaccel_fast_execute(VACCEL_OP_FDIV, a, b, &res);
/* rc == VACCEL_OK (0); lane 2 div-by-zero sets res.flags.exc bit 2 (0x4),
 * while PROTO_ERR in res.status_raw stays 0. */
```

### Legacy Fully-Checked Call (`18` MMIO txs, works on Arch A, B, and C)
```c
#include "vector_accel.h"

vaccel_result_t res;
int32_t rc = vaccel_execute(VACCEL_OP_ADD, a, b, VACCEL_DEFAULT_POLL_LIMIT, &res);
```

### Batch Dot Product (Hardware `MUL_LO` + CPU Modulo-2³² Reduction)
```c
#include "vector_accel_fast.h"

uint32_t dot = 0U;
int32_t rc = vaccel_fast_dot_result_only(a_arr, b_arr, 256U, &dot);
/* Returns VACCEL_ERR_BAD_ARG without MMIO access if n is not a multiple of 4 or ptr is NULL. */
```

## 5. Minimal RV32I Assembly Pattern (Debug Pass Signature)
```asm
    li   t0, 0x40000014     # VACCEL_REG_CMD
    li   t1, 8              # CMD_CLEAR_STATUS
    sw   t1, 0(t0)

    li   t2, 0x50000000     # Debug signature register
    li   t3, 0x600D600D     # PASS signature
    sw   t3, 0(t2)
```

See also: [`docs/vector_accel_driver.md`](vector_accel_driver.md), [`docs/fast_vector_accel_driver.md`](fast_vector_accel_driver.md), and [`docs/fast_mmio_architecture.md`](fast_mmio_architecture.md).
