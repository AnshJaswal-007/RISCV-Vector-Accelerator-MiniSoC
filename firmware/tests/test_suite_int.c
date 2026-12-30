/* Phase 4E.1 Bare-Metal C Verification Suite: Integer + Reserved Opcodes
 * + MMIO Protocol & Error-Handling Tests.
 *
 * Covers opcodes: OR(4), AND(5), XOR(6), SLL(7), SRA(8), NOT(10),
 *                 ADD(11), SUB(12), MUL_HI(13), MUL_LO(14), RESERVED(15).
 * Executes 88 four-lane vectors (352 lane evaluations), then verifies:
 *   - Reserved MMIO offset read/write (0x40000034)
 *   - Invalid commands (0, 3, 16)
 *   - Unsupported partial writes (sb, sh)
 *   - Writes to read-only registers (STATUS, RESULT_W0, FLAGS)
 *   - Sticky proto_err retention across valid accesses
 *   - Snapshot preservation across every invalid access
 *   - CLEAR_STATUS recovery without altering result/flag snapshots
 */

#include <stdint.h>
#include "../driver/vector_accel.h"
#include "test_common.h"
#include "vec_suite_int.h"

static int check_snapshot_preserved(const vaccel_result_t *ref)
{
    uint32_t cur_res[4];
    uint32_t cur_flags;
    uint32_t i;

    vaccel_read_results(cur_res);
    cur_flags = vaccel_read_flags_raw();

    for (i = 0U; i < 4U; i++) {
        if (cur_res[i] != ref->res[i]) {
            return 0;
        }
    }
    return (cur_flags == ref->flags.raw) ? 1 : 0;
}

