/* Phase 4E.1 Bare-Metal C Verification Suite: FP32 Opcodes
 *
 * Covers opcodes: FADD(0), FMUL(1), FDIV(2), FSUB(3), FCVT(9).
 * Executes 40 four-lane vectors (160 lane evaluations) using raw uint32_t
 * IEEE-754 binary32 bit patterns, verifying every result word and decoded
 * flag (ovf, exc, unf). Also verifies strict separation between arithmetic
 * Exception (FLAGS[7:4]) and MMIO protocol error (STATUS.proto_err).
 */

#include <stdint.h>
#include "../driver/vector_accel.h"
#include "test_common.h"
#include "vec_suite_fp.h"

uint32_t main(void)
{
    vaccel_result_t res;
    uint32_t i;
    uint32_t lane;
    int32_t  rc;
    uint32_t seen_arith_exc = 0U;

    for (i = 0U; i < FP_CASE_COUNT; i++) {
        const vaccel_vec_case_t *c = &g_fp_cases[i];
        uint8_t exp_ovf = (uint8_t)((c->exp_flags >> 0) & 0x0FU);
        uint8_t exp_exc = (uint8_t)((c->exp_flags >> 4) & 0x0FU);
        uint8_t exp_unf = (uint8_t)((c->exp_flags >> 8) & 0x0FU);

        rc = vaccel_execute((uint32_t)c->op, c->a, c->b,
                            VACCEL_DEFAULT_POLL_LIMIT, &res);
        if (rc != VACCEL_OK) {
            return FAIL_FP_VEC_BASE | ((i & 0xFFU) << 4) | 0x01U;
        }

        for (lane = 0U; lane < 4U; lane++) {
            if (res.res[lane] != c->exp_res[lane]) {
                return FAIL_FP_VEC_BASE | ((i & 0xFFU) << 4) | (0x02U + lane);
            }
        }

        if ((res.flags.raw != (uint32_t)c->exp_flags) ||
            (res.flags.ovf != exp_ovf) ||
            (res.flags.exc != exp_exc) ||
            (res.flags.unf != exp_unf)) {
            return FAIL_FP_VEC_BASE | ((i & 0xFFU) << 4) | 0x06U;
        }

        /* On first case with arithmetic Exception, confirm proto_err stayed 0 */
        if ((!seen_arith_exc) && (exp_exc != 0U)) {
            seen_arith_exc = 1U;
            if ((res.status_raw & VACCEL_STATUS_PROTO_ERR_MASK) != 0U) {
                return FAIL_FP_SEP_BASE | 0x01U;
            }
        }
    }

    if (!seen_arith_exc) {
        return FAIL_FP_SEP_BASE | 0x02U;
    }

    /* Final separation test: provoke proto_err on invalid CMD, confirm ALL
     * four result snapshot words and flags remain intact, then clear
     * proto_err and verify preservation again. */
    {
        uint32_t cur_res[4];
        uint32_t j;

        vaccel_issue_cmd(0xFFU);
        if ((vaccel_read_status() & VACCEL_STATUS_PROTO_ERR_MASK) == 0U) {
            return FAIL_FP_SEP_BASE | 0x03U;
        }
        vaccel_read_results(cur_res);
        for (j = 0U; j < 4U; j++) {
            if (cur_res[j] != res.res[j]) {
                return FAIL_FP_SEP_BASE | (0x10U + j);
            }
        }
        if (vaccel_read_flags_raw() != res.flags.raw) {
            return FAIL_FP_SEP_BASE | 0x04U;
        }

        vaccel_clear_status();
        if (vaccel_read_status() != 0U) {
            return FAIL_FP_SEP_BASE | 0x05U;
        }
        vaccel_read_results(cur_res);
        for (j = 0U; j < 4U; j++) {
            if (cur_res[j] != res.res[j]) {
                return FAIL_FP_SEP_BASE | (0x20U + j);
            }
        }
        if (vaccel_read_flags_raw() != res.flags.raw) {
            return FAIL_FP_SEP_BASE | 0x06U;
        }
    }

    return PASS_SIG;
}
