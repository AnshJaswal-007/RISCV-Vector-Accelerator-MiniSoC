`timescale 1ns/1ps
`default_nettype none

// Phase 6B Gate-Level Simulation (GLS): SKY130-mapped combinational fp32_div
// 128-vector directed+regression+random subset (full 2,571 vectors estimated
// ~490 s in iverilog due to 477-level zero-delay event propagation).
module tb_gls_fp32_div_128;
    localparam integer EXP_COUNT = 128;
    reg  [31:0] a_operand, b_operand;
    wire [31:0] result;
    wire        Exception, Overflow, Underflow;

    fp32_div dut (
        .a_operand (a_operand),
        .b_operand (b_operand),
        .result    (result),
        .Exception (Exception),
        .Overflow  (Overflow),
        .Underflow (Underflow)
    );

    integer fd, nscan, pass_cnt, fail_cnt, xz_fail, vec_cnt;
    integer cat, exp_e, exp_o, exp_u;
    reg [31:0] va, vb, exp_r;

    initial begin
        pass_cnt = 0; fail_cnt = 0; xz_fail = 0; vec_cnt = 0;
        fd = $fopen("tb/fp32_div_vectors.hex", "r");
        if (fd == 0) $fatal(1, "Missing tb/fp32_div_vectors.hex");
        while (!$feof(fd) && vec_cnt < EXP_COUNT) begin
            nscan = $fscanf(fd, "%d %h %h %h %d %d %d\n", cat, va, vb, exp_r, exp_e, exp_o, exp_u);
            if (nscan == 7) begin
                vec_cnt = vec_cnt + 1;
                a_operand = va; b_operand = vb; #5;
                if ((^result === 1'bx) || (Exception === 1'bx) || (Exception === 1'bz) ||
                    (Overflow === 1'bx) || (Overflow === 1'bz) ||
                    (Underflow === 1'bx) || (Underflow === 1'bz)) begin
                    xz_fail = xz_fail + 1; fail_cnt = fail_cnt + 1;
                end else if (result === exp_r && Exception === exp_e[0] &&
                             Overflow === exp_o[0] && Underflow === exp_u[0]) begin
                    pass_cnt = pass_cnt + 1;
                end else begin
                    fail_cnt = fail_cnt + 1;
                    if (fail_cnt <= 10) $display("[FAIL] vec=%0d got=%08h(%b%b%b) exp=%08h(%b%b%b)",
                        vec_cnt, result, Exception, Overflow, Underflow, exp_r, exp_e[0], exp_o[0], exp_u[0]);
                end
            end
        end
        $fclose(fd);
        if (vec_cnt != EXP_COUNT) fail_cnt = fail_cnt + 1;
        $display("GLS_FP32_DIV_128: total=%0d pass=%0d fail=%0d xz_fail=%0d", vec_cnt, pass_cnt, fail_cnt, xz_fail);
        if (fail_cnt == 0 && xz_fail == 0) begin $display("RESULT: PASS"); $finish; end
        else $fatal(1, "GLS_FP32_DIV_128 FAILED");
    end
endmodule

`default_nettype wire
