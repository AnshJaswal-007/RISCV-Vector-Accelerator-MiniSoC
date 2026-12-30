/* Optimized bare-metal C driver for Phase 5B.2 legacy MMIO and
 * Phase 5B.3 fast direct-operand-bank MMIO interfaces.
 *
 * Keeps firmware/driver/vector_accel.{h,c} completely untouched.
 *
 * Provides TWO independently measurable optimization tiers:
 *   1. Software-only legacy MMIO ("swopt"): runs on unchanged Phase 5B.2
 *      vector_accel_mmio_opt using static inline volatile helpers, zero
 *      redundant calls, and hoisted opcode writes across batch loops.
 *   2. Fast direct-operand-bank MMIO ("fast"): uses Phase 5B.3 extension
 *      offsets 0x80..0xA0 (FAST_A_W0..3, FAST_B_W0..3, FAST_EXEC) to
 *      reduce bus traffic to 15 MMIO txs/vector (checked) or 14 txs/vector
 *      (explicitly result-only).
 *
 * Safety & Error Policy:
 *   - All FP32 operands/results use raw uint32_t bit patterns.
 *   - Arithmetic flags (FLAGS[11:0]) remain strictly separate from MMIO
 *     protocol error (STATUS.PROTO_ERR).
 *   - Result-only helpers are explicitly named and documented: they omit
 *     the FLAGS register read ONLY when requested by the caller, while
 *     still checking STATUS.PROTO_ERR and STATUS.DONE after every EXEC.
 *   - Because EXEC is blocking in hardware, a software loop cannot rescue
 *     a permanently stalled hardware bus; hardware deadlock protection is
 *     verified via RTL protocol checks and simulation watchdogs.
 *   - Array batch helpers validate null pointers, opcode <= 15, and reject
 *     non-multiples of 4 with VACCEL_ERR_BAD_ARG before accessing memory.
 */

#ifndef VECTOR_ACCEL_FAST_H
#define VECTOR_ACCEL_FAST_H

#include <stdint.h>
#include "vector_accel.h"

/* Fast direct-operand-bank extension offsets (formerly reserved) */
#define VACCEL_OFF_FAST_A_W0   ((uint32_t)0x80U)
#define VACCEL_OFF_FAST_A_W1   ((uint32_t)0x84U)
#define VACCEL_OFF_FAST_A_W2   ((uint32_t)0x88U)
#define VACCEL_OFF_FAST_A_W3   ((uint32_t)0x8CU)
#define VACCEL_OFF_FAST_B_W0   ((uint32_t)0x90U)
#define VACCEL_OFF_FAST_B_W1   ((uint32_t)0x94U)
#define VACCEL_OFF_FAST_B_W2   ((uint32_t)0x98U)
#define VACCEL_OFF_FAST_B_W3   ((uint32_t)0x9CU)
#define VACCEL_OFF_FAST_EXEC   ((uint32_t)0xA0U)

#define VACCEL_REG_FAST_A_W0   (VACCEL_BASE_ADDR + VACCEL_OFF_FAST_A_W0)
#define VACCEL_REG_FAST_A_W1   (VACCEL_BASE_ADDR + VACCEL_OFF_FAST_A_W1)
#define VACCEL_REG_FAST_A_W2   (VACCEL_BASE_ADDR + VACCEL_OFF_FAST_A_W2)
#define VACCEL_REG_FAST_A_W3   (VACCEL_BASE_ADDR + VACCEL_OFF_FAST_A_W3)
#define VACCEL_REG_FAST_B_W0   (VACCEL_BASE_ADDR + VACCEL_OFF_FAST_B_W0)
#define VACCEL_REG_FAST_B_W1   (VACCEL_BASE_ADDR + VACCEL_OFF_FAST_B_W1)
#define VACCEL_REG_FAST_B_W2   (VACCEL_BASE_ADDR + VACCEL_OFF_FAST_B_W2)
#define VACCEL_REG_FAST_B_W3   (VACCEL_BASE_ADDR + VACCEL_OFF_FAST_B_W3)
#define VACCEL_REG_FAST_EXEC   (VACCEL_BASE_ADDR + VACCEL_OFF_FAST_EXEC)

/* Inline single-vector helpers (zero function-call overhead) */
static inline void vaccel_fast_write_a(const uint32_t a[4])
{
    volatile uint32_t *base = (volatile uint32_t *)VACCEL_REG_FAST_A_W0;
    base[0] = a[0];
    base[1] = a[1];
    base[2] = a[2];
    base[3] = a[3];
}

static inline void vaccel_fast_write_b(const uint32_t b[4])
{
    volatile uint32_t *base = (volatile uint32_t *)VACCEL_REG_FAST_B_W0;
    base[0] = b[0];
    base[1] = b[1];
    base[2] = b[2];
    base[3] = b[3];
}

static inline void vaccel_fast_read_res(uint32_t out[4])
{
    volatile uint32_t *base = (volatile uint32_t *)VACCEL_REG_RES_W0;
    out[0] = base[0];
    out[1] = base[1];
    out[2] = base[2];
    out[3] = base[3];
}

