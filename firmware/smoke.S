/* Bare-metal RV32I smoke test for PicoRV32 + vector_accel_mmio Mini-SoC (Phase 4D)
 *
 * Tests executed directly by PicoRV32 fetching from RAM @ 0x00000000:
 *   1. RAM word (sw/lw), halfword (sh/lh/lhu), and byte (sb/lb/lbu) accesses
 *   2. Vector accelerator integer ADD (op=11) with 4 distinct lanes & carry flag
 *   3. Vector accelerator integer OR  (op=4)  reusing loaded A/B
 *   4. Vector accelerator integer AND (op=5)  reusing loaded A/B
 *   5. Vector accelerator FP32 FADD   (op=0)  with normal, RNE tie, exact cancel, sNaN
 *
 * Writes 0x600D600D to 0x50000000 ONLY if every check passes.
 * Otherwise writes a distinct failure code (0xBAD0xxxx) to 0x50000000.
 */

    .section .text.start, "ax"
    .globl _start

.equ RAM_SCRATCH,   0x00003800
.equ ACCEL_BASE,    0x40000000
.equ OFF_OP_W0,     0x00
.equ OFF_OP_W1,     0x04
.equ OFF_OP_W2,     0x08
.equ OFF_OP_W3,     0x0C
.equ OFF_OPCODE,    0x10
.equ OFF_CMD,       0x14
.equ OFF_STATUS,    0x18
.equ OFF_RES_W0,    0x20
.equ OFF_RES_W1,    0x24
.equ OFF_RES_W2,    0x28
.equ OFF_RES_W3,    0x2C
.equ OFF_FLAGS,     0x30

.equ CMD_LOAD_A,    1
.equ CMD_LOAD_B,    2
.equ CMD_EXEC,      4
.equ CMD_CLR_STAT,  8

.equ DBG_SIG_ADDR,  0x50000000
.equ PASS_SIG,      0x600D600D

