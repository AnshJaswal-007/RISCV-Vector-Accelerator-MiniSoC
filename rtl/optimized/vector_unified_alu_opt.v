`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Module: vector_unified_alu_opt
// Project: Optimized 4-Lane 128-bit Unified SIMD Vector Accelerator
//          with Per-Lane Iterative FP32 Dividers (Phase 5B.2)
//
// Description:
//   Instantiates four independent unified_alu_opt lanes using a Verilog-2001
//   generate loop (preserving true 4-lane parallelism and all 16 opcodes).
//   Handles mixed-latency FDIV completions where special-case lanes finish
//   before finite-division lanes:
//     - Each lane response is captured independently into per-lane buffers.
//     - A 4-bit completion bitmap (done_mask_q) tracks completed lanes using
//       combinational next_done_mask aggregation so simultaneous completions
//       never lose bits.
//     - One atomic 128-bit vector result and 4-bit flag bitmaps are published
//       only when all four lanes have completed.
//
// Lane Mapping:
//   Lane 0 (gen_lane[0].u_alu): [31:0]   / bit 0 of Exception/Overflow/Underflow
//   Lane 1 (gen_lane[1].u_alu): [63:32]  / bit 1 of Exception/Overflow/Underflow
//   Lane 2 (gen_lane[2].u_alu): [95:64]  / bit 2 of Exception/Overflow/Underflow
//   Lane 3 (gen_lane[3].u_alu): [127:96] / bit 3 of Exception/Overflow/Underflow
//
// Reset Strategy:
//   Active-high synchronous reset (rst). Clears both 128-bit operand registers,
//   completion bitmap, per-lane buffers, FSM state, resp_valid, ALU_Output,
//   and all flag outputs deterministically.
//
// Control Semantics:
//   - Operand loads (iCE=1) are accepted only in ST_IDLE when !exec_valid,
//     preventing external operand mutation from corrupting an active exec.
//   - Execution accepted when (exec_valid && exec_ready), dispatching all
//     four lanes simultaneously on the same posedge clk.
//   - Complete response held stable while (resp_valid && !resp_ready).
//
// Latency (verified from VCD timestamps, 10 ns clock; elapsed clock periods
// from exec acceptance posedge -> resp_valid=1; inclusive edges in parens;
// elapsed to completed handshake with resp_ready=1):
//   - Non-FDIV ops       :  1 elapsed ( 2 incl. edges; hs =  2 elapsed)
//   - Special-only FDIV  :  3 elapsed ( 4 incl. edges; hs =  4 elapsed)
//   - Finite / mixed FDIV: 31 elapsed (32 incl. edges; hs = 32 elapsed)
// NOTE: tb_vector_unified_alu_opt.v's `lat` counter reads pre-NBA global_cycle
// at accept and post-NBA (#1) at resp_valid, so it displays +1 (= incl. edges).
// ============================================================================

module vector_unified_alu_opt (
    input  wire         clk,
    input  wire         rst,

    // Operand register load port
    input  wire         iCE,
    input  wire         i_operand_sel, // 1=load A, 0=load B
    input  wire [127:0] operand,
    input  wire [3:0]   Operation,

    // Vector execution request/response handshake
    input  wire         exec_valid,
    output wire         exec_ready,
    output reg          resp_valid,
    input  wire         resp_ready,

    // Atomic 128-bit vector response and per-lane arithmetic flags
    output reg  [127:0] ALU_Output,
    output reg  [3:0]   Exception,
    output reg  [3:0]   Overflow,
    output reg  [3:0]   Underflow
);

    localparam [1:0] ST_IDLE       = 2'd0;
    localparam [1:0] ST_WAIT_LANES = 2'd1;
    localparam [1:0] ST_RESP       = 2'd2;

    reg [1:0]   state_q;
    reg [127:0] a_operand_Q;
    reg [127:0] b_operand_Q;
    reg [3:0]   op_latched_q;
    reg [3:0]   done_mask_q;

    // Per-lane completion buffers (preserve early-finishing lanes)
    reg [31:0]  res_buf_q0, res_buf_q1, res_buf_q2, res_buf_q3;
    reg [3:0]   exc_buf_q;
    reg [3:0]   ovf_buf_q;
    reg [3:0]   unf_buf_q;

    // Lane interface buses
    wire         lane_req_valid;
    wire [3:0]   lane_req_ready;
    wire [3:0]   lane_resp_valid;
    wire [3:0]   lane_resp_ready;
    wire [127:0] lane_out;
    wire [3:0]   lane_exc;
    wire [3:0]   lane_ovf;
    wire [3:0]   lane_unf;

    assign exec_ready     = (state_q == ST_IDLE) && (&lane_req_ready);
    assign lane_req_valid = !rst && (state_q == ST_IDLE) && exec_valid && (&lane_req_ready);

    // Accept each lane response independently as soon as it arrives
    assign lane_resp_ready = (state_q == ST_WAIT_LANES) ? (~done_mask_q) : 4'b0000;

    wire [3:0] lane_complete_fire;
    wire [3:0] next_done_mask;

    assign lane_complete_fire = lane_resp_valid & lane_resp_ready;
    assign next_done_mask     = done_mask_q | lane_complete_fire;

    // Next-cycle atomic vector values (merges newly arriving lanes + buffered lanes)
    wire [31:0] next_res0, next_res1, next_res2, next_res3;
    wire [3:0]  next_exc, next_ovf, next_unf;

    assign next_res0 = lane_complete_fire[0] ? lane_out[31:0]   : res_buf_q0;
    assign next_res1 = lane_complete_fire[1] ? lane_out[63:32]  : res_buf_q1;
    assign next_res2 = lane_complete_fire[2] ? lane_out[95:64]  : res_buf_q2;
    assign next_res3 = lane_complete_fire[3] ? lane_out[127:96] : res_buf_q3;

    assign next_exc[0] = lane_complete_fire[0] ? lane_exc[0] : exc_buf_q[0];
    assign next_exc[1] = lane_complete_fire[1] ? lane_exc[1] : exc_buf_q[1];
    assign next_exc[2] = lane_complete_fire[2] ? lane_exc[2] : exc_buf_q[2];
    assign next_exc[3] = lane_complete_fire[3] ? lane_exc[3] : exc_buf_q[3];

    assign next_ovf[0] = lane_complete_fire[0] ? lane_ovf[0] : ovf_buf_q[0];
    assign next_ovf[1] = lane_complete_fire[1] ? lane_ovf[1] : ovf_buf_q[1];
    assign next_ovf[2] = lane_complete_fire[2] ? lane_ovf[2] : ovf_buf_q[2];
    assign next_ovf[3] = lane_complete_fire[3] ? lane_ovf[3] : ovf_buf_q[3];

    assign next_unf[0] = lane_complete_fire[0] ? lane_unf[0] : unf_buf_q[0];
    assign next_unf[1] = lane_complete_fire[1] ? lane_unf[1] : unf_buf_q[1];
    assign next_unf[2] = lane_complete_fire[2] ? lane_unf[2] : unf_buf_q[2];
    assign next_unf[3] = lane_complete_fire[3] ? lane_unf[3] : unf_buf_q[3];

    wire [3:0]   lane_op;
    assign lane_op = (state_q == ST_IDLE) ? Operation : op_latched_q;

    // Instantiate four parallel unified_alu_opt lanes
    genvar lane;
    generate
        for (lane = 0; lane < 4; lane = lane + 1) begin : gen_lane
            unified_alu_opt u_alu (
                .clk        (clk),
                .rst        (rst),
                .req_valid  (lane_req_valid),
                .req_ready  (lane_req_ready[lane]),
                .a_operand  (a_operand_Q[lane*32 +: 32]),
                .b_operand  (b_operand_Q[lane*32 +: 32]),
                .Operation  (lane_op),
                .resp_valid (lane_resp_valid[lane]),
                .resp_ready (lane_resp_ready[lane]),
                .ALU_Output (lane_out[lane*32 +: 32]),
                .Exception  (lane_exc[lane]),
                .Overflow   (lane_ovf[lane]),
                .Underflow  (lane_unf[lane])
            );
        end
    endgenerate

    // Sequential controller, operand registers, and atomic response publication
    always @(posedge clk) begin
        if (rst) begin
            state_q      <= ST_IDLE;
            a_operand_Q  <= 128'd0;
            b_operand_Q  <= 128'd0;
            op_latched_q <= 4'd0;
            done_mask_q  <= 4'b0000;
            res_buf_q0   <= 32'd0;
            res_buf_q1   <= 32'd0;
            res_buf_q2   <= 32'd0;
            res_buf_q3   <= 32'd0;
            exc_buf_q    <= 4'd0;
            ovf_buf_q    <= 4'd0;
            unf_buf_q    <= 4'd0;
            resp_valid   <= 1'b0;
            ALU_Output   <= 128'd0;
            Exception    <= 4'd0;
            Overflow     <= 4'd0;
            Underflow    <= 4'd0;
        end else begin
            case (state_q)
                ST_IDLE: begin
                    resp_valid <= 1'b0;
                    if (exec_valid && exec_ready) begin
                        // Dispatch all 4 lanes simultaneously; freeze operands
                        op_latched_q <= Operation;
                        done_mask_q  <= 4'b0000;
                        res_buf_q0   <= 32'd0;
                        res_buf_q1   <= 32'd0;
                        res_buf_q2   <= 32'd0;
                        res_buf_q3   <= 32'd0;
                        exc_buf_q    <= 4'd0;
                        ovf_buf_q    <= 4'd0;
                        unf_buf_q    <= 4'd0;
                        state_q      <= ST_WAIT_LANES;
                    end else if (iCE) begin
                        if (i_operand_sel) begin
                            a_operand_Q <= operand;
                        end else begin
                            b_operand_Q <= operand;
                        end
                    end
                end

                ST_WAIT_LANES: begin
                    // Capture all completing lanes independently (handles simultaneous hits)
                    res_buf_q0  <= next_res0;
                    res_buf_q1  <= next_res1;
                    res_buf_q2  <= next_res2;
                    res_buf_q3  <= next_res3;
                    exc_buf_q   <= next_exc;
                    ovf_buf_q   <= next_ovf;
                    unf_buf_q   <= next_unf;
                    done_mask_q <= next_done_mask;

                    if (next_done_mask == 4'b1111) begin
                        // Atomic publication once all four lanes have finished
                        ALU_Output <= {next_res3, next_res2, next_res1, next_res0};
                        Exception  <= next_exc;
                        Overflow   <= next_ovf;
                        Underflow  <= next_unf;
                        resp_valid <= 1'b1;
                        state_q    <= ST_RESP;
                    end
                end

                ST_RESP: begin
                    if (resp_ready) begin
                        resp_valid  <= 1'b0;
                        done_mask_q <= 4'b0000;
                        state_q     <= ST_IDLE;
                    end
                end

                default: begin
                    state_q      <= ST_IDLE;
                    op_latched_q <= 4'd0;
                    done_mask_q  <= 4'b0000;
                    resp_valid   <= 1'b0;
                    ALU_Output   <= 128'd0;
                    Exception    <= 4'd0;
                    Overflow     <= 4'd0;
                    Underflow    <= 4'd0;
                end
            endcase
        end
    end

endmodule

`default_nettype wire
