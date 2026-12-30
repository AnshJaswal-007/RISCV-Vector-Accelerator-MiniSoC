`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Module: vector_accel_mmio_opt
// Project: Optimized Memory-Mapped Vector Accelerator Peripheral (Phase 5B.2)
//
// Description:
//   Software-compatible PicoRV32 native valid/ready MMIO wrapper around
//   rtl/optimized/vector_unified_alu_opt.v (4 parallel lanes with per-lane
//   iterative FP32 dividers). Preserves exact register map, command codes,
//   status/flag semantics, and invalid-access policies of vector_accel_mmio.v.
//
// Reset Strategy:
//   Active-high synchronous reset (rst), unified with vector_unified_alu_opt,
//   fp32_div_iterative, PicoRV32, and mini_soc_ram.
//
// Transaction Timing (relative to ST_IDLE sampling posedge #1):
//   - Ordinary R/W, CLEAR_STATUS, invalid in-range :
//       0 elapsed to mem_ready=1 (1 incl. edge, tb cy=1) | 1 elapsed to master hs (2 incl. edges)
//   - Valid LOAD_A / LOAD_B :
//       1 elapsed to mem_ready=1 (2 incl. edges, tb cy=2) | 2 elapsed to master hs (3 incl. edges)
//   - Blocking EXEC (non-FDIV) :
//       3 elapsed to mem_ready=1 (4 incl. edges, tb cy=4) | 4 elapsed to master hs (5 incl. edges)
//   - Blocking EXEC (special-only FDIV) :
//       5 elapsed to mem_ready=1 (6 incl. edges, tb cy=6) | 6 elapsed to master hs (7 incl. edges)
//   - Blocking EXEC (finite / mixed FDIV) :
//       33 elapsed to mem_ready=1 (34 incl. edges, tb cy=34) | 34 elapsed to master hs (35 incl. edges)
//   - Back-to-back with NO low-valid gap (previous tx still in ST_RESP on edge #1):
//       adds +1 turnaround cycle (tb cy = 2 / 3 / 5 / 7 / 35).
//
//   During blocking EXEC, mem_ready remains LOW until all four lanes finish
//   and the atomic 128-bit snapshot + flags + DONE=1 are captured.
// ============================================================================

module vector_accel_mmio_opt (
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

    // Register offsets (exact match to baseline vector_accel_mmio)
    localparam [7:0] OFF_OP_W0  = 8'h00;
    localparam [7:0] OFF_OP_W1  = 8'h04;
    localparam [7:0] OFF_OP_W2  = 8'h08;
    localparam [7:0] OFF_OP_W3  = 8'h0C;
    localparam [7:0] OFF_OPCODE = 8'h10;
    localparam [7:0] OFF_CMD    = 8'h14;
    localparam [7:0] OFF_STATUS = 8'h18;
    localparam [7:0] OFF_RES_W0 = 8'h20;
    localparam [7:0] OFF_RES_W1 = 8'h24;
    localparam [7:0] OFF_RES_W2 = 8'h28;
    localparam [7:0] OFF_RES_W3 = 8'h2C;
    localparam [7:0] OFF_FLAGS  = 8'h30;

    // Command bit encodings
    localparam [31:0] CMD_LOAD_A       = 32'h0000_0001;
    localparam [31:0] CMD_LOAD_B       = 32'h0000_0002;
    localparam [31:0] CMD_EXEC         = 32'h0000_0004;
    localparam [31:0] CMD_CLEAR_STATUS = 32'h0000_0008;

    // FSM states
    localparam [2:0] ST_IDLE      = 3'd0;
    localparam [2:0] ST_LOAD      = 3'd1;
    localparam [2:0] ST_EXEC_REQ  = 3'd2;
    localparam [2:0] ST_EXEC_WAIT = 3'd3;
    localparam [2:0] ST_RESP      = 3'd4;

    // Internal registers
    reg [2:0]   state_q;
    reg [127:0] staging_q;
    reg [3:0]   opcode_q;
    reg [127:0] res_snap_q;
    reg [3:0]   ovf_snap_q;
    reg [3:0]   exc_snap_q;
    reg [3:0]   unf_snap_q;
    reg         done_q;
    reg         proto_err_q;
    reg         alu_ce_q;
    reg         alu_sel_q;

    // Optimized accelerator handshake wires
    wire         vec_exec_valid;
    wire         vec_exec_ready;
    wire         vec_resp_valid;
    wire         vec_resp_ready;
    wire [127:0] vec_out;
    wire [3:0]   vec_exc;
    wire [3:0]   vec_ovf;
    wire [3:0]   vec_unf;

    assign vec_exec_valid = (state_q == ST_EXEC_REQ);
    assign vec_resp_ready = (state_q == ST_EXEC_WAIT);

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
        .operand       (staging_q),
        .Operation     (opcode_q),
        .exec_valid    (vec_exec_valid),
        .exec_ready    (vec_exec_ready),
        .resp_valid    (vec_resp_valid),
        .resp_ready    (vec_resp_ready),
        .ALU_Output    (vec_out),
        .Exception     (vec_exc),
        .Overflow      (vec_ovf),
        .Underflow     (vec_unf)
    );

    // Control FSM and register file (active-high synchronous reset)
    always @(posedge clk) begin
        if (rst) begin
            state_q     <= ST_IDLE;
            staging_q   <= 128'd0;
            opcode_q    <= 4'd0;
            res_snap_q  <= 128'd0;
            ovf_snap_q  <= 4'd0;
            exc_snap_q  <= 4'd0;
            unf_snap_q  <= 4'd0;
            done_q      <= 1'b0;
            proto_err_q <= 1'b0;
            alu_ce_q    <= 1'b0;
            alu_sel_q   <= 1'b0;
            mem_ready   <= 1'b0;
            mem_rdata   <= 32'd0;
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
                                OFF_OP_W0:  mem_rdata <= staging_q[31:0];
                                OFF_OP_W1:  mem_rdata <= staging_q[63:32];
                                OFF_OP_W2:  mem_rdata <= staging_q[95:64];
                                OFF_OP_W3:  mem_rdata <= staging_q[127:96];
                                OFF_OPCODE: mem_rdata <= {28'd0, opcode_q};
                                OFF_CMD:    mem_rdata <= 32'd0;
                                OFF_STATUS: mem_rdata <= {30'd0, proto_err_q, done_q};
                                OFF_RES_W0: mem_rdata <= res_snap_q[31:0];
                                OFF_RES_W1: mem_rdata <= res_snap_q[63:32];
                                OFF_RES_W2: mem_rdata <= res_snap_q[95:64];
                                OFF_RES_W3: mem_rdata <= res_snap_q[127:96];
                                OFF_FLAGS:  mem_rdata <= {20'd0, unf_snap_q, exc_snap_q, ovf_snap_q};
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
                                            alu_ce_q  <= 1'b1;
                                            alu_sel_q <= 1'b1;
                                            done_q    <= 1'b0;
                                            state_q   <= ST_LOAD;
                                        end
                                        CMD_LOAD_B: begin
                                            alu_ce_q  <= 1'b1;
                                            alu_sel_q <= 1'b0;
                                            done_q    <= 1'b0;
                                            state_q   <= ST_LOAD;
                                        end
                                        CMD_EXEC: begin
                                            done_q  <= 1'b0;
                                            state_q <= ST_EXEC_REQ;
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

                ST_EXEC_REQ: begin
                    // Dispatch exactly one execution request to vector_unified_alu_opt
                    if (vec_exec_ready) begin
                        state_q <= ST_EXEC_WAIT;
                    end
                end

                ST_EXEC_WAIT: begin
                    // Keep mem_ready LOW until all 4 lanes finish atomically
                    if (vec_resp_valid) begin
                        res_snap_q <= vec_out;
                        ovf_snap_q <= vec_ovf;
                        exc_snap_q <= vec_exc;
                        unf_snap_q <= vec_unf;
                        done_q     <= 1'b1;
                        mem_rdata  <= 32'd0;
                        mem_ready  <= 1'b1;
                        state_q    <= ST_RESP;
                    end
                end

                ST_RESP: begin
                    mem_ready <= 1'b0;
                    mem_rdata <= 32'd0;
                    state_q   <= ST_IDLE;
                end

                default: begin
                    state_q   <= ST_IDLE;
                    mem_ready <= 1'b0;
                    mem_rdata <= 32'd0;
                end
            endcase
        end
    end

endmodule

`default_nettype wire
