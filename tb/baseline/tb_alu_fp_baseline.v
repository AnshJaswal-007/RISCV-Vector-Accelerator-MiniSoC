`timescale 1ns/1ps

// ============================================================================
// Phase 3A: Standalone Floating-Point Baseline Characterization Testbench
// DUT: untouched reference_upstream/verilog/rtl/ALU/ALU.v
//
// Opcodes tested:
//   4'd0 (0000) : FP Addition          (vfadd)
//   4'd1 (0001) : FP Multiplication    (vfmult)
//   4'd2 (0010) : FP Division          (vfdiv - commented out in upstream ALU.v)
//   4'd3 (0011) : FP Subtraction       (vfsub)
//   4'd9 (1001) : FP-to-Int Conversion (vcvt - proposed spec: signed 32-bit
//                                       truncation toward zero)
//
// Evaluation policy:
//   - Data outputs (ALU_Output) are compared against independently computed
//     IEEE-754 binary32 (round-to-nearest-even) references, or proposed signed
//     32-bit truncation-toward-zero for opcode 9.
//   - Upstream flags (Exception, Overflow, Underflow) are ALWAYS printed as
//     observed values, NEVER treated as violations where unspecified by the
//     paper or upstream comments.
//   - NaN checks accept any quiet/signaling IEEE-754 NaN encoding (exp=FF,
//     mant!=0), since IEEE-754 does not require a single NaN payload.
//   - Known reproduced bugs are tagged REPRODUCED_BUG=<tag>; differences where
//     the paper/code leaves exact behavior unspecified (e.g., Inf/NaN zeroed
//     while Exception=1, +/-0 sign, proposed cvt spec) are explicitly labeled.
// ============================================================================

module tb_alu_fp_baseline;

    localparam [3:0] OP_FADD = 4'd0; // 0000
    localparam [3:0] OP_FMUL = 4'd1; // 0001
    localparam [3:0] OP_FDIV = 4'd2; // 0010
    localparam [3:0] OP_FSUB = 4'd3; // 0011
    localparam [3:0] OP_FCVT = 4'd9; // 1001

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
    integer spec_diff_count;
    integer unexpected_fail_count;

    integer op_pass [0:15];
    integer op_fail [0:15];
    integer op_i;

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

    // mode: 0 = exact 32-bit match, 1 = any IEEE-754 NaN (exp==FF && mant!=0)
    // tag_kind: 0 = none (unexpected if fail), 1 = REPRODUCED_BUG, 2 = SPEC_DIFF
    task check_fp;
        input [8*26-1:0] test_name;
        input [3:0]      op;
        input [31:0]     a;
        input [31:0]     b;
        input [31:0]     exp_out;
        input            mode_nan;
        input [1:0]      tag_kind;
        input [8*28-1:0] tag;
        input [8*44-1:0] note;
        reg ok;
        begin
            // Drive stimulus away from rising clock edge
            @(negedge clk);
            a_operand = a;
            b_operand = b;
            Operation = op;

            // Sample after rising clock edge + settle
            @(posedge clk);
            #1;

            total_tests = total_tests + 1;
            if (mode_nan)
                ok = (ALU_Output[30:23] === 8'hFF) && (ALU_Output[22:0] !== 23'd0);
            else
                ok = (ALU_Output === exp_out);

            if (ok) begin
                pass_count  = pass_count + 1;
                op_pass[op] = op_pass[op] + 1;
                $display("[PASS] %0s | op=%b(%2d) a=%08h b=%08h | exp=%08h act=%08h flags(e%b o%b u%b) | %0s",
                         test_name, op, op, a, b, exp_out, ALU_Output,
                         Exception, Overflow, Underflow, note);
            end else begin
                fail_count  = fail_count + 1;
                op_fail[op] = op_fail[op] + 1;
                if (tag_kind == 2'd1) begin
                    repro_bug_count = repro_bug_count + 1;
                    $display("[FAIL] %0s | op=%b(%2d) a=%08h b=%08h | exp=%08h act=%08h flags(e%b o%b u%b) | REPRODUCED_BUG=%0s | %0s",
                             test_name, op, op, a, b, exp_out, ALU_Output,
                             Exception, Overflow, Underflow, tag, note);
                end else if (tag_kind == 2'd2) begin
                    spec_diff_count = spec_diff_count + 1;
                    $display("[FAIL] %0s | op=%b(%2d) a=%08h b=%08h | exp=%08h act=%08h flags(e%b o%b u%b) | SPEC_DIFF=%0s | %0s",
                             test_name, op, op, a, b, exp_out, ALU_Output,
                             Exception, Overflow, Underflow, tag, note);
                end else begin
                    unexpected_fail_count = unexpected_fail_count + 1;
                    $display("[FAIL] %0s | op=%b(%2d) a=%08h b=%08h | exp=%08h act=%08h flags(e%b o%b u%b) | UNEXPECTED_FAIL | %0s",
                             test_name, op, op, a, b, exp_out, ALU_Output,
                             Exception, Overflow, Underflow, note);
                end
            end
        end
    endtask

    initial begin
        $dumpfile("sim/baseline/tb_alu_fp_baseline.vcd");
        $dumpvars(0, tb_alu_fp_baseline);

        a_operand             = 32'd0;
        b_operand             = 32'd0;
        Operation             = 4'd0;
        total_tests           = 0;
        pass_count            = 0;
        fail_count            = 0;
        repro_bug_count       = 0;
        spec_diff_count       = 0;
        unexpected_fail_count = 0;

        for (op_i = 0; op_i < 16; op_i = op_i + 1) begin
            op_pass[op_i] = 0;
            op_fail[op_i] = 0;
        end

        $display("======================================================================");
        $display("PHASE 3A: Standalone Upstream FP ALU Baseline Characterization");
        $display("Opcodes: 0(FADD), 1(FMUL), 2(FDIV-disabled), 3(FSUB), 9(FCVT)");
        $display("Note: flags (e/o/u) reported for observation; data vs IEEE-754.");
        $display("======================================================================");

        // ====================================================================
        // OPCODE 0: FP Addition (vfadd)
        // ====================================================================
        check_fp("FADD_1p5_plus_2p25",    OP_FADD, 32'h3FC0_0000, 32'h4010_0000, 32'h4070_0000, 1'b0, 2'd0, "NONE",                         "required: 1.5+2.25=3.75");
        check_fp("FADD_1p5_plus_1p5",     OP_FADD, 32'h3FC0_0000, 32'h3FC0_0000, 32'h4040_0000, 1'b0, 2'd0, "NONE",                         "1.5+1.5=3.0 (carry norm)");
        check_fp("FADD_neg1p5_p_2p25",    OP_FADD, 32'hBFC0_0000, 32'h4010_0000, 32'h3F40_0000, 1'b0, 2'd0, "NONE",                         "-1.5+2.25=0.75");
        check_fp("FADD_1p5_p_neg2p25",    OP_FADD, 32'h3FC0_0000, 32'hC010_0000, 32'hBF40_0000, 1'b0, 2'd0, "NONE",                         "1.5+(-2.25)=-0.75");
        check_fp("FADD_neg1p5_p_neg2p25", OP_FADD, 32'hBFC0_0000, 32'hC010_0000, 32'hC070_0000, 1'b0, 2'd0, "NONE",                         "-1.5+(-2.25)=-3.75");
        check_fp("FADD_zero_plus_zero",   OP_FADD, 32'h0000_0000, 32'h0000_0000, 32'h0000_0000, 1'b0, 2'd0, "NONE",                         "+0.0 + +0.0 = +0.0");
        check_fp("FADD_pzero_p_nzero",    OP_FADD, 32'h0000_0000, 32'h8000_0000, 32'h0000_0000, 1'b0, 2'd2, "SIGNED_ZERO_SIGN_UNSPEC",      "+0.0 + -0.0 = +0.0 (IEEE RNE)");
        check_fp("FADD_1p0_plus_zero",    OP_FADD, 32'h3F80_0000, 32'h0000_0000, 32'h3F80_0000, 1'b0, 2'd0, "NONE",                         "1.0 + 0.0 = 1.0");
        check_fp("FADD_exact_cancel",     OP_FADD, 32'h4050_0000, 32'hC050_0000, 32'h0000_0000, 1'b0, 2'd1, "ADD_SUB_EXACT_CANCEL_NONZERO", "3.25+(-3.25)=0 (exp-24 bug)");
        check_fp("FADD_unequal_100_0p25", OP_FADD, 32'h42C8_0000, 32'h3E80_0000, 32'h42C8_8000, 1'b0, 2'd0, "NONE",                         "100.0 + 0.25 = 100.25");
        check_fp("FADD_unequal_1e8_1",    OP_FADD, 32'h4CBE_BC20, 32'h3F80_0000, 32'h4CBE_BC20, 1'b0, 2'd0, "NONE",                         "align shift >=24 drops 1.0");
        check_fp("FADD_rne_tie_even_0",   OP_FADD, 32'h3F80_0000, 32'h3380_0000, 32'h3F80_0000, 1'b0, 2'd0, "NONE",                         "1.0+2^-24=1.0 (trunc matches)");
        check_fp("FADD_rne_round_up",     OP_FADD, 32'h3F80_0000, 32'h33C0_0000, 32'h3F80_0001, 1'b0, 2'd1, "ADD_SUB_NO_ROUNDING",          "1.0+3*2^-25 rounds up in IEEE");
        check_fp("FADD_rne_tie_odd_up",   OP_FADD, 32'h3F80_0001, 32'h3380_0000, 32'h3F80_0002, 1'b0, 2'd1, "ADD_SUB_NO_ROUNDING",          "odd LSB + half ULP rounds up");
        check_fp("FADD_carry_to_1p0",     OP_FADD, 32'h3F7F_FFFF, 32'h3380_0000, 32'h3F80_0000, 1'b0, 2'd1, "ADD_SUB_NO_ROUNDING",          "0.99999994+2^-24 -> 1.0");
        check_fp("FADD_ovf_exp254_carry", OP_FADD, 32'h7F7F_FFFF, 32'h7380_0000, 32'h7F80_0000, 1'b0, 2'd1, "ADD_SUB_NO_OVERFLOW",          "exp=254 + carry -> +Inf");
        check_fp("FADD_ovf_fltmax_x2",    OP_FADD, 32'h7F7F_FFFF, 32'h7F7F_FFFF, 32'h7F80_0000, 1'b0, 2'd0, "NONE",                         "FLT_MAX+FLT_MAX=+Inf (check flags)");
        check_fp("FADD_subn_min_plus_min",OP_FADD, 32'h0000_0001, 32'h0000_0001, 32'h0000_0002, 1'b0, 2'd0, "NONE",                         "min_subn + min_subn");
        check_fp("FADD_subn_to_norm",     OP_FADD, 32'h0040_0000, 32'h0040_0000, 32'h0080_0000, 1'b0, 2'd0, "NONE",                         "subnormal sum carries to normal");
        check_fp("FADD_pinf_plus_1",      OP_FADD, 32'h7F80_0000, 32'h3F80_0000, 32'h7F80_0000, 1'b0, 2'd2, "INF_NAN_ZEROED_WITH_EXC",      "upstream sets Exc=1, out=0");
        check_fp("FADD_ninf_plus_1",      OP_FADD, 32'hFF80_0000, 32'h3F80_0000, 32'hFF80_0000, 1'b0, 2'd2, "INF_NAN_ZEROED_WITH_EXC",      "upstream sets Exc=1, out=0");
        check_fp("FADD_pinf_plus_ninf",   OP_FADD, 32'h7F80_0000, 32'hFF80_0000, 32'h7FC0_0000, 1'b1, 2'd2, "INF_NAN_ZEROED_WITH_EXC",      "IEEE NaN; upstream Exc=1, out=0");
        check_fp("FADD_qnan_plus_1",      OP_FADD, 32'h7FC0_0000, 32'h3F80_0000, 32'h7FC0_0000, 1'b1, 2'd2, "INF_NAN_ZEROED_WITH_EXC",      "IEEE NaN; upstream Exc=1, out=0");

        // ====================================================================
        // OPCODE 3: FP Subtraction (vfsub)
        // ====================================================================
        check_fp("FSUB_1p0_minus_1p0",    OP_FSUB, 32'h3F80_0000, 32'h3F80_0000, 32'h0000_0000, 1'b0, 2'd1, "ADD_SUB_EXACT_CANCEL_NONZERO", "required: 1.0-1.0=0 (exp-24 bug)");
        check_fp("FSUB_1p5_minus_1p5",    OP_FSUB, 32'h3FC0_0000, 32'h3FC0_0000, 32'h0000_0000, 1'b0, 2'd1, "ADD_SUB_EXACT_CANCEL_NONZERO", "1.5-1.5=0 (exp-24 bug)");
        check_fp("FSUB_1p5_minus_1p25",   OP_FSUB, 32'h3FC0_0000, 32'h3FA0_0000, 32'h3E80_0000, 1'b0, 2'd0, "NONE",                         "1.5-1.25=0.25 (norm shift 2)");
        check_fp("FSUB_near_cancel",      OP_FSUB, 32'h3F80_0002, 32'h3F80_0000, 32'h3480_0000, 1'b0, 2'd0, "NONE",                         "1.0000002-1.0 (norm shift 22)");
        check_fp("FSUB_small_cancel",     OP_FSUB, 32'h00D9_C7DD, 32'h00D9_C7DD, 32'h0000_0000, 1'b0, 2'd1, "ADD_SUB_EXP_UNDERFLOW_WRAP",   "2e-38-2e-38 wraps exp below 0!");
        check_fp("FSUB_small_near_canc",  OP_FSUB, 32'h00A3_55E6, 32'h0098_724E, 32'h000A_E398, 1'b0, 2'd1, "ADD_SUB_EXP_UNDERFLOW_WRAP",   "1.5e-38-1.4e-38 -> subnormal");
        check_fp("FSUB_neg3_minus_2",     OP_FSUB, 32'hC040_0000, 32'h4000_0000, 32'hC0A0_0000, 1'b0, 2'd0, "NONE",                         "-3.0-2.0=-5.0");
        check_fp("FSUB_2_minus_neg3",     OP_FSUB, 32'h4000_0000, 32'hC040_0000, 32'h40A0_0000, 1'b0, 2'd0, "NONE",                         "2.0-(-3.0)=5.0");
        check_fp("FSUB_1p0_minus_2m24",   OP_FSUB, 32'h3F80_0000, 32'h3380_0000, 32'h3F7F_FFFF, 1'b0, 2'd1, "ADD_SUB_NO_ROUNDING",          "1.0-2^-24 alignment loss");
        check_fp("FSUB_pzero_m_pzero",    OP_FSUB, 32'h0000_0000, 32'h0000_0000, 32'h0000_0000, 1'b0, 2'd0, "NONE",                         "+0.0 - +0.0 = +0.0");
        check_fp("FSUB_pinf_minus_pinf",  OP_FSUB, 32'h7F80_0000, 32'h7F80_0000, 32'h7FC0_0000, 1'b1, 2'd2, "INF_NAN_ZEROED_WITH_EXC",      "IEEE NaN; upstream Exc=1, out=0");
        check_fp("FSUB_qnan_minus_1",     OP_FSUB, 32'h7FC0_0000, 32'h3F80_0000, 32'h7FC0_0000, 1'b1, 2'd2, "INF_NAN_ZEROED_WITH_EXC",      "IEEE NaN; upstream Exc=1, out=0");

        // ====================================================================
        // OPCODE 1: FP Multiplication (vfmult)
        // ====================================================================
        check_fp("FMUL_1p0_x_1p0",        OP_FMUL, 32'h3F80_0000, 32'h3F80_0000, 32'h3F80_0000, 1'b0, 2'd1, "MUL_POWER_OF_TWO_ZERO",        "required: 1.0*1.0=1.0 (zero bug)");
        check_fp("FMUL_2p0_x_2p0",        OP_FMUL, 32'h4000_0000, 32'h4000_0000, 32'h4080_0000, 1'b0, 2'd1, "MUL_POWER_OF_TWO_ZERO",        "required: 2.0*2.0=4.0 (zero bug)");
        check_fp("FMUL_4p0_x_0p5",        OP_FMUL, 32'h4080_0000, 32'h3F00_0000, 32'h4000_0000, 1'b0, 2'd1, "MUL_POWER_OF_TWO_ZERO",        "4.0*0.5=2.0 (zero bug)");
        check_fp("FMUL_8p0_x_16p0",       OP_FMUL, 32'h4100_0000, 32'h4180_0000, 32'h4300_0000, 1'b0, 2'd1, "MUL_POWER_OF_TWO_ZERO",        "8.0*16.0=128.0 (zero bug)");
        check_fp("FMUL_1p5_x_2p5",        OP_FMUL, 32'h3FC0_0000, 32'h4020_0000, 32'h4070_0000, 1'b0, 2'd0, "NONE",                         "1.5*2.5=3.75 (non-pow2)");
        check_fp("FMUL_neg2_x_3",         OP_FMUL, 32'hC000_0000, 32'h4040_0000, 32'hC0C0_0000, 1'b0, 2'd0, "NONE",                         "-2.0*3.0=-6.0");
        check_fp("FMUL_neg2_x_neg3",      OP_FMUL, 32'hC000_0000, 32'hC040_0000, 32'h40C0_0000, 1'b0, 2'd0, "NONE",                         "-2.0*-3.0=6.0");
        check_fp("FMUL_zero_x_5",         OP_FMUL, 32'h0000_0000, 32'h40A0_0000, 32'h0000_0000, 1'b0, 2'd0, "NONE",                         "+0.0 * 5.0 = +0.0");
        check_fp("FMUL_nzero_x_5",        OP_FMUL, 32'h8000_0000, 32'h40A0_0000, 32'h8000_0000, 1'b0, 2'd0, "NONE",                         "-0.0 * 5.0 = -0.0");
        check_fp("FMUL_round_basic",      OP_FMUL, 32'h3F80_0001, 32'h3F80_0001, 32'h3F80_0002, 1'b0, 2'd0, "NONE",                         "small mantissa product");
        check_fp("FMUL_round_tie_even",   OP_FMUL, 32'h3F80_0001, 32'h3FC0_0000, 32'h3FC0_0002, 1'b0, 2'd1, "MUL_TIE_ROUNDING_ERROR",       "g=1,st=0 odd LSB tie-to-even");
        check_fp("FMUL_round_carry_exp",  OP_FMUL, 32'h3FFF_FFFE, 32'h3F80_0001, 32'h4000_0000, 1'b0, 2'd1, "MUL_MANT_ROUND_CARRY_BUG",     "mant 7FFFFF+1 wraps & triggers zero");
        check_fp("FMUL_ovf_pow2_2p200",   OP_FMUL, 32'h7180_0000, 32'h7180_0000, 32'h7F80_0000, 1'b0, 2'd1, "MUL_POWER_OF_TWO_ZERO",        "2^100*2^100=+Inf (zero bug masks ovf)");
        check_fp("FMUL_ovf_1p5e20_sq",    OP_FMUL, 32'h6102_1AB1, 32'h6102_1AB1, 32'h7F80_0000, 1'b0, 2'd0, "NONE",                         "overflow to +Inf (check Ovf=1)");
        check_fp("FMUL_ovf_exp255_edge",  OP_FMUL, 32'h7F00_0000, 32'h4040_0000, 32'h7F80_0000, 1'b0, 2'd0, "NONE",                         "exp=255 non-pow2 (observe Ovf flag)");
        check_fp("FMUL_unf_1p5em25_sq",   OP_FMUL, 32'h1639_B0E6, 32'h1639_B0E6, 32'h0000_0000, 1'b0, 2'd0, "NONE",                         "underflow to +0.0 (check Unf=1)");
        check_fp("FMUL_unf_pow2_2m200",   OP_FMUL, 32'h0D80_0000, 32'h0D80_0000, 32'h0000_0000, 1'b0, 2'd0, "NONE",                         "2^-100*2^-100=0 (observe Unf=0 mask)");
        check_fp("FMUL_subn_min_x_2",     OP_FMUL, 32'h0000_0001, 32'h4000_0000, 32'h0000_0002, 1'b0, 2'd1, "MUL_SUBNORMAL_BUG",            "min_subn * 2.0");
        check_fp("FMUL_subn_min_x_1",     OP_FMUL, 32'h0000_0001, 32'h3F80_0000, 32'h0000_0001, 1'b0, 2'd1, "MUL_SUBNORMAL_BUG",            "min_subn * 1.0");
        check_fp("FMUL_1em38_x_0p5",      OP_FMUL, 32'h006C_E3EE, 32'h3F00_0000, 32'h0036_71F7, 1'b0, 2'd1, "MUL_SUBNORMAL_BUG",            "subnormal * 0.5 -> subnormal");
        check_fp("FMUL_pinf_x_2",         OP_FMUL, 32'h7F80_0000, 32'h4000_0000, 32'h7F80_0000, 1'b0, 2'd2, "INF_NAN_ZEROED_WITH_EXC",      "upstream sets Exc=1, out=0");
        check_fp("FMUL_pinf_x_0",         OP_FMUL, 32'h7F80_0000, 32'h0000_0000, 32'h7FC0_0000, 1'b1, 2'd2, "INF_NAN_ZEROED_WITH_EXC",      "IEEE NaN; upstream Exc=1, out=0");
        check_fp("FMUL_qnan_x_1",         OP_FMUL, 32'h7FC0_0000, 32'h3F80_0000, 32'h7FC0_0000, 1'b1, 2'd2, "INF_NAN_ZEROED_WITH_EXC",      "IEEE NaN; upstream Exc=1, out=0");

        // ====================================================================
        // OPCODE 2: FP Division (vfdiv - commented out in upstream ALU.v)
        // ====================================================================
        check_fp("FDIV_6p0_div_2p0",      OP_FDIV, 32'h40C0_0000, 32'h4000_0000, 32'h4040_0000, 1'b0, 2'd1, "DIV_DISABLED_RETURNS_ZERO",    "required: 6.0/2.0=3.0 (commented out)");
        check_fp("FDIV_neg6_div_2",       OP_FDIV, 32'hC0C0_0000, 32'h4000_0000, 32'hC040_0000, 1'b0, 2'd1, "DIV_DISABLED_RETURNS_ZERO",    "-6.0/2.0=-3.0 (commented out)");
        check_fp("FDIV_1_div_3",          OP_FDIV, 32'h3F80_0000, 32'h4040_0000, 32'h3EAA_AAAB, 1'b0, 2'd1, "DIV_DISABLED_RETURNS_ZERO",    "1.0/3.0 (commented out)");
        check_fp("FDIV_0_div_2",          OP_FDIV, 32'h0000_0000, 32'h4000_0000, 32'h0000_0000, 1'b0, 2'd0, "NONE",                         "0/2=0 (coincidental match)");
        check_fp("FDIV_1_div_0",          OP_FDIV, 32'h3F80_0000, 32'h0000_0000, 32'h7F80_0000, 1'b0, 2'd1, "DIV_DISABLED_RETURNS_ZERO",    "1.0/0.0=+Inf (commented out)");
        check_fp("FDIV_0_div_0",          OP_FDIV, 32'h0000_0000, 32'h0000_0000, 32'h7FC0_0000, 1'b1, 2'd1, "DIV_DISABLED_RETURNS_ZERO",    "0.0/0.0=NaN (commented out)");

        // ====================================================================
        // OPCODE 9: FP-to-Integer (vcvt)
        // Proposed spec: signed 32-bit two's-complement, truncation toward zero.
        // ====================================================================
        check_fp("FCVT_3p5",              OP_FCVT, 32'h4060_0000, 32'd0, 32'h0000_0003, 1'b0, 2'd1, "CVT_BROKEN_FORMAT_AND_SHIFT",  "required: 3.5 -> 3 (proposed spec)");
        check_fp("FCVT_neg3p5",           OP_FCVT, 32'hC060_0000, 32'd0, 32'hFFFF_FFFD, 1'b0, 2'd1, "CVT_BROKEN_FORMAT_AND_SHIFT",  "required: -3.5 -> -3 (proposed spec)");
        check_fp("FCVT_1p0",              OP_FCVT, 32'h3F80_0000, 32'd0, 32'h0000_0001, 1'b0, 2'd1, "CVT_BROKEN_FORMAT_AND_SHIFT",  "1.0 -> 1");
        check_fp("FCVT_neg1p0",           OP_FCVT, 32'hBF80_0000, 32'd0, 32'hFFFF_FFFF, 1'b0, 2'd1, "CVT_BROKEN_FORMAT_AND_SHIFT",  "-1.0 -> -1");
        check_fp("FCVT_pzero",            OP_FCVT, 32'h0000_0000, 32'd0, 32'h0000_0000, 1'b0, 2'd0, "NONE",                         "+0.0 -> 0 (coincidental)");
        check_fp("FCVT_nzero",            OP_FCVT, 32'h8000_0000, 32'd0, 32'h0000_0000, 1'b0, 2'd1, "CVT_BROKEN_FORMAT_AND_SHIFT",  "-0.0 -> 0 (keeps sign bit!)");
        check_fp("FCVT_0p5",              OP_FCVT, 32'h3F00_0000, 32'd0, 32'h0000_0000, 1'b0, 2'd1, "CVT_BROKEN_FORMAT_AND_SHIFT",  "0.5 -> 0 (keeps exp=126!)");
        check_fp("FCVT_neg0p5",           OP_FCVT, 32'hBF00_0000, 32'd0, 32'h0000_0000, 1'b0, 2'd1, "CVT_BROKEN_FORMAT_AND_SHIFT",  "-0.5 -> 0");
        check_fp("FCVT_0p9",              OP_FCVT, 32'h3F66_6666, 32'd0, 32'h0000_0000, 1'b0, 2'd1, "CVT_BROKEN_FORMAT_AND_SHIFT",  "0.9 -> 0 (trunc toward 0)");
        check_fp("FCVT_neg0p9",           OP_FCVT, 32'hBF66_6666, 32'd0, 32'h0000_0000, 1'b0, 2'd1, "CVT_BROKEN_FORMAT_AND_SHIFT",  "-0.9 -> 0 (trunc toward 0)");
        check_fp("FCVT_8388609",          OP_FCVT, 32'h4B00_0001, 32'd0, 32'h0080_0001, 1'b0, 2'd1, "CVT_BROKEN_FORMAT_AND_SHIFT",  "exp=150 exact int");
        check_fp("FCVT_near_intmax",      OP_FCVT, 32'h4EFF_FFFF, 32'd0, 32'h7FFF_FF80, 1'b0, 2'd1, "CVT_BROKEN_FORMAT_AND_SHIFT",  "2147483520.0");
        check_fp("FCVT_subn_min",         OP_FCVT, 32'h0000_0001, 32'd0, 32'h0000_0000, 1'b0, 2'd0, "NONE",                         "subnormal -> 0 (coincidental)");
        check_fp("FCVT_pinf_sat",         OP_FCVT, 32'h7F80_0000, 32'd0, 32'h7FFF_FFFF, 1'b0, 2'd2, "CVT_SPECIAL_UNSPEC",           "proposed sat INT32_MAX");
        check_fp("FCVT_ninf_sat",         OP_FCVT, 32'hFF80_0000, 32'd0, 32'h8000_0000, 1'b0, 2'd2, "CVT_SPECIAL_UNSPEC",           "proposed sat INT32_MIN");
        check_fp("FCVT_qnan",             OP_FCVT, 32'h7FC0_0000, 32'd0, 32'h0000_0000, 1'b0, 2'd2, "CVT_SPECIAL_UNSPEC",           "proposed qNaN -> 0");

        $display("----------------------------------------------------------------------");
        $display("PER-OPCODE SUMMARY (pass/fail):");
        $display("  op=0000( 0) FADD : pass=%0d fail=%0d", op_pass[0], op_fail[0]);
        $display("  op=0001( 1) FMUL : pass=%0d fail=%0d", op_pass[1], op_fail[1]);
        $display("  op=0010( 2) FDIV : pass=%0d fail=%0d", op_pass[2], op_fail[2]);
        $display("  op=0011( 3) FSUB : pass=%0d fail=%0d", op_pass[3], op_fail[3]);
        $display("  op=1001( 9) FCVT : pass=%0d fail=%0d", op_pass[9], op_fail[9]);
        $display("----------------------------------------------------------------------");
        $display("SUMMARY_FP_BASE: total=%0d pass=%0d fail=%0d reproduced_bug_fail=%0d spec_diff_fail=%0d unexpected_fail=%0d",
                 total_tests, pass_count, fail_count, repro_bug_count, spec_diff_count, unexpected_fail_count);
        $display("----------------------------------------------------------------------");

        if (fail_count != 0)
            $fatal(1, "Phase 3A FP baseline completed with %0d failing check(s) (%0d reproduced bug, %0d spec diff, %0d unexpected).",
                   fail_count, repro_bug_count, spec_diff_count, unexpected_fail_count);
        else
            $finish;
    end

endmodule
