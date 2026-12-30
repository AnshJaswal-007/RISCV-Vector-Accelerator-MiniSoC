`timescale 1ns/1ps

// Baseline integer/bitwise/shift/zero verification testbench for upstream ALU.v.
// Compiles against untouched reference_upstream/verilog/rtl/ALU/ALU.v.
//
// IMPORTANT: PASS/FAIL is judged against DESIRED standard 32-bit semantics,
// NOT against known upstream bugs. Failures that reproduce a suspected
// upstream bug are explicitly tagged [REPRODUCED_BUG: <tag>].

module tb_alu_int_baseline;

    // Opcodes from reference_upstream/verilog/rtl/ALU/ALU.v
    localparam [3:0] OP_OR      = 4'b0100; // 4
    localparam [3:0] OP_AND     = 4'b0101; // 5
    localparam [3:0] OP_XOR     = 4'b0110; // 6
    localparam [3:0] OP_LSHIFT  = 4'b0111; // 7
    localparam [3:0] OP_RSHIFT  = 4'b1000; // 8
    localparam [3:0] OP_NOT     = 4'b1010; // 10
    localparam [3:0] OP_INT_ADD = 4'b1011; // 11
    localparam [3:0] OP_INT_SUB = 4'b1100; // 12
    localparam [3:0] OP_MUL_MSB = 4'b1101; // 13
    localparam [3:0] OP_MUL_LSB = 4'b1110; // 14
    localparam [3:0] OP_ZERO    = 4'b1111; // 15

    reg  [31:0] a_operand;
    reg  [31:0] b_operand;
    reg  [3:0]  Operation;
    wire [31:0] ALU_Output;
    wire        Exception;
    wire        Overflow;
    wire        Underflow;

    reg clk;

    integer total_tests;
    integer pass_count;
    integer fail_count;
    integer repro_bug_count;
    integer unexpected_fail_count;

    // Instantiate untouched upstream 32-bit ALU
    ALU dut (
        .a_operand  (a_operand),
        .b_operand  (b_operand),
        .Operation  (Operation),
        .ALU_Output (ALU_Output),
        .Exception  (Exception),
        .Overflow   (Overflow),
        .Underflow  (Underflow)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task check_op;
        input [8*28-1:0] test_name;
        input [3:0]      op;
        input [31:0]     a;
        input [31:0]     b;
        input [31:0]     exp_out;
        input            exp_exc;
        input            exp_ovf;
        input            exp_unf;
        input [8*28-1:0] bug_tag; // "NONE" if no suspected upstream bug expected
        input [8*44-1:0] note;
        reg ok;
        begin
            // Apply stimulus away from the rising clock edge
            @(negedge clk);
            a_operand = a;
            b_operand = b;
            Operation = op;

            // Sample after rising clock edge (combinational DUT settled)
            @(posedge clk);
            #1;

            total_tests = total_tests + 1;
            ok = (ALU_Output === exp_out) &&
                 (Exception  === exp_exc) &&
                 (Overflow   === exp_ovf) &&
                 (Underflow  === exp_unf);

            if (ok) begin
                pass_count = pass_count + 1;
                $display("[PASS] %0s | op=%b(%2d) a=%08h b=%08h | exp=%08h e%b o%b u%b act=%08h e%b o%b u%b | %0s",
                         test_name, op, op, a, b,
                         exp_out, exp_exc, exp_ovf, exp_unf,
                         ALU_Output, Exception, Overflow, Underflow,
                         note);
            end else begin
                fail_count = fail_count + 1;
                if (bug_tag != "NONE") begin
                    repro_bug_count = repro_bug_count + 1;
                    $display("[FAIL] %0s | op=%b(%2d) a=%08h b=%08h | exp=%08h e%b o%b u%b act=%08h e%b o%b u%b | REPRODUCED_BUG=%0s | %0s",
                             test_name, op, op, a, b,
                             exp_out, exp_exc, exp_ovf, exp_unf,
                             ALU_Output, Exception, Overflow, Underflow,
                             bug_tag, note);
                end else begin
                    unexpected_fail_count = unexpected_fail_count + 1;
                    $display("[FAIL] %0s | op=%b(%2d) a=%08h b=%08h | exp=%08h e%b o%b u%b act=%08h e%b o%b u%b | UNEXPECTED_FAIL | %0s",
                             test_name, op, op, a, b,
                             exp_out, exp_exc, exp_ovf, exp_unf,
                             ALU_Output, Exception, Overflow, Underflow,
                             note);
                end
            end
        end
    endtask

    initial begin
        $dumpfile("sim/baseline/tb_alu_int_baseline.vcd");
        $dumpvars(0, tb_alu_int_baseline);

        a_operand             = 32'd0;
        b_operand             = 32'd0;
        Operation             = OP_ZERO;
        total_tests           = 0;
        pass_count            = 0;
        fail_count            = 0;
        repro_bug_count       = 0;
        unexpected_fail_count = 0;

        $display("======================================================================");
        $display("BASE-ALU: Single 32-bit Upstream ALU Integer Characterization");
        $display("Desired semantics tested; upstream bugs are explicitly reported FAIL.");
        $display("======================================================================");

        // --- OR (0100 / 4) ---
        check_op("OR_normal",        OP_OR,  32'h00FF_00AA, 32'h0F0F_5500, 32'h0FFF_55AA, 1'b0, 1'b0, 1'b0, "NONE", "bitwise OR");
        check_op("OR_zeros",         OP_OR,  32'h0000_0000, 32'h0000_0000, 32'h0000_0000, 1'b0, 1'b0, 1'b0, "NONE", "zero identity");
        check_op("OR_complementary", OP_OR,  32'hAAAA_AAAA, 32'h5555_5555, 32'hFFFF_FFFF, 1'b0, 1'b0, 1'b0, "NONE", "all ones result");
        check_op("OR_msb_lsb",       OP_OR,  32'h8000_0000, 32'h0000_0001, 32'h8000_0001, 1'b0, 1'b0, 1'b0, "NONE", "MSB and LSB");

        // --- AND (0101 / 5) ---
        check_op("AND_normal",       OP_AND, 32'h0FFF_00AA, 32'h0F0F_0F0F, 32'h0F0F_000A, 1'b0, 1'b0, 1'b0, "NONE", "bitwise AND");
        check_op("AND_zero_mask",    OP_AND, 32'hDEAD_BEEF, 32'h0000_0000, 32'h0000_0000, 1'b0, 1'b0, 1'b0, "NONE", "zero mask");
        check_op("AND_all1_mask",    OP_AND, 32'h1234_5678, 32'hFFFF_FFFF, 32'h1234_5678, 1'b0, 1'b0, 1'b0, "NONE", "all-1 identity");
        check_op("AND_disjoint",     OP_AND, 32'hAAAA_AAAA, 32'h5555_5555, 32'h0000_0000, 1'b0, 1'b0, 1'b0, "NONE", "disjoint bits");

        // --- XOR (0110 / 6) ---
        check_op("XOR_normal",       OP_XOR, 32'h0FFF_00AA, 32'h0F0F_0F0F, 32'h00F0_0FA5, 1'b0, 1'b0, 1'b0, "NONE", "bitwise XOR");
        check_op("XOR_self_zero",    OP_XOR, 32'hCAFE_BABE, 32'hCAFE_BABE, 32'h0000_0000, 1'b0, 1'b0, 1'b0, "NONE", "a^a == 0");
        check_op("XOR_toggle_all",   OP_XOR, 32'h1234_5678, 32'hFFFF_FFFF, 32'hEDCB_A987, 1'b0, 1'b0, 1'b0, "NONE", "toggle all bits");
        check_op("XOR_zero_id",      OP_XOR, 32'h8000_0001, 32'h0000_0000, 32'h8000_0001, 1'b0, 1'b0, 1'b0, "NONE", "zero identity");

        // --- NOT (1010 / 10) ---
        check_op("NOT_zero",         OP_NOT, 32'h0000_0000, 32'hFFFF_FFFF, 32'hFFFF_FFFF, 1'b0, 1'b0, 1'b0, "NONE", "~0, b ignored");
        check_op("NOT_all1",         OP_NOT, 32'hFFFF_FFFF, 32'h1234_5678, 32'h0000_0000, 1'b0, 1'b0, 1'b0, "NONE", "~all1, b ignored");
        check_op("NOT_pattern",      OP_NOT, 32'hA5A5_5A5A, 32'h0000_0000, 32'h5A5A_A5A5, 1'b0, 1'b0, 1'b0, "NONE", "alternating");
        check_op("NOT_orig_tb_vec",  OP_NOT, 32'h4201_51EC, 32'h4242_147B, 32'hBDFE_AE13, 1'b0, 1'b0, 1'b0, "NONE", "orig ALU_Tb.sv vec (~a vs 42A1B333)");

        // --- Left Shift (0111 / 7) ---
        // Desired: variable logical shift left a << b[4:0]. Upstream: fixed a << 1.
        check_op("LSH_by_1_basic",   OP_LSHIFT, 32'h0000_0001, 32'd1,  32'h0000_0002, 1'b0, 1'b0, 1'b0, "NONE",           "matches when b==1");
        check_op("LSH_by_1_msb_out", OP_LSHIFT, 32'h8000_0001, 32'd1,  32'h0000_0002, 1'b0, 1'b0, 1'b0, "NONE",           "MSB drops when b==1");
        check_op("LSH_by_0",         OP_LSHIFT, 32'h1234_5678, 32'd0,  32'h1234_5678, 1'b0, 1'b0, 1'b0, "SHIFT_FIXED_BY_1", "desired a<<0; upstream a<<1");
        check_op("LSH_by_3",         OP_LSHIFT, 32'h0000_0005, 32'd3,  32'h0000_0028, 1'b0, 1'b0, 1'b0, "SHIFT_FIXED_BY_1", "desired a<<3; upstream a<<1");
        check_op("LSH_by_31",        OP_LSHIFT, 32'h0000_0001, 32'd31, 32'h8000_0000, 1'b0, 1'b0, 1'b0, "SHIFT_FIXED_BY_1", "desired a<<31; upstream a<<1");
        check_op("LSH_by_4_all1",    OP_LSHIFT, 32'hFFFF_FFFF, 32'd4,  32'hFFFF_FFF0, 1'b0, 1'b0, 1'b0, "SHIFT_FIXED_BY_1", "desired a<<4; upstream a<<1");
        check_op("LSH_zero_by_4",    OP_LSHIFT, 32'h0000_0000, 32'd4,  32'h0000_0000, 1'b0, 1'b0, 1'b0, "NONE",           "0<<4==0<<1 (coincidental)");

        // --- Right Shift (1000 / 8) ---
        // Note: Instruction_comparison lists '>>' (logical); paper Table I lists 'vsra' (arithmetic).
        // Upstream executes fixed logical a >> 1 and ignores b_operand.
        check_op("RSH_log_by_1_pos", OP_RSHIFT, 32'h0000_0008, 32'd1,  32'h0000_0004, 1'b0, 1'b0, 1'b0, "NONE",                      "matches when b==1 and a>=0");
        check_op("RSH_log_by_1_odd", OP_RSHIFT, 32'h0000_0003, 32'd1,  32'h0000_0001, 1'b0, 1'b0, 1'b0, "NONE",                      "LSB drops when b==1");
        check_op("RSH_log_by_1_neg", OP_RSHIFT, 32'h8000_0000, 32'd1,  32'h4000_0000, 1'b0, 1'b0, 1'b0, "NONE",                      "logical >> match (b==1)");
        check_op("RSH_ari_by_1_neg", OP_RSHIFT, 32'h8000_0000, 32'd1,  32'hC000_0000, 1'b0, 1'b0, 1'b0, "RSHIFT_LOGICAL_NOT_ARITH",  "paper vsra >>>1 vs upstream >>1");
        check_op("RSH_log_by_0",     OP_RSHIFT, 32'h1234_5678, 32'd0,  32'h1234_5678, 1'b0, 1'b0, 1'b0, "SHIFT_FIXED_BY_1",          "desired a>>0; upstream a>>1");
        check_op("RSH_log_by_4",     OP_RSHIFT, 32'h0000_00F0, 32'd4,  32'h0000_000F, 1'b0, 1'b0, 1'b0, "SHIFT_FIXED_BY_1",          "desired a>>4; upstream a>>1");
        check_op("RSH_log_by_31",    OP_RSHIFT, 32'h8000_0000, 32'd31, 32'h0000_0001, 1'b0, 1'b0, 1'b0, "SHIFT_FIXED_BY_1",          "desired a>>31; upstream a>>1");
        check_op("RSH_ari_by_4_neg", OP_RSHIFT, 32'h8000_0000, 32'd4,  32'hF800_0000, 1'b0, 1'b0, 1'b0, "SHIFT_FIXED_1_NOT_ARITH",   "paper vsra >>>4 vs upstream >>1");
        check_op("RSH_ari_by_31",    OP_RSHIFT, 32'h8000_0000, 32'd31, 32'hFFFF_FFFF, 1'b0, 1'b0, 1'b0, "SHIFT_FIXED_1_NOT_ARITH",   "paper vsra >>>31 vs upstream >>1");
        check_op("RSH_zero_by_4",    OP_RSHIFT, 32'h0000_0000, 32'd4,  32'h0000_0000, 1'b0, 1'b0, 1'b0, "NONE",                      "0>>4==0>>1 (coincidental)");

        // --- Integer Addition (1011 / 11) ---
        // Overflow output = unsigned carry-out (int_add[32])
        check_op("ADD_normal",       OP_INT_ADD, 32'd10,        32'd25,        32'd35,        1'b0, 1'b0, 1'b0, "NONE", "10+25=35 no carry");
        check_op("ADD_zero",         OP_INT_ADD, 32'h0000_0000, 32'h0000_0000, 32'h0000_0000, 1'b0, 1'b0, 1'b0, "NONE", "0+0");
        check_op("ADD_max_no_carry", OP_INT_ADD, 32'hFFFF_FFFE, 32'h0000_0001, 32'hFFFF_FFFF, 1'b0, 1'b0, 1'b0, "NONE", "max-1 + 1 = max");
        check_op("ADD_carry_edge",   OP_INT_ADD, 32'hFFFF_FFFF, 32'h0000_0001, 32'h0000_0000, 1'b0, 1'b1, 1'b0, "NONE", "unsigned carry out");
        check_op("ADD_msb_carry",    OP_INT_ADD, 32'h8000_0000, 32'h8000_0000, 32'h0000_0000, 1'b0, 1'b1, 1'b0, "NONE", "MSB+MSB carry out");
        check_op("ADD_max_plus_max", OP_INT_ADD, 32'hFFFF_FFFF, 32'hFFFF_FFFF, 32'hFFFF_FFFE, 1'b0, 1'b1, 1'b0, "NONE", "max+max carry out");
        check_op("ADD_compl_carry",  OP_INT_ADD, 32'h1234_5678, 32'hEDCB_A988, 32'h0000_0000, 1'b0, 1'b1, 1'b0, "NONE", "exact 2^32 wrap");
        check_op("ADD_s_wrap_c0",    OP_INT_ADD, 32'h7FFF_FFFF, 32'h0000_0001, 32'h8000_0000, 1'b0, 1'b0, 1'b0, "NONE", "no unsigned carry (note: signed ovf)");

        // --- Integer Subtraction (1100 / 12) ---
        // Desired: standard 32-bit two's-complement a - b (mod 2^32).
        // Upstream: unsigned absolute difference |a - b|, flags always 0.
        check_op("SUB_a_gt_b",       OP_INT_SUB, 32'd25,        32'd10,        32'd15,        1'b0, 1'b0, 1'b0, "NONE",             "25-10=15");
        check_op("SUB_equal",        OP_INT_SUB, 32'd42,        32'd42,        32'd0,         1'b0, 1'b0, 1'b0, "NONE",             "42-42=0");
        check_op("SUB_zero_zero",    OP_INT_SUB, 32'h0000_0000, 32'h0000_0000, 32'h0000_0000, 1'b0, 1'b0, 1'b0, "NONE",             "0-0=0");
        check_op("SUB_max_max",      OP_INT_SUB, 32'hFFFF_FFFF, 32'hFFFF_FFFF, 32'h0000_0000, 1'b0, 1'b0, 1'b0, "NONE",             "max-max=0");
        check_op("SUB_max_minus_1",  OP_INT_SUB, 32'hFFFF_FFFF, 32'h0000_0001, 32'hFFFF_FFFE, 1'b0, 1'b0, 1'b0, "NONE",             "max-1");
        check_op("SUB_msb_minus_1",  OP_INT_SUB, 32'h8000_0000, 32'h0000_0001, 32'h7FFF_FFFF, 1'b0, 1'b0, 1'b0, "NONE",             "across signed boundary");
        check_op("SUB_a_lt_b_small", OP_INT_SUB, 32'd10,        32'd25,        32'hFFFF_FFF1, 1'b0, 1'b0, 1'b0, "INT_SUB_ABS_DIFF", "desired -15; upstream |10-25|=15");
        check_op("SUB_0_minus_1",    OP_INT_SUB, 32'h0000_0000, 32'h0000_0001, 32'hFFFF_FFFF, 1'b0, 1'b0, 1'b0, "INT_SUB_ABS_DIFF", "desired -1; upstream |0-1|=1");
        check_op("SUB_1_minus_msb",  OP_INT_SUB, 32'h0000_0001, 32'h8000_0000, 32'h8000_0001, 1'b0, 1'b0, 1'b0, "INT_SUB_ABS_DIFF", "desired a-b; upstream |a-b|=7FFFFFFF");
        check_op("SUB_nontrivial",   OP_INT_SUB, 32'h1234_5678, 32'h9ABC_DEF0, 32'h7777_7788, 1'b0, 1'b0, 1'b0, "INT_SUB_ABS_DIFF", "desired a-b; upstream |a-b|=88888878");

        // --- Unsigned Integer Multiply MSB (1101 / 13) ---
        check_op("MULH_0_0",         OP_MUL_MSB, 32'h0000_0000, 32'h0000_0000, 32'h0000_0000, 1'b0, 1'b0, 1'b0, "NONE", "0*0 high");
        check_op("MULH_1_1",         OP_MUL_MSB, 32'h0000_0001, 32'h0000_0001, 32'h0000_0000, 1'b0, 1'b0, 1'b0, "NONE", "1*1 high");
        check_op("MULH_max_0",       OP_MUL_MSB, 32'hFFFF_FFFF, 32'h0000_0000, 32'h0000_0000, 1'b0, 1'b0, 1'b0, "NONE", "max*0 high");
        check_op("MULH_max_2",       OP_MUL_MSB, 32'hFFFF_FFFF, 32'h0000_0002, 32'h0000_0001, 1'b0, 1'b0, 1'b0, "NONE", "max*2 high");
        check_op("MULH_max_max",     OP_MUL_MSB, 32'hFFFF_FFFF, 32'hFFFF_FFFF, 32'hFFFF_FFFE, 1'b0, 1'b0, 1'b0, "NONE", "max*max high");
        check_op("MULH_2p16_sq",     OP_MUL_MSB, 32'h0001_0000, 32'h0001_0000, 32'h0000_0001, 1'b0, 1'b0, 1'b0, "NONE", "2^16*2^16 high");
        check_op("MULH_msb_2",       OP_MUL_MSB, 32'h8000_0000, 32'h0000_0002, 32'h0000_0001, 1'b0, 1'b0, 1'b0, "NONE", "2^31*2 high");
        check_op("MULH_nontrivial",  OP_MUL_MSB, 32'h1234_5678, 32'h9ABC_DEF0, 32'h0B00_EA4E, 1'b0, 1'b0, 1'b0, "NONE", "nontrivial high");

        // --- Unsigned Integer Multiply LSB (1110 / 14) ---
        check_op("MULL_0_0",         OP_MUL_LSB, 32'h0000_0000, 32'h0000_0000, 32'h0000_0000, 1'b0, 1'b0, 1'b0, "NONE", "0*0 low");
        check_op("MULL_1_1",         OP_MUL_LSB, 32'h0000_0001, 32'h0000_0001, 32'h0000_0001, 1'b0, 1'b0, 1'b0, "NONE", "1*1 low");
        check_op("MULL_max_0",       OP_MUL_LSB, 32'hFFFF_FFFF, 32'h0000_0000, 32'h0000_0000, 1'b0, 1'b0, 1'b0, "NONE", "max*0 low");
        check_op("MULL_max_2",       OP_MUL_LSB, 32'hFFFF_FFFF, 32'h0000_0002, 32'hFFFF_FFFE, 1'b0, 1'b0, 1'b0, "NONE", "max*2 low");
        check_op("MULL_max_max",     OP_MUL_LSB, 32'hFFFF_FFFF, 32'hFFFF_FFFF, 32'h0000_0001, 1'b0, 1'b0, 1'b0, "NONE", "max*max low");
        check_op("MULL_2p16_sq",     OP_MUL_LSB, 32'h0001_0000, 32'h0001_0000, 32'h0000_0000, 1'b0, 1'b0, 1'b0, "NONE", "2^16*2^16 low");
        check_op("MULL_msb_2",       OP_MUL_LSB, 32'h8000_0000, 32'h0000_0002, 32'h0000_0000, 1'b0, 1'b0, 1'b0, "NONE", "2^31*2 low");
        check_op("MULL_nontrivial",  OP_MUL_LSB, 32'h1234_5678, 32'h9ABC_DEF0, 32'h242D_2080, 1'b0, 1'b0, 1'b0, "NONE", "nontrivial low");

        // --- Zero / Default (1111 / 15) ---
        check_op("ZERO_nonzero_in",  OP_ZERO,    32'hDEAD_BEEF, 32'hCAFE_BABE, 32'h0000_0000, 1'b0, 1'b0, 1'b0, "NONE", "default zero output");

        $display("----------------------------------------------------------------------");
        $display("SUMMARY_ALU: total=%0d pass=%0d fail=%0d reproduced_bug_fail=%0d unexpected_fail=%0d",
                 total_tests, pass_count, fail_count, repro_bug_count, unexpected_fail_count);
        $display("----------------------------------------------------------------------");

        if (fail_count != 0)
            $fatal(1, "BASE-ALU completed with %0d failing check(s) (%0d reproduced upstream bug, %0d unexpected).",
                   fail_count, repro_bug_count, unexpected_fail_count);
        else
            $finish;
    end

endmodule
