`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Testbench: tb_fp32_add_sub
// Verifies rtl/fp32_add_sub.v (Phase 3B standalone FP32 add/sub) against
// independently generated Python exact-rational (fractions.Fraction) vectors
// in tb/fp32_add_sub_vectors.hex.
//
// Categories in vector file:
//   0 = Directed (normal, signs, signed zero, alignment, RNE ties, overflow,
//                 subnormals, underflow, Inf, qNaN, sNaN)
//   1 = Phase 3A regression failures (FADD/FSUB)
//   2 = Reproducible randomized (1,500 general + 500 close-exponent)
//
// Strict checking:
//   - Bit-exact match on result[31:0], Exception, Overflow, Underflow.
//   - Any unexpected X/Z is counted as a failure.
// ============================================================================

module tb_fp32_add_sub;

    reg  [31:0] a_operand;
    reg  [31:0] b_operand;
    reg         sub;
    wire [31:0] result;
    wire        Exception;
    wire        Overflow;
    wire        Underflow;

    integer fd;
    integer rc;
    integer cat;
    integer sub_i;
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

    integer add_pass, add_fail;
    integer sub_pass, sub_fail;
    integer ovf_seen, unf_seen, exc_seen;

    reg has_xz;
    reg ok;

    fp32_add_sub dut (
        .a_operand (a_operand),
        .b_operand (b_operand),
        .sub       (sub),
        .result    (result),
        .Exception (Exception),
        .Overflow  (Overflow),
        .Underflow (Underflow)
    );

    initial begin
        $dumpfile("sim/fp32_add_sub/tb_fp32_add_sub.vcd");
        $dumpvars(0, tb_fp32_add_sub);

        a_operand     = 32'd0;
        b_operand     = 32'd0;
        sub           = 1'b0;
        total_tests   = 0;
        pass_count    = 0;
        fail_count    = 0;
        dir_pass      = 0; dir_fail  = 0;
        reg_pass      = 0; reg_fail  = 0;
        rand_pass     = 0; rand_fail = 0;
        xz_fail_count = 0;
        add_pass      = 0; add_fail  = 0;
        sub_pass      = 0; sub_fail  = 0;
        ovf_seen      = 0;
        unf_seen      = 0;
        exc_seen      = 0;

        $display("======================================================================");
        $display("PHASE 3B: Standalone fp32_add_sub Verification");
        $display("Reference: Python exact rational (fractions.Fraction), RNE");
        $display("======================================================================");

        fd = $fopen("tb/fp32_add_sub_vectors.hex", "r");
        if (fd == 0) begin
            $fatal(1, "Could not open tb/fp32_add_sub_vectors.hex (run gen_fp32_add_sub_vectors.py first).");
        end

        while (!$feof(fd)) begin
            rc = $fscanf(fd, "%x %x %x %x %x %x %x %x\n",
                         cat, sub_i, a_v, b_v, exp_res, exp_exc, exp_ovf, exp_unf);
            if (rc == 8) begin
                a_operand = a_v;
                b_operand = b_v;
                sub       = sub_i[0];
                #5;

                has_xz = (^result    === 1'bx) ||
                         (Exception  === 1'bx) || (Exception === 1'bz) ||
                         (Overflow   === 1'bx) || (Overflow  === 1'bz) ||
                         (Underflow  === 1'bx) || (Underflow === 1'bz);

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
                    if (sub_i[0]) sub_pass = sub_pass + 1;
                    else          add_pass = add_pass + 1;
                    if (cat == 0)      dir_pass  = dir_pass + 1;
                    else if (cat == 1) reg_pass  = reg_pass + 1;
                    else               rand_pass = rand_pass + 1;
                end else begin
                    fail_count = fail_count + 1;
                    if (sub_i[0]) sub_fail = sub_fail + 1;
                    else          add_fail = add_fail + 1;
                    if (cat == 0)      dir_fail  = dir_fail + 1;
                    else if (cat == 1) reg_fail  = reg_fail + 1;
                    else               rand_fail = rand_fail + 1;

                    if (fail_count <= 25) begin
                        $display("[FAIL] cat=%0d sub=%b a=%08h b=%08h | exp=%08h e%b o%b u%b act=%08h e%b o%b u%b xz=%b",
                                 cat, sub_i[0], a_v, b_v,
                                 exp_res, exp_exc, exp_ovf, exp_unf,
                                 result, Exception, Overflow, Underflow, has_xz);
                    end
                end
            end
        end

        $fclose(fd);

        $display("----------------------------------------------------------------------");
        $display("OP SUMMARY:");
        $display("  FADD (sub=0) : pass=%0d fail=%0d", add_pass, add_fail);
        $display("  FSUB (sub=1) : pass=%0d fail=%0d", sub_pass, sub_fail);
        $display("FLAG COVERAGE (expected-1 count):");
        $display("  Exception    : %0d", exc_seen);
        $display("  Overflow     : %0d", ovf_seen);
        $display("  Underflow    : %0d", unf_seen);
        $display("CATEGORY SUMMARY:");
        $display("  directed     : pass=%0d fail=%0d", dir_pass, dir_fail);
        $display("  regression3A : pass=%0d fail=%0d", reg_pass, reg_fail);
        $display("  randomized   : pass=%0d fail=%0d", rand_pass, rand_fail);
        $display("  unexpected_XZ: %0d", xz_fail_count);
        $display("SUMMARY_FP32_ADD_SUB: total=%0d pass=%0d fail=%0d",
                 total_tests, pass_count, fail_count);
        $display("----------------------------------------------------------------------");

        if (fail_count != 0)
            $fatal(1, "Phase 3B fp32_add_sub verification FAILED with %0d error(s).", fail_count);
        else
            $finish;
    end

endmodule

`default_nettype wire
