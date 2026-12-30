/* Negative test 2: Illegal RV32I processor instruction (0x00000000).
 * Expected SoC behavior: PicoRV32 (CATCH_ILLINSN=1) asserts trap=1.
 */
#include <stdint.h>

uint32_t main(void)
{
    __asm__ volatile (".word 0x00000000");
    return 0xBAD0B002U;
}
