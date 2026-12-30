`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Module: integer_alu
// Project: Enhanced 32-bit Integer ALU (Phase 2A)
// Inspired by: "Vector Accelerator Unit for Caravel", IEEE ESL 2023
//              (DOI: 10.1109/LES.2023.3267341)
//
// Description:
//   Purely combinational, synthesizable Verilog-2001 32-bit integer ALU.
//   Preserves the original upstream integer opcode numbering while correcting
//   shift, subtraction, multiplication-width, and net-declaration issues.
//   Floating-point operations and 4-lane vector wrapping are intentionally
//   excluded from this module.
//
// Opcode Map (Operation[3:0]):
//   4'd4  (0100) : OR      -> a_operand | b_operand
//   4'd5  (0101) : AND     -> a_operand & b_operand
//   4'd6  (0110) : XOR     -> a_operand ^ b_operand
//   4'd7  (0111) : SLL     -> a_operand << b_operand[4:0]  (variable logical left)
//   4'd8  (1000) : SRA     -> $signed(a_operand) >>> b_operand[4:0] (signed arith right)
//   4'd10 (1010) : NOT     -> ~a_operand (b_operand ignored)
//   4'd11 (1011) : ADD     -> a_operand + b_operand; Overflow = unsigned carry-out
//                             (NOT signed two's-complement overflow)
//   4'd12 (1100) : SUB     -> a_operand - b_operand (modulo 2^32 two's-complement)
//   4'd13 (1101) : MUL_HI  -> ({32'd0, a} * {32'd0, b})[63:32] (unsigned 32x32->64)
//   4'd14 (1110) : MUL_LO  -> ({32'd0, a} * {32'd0, b})[31:0]  (unsigned 32x32->64)
//   All others (0,1,2,3,9,15): ALU_Output = 32'd0, all flags = 1'b0.
//
// Flag Policy:
//   Exception : always 1'b0 (no integer trap/exception implemented).
//   Overflow  : unsigned carry-out bit (bit 32 of 33-bit sum) for ADD only;
//               1'b0 for all other opcodes. NOT signed overflow.
//   Underflow : always 1'b0 (unused for integer operations).
//
// Key Differences vs. reference_upstream/verilog/rtl/ALU/ALU.v:
//   1. SLL/SRA use variable shift amount b_operand[4:0] (0..31) instead of fixed 1.
//   2. SRA uses signed arithmetic right shift (>>>) instead of logical right (>>).
//   3. SUB uses modulo-2^32 subtraction (a - b) instead of unsigned |a - b|.
//   4. MUL uses explicit 64-bit zero-extended unsigned operands.
//   5. ADD uses explicit 33-bit zero-extended unsigned operands.
//   6. Compiles cleanly under `default_nettype none with zero implicit wires.
//   7. No FP opcodes, no relative `include chains, includes `timescale.
// ============================================================================

module integer_alu (
    input  wire [31:0] a_operand,
    input  wire [31:0] b_operand,
    input  wire [3:0]  Operation,
    output reg  [31:0] ALU_Output,
    output reg         Exception,
    output reg         Overflow,
    output reg         Underflow
);

    // Original upstream integer opcode assignments
    localparam [3:0] OP_OR     = 4'd4;  // 4'b0100
    localparam [3:0] OP_AND    = 4'd5;  // 4'b0101
    localparam [3:0] OP_XOR    = 4'd6;  // 4'b0110
    localparam [3:0] OP_SLL    = 4'd7;  // 4'b0111
    localparam [3:0] OP_SRA    = 4'd8;  // 4'b1000
    localparam [3:0] OP_NOT    = 4'd10; // 4'b1010
    localparam [3:0] OP_ADD    = 4'd11; // 4'b1011
    localparam [3:0] OP_SUB    = 4'd12; // 4'b1100
    localparam [3:0] OP_MUL_HI = 4'd13; // 4'b1101
    localparam [3:0] OP_MUL_LO = 4'd14; // 4'b1110

    // Explicit internal datapath signals
    wire [4:0]  shift_amt;
    wire [31:0] or_result;
    wire [31:0] and_result;
    wire [31:0] xor_result;
    wire [31:0] sll_result;
    wire [31:0] sra_result;
    wire [31:0] not_result;
    wire [32:0] add_result;
    wire [31:0] sub_result;
    wire        mul_active;
    wire [31:0] mul_a;
    wire [31:0] mul_b;
    wire [63:0] mul_result;

    // Bitwise logical operations
    assign or_result  = a_operand | b_operand;
    assign and_result = a_operand & b_operand;
    assign xor_result = a_operand ^ b_operand;
    assign not_result = ~a_operand;

    // Variable shifts using lower 5 bits of b_operand (0..31)
    assign shift_amt  = b_operand[4:0];
    assign sll_result = a_operand << shift_amt;
    assign sra_result = $unsigned($signed(a_operand) >>> shift_amt);

    // Explicit 33-bit unsigned addition: bit [32] is unsigned carry-out
    assign add_result = {1'b0, a_operand} + {1'b0, b_operand};

    // Modulo-2^32 (two's-complement wrap-around) subtraction
    assign sub_result = a_operand - b_operand;

    // Input-gated explicit 64-bit unsigned multiplication (shared by MUL_HI/MUL_LO)
    assign mul_active = (Operation == OP_MUL_HI) || (Operation == OP_MUL_LO);
    assign mul_a      = mul_active ? a_operand : 32'd0;
    assign mul_b      = mul_active ? b_operand : 32'd0;
    assign mul_result = {32'd0, mul_a} * {32'd0, mul_b};

    // Output and flag multiplexer (complete defaults prevent inferred latches)
    always @(*) begin
        ALU_Output = 32'd0;
        Exception  = 1'b0;
        Overflow   = 1'b0;
        Underflow  = 1'b0;

        case (Operation)
            OP_OR: begin
                ALU_Output = or_result;
            end

            OP_AND: begin
                ALU_Output = and_result;
            end

            OP_XOR: begin
                ALU_Output = xor_result;
            end

            OP_SLL: begin
                ALU_Output = sll_result;
            end

            OP_SRA: begin
                ALU_Output = sra_result;
            end

            OP_NOT: begin
                ALU_Output = not_result;
            end

            OP_ADD: begin
                ALU_Output = add_result[31:0];
                Overflow   = add_result[32]; // Unsigned carry-out ONLY
            end

            OP_SUB: begin
                ALU_Output = sub_result;
            end

            OP_MUL_HI: begin
                ALU_Output = mul_result[63:32];
            end

            OP_MUL_LO: begin
                ALU_Output = mul_result[31:0];
            end

            default: begin
                ALU_Output = 32'd0;
                Exception  = 1'b0;
                Overflow   = 1'b0;
                Underflow  = 1'b0;
            end
        endcase
    end

endmodule

`default_nettype wire
