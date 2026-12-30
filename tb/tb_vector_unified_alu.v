`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Testbench: tb_vector_unified_alu
// Verifies rtl/vector_unified_alu.v (Phase 3F.2 4-lane 128-bit unified
// integer + FP32 SIMD vector accelerator) against independently generated
// exact-arithmetic vectors in tb/vector_unified_alu_vectors.hex.
//
// Stimulus is driven at negedge clk; checks execute after posedge clk + #1
// (except async-reset steps with no_clk==1, which deliberately verify
// immediate register clearing and combinational output with NO clock edge).
// ============================================================================

module tb_vector_unified_alu;

    reg          clk;
    reg          i_rst;
    reg          iCE;
    reg          i_operand_sel;
    reg  [127:0] operand;
    reg  [3:0]   Operation;
    wire [127:0] ALU_Output;
    wire [3:0]   Exception;
    wire [3:0]   Overflow;
    wire [3:0]   Underflow;

    integer fd;
    integer rc;
    integer cat;
    integer rst_i, ce_i, sel_i, op_i, no_clk_i;
    reg [127:0] opd_v;
    reg [127:0] exp_a;
    reg [127:0] exp_b;
    reg [127:0] exp_out;
    reg [3:0]   exp_exc;
    reg [3:0]   exp_ovf;
    reg [3:0]   exp_unf;

    integer total_tests;
    integer pass_count;
    integer fail_count;
    integer dir_pass, dir_fail;
    integer reg_pass, reg_fail;
    integer rand_pass, rand_fail;
    integer xz_fail_count;

    integer op_pass [0:15];
    integer op_fail [0:15];
    integer exc_lane_hits [0:3];
    integer ovf_lane_hits [0:3];
    integer unf_lane_hits [0:3];

    integer idx;
    reg has_xz;
    reg ok;

    vector_unified_alu dut (
        .clk           (clk),
        .i_rst         (i_rst),
        .iCE           (iCE),
        .i_operand_sel (i_operand_sel),
        .operand       (operand),
        .Operation     (Operation),
        .ALU_Output    (ALU_Output),
        .Exception     (Exception),
        .Overflow      (Overflow),
        .Underflow     (Underflow)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    initial begin
        $dumpfile("sim/vector_unified_alu/tb_vector_unified_alu.vcd");
        $dumpvars(0, tb_vector_unified_alu);

        i_rst         = 1'b0;
        iCE           = 1'b0;
        i_operand_sel = 1'b0;
        operand       = 128'd0;
        Operation     = 4'd0;

        total_tests   = 0;
        pass_count    = 0;
        fail_count    = 0;
        dir_pass      = 0; dir_fail  = 0;
        reg_pass      = 0; reg_fail  = 0;
        rand_pass     = 0; rand_fail = 0;
        xz_fail_count = 0;

        for (idx = 0; idx < 16; idx = idx + 1) begin
            op_pass[idx] = 0;
            op_fail[idx] = 0;
        end
        for (idx = 0; idx < 4; idx = idx + 1) begin
            exc_lane_hits[idx] = 0;
            ovf_lane_hits[idx] = 0;
            unf_lane_hits[idx] = 0;
        end

        $display("======================================================================");
        $display("PHASE 3F.2: 4-Lane 128-bit vector_unified_alu Verification");
        $display("Reference: Independent Python exact-rational + integer golden model");
        $display("======================================================================");

        fd = $fopen("tb/vector_unified_alu_vectors.hex", "r");
        if (fd == 0) begin
            $fatal(1, "Could not open tb/vector_unified_alu_vectors.hex (run gen_vector_unified_alu_vectors.py first).");
        end

        while (!$feof(fd)) begin
            rc = $fscanf(fd, "%x %x %x %x %x %x %x %x %x %x %x %x %x\n",
                         cat, rst_i, ce_i, sel_i, op_i, no_clk_i,
                         opd_v, exp_a, exp_b, exp_out, exp_exc, exp_ovf, exp_unf);
            if (rc == 13) begin
                // Apply stimulus away from posedge clk
                @(negedge clk);
                i_rst         = rst_i[0];
                iCE           = ce_i[0];
                i_operand_sel = sel_i[0];
                Operation     = op_i[3:0];
                operand       = opd_v;

                if (no_clk_i != 0) begin
                    // Async reset check: deliberately NO rising clock edge
                    #2;
                end else begin
                    @(posedge clk);
                    #1;
                end

                has_xz = (^ALU_Output      === 1'bx) ||
                         (^Exception       === 1'bx) ||
                         (^Overflow        === 1'bx) ||
                         (^Underflow       === 1'bx) ||
                         (^dut.a_operand_Q === 1'bx) ||
                         (^dut.b_operand_Q === 1'bx);

                ok = (!has_xz) &&
                     (dut.a_operand_Q === exp_a)   &&
                     (dut.b_operand_Q === exp_b)   &&
                     (ALU_Output      === exp_out) &&
                     (Exception       === exp_exc) &&
                     (Overflow        === exp_ovf) &&
                     (Underflow       === exp_unf);

                total_tests = total_tests + 1;
                if (has_xz) xz_fail_count = xz_fail_count + 1;

                for (idx = 0; idx < 4; idx = idx + 1) begin
                    if (exp_exc[idx]) exc_lane_hits[idx] = exc_lane_hits[idx] + 1;
                    if (exp_ovf[idx]) ovf_lane_hits[idx] = ovf_lane_hits[idx] + 1;
                    if (exp_unf[idx]) unf_lane_hits[idx] = unf_lane_hits[idx] + 1;
                end

                if (ok) begin
                    pass_count    = pass_count + 1;
                    op_pass[op_i] = op_pass[op_i] + 1;
                    if (cat == 0)      dir_pass  = dir_pass + 1;
                    else if (cat == 1) reg_pass  = reg_pass + 1;
                    else               rand_pass = rand_pass + 1;
                end else begin
                    fail_count    = fail_count + 1;
                    op_fail[op_i] = op_fail[op_i] + 1;
                    if (cat == 0)      dir_fail  = dir_fail + 1;
                    else if (cat == 1) reg_fail  = reg_fail + 1;
                    else               rand_fail = rand_fail + 1;

                    if (fail_count <= 20) begin
                        $display("[FAIL] step=%0d cat=%0d rst=%b ce=%b sel=%b op=%b(%2d) noclk=%b xz=%b",
                                 total_tests, cat, rst_i[0], ce_i[0], sel_i[0], op_i[3:0], op_i, no_clk_i[0], has_xz);
                        $display("       REG_A exp=%032h act=%032h", exp_a, dut.a_operand_Q);
                        $display("       REG_B exp=%032h act=%032h", exp_b, dut.b_operand_Q);
                        $display("       OUT   exp=%032h act=%032h", exp_out, ALU_Output);
                        $display("       FLAGS exp(e=%b o=%b u=%b) act(e=%b o=%b u=%b)",
                                 exp_exc, exp_ovf, exp_unf, Exception, Overflow, Underflow);
                    end
                end
            end
        end

        $fclose(fd);

        $display("----------------------------------------------------------------------");
        $display("PER-OPCODE COVERAGE (pass / fail):");
        for (idx = 0; idx < 16; idx = idx + 1) begin
            $display("  op=%b(%2d): pass=%0d fail=%0d", idx[3:0], idx, op_pass[idx], op_fail[idx]);
        end
        $display("PER-LANE FLAG COVERAGE (expected-1 count):");
        for (idx = 0; idx < 4; idx = idx + 1) begin
            $display("  lane %0d: exc=%0d ovf=%0d unf=%0d",
                     idx, exc_lane_hits[idx], ovf_lane_hits[idx], unf_lane_hits[idx]);
        end
        $display("----------------------------------------------------------------------");
        $display("CATEGORY SUMMARY:");
        $display("  directed     : pass=%0d fail=%0d", dir_pass, dir_fail);
        $display("  regression   : pass=%0d fail=%0d", reg_pass, reg_fail);
        $display("  randomized   : pass=%0d fail=%0d", rand_pass, rand_fail);
        $display("  unexpected_XZ: %0d", xz_fail_count);
        $display("SUMMARY_VEC_UNIFIED_ALU: total=%0d pass=%0d fail=%0d",
                 total_tests, pass_count, fail_count);
        $display("----------------------------------------------------------------------");

        if (fail_count != 0)
            $fatal(1, "Phase 3F.2 vector_unified_alu verification FAILED with %0d error(s).", fail_count);
        else
            $finish;
    end

endmodule

`default_nettype wire
