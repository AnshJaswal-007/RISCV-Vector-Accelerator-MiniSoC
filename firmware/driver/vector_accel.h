/* Reusable bare-metal C driver for the 128-bit vector_accel_mmio peripheral.
 *
 * Project: PicoRV32 + Vector Accelerator Mini-SoC (Phase 4E.1)
 * Matches rtl/vector_accel_mmio.v (Phase 4C) register map and lane ordering.
 *
 * Design notes:
 *   - All floating-point operands and results are represented as raw uint32_t
 *     IEEE-754 binary32 bit patterns to prevent accidental host/compiler FP
 *     rounding or soft-float library dependencies.
 *   - Arithmetic flags (Overflow, Exception, Underflow) are kept strictly
 *     separate from bus/MMIO protocol errors (STATUS.proto_err).
 */

#ifndef VECTOR_ACCEL_H
#define VECTOR_ACCEL_H

#include <stdint.h>

/* Base address and register byte offsets */
#define VACCEL_BASE_ADDR       ((uint32_t)0x40000000U)

#define VACCEL_OFF_OP_W0       ((uint32_t)0x00U)  /* Lane 0: bits [31:0]   */
#define VACCEL_OFF_OP_W1       ((uint32_t)0x04U)  /* Lane 1: bits [63:32]  */
#define VACCEL_OFF_OP_W2       ((uint32_t)0x08U)  /* Lane 2: bits [95:64]  */
#define VACCEL_OFF_OP_W3       ((uint32_t)0x0CU)  /* Lane 3: bits [127:96] */
#define VACCEL_OFF_OPCODE      ((uint32_t)0x10U)  /* Low 4 bits            */
#define VACCEL_OFF_CMD         ((uint32_t)0x14U)  /* Write-only cmd (RD=0) */
#define VACCEL_OFF_STATUS      ((uint32_t)0x18U)  /* Read-only status      */
#define VACCEL_OFF_RES_W0      ((uint32_t)0x20U)  /* Lane 0 result         */
#define VACCEL_OFF_RES_W1      ((uint32_t)0x24U)  /* Lane 1 result         */
#define VACCEL_OFF_RES_W2      ((uint32_t)0x28U)  /* Lane 2 result         */
#define VACCEL_OFF_RES_W3      ((uint32_t)0x2CU)  /* Lane 3 result         */
#define VACCEL_OFF_FLAGS       ((uint32_t)0x30U)  /* Read-only arith flags */

/* Absolute register addresses */
#define VACCEL_REG_OP_W0       (VACCEL_BASE_ADDR + VACCEL_OFF_OP_W0)
#define VACCEL_REG_OP_W1       (VACCEL_BASE_ADDR + VACCEL_OFF_OP_W1)
#define VACCEL_REG_OP_W2       (VACCEL_BASE_ADDR + VACCEL_OFF_OP_W2)
#define VACCEL_REG_OP_W3       (VACCEL_BASE_ADDR + VACCEL_OFF_OP_W3)
#define VACCEL_REG_OPCODE      (VACCEL_BASE_ADDR + VACCEL_OFF_OPCODE)
#define VACCEL_REG_CMD         (VACCEL_BASE_ADDR + VACCEL_OFF_CMD)
#define VACCEL_REG_STATUS      (VACCEL_BASE_ADDR + VACCEL_OFF_STATUS)
#define VACCEL_REG_RES_W0      (VACCEL_BASE_ADDR + VACCEL_OFF_RES_W0)
#define VACCEL_REG_RES_W1      (VACCEL_BASE_ADDR + VACCEL_OFF_RES_W1)
#define VACCEL_REG_RES_W2      (VACCEL_BASE_ADDR + VACCEL_OFF_RES_W2)
#define VACCEL_REG_RES_W3      (VACCEL_BASE_ADDR + VACCEL_OFF_RES_W3)
#define VACCEL_REG_FLAGS       (VACCEL_BASE_ADDR + VACCEL_OFF_FLAGS)

/* Command register encodings */
#define VACCEL_CMD_LOAD_A      ((uint32_t)0x00000001U)
#define VACCEL_CMD_LOAD_B      ((uint32_t)0x00000002U)
#define VACCEL_CMD_EXEC        ((uint32_t)0x00000004U)
#define VACCEL_CMD_CLEAR_STAT  ((uint32_t)0x00000008U)

/* Status register bit masks */
#define VACCEL_STATUS_DONE_MASK      ((uint32_t)0x00000001U)
#define VACCEL_STATUS_PROTO_ERR_MASK ((uint32_t)0x00000002U)

