# Bare-Metal C Driver Documentation: `vector_accel` (Phase 4E.1)

Files:
- Header: [vector_accel.h](../firmware/driver/vector_accel.h)
- Implementation: [vector_accel.c](../firmware/driver/vector_accel.c)
- Startup & linker script: [c_start.S](../firmware/c_start.S), [c_link.ld](../firmware/c_link.ld)

## 1. Design Principles

- **Freestanding RV32I:** Zero standard C library, OS, or soft-float dependencies (`-march=rv32i -mabi=ilp32 -ffreestanding -nostdlib -nostartfiles -fno-builtin`).
- **Volatile 32-bit MMIO:** Every register read/write uses `volatile uint32_t *` to guarantee exact single-word aligned bus transfers (`mem_wstrb` = `4'b0000` or `4'b1111`).
- **Raw IEEE-754 binary32 bit patterns:** All floating-point operands and results are passed as `uint32_t` arrays so host/compiler rounding can never alter test inputs or expected results.
- **Flag separation:** Arithmetic flags (`ovf`, `exc`, `unf` from `FLAGS` at `0x4000_0030`) are strictly separated from MMIO protocol errors (`STATUS.proto_err` at `0x4000_0018` bit 1).

## 2. Register Map, Commands, and Opcodes

### MMIO Base: `VACCEL_BASE_ADDR = 0x40000000`

| Constant | Offset | Access | Description |
| --- | --- | --- | --- |
| `VACCEL_REG_OP_W0`–`W3` | `0x00`–`0x0C` | R/W | Staging operand words (`W0` = lane 0 `[31:0]`, `W3` = lane 3 `[127:96]`) |
| `VACCEL_REG_OPCODE` | `0x10` | R/W | Low 4 bits select `Operation[3:0]`; clears `STATUS.done` |
| `VACCEL_REG_CMD` | `0x14` | W (RD=`0`) | `LOAD_A=1`, `LOAD_B=2`, `EXEC=4`, `CLEAR_STAT=8` |
| `VACCEL_REG_STATUS` | `0x18` | RO | Bit 0: `DONE` (`0x1`); bit 1: sticky `PROTO_ERR` (`0x2`) |
| `VACCEL_REG_RES_W0`–`W3` | `0x20`–`0x2C` | RO | Captured 128-bit result snapshot (`W0` = lane 0, `W3` = lane 3) |
| `VACCEL_REG_FLAGS` | `0x30` | RO | `[3:0]=OVF`, `[7:4]=EXC`, `[11:8]=UNF`, `[31:12]=0` |

### Opcodes

| Constant | Value | Meaning |
| --- | --- | --- |
| `VACCEL_OP_FADD` | `0` | FP32 addition (RNE) |
| `VACCEL_OP_FMUL` | `1` | FP32 multiplication (RNE) |
| `VACCEL_OP_FDIV` | `2` | FP32 division (RNE, merged invalid/div-by-0 `EXC`) |
| `VACCEL_OP_FSUB` | `3` | FP32 subtraction (RNE) |
| `VACCEL_OP_OR` | `4` | Bitwise OR |
| `VACCEL_OP_AND` | `5` | Bitwise AND |
| `VACCEL_OP_XOR` | `6` | Bitwise XOR |
| `VACCEL_OP_SLL` | `7` | Logical left shift (`B[4:0]`) |
| `VACCEL_OP_SRA` | `8` | Arithmetic right shift (`B[4:0]`) |
| `VACCEL_OP_FCVT` | `9` | FP32 operand A to signed INT32 (RTZ) |
| `VACCEL_OP_NOT` | `10` | Bitwise NOT of operand A |
| `VACCEL_OP_ADD` | `11` | Unsigned 32-bit addition (`OVF` = carry-out) |
| `VACCEL_OP_SUB` | `12` | Modulo-2³² subtraction |
| `VACCEL_OP_MUL_HI` | `13` | Unsigned 64-bit multiply high word |
| `VACCEL_OP_MUL_LO` | `14` | Unsigned 64-bit multiply low word |
| `VACCEL_OP_RESERVED` | `15` | Reserved (returns 0 result and 0 flags) |

