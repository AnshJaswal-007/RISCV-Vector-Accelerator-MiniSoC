/* Linker script for Bare-Metal C Firmware on PicoRV32 Mini-SoC (Phase 4E.1)
 *
 * Memory layout:
 *   0x0000_0000 - 0x0000_3FFF : 16 KiB unified RAM (instr + data + stack)
 *
 * Ensures:
 *   - .text.start (_start) is placed at address 0x0000_0000
 *   - .data and .bss are 4-byte aligned
 *   - Minimum 2048 bytes (2 KiB) of free RAM remain for the stack
 */

ENTRY(_start)

MEMORY
{
    RAM (rwx) : ORIGIN = 0x00000000, LENGTH = 16K
}

_stack_min_bytes = 2048;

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

    __heap_end_marker = .;
    _stack_top = ORIGIN(RAM) + LENGTH(RAM);

    /* Enforce that static image leaves at least _stack_min_bytes for stack */
    ASSERT((_stack_top - __bss_end) >= _stack_min_bytes,
           "ERROR: Firmware image leaves less than 2 KiB for stack in 16 KiB RAM!")
}
