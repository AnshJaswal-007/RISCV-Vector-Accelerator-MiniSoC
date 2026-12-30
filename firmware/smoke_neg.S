/* Minimal negative smoke test: writes failure signature 0xBAD0DEAD to 0x50000000.
 * Used to confirm tb_mini_soc rejects non-PASS signatures with nonzero exit status.
 */
    .section .text.start, "ax"
    .globl _start

_start:
    li   s0, 0x50000000
    li   t0, 0xBAD0DEAD
    sw   t0, 0(s0)
hang:
    j    hang
