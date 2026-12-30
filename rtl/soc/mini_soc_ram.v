`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Module: mini_soc_ram
// Project: PicoRV32 Mini-SoC (Phase 4D)
//
// Description:
//   16 KiB (4096 x 32-bit word) synchronous RAM with byte write strobes
//   (mem_wstrb[3:0]) and optional $readmemh firmware initialization.
//   Follows PicoRV32 native valid/ready handshake: each accepted request
//   completes with a 1-cycle mem_ready pulse (zero duplicate transactions).
// ============================================================================

module mini_soc_ram #(
    parameter integer WORDS         = 4096, // 4096 x 4B = 16 KiB
    parameter         MEM_INIT_FILE = ""
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        mem_valid,
    output reg         mem_ready,
    input  wire [11:0] word_addr,
    input  wire [31:0] mem_wdata,
    input  wire [3:0]  mem_wstrb,
    output reg  [31:0] mem_rdata
);

    reg [31:0] mem [0:WORDS-1];

`ifndef SYNTHESIS
    integer init_i;
    initial begin
        for (init_i = 0; init_i < WORDS; init_i = init_i + 1) begin
            mem[init_i] = 32'd0;
        end
        if (MEM_INIT_FILE != "") begin
            $readmemh(MEM_INIT_FILE, mem);
        end
    end
`endif

    // Memory write port (no reset so RAM stays inferable as memory, not gates)
    always @(posedge clk) begin
        if (!rst && mem_valid && !mem_ready) begin
            if (mem_wstrb[0]) mem[word_addr][7:0]   <= mem_wdata[7:0];
            if (mem_wstrb[1]) mem[word_addr][15:8]  <= mem_wdata[15:8];
            if (mem_wstrb[2]) mem[word_addr][23:16] <= mem_wdata[23:16];
            if (mem_wstrb[3]) mem[word_addr][31:24] <= mem_wdata[31:24];
        end
    end

    // Response/handshake registers (synchronous reset matches BRAM write port & PicoRV32)
    always @(posedge clk) begin
        if (rst) begin
            mem_ready <= 1'b0;
            mem_rdata <= 32'd0;
        end else begin
            mem_ready <= 1'b0;
            if (mem_valid && !mem_ready) begin
                mem_rdata <= mem[word_addr];
                mem_ready <= 1'b1;
            end
        end
    end

endmodule

`default_nettype wire
