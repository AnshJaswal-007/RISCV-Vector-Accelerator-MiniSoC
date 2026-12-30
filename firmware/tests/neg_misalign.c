/* Negative test 3: Misaligned 32-bit word load (0x00003802).
 * Expected SoC behavior: PicoRV32 (CATCH_MISALIGN=1) asserts trap=1.
 */
#include <stdint.h>

uint32_t main(void)
{
    volatile uint32_t val;
    __asm__ volatile (
        "li t0, 0x00003802\n\t"
        "lw %0, 0(t0)\n\t"
        : "=r"(val)
        :
        : "t0"
    );
    (void)val;
    return 0xBAD0B003U;
}
