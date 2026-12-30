`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Module: mini_soc_top_opt
// Project: Optimized PicoRV32 + Vector Accelerator Mini-SoC (Phase 5B.2)
//
// Description:
//   Identical system memory map, RV32I processor configuration, RAM, bus
//   decoder, debug signature register, and error responder as mini_soc_top.v,
//   replacing ONLY the baseline vector_accel_mmio with vector_accel_mmio_opt
//   (4 parallel lanes with iterative FP32 dividers).
//
// Reset Strategy:
//   Unified active-high synchronous reset (rst) across the ENTIRE optimized
//   SoC (PicoRV32 receives resetn = ~rst; mini_soc_ram, debug/error regs,
//   vector_accel_mmio_opt, vector_unified_alu_opt, unified_alu_opt, and
//   fp32_div_iterative all use active-high synchronous rst).
//
// Note:
//   Synthesized RAM does NOT carry simulation $readmemh initialization in
//   hardware; a physical boot ROM/loader is required for FPGA/ASIC use.
// ============================================================================

module mini_soc_top_opt #(
    parameter MEM_INIT_FILE = ""
) (
    input  wire        clk,
    input  wire        rst,
    output wire        trap,
    output wire        bus_err,
    output wire [31:0] debug_sig,
    output wire        debug_sig_valid
);

    localparam [31:0] DBG_SIG_ADDR = 32'h5000_0000;

    // PicoRV32 native memory interface
    wire        mem_valid;
    wire        mem_instr;
    wire        mem_ready;
    wire [31:0] mem_addr;
    wire [31:0] mem_wdata;
    wire [3:0]  mem_wstrb;
    wire [31:0] mem_rdata;

    // Unused PicoRV32 interface wires (tied off cleanly)
    wire        mem_la_read;
    wire        mem_la_write;
    wire [31:0] mem_la_addr;
    wire [31:0] mem_la_wdata;
    wire [3:0]  mem_la_wstrb;
    wire        pcpi_valid;
    wire [31:0] pcpi_insn;
    wire [31:0] pcpi_rs1;
    wire [31:0] pcpi_rs2;
    wire [31:0] eoi;
    wire        trace_valid;
    wire [35:0] trace_data;

    /* verilator lint_off UNUSEDSIGNAL */
    wire _unused_picorv32 = &{
        1'b0,
        mem_la_read, mem_la_write, mem_la_addr, mem_la_wdata, mem_la_wstrb,
        pcpi_valid, pcpi_insn, pcpi_rs1, pcpi_rs2,
        eoi, trace_valid, trace_data
    };
    /* verilator lint_on UNUSEDSIGNAL */

    // Mutually exclusive bus decode
    wire sel_ram;
    wire sel_accel;
    wire sel_dbg;
    wire sel_bus_err;

    assign sel_ram     = mem_valid && (mem_addr[31:14] == 18'd0) && (mem_addr[1:0] == 2'b00);
    assign sel_accel   = mem_valid && !mem_instr && (mem_addr[31:8] == 24'h400000);
    assign sel_dbg     = mem_valid && !mem_instr && (mem_addr == DBG_SIG_ADDR) &&
                         ((mem_wstrb == 4'b0000) || (mem_wstrb == 4'b1111));
    assign sel_bus_err = mem_valid && !(sel_ram || sel_accel || sel_dbg);

    // Slave responses
    wire        ram_ready;
    wire [31:0] ram_rdata;
    wire        accel_ready;
    wire [31:0] accel_rdata;

    reg         dbg_ready_q;
    reg  [31:0] dbg_rdata_q;
    reg  [31:0] dbg_sig_q;
    reg         dbg_valid_q;

    reg         err_ready_q;
    reg         bus_err_q;

    // Debug signature register & bus error responder (synchronous active-high rst)
    always @(posedge clk) begin
        if (rst) begin
            dbg_ready_q <= 1'b0;
            dbg_rdata_q <= 32'd0;
            dbg_sig_q   <= 32'd0;
            dbg_valid_q <= 1'b0;
            err_ready_q <= 1'b0;
            bus_err_q   <= 1'b0;
        end else begin
            dbg_ready_q <= 1'b0;
            dbg_valid_q <= 1'b0;
            err_ready_q <= 1'b0;

            if (sel_dbg && !dbg_ready_q) begin
                if (mem_wstrb == 4'b1111) begin
                    dbg_sig_q   <= mem_wdata;
                    dbg_valid_q <= 1'b1;
                end
                dbg_rdata_q <= dbg_sig_q;
                dbg_ready_q <= 1'b1;
            end

            if (sel_bus_err && !err_ready_q) begin
                bus_err_q   <= 1'b1;
                err_ready_q <= 1'b1;
            end
        end
    end

    assign mem_ready = ram_ready | accel_ready | dbg_ready_q | err_ready_q;
    assign mem_rdata = ram_ready   ? ram_rdata   :
                       accel_ready ? accel_rdata :
                       dbg_ready_q ? dbg_rdata_q :
                                     32'd0;

    assign debug_sig       = dbg_sig_q;
    assign debug_sig_valid = dbg_valid_q;
    assign bus_err         = bus_err_q;

    // Unmodified upstream PicoRV32 RV32I core
    picorv32 #(
        .ENABLE_COUNTERS      (1),
        .ENABLE_COUNTERS64    (0),
        .ENABLE_REGS_16_31    (1),
        .ENABLE_REGS_DUALPORT (1),
        .LATCHED_MEM_RDATA    (0),
        .TWO_STAGE_SHIFT      (1),
        .BARREL_SHIFTER       (0),
        .TWO_CYCLE_COMPARE    (0),
        .TWO_CYCLE_ALU        (0),
        .COMPRESSED_ISA       (0),
        .CATCH_MISALIGN       (1),
        .CATCH_ILLINSN        (1),
        .ENABLE_PCPI          (0),
        .ENABLE_MUL           (0),
        .ENABLE_FAST_MUL      (0),
        .ENABLE_DIV           (0),
        .ENABLE_IRQ           (0),
        .ENABLE_IRQ_QREGS     (0),
        .ENABLE_IRQ_TIMER     (0),
        .ENABLE_TRACE         (0),
        .REGS_INIT_ZERO       (1),
        .PROGADDR_RESET       (32'h0000_0000),
        .PROGADDR_IRQ         (32'h0000_0010),
        .STACKADDR            (32'h0000_4000)
    ) u_cpu (
        .clk          (clk),
        .resetn       (~rst),
        .trap         (trap),
        .mem_valid    (mem_valid),
        .mem_instr    (mem_instr),
        .mem_ready    (mem_ready),
        .mem_addr     (mem_addr),
        .mem_wdata    (mem_wdata),
        .mem_wstrb    (mem_wstrb),
        .mem_rdata    (mem_rdata),
        .mem_la_read  (mem_la_read),
        .mem_la_write (mem_la_write),
        .mem_la_addr  (mem_la_addr),
        .mem_la_wdata (mem_la_wdata),
        .mem_la_wstrb (mem_la_wstrb),
        .pcpi_valid   (pcpi_valid),
        .pcpi_insn    (pcpi_insn),
        .pcpi_rs1     (pcpi_rs1),
        .pcpi_rs2     (pcpi_rs2),
        .pcpi_wr      (1'b0),
        .pcpi_rd      (32'd0),
        .pcpi_wait    (1'b0),
        .pcpi_ready   (1'b0),
        .irq          (32'd0),
        .eoi          (eoi),
        .trace_valid  (trace_valid),
        .trace_data   (trace_data)
    );

    // Unmodified 16 KiB RAM (0x0000_0000 - 0x0000_3FFF)
    mini_soc_ram #(
        .WORDS         (4096),
        .MEM_INIT_FILE (MEM_INIT_FILE)
    ) u_ram (
        .clk       (clk),
        .rst       (rst),
        .mem_valid (sel_ram),
        .mem_ready (ram_ready),
        .word_addr (mem_addr[13:2]),
        .mem_wdata (mem_wdata),
        .mem_wstrb (mem_wstrb),
        .mem_rdata (ram_rdata)
    );

    // Optimized vector_accel_mmio_opt peripheral (0x4000_0000 - 0x4000_00FF)
    vector_accel_mmio_opt u_accel (
        .clk       (clk),
        .rst       (rst),
        .mem_valid (sel_accel),
        .mem_ready (accel_ready),
        .mem_addr  (mem_addr),
        .mem_wdata (mem_wdata),
        .mem_wstrb (mem_wstrb),
        .mem_rdata (accel_rdata)
    );

endmodule

`default_nettype wire
