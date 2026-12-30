`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Module: vector_integer_alu
// Project: Four-Lane 128-bit SIMD Integer Vector Accelerator (Phase 2B)
// Inspired by: "Vector Accelerator Unit for Caravel", IEEE ESL 2023
//              (DOI: 10.1109/LES.2023.3267341)
//
// Description:
//   Four-lane SIMD wrapper instantiating four copies of rtl/integer_alu.v
//   via a Verilog-2001 generate loop. Preserves the original Top_Module_4_ALU
//   port interface and combinational result semantics while fixing the
//   upstream iCE=0 operand-B corruption bug (Top_Module_4_ALU.v:34).
//
// Lane Mapping (128-bit vector <-> 32-bit lane <-> 1-bit flag):
//   Lane 0 : operand[31:0]   / ALU_Output[31:0]   / Exception[0], Overflow[0], Underflow[0]
//   Lane 1 : operand[63:32]  / ALU_Output[63:32]  / Exception[1], Overflow[1], Underflow[1]
//   Lane 2 : operand[95:64]  / ALU_Output[95:64]  / Exception[2], Overflow[2], Underflow[2]
//   Lane 3 : operand[127:96] / ALU_Output[127:96] / Exception[3], Overflow[3], Underflow[3]
//
// Control Semantics:
//   clk           : positive-edge clock for operand registers.
//   i_rst         : active-high asynchronous reset; clears both 128-bit operand
//                   registers (a_operand_Q, b_operand_Q) and overrides iCE.
//   iCE           : active-high synchronous load enable.
//                   - iCE == 0: BOTH a_operand_Q and b_operand_Q hold their values.
//                   - iCE == 1: ONLY the register selected by i_operand_sel updates.
//   i_operand_sel : 1'b1 loads operand into A (a_operand_Q);
//                   1'b0 loads operand into B (b_operand_Q).
//   Operation     : shared 4-bit opcode broadcast to all 4 integer_alu lanes.
//   ALU_Output    : purely combinational function of stored A, B, and Operation.
//                   No output pipeline register is present (matches upstream).
// ============================================================================

module vector_integer_alu (
    input  wire         clk,
    input  wire         i_rst,
    input  wire         iCE,
    input  wire         i_operand_sel,
    input  wire [127:0] operand,
    input  wire [3:0]   Operation,
    output wire [127:0] ALU_Output,
    output wire [3:0]   Exception,
    output wire [3:0]   Overflow,
    output wire [3:0]   Underflow
);

    // Two 128-bit operand registers (4 x 32-bit lanes each)
    reg [127:0] a_operand_Q;
    reg [127:0] b_operand_Q;

    always @(posedge clk or posedge i_rst) begin
        if (i_rst) begin
            a_operand_Q <= 128'd0;
            b_operand_Q <= 128'd0;
        end else if (iCE) begin
            if (i_operand_sel) begin
                a_operand_Q <= operand;
                b_operand_Q <= b_operand_Q;
            end else begin
                a_operand_Q <= a_operand_Q;
                b_operand_Q <= operand;
            end
        end else begin
            // Fix vs. upstream Top_Module_4_ALU.v:34 (was b_operand_Q <= a_operand_Q)
            a_operand_Q <= a_operand_Q;
            b_operand_Q <= b_operand_Q;
        end
    end

    // Instantiate four independent 32-bit integer_alu lanes
    genvar lane;
    generate
        for (lane = 0; lane < 4; lane = lane + 1) begin : gen_lane
            integer_alu u_alu (
                .a_operand  (a_operand_Q[lane*32 +: 32]),
                .b_operand  (b_operand_Q[lane*32 +: 32]),
                .Operation  (Operation),
                .ALU_Output (ALU_Output[lane*32 +: 32]),
                .Exception  (Exception[lane]),
                .Overflow   (Overflow[lane]),
                .Underflow  (Underflow[lane])
            );
        end
    endgenerate

endmodule

`default_nettype wire
