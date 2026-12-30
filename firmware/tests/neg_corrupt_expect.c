/* Negative test 4: Deliberately corrupted expected result.
 * Runs a real INT ADD through the C driver, compares against a corrupted
 * expectation, and must return FAIL_NEG_CORRUPT_SIG (0xBAD0E001), never PASS_SIG.
 */
#include <stdint.h>
#include "../driver/vector_accel.h"
#include "test_common.h"

uint32_t main(void)
{
    static const uint32_t op_a[4] = { 1U, 2U, 3U, 4U };
    static const uint32_t op_b[4] = { 10U, 20U, 30U, 40U };
    static const uint32_t bad_exp[4] = { 11U, 22U, 33U, 999U }; /* Lane 3 corrupted */
    vaccel_result_t res;
    uint32_t lane;
    int32_t rc;

    rc = vaccel_execute(VACCEL_OP_ADD, op_a, op_b, VACCEL_DEFAULT_POLL_LIMIT, &res);
    if (rc != VACCEL_OK) {
        return 0xBAD0E002U;
    }

    for (lane = 0U; lane < 4U; lane++) {
        if (res.res[lane] != bad_exp[lane]) {
            return FAIL_NEG_CORRUPT_SIG;
        }
    }

    return PASS_SIG;
}
