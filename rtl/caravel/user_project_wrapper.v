// SPDX-FileCopyrightText: 2020 Efabless Corporation
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//      http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.
// SPDX-License-Identifier: Apache-2.0
//
// MODIFICATION NOTICE:
//   Interface template adapted from Efabless Caravel user_project_wrapper.v
//   (via reference_upstream/verilog/rtl/user_project_wrapper.v). Modified in
//   Phase 4B to instantiate vector_unified_alu, remap status flags to
//   io_out[31:20] with explicit io_oeb directions, and tie unused digital,
//   interrupt, and unsupported Wishbone outputs to zero.

`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Module: user_project_wrapper (Phase 4B Standalone Caravel-Compatible Wrapper)
// Project: Enhanced Vector Accelerator Unit for Caravel
//
// Description:
//   Wraps the verified 4-lane 128-bit vector_unified_alu inside the Caravel
//   user_project_wrapper port signature, preserving the paper's LA + GPIO
//   interface while fixing upstream GPIO collisions and undriven outputs.
//
// Approved Signal Mapping:
//   la_data_in[127:0]  -> vector_unified_alu.operand[127:0]
//   ALU_Output[127:0]  -> la_data_out[127:0]
//   io_in[15:12]       -> vector_unified_alu.Operation[3:0]
//   io_in[16]          -> vector_unified_alu.i_operand_sel (1=A, 0=B)
//   io_in[17]          -> vector_unified_alu.clk
//   io_in[18]          -> vector_unified_alu.i_rst (active-high async)
//   io_in[19]          -> vector_unified_alu.iCE   (active-high enable)
//   Overflow[3:0]      -> io_out[23:20]   (io_oeb = 4'b0000, output)
//   Exception[3:0]     -> io_out[27:24]   (io_oeb = 4'b0000, output)
//   Underflow[3:0]     -> io_out[31:28]   (io_oeb = 4'b0000, output)
//
// Direction & Unused Output Tie-offs:
//   io_oeb[31:20]      = 12'b0            (active-low output enable -> OUTPUT)
//   io_oeb[19:0]       = 20'hFFFFF        (INPUT / unused safe hi-Z)
//   io_oeb[37:32]      = 6'b111111        (unused safe hi-Z)
//   io_out[19:0]       = 20'd0            (deterministic unused output)
//   io_out[37:32]      = 6'd0             (deterministic unused output)
//   wbs_ack_o          = 1'b0             (Wishbone UNSUPPORTED)
//   wbs_dat_o[31:0]    = 32'd0            (Wishbone UNSUPPORTED)
//   user_irq[2:0]      = 3'b000           (unused interrupts tied low)
//
// IMPORTANT LIMITATIONS (Standalone Phase 4B):
//   1. Wishbone transactions are UNSUPPORTED and must NOT be issued to this
//      wrapper (wbs_ack_o is permanently 0, wbs_dat_o is permanently 0).
//   2. la_oenb[127:0], wb_clk_i, wb_rst_i, user_clock2, analog_io, and unused
//      io_in bits are intentionally ignored in standalone simulation; exact
//      Caravel mpw-8a LA direction and padframe firmware behavior remain to be
//      confirmed against full Caravel RTL.
//   3. USE_POWER_PINS ports are declared to match the Caravel template, but
//      vector_unified_alu does not yet have power pin ports (OpenLane pending).
// ============================================================================

module user_project_wrapper #(
    parameter BITS = 32
) (
`ifdef USE_POWER_PINS
    inout vdda1,    // User area 1 3.3V supply
    inout vdda2,    // User area 2 3.3V supply
    inout vssa1,    // User area 1 analog ground
    inout vssa2,    // User area 2 analog ground
    inout vccd1,    // User area 1 1.8V supply
    inout vccd2,    // User area 2 1.8V supply
    inout vssd1,    // User area 1 digital ground
    inout vssd2,    // User area 2 digital ground
