`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Module: vector_unified_alu
// Project: Four-Lane 128-bit Unified Integer + FP32 SIMD Accelerator (Phase 3F.2)
// Inspired by: "Vector Accelerator Unit for Caravel", IEEE ESL 2023
//              (DOI: 10.1109/LES.2023.3267341)
//
// Description:
//   Four-lane SIMD vector accelerator instantiating four copies of
//   rtl/unified_alu.v via a Verilog-2001 generate loop. Reuses the same
//   register architecture, control semantics, and port interface as
//   rtl/vector_integer_alu.v without modifying or duplicating any standalone
//   arithmetic module.
//
// Lane Mapping (128-bit vector <-> 32-bit lane <-> 1-bit per-lane flag):
//   Lane 0 (gen_lane[0].u_alu): [31:0]   / Exception[0], Overflow[0], Underflow[0]
//   Lane 1 (gen_lane[1].u_alu): [63:32]  / Exception[1], Overflow[1], Underflow[1]
//   Lane 2 (gen_lane[2].u_alu): [95:64]  / Exception[2], Overflow[2], Underflow[2]
//   Lane 3 (gen_lane[3].u_alu): [127:96] / Exception[3], Overflow[3], Underflow[3]
//
// Control Semantics:
//   clk           : positive-edge clock for both 128-bit operand registers.
//   i_rst         : active-high asynchronous reset; clears a_operand_Q and
//                   b_operand_Q to 128'd0 and takes priority over iCE.
//                   NOTE: Reset clears operand registers, NOT necessarily
//                   ALU_Output (outputs are combinational: e.g., when
//                   Operation == FDIV (4'd2), 0.0 / 0.0 produces qNaN
//                   (32'h7FC0_0000) and Exception = 1 on all four lanes).
//   iCE           : active-high synchronous load enable.
//                   - iCE == 0: BOTH a_operand_Q and b_operand_Q hold.
//                   - iCE == 1: ONLY the register selected by i_operand_sel updates.
//   i_operand_sel : 1'b1 loads operand into A (a_operand_Q);
//                   1'b0 loads operand into B (b_operand_Q).
//   Operation     : shared 4-bit opcode broadcast to all four unified_alu lanes.
//   ALU_Output    : purely combinational function of stored A, B, and Operation.
//
// Compliance / Claims Note:
//   Preserves all 16 opcode assignments and submodule arithmetic/flag policies.
//   No measured timing, power, physical area, or full IEEE-754/RISC-V
//   compliance is claimed.
// ============================================================================

module vector_unified_alu (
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
            // Hold both registers when iCE == 0 (fixes upstream B corruption bug)
            a_operand_Q <= a_operand_Q;
            b_operand_Q <= b_operand_Q;
        end
    end

    // Instantiate four independent 32-bit unified_alu lanes
    genvar lane;
    generate
        for (lane = 0; lane < 4; lane = lane + 1) begin : gen_lane
            unified_alu u_alu (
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
