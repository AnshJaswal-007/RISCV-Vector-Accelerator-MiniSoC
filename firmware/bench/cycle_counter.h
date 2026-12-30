/* Reusable RV32I cycle-counter measurement utility for PicoRV32.
 *
 * Uses PicoRV32's enabled 32-bit cycle counter (ENABLE_COUNTERS=1,
 * ENABLE_COUNTERS64=0) via the standard RISC-V rdcycle encoding
 * (csrrs rd, 0xC00, x0). Emitted with .insn i so compilation stays
 * strictly -march=rv32i -mabi=ilp32 without extra ISA flags.
 *
 * Compiler memory barriers prevent instruction reordering across timed
 * region boundaries. Unsigned 32-bit subtraction handles a single wrap
 * safely as long as the measured interval is < 2^32 cycles.
 */

#ifndef CYCLE_COUNTER_H
#define CYCLE_COUNTER_H

#include <stdint.h>

static inline void bench_compiler_barrier(void)
{
    __asm__ volatile ("" : : : "memory");
}

static inline uint32_t bench_rdcycle(void)
{
    uint32_t c;
    __asm__ volatile (".insn i 0x73, 2, %0, zero, -1024" : "=r"(c) : : "memory");
    return c;
}

static inline uint32_t bench_cycle_start(void)
{
    bench_compiler_barrier();
    return bench_rdcycle();
}

static inline uint32_t bench_cycle_stop(uint32_t start)
{
    uint32_t end = bench_rdcycle();
    bench_compiler_barrier();
    return (uint32_t)(end - start);
}

#endif /* CYCLE_COUNTER_H */