static inline int32_t vaccel_check_blocking_status(uint32_t *status_out)
{
    uint32_t st = *((volatile uint32_t *)VACCEL_REG_STATUS);
    if (status_out != (uint32_t *)0) {
        *status_out = st;
    }
    if ((st & VACCEL_STATUS_PROTO_ERR_MASK) != 0U) {
        return VACCEL_ERR_PROTOCOL;
    }
    if ((st & VACCEL_STATUS_DONE_MASK) == 0U) {
        return VACCEL_ERR_TIMEOUT;
    }
    return VACCEL_OK;
}

static inline void vaccel_inline_decode_flags(uint32_t raw, vaccel_flags_t *decoded)
{
    decoded->raw = raw;
    decoded->ovf = (uint8_t)((raw >> VACCEL_FLAGS_OVF_SHIFT) & VACCEL_FLAGS_NIBBLE_MASK);
    decoded->exc = (uint8_t)((raw >> VACCEL_FLAGS_EXC_SHIFT) & VACCEL_FLAGS_NIBBLE_MASK);
    decoded->unf = (uint8_t)((raw >> VACCEL_FLAGS_UNF_SHIFT) & VACCEL_FLAGS_NIBBLE_MASK);
}

/* Inline fast-MMIO single-vector checked execution (15 MMIO txs):
 *   4 A writes + 4 B writes + 1 FAST_EXEC + 1 STATUS + 4 RES + 1 FLAGS */
static inline int32_t vaccel_fast_exec_inline(uint32_t opcode,
                                              const uint32_t op_a[4],
                                              const uint32_t op_b[4],
                                              vaccel_result_t *result)
{
    int32_t rc;
    uint32_t st = 0U;

    if ((op_a == (const uint32_t *)0) ||
        (op_b == (const uint32_t *)0) ||
        (result == (vaccel_result_t *)0) ||
        (opcode > VACCEL_OP_RESERVED)) {
        return VACCEL_ERR_BAD_ARG;
    }

    vaccel_fast_write_a(op_a);
    vaccel_fast_write_b(op_b);
    *((volatile uint32_t *)VACCEL_REG_FAST_EXEC) = opcode;

    rc = vaccel_check_blocking_status(&st);
    result->status_raw = st;
    if (rc != VACCEL_OK) {
        return rc;
    }

    vaccel_fast_read_res(result->res);
    vaccel_inline_decode_flags(*((volatile uint32_t *)VACCEL_REG_FLAGS), &result->flags);
    return VACCEL_OK;
}

/* Inline fast-MMIO result-only execution (14 MMIO txs; omits FLAGS read only) */
static inline int32_t vaccel_fast_exec_result_only_inline(uint32_t opcode,
                                                          const uint32_t op_a[4],
                                                          const uint32_t op_b[4],
                                                          uint32_t out[4])
{
    if ((op_a == (const uint32_t *)0) ||
        (op_b == (const uint32_t *)0) ||
        (out == (uint32_t *)0) ||
        (opcode > VACCEL_OP_RESERVED)) {
        return VACCEL_ERR_BAD_ARG;
    }

    vaccel_fast_write_a(op_a);
    vaccel_fast_write_b(op_b);
    *((volatile uint32_t *)VACCEL_REG_FAST_EXEC) = opcode;

    {
        int32_t rc = vaccel_check_blocking_status((uint32_t *)0);
        if (rc != VACCEL_OK) {
            return rc;
        }
    }

    vaccel_fast_read_res(out);
    return VACCEL_OK;
}

/* Non-inline public APIs implemented in vector_accel_fast.c */
int32_t vaccel_swopt_execute(uint32_t opcode,
                             const uint32_t op_a[4],
                             const uint32_t op_b[4],
                             vaccel_result_t *result);

int32_t vaccel_swopt_batch_checked(uint32_t opcode,
                                   const uint32_t *a,
                                   const uint32_t *b,
                                   uint32_t *out,
                                   uint32_t n);

int32_t vaccel_swopt_batch_result_only(uint32_t opcode,
                                       const uint32_t *a,
                                       const uint32_t *b,
                                       uint32_t *out,
                                       uint32_t n);

int32_t vaccel_swopt_dot_result_only(const uint32_t *a,
                                     const uint32_t *b,
                                     uint32_t n,
                                     uint32_t *dot_out);

int32_t vaccel_swopt_dot_checked(const uint32_t *a,
                                 const uint32_t *b,
                                 uint32_t n,
                                 uint32_t *dot_out);

int32_t vaccel_fast_execute(uint32_t opcode,
                            const uint32_t op_a[4],
                            const uint32_t op_b[4],
                            vaccel_result_t *result);

int32_t vaccel_fast_execute_result_only(uint32_t opcode,
                                        const uint32_t op_a[4],
                                        const uint32_t op_b[4],
                                        uint32_t out[4]);

int32_t vaccel_fast_batch_checked(uint32_t opcode,
                                  const uint32_t *a,
                                  const uint32_t *b,
                                  uint32_t *out,
                                  uint32_t n);

int32_t vaccel_fast_batch_result_only(uint32_t opcode,
                                      const uint32_t *a,
                                      const uint32_t *b,
                                      uint32_t *out,
                                      uint32_t n);

int32_t vaccel_fast_dot_checked(const uint32_t *a,
                                const uint32_t *b,
                                uint32_t n,
                                uint32_t *dot_out);

int32_t vaccel_fast_dot_result_only(const uint32_t *a,
                                    const uint32_t *b,
                                    uint32_t n,
                                    uint32_t *dot_out);

#endif /* VECTOR_ACCEL_FAST_H */
