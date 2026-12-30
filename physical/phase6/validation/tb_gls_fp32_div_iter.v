`timescale 1ns/1ps
`default_nettype none

// Phase 6B Gate-Level Simulation (GLS): SKY130-mapped fp32_div_iterative
// Verifies mapped netlist bit-for-bit against all 2,571 Phase 3E golden vectors
// plus X/Z checks on externally visible outputs after reset.
module tb_gls_fp32_div_iter;
    localparam integer EXP_COUNT = 2571;

    reg         clk, rst;
    reg         req_valid, resp_ready;
    wire        req_ready, resp_valid;
    reg  [31:0] a_operand, b_operand;
    wire [31:0] result;
    wire        Exception, Overflow, Underflow;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    fp32_div_iterative dut (
        .clk        (clk),
        .rst        (rst),
        .req_valid  (req_valid),
        .req_ready  (req_ready),
        .a_operand  (a_operand),
        .b_operand  (b_operand),
        .resp_valid (resp_valid),
        .resp_ready (resp_ready),
        .result     (result),
        .Exception  (Exception),
        .Overflow   (Overflow),
        .Underflow  (Underflow)
    );

    integer fd, nscan, pass_cnt, fail_cnt, xz_fail, vec_cnt;
    integer cat, exp_e, exp_o, exp_u, cyc;
    reg [31:0] va, vb, exp_r;

    initial begin
        rst = 1'b1; req_valid = 1'b0; resp_ready = 1'b1;
        a_operand = 32'd0; b_operand = 32'd0;
        pass_cnt = 0; fail_cnt = 0; xz_fail = 0; vec_cnt = 0;

        repeat (4) @(posedge clk);
        @(negedge clk); rst = 1'b0;

        fd = $fopen("tb/fp32_div_vectors.hex", "r");
        if (fd == 0) $fatal(1, "Missing tb/fp32_div_vectors.hex");

        while (!$feof(fd)) begin
            nscan = $fscanf(fd, "%d %h %h %h %d %d %d\n", cat, va, vb, exp_r, exp_e, exp_o, exp_u);
            if (nscan == 7) begin
                vec_cnt = vec_cnt + 1;
                @(negedge clk);
                a_operand = va; b_operand = vb; req_valid = 1'b1;
                while (req_ready !== 1'b1) begin
                    @(negedge clk);
                end
                @(posedge clk); // Request accepted on this rising edge
                @(negedge clk);
                req_valid = 1'b0;
                cyc = 0;
                #1;
                while (resp_valid !== 1'b1 && cyc < 45) begin
                    @(posedge clk); #1;
                    cyc = cyc + 1;
                end
                if (resp_valid !== 1'b1) begin
                    fail_cnt = fail_cnt + 1;
                    if (fail_cnt <= 10) $display("[FAIL][TMO] vec=%0d a=%08h b=%08h", vec_cnt, va, vb);
                end else if ((^result === 1'bx) || (Exception === 1'bx) || (Exception === 1'bz) ||
                             (Overflow === 1'bx) || (Overflow === 1'bz) ||
                             (Underflow === 1'bx) || (Underflow === 1'bz)) begin
                    xz_fail = xz_fail + 1;
                    fail_cnt = fail_cnt + 1;
                end else if (result === exp_r && Exception === exp_e[0] &&
                             Overflow === exp_o[0] && Underflow === exp_u[0]) begin
                    pass_cnt = pass_cnt + 1;
                end else begin
                    fail_cnt = fail_cnt + 1;
                    if (fail_cnt <= 10) $display("[FAIL] vec=%0d a=%08h b=%08h got=%08h(%b%b%b) exp=%08h(%b%b%b)",
                        vec_cnt, va, vb, result, Exception, Overflow, Underflow,
                        exp_r, exp_e[0], exp_o[0], exp_u[0]);
                end
            end
        end
        $fclose(fd);

        if (vec_cnt != EXP_COUNT) begin
            $display("[FAIL] Expected %0d vectors, ran %0d", EXP_COUNT, vec_cnt);
            fail_cnt = fail_cnt + 1;
        end
        $display("GLS_FP32_DIV_ITER: total=%0d pass=%0d fail=%0d xz_fail=%0d", vec_cnt, pass_cnt, fail_cnt, xz_fail);
        if (fail_cnt == 0 && xz_fail == 0) begin
            $display("RESULT: PASS");
            $finish;
        end else begin
            $fatal(1, "GLS_FP32_DIV_ITER FAILED");
        end
    end
endmodule

`default_nettype wire
