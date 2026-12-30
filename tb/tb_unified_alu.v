`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Testbench: tb_unified_alu
// Verifies rtl/unified_alu.v (Phase 3F.1 unified 32-bit int + FP32 ALU)
// against independently generated exact-arithmetic vectors in
// tb/unified_alu_vectors.hex.
//
// Categories:
//   0 = Directed (all 16 opcodes, integer<->FP switching, stale-flag checks,
//                 special FP values, FCVT valid/invalid, reserved opcode 15)
//   1 = Baseline regressions (Phase 1 integer + Phase 3A FP)
//   2 = 3,200 reproducible randomized interleaved vectors (200/opcode)
// ============================================================================

module tb_unified_alu;

    reg  [31:0] a_operand;
    reg  [31:0] b_operand;
    reg  [3:0]  Operation;
    wire [31:0] ALU_Output;
    wire        Exception;
    wire        Overflow;
    wire        Underflow;

    integer fd;
    integer rc;
    integer cat;
    integer op_i;
    reg [31:0] a_v;
    reg [31:0] b_v;
    reg [31:0] exp_res;
    reg        exp_exc;
    reg        exp_ovf;
    reg        exp_unf;

    integer total_tests;
    integer pass_count;
    integer fail_count;
    integer dir_pass, dir_fail;
    integer reg_pass, reg_fail;
    integer rand_pass, rand_fail;
    integer xz_fail_count;

    integer op_pass [0:15];
    integer op_fail [0:15];
    integer op_exc  [0:15];
    integer op_ovf  [0:15];
    integer op_unf  [0:15];

    integer idx;
    reg has_xz;
    reg ok;

    unified_alu dut (
        .a_operand  (a_operand),
        .b_operand  (b_operand),
        .Operation  (Operation),
        .ALU_Output (ALU_Output),
        .Exception  (Exception),
        .Overflow   (Overflow),
        .Underflow  (Underflow)
    );

    initial begin
        $dumpfile("sim/unified_alu/tb_unified_alu.vcd");
        $dumpvars(0, tb_unified_alu);

        a_operand     = 32'd0;
        b_operand     = 32'd0;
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
            op_exc[idx]  = 0;
            op_ovf[idx]  = 0;
            op_unf[idx]  = 0;
        end

        $display("======================================================================");
        $display("PHASE 3F.1: Standalone unified_alu Verification (All 16 Opcodes)");
        $display("Reference: Independent Python exact-rational + integer golden models");
        $display("======================================================================");

        fd = $fopen("tb/unified_alu_vectors.hex", "r");
        if (fd == 0) begin
            $fatal(1, "Could not open tb/unified_alu_vectors.hex (run gen_unified_alu_vectors.py first).");
        end

        while (!$feof(fd)) begin
            rc = $fscanf(fd, "%x %x %x %x %x %x %x %x\n",
                         cat, op_i, a_v, b_v, exp_res, exp_exc, exp_ovf, exp_unf);
            if (rc == 8) begin
                a_operand = a_v;
                b_operand = b_v;
                Operation = op_i[3:0];
                #5;

                has_xz = (^ALU_Output === 1'bx) ||
                         (Exception   === 1'bx) || (Exception === 1'bz) ||
                         (Overflow    === 1'bx) || (Overflow  === 1'bz) ||
                         (Underflow   === 1'bx) || (Underflow === 1'bz);

                ok = (!has_xz) &&
                     (ALU_Output === exp_res) &&
                     (Exception  === exp_exc) &&
                     (Overflow   === exp_ovf) &&
                     (Underflow  === exp_unf);

                total_tests = total_tests + 1;
                if (has_xz) xz_fail_count = xz_fail_count + 1;
                if (exp_exc) op_exc[op_i] = op_exc[op_i] + 1;
                if (exp_ovf) op_ovf[op_i] = op_ovf[op_i] + 1;
                if (exp_unf) op_unf[op_i] = op_unf[op_i] + 1;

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

                    if (fail_count <= 25) begin
                        $display("[FAIL] cat=%0d op=%b(%2d) a=%08h b=%08h | exp=%08h e%b o%b u%b act=%08h e%b o%b u%b xz=%b",
                                 cat, op_i[3:0], op_i, a_v, b_v,
                                 exp_res, exp_exc, exp_ovf, exp_unf,
                                 ALU_Output, Exception, Overflow, Underflow, has_xz);
                    end
                end
            end
        end

        $fclose(fd);

        $display("----------------------------------------------------------------------");
        $display("PER-OPCODE STATISTICS (pass / fail | exp-1 flags: exc / ovf / unf):");
        for (idx = 0; idx < 16; idx = idx + 1) begin
            $display("  op=%b(%2d): pass=%0d fail=%0d | exc=%0d ovf=%0d unf=%0d",
                     idx[3:0], idx, op_pass[idx], op_fail[idx],
                     op_exc[idx], op_ovf[idx], op_unf[idx]);
        end
        $display("----------------------------------------------------------------------");
        $display("CATEGORY SUMMARY:");
        $display("  directed     : pass=%0d fail=%0d", dir_pass, dir_fail);
        $display("  regression   : pass=%0d fail=%0d", reg_pass, reg_fail);
        $display("  randomized   : pass=%0d fail=%0d", rand_pass, rand_fail);
        $display("  unexpected_XZ: %0d", xz_fail_count);
        $display("SUMMARY_UNIFIED_ALU: total=%0d pass=%0d fail=%0d",
                 total_tests, pass_count, fail_count);
        $display("----------------------------------------------------------------------");

        if (fail_count != 0)
            $fatal(1, "Phase 3F.1 unified_alu verification FAILED with %0d error(s).", fail_count);
        else
            $finish;
    end

endmodule

`default_nettype wire
