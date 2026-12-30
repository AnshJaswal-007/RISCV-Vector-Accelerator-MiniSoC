/* Implementation of software-only optimized legacy driver ("swopt") and
 * fast direct-operand-bank driver ("fast") for Phase 5B.3.
 */

#include "vector_accel_fast.h"

static inline void legacy_stage_inline(const uint32_t w[4])
{
    volatile uint32_t *base = (volatile uint32_t *)VACCEL_REG_OP_W0;
    base[0] = w[0];
    base[1] = w[1];
    base[2] = w[2];
    base[3] = w[3];
}

int32_t vaccel_swopt_execute(uint32_t opcode,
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

    legacy_stage_inline(op_a);
    *((volatile uint32_t *)VACCEL_REG_CMD) = VACCEL_CMD_LOAD_A;
    legacy_stage_inline(op_b);
    *((volatile uint32_t *)VACCEL_REG_CMD) = VACCEL_CMD_LOAD_B;
    *((volatile uint32_t *)VACCEL_REG_OPCODE) = opcode;
    *((volatile uint32_t *)VACCEL_REG_CMD) = VACCEL_CMD_EXEC;

    rc = vaccel_check_blocking_status(&st);
    result->status_raw = st;
    if (rc != VACCEL_OK) {
        return rc;
    }

    vaccel_fast_read_res(result->res);
    vaccel_inline_decode_flags(*((volatile uint32_t *)VACCEL_REG_FLAGS), &result->flags);
    return VACCEL_OK;
}

int32_t vaccel_swopt_batch_checked(uint32_t opcode,
                                   const uint32_t *a,
                                   const uint32_t *b,
                                   uint32_t *out,
                                   uint32_t n)
{
    uint32_t i;
    volatile uint32_t *stage = (volatile uint32_t *)VACCEL_REG_OP_W0;
    volatile uint32_t *cmd   = (volatile uint32_t *)VACCEL_REG_CMD;
    volatile uint32_t *res   = (volatile uint32_t *)VACCEL_REG_RES_W0;
    volatile uint32_t *flg   = (volatile uint32_t *)VACCEL_REG_FLAGS;

    if ((a == (const uint32_t *)0) ||
        (b == (const uint32_t *)0) ||
        (out == (uint32_t *)0) ||
        (opcode > VACCEL_OP_RESERVED) ||
        ((n & 3U) != 0U)) {
        return VACCEL_ERR_BAD_ARG;
    }

    /* Hoist invariant opcode write outside batch loop */
    *((volatile uint32_t *)VACCEL_REG_OPCODE) = opcode;

    for (i = 0U; i < n; i += 4U) {
        int32_t rc;
        uint32_t raw_flg;

        stage[0] = a[i + 0U];
        stage[1] = a[i + 1U];
        stage[2] = a[i + 2U];
        stage[3] = a[i + 3U];
        *cmd     = VACCEL_CMD_LOAD_A;

        stage[0] = b[i + 0U];
        stage[1] = b[i + 1U];
        stage[2] = b[i + 2U];
        stage[3] = b[i + 3U];
        *cmd     = VACCEL_CMD_LOAD_B;

        *cmd     = VACCEL_CMD_EXEC;
        rc = vaccel_check_blocking_status((uint32_t *)0);
        if (rc != VACCEL_OK) {
            return rc;
        }

        out[i + 0U] = res[0];
        out[i + 1U] = res[1];
        out[i + 2U] = res[2];
        out[i + 3U] = res[3];
        raw_flg     = *flg;
        (void)raw_flg;
    }
    return VACCEL_OK;
}