_start:
    /* Initialize stack pointer */
    li   sp, 0x00004000

    /* ================================================================
     * 1. RAM word, halfword, and byte access verification
     * ================================================================ */
    li   s0, RAM_SCRATCH

    /* Word store & load */
    li   t0, 0x11223344
    sw   t0, 0(s0)
    lw   t1, 0(s0)
    li   a0, 0xBAD00001
    bne  t1, t0, fail

    /* Byte store (overwrite byte 1 with 0xAA, byte 3 with 0x80) */
    li   t0, 0xAA
    sb   t0, 1(s0)
    li   t0, 0x80
    sb   t0, 3(s0)
    lw   t1, 0(s0)
    li   t2, 0x8022AA44
    li   a0, 0xBAD00002
    bne  t1, t2, fail

    /* Byte loads: signed vs unsigned */
    lbu  t1, 1(s0)
    li   t2, 0x000000AA
    li   a0, 0xBAD00003
    bne  t1, t2, fail

    lb   t1, 1(s0)
    li   t2, 0xFFFFFFAA
    li   a0, 0xBAD00004
    bne  t1, t2, fail

    /* Halfword store (overwrite upper halfword with 0x907F) */
    li   t0, 0x907F
    sh   t0, 2(s0)
    lw   t1, 0(s0)
    li   t2, 0x907FAA44
    li   a0, 0xBAD00005
    bne  t1, t2, fail

    /* Halfword loads: unsigned vs signed */
    lhu  t1, 2(s0)
    li   t2, 0x0000907F
    li   a0, 0xBAD00006
    bne  t1, t2, fail

    lh   t1, 2(s0)
    li   t2, 0xFFFF907F
    li   a0, 0xBAD00007
    bne  t1, t2, fail

    /* ================================================================
     * 2. Vector Accelerator: Integer ADD (op=11)
     *    A = {80000000, 12345678, 0000000A, FFFFFFFF}
     *    B = {00000001, 0000000F, 00000019, 00000001}
     *    R = {80000001, 12345687, 00000023, 00000000}, FLAGS = 0x00000001
     * ================================================================ */
    li   s1, ACCEL_BASE

    /* Stage and LOAD_A */
    li   t0, 0xFFFFFFFF
    sw   t0, OFF_OP_W0(s1)
    li   t0, 0x0000000A
    sw   t0, OFF_OP_W1(s1)
    li   t0, 0x12345678
    sw   t0, OFF_OP_W2(s1)
    li   t0, 0x80000000
    sw   t0, OFF_OP_W3(s1)
    li   t0, CMD_LOAD_A
    sw   t0, OFF_CMD(s1)

    /* Stage and LOAD_B */
    li   t0, 0x00000001
    sw   t0, OFF_OP_W0(s1)
    li   t0, 0x00000019
    sw   t0, OFF_OP_W1(s1)
    li   t0, 0x0000000F
    sw   t0, OFF_OP_W2(s1)
    li   t0, 0x00000001
    sw   t0, OFF_OP_W3(s1)
    li   t0, CMD_LOAD_B
    sw   t0, OFF_CMD(s1)

    /* Select ADD (11) and EXEC */
    li   t0, 11
    sw   t0, OFF_OPCODE(s1)
    li   t0, CMD_EXEC
    sw   t0, OFF_CMD(s1)

    /* Check STATUS == 1 (done=1, proto_err=0) */
    lw   t1, OFF_STATUS(s1)
    li   t2, 1
    li   a0, 0xBAD00010
    bne  t1, t2, fail

    /* Check ADD result words and flags */
    lw   t1, OFF_RES_W0(s1)
    li   t2, 0x00000000
    li   a0, 0xBAD00011
    bne  t1, t2, fail

    lw   t1, OFF_RES_W1(s1)
    li   t2, 0x00000023
    li   a0, 0xBAD00012
    bne  t1, t2, fail

    lw   t1, OFF_RES_W2(s1)
    li   t2, 0x12345687
    li   a0, 0xBAD00013
    bne  t1, t2, fail

    lw   t1, OFF_RES_W3(s1)
    li   t2, 0x80000001
    li   a0, 0xBAD00014
    bne  t1, t2, fail

    lw   t1, OFF_FLAGS(s1)
    li   t2, 0x00000001
    li   a0, 0xBAD00015
    bne  t1, t2, fail

    /* ================================================================
     * 3. Vector Accelerator: Integer OR (op=4) reusing A/B
     *    R = {80000001, 1234567F, 0000001B, FFFFFFFF}, FLAGS = 0x00000000
     * ================================================================ */
    li   t0, 4
    sw   t0, OFF_OPCODE(s1)
    li   t0, CMD_EXEC
    sw   t0, OFF_CMD(s1)

    lw   t1, OFF_RES_W0(s1)
    li   t2, 0xFFFFFFFF
    li   a0, 0xBAD00021
    bne  t1, t2, fail

    lw   t1, OFF_RES_W1(s1)
    li   t2, 0x0000001B
    li   a0, 0xBAD00022
    bne  t1, t2, fail

    lw   t1, OFF_RES_W2(s1)
    li   t2, 0x1234567F
    li   a0, 0xBAD00023
    bne  t1, t2, fail

    lw   t1, OFF_RES_W3(s1)
    li   t2, 0x80000001
    li   a0, 0xBAD00024
    bne  t1, t2, fail

    lw   t1, OFF_FLAGS(s1)
    li   t2, 0x00000000
    li   a0, 0xBAD00025
    bne  t1, t2, fail

    /* ================================================================
     * 4. Vector Accelerator: Integer AND (op=5) reusing A/B
     *    R = {00000000, 00000008, 00000008, 00000001}, FLAGS = 0x00000000
     * ================================================================ */
    li   t0, 5
    sw   t0, OFF_OPCODE(s1)
    li   t0, CMD_EXEC
    sw   t0, OFF_CMD(s1)

    lw   t1, OFF_RES_W0(s1)
    li   t2, 0x00000001
    li   a0, 0xBAD00031
    bne  t1, t2, fail

    lw   t1, OFF_RES_W1(s1)
    li   t2, 0x00000008
    li   a0, 0xBAD00032
    bne  t1, t2, fail

    lw   t1, OFF_RES_W2(s1)
    li   t2, 0x00000008
    li   a0, 0xBAD00033
    bne  t1, t2, fail

    lw   t1, OFF_RES_W3(s1)
    li   t2, 0x00000000
    li   a0, 0xBAD00034
    bne  t1, t2, fail

    lw   t1, OFF_FLAGS(s1)
    li   t2, 0x00000000
    li   a0, 0xBAD00035
    bne  t1, t2, fail

    /* ================================================================
     * 5. Vector Accelerator: FP32 FADD (op=0)
     *    A = {7F800001 (sNaN), 40500000 (3.25), 3F800001, 3FC00000 (1.5)}
     *    B = {3F800000 (1.0),  C0500000 (-3.25),33800000, 40100000 (2.25)}
     *    R = {7FC00000 (qNaN), 00000000 (+0.0), 3F800002, 40700000 (3.75)}
     *    FLAGS = 0x00000080 (Exception[3]=1 from sNaN in lane 3)
     * ================================================================ */
    li   t0, 0x3FC00000
    sw   t0, OFF_OP_W0(s1)
    li   t0, 0x3F800001
    sw   t0, OFF_OP_W1(s1)
    li   t0, 0x40500000
    sw   t0, OFF_OP_W2(s1)
    li   t0, 0x7F800001
    sw   t0, OFF_OP_W3(s1)
    li   t0, CMD_LOAD_A
    sw   t0, OFF_CMD(s1)

    li   t0, 0x40100000
    sw   t0, OFF_OP_W0(s1)
    li   t0, 0x33800000
    sw   t0, OFF_OP_W1(s1)
    li   t0, 0xC0500000
    sw   t0, OFF_OP_W2(s1)
    li   t0, 0x3F800000
    sw   t0, OFF_OP_W3(s1)
    li   t0, CMD_LOAD_B
    sw   t0, OFF_CMD(s1)

    li   t0, 0
    sw   t0, OFF_OPCODE(s1)
    li   t0, CMD_EXEC
    sw   t0, OFF_CMD(s1)

    /* Check STATUS == 1 (arithmetic Exception must NOT set proto_err) */
    lw   t1, OFF_STATUS(s1)
    li   t2, 1
    li   a0, 0xBAD00040
    bne  t1, t2, fail

    lw   t1, OFF_RES_W0(s1)
    li   t2, 0x40700000
    li   a0, 0xBAD00041
    bne  t1, t2, fail

    lw   t1, OFF_RES_W1(s1)
    li   t2, 0x3F800002
    li   a0, 0xBAD00042
    bne  t1, t2, fail

    lw   t1, OFF_RES_W2(s1)
    li   t2, 0x00000000
    li   a0, 0xBAD00043
    bne  t1, t2, fail

    lw   t1, OFF_RES_W3(s1)
    li   t2, 0x7FC00000
    li   a0, 0xBAD00044
    bne  t1, t2, fail

    lw   t1, OFF_FLAGS(s1)
    li   t2, 0x00000080
    li   a0, 0xBAD00045
    bne  t1, t2, fail

    /* All checks passed -> write PASS signature */
    li   s2, DBG_SIG_ADDR
    li   t0, PASS_SIG
    sw   t0, 0(s2)

done_loop:
    j    done_loop

fail:
    li   s2, DBG_SIG_ADDR
    sw   a0, 0(s2)

fail_loop:
    j    fail_loop