## 3. Data Types & Return Codes

```c
typedef struct {
    uint32_t raw;   /* Raw FLAGS register value */
    uint8_t  ovf;   /* Overflow / ADD carry-out bitmap [3:0] */
    uint8_t  exc;   /* Arithmetic Exception bitmap [3:0] */
    uint8_t  unf;   /* Underflow bitmap [3:0] */
} vaccel_flags_t;

typedef struct {
    uint32_t       res[4];     /* Lane 0..3 raw 32-bit results */
    vaccel_flags_t flags;      /* Decoded arithmetic flags */
    uint32_t       status_raw; /* Raw STATUS after completion */
} vaccel_result_t;
```

| Code | Value | Meaning |
| --- | --- | --- |
| `VACCEL_OK` | `0` | Completed with `DONE=1` and `PROTO_ERR=0` (arithmetic `EXC` may still be nonzero) |
| `VACCEL_ERR_TIMEOUT` | `-1` | `DONE` was not asserted within `max_polls` reads |
| `VACCEL_ERR_PROTOCOL` | `-2` | `STATUS.PROTO_ERR` was set |
| `VACCEL_ERR_BAD_ARG` | `-3` | Null pointer or `max_polls == 0` |

## 4. API Reference

| Function | Purpose |
| --- | --- |
| `vaccel_mmio_write32(addr, value)` | Inline `volatile uint32_t` store |
| `vaccel_mmio_read32(addr)` | Inline `volatile uint32_t` load |
| `vaccel_stage_operand(words)` | Writes `words[0..3]` to `OP_W0..W3` |
| `vaccel_load_a(words)` | Stages `words[0..3]` and issues `CMD_LOAD_A` |
| `vaccel_load_b(words)` | Stages `words[0..3]` and issues `CMD_LOAD_B` |
| `vaccel_set_opcode(opcode)` | Writes `opcode & 0xF` to `OPCODE` |
| `vaccel_issue_cmd(cmd)` | Writes raw command value to `CMD` (also used for negative protocol tests) |
| `vaccel_exec_start()` | Issues `CMD_EXEC` |
| `vaccel_read_status()` | Reads `STATUS` |
| `vaccel_clear_status()` | Issues `CMD_CLEAR_STAT` (clears `DONE` and `PROTO_ERR`; snapshots untouched) |
| `vaccel_read_results(out)` | Reads `RES_W0..W3` into `out[0..3]` |
| `vaccel_read_flags_raw()` | Reads raw `FLAGS` |
| `vaccel_decode_flags(raw, decoded)` | Splits raw `FLAGS` into `ovf`, `exc`, `unf` 4-bit lane bitmaps |
| `vaccel_read_flags(decoded)` | Reads and decodes `FLAGS` |
| `vaccel_wait_done(max_polls, status_out)` | Bounded polling for completion. Checks `STATUS.PROTO_ERR` **before** `DONE` on every poll (returning `VACCEL_ERR_PROTOCOL` even if `DONE=0`), updates `status_out` on all paths, performs no extra read after `max_polls`, and returns `VACCEL_ERR_BAD_ARG` if `max_polls == 0`. |
| `vaccel_execute(opcode, op_a, op_b, max_polls, result)` | High-level helper: validates non-null pointers, `max_polls > 0`, and `opcode <= 15` (`VACCEL_OP_RESERVED`) before any MMIO access; then `load_a` → `load_b` → `set_opcode` → `exec_start` → `wait_done` → `read_results` + `read_flags`. |

## 5. Usage Example

```c
static const uint32_t a[4] = { 0x3FC00000U, 0x3F800001U, 0x40500000U, 0x7F800001U };
static const uint32_t b[4] = { 0x40100000U, 0x33800000U, 0xC0500000U, 0x3F800000U };
vaccel_result_t res;

int32_t rc = vaccel_execute(VACCEL_OP_FADD, a, b, VACCEL_DEFAULT_POLL_LIMIT, &res);
if (rc == VACCEL_OK) {
    /* Lane 3 sNaN sets res.flags.exc bit 3 while rc remains VACCEL_OK */
}
```