`endif

    // Wishbone Slave ports (WB MI A) -- UNSUPPORTED in Phase 4B
    input  wire        wb_clk_i,
    input  wire        wb_rst_i,
    input  wire        wbs_stb_i,
    input  wire        wbs_cyc_i,
    input  wire        wbs_we_i,
    input  wire [3:0]  wbs_sel_i,
    input  wire [31:0] wbs_dat_i,
    input  wire [31:0] wbs_adr_i,
    output wire        wbs_ack_o,
    output wire [31:0] wbs_dat_o,

    // Logic Analyzer Signals
    input  wire [127:0] la_data_in,
    output wire [127:0] la_data_out,
    input  wire [127:0] la_oenb,

    // IOs
    input  wire [`MPRJ_IO_PADS-1:0] io_in,
    output wire [`MPRJ_IO_PADS-1:0] io_out,
    output wire [`MPRJ_IO_PADS-1:0] io_oeb,

    // Analog (direct connection to GPIO pad) -- unused
    inout  wire [`MPRJ_IO_PADS-10:0] analog_io,

    // Independent clock -- unused
    input  wire        user_clock2,

    // User maskable interrupt signals -- unused
    output wire [2:0]  user_irq
);

    // Scoped lint suppression ONLY for documented unused Caravel template ports
    /* verilator lint_off UNUSEDPARAM */
    localparam integer _UNUSED_PARAM_BITS = BITS;
    /* verilator lint_on UNUSEDPARAM */
    /* verilator lint_off UNUSEDSIGNAL */
    wire _unused_wb_and_ctrl = &{
        1'b0,
        wb_clk_i, wb_rst_i, wbs_stb_i, wbs_cyc_i, wbs_we_i,
        wbs_sel_i, wbs_dat_i, wbs_adr_i,
        la_oenb,
        io_in[11:0], io_in[37:20],
        user_clock2
    };
    /* verilator lint_on UNUSEDSIGNAL */
    /* verilator lint_off UNDRIVEN */
    /* verilator lint_off UNUSEDSIGNAL */
    // analog_io is intentionally unconnected in this digital-only wrapper
    wire _unused_analog = &{1'b0, analog_io};
    /* verilator lint_on UNUSEDSIGNAL */
    /* verilator lint_on UNDRIVEN */

    // Accelerator status flag wires
    wire [3:0] ovf_flags;
    wire [3:0] exc_flags;
    wire [3:0] unf_flags;

    // ------------------------------------------------------------------------
    // Deterministic tie-offs for unsupported / unused wrapper outputs
    // ------------------------------------------------------------------------
    assign wbs_ack_o    = 1'b0;
    assign wbs_dat_o    = 32'd0;
    assign user_irq     = 3'b000;

    // GPIO outputs: flags on [31:20], zeros on all unused/input pads
    assign io_out[19:0]  = 20'd0;
    assign io_out[23:20] = ovf_flags;
    assign io_out[27:24] = exc_flags;
    assign io_out[31:28] = unf_flags;
    assign io_out[37:32] = 6'd0;

    // GPIO output-enable (active-low): 0 = output (flags 20..31), 1 = input/unused
    assign io_oeb[19:0]  = 20'hFFFFF;
    assign io_oeb[31:20] = 12'd0;
    assign io_oeb[37:32] = 6'b111111;

    // ------------------------------------------------------------------------
    // Instantiate verified 4-lane 128-bit unified vector accelerator
    // ------------------------------------------------------------------------
    vector_unified_alu u_vector_unified_alu (
        .clk           (io_in[17]),
        .i_rst         (io_in[18]),
        .iCE           (io_in[19]),
        .i_operand_sel (io_in[16]),
        .operand       (la_data_in),
        .Operation     (io_in[15:12]),
        .ALU_Output    (la_data_out),
        .Exception     (exc_flags),
        .Overflow      (ovf_flags),
        .Underflow     (unf_flags)
    );

endmodule

`default_nettype wire
