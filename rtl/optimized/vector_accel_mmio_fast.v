`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Module: vector_accel_mmio_fast
// Project: Fast Direct-Operand-Bank MMIO Vector Accelerator (Phase 5B.3)
//
// Description:
//   Backward-compatible PicoRV32 native valid/ready MMIO wrapper around the
//   unmodified rtl/optimized/vector_unified_alu_opt.v (4 parallel lanes with
//   per-lane iterative FP32 dividers).
//
//   Preserves the COMPLETE legacy register map (0x00..0x30) and adds a new
//   direct A/B operand-bank interface (formerly reserved offsets):
//     0x80..0x8C : FAST_A_W0..W3  (R/W) Direct A bank, sets fast_a_mask_q[i]
//     0x90..0x9C : FAST_B_W0..W3  (R/W) Direct B bank, sets fast_b_mask_q[i]
//     0xA0       : FAST_EXEC      (W)   [3:0]=opcode, [31:4]=0 (read returns 0)
//
//   All other offsets inside 0x4000_0000..0x4000_00FF remain reserved and
//   retain their original error policy (read returns 0, sticky PROTO_ERR=1).
//
// Fresh-Word Staging & Mixing Semantics:
//   - fast_a_q/fast_b_q are completely separate from legacy staging_q.
//   - Writing any FAST_A_Wi / FAST_B_Wi sets its fresh-word bit without
//     starting execution or modifying snapshots or legacy registers.
//   - FAST_EXEC is accepted ONLY if aligned, full-word write (wstrb=4'b1111),
//     mem_wdata[31:4]==0, and BOTH fast_a_mask_q==4'b1111 and
//     fast_b_mask_q==4'b1111. Rejected FAST_EXEC sets sticky PROTO_ERR=1,
//     preserves snapshots AND preserves staged fresh-word masks/data.
//   - Accepted FAST_EXEC consumes (clears) both fresh-word masks immediately,
//     uses its own command opcode (fast_op_q, NOT legacy opcode_q), performs
//     internal LOAD_A -> LOAD_B -> EXEC on vector_unified_alu_opt, waits for
//     all 4 lanes, captures snapshots atomically, sets DONE=1, and asserts
//     mem_ready=1 exactly once.
//   - Legacy EXEC uses legacy opcode_q and the operands currently resident
//     inside vector_unified_alu_opt (from the most recent LOAD_A/B or FAST_EXEC).
//
// Timing (from ST_IDLE sampling posedge #1 to mem_ready=1; no-gap adds +1):
//   - Ordinary R/W, CLEAR_STATUS, invalid in-range : 0 elapsed (1 incl. edge)
//   - Legacy LOAD_A / LOAD_B                       : 1 elapsed (2 incl. edges)
//   - Legacy blocking EXEC (non-FDIV/spec/fin)     : 3 / 5 / 33 elapsed (4/6/34 incl.)
//   - FAST_EXEC (non-FDIV/spec/fin-or-mixed)       : 5 / 7 / 35 elapsed (6/8/36 incl.)
// ============================================================================

module vector_accel_mmio_fast (
    input  wire        clk,
    input  wire        rst,

    // PicoRV32-compatible native valid/ready data bus
    input  wire        mem_valid,
    output reg         mem_ready,
    input  wire [31:0] mem_addr,
    input  wire [31:0] mem_wdata,
    input  wire [3:0]  mem_wstrb,
    output reg  [31:0] mem_rdata
);

    // Owned address window: 0x4000_0000 .. 0x4000_00FF
    localparam [23:0] BASE_PREFIX = 24'h400000;

    // Legacy register offsets (exact compatibility with vector_accel_mmio_opt)
    localparam [7:0] OFF_OP_W0     = 8'h00;
    localparam [7:0] OFF_OP_W1     = 8'h04;
    localparam [7:0] OFF_OP_W2     = 8'h08;
    localparam [7:0] OFF_OP_W3     = 8'h0C;
    localparam [7:0] OFF_OPCODE    = 8'h10;
    localparam [7:0] OFF_CMD       = 8'h14;
    localparam [7:0] OFF_STATUS    = 8'h18;
    localparam [7:0] OFF_RES_W0    = 8'h20;
    localparam [7:0] OFF_RES_W1    = 8'h24;
    localparam [7:0] OFF_RES_W2    = 8'h28;
    localparam [7:0] OFF_RES_W3    = 8'h2C;
    localparam [7:0] OFF_FLAGS     = 8'h30;

    // Fast direct operand-bank extension offsets (formerly reserved)
    localparam [7:0] OFF_FAST_A_W0 = 8'h80;
    localparam [7:0] OFF_FAST_A_W1 = 8'h84;
    localparam [7:0] OFF_FAST_A_W2 = 8'h88;
    localparam [7:0] OFF_FAST_A_W3 = 8'h8C;
    localparam [7:0] OFF_FAST_B_W0 = 8'h90;
    localparam [7:0] OFF_FAST_B_W1 = 8'h94;
    localparam [7:0] OFF_FAST_B_W2 = 8'h98;
    localparam [7:0] OFF_FAST_B_W3 = 8'h9C;
    localparam [7:0] OFF_FAST_EXEC = 8'hA0;

    // Legacy command encodings
    localparam [31:0] CMD_LOAD_A       = 32'h0000_0001;
    localparam [31:0] CMD_LOAD_B       = 32'h0000_0002;
    localparam [31:0] CMD_EXEC         = 32'h0000_0004;
    localparam [31:0] CMD_CLEAR_STATUS = 32'h0000_0008;

    // FSM states
    localparam [2:0] ST_IDLE        = 3'd0;
    localparam [2:0] ST_LOAD        = 3'd1;
    localparam [2:0] ST_FAST_LOAD_A = 3'd2;
    localparam [2:0] ST_FAST_LOAD_B = 3'd3;
    localparam [2:0] ST_EXEC_REQ    = 3'd4;
    localparam [2:0] ST_EXEC_WAIT   = 3'd5;
    localparam [2:0] ST_RESP        = 3'd6;

    // Internal registers
    reg [2:0]   state_q;
    reg [127:0] staging_q;
    reg [3:0]   opcode_q;

    reg [127:0] fast_a_q;
    reg [127:0] fast_b_q;
    reg [3:0]   fast_a_mask_q;
    reg [3:0]   fast_b_mask_q;
    reg [3:0]   fast_op_q;
    reg         fast_mode_q;

    reg [127:0] res_snap_q;
    reg [3:0]   ovf_snap_q;
    reg [3:0]   exc_snap_q;
    reg [3:0]   unf_snap_q;
    reg         done_q;
    reg         proto_err_q;
    reg         alu_ce_q;
    reg         alu_sel_q;

    // Accelerator interface wires
    wire         vec_exec_valid;
    wire         vec_exec_ready;
    wire         vec_resp_valid;
    wire         vec_resp_ready;
    wire [127:0] vec_operand;
    wire [3:0]   vec_op;
    wire [127:0] vec_out;
    wire [3:0]   vec_exc;
    wire [3:0]   vec_ovf;
    wire [3:0]   vec_unf;

    assign vec_exec_valid = (state_q == ST_EXEC_REQ);
    assign vec_resp_ready = (state_q == ST_EXEC_WAIT);
    assign vec_operand    = fast_mode_q ? (alu_sel_q ? fast_a_q : fast_b_q) : staging_q;
    assign vec_op         = fast_mode_q ? fast_op_q : opcode_q;

    // Address / transfer decode
    wire       addr_hit;
    wire       addr_aligned;
    wire       is_read;
    wire       is_write;
    wire [7:0] offset;

    assign addr_hit     = (mem_addr[31:8] == BASE_PREFIX);
    assign addr_aligned = (mem_addr[1:0]  == 2'b00);
    assign is_read      = (mem_wstrb == 4'b0000);
    assign is_write     = (mem_wstrb == 4'b1111);
    assign offset       = mem_addr[7:0];

    vector_unified_alu_opt u_vector_unified_alu_opt (
        .clk           (clk),
        .rst           (rst),
        .iCE           (alu_ce_q),
        .i_operand_sel (alu_sel_q),
        .operand       (vec_operand),
        .Operation     (vec_op),
        .exec_valid    (vec_exec_valid),
        .exec_ready    (vec_exec_ready),
        .resp_valid    (vec_resp_valid),
        .resp_ready    (vec_resp_ready),
        .ALU_Output    (vec_out),
        .Exception     (vec_exc),
        .Overflow      (vec_ovf),
        .Underflow     (vec_unf)
    );

    // Control FSM & register file (active-high synchronous reset)
    always @(posedge clk) begin
        if (rst) begin
            state_q       <= ST_IDLE;
            staging_q     <= 128'd0;
            opcode_q      <= 4'd0;
            fast_a_q      <= 128'd0;
            fast_b_q      <= 128'd0;
            fast_a_mask_q <= 4'b0000;
            fast_b_mask_q <= 4'b0000;
            fast_op_q     <= 4'd0;
            fast_mode_q   <= 1'b0;
            res_snap_q    <= 128'd0;
            ovf_snap_q    <= 4'd0;
            exc_snap_q    <= 4'd0;
            unf_snap_q    <= 4'd0;
            done_q        <= 1'b0;
            proto_err_q   <= 1'b0;
            alu_ce_q      <= 1'b0;
            alu_sel_q     <= 1'b0;
            mem_ready     <= 1'b0;
            mem_rdata     <= 32'd0;
        end else begin
            // Default: keep load enable low unless explicitly pulsed
            alu_ce_q <= 1'b0;

            case (state_q)
                ST_IDLE: begin
                    mem_ready <= 1'b0;
                    mem_rdata <= 32'd0;

                    if (mem_valid && addr_hit) begin
                        if (!addr_aligned) begin
                            proto_err_q <= 1'b1;
                            mem_rdata   <= 32'd0;
                            mem_ready   <= 1'b1;
                            state_q     <= ST_RESP;
                        end else if (is_read) begin
                            case (offset)
                                OFF_OP_W0:     mem_rdata <= staging_q[31:0];
                                OFF_OP_W1:     mem_rdata <= staging_q[63:32];
                                OFF_OP_W2:     mem_rdata <= staging_q[95:64];
                                OFF_OP_W3:     mem_rdata <= staging_q[127:96];
                                OFF_OPCODE:    mem_rdata <= {28'd0, opcode_q};
                                OFF_CMD:       mem_rdata <= 32'd0;
                                OFF_STATUS:    mem_rdata <= {30'd0, proto_err_q, done_q};
                                OFF_RES_W0:    mem_rdata <= res_snap_q[31:0];
                                OFF_RES_W1:    mem_rdata <= res_snap_q[63:32];
                                OFF_RES_W2:    mem_rdata <= res_snap_q[95:64];
                                OFF_RES_W3:    mem_rdata <= res_snap_q[127:96];
                                OFF_FLAGS:     mem_rdata <= {20'd0, unf_snap_q, exc_snap_q, ovf_snap_q};
                                OFF_FAST_A_W0: mem_rdata <= fast_a_q[31:0];
                                OFF_FAST_A_W1: mem_rdata <= fast_a_q[63:32];
                                OFF_FAST_A_W2: mem_rdata <= fast_a_q[95:64];
                                OFF_FAST_A_W3: mem_rdata <= fast_a_q[127:96];
                                OFF_FAST_B_W0: mem_rdata <= fast_b_q[31:0];
                                OFF_FAST_B_W1: mem_rdata <= fast_b_q[63:32];
                                OFF_FAST_B_W2: mem_rdata <= fast_b_q[95:64];
                                OFF_FAST_B_W3: mem_rdata <= fast_b_q[127:96];
                                OFF_FAST_EXEC: mem_rdata <= 32'd0;
                                default: begin
                                    proto_err_q <= 1'b1;
                                    mem_rdata   <= 32'd0;
                                end
                            endcase
                            mem_ready <= 1'b1;
                            state_q   <= ST_RESP;
                        end else if (is_write) begin
                            case (offset)
                                OFF_OP_W0: begin
                                    staging_q[31:0] <= mem_wdata;
                                    mem_ready       <= 1'b1;
                                    state_q         <= ST_RESP;
                                end
                                OFF_OP_W1: begin
                                    staging_q[63:32] <= mem_wdata;
                                    mem_ready        <= 1'b1;
                                    state_q          <= ST_RESP;
                                end
                                OFF_OP_W2: begin
                                    staging_q[95:64] <= mem_wdata;
                                    mem_ready        <= 1'b1;
                                    state_q          <= ST_RESP;
                                end
                                OFF_OP_W3: begin
                                    staging_q[127:96] <= mem_wdata;
                                    mem_ready         <= 1'b1;
                                    state_q           <= ST_RESP;
                                end
                                OFF_OPCODE: begin
                                    opcode_q  <= mem_wdata[3:0];
                                    done_q    <= 1'b0;
                                    mem_ready <= 1'b1;
                                    state_q   <= ST_RESP;
                                end
                                OFF_CMD: begin
                                    case (mem_wdata)
                                        CMD_LOAD_A: begin
                                            fast_mode_q <= 1'b0;
                                            alu_ce_q    <= 1'b1;
                                            alu_sel_q   <= 1'b1;
                                            done_q      <= 1'b0;
                                            state_q     <= ST_LOAD;
                                        end
                                        CMD_LOAD_B: begin
                                            fast_mode_q <= 1'b0;
                                            alu_ce_q    <= 1'b1;
                                            alu_sel_q   <= 1'b0;
                                            done_q      <= 1'b0;
                                            state_q     <= ST_LOAD;
                                        end
                                        CMD_EXEC: begin
                                            fast_mode_q <= 1'b0;
                                            done_q      <= 1'b0;
                                            state_q     <= ST_EXEC_REQ;
                                        end
                                        CMD_CLEAR_STATUS: begin
                                            done_q      <= 1'b0;
                                            proto_err_q <= 1'b0;
                                            mem_ready   <= 1'b1;
                                            state_q     <= ST_RESP;
                                        end
                                        default: begin
                                            proto_err_q <= 1'b1;
                                            mem_ready   <= 1'b1;
                                            state_q     <= ST_RESP;
                                        end
                                    endcase
                                end
                                OFF_FAST_A_W0: begin
                                    fast_a_q[31:0]   <= mem_wdata;
                                    fast_a_mask_q[0] <= 1'b1;
                                    mem_ready        <= 1'b1;
                                    state_q          <= ST_RESP;
                                end
                                OFF_FAST_A_W1: begin
                                    fast_a_q[63:32]  <= mem_wdata;
                                    fast_a_mask_q[1] <= 1'b1;
                                    mem_ready        <= 1'b1;
                                    state_q          <= ST_RESP;
                                end
                                OFF_FAST_A_W2: begin
                                    fast_a_q[95:64]  <= mem_wdata;
                                    fast_a_mask_q[2] <= 1'b1;
                                    mem_ready        <= 1'b1;
                                    state_q          <= ST_RESP;
                                end
                                OFF_FAST_A_W3: begin
                                    fast_a_q[127:96] <= mem_wdata;
                                    fast_a_mask_q[3] <= 1'b1;
                                    mem_ready        <= 1'b1;
                                    state_q          <= ST_RESP;
                                end
                                OFF_FAST_B_W0: begin
                                    fast_b_q[31:0]   <= mem_wdata;
                                    fast_b_mask_q[0] <= 1'b1;
                                    mem_ready        <= 1'b1;
                                    state_q          <= ST_RESP;
                                end
                                OFF_FAST_B_W1: begin
                                    fast_b_q[63:32]  <= mem_wdata;
                                    fast_b_mask_q[1] <= 1'b1;
                                    mem_ready        <= 1'b1;
                                    state_q          <= ST_RESP;
                                end
                                OFF_FAST_B_W2: begin
                                    fast_b_q[95:64]  <= mem_wdata;
                                    fast_b_mask_q[2] <= 1'b1;
                                    mem_ready        <= 1'b1;
                                    state_q          <= ST_RESP;
                                end
                                OFF_FAST_B_W3: begin
                                    fast_b_q[127:96] <= mem_wdata;
                                    fast_b_mask_q[3] <= 1'b1;
                                    mem_ready        <= 1'b1;
                                    state_q          <= ST_RESP;
                                end
                                OFF_FAST_EXEC: begin
                                    if ((mem_wdata[31:4] == 28'd0) &&
                                        (fast_a_mask_q == 4'b1111) &&
                                        (fast_b_mask_q == 4'b1111)) begin
                                        // Valid FAST_EXEC: consume fresh masks, capture opcode,
                                        // and launch internal LOAD_A -> LOAD_B -> EXEC sequence.
                                        fast_op_q     <= mem_wdata[3:0];
                                        fast_mode_q   <= 1'b1;
                                        fast_a_mask_q <= 4'b0000;
                                        fast_b_mask_q <= 4'b0000;
                                        done_q        <= 1'b0;
                                        alu_ce_q      <= 1'b1;
                                        alu_sel_q     <= 1'b1;
                                        state_q       <= ST_FAST_LOAD_A;
                                    end else begin
                                        // Reject: preserve snapshots AND preserve valid fresh masks/data
                                        proto_err_q <= 1'b1;
                                        mem_ready   <= 1'b1;
                                        state_q     <= ST_RESP;
                                    end
                                end
                                default: begin
                                    proto_err_q <= 1'b1;
                                    mem_ready   <= 1'b1;
                                    state_q     <= ST_RESP;
                                end
                            endcase
                        end else begin
                            proto_err_q <= 1'b1;
                            mem_rdata   <= 32'd0;
                            mem_ready   <= 1'b1;
                            state_q     <= ST_RESP;
                        end
                    end
                end

                ST_LOAD: begin
                    alu_ce_q  <= 1'b0;
                    mem_rdata <= 32'd0;
                    mem_ready <= 1'b1;
                    state_q   <= ST_RESP;
                end

                ST_FAST_LOAD_A: begin
                    // vector_unified_alu_opt latches fast_a_q into A on this posedge.
                    // Immediately set up LOAD_B from fast_b_q for the next edge.
                    alu_ce_q  <= 1'b1;
                    alu_sel_q <= 1'b0;
                    state_q   <= ST_FAST_LOAD_B;
                end

                ST_FAST_LOAD_B: begin
                    // vector_unified_alu_opt latches fast_b_q into B on this posedge.
                    alu_ce_q <= 1'b0;
                    state_q  <= ST_EXEC_REQ;
                end

                ST_EXEC_REQ: begin
                    if (vec_exec_ready) begin
                        state_q <= ST_EXEC_WAIT;
                    end
                end

                ST_EXEC_WAIT: begin
                    if (vec_resp_valid) begin
                        res_snap_q  <= vec_out;
                        ovf_snap_q  <= vec_ovf;
                        exc_snap_q  <= vec_exc;
                        unf_snap_q  <= vec_unf;
                        done_q      <= 1'b1;
                        fast_mode_q <= 1'b0;
                        mem_rdata   <= 32'd0;
                        mem_ready   <= 1'b1;
                        state_q     <= ST_RESP;
                    end
                end

                ST_RESP: begin
                    mem_ready <= 1'b0;
                    mem_rdata <= 32'd0;
                    state_q   <= ST_IDLE;
                end

                default: begin
                    state_q     <= ST_IDLE;
                    fast_mode_q <= 1'b0;
                    mem_ready   <= 1'b0;
                    mem_rdata   <= 32'd0;
                end
            endcase
        end
    end

endmodule

`default_nettype wire
