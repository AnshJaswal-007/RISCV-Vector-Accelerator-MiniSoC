/* Shared CPU-only and accelerator-assisted benchmark kernels (Phase 4E.2).
 *
 * Both paths operate on identical uint32_t RAM arrays and are compiled with
 * identical optimization flags (-O2 -march=rv32i -mabi=ilp32).
 * Accelerator-assisted kernels use the exact verified vector_accel driver
 * (vaccel_execute), so all normal end-to-end MMIO, staging, status-polling,
 * and flag-decoding overheads are honestly included.
 */

#ifndef BENCH_KERNELS_H
#define BENCH_KERNELS_H

#include <stdint.h>
#include "../driver/vector_accel.h"
#include "bench_common.h"

/* ---------------- CPU-only RV32I baselines ---------------- */

static __attribute__((noinline, unused)) void cpu_vec_add(const uint32_t *a, const uint32_t *b, uint32_t *out, uint32_t n)
{
    uint32_t i;
    for (i = 0U; i < n; i++) {
        out[i] = a[i] + b[i];
    }
}

static __attribute__((noinline, unused)) void cpu_vec_xor(const uint32_t *a, const uint32_t *b, uint32_t *out, uint32_t n)
{
    uint32_t i;
    for (i = 0U; i < n; i++) {
        out[i] = a[i] ^ b[i];
    }
}

static __attribute__((noinline, unused)) void cpu_vec_mul_lo(const uint32_t *a, const uint32_t *b, uint32_t *out, uint32_t n)
{
    uint32_t i;
    for (i = 0U; i < n; i++) {
        /* Uses RV32I libgcc software __mulsi3 */
        out[i] = a[i] * b[i];
    }
}

static __attribute__((noinline, unused)) uint32_t cpu_vec_dot(const uint32_t *a, const uint32_t *b, uint32_t n)
{
    uint32_t i;
    uint32_t sum = 0U;
    for (i = 0U; i < n; i++) {
        sum += a[i] * b[i];
    }
    return sum;
}

/* -------- Accelerator-assisted kernels (existing C driver) -------- */

static __attribute__((noinline, unused)) int32_t acc_vec_op(uint32_t opcode, const uint32_t *a, const uint32_t *b, uint32_t *out, uint32_t n)
{
    uint32_t i;
    vaccel_result_t res;

    for (i = 0U; i < n; i += 4U) {
        int32_t rc = vaccel_execute(opcode, &a[i], &b[i], VACCEL_DEFAULT_POLL_LIMIT, &res);
        if (rc != VACCEL_OK) {
            return rc;
        }
        out[i + 0U] = res.res[0];
        out[i + 1U] = res.res[1];
        out[i + 2U] = res.res[2];
        out[i + 3U] = res.res[3];
    }
    return VACCEL_OK;
}

/* Parallel MUL_LO on accelerator + CPU-side modulo-2^32 reduction.
 * Note: The accelerator does NOT perform a hardware reduction. */
static __attribute__((noinline, unused)) int32_t acc_vec_dot(const uint32_t *a, const uint32_t *b, uint32_t n, uint32_t *dot_out)
{
    uint32_t i;
    uint32_t sum = 0U;
    vaccel_result_t res;

    for (i = 0U; i < n; i += 4U) {
        int32_t rc = vaccel_execute(VACCEL_OP_MUL_LO, &a[i], &b[i], VACCEL_DEFAULT_POLL_LIMIT, &res);
        if (rc != VACCEL_OK) {
            return rc;
        }
        sum += res.res[0];
        sum += res.res[1];
        sum += res.res[2];
        sum += res.res[3];
    }
    *dot_out = sum;
    return VACCEL_OK;
}

#endif /* BENCH_KERNELS_H */
