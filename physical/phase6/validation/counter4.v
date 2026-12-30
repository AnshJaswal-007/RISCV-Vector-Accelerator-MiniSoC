`timescale 1ns/1ps
`default_nettype none

// Independent Phase 6A toolchain validation circuit (4-bit synchronous counter)
module counter4 (
    input  wire       clk,
    input  wire       rst,
    input  wire       en,
    output reg  [3:0] count
);
    always @(posedge clk) begin
        if (rst) begin
            count <= 4'd0;
        end else if (en) begin
            count <= count + 4'd1;
        end
    end
endmodule

`default_nettype wire
