`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Testbench: tb_fp32_mul
// Verifies rtl/fp32_mul.v (Phase 3C standalone FP32 multiplier) against
// independently generated Python exact-rational (fractions.Fraction) vectors
// in tb/fp32_mul_vectors.hex.
//
// Categories:
//   0 = Directed (signed zero, powers of 2, ties/carry, exact tiny without
//                 underflow, tiny inexact with underflow, subnormal-to-normal,
//                 double-rounding stress, overflow, Inf, qNaN, sNaN)
//   1 = ALL 23 Phase 3A FMUL baseline vectors (reported separately)
//   2 = 2,500 reproducible randomized vectors
//
// Strict checking: bit-exact match on result, Exception, Overflow, Underflow;
// any unexpected X/Z is counted as a failure.
// ============================================================================

module tb_fp32_mul;

    reg  [31:0] a_operand;
    reg  [31:0] b_operand;
    wire [31:0] result;
    wire        Exception;
    wire        Overflow;
    wire        Underflow;

    integer fd;
    integer rc;
    integer cat;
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

    integer exc_seen, ovf_seen, unf_seen;

    reg has_xz;
    reg ok;

    fp32_mul dut (
        .a_operand (a_operand),
        .b_operand (b_operand),
        .result    (result),
        .Exception (Exception),
        .Overflow  (Overflow),
        .Underflow (Underflow)
    );

    initial begin
        $dumpfile("sim/fp32_mul/tb_fp32_mul.vcd");
        $dumpvars(0, tb_fp32_mul);

        a_operand     = 32'd0;
        b_operand     = 32'd0;
        total_tests   = 0;
        pass_count    = 0;
        fail_count    = 0;
        dir_pass      = 0; dir_fail  = 0;
        reg_pass      = 0; reg_fail  = 0;
        rand_pass     = 0; rand_fail = 0;
        xz_fail_count = 0;
        exc_seen      = 0;
        ovf_seen      = 0;
        unf_seen      = 0;

        $display("======================================================================");
        $display("PHASE 3C: Standalone fp32_mul Verification");
        $display("Reference: Python exact rational (fractions.Fraction), RNE");
        $display("======================================================================");

        fd = $fopen("tb/fp32_mul_vectors.hex", "r");
        if (fd == 0) begin
            $fatal(1, "Could not open tb/fp32_mul_vectors.hex (run gen_fp32_mul_vectors.py first).");
        end

        while (!$feof(fd)) begin
            rc = $fscanf(fd, "%x %x %x %x %x %x %x\n",
                         cat, a_v, b_v, exp_res, exp_exc, exp_ovf, exp_unf);
            if (rc == 7) begin
                a_operand = a_v;
                b_operand = b_v;
                #5;

                has_xz = (^result   === 1'bx) ||
                         (Exception === 1'bx) || (Exception === 1'bz) ||
                         (Overflow  === 1'bx) || (Overflow  === 1'bz) ||
                         (Underflow === 1'bx) || (Underflow === 1'bz);

                ok = (!has_xz) &&
                     (result    === exp_res) &&
                     (Exception === exp_exc) &&
                     (Overflow  === exp_ovf) &&
                     (Underflow === exp_unf);

                total_tests = total_tests + 1;
                if (has_xz) xz_fail_count = xz_fail_count + 1;
                if (exp_exc) exc_seen = exc_seen + 1;
                if (exp_ovf) ovf_seen = ovf_seen + 1;
                if (exp_unf) unf_seen = unf_seen + 1;

                if (ok) begin
                    pass_count = pass_count + 1;
                    if (cat == 0)      dir_pass  = dir_pass + 1;
                    else if (cat == 1) reg_pass  = reg_pass + 1;
                    else               rand_pass = rand_pass + 1;
                end else begin
                    fail_count = fail_count + 1;
                    if (cat == 0)      dir_fail  = dir_fail + 1;
                    else if (cat == 1) reg_fail  = reg_fail + 1;
                    else               rand_fail = rand_fail + 1;

                    if (fail_count <= 25) begin
                        $display("[FAIL] cat=%0d a=%08h b=%08h | exp=%08h e%b o%b u%b act=%08h e%b o%b u%b xz=%b",
                                 cat, a_v, b_v,
                                 exp_res, exp_exc, exp_ovf, exp_unf,
                                 result, Exception, Overflow, Underflow, has_xz);
                    end
                end
            end
        end

        $fclose(fd);

        $display("----------------------------------------------------------------------");
        $display("FLAG COVERAGE (expected-1 count):");
        $display("  Exception    : %0d", exc_seen);
        $display("  Overflow     : %0d", ovf_seen);
        $display("  Underflow    : %0d", unf_seen);
        $display("CATEGORY SUMMARY:");
        $display("  directed     : pass=%0d fail=%0d", dir_pass, dir_fail);
        $display("  regression3A : pass=%0d fail=%0d", reg_pass, reg_fail);
        $display("  randomized   : pass=%0d fail=%0d", rand_pass, rand_fail);
        $display("  unexpected_XZ: %0d", xz_fail_count);
        $display("SUMMARY_FP32_MUL: total=%0d pass=%0d fail=%0d",
                 total_tests, pass_count, fail_count);
        $display("----------------------------------------------------------------------");

        if (fail_count != 0)
            $fatal(1, "Phase 3C fp32_mul verification FAILED with %0d error(s).", fail_count);
        else
            $finish;
    end

endmodule

`default_nettype wire