int32_t vaccel_swopt_batch_result_only(uint32_t opcode,
                                       const uint32_t *a,
                                       const uint32_t *b,
                                       uint32_t *out,
                                       uint32_t n)
{
    uint32_t i;
    volatile uint32_t *stage = (volatile uint32_t *)VACCEL_REG_OP_W0;
    volatile uint32_t *cmd   = (volatile uint32_t *)VACCEL_REG_CMD;
    volatile uint32_t *res   = (volatile uint32_t *)VACCEL_REG_RES_W0;

    if ((a == (const uint32_t *)0) ||
        (b == (const uint32_t *)0) ||
        (out == (uint32_t *)0) ||
        (opcode > VACCEL_OP_RESERVED) ||
        ((n & 3U) != 0U)) {
        return VACCEL_ERR_BAD_ARG;
    }

    *((volatile uint32_t *)VACCEL_REG_OPCODE) = opcode;

    for (i = 0U; i < n; i += 4U) {
        int32_t rc;

        stage[0] = a[i + 0U];
        stage[1] = a[i + 1U];
        stage[2] = a[i + 2U];
        stage[3] = a[i + 3U];
        *cmd     = VACCEL_CMD_LOAD_A;

        stage[0] = b[i + 0U];
        stage[1] = b[i + 1U];
        stage[2] = b[i + 2U];
        stage[3] = b[i + 3U];
        *cmd     = VACCEL_CMD_LOAD_B;

        *cmd     = VACCEL_CMD_EXEC;
        rc = vaccel_check_blocking_status((uint32_t *)0);
        if (rc != VACCEL_OK) {
            return rc;
        }

        out[i + 0U] = res[0];
        out[i + 1U] = res[1];
        out[i + 2U] = res[2];
        out[i + 3U] = res[3];
    }
    return VACCEL_OK;
}

int32_t vaccel_swopt_dot_checked(const uint32_t *a,
                                 const uint32_t *b,
                                 uint32_t n,
                                 uint32_t *dot_out)
{
    uint32_t i;
    uint32_t sum = 0U;
    volatile uint32_t *stage = (volatile uint32_t *)VACCEL_REG_OP_W0;
    volatile uint32_t *cmd   = (volatile uint32_t *)VACCEL_REG_CMD;
    volatile uint32_t *res   = (volatile uint32_t *)VACCEL_REG_RES_W0;
    volatile uint32_t *flg   = (volatile uint32_t *)VACCEL_REG_FLAGS;

    if ((a == (const uint32_t *)0) ||
        (b == (const uint32_t *)0) ||
        (dot_out == (uint32_t *)0) ||
        ((n & 3U) != 0U)) {
        return VACCEL_ERR_BAD_ARG;
    }

    *((volatile uint32_t *)VACCEL_REG_OPCODE) = VACCEL_OP_MUL_LO;

    for (i = 0U; i < n; i += 4U) {
        int32_t rc;
        uint32_t raw_flg;

        stage[0] = a[i + 0U]; stage[1] = a[i + 1U]; stage[2] = a[i + 2U]; stage[3] = a[i + 3U];
        *cmd     = VACCEL_CMD_LOAD_A;
        stage[0] = b[i + 0U]; stage[1] = b[i + 1U]; stage[2] = b[i + 2U]; stage[3] = b[i + 3U];
        *cmd     = VACCEL_CMD_LOAD_B;
        *cmd     = VACCEL_CMD_EXEC;

        rc = vaccel_check_blocking_status((uint32_t *)0);
        if (rc != VACCEL_OK) {
            return rc;
        }
        sum += res[0];
        sum += res[1];
        sum += res[2];
        sum += res[3];
        raw_flg = *flg;
        (void)raw_flg;
    }
    *dot_out = sum;
    return VACCEL_OK;
}

int32_t vaccel_swopt_dot_result_only(const uint32_t *a,
                                     const uint32_t *b,
                                     uint32_t n,
                                     uint32_t *dot_out)
{
    uint32_t i;
    uint32_t sum = 0U;
    volatile uint32_t *stage = (volatile uint32_t *)VACCEL_REG_OP_W0;
    volatile uint32_t *cmd   = (volatile uint32_t *)VACCEL_REG_CMD;
    volatile uint32_t *res   = (volatile uint32_t *)VACCEL_REG_RES_W0;

    if ((a == (const uint32_t *)0) ||
        (b == (const uint32_t *)0) ||
        (dot_out == (uint32_t *)0) ||
        ((n & 3U) != 0U)) {
        return VACCEL_ERR_BAD_ARG;
    }

    *((volatile uint32_t *)VACCEL_REG_OPCODE) = VACCEL_OP_MUL_LO;

    for (i = 0U; i < n; i += 4U) {
        int32_t rc;

        stage[0] = a[i + 0U]; stage[1] = a[i + 1U]; stage[2] = a[i + 2U]; stage[3] = a[i + 3U];
        *cmd     = VACCEL_CMD_LOAD_A;
        stage[0] = b[i + 0U]; stage[1] = b[i + 1U]; stage[2] = b[i + 2U]; stage[3] = b[i + 3U];
        *cmd     = VACCEL_CMD_LOAD_B;
        *cmd     = VACCEL_CMD_EXEC;

        rc = vaccel_check_blocking_status((uint32_t *)0);
        if (rc != VACCEL_OK) {
            return rc;
        }
        sum += res[0];
        sum += res[1];
        sum += res[2];
        sum += res[3];
    }
    *dot_out = sum;
    return VACCEL_OK;
}

