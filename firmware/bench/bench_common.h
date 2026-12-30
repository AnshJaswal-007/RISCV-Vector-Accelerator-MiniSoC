/* Shared definitions and RAM record format for Phase 4E.2 benchmarks.
 *
 * Memory layout (enforced by firmware/bench/bench_link.ld):
 *   0x0000_0000 - 0x0000_2FFF : Firmware code, rodata, data, bss (12 KiB max)
 *   0x0000_3000 - 0x0000_33FF : bench_record_t RAM record (1 KiB)
 *   0x0000_3400 - 0x0000_3FFF : Stack (3 KiB, sp starts at 0x0000_4000)
 */

#ifndef BENCH_COMMON_H
#define BENCH_COMMON_H

#include <stdint.h>

#define BENCH_DBG_SIG_ADDR   ((uint32_t)0x50000000U)
#define BENCH_PASS_SIG       ((uint32_t)0x600D600DU)
#define BENCH_FAIL_BASE      ((uint32_t)0xBAD20000U)

#define BENCH_REC_ADDR       ((uint32_t)0x00003000U)
#define BENCH_REC_MAGIC      ((uint32_t)0xB4E20001U)

#define BENCH_SUITE_ADD_XOR  ((uint32_t)1U)
#define BENCH_SUITE_MUL_DOT  ((uint32_t)2U)
#define BENCH_SUITE_DEMO     ((uint32_t)3U)
#define BENCH_SUITE_REP_WAVE ((uint32_t)4U)

#define BENCH_KERN_ADD       ((uint32_t)0U)
#define BENCH_KERN_XOR       ((uint32_t)1U)
#define BENCH_KERN_MUL_LO    ((uint32_t)2U)
#define BENCH_KERN_DOT       ((uint32_t)3U)
#define BENCH_KERN_DSP_DEMO  ((uint32_t)4U)
#define BENCH_KERN_FP_DEMO   ((uint32_t)5U)

#define BENCH_TRIALS         ((uint32_t)3U)
#define BENCH_MAX_ENTRIES    ((uint32_t)16U)

typedef struct {
    uint32_t kernel_id;
    uint32_t length;
    uint32_t cpu_cycles[3];
    uint32_t acc_cycles[3];
    uint32_t cpu_median;
    uint32_t acc_median;
    uint32_t passed;
    uint32_t acc_execs;
    uint32_t order_flags; /* bit t: 0 = CPU->ACC, 1 = ACC->CPU */
} bench_entry_t;          /* 13 words = 52 bytes */

typedef struct {
    uint32_t      magic;
    uint32_t      suite_id;
    uint32_t      num_entries;
    uint32_t      total_errors;
    bench_entry_t entries[16];
} bench_record_t;         /* 16 + 832 = 848 bytes (< 1024 B reserved window) */

#define BENCH_RECORD ((volatile bench_record_t *)BENCH_REC_ADDR)

static inline uint32_t bench_median3(uint32_t a, uint32_t b, uint32_t c)
{
    if (a > b) { uint32_t t = a; a = b; b = t; }
    if (b > c) { uint32_t t = b; b = c; c = t; }
    if (a > b) { uint32_t t = a; a = b; b = t; }
    return b;
}

/* Deterministic xorshift32 PRNG (used ONLY outside timed regions) */
static inline uint32_t bench_rng_next(uint32_t *state)
{
    uint32_t x = *state;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    *state = x;
    return x;
}

static inline void bench_record_init(uint32_t suite_id)
{
    volatile uint32_t *p = (volatile uint32_t *)BENCH_REC_ADDR;
    uint32_t i;
    for (i = 0U; i < (sizeof(bench_record_t) / 4U); i++) {
        p[i] = 0U;
    }
    BENCH_RECORD->magic    = BENCH_REC_MAGIC;
    BENCH_RECORD->suite_id = suite_id;
}

/* Prevent GCC from optimizing away benchmark output arrays or scalars */
static inline void bench_clobber_ptr(void *p)
{
    __asm__ volatile ("" : : "r"(p) : "memory");
}

static inline void bench_clobber_u32(uint32_t v)
{
    __asm__ volatile ("" : : "r"(v) : "memory");
}

#endif /* BENCH_COMMON_H */
