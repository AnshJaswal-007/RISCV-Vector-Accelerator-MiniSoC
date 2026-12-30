`timescale 1ns/1ps
`default_nettype none

module tb_counter4;
    reg        clk;
    reg        rst;
    reg        en;
    wire [3:0] count;
    integer    errors;
    integer    i;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    counter4 dut (
        .clk   (clk),
        .rst   (rst),
        .en    (en),
        .count (count)
    );

    initial begin
        errors = 0;
        rst = 1'b1; en = 1'b0;
        repeat (2) @(posedge clk); #1;
        if (count !== 4'd0) errors = errors + 1;
        @(negedge clk); rst = 1'b0; en = 1'b1;
        for (i = 1; i <= 18; i = i + 1) begin
            @(posedge clk); #1;
            if (count !== (i[3:0])) begin
                $display("[FAIL] step=%0d got=%0d exp=%0d", i, count, i[3:0]);
                errors = errors + 1;
            end
        end
        @(negedge clk); en = 1'b0;
        repeat (2) begin
            @(posedge clk); #1;
            if (count !== 4'd2) errors = errors + 1;
        end
        if (errors == 0) begin
            $display("COUNTER4_VALIDATION: PASS (20/20 checks, 0 errors)");
            $finish;
        end else begin
            $fatal(1, "COUNTER4_VALIDATION: FAIL (%0d errors)", errors);
        end
    end
endmodule

`default_nettype wire
