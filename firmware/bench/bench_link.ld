/* Linker script for Phase 4E.2 Benchmark Firmware on PicoRV32 Mini-SoC.
 *
 * Strictly partitioned 16 KiB RAM map:
 *   0x0000_0000 - 0x0000_2FFF : Firmware .text/.rodata/.data/.bss (12 KiB max)
 *   0x0000_3000 - 0x0000_33FF : Fixed bench_record_t RAM region (1 KiB)
 *   0x0000_3400 - 0x0000_3FFF : Stack region (3 KiB, grows down from 0x4000)
 */

ENTRY(_start)

MEMORY
{
    RAM (rwx) : ORIGIN = 0x00000000, LENGTH = 12K
}

_bench_rec_start = 0x00003000;
_stack_top       = 0x00004000;

SECTIONS
{
    .text : ALIGN(4)
    {
        __text_start = .;
        KEEP(*(.text.start))
        *(.text*)
        __text_end = .;
    } > RAM

    .rodata : ALIGN(4)
    {
        __rodata_start = .;
        *(.rodata*)
        *(.srodata*)
        __rodata_end = .;
    } > RAM

    .data : ALIGN(4)
    {
        __data_start = .;
        *(.data*)
        *(.sdata*)
        . = ALIGN(4);
        __data_end = .;
    } > RAM

    __global_pointer$ = __data_start + 0x800;

    .bss (NOLOAD) : ALIGN(4)
    {
        __bss_start = .;
        *(.bss*)
        *(.sbss*)
        *(COMMON)
        . = ALIGN(4);
        __bss_end = .;
    } > RAM

    ASSERT(__bss_end <= _bench_rec_start,
           "ERROR: Benchmark firmware overlaps 0x3000 bench_record_t region!")
}
