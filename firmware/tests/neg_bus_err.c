/* Negative test 1: Unmapped system-bus access (0x6000_0000).
 * Expected SoC behavior: sticky bus_err asserted, valid peripheral state intact.
 */
#include <stdint.h>
#include "../driver/vector_accel.h"
#include "test_common.h"

uint32_t main(void)
{
    /* Perform a read from unmapped address space */
    volatile uint32_t val = *((volatile uint32_t *)0x60000000U);
    (void)val;
    /* Write marker so TB knows the unmapped access executed */
    return 0xBAD0B001U;
}
