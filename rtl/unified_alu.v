`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Module: unified_alu
// Project: Unified Standalone 32-bit Integer + FP32 ALU (Phase 3F.1)
// Inspired by: "Vector Accelerator Unit for Caravel", IEEE ESL 2023
//              (DOI: 10.1109/LES.2023.3267341)
//
// Description:
//   Purely combinational, synthesizable Verilog-2001 32-bit ALU integrating
//   the five verified standalone arithmetic modules through instantiation
//   (no arithmetic duplication or modification):
//     - integer_alu    (rtl/integer_alu.v)
//     - fp32_add_sub   (rtl/fp32_add_sub.v)  -- single shared instance
//     - fp32_mul       (rtl/fp32_mul.v)
//     - fp32_div       (rtl/fp32_div.v)
//     - fp32_to_int32  (rtl/fp32_to_int32.v)
//
// Opcode Map (Operation[3:0]):
//   4'd0  (0000) : FP32 addition                  (fp32_add_sub, sub=0)
//   4'd1  (0001) : FP32 multiplication            (fp32_mul)
//   4'd2  (0010) : FP32 division                  (fp32_div)
//   4'd3  (0011) : FP32 subtraction               (fp32_add_sub, sub=1)
//   4'd4  (0100) : OR                             (integer_alu)
//   4'd5  (0101) : AND                            (integer_alu)
//   4'd6  (0110) : XOR                            (integer_alu)
//   4'd7  (0111) : Logical left shift (B[4:0])    (integer_alu)
//   4'd8  (1000) : Arithmetic right shift (B[4:0])(integer_alu)
//   4'd9  (1001) : FP32-to-signed-INT32 (RTZ)     (fp32_to_int32, operand A)
//   4'd10 (1010) : NOT (operand A)                (integer_alu)
//   4'd11 (1011) : Integer addition (mod 2^32)    (integer_alu; Ovf=unsigned carry)
//   4'd12 (1100) : Integer subtraction (mod 2^32) (integer_alu)
//   4'd13 (1101) : Unsigned integer mul high word (integer_alu)
//   4'd14 (1110) : Unsigned integer mul low word  (integer_alu)
//   4'd15 (1111) : Reserved -> ALU_Output=32'd0, Exception=Overflow=Underflow=0
//
// Flag & Compliance Note:
//   Each submodule's documented arithmetic, rounding, and flag policy is
//   preserved verbatim. Only the selected unit's result and flags are routed
//   to the top-level outputs; inactive units are operand-isolated with zeros.
//   Measured power savings are NOT claimed. Full IEEE-754/RISC-V compliance
//   is NOT claimed.
// ============================================================================

module unified_alu (
    input  wire [31:0] a_operand,
    input  wire [31:0] b_operand,
    input  wire [3:0]  Operation,
    output reg  [31:0] ALU_Output,
    output reg         Exception,
    output reg         Overflow,
    output reg         Underflow
);

    // Complete opcode assignments
    localparam [3:0] OP_FADD   = 4'd0;  // 0000
    localparam [3:0] OP_FMUL   = 4'd1;  // 0001
    localparam [3:0] OP_FDIV   = 4'd2;  // 0010
    localparam [3:0] OP_FSUB   = 4'd3;  // 0011
    localparam [3:0] OP_OR     = 4'd4;  // 0100
    localparam [3:0] OP_AND    = 4'd5;  // 0101
    localparam [3:0] OP_XOR    = 4'd6;  // 0110
    localparam [3:0] OP_SLL    = 4'd7;  // 0111
    localparam [3:0] OP_SRA    = 4'd8;  // 1000
    localparam [3:0] OP_FCVT   = 4'd9;  // 1001
    localparam [3:0] OP_NOT    = 4'd10; // 1010
    localparam [3:0] OP_ADD    = 4'd11; // 1011
    localparam [3:0] OP_SUB    = 4'd12; // 1100
    localparam [3:0] OP_MUL_HI = 4'd13; // 1101
    localparam [3:0] OP_MUL_LO = 4'd14; // 1110
    localparam [3:0] OP_RSVD   = 4'd15; // 1111

    // ------------------------------------------------------------------------
    // Activity decode and operand isolation for inactive functional units
    // ------------------------------------------------------------------------
    wire        faddsub_active;
    wire        faddsub_sub;
    wire        fmul_active;
    wire        fdiv_active;
    wire        fcvt_active;
    wire        int_active;

    wire [31:0] faddsub_a;
    wire [31:0] faddsub_b;
    wire [31:0] fmul_a;
    wire [31:0] fmul_b;
    wire [31:0] fdiv_a;
    wire [31:0] fdiv_b;
    wire [31:0] fcvt_a;
    wire [31:0] int_a;
    wire [31:0] int_b;
    wire [3:0]  int_op;

    assign faddsub_active = (Operation == OP_FADD) || (Operation == OP_FSUB);
    assign faddsub_sub    = (Operation == OP_FSUB);
    assign fmul_active    = (Operation == OP_FMUL);
    assign fdiv_active    = (Operation == OP_FDIV);
    assign fcvt_active    = (Operation == OP_FCVT);
    assign int_active     = (Operation == OP_OR)     || (Operation == OP_AND) ||
                            (Operation == OP_XOR)    || (Operation == OP_SLL) ||
                            (Operation == OP_SRA)    || (Operation == OP_NOT) ||
                            (Operation == OP_ADD)    || (Operation == OP_SUB) ||
                            (Operation == OP_MUL_HI) || (Operation == OP_MUL_LO);

    assign faddsub_a = faddsub_active ? a_operand : 32'd0;
    assign faddsub_b = faddsub_active ? b_operand : 32'd0;
    assign fmul_a    = fmul_active    ? a_operand : 32'd0;
    assign fmul_b    = fmul_active    ? b_operand : 32'd0;
    assign fdiv_a    = fdiv_active    ? a_operand : 32'd0;
    assign fdiv_b    = fdiv_active    ? b_operand : 32'd0;
    assign fcvt_a    = fcvt_active    ? a_operand : 32'd0;
    assign int_a     = int_active     ? a_operand : 32'd0;
    assign int_b     = int_active     ? b_operand : 32'd0;
    assign int_op    = int_active     ? Operation : OP_RSVD;

    // ------------------------------------------------------------------------
    // Submodule output buses
    // ------------------------------------------------------------------------
    wire [31:0] faddsub_res;
    wire        faddsub_exc;
    wire        faddsub_ovf;
    wire        faddsub_unf;

    wire [31:0] fmul_res;
    wire        fmul_exc;
    wire        fmul_ovf;
    wire        fmul_unf;

    wire [31:0] fdiv_res;
    wire        fdiv_exc;
    wire        fdiv_ovf;
    wire        fdiv_unf;

    wire [31:0] fcvt_res;
    wire        fcvt_exc;
    wire        fcvt_ovf;
    wire        fcvt_unf;

    wire [31:0] int_res;
    wire        int_exc;
    wire        int_ovf;
    wire        int_unf;

    // ------------------------------------------------------------------------
    // Reused standalone arithmetic module instances
    // ------------------------------------------------------------------------
    fp32_add_sub u_fp32_add_sub (
        .a_operand (faddsub_a),
        .b_operand (faddsub_b),
        .sub       (faddsub_sub),
        .result    (faddsub_res),
        .Exception (faddsub_exc),
        .Overflow  (faddsub_ovf),
        .Underflow (faddsub_unf)
    );

    fp32_mul u_fp32_mul (
        .a_operand (fmul_a),
        .b_operand (fmul_b),
        .result    (fmul_res),
        .Exception (fmul_exc),
        .Overflow  (fmul_ovf),
        .Underflow (fmul_unf)
    );

    fp32_div u_fp32_div (
        .a_operand (fdiv_a),
        .b_operand (fdiv_b),
        .result    (fdiv_res),
        .Exception (fdiv_exc),
        .Overflow  (fdiv_ovf),
        .Underflow (fdiv_unf)
    );

    fp32_to_int32 u_fp32_to_int32 (
        .a_operand (fcvt_a),
        .result    (fcvt_res),
        .Exception (fcvt_exc),
        .Overflow  (fcvt_ovf),
        .Underflow (fcvt_unf)
    );

    integer_alu u_integer_alu (
        .a_operand  (int_a),
        .b_operand  (int_b),
        .Operation  (int_op),
        .ALU_Output (int_res),
        .Exception  (int_exc),
        .Overflow   (int_ovf),
        .Underflow  (int_unf)
    );

    // ------------------------------------------------------------------------
    // Output and flag multiplexer (complete defaults prevent stale flags/latches)
    // ------------------------------------------------------------------------
    always @(*) begin
        ALU_Output = 32'd0;
        Exception  = 1'b0;
        Overflow   = 1'b0;
        Underflow  = 1'b0;

        case (Operation)
            OP_FADD,
            OP_FSUB: begin
                ALU_Output = faddsub_res;
                Exception  = faddsub_exc;
                Overflow   = faddsub_ovf;
                Underflow  = faddsub_unf;
            end

            OP_FMUL: begin
                ALU_Output = fmul_res;
                Exception  = fmul_exc;
                Overflow   = fmul_ovf;
                Underflow  = fmul_unf;
            end

            OP_FDIV: begin
                ALU_Output = fdiv_res;
                Exception  = fdiv_exc;
                Overflow   = fdiv_ovf;
                Underflow  = fdiv_unf;
            end

            OP_FCVT: begin
                ALU_Output = fcvt_res;
                Exception  = fcvt_exc;
                Overflow   = fcvt_ovf;
                Underflow  = fcvt_unf;
            end

            OP_OR,
            OP_AND,
            OP_XOR,
            OP_SLL,
            OP_SRA,
            OP_NOT,
            OP_ADD,
            OP_SUB,
            OP_MUL_HI,
            OP_MUL_LO: begin
                ALU_Output = int_res;
                Exception  = int_exc;
                Overflow   = int_ovf;
                Underflow  = int_unf;
            end

            OP_RSVD: begin
                ALU_Output = 32'd0;
                Exception  = 1'b0;
                Overflow   = 1'b0;
                Underflow  = 1'b0;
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
