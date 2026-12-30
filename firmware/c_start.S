/* Bare-metal RV32I C startup for PicoRV32 Mini-SoC (Phase 4E.1)
 *
 * Responsibilities:
 *   1. Initialize stack pointer (sp) to _stack_top (0x00004000).
 *   2. Initialize global pointer (gp) to __global_pointer$ for ABI safety
 *      (compilation also uses -msmall-data-limit=0 / -mno-relax).
 *   3. Zero-initialize .bss from __bss_start to __bss_end.
 *   4. Call main().
 *   5. If main() returns, write the returned uint32_t signature to the
 *      debug signature register (0x50000000) and halt in a tight loop.
 *
 * Strictly RV32I instructions only (no M/C/F/Zicsr extensions).
 */

    .section .text.start, "ax"
    .globl _start
    .type _start, @function

_start:
    /* Set stack pointer to top of 16 KiB RAM */
    la   sp, _stack_top

    /* Initialize global pointer safely */
    .option push
    .option norelax
    la   gp, __global_pointer$
    .option pop

    /* Zero-initialize .bss section (word-aligned by linker script) */
    la   t0, __bss_start
    la   t1, __bss_end
bss_clear_loop:
    bgeu t0, t1, bss_clear_done
    sw   zero, 0(t0)
    addi t0, t0, 4
    j    bss_clear_loop
bss_clear_done:

    /* Call C entry point: uint32_t main(void) */
    jal  ra, main

    /* If main() returns, write its return value to debug signature register */
    li   t0, 0x50000000
    sw   a0, 0(t0)

halt_loop:
    j    halt_loop

    .size _start, . - _start
