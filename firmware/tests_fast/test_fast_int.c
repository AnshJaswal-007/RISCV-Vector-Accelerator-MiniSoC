/* Phase 5B.3 Bare-Metal C Verification Suite: Fast-Driver Integer + Reserved
 * Opcodes, Argument Validation (zero MMIO), and Fast Protocol Error Handling.
 *
 * Reuses firmware/tests/vec_suite_int.h unmodified (88 four-lane vectors,
 * opcodes 4, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15).
 */

#include <stdint.h>
#include "../driver/vector_accel_fast.h"
#include "../tests/test_common.h"
#include "../tests/vec_suite_int.h"

static int check_snap_kept(const vaccel_result_t *ref)
{
    uint32_t cur[4];
    uint32_t i;
    vaccel_fast_read_res(cur);
    for (i = 0U; i < 4U; i++) {
        if (cur[i] != ref->res[i]) {
            return 0;
        }
    }
    return (vaccel_read_flags_raw() == ref->flags.raw) ? 1 : 0;
}

static uint32_t run_fast_driver_tests(const vaccel_result_t *last_res)
{
    uint32_t a4[4] = { 1U, 2U, 3U, 4U };
    uint32_t b4[4] = { 10U, 20U, 30U, 40U };
    uint32_t out4[4] = { 0U, 0U, 0U, 0U };
    vaccel_result_t tmp;
    uint32_t st;
    uint32_t rval;
    uint32_t dot = 0U;

    /* Baseline: last EXEC succeeded with DONE=1, PROTO_ERR=0 */
    if (vaccel_read_status() != VACCEL_STATUS_DONE_MASK) {
        return FAIL_PROTO_BASE | 0x101U;
    }

    /* Clear status first so we can verify invalid driver calls do NO MMIO */
    vaccel_clear_status();
    if (vaccel_read_status() != 0U) {
        return FAIL_PROTO_BASE | 0x102U;
    }

    /* 1. Invalid driver args MUST return VACCEL_ERR_BAD_ARG without MMIO */
    if (vaccel_fast_execute(16U, a4, b4, &tmp) != VACCEL_ERR_BAD_ARG) {
        return FAIL_PROTO_BASE | 0x103U;
    }
    if (vaccel_fast_execute(VACCEL_OP_ADD, (const uint32_t *)0, b4, &tmp) != VACCEL_ERR_BAD_ARG) {
        return FAIL_PROTO_BASE | 0x104U;
    }
    if (vaccel_fast_execute(VACCEL_OP_ADD, a4, (const uint32_t *)0, &tmp) != VACCEL_ERR_BAD_ARG) {
        return FAIL_PROTO_BASE | 0x105U;
    }
    if (vaccel_fast_execute(VACCEL_OP_ADD, a4, b4, (vaccel_result_t *)0) != VACCEL_ERR_BAD_ARG) {
        return FAIL_PROTO_BASE | 0x106U;
    }
    if (vaccel_fast_batch_checked(VACCEL_OP_ADD, a4, b4, out4, 3U) != VACCEL_ERR_BAD_ARG) {
        return FAIL_PROTO_BASE | 0x107U;
    }
    if (vaccel_fast_batch_result_only(VACCEL_OP_ADD, a4, b4, out4, 5U) != VACCEL_ERR_BAD_ARG) {
        return FAIL_PROTO_BASE | 0x108U;
    }
    if (vaccel_fast_dot_checked(a4, b4, 2U, &dot) != VACCEL_ERR_BAD_ARG) {
        return FAIL_PROTO_BASE | 0x109U;
    }
    if (vaccel_fast_dot_result_only((const uint32_t *)0, b4, 4U, &dot) != VACCEL_ERR_BAD_ARG) {
        return FAIL_PROTO_BASE | 0x10AU;
    }
    /* Confirm STATUS is still 0 and snapshots are intact */
    if ((vaccel_read_status() != 0U) || (!check_snap_kept(last_res))) {
        return FAIL_PROTO_BASE | 0x10BU;
    }

    /* 2. FAST_EXEC with no fresh words -> rejected, PROTO_ERR=1, snap kept */
    vaccel_mmio_write32(VACCEL_REG_FAST_EXEC, VACCEL_OP_ADD);
    if ((vaccel_read_status() != VACCEL_STATUS_PROTO_ERR_MASK) || (!check_snap_kept(last_res))) {
        return FAIL_PROTO_BASE | 0x10CU;
    }
    vaccel_clear_status();

    /* 3. Incomplete bank A (missing W3) + full bank B -> rejected, masks kept */
    vaccel_mmio_write32(VACCEL_REG_FAST_A_W0, a4[0]);
    vaccel_mmio_write32(VACCEL_REG_FAST_A_W1, a4[1]);
    vaccel_mmio_write32(VACCEL_REG_FAST_A_W2, a4[2]);
    vaccel_fast_write_b(b4);
    vaccel_mmio_write32(VACCEL_REG_FAST_EXEC, VACCEL_OP_ADD);
    if ((vaccel_read_status() != VACCEL_STATUS_PROTO_ERR_MASK) || (!check_snap_kept(last_res))) {
        return FAIL_PROTO_BASE | 0x10DU;
    }
    vaccel_clear_status();

    /* 4. Supply missing A_W3 and verify valid upper-bit rejection preserves masks */
    vaccel_mmio_write32(VACCEL_REG_FAST_A_W3, a4[3]);
    vaccel_mmio_write32(VACCEL_REG_FAST_EXEC, 0x0000001BU);
    if ((vaccel_read_status() != VACCEL_STATUS_PROTO_ERR_MASK) || (!check_snap_kept(last_res))) {
        return FAIL_PROTO_BASE | 0x10EU;
    }
    vaccel_clear_status();

    /* 5. Still-reserved offset 0xA4 read -> returns 0, sets sticky PROTO_ERR */
    rval = vaccel_mmio_read32(VACCEL_BASE_ADDR + 0xA4U);
    st   = vaccel_read_status();
    if ((rval != 0U) || (st != VACCEL_STATUS_PROTO_ERR_MASK) || (!check_snap_kept(last_res))) {
        return FAIL_PROTO_BASE | 0x10FU;
    }
    vaccel_clear_status();

    /* 6. Fast bank readback sanity */
    if ((vaccel_mmio_read32(VACCEL_REG_FAST_A_W3) != a4[3]) ||
        (vaccel_mmio_read32(VACCEL_REG_FAST_B_W0) != b4[0]) ||
        (vaccel_mmio_read32(VACCEL_REG_FAST_EXEC) != 0U)) {
        return FAIL_PROTO_BASE | 0x110U;
    }
    if (vaccel_read_status() != 0U) {
        return FAIL_PROTO_BASE | 0x111U;
    }

    return 0U;
}

