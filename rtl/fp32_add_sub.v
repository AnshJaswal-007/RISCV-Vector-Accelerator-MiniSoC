`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Module: fp32_add_sub
// Project: Enhanced Standalone IEEE-754 binary32 Add/Sub Unit (Phase 3B)
// Inspired by: "Vector Accelerator Unit for Caravel", IEEE ESL 2023
//              (DOI: 10.1109/LES.2023.3267341)
//
// Description:
//   Purely combinational, synthesizable Verilog-2001 floating-point binary32
//   adder/subtractor sharing a single datapath. Implements round-to-nearest,
//   ties-to-even (RNE) rounding, subnormal input and output support, exact
//   cancellation, signed-zero rules, and infinity/NaN handling.
//
// Rounding Mode & Compliance Note:
//   Only ONE rounding mode is implemented: Round-to-Nearest, Ties-to-Even (RNE).
//   Full IEEE-754 compliance is NOT claimed because alternate rounding modes,
//   separate Invalid / Divide-by-Zero / Inexact flags, and trapping are not
//   implemented.
//
// Chosen Flag Policies (Phase 3B):
//   - Canonical quiet NaN : 32'h7FC0_0000 (for invalid ops and any NaN input)
//   - Exception           : 1'b1 for invalid ops (+Inf + -Inf, Inf - Inf) and
//                           signaling NaN (sNaN) inputs; 1'b0 otherwise.
//   - Overflow            : 1'b1 for finite arithmetic overflow (result rounds
//                           to +/-Inf from finite operands); 1'b0 otherwise.
//   - Underflow           : 1'b1 for tiny inexact results AFTER rounding
//                           (unbounded rounded magnitude < 2^-126 AND inexact).
//                           Subnormals rounded up to 2^-126 (0x0080_0000) have
//                           Underflow = 0. Exact subnormal results have
//                           Underflow = 0.
//
// Signed-Zero Rules (RNE):
//   - (+0) + (+0) = +0
//   - (-0) + (-0) = -0
//   - (+0) + (-0) = +0   (and (-0) + (+0) = +0)
//   - x - x       = +0   for all finite x (including (-0) - (-0) = +0)
//
// Architecture (shared combinational datapath):
//   1. Unpack & classify A and B (zero, subnormal, normal, Inf, qNaN, sNaN)
//   2. Effective sign for B: b_eff_sign = b_sign ^ sub
//   3. Magnitude compare & swap so (exp_l, sig_l) >= (exp_s, sig_s)
//   4. Right-shift alignment of sig_s into 27-bit {24b sig, G, R, S} with sticky
//   5. Sign-aware 28-bit add or subtract (eff_sub = sign_l ^ sign_s)
//   6. Normalize (right by 1 on carry-out, left by min(lzc, exp_l-1) otherwise)
//   7. Round-to-nearest, ties-to-even (G, R, S)
//   8. Post-round carry / subnormal-to-normal / overflow / underflow pack
//   9. Special-case priority mux (NaN > Inf > zero > finite)
// ============================================================================

module fp32_add_sub (
    input  wire [31:0] a_operand,
    input  wire [31:0] b_operand,
    input  wire        sub,       // 0: a + b, 1: a - b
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

    wire        b_sign_raw;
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

    assign b_sign_raw = b_operand[31];
    assign b_sign     = b_sign_raw ^ sub;
    assign b_exp_raw  = b_operand[30:23];
    assign b_mant_raw = b_operand[22:0];
    assign b_is_zero  = (b_exp_raw == 8'd0) && (b_mant_raw == 23'd0);
    assign b_is_sub   = (b_exp_raw == 8'd0) && (b_mant_raw != 23'd0);
    assign b_is_inf   = (b_exp_raw == 8'hFF) && (b_mant_raw == 23'd0);
    assign b_is_nan   = (b_exp_raw == 8'hFF) && (b_mant_raw != 23'd0);
    assign b_is_snan  = b_is_nan && !b_mant_raw[22];
    assign b_exp      = b_is_sub ? 8'd1 : b_exp_raw;
    assign b_sig      = b_is_sub ? {1'b0, b_mant_raw} : {1'b1, b_mant_raw};

    // ------------------------------------------------------------------------
    // 2. Magnitude comparison and operand ordering (large >= small)
    // ------------------------------------------------------------------------
    wire        a_ge_b;
    wire        sign_l;
    wire        sign_s;
    wire [7:0]  exp_l;
    wire [7:0]  exp_s;
    wire [23:0] sig_l;
    wire [23:0] sig_s;
    wire        eff_sub;
    wire [7:0]  exp_diff;

    assign a_ge_b   = ({a_exp, a_sig} >= {b_exp, b_sig});
    assign sign_l   = a_ge_b ? a_sign : b_sign;
    assign sign_s   = a_ge_b ? b_sign : a_sign;
    assign exp_l    = a_ge_b ? a_exp  : b_exp;
    assign exp_s    = a_ge_b ? b_exp  : a_exp;
    assign sig_l    = a_ge_b ? a_sig  : b_sig;
    assign sig_s    = a_ge_b ? b_sig  : a_sig;
    assign eff_sub  = sign_l ^ sign_s;
    assign exp_diff = exp_l - exp_s;

    // ------------------------------------------------------------------------
    // 3. Significand alignment with sticky bit (27-bit: {24b sig, G, R, S})
    // ------------------------------------------------------------------------
    wire [26:0] aligned_l;
    reg  [26:0] aligned_s;
    reg  [53:0] align_shifted; // {27b kept, 27b shifted-out}

    assign aligned_l = {sig_l, 3'b000};

    always @(*) begin
        align_shifted = 54'd0;
        aligned_s     = 27'd0;
        if (exp_diff >= 8'd27) begin
            aligned_s = {26'd0, |sig_s};
        end else begin
            align_shifted = {sig_s, 3'b000, 27'd0} >> exp_diff[4:0];
            aligned_s     = {align_shifted[53:28], align_shifted[27] | (|align_shifted[26:0])};
        end
    end

    // ------------------------------------------------------------------------
    // 4. Sign-aware 28-bit addition / subtraction
    // ------------------------------------------------------------------------
    wire [27:0] sum_28;

    assign sum_28 = eff_sub
                  ? ({1'b0, aligned_l} - {1'b0, aligned_s})
                  : ({1'b0, aligned_l} + {1'b0, aligned_s});

    // ------------------------------------------------------------------------
    // 5. Leading-zero count on sum_28[26:0] (distance to bit 26)
    // ------------------------------------------------------------------------
    reg [4:0] lzc;

    always @(*) begin
        if      (sum_28[26]) lzc = 5'd0;
        else if (sum_28[25]) lzc = 5'd1;
        else if (sum_28[24]) lzc = 5'd2;
        else if (sum_28[23]) lzc = 5'd3;
        else if (sum_28[22]) lzc = 5'd4;
        else if (sum_28[21]) lzc = 5'd5;
        else if (sum_28[20]) lzc = 5'd6;
        else if (sum_28[19]) lzc = 5'd7;
        else if (sum_28[18]) lzc = 5'd8;
        else if (sum_28[17]) lzc = 5'd9;
        else if (sum_28[16]) lzc = 5'd10;
        else if (sum_28[15]) lzc = 5'd11;
        else if (sum_28[14]) lzc = 5'd12;
        else if (sum_28[13]) lzc = 5'd13;
        else if (sum_28[12]) lzc = 5'd14;
        else if (sum_28[11]) lzc = 5'd15;
        else if (sum_28[10]) lzc = 5'd16;
        else if (sum_28[9])  lzc = 5'd17;
        else if (sum_28[8])  lzc = 5'd18;
        else if (sum_28[7])  lzc = 5'd19;
        else if (sum_28[6])  lzc = 5'd20;
        else if (sum_28[5])  lzc = 5'd21;
        else if (sum_28[4])  lzc = 5'd22;
        else if (sum_28[3])  lzc = 5'd23;
        else if (sum_28[2])  lzc = 5'd24;
        else if (sum_28[1])  lzc = 5'd25;
        else if (sum_28[0])  lzc = 5'd26;
        else                 lzc = 5'd27;
    end

    // ------------------------------------------------------------------------
    // 6. Normalization, GRS rounding (RNE), and finite result packing
    // ------------------------------------------------------------------------
    reg [26:0] norm_sig;
    reg [8:0]  exp_norm;       // biased exponent (1..255)
    reg [7:0]  max_left_shift; // exp_l - 1 (keeps unbiased exp >= -126)
    reg [4:0]  shift_left;
    reg        guard_bit;
    reg        round_bit;
    reg        sticky_bit;
    reg        inexact;
    reg        round_up;
    reg [24:0] sig_rounded;
    reg [8:0]  exp_final;
    reg [31:0] fin_result;
    reg        fin_ovf;
    reg        fin_unf;

    always @(*) begin
        norm_sig       = 27'd0;
        exp_norm       = 9'd0;
        max_left_shift = 8'd0;
        shift_left     = 5'd0;
        guard_bit      = 1'b0;
        round_bit      = 1'b0;
        sticky_bit     = 1'b0;
        inexact        = 1'b0;
        round_up       = 1'b0;
        sig_rounded    = 25'd0;
        exp_final      = 9'd0;
        fin_result     = 32'd0;
        fin_ovf        = 1'b0;
        fin_unf        = 1'b0;

        if (sum_28 == 28'd0) begin
            // Exact cancellation under RNE produces +0.0
            fin_result = 32'h0000_0000;
            fin_ovf    = 1'b0;
            fin_unf    = 1'b0;
        end else begin
            // Normalize sum_28 into norm_sig[26:0] with biased exp_norm >= 1
            if (sum_28[27]) begin
                norm_sig = {sum_28[27:2], sum_28[1] | sum_28[0]};
                exp_norm = {1'b0, exp_l} + 9'd1;
            end else begin
                max_left_shift = exp_l - 8'd1;
                if ({3'd0, lzc} <= max_left_shift) begin
                    shift_left = lzc;
                end else begin
                    shift_left = max_left_shift[4:0];
                end
                norm_sig = sum_28[26:0] << shift_left;
                exp_norm = {1'b0, exp_l} - {4'd0, shift_left};
            end

            // Extract G, R, S and perform Round-to-Nearest, Ties-to-Even
            guard_bit  = norm_sig[2];
            round_bit  = norm_sig[1];
            sticky_bit = norm_sig[0];
            inexact    = guard_bit | round_bit | sticky_bit;
            round_up   = guard_bit & (round_bit | sticky_bit | norm_sig[3]);

            sig_rounded = {1'b0, norm_sig[26:3]} + {24'd0, round_up};

            // Pack result and compute Overflow / Underflow (tininess after rounding)
            if (norm_sig[26]) begin
                // Normal before rounding
                if (sig_rounded[24]) begin
                    exp_final = exp_norm + 9'd1;
                    if (exp_final >= 9'd255) begin
                        fin_result = {sign_l, 8'hFF, 23'd0};
                        fin_ovf    = 1'b1;
                    end else begin
                        fin_result = {sign_l, exp_final[7:0], 23'd0};
                    end
                end else begin
                    if (exp_norm >= 9'd255) begin
                        fin_result = {sign_l, 8'hFF, 23'd0};
                        fin_ovf    = 1'b1;
                    end else begin
                        fin_result = {sign_l, exp_norm[7:0], sig_rounded[22:0]};
                    end
                end
            end else begin
                // Subnormal before rounding (exp_norm == 1, representing 2^-126)
                if (sig_rounded[23]) begin
                    // Rounded up to smallest normal 2^-126: NOT tiny after rounding
                    fin_result = {sign_l, 8'd1, 23'd0};
                    fin_unf    = 1'b0;
                end else begin
                    // Still subnormal after rounding: tiny; Underflow iff inexact
                    fin_result = {sign_l, 8'd0, sig_rounded[22:0]};
                    fin_unf    = inexact;
                end
            end
        end
    end

    // ------------------------------------------------------------------------
    // 7. Special-case priority mux (NaN > Inf > zero > finite)
    // ------------------------------------------------------------------------
    always @(*) begin
        result    = 32'd0;
        Exception = 1'b0;
        Overflow  = 1'b0;
        Underflow = 1'b0;

        if (a_is_nan || b_is_nan) begin
            result    = CANON_QNAN;
            Exception = a_is_snan || b_is_snan;
        end else if (a_is_inf && b_is_inf) begin
            if (a_sign != b_sign) begin
                result    = CANON_QNAN;
                Exception = 1'b1;
            end else begin
                result    = {a_sign, 8'hFF, 23'd0};
            end
        end else if (a_is_inf) begin
            result = {a_sign, 8'hFF, 23'd0};
        end else if (b_is_inf) begin
            result = {b_sign, 8'hFF, 23'd0};
        end else if (a_is_zero && b_is_zero) begin
            // In RNE: (-0) + (-0) = -0; all other zero combos = +0
            result = {(a_sign & b_sign), 31'd0};
        end else if (a_is_zero) begin
            result = {b_sign, b_operand[30:0]};
        end else if (b_is_zero) begin
            result = {a_sign, a_operand[30:0]};
        end else begin
            result    = fin_result;
            Overflow  = fin_ovf;
            Underflow = fin_unf;
        end
    end

endmodule

`default_nettype wire
