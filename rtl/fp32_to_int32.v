`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Module: fp32_to_int32
// Project: Enhanced Standalone FP32-to-Signed-INT32 Converter (Phase 3D)
// Inspired by: "Vector Accelerator Unit for Caravel", IEEE ESL 2023
//              (DOI: 10.1109/LES.2023.3267341)
//
// Description:
//   Purely combinational, synthesizable Verilog-2001 converter from IEEE-754
//   binary32 floating-point to signed 32-bit two's-complement integer using
//   truncation toward zero (RTZ).
//
// Chosen Conversion Specification (Phase 3D):
//   NOTE: This is our project's chosen conversion specification and does NOT
//   claim complete IEEE-754 or RISC-V compliance.
//   - Rounding mode        : Truncation toward zero (RTZ).
//   - Output format        : Signed 32-bit two's-complement [-2^31, 2^31 - 1].
//   - Invalid conversion   : NaN, +/-Infinity, or truncated result outside
//                            [-2147483648, +2147483647] returns:
//                              result    = 32'h8000_0000
//                              Exception = 1'b1
//   - Valid conversions    : Including exact -2147483648 (32'hCF00_0000),
//                            return Exception = 1'b0.
//   - Overflow / Underflow : Always 1'b0 (invalid conversion uses Exception).
// ============================================================================

module fp32_to_int32 (
    input  wire [31:0] a_operand,
    output reg  [31:0] result,
    output reg         Exception,
    output reg         Overflow,
    output reg         Underflow
);

    localparam [31:0] INVALID_OUT = 32'h8000_0000;

    // ------------------------------------------------------------------------
    // 1. Unpack sign, exponent, fraction and classify
    // ------------------------------------------------------------------------
    wire        a_sign;
    wire [7:0]  a_exp;
    wire [22:0] a_mant;
    wire        is_zero;
    wire        is_sub;
    wire        is_inf_or_nan;
    wire [23:0] a_sig;

    assign a_sign        = a_operand[31];
    assign a_exp         = a_operand[30:23];
    assign a_mant        = a_operand[22:0];
    assign is_zero       = (a_exp == 8'd0) && (a_mant == 23'd0);
    assign is_sub        = (a_exp == 8'd0) && (a_mant != 23'd0);
    assign is_inf_or_nan = (a_exp == 8'hFF);
    assign a_sig         = {1'b1, a_mant};

    // ------------------------------------------------------------------------
    // 2. Shift, signed INT32 range check (before truncation), and pack
    //    Unbiased exponent: exp_unb = a_exp - 127
    //    - exp_unb < 0   (a_exp < 127) : magnitude < 1.0 -> truncates to 0
    //    - 0 <= exp_unb <= 23 (127..150): mag = a_sig >> (150 - a_exp)
    //    - 24 <= exp_unb <= 30 (151..157): mag = {8'd0, a_sig} << (a_exp - 150)
    //    - exp_unb == 31 (a_exp == 158): valid ONLY for exact -2^31 (0xCF00_0000)
    //    - exp_unb >= 32 (a_exp >= 159): always out of signed INT32 range
    // ------------------------------------------------------------------------
    reg [7:0]  rshift;
    reg [7:0]  lshift;
    reg [31:0] int_mag;

    always @(*) begin
        result    = 32'd0;
        Exception = 1'b0;
        Overflow  = 1'b0;
        Underflow = 1'b0;
        rshift    = 8'd0;
        lshift    = 8'd0;
        int_mag   = 32'd0;

        if (is_inf_or_nan) begin
            result    = INVALID_OUT;
            Exception = 1'b1;
        end else if (is_zero || is_sub || (a_exp < 8'd127)) begin
            // Zero (incl. -0), all subnormals, and normals with |x| < 1.0
            result    = 32'd0;
            Exception = 1'b0;
        end else if (a_exp <= 8'd150) begin
            // 0 <= unbiased_exp <= 23: right-shift discards fractional bits (RTZ)
            rshift  = 8'd150 - a_exp;
            int_mag = {8'd0, a_sig} >> rshift;
            result  = a_sign ? (~int_mag + 32'd1) : int_mag;
        end else if (a_exp <= 8'd157) begin
            // 24 <= unbiased_exp <= 30: exact integer in [2^24, 2^31 - 128]
            lshift  = a_exp - 8'd150;
            int_mag = {8'd0, a_sig} << lshift;
            result  = a_sign ? (~int_mag + 32'd1) : int_mag;
        end else if ((a_exp == 8'd158) && a_sign && (a_mant == 23'd0)) begin
            // Exact -2147483648 (32'hCF00_0000): VALID signed INT32_MIN
            result    = 32'h8000_0000;
            Exception = 1'b0;
        end else begin
            // +2^31 (0x4F00_0000), < -2^31 (0xCF00_0001+), or exp >= 159
            result    = INVALID_OUT;
            Exception = 1'b1;
        end
    end

endmodule

`default_nettype wire
