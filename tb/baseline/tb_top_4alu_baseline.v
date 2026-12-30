`timescale 1ns/1ps

// Baseline 4-lane Top_Module_4_ALU verification testbench.
// Compiles against untouched reference_upstream/verilog/rtl/Top_Module_4_ALU.v
// and reference_upstream/verilog/rtl/ALU/ALU.v.
//
// Tests:
//   1. Asynchronous reset (active-high, no clock edge required; dominance over iCE)
//   2. Loading A (i_operand_sel=1) and B (i_operand_sel=0) with iCE=1
//   3. All 4 lanes simultaneously using distinct operand values & per-lane flags
//   4. Lane independence (single-lane update & boundary carry/shift isolation)
//   5. Clock-enable (iCE=0) hold behaviour & suspected B-register corruption bug
//   6. Recovery after re-asserting iCE=1
//
// Stimulus is applied at negedge clk; checks execute after posedge clk + #1
// (except async reset check, which deliberately has NO rising clock edge).

module tb_top_4alu_baseline;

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

    // Distinct 4-lane vectors: {Lane3, Lane2, Lane1, Lane0}
    localparam [127:0] VEC_A = {32'h8000_0000, 32'h1234_5678, 32'h0000_000A, 32'hFFFF_FFFF};
    localparam [127:0] VEC_B = {32'h0000_0001, 32'h0000_000F, 32'h0000_0019, 32'h0000_0001};
    localparam [127:0] VEC_POISON_1 = 128'hDEAD_BEEF_CAFE_BABE_1111_2222_3333_4444;
    localparam [127:0] VEC_POISON_2 = 128'h0F0F_F0F0_A5A5_5A5A_7654_3210_89AB_CDEF;

    localparam [127:0] VEC_A_MOD_L2 = {32'h8000_0000, 32'hFFFF_FFFE, 32'h0000_000A, 32'hFFFF_FFFF};
    localparam [127:0] VEC_B_MOD_L1 = {32'h0000_0001, 32'h0000_000F, 32'h0000_0003, 32'h0000_0001};

    localparam [127:0] VEC_BND = {32'h8000_0001, 32'h8000_0001, 32'h8000_0001, 32'h8000_0001};
    localparam [127:0] VEC_ONE = {32'h0000_0001, 32'h0000_0001, 32'h0000_0001, 32'h0000_0001};

    reg  [127:0] operand;
    reg  [3:0]   Operation;
    wire [127:0] ALU_Output;
    wire [3:0]   Exception;
    wire [3:0]   Overflow;
    wire [3:0]   Underflow;
    reg          clk;
    reg          i_rst;
    reg          i_operand_sel;
    reg          iCE;

    integer total_tests;
    integer pass_count;
    integer fail_count;
    integer repro_bug_count;
    integer unexpected_fail_count;

    // Instantiate untouched upstream 4-ALU top module
    Top_Module_4_ALU dut (
        .operand       (operand),
        .Operation     (Operation),
        .ALU_Output    (ALU_Output),
        .Exception     (Exception),
        .Overflow      (Overflow),
        .Underflow     (Underflow),
        .clk           (clk),
        .i_rst         (i_rst),
        .i_operand_sel (i_operand_sel),
        .iCE           (iCE)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task report_vec;
        input [8*30-1:0]  test_name;
        input [3:0]       op;
        input [127:0]     exp_out;
        input [3:0]       exp_exc;
        input [3:0]       exp_ovf;
        input [3:0]       exp_unf;
        input [127:0]     exp_reg_a;
        input [127:0]     exp_reg_b;
        input [8*26-1:0]  bug_tag;
        input [8*44-1:0]  note;
        reg ok;
        begin
            total_tests = total_tests + 1;
            ok = (ALU_Output      === exp_out)   &&
                 (Exception       === exp_exc)   &&
                 (Overflow        === exp_ovf)   &&
                 (Underflow       === exp_unf)   &&
                 (dut.a_operand_Q === exp_reg_a) &&
                 (dut.b_operand_Q === exp_reg_b);

            if (ok) begin
                pass_count = pass_count + 1;
                $display("[PASS] %0s | op=%b(%2d) | ovf exp=%b act=%b | out=%032h | %0s",
                         test_name, op, op, exp_ovf, Overflow, ALU_Output, note);
            end else begin
                fail_count = fail_count + 1;
                if (bug_tag != "NONE") begin
                    repro_bug_count = repro_bug_count + 1;
                    $display("[FAIL] %0s | op=%b(%2d) | REPRODUCED_BUG=%0s | %0s",
                             test_name, op, op, bug_tag, note);
                end else begin
                    unexpected_fail_count = unexpected_fail_count + 1;
                    $display("[FAIL] %0s | op=%b(%2d) | UNEXPECTED_FAIL | %0s",
                             test_name, op, op, note);
                end
                $display("       REG_A exp=%032h act=%032h", exp_reg_a, dut.a_operand_Q);
                $display("       REG_B exp=%032h act=%032h", exp_reg_b, dut.b_operand_Q);
                $display("       OUT   exp=%032h act=%032h", exp_out, ALU_Output);
                $display("       FLAGS exp(e=%b o=%b u=%b) act(e=%b o=%b u=%b)",
                         exp_exc, exp_ovf, exp_unf, Exception, Overflow, Underflow);
            end
        end
    endtask

    task load_operand;
        input         sel; // 1 = A, 0 = B
        input [127:0] val;
        input [3:0]   op;
        begin
            @(negedge clk);
            i_rst         = 1'b0;
            iCE           = 1'b1;
            i_operand_sel = sel;
            operand       = val;
            Operation     = op;
            @(posedge clk);
            #1;
        end
    endtask

    task step_hold;
        input         sel;
        input [127:0] poison;
        input [3:0]   op;
        begin
            @(negedge clk);
            i_rst         = 1'b0;
            iCE           = 1'b0;
            i_operand_sel = sel;
            operand       = poison;
            Operation     = op;
            @(posedge clk);
            #1;
        end
    endtask

    task check_op_current;
        input [8*30-1:0]  test_name;
        input [3:0]       op;
        input [127:0]     exp_out;
        input [3:0]       exp_exc;
        input [3:0]       exp_ovf;
        input [3:0]       exp_unf;
        input [127:0]     exp_reg_a;
        input [127:0]     exp_reg_b;
        input [8*26-1:0]  bug_tag;
        input [8*44-1:0]  note;
        begin
            @(negedge clk);
            Operation = op;
            #1;
            report_vec(test_name, op, exp_out, exp_exc, exp_ovf, exp_unf,
                       exp_reg_a, exp_reg_b, bug_tag, note);
        end
    endtask

    initial begin
        $dumpfile("sim/baseline/tb_top_4alu_baseline.vcd");
        $dumpvars(0, tb_top_4alu_baseline);

        operand               = 128'd0;
        Operation             = OP_OR;
        i_rst                 = 1'b0;
        i_operand_sel         = 1'b0;
        iCE                   = 1'b0;
        total_tests           = 0;
        pass_count            = 0;
        fail_count            = 0;
        repro_bug_count       = 0;
        unexpected_fail_count = 0;

        $display("======================================================================");
        $display("BASE-TOP: Top_Module_4_ALU Baseline Verification");
        $display("Desired semantics tested; upstream bugs are explicitly reported FAIL.");
        $display("======================================================================");

        // --- 1. Reset tests ---
        // Initial reset pulse so registers start known before loading non-zero values
        @(negedge clk);
        i_rst = 1'b1;
        #2;
        report_vec("RST_initial_async", OP_OR, 128'd0, 4'b0000, 4'b0000, 4'b0000,
                   128'd0, 128'd0, "NONE", "async reset clears A and B (no clk edge)");

        @(negedge clk);
        i_rst = 1'b0;

        // Pre-load distinct non-zero A and B, then verify async reset clears them with NO posedge clk
        load_operand(1'b1, VEC_A, OP_OR);
        load_operand(1'b0, VEC_B, OP_OR);

        @(negedge clk);
        i_rst = 1'b1;
        #2; // Deliberately check BEFORE any rising clock edge
        report_vec("RST_async_clears_nonzero", OP_OR, 128'd0, 4'b0000, 4'b0000, 4'b0000,
                   128'd0, 128'd0, "NONE", "async reset clears loaded A,B without clk");

        // Verify reset dominates when iCE=1 and clock rises
        @(negedge clk);
        i_rst         = 1'b1;
        iCE           = 1'b1;
        i_operand_sel = 1'b1;
        operand       = {4{32'hFFFF_FFFF}};
        Operation     = OP_OR;
        @(posedge clk);
        #1;
        report_vec("RST_dominates_iCE_clk", OP_OR, 128'd0, 4'b0000, 4'b0000, 4'b0000,
                   128'd0, 128'd0, "NONE", "i_rst overrides iCE=1 on posedge clk");

        // Release reset with iCE=0 (registers should remain 0; note A=0 so A->B bug masked here)
        @(negedge clk);
        i_rst = 1'b0;
        iCE   = 1'b0;
        operand = VEC_POISON_1;
        @(posedge clk);
        #1;
        report_vec("RST_release_hold_zero", OP_OR, 128'd0, 4'b0000, 4'b0000, 4'b0000,
                   128'd0, 128'd0, "NONE", "remains 0 after reset release (iCE=0)");

        // --- 2. Load A and B with distinct values ---
        load_operand(1'b1, VEC_A, OP_OR);
        report_vec("LOAD_A_only", OP_OR, VEC_A, 4'b0000, 4'b0000, 4'b0000,
                   VEC_A, 128'd0, "NONE", "i_operand_sel=1 loads A, keeps B=0");

        // Edge case: iCE=0 right after loading A (before B was ever loaded)
        step_hold(1'b0, VEC_POISON_1, OP_XOR);
        report_vec("ICE0_after_load_A_only", OP_XOR, VEC_A, 4'b0000, 4'b0000, 4'b0000,
                   VEC_A, 128'd0, "ICE0_OVERWRITES_B_WITH_A", "desired B=0; upstream sets B=A -> XOR=0");

        // Reset again for clean load of A then B
        @(negedge clk);
        i_rst = 1'b1;
        #2;
        @(negedge clk);
        i_rst = 1'b0;

        load_operand(1'b1, VEC_A, OP_OR);
        load_operand(1'b0, VEC_B, OP_OR);
        report_vec("LOAD_A_and_B_OR", OP_OR, VEC_A | VEC_B, 4'b0000, 4'b0000, 4'b0000,
                   VEC_A, VEC_B, "NONE", "all 4 lanes distinct OR");

        // --- 3. Multi-lane verification across integer ops (no extra clk edge yet) ---
        check_op_current("LANES_AND", OP_AND,
                         VEC_A & VEC_B, 4'b0000, 4'b0000, 4'b0000,
                         VEC_A, VEC_B, "NONE", "4 distinct lanes AND");

        check_op_current("LANES_XOR", OP_XOR,
                         VEC_A ^ VEC_B, 4'b0000, 4'b0000, 4'b0000,
                         VEC_A, VEC_B, "NONE", "4 distinct lanes XOR");

        check_op_current("LANES_NOT", OP_NOT,
                         ~VEC_A, 4'b0000, 4'b0000, 4'b0000,
                         VEC_A, VEC_B, "NONE", "4 distinct lanes NOT (ignores B)");

        check_op_current("LANES_INT_ADD_per_lane_ovf", OP_INT_ADD,
                         {32'h8000_0001, 32'h1234_5687, 32'h0000_0023, 32'h0000_0000},
                         4'b0000, 4'b0001, 4'b0000,
                         VEC_A, VEC_B, "NONE", "only lane 0 carries out (ovf=0001)");

        check_op_current("LANES_INT_SUB_lane1_lt", OP_INT_SUB,
                         {32'h7FFF_FFFF, 32'h1234_5669, 32'hFFFF_FFF1, 32'hFFFF_FFFE},
                         4'b0000, 4'b0000, 4'b0000,
                         VEC_A, VEC_B, "INT_SUB_ABS_DIFF", "lane1 a<b: desired FFFFFFF1; act 0000000F");

        check_op_current("LANES_MUL_MSB", OP_MUL_MSB,
                         {32'h0000_0000, 32'h0000_0001, 32'h0000_0000, 32'h0000_0000},
                         4'b0000, 4'b0000, 4'b0000,
                         VEC_A, VEC_B, "NONE", "lane2 upper word == 1, others 0");

        check_op_current("LANES_MUL_LSB", OP_MUL_LSB,
                         {32'h8000_0000, 32'h1111_1108, 32'h0000_00FA, 32'hFFFF_FFFF},
                         4'b0000, 4'b0000, 4'b0000,
                         VEC_A, VEC_B, "NONE", "4 distinct lanes mul LSB");

        check_op_current("LANES_ZERO", OP_ZERO,
                         128'd0, 4'b0000, 4'b0000, 4'b0000,
                         VEC_A, VEC_B, "NONE", "default opcode outputs 0");

        // --- 4. Lane independence tests ---
        // Change ONLY Lane 2 of A; Lanes 0, 1, 3 outputs and flags must not be affected
        load_operand(1'b1, VEC_A_MOD_L2, OP_INT_ADD);
        report_vec("IND_update_A_lane2_ADD", OP_INT_ADD,
                   {32'h8000_0001, 32'h0000_000D, 32'h0000_0023, 32'h0000_0000},
                   4'b0000, 4'b0101, 4'b0000,
                   VEC_A_MOD_L2, VEC_B, "NONE", "lane2 carry no leak to lane3 (ovf=0101)");

        // Change ONLY Lane 1 of B; Lanes 0, 2, 3 outputs and flags must not be affected
        load_operand(1'b0, VEC_B_MOD_L1, OP_INT_ADD);
        report_vec("IND_update_B_lane1_ADD", OP_INT_ADD,
                   {32'h8000_0001, 32'h0000_000D, 32'h0000_000D, 32'h0000_0000},
                   4'b0000, 4'b0101, 4'b0000,
                   VEC_A_MOD_L2, VEC_B_MOD_L1, "NONE", "only lane1 changed; lanes 0,2,3 intact");

        // Boundary shift isolation (b=1 so fixed-shift-by-1 matches desired a<<1 / a>>1)
        load_operand(1'b1, VEC_BND, OP_LSHIFT);
        load_operand(1'b0, VEC_ONE, OP_LSHIFT);
        report_vec("IND_LSH_boundary_iso", OP_LSHIFT,
                   {4{32'h0000_0002}}, 4'b0000, 4'b0000, 4'b0000,
                   VEC_BND, VEC_ONE, "NONE", "MSB does not leak across lane boundary");

        check_op_current("IND_RSH_boundary_iso", OP_RSHIFT,
                         {4{32'h4000_0000}}, 4'b0000, 4'b0000, 4'b0000,
                         VEC_BND, VEC_ONE, "NONE", "LSB does not leak across lane boundary");

        // --- 5. Clock-enable (iCE=0) hold & B-register corruption reproduction ---
        load_operand(1'b1, VEC_A, OP_XOR);
        load_operand(1'b0, VEC_B, OP_XOR);
        report_vec("ICE_prehold_check_XOR", OP_XOR,
                   VEC_A ^ VEC_B, 4'b0000, 4'b0000, 4'b0000,
                   VEC_A, VEC_B, "NONE", "valid A,B before iCE goes low");

        // Change op & operand with iCE=0, BEFORE posedge clk (combinational check)
        @(negedge clk);
        iCE           = 1'b0;
        i_operand_sel = 1'b1;
        operand       = VEC_POISON_1;
        Operation     = OP_XOR;
        #1;
        report_vec("ICE0_before_clk_edge", OP_XOR,
                   VEC_A ^ VEC_B, 4'b0000, 4'b0000, 4'b0000,
                   VEC_A, VEC_B, "NONE", "before posedge clk, A & B still intact");

        // 1st posedge clk with iCE=0, sel=1 -> BUG: b_operand_Q <= a_operand_Q!
        @(posedge clk);
        #1;
        report_vec("ICE0_clk1_sel1_XOR", OP_XOR,
                   VEC_A ^ VEC_B, 4'b0000, 4'b0000, 4'b0000,
                   VEC_A, VEC_B, "ICE0_OVERWRITES_B_WITH_A", "B corrupted to A -> A^A == 0!");

        // Same corrupted state observed via INT_ADD: lane 3 spontaneously overflows!
        check_op_current("ICE0_clk1_ADD_spurious_ovf", OP_INT_ADD,
                         {32'h8000_0001, 32'h1234_5687, 32'h0000_0023, 32'h0000_0000},
                         4'b0000, 4'b0001, 4'b0000,
                         VEC_A, VEC_B, "ICE0_OVERWRITES_B_WITH_A", "B=A -> 2*A, lane3 spurious ovf (1001)");

        // 2nd posedge clk with iCE=0, sel=0, new poison operand -> poison ignored, B stays = A
        step_hold(1'b0, VEC_POISON_2, OP_XOR);
        report_vec("ICE0_clk2_sel0_poison", OP_XOR,
                   VEC_A ^ VEC_B, 4'b0000, 4'b0000, 4'b0000,
                   VEC_A, VEC_B, "ICE0_OVERWRITES_B_WITH_A", "poison ignored; B remains corrupted to A");

        // --- 6. Recovery after re-enabling iCE=1 to reload B ---
        load_operand(1'b0, VEC_B, OP_XOR);
        report_vec("ICE1_recover_reload_B_XOR", OP_XOR,
                   VEC_A ^ VEC_B, 4'b0000, 4'b0000, 4'b0000,
                   VEC_A, VEC_B, "NONE", "re-asserting iCE=1 restores B cleanly");

        check_op_current("ICE1_recover_INT_ADD", OP_INT_ADD,
                         {32'h8000_0001, 32'h1234_5687, 32'h0000_0023, 32'h0000_0000},
                         4'b0000, 4'b0001, 4'b0000,
                         VEC_A, VEC_B, "NONE", "lane3 spurious overflow cleared after reload");

        $display("----------------------------------------------------------------------");
        $display("SUMMARY_TOP: total=%0d pass=%0d fail=%0d reproduced_bug_fail=%0d unexpected_fail=%0d",
                 total_tests, pass_count, fail_count, repro_bug_count, unexpected_fail_count);
        $display("----------------------------------------------------------------------");

        if (fail_count != 0)
            $fatal(1, "BASE-TOP completed with %0d failing check(s) (%0d reproduced upstream bug, %0d unexpected).",
                   fail_count, repro_bug_count, unexpected_fail_count);
        else
            $finish;
    end

endmodule