static uint32_t run_protocol_tests(const vaccel_result_t *last_res)
{
    uint32_t st;
    uint32_t rval;
    uint32_t saved_op;
    uint32_t saved_w0;
    const uint32_t rsvd_addr = VACCEL_BASE_ADDR + 0x34U;

    /* Baseline: last EXEC succeeded with done=1, proto_err=0 */
    st = vaccel_read_status();
    if (st != VACCEL_STATUS_DONE_MASK) {
        return FAIL_PROTO_BASE | 0x001U;
    }

    /* Save current staging word 0 and opcode */
    saved_w0 = vaccel_mmio_read32(VACCEL_REG_OP_W0);
    saved_op = vaccel_mmio_read32(VACCEL_REG_OPCODE);

    /* 1. CMD read must return 0 without setting proto_err */
    rval = vaccel_mmio_read32(VACCEL_REG_CMD);
    st   = vaccel_read_status();
    if ((rval != 0U) || (st != VACCEL_STATUS_DONE_MASK)) {
        return FAIL_PROTO_BASE | 0x002U;
    }

    /* 2. Reserved MMIO offset read -> returns 0, sets sticky proto_err */
    rval = vaccel_mmio_read32(rsvd_addr);
    st   = vaccel_read_status();
    if ((rval != 0U) ||
        (st != (VACCEL_STATUS_DONE_MASK | VACCEL_STATUS_PROTO_ERR_MASK))) {
        return FAIL_PROTO_BASE | 0x003U;
    }
    if (!check_snapshot_preserved(last_res)) {
        return FAIL_PROTO_BASE | 0x004U;
    }

    /* 3. Sticky proto_err persists across valid reads & staging write */
    vaccel_mmio_write32(VACCEL_REG_OP_W0, 0x12345678U);
    if (vaccel_mmio_read32(VACCEL_REG_OP_W0) != 0x12345678U) {
        return FAIL_PROTO_BASE | 0x005U;
    }
    st = vaccel_read_status();
    if ((st & VACCEL_STATUS_PROTO_ERR_MASK) == 0U) {
        return FAIL_PROTO_BASE | 0x006U;
    }

    /* 4. CLEAR_STATUS clears both done and proto_err, preserves snapshots */
    vaccel_clear_status();
    st = vaccel_read_status();
    if (st != 0U) {
        return FAIL_PROTO_BASE | 0x007U;
    }
    if (!check_snapshot_preserved(last_res)) {
        return FAIL_PROTO_BASE | 0x008U;
    }

    /* Restore staging word 0 */
    vaccel_mmio_write32(VACCEL_REG_OP_W0, saved_w0);

    /* 5. Reserved MMIO offset write -> sets proto_err, preserves snapshots */
    vaccel_mmio_write32(rsvd_addr, 0xDEADBEEFU);
    if (vaccel_read_status() != VACCEL_STATUS_PROTO_ERR_MASK) {
        return FAIL_PROTO_BASE | 0x009U;
    }
    if (!check_snapshot_preserved(last_res)) {
        return FAIL_PROTO_BASE | 0x00AU;
    }
    vaccel_clear_status();

    /* 6. Invalid commands: 0, 3, 16 */
    vaccel_issue_cmd(0U);
    if (vaccel_read_status() != VACCEL_STATUS_PROTO_ERR_MASK) {
        return FAIL_PROTO_BASE | 0x00BU;
    }
    vaccel_clear_status();

    vaccel_issue_cmd(3U);
    if (vaccel_read_status() != VACCEL_STATUS_PROTO_ERR_MASK) {
        return FAIL_PROTO_BASE | 0x00CU;
    }
    vaccel_clear_status();

    vaccel_issue_cmd(16U);
    if (vaccel_read_status() != VACCEL_STATUS_PROTO_ERR_MASK) {
        return FAIL_PROTO_BASE | 0x00DU;
    }
    if (!check_snapshot_preserved(last_res)) {
        return FAIL_PROTO_BASE | 0x00EU;
    }
    vaccel_clear_status();

    /* 7. Unsupported partial writes (byte & halfword) do not alter state */
    mmio_write8(VACCEL_REG_OP_W0, 0xAAU);
    if ((vaccel_read_status() != VACCEL_STATUS_PROTO_ERR_MASK) ||
        (vaccel_mmio_read32(VACCEL_REG_OP_W0) != saved_w0)) {
        return FAIL_PROTO_BASE | 0x00FU;
    }
    vaccel_clear_status();

    mmio_write16(VACCEL_REG_OPCODE, 0x000FU);
    if ((vaccel_read_status() != VACCEL_STATUS_PROTO_ERR_MASK) ||
        (vaccel_mmio_read32(VACCEL_REG_OPCODE) != saved_op)) {
        return FAIL_PROTO_BASE | 0x010U;
    }
    vaccel_clear_status();

    /* 8. Writes to read-only registers (STATUS, RESULT_W0, FLAGS) */
    vaccel_mmio_write32(VACCEL_REG_STATUS, 0xFFFFFFFFU);
    if (vaccel_read_status() != VACCEL_STATUS_PROTO_ERR_MASK) {
        return FAIL_PROTO_BASE | 0x011U;
    }
    vaccel_clear_status();

    vaccel_mmio_write32(VACCEL_REG_RES_W0, 0xCAFEBABEU);
    if ((vaccel_read_status() != VACCEL_STATUS_PROTO_ERR_MASK) ||
        !check_snapshot_preserved(last_res)) {
        return FAIL_PROTO_BASE | 0x012U;
    }
    vaccel_clear_status();

    vaccel_mmio_write32(VACCEL_REG_FLAGS, 0x00000FFFU);
    if ((vaccel_read_status() != VACCEL_STATUS_PROTO_ERR_MASK) ||
        !check_snapshot_preserved(last_res)) {
        return FAIL_PROTO_BASE | 0x013U;
    }
    vaccel_clear_status();

    if (vaccel_read_status() != 0U) {
        return FAIL_PROTO_BASE | 0x014U;
    }

    /* 9. Regression: vaccel_wait_done() with DONE=0 and PROTO_ERR=1 must
     *    return VACCEL_ERR_PROTOCOL immediately and update status_out. */
    vaccel_issue_cmd(0U);
    st = 0xDEADBEEFU;
    if ((vaccel_wait_done(4U, &st) != VACCEL_ERR_PROTOCOL) ||
        (st != VACCEL_STATUS_PROTO_ERR_MASK) ||
        !check_snapshot_preserved(last_res)) {
        return FAIL_PROTO_BASE | 0x015U;
    }
    if (vaccel_wait_done(4U, (uint32_t *)0) != VACCEL_ERR_PROTOCOL) {
        return FAIL_PROTO_BASE | 0x016U;
    }
    vaccel_clear_status();

    /* 10. Regression: vaccel_wait_done() with DONE=0, PROTO_ERR=0 times out
     *     cleanly and updates status_out without extra reads. */
    st = 0xDEADBEEFU;
    if ((vaccel_wait_done(2U, &st) != VACCEL_ERR_TIMEOUT) || (st != 0U)) {
        return FAIL_PROTO_BASE | 0x017U;
    }

    /* 11. Regression: zero polling limit rejected before MMIO access. */
    {
        static const uint32_t dummy_a[4] = { 1U, 2U, 3U, 4U };
        static const uint32_t dummy_b[4] = { 5U, 6U, 7U, 8U };
        vaccel_result_t dummy_res;

        st = 0xDEADBEEFU;
        if ((vaccel_wait_done(0U, &st) != VACCEL_ERR_BAD_ARG) || (st != 0U)) {
            return FAIL_PROTO_BASE | 0x018U;
        }
        if ((vaccel_execute(VACCEL_OP_ADD, dummy_a, dummy_b, 0U, &dummy_res) != VACCEL_ERR_BAD_ARG) ||
            (vaccel_read_status() != 0U) ||
            !check_snapshot_preserved(last_res)) {
            return FAIL_PROTO_BASE | 0x019U;
        }

        /* 12. Regression: invalid high-level opcode (>15) rejected before MMIO. */
        if ((vaccel_execute(16U, dummy_a, dummy_b, VACCEL_DEFAULT_POLL_LIMIT, &dummy_res) != VACCEL_ERR_BAD_ARG) ||
            (vaccel_execute(0xFFFFFFFFU, dummy_a, dummy_b, VACCEL_DEFAULT_POLL_LIMIT, &dummy_res) != VACCEL_ERR_BAD_ARG) ||
            (vaccel_read_status() != 0U) ||
            !check_snapshot_preserved(last_res)) {
            return FAIL_PROTO_BASE | 0x01AU;
        }

        /* 13. Regression: NULL argument rejection before MMIO access. */
        if ((vaccel_execute(VACCEL_OP_ADD, (const uint32_t *)0, dummy_b, VACCEL_DEFAULT_POLL_LIMIT, &dummy_res) != VACCEL_ERR_BAD_ARG) ||
            (vaccel_execute(VACCEL_OP_ADD, dummy_a, (const uint32_t *)0, VACCEL_DEFAULT_POLL_LIMIT, &dummy_res) != VACCEL_ERR_BAD_ARG) ||
            (vaccel_execute(VACCEL_OP_ADD, dummy_a, dummy_b, VACCEL_DEFAULT_POLL_LIMIT, (vaccel_result_t *)0) != VACCEL_ERR_BAD_ARG) ||
            (vaccel_read_status() != 0U) ||
            !check_snapshot_preserved(last_res)) {
            return FAIL_PROTO_BASE | 0x01BU;
        }
    }

    return PASS_SIG;
}

uint32_t main(void)
{
    vaccel_result_t res;
    uint32_t i;
    uint32_t lane;
    int32_t  rc;

    for (i = 0U; i < INT_CASE_COUNT; i++) {
        const vaccel_vec_case_t *c = &g_int_cases[i];

        rc = vaccel_execute((uint32_t)c->op, c->a, c->b,
                            VACCEL_DEFAULT_POLL_LIMIT, &res);
        if (rc != VACCEL_OK) {
            return FAIL_INT_VEC_BASE | ((i & 0xFFU) << 4) | 0x01U;
        }

        for (lane = 0U; lane < 4U; lane++) {
            if (res.res[lane] != c->exp_res[lane]) {
                return FAIL_INT_VEC_BASE | ((i & 0xFFU) << 4) | (0x02U + lane);
            }
        }

        if (res.flags.raw != (uint32_t)c->exp_flags) {
            return FAIL_INT_VEC_BASE | ((i & 0xFFU) << 4) | 0x06U;
        }
    }

    /* Run MMIO protocol and error-handling tests */
    return run_protocol_tests(&res);
}