int32_t vaccel_fast_execute(uint32_t opcode,
                            const uint32_t op_a[4],
                            const uint32_t op_b[4],
                            vaccel_result_t *result)
{
    return vaccel_fast_exec_inline(opcode, op_a, op_b, result);
}

int32_t vaccel_fast_execute_result_only(uint32_t opcode,
                                        const uint32_t op_a[4],
                                        const uint32_t op_b[4],
                                        uint32_t out[4])
{
    return vaccel_fast_exec_result_only_inline(opcode, op_a, op_b, out);
}

int32_t vaccel_fast_batch_checked(uint32_t opcode,
                                  const uint32_t *a,
                                  const uint32_t *b,
                                  uint32_t *out,
                                  uint32_t n)
{
    uint32_t i;
    volatile uint32_t *fa  = (volatile uint32_t *)VACCEL_REG_FAST_A_W0;
    volatile uint32_t *fb  = (volatile uint32_t *)VACCEL_REG_FAST_B_W0;
    volatile uint32_t *fx  = (volatile uint32_t *)VACCEL_REG_FAST_EXEC;
    volatile uint32_t *res = (volatile uint32_t *)VACCEL_REG_RES_W0;
    volatile uint32_t *flg = (volatile uint32_t *)VACCEL_REG_FLAGS;

    if ((a == (const uint32_t *)0) ||
        (b == (const uint32_t *)0) ||
        (out == (uint32_t *)0) ||
        (opcode > VACCEL_OP_RESERVED) ||
        ((n & 3U) != 0U)) {
        return VACCEL_ERR_BAD_ARG;
    }

    for (i = 0U; i < n; i += 4U) {
        int32_t rc;
        uint32_t raw_flg;

        fa[0] = a[i + 0U]; fa[1] = a[i + 1U]; fa[2] = a[i + 2U]; fa[3] = a[i + 3U];
        fb[0] = b[i + 0U]; fb[1] = b[i + 1U]; fb[2] = b[i + 2U]; fb[3] = b[i + 3U];
        *fx   = opcode;

        rc = vaccel_check_blocking_status((uint32_t *)0);
        if (rc != VACCEL_OK) {
            return rc;
        }
        out[i + 0U] = res[0];
        out[i + 1U] = res[1];
        out[i + 2U] = res[2];
        out[i + 3U] = res[3];
        raw_flg     = *flg;
        (void)raw_flg;
    }
    return VACCEL_OK;
}

int32_t vaccel_fast_batch_result_only(uint32_t opcode,
                                      const uint32_t *a,
                                      const uint32_t *b,
                                      uint32_t *out,
                                      uint32_t n)
{
    uint32_t i;
    volatile uint32_t *fa  = (volatile uint32_t *)VACCEL_REG_FAST_A_W0;
    volatile uint32_t *fb  = (volatile uint32_t *)VACCEL_REG_FAST_B_W0;
    volatile uint32_t *fx  = (volatile uint32_t *)VACCEL_REG_FAST_EXEC;
    volatile uint32_t *res = (volatile uint32_t *)VACCEL_REG_RES_W0;

    if ((a == (const uint32_t *)0) ||
        (b == (const uint32_t *)0) ||
        (out == (uint32_t *)0) ||
        (opcode > VACCEL_OP_RESERVED) ||
        ((n & 3U) != 0U)) {
        return VACCEL_ERR_BAD_ARG;
    }

    for (i = 0U; i < n; i += 4U) {
        int32_t rc;

        fa[0] = a[i + 0U]; fa[1] = a[i + 1U]; fa[2] = a[i + 2U]; fa[3] = a[i + 3U];
        fb[0] = b[i + 0U]; fb[1] = b[i + 1U]; fb[2] = b[i + 2U]; fb[3] = b[i + 3U];
        *fx   = opcode;

        rc = vaccel_check_blocking_status((uint32_t *)0);
        if (rc != VACCEL_OK) {
            return rc;
        }
        out[i + 0U] = res[0];
        out[i + 1U] = res[1];
        out[i + 2U] = res[2];
        out[i + 3U] = res[3];
    }
    return VACCEL_OK;
}

