`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Testbench: tb_mini_soc_bench
// Project: PicoRV32 + Vector Accelerator Mini-SoC (Phase 4E.2)
//
// Description:
//   Self-checking benchmark verification testbench for mini_soc_top.
//   NEVER drives accelerator operands, opcodes, or commands directly.
//   Reads benchmark measurements from the fixed RAM record at 0x0000_3000
//   after firmware completes and writes PASS_SIG (0x600D600D).
//
//   Waveform dumping is DISABLED by default for large benchmark runs.
//   Define -DDUMP_VCD to capture a focused VCD (excluding dut.u_ram.mem).
// ============================================================================

`ifndef FW_HEX
`define FW_HEX "sim/bench/bench_add_xor.hex"
`endif

`ifndef VCD_FILE
`define VCD_FILE "sim/bench/bench_rep_wave.vcd"
`endif

`ifndef SUITE_NAME
`define SUITE_NAME "BENCH"
`endif

`ifndef EXP_SUITE_ID
`define EXP_SUITE_ID 1
`endif

`ifndef EXP_ENTRIES
`define EXP_ENTRIES 8
`endif

`ifndef EXP_EXECS
`define EXP_EXECS 510
`endif

`ifndef MAX_CYCLES
`define MAX_CYCLES 5000000
`endif

