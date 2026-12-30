/* Phase 4E.2 Small Representative Waveform Run (N = 16, ADD + MUL_LO).
 * Used ONLY to generate a compact focused VCD waveform without dumping
 * large benchmark runs.
 */

#include <stdint.h>
#include "../driver/vector_accel.h"
#include "bench_common.h"
#include "cycle_counter.h"
#include "bench_kernels.h"

#define REP_LEN 16U

static uint32_t g_a[REP_LEN];
static uint32_t g_b[REP_LEN];
static uint32_t g_out_cpu[REP_LEN];
static uint32_t g_out_acc[REP_LEN];

uint32_t main(void)
{
    uint32_t s = 0x13572468U;
    uint32_t i;
    uint32_t c_cpu, c_acc;
    uint32_t st;
    int32_t rc;
    uint32_t errs = 0U;

    bench_record_init(BENCH_SUITE_REP_WAVE);
    for (i = 0U; i < REP_LEN; i++) {
        g_a[i] = bench_rng_next(&s);
        g_b[i] = bench_rng_next(&s);
    }

    /* ADD (N=16) */
    st = bench_cycle_start();
    cpu_vec_add(g_a, g_b, g_out_cpu, REP_LEN);
    c_cpu = bench_cycle_stop(st);
    st = bench_cycle_start();
    rc = acc_vec_op(VACCEL_OP_ADD, g_a, g_b, g_out_acc, REP_LEN);
    c_acc = bench_cycle_stop(st);
    BENCH_RECORD->entries[0].kernel_id = BENCH_KERN_ADD;
    BENCH_RECORD->entries[0].length = REP_LEN;
    BENCH_RECORD->entries[0].cpu_cycles[0] = c_cpu;
    BENCH_RECORD->entries[0].acc_cycles[0] = c_acc;
    BENCH_RECORD->entries[0].cpu_median = c_cpu;
    BENCH_RECORD->entries[0].acc_median = c_acc;
    BENCH_RECORD->entries[0].acc_execs = REP_LEN / 4U;
    BENCH_RECORD->entries[0].passed = (rc == VACCEL_OK);
    for (i = 0U; i < REP_LEN; i++) {
        if (g_out_cpu[i] != g_out_acc[i]) {
            BENCH_RECORD->entries[0].passed = 0U;
        }
    }
    if (!BENCH_RECORD->entries[0].passed) errs++;

    /* MUL_LO (N=16) */
    st = bench_cycle_start();
    cpu_vec_mul_lo(g_a, g_b, g_out_cpu, REP_LEN);
    c_cpu = bench_cycle_stop(st);
    st = bench_cycle_start();
    rc = acc_vec_op(VACCEL_OP_MUL_LO, g_a, g_b, g_out_acc, REP_LEN);
    c_acc = bench_cycle_stop(st);
    BENCH_RECORD->entries[1].kernel_id = BENCH_KERN_MUL_LO;
    BENCH_RECORD->entries[1].length = REP_LEN;
    BENCH_RECORD->entries[1].cpu_cycles[0] = c_cpu;
    BENCH_RECORD->entries[1].acc_cycles[0] = c_acc;
    BENCH_RECORD->entries[1].cpu_median = c_cpu;
    BENCH_RECORD->entries[1].acc_median = c_acc;
    BENCH_RECORD->entries[1].acc_execs = REP_LEN / 4U;
    BENCH_RECORD->entries[1].passed = (rc == VACCEL_OK);
    for (i = 0U; i < REP_LEN; i++) {
        if (g_out_cpu[i] != g_out_acc[i]) {
            BENCH_RECORD->entries[1].passed = 0U;
        }
    }
    if (!BENCH_RECORD->entries[1].passed) errs++;

    BENCH_RECORD->num_entries = 2U;
    BENCH_RECORD->total_errors = errs;
    return (errs == 0U) ? BENCH_PASS_SIG : (BENCH_FAIL_BASE | errs);
}