int32_t vaccel_fast_dot_checked(const uint32_t *a,
                                const uint32_t *b,
                                uint32_t n,
                                uint32_t *dot_out)
{
    uint32_t i;
    uint32_t sum = 0U;
    volatile uint32_t *fa  = (volatile uint32_t *)VACCEL_REG_FAST_A_W0;
    volatile uint32_t *fb  = (volatile uint32_t *)VACCEL_REG_FAST_B_W0;
    volatile uint32_t *fx  = (volatile uint32_t *)VACCEL_REG_FAST_EXEC;
    volatile uint32_t *res = (volatile uint32_t *)VACCEL_REG_RES_W0;
    volatile uint32_t *flg = (volatile uint32_t *)VACCEL_REG_FLAGS;

    if ((a == (const uint32_t *)0) ||
        (b == (const uint32_t *)0) ||
        (dot_out == (uint32_t *)0) ||
        ((n & 3U) != 0U)) {
        return VACCEL_ERR_BAD_ARG;
    }

    for (i = 0U; i < n; i += 4U) {
        int32_t rc;
        uint32_t raw_flg;

        fa[0] = a[i + 0U]; fa[1] = a[i + 1U]; fa[2] = a[i + 2U]; fa[3] = a[i + 3U];
        fb[0] = b[i + 0U]; fb[1] = b[i + 1U]; fb[2] = b[i + 2U]; fb[3] = b[i + 3U];
        *fx   = VACCEL_OP_MUL_LO;

        rc = vaccel_check_blocking_status((uint32_t *)0);
        if (rc != VACCEL_OK) {
            return rc;
        }
        sum += res[0];
        sum += res[1];
        sum += res[2];
        sum += res[3];
        raw_flg = *flg;
        (void)raw_flg;
    }
    *dot_out = sum;
    return VACCEL_OK;
}

int32_t vaccel_fast_dot_result_only(const uint32_t *a,
                                    const uint32_t *b,
                                    uint32_t n,
                                    uint32_t *dot_out)
{
    uint32_t i;
    uint32_t sum = 0U;
    volatile uint32_t *fa  = (volatile uint32_t *)VACCEL_REG_FAST_A_W0;
    volatile uint32_t *fb  = (volatile uint32_t *)VACCEL_REG_FAST_B_W0;
    volatile uint32_t *fx  = (volatile uint32_t *)VACCEL_REG_FAST_EXEC;
    volatile uint32_t *res = (volatile uint32_t *)VACCEL_REG_RES_W0;

    if ((a == (const uint32_t *)0) ||
        (b == (const uint32_t *)0) ||
        (dot_out == (uint32_t *)0) ||
        ((n & 3U) != 0U)) {
        return VACCEL_ERR_BAD_ARG;
    }

    for (i = 0U; i < n; i += 4U) {
        int32_t rc;

        fa[0] = a[i + 0U]; fa[1] = a[i + 1U]; fa[2] = a[i + 2U]; fa[3] = a[i + 3U];
        fb[0] = b[i + 0U]; fb[1] = b[i + 1U]; fb[2] = b[i + 2U]; fb[3] = b[i + 3U];
        *fx   = VACCEL_OP_MUL_LO;

        rc = vaccel_check_blocking_status((uint32_t *)0);
        if (rc != VACCEL_OK) {
            return rc;
        }
        sum += res[0];
        sum += res[1];
        sum += res[2];
        sum += res[3];
    }
    *dot_out = sum;
    return VACCEL_OK;
}
