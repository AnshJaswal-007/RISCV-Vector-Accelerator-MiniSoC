`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Module: fp32_div
// Project: Enhanced Standalone IEEE-754 binary32 Divider (Phase 3E)
// Inspired by: "Vector Accelerator Unit for Caravel", IEEE ESL 2023
//              (DOI: 10.1109/LES.2023.3267341)
//
// Description:
//   Purely combinational, synthesizable Verilog-2001 IEEE-754 binary32
//   floating-point divider using a bounded 26-iteration restoring division
//   algorithm (explicit compare, subtract, shift stages; no '/' operator).
//   Supports subnormal inputs and outputs, single-step round-to-nearest
//   ties-to-even (RNE) with no double rounding, exact remainder sticky bit,
//   signed zero, infinity, and NaN handling.
//
// Rounding Mode & Compliance Note:
//   Only ONE rounding mode is implemented: Round-to-Nearest, Ties-to-Even (RNE).
//   The invalid-operation and divide-by-zero conditions are merged into the
//   single Exception flag. Full IEEE-754 compliance is NOT claimed.
//
// Chosen Flag Policies (Phase 3E):
//   - Canonical quiet NaN : 32'h7FC0_0000 (for invalid ops and any NaN input)
//   - Exception           : 1'b1 for signaling NaN (sNaN), 0/0, Inf/Inf, or
//                           finite nonzero / 0 (merged invalid/div-by-zero).
//   - Finite nonzero / 0  : returns signed Inf, Exception = 1, Overflow = 0.
//   - Overflow            : 1'b1 for finite arithmetic overflow (rounds to +/-Inf).
//   - Underflow           : 1'b1 for tiny inexact results AFTER rounding
//                           (same IEEE-754 tininess-after-rounding policy as fp32_mul).
//
// Area & Timing Limitation Note:
//   This module unrolls 26 sequential compare-subtract-shift restoring stages
//   combinationally. Expect significant combinational depth (critical path)
//   and higher gate count compared to add/sub or mul. Physical silicon area
//   and timing are NOT claimed here and must be measured via OpenLane/STA.
// ============================================================================

module fp32_div (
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
    wire [23:0] a_sig_raw;

    wire        b_sign;
    wire [7:0]  b_exp_raw;
    wire [22:0] b_mant_raw;
    wire        b_is_zero;
    wire        b_is_sub;
    wire        b_is_inf;
    wire        b_is_nan;
    wire        b_is_snan;
    wire [23:0] b_sig_raw;

    wire        res_sign;

    assign a_sign     = a_operand[31];
    assign a_exp_raw  = a_operand[30:23];
    assign a_mant_raw = a_operand[22:0];
    assign a_is_zero  = (a_exp_raw == 8'd0) && (a_mant_raw == 23'd0);
    assign a_is_sub   = (a_exp_raw == 8'd0) && (a_mant_raw != 23'd0);
    assign a_is_inf   = (a_exp_raw == 8'hFF) && (a_mant_raw == 23'd0);
    assign a_is_nan   = (a_exp_raw == 8'hFF) && (a_mant_raw != 23'd0);
    assign a_is_snan  = a_is_nan && !a_mant_raw[22];
    assign a_sig_raw  = a_is_sub ? {1'b0, a_mant_raw} : {1'b1, a_mant_raw};

    assign b_sign     = b_operand[31];
    assign b_exp_raw  = b_operand[30:23];
    assign b_mant_raw = b_operand[22:0];
    assign b_is_zero  = (b_exp_raw == 8'd0) && (b_mant_raw == 23'd0);
    assign b_is_sub   = (b_exp_raw == 8'd0) && (b_mant_raw != 23'd0);
    assign b_is_inf   = (b_exp_raw == 8'hFF) && (b_mant_raw == 23'd0);
    assign b_is_nan   = (b_exp_raw == 8'hFF) && (b_mant_raw != 23'd0);
    assign b_is_snan  = b_is_nan && !b_mant_raw[22];
    assign b_sig_raw  = b_is_sub ? {1'b0, b_mant_raw} : {1'b1, b_mant_raw};

    assign res_sign   = a_sign ^ b_sign;

    // ------------------------------------------------------------------------
    // 2. Normalize subnormal input operands (so bit 23 = 1 for both)
    // ------------------------------------------------------------------------
    reg [4:0] a_lzc;
    reg [4:0] b_lzc;

    always @(*) begin
        if      (a_sig_raw[23]) a_lzc = 5'd0;
        else if (a_sig_raw[22]) a_lzc = 5'd1;
        else if (a_sig_raw[21]) a_lzc = 5'd2;
        else if (a_sig_raw[20]) a_lzc = 5'd3;
        else if (a_sig_raw[19]) a_lzc = 5'd4;
        else if (a_sig_raw[18]) a_lzc = 5'd5;
        else if (a_sig_raw[17]) a_lzc = 5'd6;
        else if (a_sig_raw[16]) a_lzc = 5'd7;
        else if (a_sig_raw[15]) a_lzc = 5'd8;
        else if (a_sig_raw[14]) a_lzc = 5'd9;
        else if (a_sig_raw[13]) a_lzc = 5'd10;
        else if (a_sig_raw[12]) a_lzc = 5'd11;
        else if (a_sig_raw[11]) a_lzc = 5'd12;
        else if (a_sig_raw[10]) a_lzc = 5'd13;
        else if (a_sig_raw[9])  a_lzc = 5'd14;
        else if (a_sig_raw[8])  a_lzc = 5'd15;
        else if (a_sig_raw[7])  a_lzc = 5'd16;
        else if (a_sig_raw[6])  a_lzc = 5'd17;
        else if (a_sig_raw[5])  a_lzc = 5'd18;
        else if (a_sig_raw[4])  a_lzc = 5'd19;
        else if (a_sig_raw[3])  a_lzc = 5'd20;
        else if (a_sig_raw[2])  a_lzc = 5'd21;
        else if (a_sig_raw[1])  a_lzc = 5'd22;
        else if (a_sig_raw[0])  a_lzc = 5'd23;
        else                    a_lzc = 5'd0;
    end

    always @(*) begin
        if      (b_sig_raw[23]) b_lzc = 5'd0;
        else if (b_sig_raw[22]) b_lzc = 5'd1;
        else if (b_sig_raw[21]) b_lzc = 5'd2;
        else if (b_sig_raw[20]) b_lzc = 5'd3;
        else if (b_sig_raw[19]) b_lzc = 5'd4;
        else if (b_sig_raw[18]) b_lzc = 5'd5;
        else if (b_sig_raw[17]) b_lzc = 5'd6;
        else if (b_sig_raw[16]) b_lzc = 5'd7;
        else if (b_sig_raw[15]) b_lzc = 5'd8;
        else if (b_sig_raw[14]) b_lzc = 5'd9;
        else if (b_sig_raw[13]) b_lzc = 5'd10;
        else if (b_sig_raw[12]) b_lzc = 5'd11;
        else if (b_sig_raw[11]) b_lzc = 5'd12;
        else if (b_sig_raw[10]) b_lzc = 5'd13;
        else if (b_sig_raw[9])  b_lzc = 5'd14;
        else if (b_sig_raw[8])  b_lzc = 5'd15;
        else if (b_sig_raw[7])  b_lzc = 5'd16;
        else if (b_sig_raw[6])  b_lzc = 5'd17;
        else if (b_sig_raw[5])  b_lzc = 5'd18;
        else if (b_sig_raw[4])  b_lzc = 5'd19;
        else if (b_sig_raw[3])  b_lzc = 5'd20;
        else if (b_sig_raw[2])  b_lzc = 5'd21;
        else if (b_sig_raw[1])  b_lzc = 5'd22;
        else if (b_sig_raw[0])  b_lzc = 5'd23;
        else                    b_lzc = 5'd0;
    end

    wire [23:0]        a_norm;
    wire [23:0]        b_norm;
    wire signed [10:0] a_exp_norm;
    wire signed [10:0] b_exp_norm;

    assign a_norm     = a_sig_raw << a_lzc;
    assign b_norm     = b_sig_raw << b_lzc;
    assign a_exp_norm = a_is_sub ? (11'sd1 - $signed({6'b000000, a_lzc}))
                                 : $signed({3'b000, a_exp_raw});
    assign b_exp_norm = b_is_sub ? (11'sd1 - $signed({6'b000000, b_lzc}))
                                 : $signed({3'b000, b_exp_raw});

    // ------------------------------------------------------------------------
    // 3. Pre-normalize quotient into [1.0, 2.0) and adjust biased exponent
    // ------------------------------------------------------------------------
    wire               a_ge_b;
    wire [24:0]        num_init;
    wire signed [10:0] exp_q;

    assign a_ge_b   = (a_norm >= b_norm);
    assign num_init = a_ge_b ? {1'b0, a_norm} : {a_norm, 1'b0};
    assign exp_q    = a_exp_norm - b_exp_norm + (a_ge_b ? 11'sd127 : 11'sd126);

    // ------------------------------------------------------------------------
    // 4. Bounded 26-iteration restoring division (compare, subtract, shift)
    //    q_bits[25]    : integer bit (always 1)
    //    q_bits[24:2]  : 23 fraction bits
    //    q_bits[1]     : guard bit (G)
    //    q_bits[0]     : round bit (R)
    //    rem_sticky    : exact nonzero remainder indicator (S)
    // ------------------------------------------------------------------------
    wire [25:0] div_b;
    reg  [25:0] rem;
    reg  [25:0] q_bits;
    reg         rem_sticky;
    integer     i;

    assign div_b = {2'b00, b_norm};

    always @(*) begin
        rem        = {1'b0, num_init};
        q_bits     = 26'd0;
        rem_sticky = 1'b0;

        for (i = 25; i >= 0; i = i - 1) begin
            if (rem >= div_b) begin
                q_bits[i] = 1'b1;
                rem       = rem - div_b;
            end else begin
                q_bits[i] = 1'b0;
            end
            if (i > 0) begin
                rem = rem << 1;
            end
        end

        rem_sticky = (rem != 26'd0);
    end

    // ------------------------------------------------------------------------
    // 5. Single-step RNE rounding and finite result packing
    // ------------------------------------------------------------------------
    reg        norm_g;
    reg        norm_r;
    reg        norm_s;
    reg        norm_round_up;
    reg [24:0] norm_rounded;
    reg signed [10:0] exp_final;

    reg signed [10:0] sub_shift;
    reg [52:0] sub_wide; // {q_bits[25:0] [52:27], 27'd0 [26:0]}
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
        sub_wide         = 53'd0;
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

        if (exp_q >= 11'sd1) begin
            norm_g        = q_bits[1];
            norm_r        = q_bits[0];
            norm_s        = rem_sticky;
            norm_round_up = norm_g & (norm_r | norm_s | q_bits[2]);
            norm_rounded  = {1'b0, q_bits[25:2]} + {24'd0, norm_round_up};

            if (norm_rounded[24:23] == 2'b10) begin
                exp_final = exp_q + 11'sd1;
            end else begin
                exp_final = exp_q;
            end

            if (exp_final >= 11'sd255) begin
                fin_result = {res_sign, 8'hFF, 23'd0};
                fin_ovf    = 1'b1;
            end else begin
                fin_result = {res_sign, exp_final[7:0], norm_rounded[22:0]};
            end
        end else begin
            // Subnormal / underflow path (single shift + single RNE rounding)
            sub_shift = 11'sd1 - exp_q;

            // IEEE-754 tininess-after-rounding:
            // Unbounded 24-bit RNE rounding can only reach 2^-126 when
            // exp_q == 0 and q_bits[25:1] == 25'h1FF_FFFF (all 1s + G=1).
            tiny_after_round = !((exp_q == 11'sd0) && (q_bits[25:1] == 25'h1FF_FFFF));

            if (sub_shift >= 11'sd26) begin
                sub_sig = 24'd0;
                sub_g   = 1'b0;
                sub_r   = 1'b0;
                sub_s   = (|q_bits) | rem_sticky;
            end else begin
                sub_wide = {q_bits, 27'd0} >> sub_shift[4:0];
                sub_sig  = sub_wide[52:29];
                sub_g    = sub_wide[28];
                sub_r    = sub_wide[27];
                sub_s    = (|sub_wide[26:0]) | rem_sticky;
            end

            sub_inexact  = sub_g | sub_r | sub_s;
            sub_round_up = sub_g & (sub_r | sub_s | sub_sig[0]);
            sub_rounded  = sub_sig + {23'd0, sub_round_up};

            if (sub_rounded[23]) begin
                fin_result = {res_sign, 8'd1, 23'd0};
            end else begin
                fin_result = {res_sign, 8'd0, sub_rounded[22:0]};
            end
            fin_unf = tiny_after_round & sub_inexact;
        end
    end

    // ------------------------------------------------------------------------
    // 6. Special-case priority mux
    //    (NaN > Inf/Inf,0/0 > Inf/fin > fin/Inf > fin/0 > 0/fin > finite)
    // ------------------------------------------------------------------------
    always @(*) begin
        result    = 32'd0;
        Exception = 1'b0;
        Overflow  = 1'b0;
        Underflow = 1'b0;

        if (a_is_nan || b_is_nan) begin
            result    = CANON_QNAN;
            Exception = a_is_snan || b_is_snan;
        end else if ((a_is_inf && b_is_inf) || (a_is_zero && b_is_zero)) begin
            result    = CANON_QNAN;
            Exception = 1'b1;
        end else if (a_is_inf) begin
            result = {res_sign, 8'hFF, 23'd0};
        end else if (b_is_inf) begin
            result = {res_sign, 31'd0};
        end else if (b_is_zero) begin
            // Finite nonzero / 0: signed Inf, Exception = 1, Overflow = 0
            result    = {res_sign, 8'hFF, 23'd0};
            Exception = 1'b1;
            Overflow  = 1'b0;
        end else if (a_is_zero) begin
            result = {res_sign, 31'd0};
        end else begin
            result    = fin_result;
            Overflow  = fin_ovf;
            Underflow = fin_unf;
        end
    end

endmodule

`default_nettype wire
