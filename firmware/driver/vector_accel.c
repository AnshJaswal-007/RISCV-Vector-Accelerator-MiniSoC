/* Reusable bare-metal C driver implementation for vector_accel_mmio.
 *
 * Project: PicoRV32 + Vector Accelerator Mini-SoC (Phase 4E.1)
 */

#include "vector_accel.h"

void vaccel_stage_operand(const uint32_t words[4])
{
    vaccel_mmio_write32(VACCEL_REG_OP_W0, words[0]);
    vaccel_mmio_write32(VACCEL_REG_OP_W1, words[1]);
    vaccel_mmio_write32(VACCEL_REG_OP_W2, words[2]);
    vaccel_mmio_write32(VACCEL_REG_OP_W3, words[3]);
}

void vaccel_load_a(const uint32_t words[4])
{
    vaccel_stage_operand(words);
    vaccel_mmio_write32(VACCEL_REG_CMD, VACCEL_CMD_LOAD_A);
}

void vaccel_load_b(const uint32_t words[4])
{
    vaccel_stage_operand(words);
    vaccel_mmio_write32(VACCEL_REG_CMD, VACCEL_CMD_LOAD_B);
}

void vaccel_set_opcode(uint32_t opcode)
{
    vaccel_mmio_write32(VACCEL_REG_OPCODE, opcode & 0x0FU);
}

void vaccel_issue_cmd(uint32_t cmd)
{
    vaccel_mmio_write32(VACCEL_REG_CMD, cmd);
}

void vaccel_exec_start(void)
{
    vaccel_mmio_write32(VACCEL_REG_CMD, VACCEL_CMD_EXEC);
}

uint32_t vaccel_read_status(void)
{
    return vaccel_mmio_read32(VACCEL_REG_STATUS);
}

void vaccel_clear_status(void)
{
    vaccel_mmio_write32(VACCEL_REG_CMD, VACCEL_CMD_CLEAR_STAT);
}

void vaccel_read_results(uint32_t out[4])
{
    out[0] = vaccel_mmio_read32(VACCEL_REG_RES_W0);
    out[1] = vaccel_mmio_read32(VACCEL_REG_RES_W1);
    out[2] = vaccel_mmio_read32(VACCEL_REG_RES_W2);
    out[3] = vaccel_mmio_read32(VACCEL_REG_RES_W3);
}

uint32_t vaccel_read_flags_raw(void)
{
    return vaccel_mmio_read32(VACCEL_REG_FLAGS);
}

void vaccel_decode_flags(uint32_t raw, vaccel_flags_t *decoded)
{
    decoded->raw = raw;
    decoded->ovf = (uint8_t)((raw >> VACCEL_FLAGS_OVF_SHIFT) & VACCEL_FLAGS_NIBBLE_MASK);
    decoded->exc = (uint8_t)((raw >> VACCEL_FLAGS_EXC_SHIFT) & VACCEL_FLAGS_NIBBLE_MASK);
    decoded->unf = (uint8_t)((raw >> VACCEL_FLAGS_UNF_SHIFT) & VACCEL_FLAGS_NIBBLE_MASK);
}

void vaccel_read_flags(vaccel_flags_t *decoded)
{
    vaccel_decode_flags(vaccel_read_flags_raw(), decoded);
}

int32_t vaccel_wait_done(uint32_t max_polls, uint32_t *status_out)
{
    uint32_t i;
    uint32_t st = 0U;

    if (max_polls == 0U) {
        if (status_out != (uint32_t *)0) {
            *status_out = 0U;
        }
        return VACCEL_ERR_BAD_ARG;
    }

    for (i = 0U; i < max_polls; i++) {
        st = vaccel_read_status();
        /* Check PROTO_ERR before DONE so protocol faults return immediately
         * even when DONE=0. */
        if ((st & VACCEL_STATUS_PROTO_ERR_MASK) != 0U) {
            if (status_out != (uint32_t *)0) {
                *status_out = st;
            }
            return VACCEL_ERR_PROTOCOL;
        }
        if ((st & VACCEL_STATUS_DONE_MASK) != 0U) {
            if (status_out != (uint32_t *)0) {
                *status_out = st;
            }
            return VACCEL_OK;
        }
    }

    /* Reuse last polled status without issuing an extra bus read */
    if (status_out != (uint32_t *)0) {
        *status_out = st;
    }
    return VACCEL_ERR_TIMEOUT;
}

int32_t vaccel_execute(uint32_t opcode,
                       const uint32_t op_a[4],
                       const uint32_t op_b[4],
                       uint32_t max_polls,
                       vaccel_result_t *result)
{
    int32_t rc;
    uint32_t st = 0U;

    /* Reject invalid pointers, zero poll limit, or out-of-range opcode (>15)
     * before issuing any MMIO transaction. Opcode 15 remains valid. */
    if ((op_a == (const uint32_t *)0) ||
        (op_b == (const uint32_t *)0) ||
        (result == (vaccel_result_t *)0) ||
        (max_polls == 0U) ||
        (opcode > VACCEL_OP_RESERVED)) {
        return VACCEL_ERR_BAD_ARG;
    }

    vaccel_load_a(op_a);
    vaccel_load_b(op_b);
    vaccel_set_opcode(opcode);
    vaccel_exec_start();

    rc = vaccel_wait_done(max_polls, &st);
    result->status_raw = st;
    if (rc != VACCEL_OK) {
        return rc;
    }

    vaccel_read_results(result->res);
    vaccel_read_flags(&result->flags);
    return VACCEL_OK;
}