uint32_t main(void)
{
    vaccel_result_t res;
    uint32_t i, lane, rc_proto;
    int32_t rc;

    for (i = 0U; i < INT_CASE_COUNT; i++) {
        const vaccel_vec_case_t *c = &g_int_cases[i];
        uint8_t exp_ovf = (uint8_t)((c->exp_flags >> 0) & 0x0FU);
        uint8_t exp_exc = (uint8_t)((c->exp_flags >> 4) & 0x0FU);
        uint8_t exp_unf = (uint8_t)((c->exp_flags >> 8) & 0x0FU);

        rc = vaccel_fast_execute((uint32_t)c->op, c->a, c->b, &res);
        if (rc != VACCEL_OK) {
            return FAIL_INT_VEC_BASE | ((i & 0xFFU) << 4) | 0x01U;
        }
        for (lane = 0U; lane < 4U; lane++) {
            if (res.res[lane] != c->exp_res[lane]) {
                return FAIL_INT_VEC_BASE | ((i & 0xFFU) << 4) | (0x02U + lane);
            }
        }
        if ((res.flags.raw != (uint32_t)c->exp_flags) ||
            (res.flags.ovf != exp_ovf) ||
            (res.flags.exc != exp_exc) ||
            (res.flags.unf != exp_unf)) {
            return FAIL_INT_VEC_BASE | ((i & 0xFFU) << 4) | 0x06U;
        }
    }

    rc_proto = run_fast_driver_tests(&res);
    if (rc_proto != 0U) {
        return rc_proto;
    }

    return PASS_SIG;
}
