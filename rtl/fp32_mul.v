`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Module: fp32_mul
// Project: Enhanced Standalone IEEE-754 binary32 Multiplier (Phase 3C)
// Inspired by: "Vector Accelerator Unit for Caravel", IEEE ESL 2023
//              (DOI: 10.1109/LES.2023.3267341)
//
// Description:
//   Purely combinational, synthesizable Verilog-2001 IEEE-754 binary32
//   floating-point multiplier with a SINGLE final rounding step (no double
//   rounding), round-to-nearest ties-to-even (RNE), full subnormal input and
//   output support, exact signed zero, infinity, and NaN handling.
//
// Rounding Mode & Compliance Note:
//   Only ONE rounding mode is implemented: Round-to-Nearest, Ties-to-Even (RNE).
//   Full IEEE-754 compliance is NOT claimed because alternate rounding modes,
//   separate Invalid / Inexact flags, and trapping are not implemented.
//
// Chosen Flag Policies (matches Phase 3B):
//   - Canonical quiet NaN : 32'h7FC0_0000 (for invalid ops and any NaN input)
//   - Exception           : 1'b1 for signaling NaN (sNaN) inputs or invalid
//                           operations (Inf * 0, 0 * Inf); 1'b0 otherwise.
//   - Overflow            : 1'b1 for finite arithmetic overflow (result rounds
//                           to +/-Inf from finite operands); 1'b0 otherwise.
//   - Underflow           : 1'b1 for tiny inexact results AFTER rounding
//                           (unbounded rounded magnitude < 2^-126 AND inexact).
//
// Architecture (purely combinational, no double rounding):
//   1. Unpack & classify A and B (zero, subnormal, normal, Inf, qNaN, sNaN)
//   2. Sign calculation: res_sign = a_sign ^ b_sign
//   3. Full 24x24 -> 48-bit unsigned significand multiplication
//   4. Leading-zero count on 48-bit product -> normalized prod_norm (bit 47=1)
//      Signed exponent: exp_norm = a_exp + b_exp - 126 - lzc
//   5. Single final RNE rounding step:
//      - Normal path (exp_norm >= 1): G=prod_norm[23], R=prod_norm[22],
//        S=|prod_norm[21:0]; handle rounding carry-out & exp >= 255 overflow.
//      - Subnormal path (exp_norm <= 0): shift 74-bit {prod_norm, 26'd0} right
//        by sub_shift = 1 - exp_norm in ONE step (zero lost bits for shift<=25,
//        no double rounding); check tininess-after-rounding for Underflow.
//   6. Special-case priority mux (NaN > Inf*0 > Inf > Zero > Finite)
// ============================================================================

module fp32_mul (
    input  wire [31:0] a_operand,
    input  wire [31:0] b_operand,
    output reg  [31:0] result,
    output reg         Exception,
    output reg         Overflow,
    output reg         Underflow
);

    localparam [31:0] CANON_QNAN = 32'h7FC0_0000;

    // ------------------------------------------------------------------------
    // 1. Operand unpacking and classification
    // ------------------------------------------------------------------------
    wire        a_sign;
    wire [7:0]  a_exp_raw;
    wire [22:0] a_mant_raw;
    wire        a_is_zero;
    wire        a_is_sub;
    wire        a_is_inf;
    wire        a_is_nan;
    wire        a_is_snan;
    wire [7:0]  a_exp;
    wire [23:0] a_sig;

    wire        b_sign;
    wire [7:0]  b_exp_raw;
    wire [22:0] b_mant_raw;
    wire        b_is_zero;
    wire        b_is_sub;
    wire        b_is_inf;
    wire        b_is_nan;
    wire        b_is_snan;
    wire [7:0]  b_exp;
    wire [23:0] b_sig;

    wire        res_sign;

    assign a_sign     = a_operand[31];
    assign a_exp_raw  = a_operand[30:23];
    assign a_mant_raw = a_operand[22:0];
    assign a_is_zero  = (a_exp_raw == 8'd0) && (a_mant_raw == 23'd0);
    assign a_is_sub   = (a_exp_raw == 8'd0) && (a_mant_raw != 23'd0);
    assign a_is_inf   = (a_exp_raw == 8'hFF) && (a_mant_raw == 23'd0);
    assign a_is_nan   = (a_exp_raw == 8'hFF) && (a_mant_raw != 23'd0);
    assign a_is_snan  = a_is_nan && !a_mant_raw[22];
    assign a_exp      = a_is_sub ? 8'd1 : a_exp_raw;
    assign a_sig      = a_is_sub ? {1'b0, a_mant_raw} : {1'b1, a_mant_raw};

    assign b_sign     = b_operand[31];
    assign b_exp_raw  = b_operand[30:23];
    assign b_mant_raw = b_operand[22:0];
    assign b_is_zero  = (b_exp_raw == 8'd0) && (b_mant_raw == 23'd0);
    assign b_is_sub   = (b_exp_raw == 8'd0) && (b_mant_raw != 23'd0);
    assign b_is_inf   = (b_exp_raw == 8'hFF) && (b_mant_raw == 23'd0);
    assign b_is_nan   = (b_exp_raw == 8'hFF) && (b_mant_raw != 23'd0);
    assign b_is_snan  = b_is_nan && !b_mant_raw[22];
    assign b_exp      = b_is_sub ? 8'd1 : b_exp_raw;
    assign b_sig      = b_is_sub ? {1'b0, b_mant_raw} : {1'b1, b_mant_raw};

    assign res_sign   = a_sign ^ b_sign;

    // ------------------------------------------------------------------------
    // 2. Full 24x24 -> 48-bit unsigned significand multiplication
    // ------------------------------------------------------------------------
    wire [47:0] prod;
    assign prod = {24'd0, a_sig} * {24'd0, b_sig};

    // ------------------------------------------------------------------------
    // 3. Leading-zero count on prod[47:0] (distance to bit 47)
    // ------------------------------------------------------------------------
    reg [5:0] lzc;

    always @(*) begin
        if      (prod[47]) lzc = 6'd0;
        else if (prod[46]) lzc = 6'd1;
        else if (prod[45]) lzc = 6'd2;
        else if (prod[44]) lzc = 6'd3;
        else if (prod[43]) lzc = 6'd4;
        else if (prod[42]) lzc = 6'd5;
        else if (prod[41]) lzc = 6'd6;
        else if (prod[40]) lzc = 6'd7;
        else if (prod[39]) lzc = 6'd8;
        else if (prod[38]) lzc = 6'd9;
        else if (prod[37]) lzc = 6'd10;
        else if (prod[36]) lzc = 6'd11;
        else if (prod[35]) lzc = 6'd12;
        else if (prod[34]) lzc = 6'd13;
        else if (prod[33]) lzc = 6'd14;
        else if (prod[32]) lzc = 6'd15;
        else if (prod[31]) lzc = 6'd16;
        else if (prod[30]) lzc = 6'd17;
        else if (prod[29]) lzc = 6'd18;
        else if (prod[28]) lzc = 6'd19;
        else if (prod[27]) lzc = 6'd20;
        else if (prod[26]) lzc = 6'd21;
        else if (prod[25]) lzc = 6'd22;
        else if (prod[24]) lzc = 6'd23;
        else if (prod[23]) lzc = 6'd24;
        else if (prod[22]) lzc = 6'd25;
        else if (prod[21]) lzc = 6'd26;
        else if (prod[20]) lzc = 6'd27;
        else if (prod[19]) lzc = 6'd28;
        else if (prod[18]) lzc = 6'd29;
        else if (prod[17]) lzc = 6'd30;
        else if (prod[16]) lzc = 6'd31;
        else if (prod[15]) lzc = 6'd32;
        else if (prod[14]) lzc = 6'd33;
        else if (prod[13]) lzc = 6'd34;
        else if (prod[12]) lzc = 6'd35;
        else if (prod[11]) lzc = 6'd36;
        else if (prod[10]) lzc = 6'd37;
        else if (prod[9])  lzc = 6'd38;
        else if (prod[8])  lzc = 6'd39;
        else if (prod[7])  lzc = 6'd40;
        else if (prod[6])  lzc = 6'd41;
        else if (prod[5])  lzc = 6'd42;
        else if (prod[4])  lzc = 6'd43;
        else if (prod[3])  lzc = 6'd44;
        else if (prod[2])  lzc = 6'd45;
        else if (prod[1])  lzc = 6'd46;
        else if (prod[0])  lzc = 6'd47;
        else               lzc = 6'd48;
    end

    // ------------------------------------------------------------------------
    // 4. Normalize, single-step RNE rounding, and finite result packing
    // ------------------------------------------------------------------------
    wire [47:0]        prod_norm;
    wire signed [10:0] exp_norm;

    assign prod_norm = prod << lzc;
    // Biased exponent: (a_exp - 127) + (b_exp - 127) + 1 - lzc + 127
    //                = a_exp + b_exp - 126 - lzc
    assign exp_norm  = $signed({3'b000, a_exp})
                     + $signed({3'b000, b_exp})
                     - 11'sd126
                     - $signed({5'b00000, lzc});

    reg        norm_g;
    reg        norm_r;
    reg        norm_s;
    reg        norm_round_up;
    reg [24:0] norm_rounded;
    reg signed [10:0] exp_final;

    reg signed [10:0] sub_shift;
    reg [73:0] sub_wide; // {24b sig [73:50], G[49], R[48], S tail [47:0]}
    reg [23:0] sub_sig;
    reg        sub_g;
    reg        sub_r;
    reg        sub_s;
    reg        sub_inexact;
    reg        sub_round_up;
    reg [23:0] sub_rounded;
    reg        tiny_after_round;

    reg [31:0] fin_result;
    reg        fin_ovf;
    reg        fin_unf;

    always @(*) begin
        norm_g           = 1'b0;
        norm_r           = 1'b0;
        norm_s           = 1'b0;
        norm_round_up    = 1'b0;
        norm_rounded     = 25'd0;
        exp_final        = 11'sd0;

        sub_shift        = 11'sd0;
        sub_wide         = 74'd0;
        sub_sig          = 24'd0;
        sub_g            = 1'b0;
        sub_r            = 1'b0;
        sub_s            = 1'b0;
        sub_inexact      = 1'b0;
        sub_round_up     = 1'b0;
        sub_rounded      = 24'd0;
        tiny_after_round = 1'b0;

        fin_result       = 32'd0;
        fin_ovf          = 1'b0;
        fin_unf          = 1'b0;

        if (exp_norm >= 11'sd1) begin
            // Normal / overflow path (single RNE rounding step)
            norm_g        = prod_norm[23];
            norm_r        = prod_norm[22];
            norm_s        = |prod_norm[21:0];
            norm_round_up = norm_g & (norm_r | norm_s | prod_norm[24]);
            norm_rounded  = {1'b0, prod_norm[47:24]} + {24'd0, norm_round_up};

            if (norm_rounded[24:23] == 2'b10) begin
                exp_final = exp_norm + 11'sd1;
            end else begin
                exp_final = exp_norm;
            end

            if (exp_final >= 11'sd255) begin
                fin_result = {res_sign, 8'hFF, 23'd0};
                fin_ovf    = 1'b1;
            end else begin
                fin_result = {res_sign, exp_final[7:0], norm_rounded[22:0]};
            end
        end else begin
            // Subnormal / underflow path (single shift + single RNE rounding)
            sub_shift = 11'sd1 - exp_norm;

            // IEEE-754 tininess-after-rounding:
            // Unbounded 24-bit RNE rounding can only reach 2^-126 when
            // exp_norm == 0 and prod_norm[47:23] == 25'h1FF_FFFF (all 1s + G=1).
            tiny_after_round = !((exp_norm == 11'sd0) && (prod_norm[47:23] == 25'h1FF_FFFF));

            if (sub_shift >= 11'sd26) begin
                // All bits fall strictly below round bit -> sticky = 1 (prod != 0)
                sub_sig = 24'd0;
                sub_g   = 1'b0;
                sub_r   = 1'b0;
                sub_s   = |prod_norm;
            end else begin
                sub_wide = {prod_norm, 26'd0} >> sub_shift[4:0];
                sub_sig  = sub_wide[73:50];
                sub_g    = sub_wide[49];
                sub_r    = sub_wide[48];
                sub_s    = |sub_wide[47:0];
            end

            sub_inexact  = sub_g | sub_r | sub_s;
            sub_round_up = sub_g & (sub_r | sub_s | sub_sig[0]);
            sub_rounded  = sub_sig + {23'd0, sub_round_up};

            if (sub_rounded[23]) begin
                // Rounded up to smallest normal 2^-126 (0x0080_0000)
                fin_result = {res_sign, 8'd1, 23'd0};
            end else begin
                // Subnormal or signed zero
                fin_result = {res_sign, 8'd0, sub_rounded[22:0]};
            end
            fin_unf = tiny_after_round & sub_inexact;
        end
    end

    // ------------------------------------------------------------------------
    // 5. Special-case priority mux (NaN > Inf*0 > Inf > Zero > Finite)
    // ------------------------------------------------------------------------
    always @(*) begin
        result    = 32'd0;
        Exception = 1'b0;
        Overflow  = 1'b0;
        Underflow = 1'b0;

        if (a_is_nan || b_is_nan) begin
            result    = CANON_QNAN;
            Exception = a_is_snan || b_is_snan;
        end else if ((a_is_inf && b_is_zero) || (b_is_inf && a_is_zero)) begin
            result    = CANON_QNAN;
            Exception = 1'b1;
        end else if (a_is_inf || b_is_inf) begin
            result = {res_sign, 8'hFF, 23'd0};
        end else if (a_is_zero || b_is_zero) begin
            result = {res_sign, 31'd0};
        end else begin
            result    = fin_result;
            Overflow  = fin_ovf;
            Underflow = fin_unf;
        end
    end

endmodule

`default_nettype wire
