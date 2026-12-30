`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Module: vector_accel_mmio
// Project: Memory-Mapped Vector Accelerator Peripheral (Phase 4C)
// Inspired by: "Vector Accelerator Unit for Caravel", IEEE ESL 2023
//              (DOI: 10.1109/LES.2023.3267341)
//
// Description:
//   Synthesizable Verilog-2001 PicoRV32-compatible native valid/ready MMIO
//   peripheral wrapping one instance of rtl/vector_unified_alu.v without
//   duplicating or modifying any arithmetic logic.
//
// Bus Interface (PicoRV32 Native Memory Interface):
//   - Single system clock (clk) and active-high asynchronous reset (rst),
//     matching vector_unified_alu.i_rst. No clock gating or generated clocks
//     are used.
//   - Owns address range 0x4000_0000 to 0x4000_00FF (mem_addr[31:8] == 24'h400000).
//     Addresses outside this range are ignored (mem_ready remains 1'b0,
//     mem_rdata remains 32'd0, and no status/state is altered).
//   - Supported transfers:
//       * Aligned 32-bit read  : mem_addr[1:0] == 2'b00 && mem_wstrb == 4'b0000
//       * Aligned full write   : mem_addr[1:0] == 2'b00 && mem_wstrb == 4'b1111
//
// Register Map (offsets from 0x4000_0000):
//   0x00 : OPERAND_W0  (R/W) Operand staging bits [31:0]
//   0x04 : OPERAND_W1  (R/W) Operand staging bits [63:32]
//   0x08 : OPERAND_W2  (R/W) Operand staging bits [95:64]
//   0x0C : OPERAND_W3  (R/W) Operand staging bits [127:96]
//   0x10 : OPCODE      (R/W) Low 4 bits select Operation[3:0] (upper bits 0)
//                            Valid write clears status.done.
//   0x14 : CMD         (W)   1=LOAD_A, 2=LOAD_B, 4=EXEC, 8=CLEAR_STATUS.
//                            Read returns 32'd0. Any other write value sets
//                            sticky status.proto_err without modifying state.
//   0x18 : STATUS      (RO)  bit 0 = done, bit 1 = sticky proto_err, [31:2]=0.
//   0x20 : RESULT_W0   (RO)  Result snapshot bits [31:0]
//   0x24 : RESULT_W1   (RO)  Result snapshot bits [63:32]
//   0x28 : RESULT_W2   (RO)  Result snapshot bits [95:64]
//   0x2C : RESULT_W3   (RO)  Result snapshot bits [127:96]
//   0x30 : FLAGS       (RO)  [3:0]=Overflow, [7:4]=Exception, [11:8]=Underflow,
//                            [31:12]=0.
//
// Transaction Timing (cycles relative to posedge clk #1 sampling mem_valid=1):
//   - Ordinary read/write, CLEAR_STATUS, or invalid in-range access:
//       posedge #1 (ST_IDLE) : side effect / rdata capture, mem_ready <= 1
//       posedge #2 (ST_RESP) : master samples mem_ready=1, mem_ready <= 0
//       (2 cycles per back-to-back transaction; no low-valid gap required)
//   - Valid LOAD_A / LOAD_B:
//       posedge #1 (ST_IDLE) : alu_ce_q <= 1, alu_sel_q <= (cmd==LOAD_A), done <= 0
//       posedge #2 (ST_LOAD) : vector_unified_alu latches operand on iCE=1;
//                              alu_ce_q <= 0, mem_ready <= 1
//       posedge #3 (ST_RESP) : master samples mem_ready=1, mem_ready <= 0
//       (3 cycles per back-to-back transaction; iCE pulsed for exactly 1 edge)
//   - Valid EXEC:
//       posedge #1 (ST_IDLE) : enter ST_EXEC (operands and opcode already stable)
//       posedge #2 (ST_EXEC) : capture 128-bit result & flags snapshots,
//                              done <= 1, mem_ready <= 1
//       posedge #3 (ST_RESP) : master samples mem_ready=1, mem_ready <= 0
//       (3 cycles per back-to-back transaction)
//
// Error Policy:
//   Unaligned accesses, partial writes (wstrb != 0000 and != 1111), reserved
//   in-range offsets, writes to RO registers, and invalid CMD values set
//   sticky status.proto_err (distinct from arithmetic Exception in FLAGS[7:4]),
//   leave datapath state unchanged, return mem_rdata=0 on reads, and complete
//   with mem_ready=1 without hanging.
// ============================================================================

module vector_accel_mmio (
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

    // Register offsets (word-aligned)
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
    localparam [1:0] ST_IDLE = 2'd0;
    localparam [1:0] ST_LOAD = 2'd1;
    localparam [1:0] ST_EXEC = 2'd2;
    localparam [1:0] ST_RESP = 2'd3;

    // Internal registers
    reg [1:0]   state_q;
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

    // Accelerator wires
    wire [127:0] alu_out;
    wire [3:0]   alu_exc;
    wire [3:0]   alu_ovf;
    wire [3:0]   alu_unf;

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

    // Instantiate verified 4-lane 128-bit unified vector accelerator
    vector_unified_alu u_vector_unified_alu (
        .clk           (clk),
        .i_rst         (rst),
        .iCE           (alu_ce_q),
        .i_operand_sel (alu_sel_q),
        .operand       (staging_q),
        .Operation     (opcode_q),
        .ALU_Output    (alu_out),
        .Exception     (alu_exc),
        .Overflow      (alu_ovf),
        .Underflow     (alu_unf)
    );

    // Control FSM and register file (active-high async reset matches accelerator)
    always @(posedge clk or posedge rst) begin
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
            // Default: keep accelerator enable low unless explicitly pulsed
            alu_ce_q <= 1'b0;

            case (state_q)
                ST_IDLE: begin
                    mem_ready <= 1'b0;
                    mem_rdata <= 32'd0;

                    if (mem_valid && addr_hit) begin
                        if (!addr_aligned) begin
                            // Unaligned in-range access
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
                                    // Reserved in-range read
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
                                            state_q <= ST_EXEC;
                                        end
                                        CMD_CLEAR_STATUS: begin
                                            done_q      <= 1'b0;
                                            proto_err_q <= 1'b0;
                                            mem_ready   <= 1'b1;
                                            state_q     <= ST_RESP;
                                        end
                                        default: begin
                                            // Invalid command value
                                            proto_err_q <= 1'b1;
                                            mem_ready   <= 1'b1;
                                            state_q     <= ST_RESP;
                                        end
                                    endcase
                                end
                                default: begin
                                    // Write to RO register or reserved offset
                                    proto_err_q <= 1'b1;
                                    mem_ready   <= 1'b1;
                                    state_q     <= ST_RESP;
                                end
                            endcase
                        end else begin
                            // Unsupported partial write (wstrb != 0000 and != 1111)
                            proto_err_q <= 1'b1;
                            mem_rdata   <= 32'd0;
                            mem_ready   <= 1'b1;
                            state_q     <= ST_RESP;
                        end
                    end
                end

                ST_LOAD: begin
                    // Accelerator latches staging_q into A or B at this posedge
                    alu_ce_q  <= 1'b0;
                    mem_rdata <= 32'd0;
                    mem_ready <= 1'b1;
                    state_q   <= ST_RESP;
                end

                ST_EXEC: begin
                    // Operands and opcode are stable; capture full 128-bit snapshot
                    res_snap_q <= alu_out;
                    ovf_snap_q <= alu_ovf;
                    exc_snap_q <= alu_exc;
                    unf_snap_q <= alu_unf;
                    done_q     <= 1'b1;
                    mem_rdata  <= 32'd0;
                    mem_ready  <= 1'b1;
                    state_q    <= ST_RESP;
                end

                ST_RESP: begin
                    // Complete single-cycle ready pulse; ready for immediate next tx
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
