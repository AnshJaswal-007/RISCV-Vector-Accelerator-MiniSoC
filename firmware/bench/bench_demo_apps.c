/* Phase 4E.2 Application Demonstrations:
 *   1. Embedded/DSP 16-tap integer FIR-style dot product (timed CPU vs ACC,
 *      parallel MUL_LO + CPU-side reduction, verified vs independent golden).
 *   2. FP32 vector-processing demo (correctness-only; FADD, FMUL, FSUB, FDIV,
 *      FCVT checked against independently generated Python golden bit patterns.
 *      No FP speedup claimed without an equivalent software FP baseline).
 */

#include <stdint.h>
#include "../driver/vector_accel.h"
#include "bench_common.h"
#include "cycle_counter.h"
#include "bench_kernels.h"
#include "demo_vectors.h"

uint32_t main(void)
{
    uint32_t errs = 0U;
    uint32_t t;
    uint32_t i;
    uint32_t lane;
    volatile bench_entry_t *ed = &BENCH_RECORD->entries[0];
    volatile bench_entry_t *ef = &BENCH_RECORD->entries[1];
    uint32_t order_flags = 0U;
    uint32_t dsp_ok = 1U;
    uint32_t fp_ok  = 1U;

    bench_record_init(BENCH_SUITE_DEMO);

    /* 1. DSP 16-tap integer dot product demo (3 alternating trials) */
    ed->kernel_id = BENCH_KERN_DSP_DEMO;
    ed->length    = DSP_DEMO_LEN;
    ed->acc_execs = DSP_DEMO_LEN / 4U;

    for (t = 0U; t < BENCH_TRIALS; t++) {
        uint32_t s, c_cpu = 0U, c_acc = 0U;
        uint32_t dot_cpu = 0U, dot_acc = 0U;
        int32_t rc = VACCEL_OK;

        if ((t & 1U) == 0U) {
            s = bench_cycle_start();
            dot_cpu = cpu_vec_dot(g_dsp_x, g_dsp_h, DSP_DEMO_LEN);
            c_cpu = bench_cycle_stop(s);
            bench_clobber_u32(dot_cpu);

            s = bench_cycle_start();
            rc = acc_vec_dot(g_dsp_x, g_dsp_h, DSP_DEMO_LEN, &dot_acc);
            c_acc = bench_cycle_stop(s);
            bench_clobber_u32(dot_acc);
        } else {
            order_flags |= (1U << t);

            s = bench_cycle_start();
            rc = acc_vec_dot(g_dsp_x, g_dsp_h, DSP_DEMO_LEN, &dot_acc);
            c_acc = bench_cycle_stop(s);
            bench_clobber_u32(dot_acc);

            s = bench_cycle_start();
            dot_cpu = cpu_vec_dot(g_dsp_x, g_dsp_h, DSP_DEMO_LEN);
            c_cpu = bench_cycle_stop(s);
            bench_clobber_u32(dot_cpu);
        }

        ed->cpu_cycles[t] = c_cpu;
        ed->acc_cycles[t] = c_acc;
        if ((rc != VACCEL_OK) || (dot_cpu != DSP_DEMO_GOLDEN_DOT) || (dot_acc != DSP_DEMO_GOLDEN_DOT)) {
            dsp_ok = 0U;
        }
    }

    ed->cpu_median  = bench_median3(ed->cpu_cycles[0], ed->cpu_cycles[1], ed->cpu_cycles[2]);
    ed->acc_median  = bench_median3(ed->acc_cycles[0], ed->acc_cycles[1], ed->acc_cycles[2]);
    ed->passed      = dsp_ok;
    ed->order_flags = order_flags;
    if (!dsp_ok) {
        errs++;
    }

    /* 2. FP32 vector-processing demo (correctness-only; 5 x 4-lane steps) */
    ef->kernel_id = BENCH_KERN_FP_DEMO;
    ef->length    = FP_DEMO_STEPS * 4U;
    ef->acc_execs = FP_DEMO_STEPS;

    for (i = 0U; i < FP_DEMO_STEPS; i++) {
        const fp_demo_step_t *st = &g_fp_demo[i];
        vaccel_result_t res;
        int32_t rc = vaccel_execute((uint32_t)st->op, st->a, st->b, VACCEL_DEFAULT_POLL_LIMIT, &res);
        if (rc != VACCEL_OK) {
            fp_ok = 0U;
            continue;
        }
        for (lane = 0U; lane < 4U; lane++) {
            if (res.res[lane] != st->exp_res[lane]) {
                fp_ok = 0U;
            }
        }
        if (res.flags.raw != (uint32_t)st->exp_flags) {
            fp_ok = 0U;
        }
    }

    ef->passed = fp_ok;
    if (!fp_ok) {
        errs++;
    }

    BENCH_RECORD->num_entries  = 2U;
    BENCH_RECORD->total_errors = errs;
    return (errs == 0U) ? BENCH_PASS_SIG : (BENCH_FAIL_BASE | errs);
}