/* Arithmetic flags register bit fields (4 bits per flag, bit i = lane i) */
#define VACCEL_FLAGS_OVF_SHIFT ((uint32_t)0U)
#define VACCEL_FLAGS_EXC_SHIFT ((uint32_t)4U)
#define VACCEL_FLAGS_UNF_SHIFT ((uint32_t)8U)
#define VACCEL_FLAGS_NIBBLE_MASK ((uint32_t)0x0FU)

/* Unified ALU opcode constants (matching rtl/unified_alu.v) */
#define VACCEL_OP_FADD         ((uint32_t)0U)
#define VACCEL_OP_FMUL         ((uint32_t)1U)
#define VACCEL_OP_FDIV         ((uint32_t)2U)
#define VACCEL_OP_FSUB         ((uint32_t)3U)
#define VACCEL_OP_OR           ((uint32_t)4U)
#define VACCEL_OP_AND          ((uint32_t)5U)
#define VACCEL_OP_XOR          ((uint32_t)6U)
#define VACCEL_OP_SLL          ((uint32_t)7U)
#define VACCEL_OP_SRA          ((uint32_t)8U)
#define VACCEL_OP_FCVT         ((uint32_t)9U)
#define VACCEL_OP_NOT          ((uint32_t)10U)
#define VACCEL_OP_ADD          ((uint32_t)11U)
#define VACCEL_OP_SUB          ((uint32_t)12U)
#define VACCEL_OP_MUL_HI       ((uint32_t)13U)
#define VACCEL_OP_MUL_LO       ((uint32_t)14U)
#define VACCEL_OP_RESERVED     ((uint32_t)15U)

/* Driver return codes */
#define VACCEL_OK              ((int32_t)0)
#define VACCEL_ERR_TIMEOUT     ((int32_t)-1)
#define VACCEL_ERR_PROTOCOL    ((int32_t)-2)
#define VACCEL_ERR_BAD_ARG     ((int32_t)-3)

/* Default bounded polling limit for EXEC completion */
#define VACCEL_DEFAULT_POLL_LIMIT ((uint32_t)64U)

/* Decoded arithmetic flags (distinct from MMIO protocol error) */
typedef struct {
    uint32_t raw;   /* Raw FLAGS register value                         */
    uint8_t  ovf;   /* Overflow / ADD carry-out bitmap [3:0] (lane 3..0)*/
    uint8_t  exc;   /* Arithmetic Exception bitmap [3:0] (lane 3..0)    */
    uint8_t  unf;   /* Underflow bitmap [3:0] (lane 3..0)               */
} vaccel_flags_t;

/* Complete vector execution output snapshot */
typedef struct {
    uint32_t       res[4];     /* Lane 0..3 raw 32-bit results           */
    vaccel_flags_t flags;      /* Decoded arithmetic flags               */
    uint32_t       status_raw; /* Raw STATUS register after completion   */
} vaccel_result_t;

/* Low-level volatile 32-bit MMIO helpers */
static inline void vaccel_mmio_write32(uint32_t addr, uint32_t value)
{
    *((volatile uint32_t *)addr) = value;
}

static inline uint32_t vaccel_mmio_read32(uint32_t addr)
{
    return *((volatile uint32_t *)addr);
}

/* Driver API */
void     vaccel_stage_operand(const uint32_t words[4]);
void     vaccel_load_a(const uint32_t words[4]);
void     vaccel_load_b(const uint32_t words[4]);
void     vaccel_set_opcode(uint32_t opcode);
void     vaccel_issue_cmd(uint32_t cmd);
void     vaccel_exec_start(void);
uint32_t vaccel_read_status(void);
void     vaccel_clear_status(void);
void     vaccel_read_results(uint32_t out[4]);
uint32_t vaccel_read_flags_raw(void);
void     vaccel_decode_flags(uint32_t raw, vaccel_flags_t *decoded);
void     vaccel_read_flags(vaccel_flags_t *decoded);
int32_t  vaccel_wait_done(uint32_t max_polls, uint32_t *status_out);

/* High-level blocking vector operation:
 *   Loads operand A, loads operand B, sets opcode, executes, polls for
 *   completion within max_polls, checks for MMIO protocol error (without
 *   conflating arithmetic Exception), and captures result + decoded flags.
 */
int32_t vaccel_execute(uint32_t opcode,
                       const uint32_t op_a[4],
                       const uint32_t op_b[4],
                       uint32_t max_polls,
                       vaccel_result_t *result);

#endif /* VECTOR_ACCEL_H */
