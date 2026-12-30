/* Common definitions for Phase 4E.1 bare-metal C verification firmware. */

#ifndef TEST_COMMON_H
#define TEST_COMMON_H

#include <stdint.h>

#define DBG_SIG_ADDR ((uint32_t)0x50000000U)
#define PASS_SIG     ((uint32_t)0x600D600DU)

/* Distinct failure signature families:
 *   0xBAD0_1xxx : Integer/Reserved vector result/flag mismatch
 *   0xBAD0_2xxx : Protocol/error-handling check failure
 *   0xBAD0_3xxx : FP32 vector result/flag mismatch
 *   0xBAD0_4xxx : FP32 arithmetic Exception vs protocol error separation fail
 *   0xBAD0_E001 : Deliberate corrupted-expectation negative test failure
 */
#define FAIL_INT_VEC_BASE     ((uint32_t)0xBAD01000U)
#define FAIL_PROTO_BASE       ((uint32_t)0xBAD02000U)
#define FAIL_FP_VEC_BASE      ((uint32_t)0xBAD03000U)
#define FAIL_FP_SEP_BASE      ((uint32_t)0xBAD04000U)
#define FAIL_NEG_CORRUPT_SIG  ((uint32_t)0xBAD0E001U)

/* Compact packed vector test case (52 bytes per 4-lane vector) */
typedef struct {
    uint8_t  op;
    uint16_t exp_flags;
    uint32_t a[4];
    uint32_t b[4];
    uint32_t exp_res[4];
} vaccel_vec_case_t;

static inline void write_debug_sig(uint32_t sig)
{
    *((volatile uint32_t *)DBG_SIG_ADDR) = sig;
}

static inline void mmio_write8(uint32_t addr, uint8_t val)
{
    *((volatile uint8_t *)addr) = val;
}

static inline void mmio_write16(uint32_t addr, uint16_t val)
{
    *((volatile uint16_t *)addr) = val;
}

#endif /* TEST_COMMON_H */
