/* Phase 4E.2 Benchmark Suite B: Vector MUL_LO and Dot Product (N = 4, 16, 64, 256).
 *
 * CPU-only multiplication uses RV32I libgcc software __mulsi3.
 * Accelerator-assisted dot product uses MUL_LO for parallel 4-lane products
 * and CPU-side modulo-2^32 accumulation (no hardware reduction claimed).
 */

#include <stdint.h>
#include "../driver/vector_accel.h"
#include "bench_common.h"
#include "cycle_counter.h"
#include "bench_kernels.h"

#define MAX_LEN 256U

static uint32_t g_a[MAX_LEN];
static uint32_t g_b[MAX_LEN];
static uint32_t g_out_cpu[MAX_LEN];
static uint32_t g_out_acc[MAX_LEN];

static const uint32_t g_lengths[4] = { 4U, 16U, 64U, 256U };

static void fill_inputs(uint32_t seed)
{
    uint32_t i;
    uint32_t s = seed;
    for (i = 0U; i < MAX_LEN; i++) {
        g_a[i] = bench_rng_next(&s);
        g_b[i] = bench_rng_next(&s);
    }
}

static uint32_t run_mul_bench(uint32_t entry_idx, uint32_t n)
{
    volatile bench_entry_t *e = &BENCH_RECORD->entries[entry_idx];
    uint32_t t;
    uint32_t i;
    uint32_t order_flags = 0U;
    uint32_t ok = 1U;

    e->kernel_id = BENCH_KERN_MUL_LO;
    e->length    = n;
    e->acc_execs = n / 4U;

    for (t = 0U; t < BENCH_TRIALS; t++) {
        uint32_t s, c_cpu = 0U, c_acc = 0U;
        int32_t rc = VACCEL_OK;

        if ((t & 1U) == 0U) {
            s = bench_cycle_start();
            cpu_vec_mul_lo(g_a, g_b, g_out_cpu, n);
            c_cpu = bench_cycle_stop(s);
            bench_clobber_ptr(g_out_cpu);

            s = bench_cycle_start();
            rc = acc_vec_op(VACCEL_OP_MUL_LO, g_a, g_b, g_out_acc, n);
            c_acc = bench_cycle_stop(s);
            bench_clobber_ptr(g_out_acc);
        } else {
            order_flags |= (1U << t);

            s = bench_cycle_start();
            rc = acc_vec_op(VACCEL_OP_MUL_LO, g_a, g_b, g_out_acc, n);
            c_acc = bench_cycle_stop(s);
            bench_clobber_ptr(g_out_acc);

            s = bench_cycle_start();
            cpu_vec_mul_lo(g_a, g_b, g_out_cpu, n);
            c_cpu = bench_cycle_stop(s);
            bench_clobber_ptr(g_out_cpu);
        }

        e->cpu_cycles[t] = c_cpu;
        e->acc_cycles[t] = c_acc;

        if (rc != VACCEL_OK) {
            ok = 0U;
        }
        for (i = 0U; i < n; i++) {
            if (g_out_cpu[i] != g_out_acc[i]) {
                ok = 0U;
            }
        }
    }

    e->cpu_median  = bench_median3(e->cpu_cycles[0], e->cpu_cycles[1], e->cpu_cycles[2]);
    e->acc_median  = bench_median3(e->acc_cycles[0], e->acc_cycles[1], e->acc_cycles[2]);
    e->passed      = ok;
    e->order_flags = order_flags;
    return ok;
}

static uint32_t run_dot_bench(uint32_t entry_idx, uint32_t n)
{
    volatile bench_entry_t *e = &BENCH_RECORD->entries[entry_idx];
    uint32_t t;
    uint32_t order_flags = 0U;
    uint32_t ok = 1U;

    e->kernel_id = BENCH_KERN_DOT;
    e->length    = n;
    e->acc_execs = n / 4U;

    for (t = 0U; t < BENCH_TRIALS; t++) {
        uint32_t s, c_cpu = 0U, c_acc = 0U;
        uint32_t dot_cpu = 0U, dot_acc = 0U;
        int32_t rc = VACCEL_OK;

        if ((t & 1U) == 0U) {
            s = bench_cycle_start();
            dot_cpu = cpu_vec_dot(g_a, g_b, n);
            c_cpu = bench_cycle_stop(s);
            bench_clobber_u32(dot_cpu);

            s = bench_cycle_start();
            rc = acc_vec_dot(g_a, g_b, n, &dot_acc);
            c_acc = bench_cycle_stop(s);
            bench_clobber_u32(dot_acc);
        } else {
            order_flags |= (1U << t);

            s = bench_cycle_start();
            rc = acc_vec_dot(g_a, g_b, n, &dot_acc);
            c_acc = bench_cycle_stop(s);
            bench_clobber_u32(dot_acc);

            s = bench_cycle_start();
            dot_cpu = cpu_vec_dot(g_a, g_b, n);
            c_cpu = bench_cycle_stop(s);
            bench_clobber_u32(dot_cpu);
        }

        e->cpu_cycles[t] = c_cpu;
        e->acc_cycles[t] = c_acc;

        if ((rc != VACCEL_OK) || (dot_cpu != dot_acc)) {
            ok = 0U;
        }
    }

    e->cpu_median  = bench_median3(e->cpu_cycles[0], e->cpu_cycles[1], e->cpu_cycles[2]);
    e->acc_median  = bench_median3(e->acc_cycles[0], e->acc_cycles[1], e->acc_cycles[2]);
    e->passed      = ok;
    e->order_flags = order_flags;
    return ok;
}

uint32_t main(void)
{
    uint32_t idx = 0U;
    uint32_t li;
    uint32_t errs = 0U;

    bench_record_init(BENCH_SUITE_MUL_DOT);
    fill_inputs(0x5A5A4E2FU);

    for (li = 0U; li < 4U; li++) {
        if (!run_mul_bench(idx++, g_lengths[li])) {
            errs++;
        }
    }
    for (li = 0U; li < 4U; li++) {
        if (!run_dot_bench(idx++, g_lengths[li])) {
            errs++;
        }
    }

    BENCH_RECORD->num_entries  = idx;
    BENCH_RECORD->total_errors = errs;
    return (errs == 0U) ? BENCH_PASS_SIG : (BENCH_FAIL_BASE | errs);
}
