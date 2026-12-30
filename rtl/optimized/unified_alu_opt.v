`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Module: unified_alu_opt
// Project: Optimized Single-Lane Unified ALU with Iterative FP32 Divider
//          (Phase 5B.2)
//
// Description:
//   Synthesizable Verilog-2001 valid/ready single-lane 32-bit unified ALU
//   reusing the existing verified arithmetic modules:
//     - fp32_add_sub        (rtl/fp32_add_sub.v)        -- shared add/sub
//     - fp32_mul            (rtl/fp32_mul.v)
//     - fp32_to_int32       (rtl/fp32_to_int32.v)
//     - integer_alu         (rtl/integer_alu.v)
//     - fp32_div_iterative  (rtl/fp32_div_iterative.v)  -- replaces fp32_div
//
//   Does NOT instantiate rtl/fp32_div.v.
//
// Reset Strategy:
//   Active-high synchronous reset (rst), consistent with fp32_div_iterative,
//   PicoRV32, and mini_soc_ram. Deterministically clears FSM state, latched
//   opcode, response valid, result, and all three arithmetic flags.
//
// Handshake & Latency (verified from VCD timestamps, 10 ns clock):
//   - Strictly one outstanding request per lane.
//   - Request accepted on posedge clk when (req_valid && req_ready).
//   - Elapsed clock periods from accept edge -> resp_valid=1 (inclusive edges
//     in parens; elapsed to completed handshake with resp_ready=1):
//       * Non-FDIV ops (0,1,3..15) :  0 elapsed ( 1 incl. edge; hs =  1 elapsed)
//       * Special FDIV (op=2)      :  2 elapsed ( 3 incl. edges; hs =  3 elapsed)
//       * Finite FDIV (op=2)       : 30 elapsed (31 incl. edges; hs = 31 elapsed)
//   - NOTE: tb_unified_alu_opt.v's `lat` counter reads pre-NBA global_cycle at
//     accept and post-NBA (#1) at resp_valid, so it displays +1 (= incl. edges).
//   - Outputs remain strictly stable while (resp_valid && !resp_ready).
// ============================================================================

module unified_alu_opt (
    input  wire        clk,
    input  wire        rst,
    input  wire        req_valid,
    output wire        req_ready,
    input  wire [31:0] a_operand,
    input  wire [31:0] b_operand,
    input  wire [3:0]  Operation,
    output reg         resp_valid,
    input  wire        resp_ready,
    output reg  [31:0] ALU_Output,
    output reg         Exception,
    output reg         Overflow,
    output reg         Underflow
);

    // Opcode assignments (exact match to baseline unified_alu)
    localparam [3:0] OP_FADD   = 4'd0;
    localparam [3:0] OP_FMUL   = 4'd1;
    localparam [3:0] OP_FDIV   = 4'd2;
    localparam [3:0] OP_FSUB   = 4'd3;
    localparam [3:0] OP_OR     = 4'd4;
    localparam [3:0] OP_AND    = 4'd5;
    localparam [3:0] OP_XOR    = 4'd6;
    localparam [3:0] OP_SLL    = 4'd7;
    localparam [3:0] OP_SRA    = 4'd8;
    localparam [3:0] OP_FCVT   = 4'd9;
    localparam [3:0] OP_NOT    = 4'd10;
    localparam [3:0] OP_ADD    = 4'd11;
    localparam [3:0] OP_SUB    = 4'd12;
    localparam [3:0] OP_MUL_HI = 4'd13;
    localparam [3:0] OP_MUL_LO = 4'd14;
    localparam [3:0] OP_RSVD   = 4'd15;

    // FSM states
    localparam [1:0] ST_IDLE     = 2'd0;
    localparam [1:0] ST_WAIT_DIV = 2'd1;
    localparam [1:0] ST_RESP     = 2'd2;

    reg [1:0] state_q;
    reg [3:0] op_latched_q;

    // Iterative divider handshake wires
    wire        div_req_valid;
    wire        div_req_ready;
    wire        div_resp_valid;
    wire        div_resp_ready;
    wire [31:0] div_res;
    wire        div_exc;
    wire        div_ovf;
    wire        div_unf;

    // Lane accepts only when IDLE and iterative divider is also ready
    assign req_ready      = (state_q == ST_IDLE) && div_req_ready;
    assign div_req_valid  = !rst && (state_q == ST_IDLE) && req_valid && (Operation == OP_FDIV);
    assign div_resp_ready = (state_q == ST_WAIT_DIV);

    // ------------------------------------------------------------------------
    // Activity decode and operand isolation for inactive combinational units
    // ------------------------------------------------------------------------
    wire        accept_fire;
    wire        faddsub_active;
    wire        faddsub_sub;
    wire        fmul_active;
    wire        fcvt_active;
    wire        int_active;
    wire        div_active;

    wire [31:0] faddsub_a;
    wire [31:0] faddsub_b;
    wire [31:0] fmul_a;
    wire [31:0] fmul_b;
    wire [31:0] fcvt_a;
    wire [31:0] int_a;
    wire [31:0] int_b;
    wire [3:0]  int_op;
    wire [31:0] div_a;
    wire [31:0] div_b;

    assign accept_fire    = !rst && req_valid && req_ready;
    assign faddsub_active = accept_fire && ((Operation == OP_FADD) || (Operation == OP_FSUB));
    assign faddsub_sub    = (Operation == OP_FSUB);
    assign fmul_active    = accept_fire && (Operation == OP_FMUL);
    assign fcvt_active    = accept_fire && (Operation == OP_FCVT);
    assign div_active     = accept_fire && (Operation == OP_FDIV);
    assign int_active     = accept_fire && (
                                (Operation == OP_OR)     || (Operation == OP_AND) ||
                                (Operation == OP_XOR)    || (Operation == OP_SLL) ||
                                (Operation == OP_SRA)    || (Operation == OP_NOT) ||
                                (Operation == OP_ADD)    || (Operation == OP_SUB) ||
                                (Operation == OP_MUL_HI) || (Operation == OP_MUL_LO)
                            );

    assign faddsub_a = faddsub_active ? a_operand : 32'd0;
    assign faddsub_b = faddsub_active ? b_operand : 32'd0;
    assign fmul_a    = fmul_active    ? a_operand : 32'd0;
    assign fmul_b    = fmul_active    ? b_operand : 32'd0;
    assign fcvt_a    = fcvt_active    ? a_operand : 32'd0;
    assign int_a     = int_active     ? a_operand : 32'd0;
    assign int_b     = int_active     ? b_operand : 32'd0;
    assign int_op    = int_active     ? Operation : OP_RSVD;
    assign div_a     = div_active     ? a_operand : 32'd0;
    assign div_b     = div_active     ? b_operand : 32'd0;

    // Submodule output buses
    wire [31:0] faddsub_res;
    wire        faddsub_exc, faddsub_ovf, faddsub_unf;
    wire [31:0] fmul_res;
    wire        fmul_exc, fmul_ovf, fmul_unf;
    wire [31:0] fcvt_res;
    wire        fcvt_exc, fcvt_ovf, fcvt_unf;
    wire [31:0] int_res;
    wire        int_exc, int_ovf, int_unf;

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

    fp32_div_iterative u_fp32_div_iter (
        .clk        (clk),
        .rst        (rst),
        .req_valid  (div_req_valid),
        .req_ready  (div_req_ready),
        .a_operand  (div_a),
        .b_operand  (div_b),
        .resp_valid (div_resp_valid),
        .resp_ready (div_resp_ready),
        .result     (div_res),
        .Exception  (div_exc),
        .Overflow   (div_ovf),
        .Underflow  (div_unf)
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

    // Combinational result/flag selection for non-FDIV operations
    reg [31:0] comb_res;
    reg        comb_exc;
    reg        comb_ovf;
    reg        comb_unf;

    always @(*) begin
        comb_res = 32'd0;
        comb_exc = 1'b0;
        comb_ovf = 1'b0;
        comb_unf = 1'b0;

        case (Operation)
            OP_FADD,
            OP_FSUB: begin
                comb_res = faddsub_res;
                comb_exc = faddsub_exc;
                comb_ovf = faddsub_ovf;
                comb_unf = faddsub_unf;
            end
            OP_FMUL: begin
                comb_res = fmul_res;
                comb_exc = fmul_exc;
                comb_ovf = fmul_ovf;
                comb_unf = fmul_unf;
            end
            OP_FCVT: begin
                comb_res = fcvt_res;
                comb_exc = fcvt_exc;
                comb_ovf = fcvt_ovf;
                comb_unf = fcvt_unf;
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
                comb_res = int_res;
                comb_exc = int_exc;
                comb_ovf = int_ovf;
                comb_unf = int_unf;
            end
            default: begin
                comb_res = 32'd0;
                comb_exc = 1'b0;
                comb_ovf = 1'b0;
                comb_unf = 1'b0;
            end
        endcase
    end

    // Sequential lane FSM (active-high synchronous reset)
    always @(posedge clk) begin
        if (rst) begin
            state_q      <= ST_IDLE;
            op_latched_q <= 4'd0;
            resp_valid   <= 1'b0;
            ALU_Output   <= 32'd0;
            Exception    <= 1'b0;
            Overflow     <= 1'b0;
            Underflow    <= 1'b0;
        end else begin
            case (state_q)
                ST_IDLE: begin
                    resp_valid <= 1'b0;
                    if (req_valid && div_req_ready) begin
                        op_latched_q <= Operation;
                        if (Operation == OP_FDIV) begin
                            // fp32_div_iterative accepts on this same posedge
                            state_q <= ST_WAIT_DIV;
                        end else begin
                            ALU_Output <= comb_res;
                            Exception  <= comb_exc;
                            Overflow   <= comb_ovf;
                            Underflow  <= comb_unf;
                            resp_valid <= 1'b1;
                            state_q    <= ST_RESP;
                        end
                    end
                end

                ST_WAIT_DIV: begin
                    if (div_resp_valid && (op_latched_q == OP_FDIV)) begin
                        ALU_Output <= div_res;
                        Exception  <= div_exc;
                        Overflow   <= div_ovf;
                        Underflow  <= div_unf;
                        resp_valid <= 1'b1;
                        state_q    <= ST_RESP;
                    end
                end

                ST_RESP: begin
                    if (resp_ready) begin
                        resp_valid <= 1'b0;
                        state_q    <= ST_IDLE;
                    end
                end

                default: begin
                    state_q      <= ST_IDLE;
                    op_latched_q <= 4'd0;
                    resp_valid   <= 1'b0;
                    ALU_Output   <= 32'd0;
                    Exception    <= 1'b0;
                    Overflow     <= 1'b0;
                    Underflow    <= 1'b0;
                end
            endcase
        end
    end

endmodule

`default_nettype wire
