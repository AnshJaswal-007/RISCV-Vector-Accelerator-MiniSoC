`timescale 1ns/1ps
`default_nettype none

// Phase 6B Gate-Level Simulation (GLS): SKY130-mapped unified_alu_opt
// Verifies representative sample + all 16 opcodes against Phase 3F.1 golden vectors
// (tests all 3,290 golden vectors if simulation stays fast).
module tb_gls_unified_alu_opt;
    localparam integer EXP_COUNT = 3290;
    reg         clk, rst, req_valid, resp_ready;
    wire        req_ready, resp_valid;
    reg  [31:0] a_operand, b_operand;
    reg  [3:0]  Operation;
    wire [31:0] ALU_Output;
    wire        Exception, Overflow, Underflow;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    unified_alu_opt dut (
        .clk        (clk),
        .rst        (rst),
        .req_valid  (req_valid),
        .req_ready  (req_ready),
        .a_operand  (a_operand),
        .b_operand  (b_operand),
        .Operation  (Operation),
        .resp_valid (resp_valid),
        .resp_ready (resp_ready),
        .ALU_Output (ALU_Output),
        .Exception  (Exception),
        .Overflow   (Overflow),
        .Underflow  (Underflow)
    );

    integer fd, nscan, pass_cnt, fail_cnt, xz_fail, vec_cnt, cyc;
    integer cat, vop, exp_e, exp_o, exp_u;
    reg [31:0] va, vb, exp_r;
    reg [15:0] op_cov;

    initial begin
        rst = 1'b1; req_valid = 1'b0; resp_ready = 1'b1;
        a_operand = 32'd0; b_operand = 32'd0; Operation = 4'd0;
        pass_cnt = 0; fail_cnt = 0; xz_fail = 0; vec_cnt = 0; op_cov = 16'd0;
        repeat (4) @(posedge clk);
        @(negedge clk); rst = 1'b0;

        fd = $fopen("tb/unified_alu_vectors.hex", "r");
        if (fd == 0) $fatal(1, "Missing tb/unified_alu_vectors.hex");
        while (!$feof(fd)) begin
            nscan = $fscanf(fd, "%d %x %h %h %h %d %d %d\n", cat, vop, va, vb, exp_r, exp_e, exp_o, exp_u);
            if (nscan == 8) begin
                vec_cnt = vec_cnt + 1;
                op_cov[vop[3:0]] = 1'b1;
                @(negedge clk);
                Operation = vop[3:0]; a_operand = va; b_operand = vb; req_valid = 1'b1;
                while (req_ready !== 1'b1) begin @(negedge clk); end
                @(posedge clk);
                @(negedge clk); req_valid = 1'b0;
                cyc = 0; #1;
                while (resp_valid !== 1'b1 && cyc < 45) begin @(posedge clk); #1; cyc = cyc + 1; end
                if (resp_valid !== 1'b1) begin
                    fail_cnt = fail_cnt + 1;
                    if (fail_cnt <= 10) $display("[FAIL][TMO] vec=%0d op=%0d", vec_cnt, vop);
                end else if ((^ALU_Output === 1'bx) || (Exception === 1'bx) || (Overflow === 1'bx) || (Underflow === 1'bx)) begin
                    xz_fail = xz_fail + 1; fail_cnt = fail_cnt + 1;
                end else if (ALU_Output === exp_r && Exception === exp_e[0] &&
                             Overflow === exp_o[0] && Underflow === exp_u[0]) begin
                    pass_cnt = pass_cnt + 1;
                end else begin
                    fail_cnt = fail_cnt + 1;
                    if (fail_cnt <= 10) $display("[FAIL] vec=%0d op=%0d got=%08h(%b%b%b) exp=%08h(%b%b%b)",
                        vec_cnt, vop, ALU_Output, Exception, Overflow, Underflow,
                        exp_r, exp_e[0], exp_o[0], exp_u[0]);
                end
            end
        end
        $fclose(fd);
        if (vec_cnt != EXP_COUNT || op_cov !== 16'hFFFF) fail_cnt = fail_cnt + 1;
        $display("GLS_UNIFIED_ALU_OPT: total=%0d pass=%0d fail=%0d xz_fail=%0d op_cov=0x%04h",
                 vec_cnt, pass_cnt, fail_cnt, xz_fail, op_cov);
        if (fail_cnt == 0 && xz_fail == 0) begin $display("RESULT: PASS"); $finish; end
        else $fatal(1, "GLS_UNIFIED_ALU_OPT FAILED");
    end
endmodule

`default_nettype wire