module tb_mini_soc_bench;

    localparam [31:0]  PASS_SIG        = 32'h600D600D;
    localparam [31:0]  BENCH_REC_MAGIC = 32'hB4E20001;
    localparam integer BENCH_REC_WORD  = 12'hC00; // 0x0000_3000 >> 2

    localparam [31:0]  ACCEL_CMD_ADDR  = 32'h4000_0014;
    localparam [31:0]  CMD_LOAD_A      = 32'h0000_0001;
    localparam [31:0]  CMD_LOAD_B      = 32'h0000_0002;
    localparam [31:0]  CMD_EXEC        = 32'h0000_0004;
    localparam [31:0]  CMD_CLR_STAT    = 32'h0000_0008;

    reg         clk;
    reg         rst;
    wire        trap;
    wire        bus_err;
    wire [31:0] debug_sig;
    wire        debug_sig_valid;

    // 100 MHz nominal simulation clock (NOT a measured physical Fmax)
    initial clk = 1'b0;
    always #5 clk = ~clk;

    mini_soc_top #(
        .MEM_INIT_FILE (`FW_HEX)
    ) dut (
        .clk             (clk),
        .rst             (rst),
        .trap            (trap),
        .bus_err         (bus_err),
        .debug_sig       (debug_sig),
        .debug_sig_valid (debug_sig_valid)
    );

`ifdef DUMP_VCD
    initial begin
        $dumpfile(`VCD_FILE);
        $dumpvars(1, tb_mini_soc_bench);
        $dumpvars(1, dut);
        $dumpvars(1, dut.u_ram);
        $dumpvars(1, dut.u_accel);
        $dumpvars(1, dut.u_accel.u_vector_unified_alu);
    end
`endif

    integer cycle_cnt;
    integer instr_fetches;
    integer ram_data_reads;
    integer ram_data_writes;
    integer accel_mmio_reads;
    integer accel_mmio_writes;
    integer cmd_load_a_cnt;
    integer cmd_load_b_cnt;
    integer cmd_exec_cnt;
    integer cmd_clr_cnt;
    integer cmd_invalid_cnt;
    integer alu_ce_pulses;
    integer xz_err_cnt;
    integer dbg_writes;
    integer error_cnt;
    integer cycle_errs;
    reg     sig_seen;
    reg [31:0] sig_captured;
    reg     prev_alu_ce;
    integer settle_cnt;
    reg     done_sim;

    // RAM record extraction variables
    reg [31:0] rec_magic;
    reg [31:0] rec_suite;
    reg [31:0] rec_num;
    reg [31:0] rec_errs;
    integer    ei;
    integer    base_w;
    reg [31:0] e_kern, e_len, e_c0, e_c1, e_c2, e_a0, e_a1, e_a2, e_cmed, e_amed, e_pass, e_execs, e_ord;

    always @(posedge clk) begin
        if (rst) begin
            cycle_cnt         <= 0;
            instr_fetches     <= 0;
            ram_data_reads    <= 0;
            ram_data_writes   <= 0;
            accel_mmio_reads  <= 0;
            accel_mmio_writes <= 0;
            cmd_load_a_cnt    <= 0;
            cmd_load_b_cnt    <= 0;
            cmd_exec_cnt      <= 0;
            cmd_clr_cnt       <= 0;
            cmd_invalid_cnt   <= 0;
            alu_ce_pulses     <= 0;
            xz_err_cnt        <= 0;
            dbg_writes        <= 0;
            error_cnt         <= 0;
            sig_seen          <= 1'b0;
            sig_captured      <= 32'd0;
            prev_alu_ce       <= 1'b0;
            settle_cnt        <= 0;
            done_sim          <= 1'b0;
        end else if (!done_sim) begin
            cycle_errs = 0;
            cycle_cnt <= cycle_cnt + 1;

            // Protocol-qualified X/Z checks
            if ((^dut.mem_valid === 1'bx) || (^dut.mem_ready === 1'bx) ||
                (^trap === 1'bx) || (^bus_err === 1'bx) ||
                (^debug_sig_valid === 1'bx)) begin
                $display("[FAIL] X/Z on control signal at cycle %0d", cycle_cnt);
                xz_err_cnt <= xz_err_cnt + 1;
                cycle_errs = cycle_errs + 1;
            end
            if (dut.mem_valid === 1'b1) begin
                if ((^dut.mem_instr === 1'bx) || (^dut.mem_addr === 1'bx) || (^dut.mem_wstrb === 1'bx)) begin
                    $display("[FAIL] X/Z on mem_instr/addr/wstrb at cycle %0d", cycle_cnt);
                    xz_err_cnt <= xz_err_cnt + 1;
                    cycle_errs = cycle_errs + 1;
                end
                if ((dut.mem_wstrb != 4'b0000) && (^dut.mem_wdata === 1'bx)) begin
                    $display("[FAIL] X/Z on mem_wdata at cycle %0d", cycle_cnt);
                    xz_err_cnt <= xz_err_cnt + 1;
                    cycle_errs = cycle_errs + 1;
                end
            end

            // Track alu_ce_q single-cycle pulse integrity
            if (dut.u_accel.alu_ce_q && !prev_alu_ce) begin
                alu_ce_pulses <= alu_ce_pulses + 1;
            end
            if (dut.u_accel.alu_ce_q && prev_alu_ce) begin
                $display("[FAIL] u_accel.alu_ce_q held >1 cycle at cycle %0d", cycle_cnt);
                cycle_errs = cycle_errs + 1;
            end
            prev_alu_ce <= dut.u_accel.alu_ce_q;

            // Completed valid/ready transactions
            if (dut.mem_valid && dut.mem_ready) begin
                if (dut.sel_ram) begin
                    if (dut.mem_instr) begin
                        instr_fetches <= instr_fetches + 1;
                    end else if (dut.mem_wstrb == 4'b0000) begin
                        ram_data_reads <= ram_data_reads + 1;
                    end else begin
                        ram_data_writes <= ram_data_writes + 1;
                    end
                end else if (dut.sel_accel) begin
                    if (dut.mem_wstrb == 4'b0000) begin
                        accel_mmio_reads <= accel_mmio_reads + 1;
                    end else begin
                        accel_mmio_writes <= accel_mmio_writes + 1;
                        if (dut.mem_addr == ACCEL_CMD_ADDR && dut.mem_wstrb == 4'b1111) begin
                            case (dut.mem_wdata)
                                CMD_LOAD_A:   cmd_load_a_cnt <= cmd_load_a_cnt + 1;
                                CMD_LOAD_B:   cmd_load_b_cnt <= cmd_load_b_cnt + 1;
                                CMD_EXEC:     cmd_exec_cnt   <= cmd_exec_cnt + 1;
                                CMD_CLR_STAT: cmd_clr_cnt    <= cmd_clr_cnt + 1;
                                default: begin
                                    $display("[FAIL] Invalid accel CMD 0x%08h at cycle %0d", dut.mem_wdata, cycle_cnt);
                                    cmd_invalid_cnt <= cmd_invalid_cnt + 1;
                                    cycle_errs = cycle_errs + 1;
                                end
                            endcase
                        end
                    end
                end else if (dut.sel_dbg && dut.mem_wstrb == 4'b1111) begin
                    dbg_writes <= dbg_writes + 1;
                end
            end

            // Fault checks
            if (trap) begin
                $display("[FAIL] Unexpected CPU trap at cycle %0d (addr=0x%08h)", cycle_cnt, dut.mem_addr);
                cycle_errs = cycle_errs + 1;
                done_sim <= 1'b1;
            end
            if (bus_err) begin
                $display("[FAIL] Unexpected bus_err at cycle %0d (addr=0x%08h)", cycle_cnt, dut.mem_addr);
                cycle_errs = cycle_errs + 1;
                done_sim <= 1'b1;
            end
            if (dut.u_accel.proto_err_q) begin
                $display("[FAIL] Unexpected accel proto_err at cycle %0d", cycle_cnt);
                cycle_errs = cycle_errs + 1;
                done_sim <= 1'b1;
            end

            if (debug_sig_valid) begin
                if (!sig_seen) begin
                    sig_seen     <= 1'b1;
                    sig_captured <= debug_sig;
                    $display("[INFO] Debug signature captured at cycle %0d: 0x%08h", cycle_cnt, debug_sig);
                end else begin
                    $display("[FAIL] Duplicate debug signature write at cycle %0d", cycle_cnt);
                    cycle_errs = cycle_errs + 1;
                end
            end

            error_cnt <= error_cnt + cycle_errs;

            if (sig_seen) begin
                settle_cnt <= settle_cnt + 1;
                if (settle_cnt == 16) begin
                    done_sim <= 1'b1;
                end
            end else if (cycle_cnt >= `MAX_CYCLES) begin
                $display("[FAIL] Benchmark timeout after %0d cycles", cycle_cnt);
                error_cnt <= error_cnt + cycle_errs + 1;
                done_sim  <= 1'b1;
            end
        end
    end

    initial begin
        $display("======================================================================");
        $display("Phase 4E.2 Benchmark Verification: %s", `SUITE_NAME);
        $display("Firmware hex : %s", `FW_HEX);
`ifdef DUMP_VCD
        $display("VCD output   : %s (excludes dut.u_ram.mem)", `VCD_FILE);
`else
        $display("VCD output   : DISABLED (large benchmark run)");
`endif
        $display("======================================================================");

        rst = 1'b1;
        repeat (5) @(posedge clk);
        @(negedge clk);
        rst = 1'b0;

        wait (done_sim === 1'b1);
        @(posedge clk);

        if (!sig_seen || sig_captured !== PASS_SIG) begin
            $display("[FAIL] Signature mismatch: seen=%0b sig=0x%08h exp=0x%08h",
                     sig_seen, sig_captured, PASS_SIG);
            error_cnt = error_cnt + 1;
        end
        if (cmd_load_a_cnt != `EXP_EXECS || cmd_load_b_cnt != `EXP_EXECS ||
            cmd_exec_cnt != `EXP_EXECS || cmd_invalid_cnt != 0) begin
            $display("[FAIL] Accel CMD count mismatch: A=%0d B=%0d E=%0d I=%0d (exp %0d each, I=0)",
                     cmd_load_a_cnt, cmd_load_b_cnt, cmd_exec_cnt, cmd_invalid_cnt, `EXP_EXECS);
            error_cnt = error_cnt + 1;
        end
        if (alu_ce_pulses != (2 * `EXP_EXECS)) begin
            $display("[FAIL] alu_ce_q pulses=%0d (exp %0d)", alu_ce_pulses, 2 * `EXP_EXECS);
            error_cnt = error_cnt + 1;
        end

        // Read benchmark record directly from RAM @ 0x0000_3000
        rec_magic = dut.u_ram.mem[BENCH_REC_WORD + 0];
        rec_suite = dut.u_ram.mem[BENCH_REC_WORD + 1];
        rec_num   = dut.u_ram.mem[BENCH_REC_WORD + 2];
        rec_errs  = dut.u_ram.mem[BENCH_REC_WORD + 3];

        if (rec_magic !== BENCH_REC_MAGIC || rec_suite !== `EXP_SUITE_ID ||
            rec_num !== `EXP_ENTRIES || rec_errs !== 32'd0) begin
            $display("[FAIL] RAM bench record header invalid: magic=0x%08h suite=%0d num=%0d errs=%0d",
                     rec_magic, rec_suite, rec_num, rec_errs);
            error_cnt = error_cnt + 1;
        end else begin
            for (ei = 0; ei < `EXP_ENTRIES; ei = ei + 1) begin
                base_w  = BENCH_REC_WORD + 4 + (ei * 13);
                e_kern  = dut.u_ram.mem[base_w + 0];
                e_len   = dut.u_ram.mem[base_w + 1];
                e_c0    = dut.u_ram.mem[base_w + 2];
                e_c1    = dut.u_ram.mem[base_w + 3];
                e_c2    = dut.u_ram.mem[base_w + 4];
                e_a0    = dut.u_ram.mem[base_w + 5];
                e_a1    = dut.u_ram.mem[base_w + 6];
                e_a2    = dut.u_ram.mem[base_w + 7];
                e_cmed  = dut.u_ram.mem[base_w + 8];
                e_amed  = dut.u_ram.mem[base_w + 9];
                e_pass  = dut.u_ram.mem[base_w + 10];
                e_execs = dut.u_ram.mem[base_w + 11];
                e_ord   = dut.u_ram.mem[base_w + 12];
                $display("BENCH_ROW suite=%s kern=%0d n=%0d c0=%0d c1=%0d c2=%0d a0=%0d a1=%0d a2=%0d cmed=%0d amed=%0d pass=%0d execs=%0d ord=%0d",
                         `SUITE_NAME, e_kern, e_len, e_c0, e_c1, e_c2, e_a0, e_a1, e_a2, e_cmed, e_amed, e_pass, e_execs, e_ord);
                if (e_pass !== 32'd1) begin
                    $display("[FAIL] Entry %0d (kern=%0d n=%0d) did not pass correctness check!", ei, e_kern, e_len);
                    error_cnt = error_cnt + 1;
                end
            end
        end

        $display("----------------------------------------------------------------------");
        $display("Executed cycles      : %0d", cycle_cnt);
        $display("Instruction fetches  : %0d", instr_fetches);
        $display("RAM data R / W       : %0d / %0d", ram_data_reads, ram_data_writes);
        $display("Accel MMIO R / W     : %0d / %0d", accel_mmio_reads, accel_mmio_writes);
        $display("Accel CMDs A/B/E/C/I : %0d / %0d / %0d / %0d / %0d",
                 cmd_load_a_cnt, cmd_load_b_cnt, cmd_exec_cnt, cmd_clr_cnt, cmd_invalid_cnt);
        $display("alu_ce_q pulses      : %0d", alu_ce_pulses);
        $display("X/Z bus errors       : %0d", xz_err_cnt);
        $display("Total errors         : %0d", error_cnt);
        $display("======================================================================");

        if (error_cnt != 0) begin
            $display("RESULT: FAIL");
            $fatal(1, "tb_mini_soc_bench (%s) failed with %0d error(s).", `SUITE_NAME, error_cnt);
        end else begin
            $display("RESULT: PASS");
            $finish;
        end
    end

endmodule

`default_nettype wire
