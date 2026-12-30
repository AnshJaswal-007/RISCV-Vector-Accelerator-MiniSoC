`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Testbench: tb_integer_alu
// Verifies rtl/integer_alu.v (Phase 2A standalone 32-bit integer ALU).
//
// Sections:
//   1. Directed tests for all 10 implemented integer opcodes (normal + edges)
//   2. Unsupported / reserved opcodes (0, 1, 2, 3, 9, 15) -> 0, flags=0
//   3. Explicit regression tests for all 14 checks that failed in Phase 1
//      baseline BASE-ALU (shifts fixed by 1, logical vs arith right shift,
//      and integer subtraction |a-b|).
//   4. Reproducible randomized testing (1,600 vectors across all 16 opcodes)
//      checked against an independent behavioral golden model.
// ============================================================================

module tb_integer_alu;

    localparam [3:0] OP_OR     = 4'd4;  // 0100
    localparam [3:0] OP_AND    = 4'd5;  // 0101
    localparam [3:0] OP_XOR    = 4'd6;  // 0110
    localparam [3:0] OP_SLL    = 4'd7;  // 0111
    localparam [3:0] OP_SRA    = 4'd8;  // 1000
    localparam [3:0] OP_NOT    = 4'd10; // 1010
    localparam [3:0] OP_ADD    = 4'd11; // 1011
    localparam [3:0] OP_SUB    = 4'd12; // 1100
    localparam [3:0] OP_MUL_HI = 4'd13; // 1101
    localparam [3:0] OP_MUL_LO = 4'd14; // 1110

    localparam integer RAND_VECTORS_PER_OPCODE = 100; // 16 * 100 = 1,600 random vectors

    reg  [31:0] a_operand;
    reg  [31:0] b_operand;
    reg  [3:0]  Operation;
    wire [31:0] ALU_Output;
    wire        Exception;
    wire        Overflow;
    wire        Underflow;

    integer seed;
    integer total_tests;
    integer pass_count;
    integer fail_count;

    integer dir_pass, dir_fail;
    integer unsup_pass, unsup_fail;
    integer reg_pass, reg_fail;
    integer rand_pass, rand_fail;

    integer op_i;
    integer k;
    reg [31:0] ra;
    reg [31:0] rb;
    reg [31:0] exp_r_out;
    reg        exp_r_exc;
    reg        exp_r_ovf;
    reg        exp_r_unf;

    integer op_pass [0:15];
    integer op_fail [0:15];

    integer_alu dut (
        .a_operand  (a_operand),
        .b_operand  (b_operand),
        .Operation  (Operation),
        .ALU_Output (ALU_Output),
        .Exception  (Exception),
        .Overflow   (Overflow),
        .Underflow  (Underflow)
    );

    // Independent behavioral golden reference model
    task golden_model;
        input  [3:0]  op;
        input  [31:0] a;
        input  [31:0] b;
        output [31:0] g_out;
        output        g_exc;
        output        g_ovf;
        output        g_unf;
        reg [32:0] g_sum;
        reg [63:0] g_prod;
        integer    sh;
        begin
            g_out = 32'd0;
            g_exc = 1'b0;
            g_ovf = 1'b0;
            g_unf = 1'b0;
            sh    = b & 32'h0000_001F;
            g_sum = 33'd0;
            g_prod = 64'd0;

            case (op)
                OP_OR:  g_out = a | b;
                OP_AND: g_out = a & b;
                OP_XOR: g_out = a ^ b;
                OP_SLL: g_out = a << sh;
                OP_SRA: begin
                    // Explicit bit-wise sign-extending shift as independent check
                    if (sh == 0) begin
                        g_out = a;
                    end else if (a[31] == 1'b1) begin
                        g_out = (a >> sh) | (32'hFFFF_FFFF << (32 - sh));
                    end else begin
                        g_out = a >> sh;
                    end
                end
                OP_NOT: g_out = ~a;
                OP_ADD: begin
                    g_sum = {1'b0, a} + {1'b0, b};
                    g_out = g_sum[31:0];
                    g_ovf = g_sum[32]; // Unsigned carry-out
                end
                OP_SUB: begin
                    g_out = a - b; // Modulo-2^32
                end
                OP_MUL_HI: begin
                    g_prod = {32'd0, a} * {32'd0, b};
                    g_out  = g_prod[63:32];
                end
                OP_MUL_LO: begin
                    g_prod = {32'd0, a} * {32'd0, b};
                    g_out  = g_prod[31:0];
                end
                default: begin
                    g_out = 32'd0;
                    g_exc = 1'b0;
                    g_ovf = 1'b0;
                    g_unf = 1'b0;
                end
            endcase
        end
    endtask

    // Apply stimulus, settle combinational logic, check & account by category
    // category: 0=directed, 1=unsupported, 2=regression, 3=random
    task check_case;
        input [1:0]      category;
        input [8*26-1:0] name;
        input [3:0]      op;
        input [31:0]     a;
        input [31:0]     b;
        input [31:0]     exp_out;
        input            exp_exc;
        input            exp_ovf;
        input            exp_unf;
        input            verbose;
        reg ok;
        begin
            a_operand = a;
            b_operand = b;
            Operation = op;
            #5;

            total_tests = total_tests + 1;
            ok = (ALU_Output === exp_out) &&
                 (Exception  === exp_exc) &&
                 (Overflow   === exp_ovf) &&
                 (Underflow  === exp_unf);

            if (ok) begin
                pass_count  = pass_count + 1;
                op_pass[op] = op_pass[op] + 1;
                case (category)
                    2'd0: dir_pass   = dir_pass + 1;
                    2'd1: unsup_pass = unsup_pass + 1;
                    2'd2: reg_pass   = reg_pass + 1;
                    default: rand_pass = rand_pass + 1;
                endcase
                if (verbose) begin
                    $display("[PASS] %0s | op=%b(%2d) a=%08h b=%08h | exp=%08h e%b o%b u%b act=%08h e%b o%b u%b",
                             name, op, op, a, b,
                             exp_out, exp_exc, exp_ovf, exp_unf,
                             ALU_Output, Exception, Overflow, Underflow);
                end
            end else begin
                fail_count  = fail_count + 1;
                op_fail[op] = op_fail[op] + 1;
                case (category)
                    2'd0: dir_fail   = dir_fail + 1;
                    2'd1: unsup_fail = unsup_fail + 1;
                    2'd2: reg_fail   = reg_fail + 1;
                    default: rand_fail = rand_fail + 1;
                endcase
                $display("[FAIL] %0s | op=%b(%2d) a=%08h b=%08h | exp=%08h e%b o%b u%b act=%08h e%b o%b u%b",
                         name, op, op, a, b,
                         exp_out, exp_exc, exp_ovf, exp_unf,
                         ALU_Output, Exception, Overflow, Underflow);
            end
        end
    endtask

    initial begin
        $dumpfile("sim/integer_alu/tb_integer_alu.vcd");
        $dumpvars(0, tb_integer_alu);

        seed        = 32'h2026_0225;
        a_operand   = 32'd0;
        b_operand   = 32'd0;
        Operation   = 4'd0;
        total_tests = 0;
        pass_count  = 0;
        fail_count  = 0;
        dir_pass    = 0; dir_fail   = 0;
        unsup_pass  = 0; unsup_fail = 0;
        reg_pass    = 0; reg_fail   = 0;
        rand_pass   = 0; rand_fail  = 0;

        for (op_i = 0; op_i < 16; op_i = op_i + 1) begin
            op_pass[op_i] = 0;
            op_fail[op_i] = 0;
        end

        $display("======================================================================");
        $display("PHASE 2A: Enhanced Standalone 32-bit integer_alu Verification");
        $display("Random PRNG seed = 32'h%08h (%0d vectors/opcode)", seed, RAND_VECTORS_PER_OPCODE);
        $display("======================================================================");

        // --- 1. Directed Tests ---
        // OR (4)
        check_case(2'd0, "DIR_OR_normal",       OP_OR,  32'h00FF_00AA, 32'h0F0F_5500, 32'h0FFF_55AA, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_OR_zero",         OP_OR,  32'h0000_0000, 32'h0000_0000, 32'h0000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_OR_compl",        OP_OR,  32'hAAAA_AAAA, 32'h5555_5555, 32'hFFFF_FFFF, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_OR_msb_lsb",      OP_OR,  32'h8000_0000, 32'h0000_0001, 32'h8000_0001, 1'b0, 1'b0, 1'b0, 1'b1);

        // AND (5)
        check_case(2'd0, "DIR_AND_normal",      OP_AND, 32'h0FFF_00AA, 32'h0F0F_0F0F, 32'h0F0F_000A, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_AND_zero_mask",   OP_AND, 32'hDEAD_BEEF, 32'h0000_0000, 32'h0000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_AND_all1_mask",   OP_AND, 32'h1234_5678, 32'hFFFF_FFFF, 32'h1234_5678, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_AND_disjoint",    OP_AND, 32'hAAAA_AAAA, 32'h5555_5555, 32'h0000_0000, 1'b0, 1'b0, 1'b0, 1'b1);

        // XOR (6)
        check_case(2'd0, "DIR_XOR_normal",      OP_XOR, 32'h0FFF_00AA, 32'h0F0F_0F0F, 32'h00F0_0FA5, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_XOR_self_zero",   OP_XOR, 32'hCAFE_BABE, 32'hCAFE_BABE, 32'h0000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_XOR_toggle_all",  OP_XOR, 32'h1234_5678, 32'hFFFF_FFFF, 32'hEDCB_A987, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_XOR_zero_id",     OP_XOR, 32'h8000_0001, 32'h0000_0000, 32'h8000_0001, 1'b0, 1'b0, 1'b0, 1'b1);

        // SLL (7) - variable shift by b[4:0]
        check_case(2'd0, "DIR_SLL_sh0",         OP_SLL, 32'h1234_5678, 32'd0,         32'h1234_5678, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SLL_sh1",         OP_SLL, 32'h8000_0001, 32'd1,         32'h0000_0002, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SLL_sh16",        OP_SLL, 32'h0000_ABCD, 32'd16,        32'hABCD_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SLL_sh31",        OP_SLL, 32'h0000_0001, 32'd31,        32'h8000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SLL_mask_32",     OP_SLL, 32'h1234_5678, 32'd32,        32'h1234_5678, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SLL_mask_33",     OP_SLL, 32'h0000_0003, 32'd33,        32'h0000_0006, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SLL_mask_63",     OP_SLL, 32'h0000_0003, 32'd63,        32'h8000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SLL_zero",        OP_SLL, 32'h0000_0000, 32'd17,        32'h0000_0000, 1'b0, 1'b0, 1'b0, 1'b1);

        // SRA (8) - signed arithmetic right shift by b[4:0]
        check_case(2'd0, "DIR_SRA_pos_sh0",     OP_SRA, 32'h7FFF_FFFF, 32'd0,         32'h7FFF_FFFF, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SRA_pos_sh1",     OP_SRA, 32'h0000_0008, 32'd1,         32'h0000_0004, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SRA_pos_sh4",     OP_SRA, 32'h0000_00F0, 32'd4,         32'h0000_000F, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SRA_pos_sh31",    OP_SRA, 32'h7FFF_FFFF, 32'd31,        32'h0000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SRA_neg_sh0",     OP_SRA, 32'h8000_0000, 32'd0,         32'h8000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SRA_neg_sh1",     OP_SRA, 32'h8000_0000, 32'd1,         32'hC000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SRA_neg_sh16",    OP_SRA, 32'h8001_0000, 32'd16,        32'hFFFF_8001, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SRA_neg_sh31",    OP_SRA, 32'h8000_0000, 32'd31,        32'hFFFF_FFFF, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SRA_mask_32",     OP_SRA, 32'hF000_0001, 32'd32,        32'hF000_0001, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SRA_mask_35",     OP_SRA, 32'hF000_0000, 32'd35,        32'hFE00_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SRA_mask_63",     OP_SRA, 32'h8000_0001, 32'd63,        32'hFFFF_FFFF, 1'b0, 1'b0, 1'b0, 1'b1);

        // NOT (10)
        check_case(2'd0, "DIR_NOT_zero",        OP_NOT, 32'h0000_0000, 32'hFFFF_FFFF, 32'hFFFF_FFFF, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_NOT_all1",        OP_NOT, 32'hFFFF_FFFF, 32'h1234_5678, 32'h0000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_NOT_pattern",     OP_NOT, 32'hA5A5_5A5A, 32'h0000_0000, 32'h5A5A_A5A5, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_NOT_orig_tb",     OP_NOT, 32'h4201_51EC, 32'h4242_147B, 32'hBDFE_AE13, 1'b0, 1'b0, 1'b0, 1'b1);

        // ADD (11) - Overflow = unsigned carry-out (NOT signed overflow)
        check_case(2'd0, "DIR_ADD_normal",      OP_ADD, 32'd10,        32'd25,        32'd35,        1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_ADD_zero",        OP_ADD, 32'h0000_0000, 32'h0000_0000, 32'h0000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_ADD_max_noc",     OP_ADD, 32'hFFFF_FFFE, 32'h0000_0001, 32'hFFFF_FFFF, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_ADD_carry_edge",  OP_ADD, 32'hFFFF_FFFF, 32'h0000_0001, 32'h0000_0000, 1'b0, 1'b1, 1'b0, 1'b1);
        check_case(2'd0, "DIR_ADD_msb_carry",   OP_ADD, 32'h8000_0000, 32'h8000_0000, 32'h0000_0000, 1'b0, 1'b1, 1'b0, 1'b1);
        check_case(2'd0, "DIR_ADD_max_max",     OP_ADD, 32'hFFFF_FFFF, 32'hFFFF_FFFF, 32'hFFFF_FFFE, 1'b0, 1'b1, 1'b0, 1'b1);
        check_case(2'd0, "DIR_ADD_compl_c1",    OP_ADD, 32'h1234_5678, 32'hEDCB_A988, 32'h0000_0000, 1'b0, 1'b1, 1'b0, 1'b1);
        check_case(2'd0, "DIR_ADD_swrap_c0",    OP_ADD, 32'h7FFF_FFFF, 32'h0000_0001, 32'h8000_0000, 1'b0, 1'b0, 1'b0, 1'b1);

        // SUB (12) - modulo-2^32
        check_case(2'd0, "DIR_SUB_a_gt_b",      OP_SUB, 32'd25,        32'd10,        32'd15,        1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SUB_equal",       OP_SUB, 32'd42,        32'd42,        32'd0,         1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SUB_zero",        OP_SUB, 32'h0000_0000, 32'h0000_0000, 32'h0000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SUB_max_1",       OP_SUB, 32'hFFFF_FFFF, 32'h0000_0001, 32'hFFFF_FFFE, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SUB_msb_1",       OP_SUB, 32'h8000_0000, 32'h0000_0001, 32'h7FFF_FFFF, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SUB_neg_wrap",    OP_SUB, 32'd10,        32'd25,        32'hFFFF_FFF1, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SUB_0_minus_1",   OP_SUB, 32'h0000_0000, 32'h0000_0001, 32'hFFFF_FFFF, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_SUB_pos_min",     OP_SUB, 32'h7FFF_FFFF, 32'h8000_0000, 32'hFFFF_FFFF, 1'b0, 1'b0, 1'b0, 1'b1);

        // MUL_HI (13) - unsigned 32x32->64 upper word
        check_case(2'd0, "DIR_MULH_0_0",        OP_MUL_HI, 32'h0000_0000, 32'h0000_0000, 32'h0000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_MULH_1_1",        OP_MUL_HI, 32'h0000_0001, 32'h0000_0001, 32'h0000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_MULH_max_0",      OP_MUL_HI, 32'hFFFF_FFFF, 32'h0000_0000, 32'h0000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_MULH_max_1",      OP_MUL_HI, 32'hFFFF_FFFF, 32'h0000_0001, 32'h0000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_MULH_max_2",      OP_MUL_HI, 32'hFFFF_FFFF, 32'h0000_0002, 32'h0000_0001, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_MULH_max_max",    OP_MUL_HI, 32'hFFFF_FFFF, 32'hFFFF_FFFF, 32'hFFFF_FFFE, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_MULH_2p16_sq",    OP_MUL_HI, 32'h0001_0000, 32'h0001_0000, 32'h0000_0001, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_MULH_msb_msb",    OP_MUL_HI, 32'h8000_0000, 32'h8000_0000, 32'h4000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_MULH_nontriv",    OP_MUL_HI, 32'h1234_5678, 32'h9ABC_DEF0, 32'h0B00_EA4E, 1'b0, 1'b0, 1'b0, 1'b1);

        // MUL_LO (14) - unsigned 32x32->64 lower word
        check_case(2'd0, "DIR_MULL_0_0",        OP_MUL_LO, 32'h0000_0000, 32'h0000_0000, 32'h0000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_MULL_1_1",        OP_MUL_LO, 32'h0000_0001, 32'h0000_0001, 32'h0000_0001, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_MULL_max_0",      OP_MUL_LO, 32'hFFFF_FFFF, 32'h0000_0000, 32'h0000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_MULL_max_1",      OP_MUL_LO, 32'hFFFF_FFFF, 32'h0000_0001, 32'hFFFF_FFFF, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_MULL_max_2",      OP_MUL_LO, 32'hFFFF_FFFF, 32'h0000_0002, 32'hFFFF_FFFE, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_MULL_max_max",    OP_MUL_LO, 32'hFFFF_FFFF, 32'hFFFF_FFFF, 32'h0000_0001, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_MULL_2p16_sq",    OP_MUL_LO, 32'h0001_0000, 32'h0001_0000, 32'h0000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_MULL_msb_msb",    OP_MUL_LO, 32'h8000_0000, 32'h8000_0000, 32'h0000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd0, "DIR_MULL_nontriv",    OP_MUL_LO, 32'h1234_5678, 32'h9ABC_DEF0, 32'h242D_2080, 1'b0, 1'b0, 1'b0, 1'b1);

        // --- 2. Unsupported / Reserved Opcodes (0, 1, 2, 3, 9, 15) ---
        check_case(2'd1, "UNSUP_op0",           4'd0,  32'hDEAD_BEEF, 32'hCAFE_BABE, 32'd0, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd1, "UNSUP_op1",           4'd1,  32'hDEAD_BEEF, 32'hCAFE_BABE, 32'd0, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd1, "UNSUP_op2",           4'd2,  32'hDEAD_BEEF, 32'hCAFE_BABE, 32'd0, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd1, "UNSUP_op3",           4'd3,  32'hDEAD_BEEF, 32'hCAFE_BABE, 32'd0, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd1, "UNSUP_op9",           4'd9,  32'hDEAD_BEEF, 32'hCAFE_BABE, 32'd0, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd1, "UNSUP_op15",          4'd15, 32'hDEAD_BEEF, 32'hCAFE_BABE, 32'd0, 1'b0, 1'b0, 1'b0, 1'b1);

        // --- 3. Phase 1 BASE-ALU Regression Cases (previously FAIL on upstream) ---
        // Note: RSH_log_by_31 (logical >> 31 of 0x8000_0000) is NOT included as SRA
        // because Phase 2A defines opcode 8 as signed arithmetic right shift (SRA).
        check_case(2'd2, "REG_LSH_by_0",        OP_SLL, 32'h1234_5678, 32'd0,         32'h1234_5678, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd2, "REG_LSH_by_3",        OP_SLL, 32'h0000_0005, 32'd3,         32'h0000_0028, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd2, "REG_LSH_by_31",       OP_SLL, 32'h0000_0001, 32'd31,        32'h8000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd2, "REG_LSH_by_4_all1",   OP_SLL, 32'hFFFF_FFFF, 32'd4,         32'hFFFF_FFF0, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd2, "REG_RSH_ari_by_1",    OP_SRA, 32'h8000_0000, 32'd1,         32'hC000_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd2, "REG_RSH_by_0",        OP_SRA, 32'h1234_5678, 32'd0,         32'h1234_5678, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd2, "REG_RSH_by_4",        OP_SRA, 32'h0000_00F0, 32'd4,         32'h0000_000F, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd2, "REG_RSH_ari_by_4",    OP_SRA, 32'h8000_0000, 32'd4,         32'hF800_0000, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd2, "REG_RSH_ari_by_31",   OP_SRA, 32'h8000_0000, 32'd31,        32'hFFFF_FFFF, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd2, "REG_SUB_10_m_25",     OP_SUB, 32'd10,        32'd25,        32'hFFFF_FFF1, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd2, "REG_SUB_0_m_1",       OP_SUB, 32'h0000_0000, 32'h0000_0001, 32'hFFFF_FFFF, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd2, "REG_SUB_1_m_msb",     OP_SUB, 32'h0000_0001, 32'h8000_0000, 32'h8000_0001, 1'b0, 1'b0, 1'b0, 1'b1);
        check_case(2'd2, "REG_SUB_nontriv",     OP_SUB, 32'h1234_5678, 32'h9ABC_DEF0, 32'h7777_7788, 1'b0, 1'b0, 1'b0, 1'b1);

        // --- 4. Reproducible Randomized Tests (all 16 opcodes) ---
        for (op_i = 0; op_i < 16; op_i = op_i + 1) begin
            for (k = 0; k < RAND_VECTORS_PER_OPCODE; k = k + 1) begin
                ra = $random(seed);
                rb = $random(seed);
                golden_model(op_i[3:0], ra, rb, exp_r_out, exp_r_exc, exp_r_ovf, exp_r_unf);
                check_case(2'd3, "RAND", op_i[3:0], ra, rb, exp_r_out, exp_r_exc, exp_r_ovf, exp_r_unf, 1'b0);
            end
        end

        $display("----------------------------------------------------------------------");
        $display("PER-OPCODE SUMMARY (pass/fail):");
        for (op_i = 0; op_i < 16; op_i = op_i + 1) begin
            $display("  op=%b(%2d): pass=%0d fail=%0d", op_i[3:0], op_i, op_pass[op_i], op_fail[op_i]);
        end
        $display("----------------------------------------------------------------------");
        $display("CATEGORY SUMMARY:");
        $display("  directed    : pass=%0d fail=%0d", dir_pass, dir_fail);
        $display("  unsupported : pass=%0d fail=%0d", unsup_pass, unsup_fail);
        $display("  regression  : pass=%0d fail=%0d", reg_pass, reg_fail);
        $display("  randomized  : pass=%0d fail=%0d", rand_pass, rand_fail);
        $display("SUMMARY_INT_ALU: total=%0d pass=%0d fail=%0d", total_tests, pass_count, fail_count);
        $display("----------------------------------------------------------------------");

        if (fail_count != 0)
            $fatal(1, "Phase 2A integer_alu verification FAILED with %0d error(s).", fail_count);
        else
            $finish;
    end

endmodule

`default_nettype wire
