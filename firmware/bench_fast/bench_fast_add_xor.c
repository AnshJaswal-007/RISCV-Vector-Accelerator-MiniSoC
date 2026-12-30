/* Phase 5B.3 Benchmark Suite A: Vector ADD & XOR (N = 4, 16, 64, 256).
 * Select optimization tier via -DBENCH_VARIANT:
 *   0 = SWOPT_CHECKED      (Config C checked: Phase 5B.2 HW + sw-only driver)
 *   1 = SWOPT_RESULT_ONLY  (Config E legacy:  Phase 5B.2 HW + result-only sw)
 *   2 = FAST_CHECKED       (Config D checked: Phase 5B.3 fast HW + 15-tx driver)
 *   3 = FAST_RESULT_ONLY   (Config E fast:    Phase 5B.3 fast HW + 14-tx driver)
 */

#include <stdint.h>
#include "../driver/vector_accel_fast.h"
#include "../bench/bench_common.h"
#include "../bench/cycle_counter.h"
#include "../bench/bench_kernels.h"

#ifndef BENCH_VARIANT
#define BENCH_VARIANT 2
#endif

#define MAX_LEN 256U

static uint32_t g_a[MAX_LEN];
static uint32_t g_b[MAX_LEN];
static uint32_t g_out_cpu[MAX_LEN];
static uint32_t g_out_acc[MAX_LEN];
static const uint32_t g_lengths[4] = { 4U, 16U, 64U, 256U };

static void fill_inputs(uint32_t seed)
{
    uint32_t i, s = seed;
    for (i = 0U; i < MAX_LEN; i++) {
        g_a[i] = bench_rng_next(&s);
        g_b[i] = bench_rng_next(&s);
    }
}

static int32_t run_acc_variant(uint32_t opcode, const uint32_t *a, const uint32_t *b, uint32_t *out, uint32_t n)
{
#if BENCH_VARIANT == 0
    return vaccel_swopt_batch_checked(opcode, a, b, out, n);
#elif BENCH_VARIANT == 1
    return vaccel_swopt_batch_result_only(opcode, a, b, out, n);
#elif BENCH_VARIANT == 2
    return vaccel_fast_batch_checked(opcode, a, b, out, n);
#elif BENCH_VARIANT == 3
    return vaccel_fast_batch_result_only(opcode, a, b, out, n);
#else
#error "Unknown BENCH_VARIANT"
#endif
}

static uint32_t run_vec_bench(uint32_t entry_idx, uint32_t kern_id, uint32_t opcode, uint32_t n)
{
    volatile bench_entry_t *e = &BENCH_RECORD->entries[entry_idx];
    uint32_t t, i, order_flags = 0U, ok = 1U;

    e->kernel_id = kern_id;
    e->length    = n;
    e->acc_execs = n / 4U;

    for (t = 0U; t < BENCH_TRIALS; t++) {
        uint32_t s, c_cpu = 0U, c_acc = 0U;
        int32_t rc = VACCEL_OK;

        if ((t & 1U) == 0U) {
            s = bench_cycle_start();
            if (kern_id == BENCH_KERN_ADD) cpu_vec_add(g_a, g_b, g_out_cpu, n);
            else                           cpu_vec_xor(g_a, g_b, g_out_cpu, n);
            c_cpu = bench_cycle_stop(s);
            bench_clobber_ptr(g_out_cpu);

            s = bench_cycle_start();
            rc = run_acc_variant(opcode, g_a, g_b, g_out_acc, n);
            c_acc = bench_cycle_stop(s);
            bench_clobber_ptr(g_out_acc);
        } else {
            order_flags |= (1U << t);

            s = bench_cycle_start();
            rc = run_acc_variant(opcode, g_a, g_b, g_out_acc, n);
            c_acc = bench_cycle_stop(s);
            bench_clobber_ptr(g_out_acc);

            s = bench_cycle_start();
            if (kern_id == BENCH_KERN_ADD) cpu_vec_add(g_a, g_b, g_out_cpu, n);
            else                           cpu_vec_xor(g_a, g_b, g_out_cpu, n);
            c_cpu = bench_cycle_stop(s);
            bench_clobber_ptr(g_out_cpu);
        }

        e->cpu_cycles[t] = c_cpu;
        e->acc_cycles[t] = c_acc;
        if (rc != VACCEL_OK) ok = 0U;
        for (i = 0U; i < n; i++) {
            uint32_t ref = (kern_id == BENCH_KERN_ADD) ? (g_a[i] + g_b[i]) : (g_a[i] ^ g_b[i]);
            if ((g_out_cpu[i] != ref) || (g_out_acc[i] != ref)) ok = 0U;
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
    uint32_t idx = 0U, li, errs = 0U;

    bench_record_init(BENCH_SUITE_ADD_XOR);
    fill_inputs(0x202604E2U);

    for (li = 0U; li < 4U; li++) {
        if (!run_vec_bench(idx++, BENCH_KERN_ADD, VACCEL_OP_ADD, g_lengths[li])) errs++;
    }
    for (li = 0U; li < 4U; li++) {
        if (!run_vec_bench(idx++, BENCH_KERN_XOR, VACCEL_OP_XOR, g_lengths[li])) errs++;
    }

    BENCH_RECORD->num_entries  = idx;
    BENCH_RECORD->total_errors = errs;
    return (errs == 0U) ? BENCH_PASS_SIG : (BENCH_FAIL_BASE | errs);
}
