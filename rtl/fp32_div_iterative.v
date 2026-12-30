`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Module: fp32_div_iterative
// Project: Area-Oriented Iterative IEEE-754 binary32 Divider (Phase 5B.1)
// Inspired by: "Vector Accelerator Unit for Caravel", IEEE ESL 2023
//              (DOI: 10.1109/LES.2023.3267341)
//
// Description:
//   Synthesizable Verilog-2001 synchronous iterative IEEE-754 binary32
//   floating-point divider that reuses a SINGLE restoring division
//   compare-subtract-shift stage over 26 clock cycles instead of unrolling
//   all 26 stages combinationally (compare against rtl/fp32_div.v).
//
//   Does NOT instantiate or wrap rtl/fp32_div.v, and does NOT use '/'.
//
// Handshake & Interface Semantics:
//   - Single outstanding request (req_ready == (state_q == ST_IDLE)).
//   - Request accepted on posedge clk when (req_valid && req_ready).
//     Operands a_operand and b_operand are latched at acceptance; subsequent
//     input changes do not affect the in-progress division.
//   - Response presented when resp_valid == 1'b1. result, Exception,
//     Overflow, and Underflow remain strictly stable while resp_valid == 1
//     and resp_ready == 0 (backpressure).
//   - Response completes on posedge clk when (resp_valid && resp_ready).
//   - Active-high synchronous reset (rst) deterministically clears all
//     control registers, datapath state, and externally visible outputs,
//     aborting any in-progress operation or pending response and returning
//     the interface to idle (req_ready=1, resp_valid=0).
//
// Finite State Machine (3-bit encoding):
//   ST_IDLE     (3'd0): Waiting for request (req_ready=1, resp_valid=0).
//   ST_CLASSIFY (3'd1): Unpack & classify latched operands. Special cases
//                       (NaN, Inf/Inf, 0/0, Inf/fin, fin/Inf, fin/0, 0/fin)
//                       register result/flags immediately -> ST_RESP.
//                       Finite nonzero/nonzero -> ST_NORM.
//   ST_NORM     (3'd2): Normalize subnormal significands (LZC + shift),
//                       adjust biased exponents, pre-normalize quotient
//                       into [1.0, 2.0), initialize restoring divider
//                       registers (iter_q = 25) -> ST_DIV.
//   ST_DIV      (3'd3): Single restoring compare-subtract-shift stage
//                       executed for 26 cycles (iter_q: 25 down to 0).
//                       On iter_q == 0, captures exact remainder sticky
//                       bit -> ST_ROUND.
//   ST_ROUND    (3'd4): Single-step RNE rounding, overflow/underflow
//                       (tininess-after-rounding), result packing -> ST_RESP.
//   ST_RESP     (3'd5): Hold resp_valid=1 and outputs until resp_ready=1,
//                       then clear resp_valid -> ST_IDLE.
//
// Latency & Initiation Interval (from acceptance posedge to resp_valid=1):
//   - Special cases (NaN, Inf, 0) : latency =  2 cycles, II =  3 cycles
//   - Finite nonzero / nonzero    : latency = 30 cycles, II = 31 cycles
//
// Arithmetic Specification (identical to Phase 3E rtl/fp32_div.v):
//   - Rounding mode   : Round-to-Nearest, Ties-to-Even (RNE) ONLY.
//   - Canonical qNaN  : 32'h7FC0_0000 for invalid ops and any NaN input.
//   - Exception       : 1'b1 for sNaN, 0/0, Inf/Inf, or finite nonzero / 0
//                       (merged invalid-operation / divide-by-zero flag).
//   - Finite nz / 0   : signed Inf, Exception=1, Overflow=0.
//   - Overflow        : 1'b1 for finite arithmetic overflow (-> +/-Inf).
//   - Underflow       : 1'b1 for tiny inexact results AFTER rounding
//                       (IEEE-754 tininess-after-rounding policy).
//   - Full IEEE-754 compliance is NOT claimed.
// ============================================================================

module fp32_div_iterative (
    input  wire        clk,
    input  wire        rst,
    input  wire        req_valid,
    output wire        req_ready,
    input  wire [31:0] a_operand,
    input  wire [31:0] b_operand,
    output reg         resp_valid,
    input  wire        resp_ready,
    output reg  [31:0] result,
    output reg         Exception,
    output reg         Overflow,
    output reg         Underflow
);

    localparam [31:0] CANON_QNAN = 32'h7FC0_0000;

    // FSM states
    localparam [2:0] ST_IDLE     = 3'd0;
    localparam [2:0] ST_CLASSIFY = 3'd1;
    localparam [2:0] ST_NORM     = 3'd2;
    localparam [2:0] ST_DIV      = 3'd3;
    localparam [2:0] ST_ROUND    = 3'd4;
    localparam [2:0] ST_RESP     = 3'd5;

    // Sequential state and datapath registers
    reg [2:0]          state_q;
    reg [4:0]          iter_q;
    reg [31:0]         a_reg;
    reg [31:0]         b_reg;
    reg                sign_q;
    reg signed [10:0]  exp_q;
    reg [23:0]         b_norm_q;
    reg [25:0]         rem_q;
    reg [25:0]         q_q;
    reg                sticky_q;

    // Ready only when idle (strictly one outstanding request)
    assign req_ready = (state_q == ST_IDLE);

    // ------------------------------------------------------------------------
    // Combinational 24-bit leading-zero counter (shared helper function)
    // ------------------------------------------------------------------------
    function [4:0] calc_lzc24;
        input [23:0] val;
        begin
            if      (val[23]) calc_lzc24 = 5'd0;
            else if (val[22]) calc_lzc24 = 5'd1;
            else if (val[21]) calc_lzc24 = 5'd2;
            else if (val[20]) calc_lzc24 = 5'd3;
            else if (val[19]) calc_lzc24 = 5'd4;
            else if (val[18]) calc_lzc24 = 5'd5;
            else if (val[17]) calc_lzc24 = 5'd6;
            else if (val[16]) calc_lzc24 = 5'd7;
            else if (val[15]) calc_lzc24 = 5'd8;
            else if (val[14]) calc_lzc24 = 5'd9;
            else if (val[13]) calc_lzc24 = 5'd10;
            else if (val[12]) calc_lzc24 = 5'd11;
            else if (val[11]) calc_lzc24 = 5'd12;
            else if (val[10]) calc_lzc24 = 5'd13;
            else if (val[9])  calc_lzc24 = 5'd14;
            else if (val[8])  calc_lzc24 = 5'd15;
            else if (val[7])  calc_lzc24 = 5'd16;
            else if (val[6])  calc_lzc24 = 5'd17;
            else if (val[5])  calc_lzc24 = 5'd18;
            else if (val[4])  calc_lzc24 = 5'd19;
            else if (val[3])  calc_lzc24 = 5'd20;
            else if (val[2])  calc_lzc24 = 5'd21;
            else if (val[1])  calc_lzc24 = 5'd22;
            else if (val[0])  calc_lzc24 = 5'd23;
            else              calc_lzc24 = 5'd0;
        end
    endfunction

    // ------------------------------------------------------------------------
    // Stage 1: Operand unpacking & classification (from latched a_reg/b_reg)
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
    wire        is_special;

    assign a_sign     = a_reg[31];
    assign a_exp_raw  = a_reg[30:23];
    assign a_mant_raw = a_reg[22:0];
    assign a_is_zero  = (a_exp_raw == 8'd0) && (a_mant_raw == 23'd0);
    assign a_is_sub   = (a_exp_raw == 8'd0) && (a_mant_raw != 23'd0);
    assign a_is_inf   = (a_exp_raw == 8'hFF) && (a_mant_raw == 23'd0);
    assign a_is_nan   = (a_exp_raw == 8'hFF) && (a_mant_raw != 23'd0);
    assign a_is_snan  = a_is_nan && !a_mant_raw[22];
    assign a_sig_raw  = a_is_sub ? {1'b0, a_mant_raw} : {1'b1, a_mant_raw};

    assign b_sign     = b_reg[31];
    assign b_exp_raw  = b_reg[30:23];
    assign b_mant_raw = b_reg[22:0];
    assign b_is_zero  = (b_exp_raw == 8'd0) && (b_mant_raw == 23'd0);
    assign b_is_sub   = (b_exp_raw == 8'd0) && (b_mant_raw != 23'd0);
    assign b_is_inf   = (b_exp_raw == 8'hFF) && (b_mant_raw == 23'd0);
    assign b_is_nan   = (b_exp_raw == 8'hFF) && (b_mant_raw != 23'd0);
    assign b_is_snan  = b_is_nan && !b_mant_raw[22];
    assign b_sig_raw  = b_is_sub ? {1'b0, b_mant_raw} : {1'b1, b_mant_raw};

    assign res_sign   = a_sign ^ b_sign;
    assign is_special = a_is_nan || b_is_nan || a_is_inf || b_is_inf ||
                        a_is_zero || b_is_zero;

    reg [31:0] spec_result;
    reg        spec_exc;

    always @(*) begin
        spec_result = 32'd0;
        spec_exc    = 1'b0;

        if (a_is_nan || b_is_nan) begin
            spec_result = CANON_QNAN;
            spec_exc    = a_is_snan || b_is_snan;
        end else if ((a_is_inf && b_is_inf) || (a_is_zero && b_is_zero)) begin
            spec_result = CANON_QNAN;
            spec_exc    = 1'b1;
        end else if (a_is_inf) begin
            spec_result = {res_sign, 8'hFF, 23'd0};
        end else if (b_is_inf) begin
            spec_result = {res_sign, 31'd0};
        end else if (b_is_zero) begin
            // Finite nonzero / 0: signed Inf, Exception = 1, Overflow = 0
            spec_result = {res_sign, 8'hFF, 23'd0};
            spec_exc    = 1'b1;
        end else if (a_is_zero) begin
            spec_result = {res_sign, 31'd0};
        end
    end

    // ------------------------------------------------------------------------
    // Stage 2: Subnormal normalization & exponent / dividend initialization
    // ------------------------------------------------------------------------
    wire [4:0]         a_lzc;
    wire [4:0]         b_lzc;
    wire [23:0]        a_norm;
    wire [23:0]        b_norm;
    wire signed [10:0] a_exp_norm;
    wire signed [10:0] b_exp_norm;
    wire               a_ge_b;
    wire [24:0]        num_init;
    wire signed [10:0] exp_init;

    assign a_lzc      = calc_lzc24(a_sig_raw);
    assign b_lzc      = calc_lzc24(b_sig_raw);
    assign a_norm     = a_sig_raw << a_lzc;
    assign b_norm     = b_sig_raw << b_lzc;
    assign a_exp_norm = a_is_sub ? (11'sd1 - $signed({6'b000000, a_lzc}))
                                 : $signed({3'b000, a_exp_raw});
    assign b_exp_norm = b_is_sub ? (11'sd1 - $signed({6'b000000, b_lzc}))
                                 : $signed({3'b000, b_exp_raw});
    assign a_ge_b     = (a_norm >= b_norm);
    assign num_init   = a_ge_b ? {1'b0, a_norm} : {a_norm, 1'b0};
    assign exp_init   = a_exp_norm - b_exp_norm + (a_ge_b ? 11'sd127 : 11'sd126);

    // ------------------------------------------------------------------------
    // Stage 3: Single restoring division compare-subtract-shift stage
    //   Reused across 26 cycles (iter_q = 25 down to 0).
    //   Using a 27-bit subtraction derives both rem >= div_b (borrow == 0)
    //   and the subtracted remainder from a single subtractor.
    // ------------------------------------------------------------------------
    wire [26:0] rem_diff;
    wire        q_bit;
    wire [25:0] rem_after_sub;
    wire [25:0] q_next;

    assign rem_diff      = {1'b0, rem_q} - {3'b000, b_norm_q};
    assign q_bit         = ~rem_diff[26];
    assign rem_after_sub = q_bit ? rem_diff[25:0] : rem_q;
    assign q_next        = {q_q[24:0], q_bit};

    // ------------------------------------------------------------------------
    // Stage 4: Single-step RNE rounding & finite result packing
    // ------------------------------------------------------------------------
    reg               norm_g;
    reg               norm_r;
    reg               norm_s;
    reg               norm_round_up;
    reg [24:0]        norm_rounded;
    reg signed [10:0] exp_final;

    reg signed [10:0] sub_shift;
    reg [52:0]        sub_wide;
    reg [23:0]        sub_sig;
    reg               sub_g;
    reg               sub_r;
    reg               sub_s;
    reg               sub_inexact;
    reg               sub_round_up;
    reg [23:0]        sub_rounded;
    reg               tiny_after_round;

    reg [31:0]        fin_result;
    reg               fin_ovf;
    reg               fin_unf;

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
            norm_g        = q_q[1];
            norm_r        = q_q[0];
            norm_s        = sticky_q;
            norm_round_up = norm_g & (norm_r | norm_s | q_q[2]);
            norm_rounded  = {1'b0, q_q[25:2]} + {24'd0, norm_round_up};

            if (norm_rounded[24:23] == 2'b10) begin
                exp_final = exp_q + 11'sd1;
            end else begin
                exp_final = exp_q;
            end

            if (exp_final >= 11'sd255) begin
                fin_result = {sign_q, 8'hFF, 23'd0};
                fin_ovf    = 1'b1;
            end else begin
                fin_result = {sign_q, exp_final[7:0], norm_rounded[22:0]};
            end
        end else begin
            // Subnormal / underflow path (single shift + single RNE rounding)
            sub_shift = 11'sd1 - exp_q;

            // Tininess-after-rounding policy matching Phase 3E fp32_div.v
            tiny_after_round = !((exp_q == 11'sd0) && (q_q[25:1] == 25'h1FF_FFFF));

            if (sub_shift >= 11'sd26) begin
                sub_sig = 24'd0;
                sub_g   = 1'b0;
                sub_r   = 1'b0;
                sub_s   = (|q_q) | sticky_q;
            end else begin
                sub_wide = {q_q, 27'd0} >> sub_shift[4:0];
                sub_sig  = sub_wide[52:29];
                sub_g    = sub_wide[28];
                sub_r    = sub_wide[27];
                sub_s    = (|sub_wide[26:0]) | sticky_q;
            end

            sub_inexact  = sub_g | sub_r | sub_s;
            sub_round_up = sub_g & (sub_r | sub_s | sub_sig[0]);
            sub_rounded  = sub_sig + {23'd0, sub_round_up};

            if (sub_rounded[23]) begin
                fin_result = {sign_q, 8'd1, 23'd0};
            end else begin
                fin_result = {sign_q, 8'd0, sub_rounded[22:0]};
            end
            fin_unf = tiny_after_round & sub_inexact;
        end
    end

    // ------------------------------------------------------------------------
    // Sequential FSM control & register updates (synchronous active-high reset)
    // ------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            state_q    <= ST_IDLE;
            iter_q     <= 5'd0;
            a_reg      <= 32'd0;
            b_reg      <= 32'd0;
            sign_q     <= 1'b0;
            exp_q      <= 11'sd0;
            b_norm_q   <= 24'd0;
            rem_q      <= 26'd0;
            q_q        <= 26'd0;
            sticky_q   <= 1'b0;
            resp_valid <= 1'b0;
            result     <= 32'd0;
            Exception  <= 1'b0;
            Overflow   <= 1'b0;
            Underflow  <= 1'b0;
        end else begin
            case (state_q)
                ST_IDLE: begin
                    resp_valid <= 1'b0;
                    if (req_valid) begin
                        a_reg   <= a_operand;
                        b_reg   <= b_operand;
                        state_q <= ST_CLASSIFY;
                    end
                end

                ST_CLASSIFY: begin
                    if (is_special) begin
                        result     <= spec_result;
                        Exception  <= spec_exc;
                        Overflow   <= 1'b0;
                        Underflow  <= 1'b0;
                        resp_valid <= 1'b1;
                        state_q    <= ST_RESP;
                    end else begin
                        sign_q  <= res_sign;
                        state_q <= ST_NORM;
                    end
                end

                ST_NORM: begin
                    b_norm_q <= b_norm;
                    rem_q    <= {1'b0, num_init};
                    q_q      <= 26'd0;
                    exp_q    <= exp_init;
                    iter_q   <= 5'd25;
                    state_q  <= ST_DIV;
                end

                ST_DIV: begin
                    q_q <= q_next;
                    if (iter_q == 5'd0) begin
                        sticky_q <= (rem_after_sub != 26'd0);
                        state_q  <= ST_ROUND;
                    end else begin
                        rem_q  <= {rem_after_sub[24:0], 1'b0};
                        iter_q <= iter_q - 5'd1;
                    end
                end

                ST_ROUND: begin
                    result     <= fin_result;
                    Exception  <= 1'b0;
                    Overflow   <= fin_ovf;
                    Underflow  <= fin_unf;
                    resp_valid <= 1'b1;
                    state_q    <= ST_RESP;
                end

                ST_RESP: begin
                    if (resp_ready) begin
                        resp_valid <= 1'b0;
                        state_q    <= ST_IDLE;
                    end
                end

                default: begin
                    state_q    <= ST_IDLE;
                    resp_valid <= 1'b0;
                    result     <= 32'd0;
                    Exception  <= 1'b0;
                    Overflow   <= 1'b0;
                    Underflow  <= 1'b0;
                end
            endcase
        end
    end

endmodule

`default_nettype wire
