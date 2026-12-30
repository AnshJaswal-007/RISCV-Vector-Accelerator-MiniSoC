`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Testbench: tb_mini_soc
// Project: PicoRV32 + Vector Accelerator Mini-SoC (Phase 4D)
//
// Description:
//   Self-checking SoC-level verification testbench for mini_soc_top.
//   This testbench NEVER drives accelerator operands, opcodes, or commands
//   directly. All RAM, MMIO, and debug signature transactions originate
//   solely from RV32I instructions fetched and executed by PicoRV32.
//
//   Monitors bus traffic, accelerator handshake/enable pulses, independent
//   golden snapshots on each EXEC completion, trap/bus_err/proto_err status,
//   and debug signature output. Exits nonzero on any failure or timeout.
//
//   Focused VCD excludes dut.u_ram.mem so waveforms stay compact.
// ============================================================================

`ifndef FW_HEX
`define FW_HEX "firmware/smoke.hex"
`endif

`ifndef VCD_FILE
`define VCD_FILE "sim/soc/tb_mini_soc.vcd"
`endif

`ifndef MAX_CYCLES
`define MAX_CYCLES 20000
`endif

module tb_mini_soc;

    localparam [31:0] PASS_SIG = 32'h600D600D;

    localparam [31:0] ACCEL_CMD_ADDR = 32'h4000_0014;
    localparam [31:0] CMD_LOAD_A     = 32'h0000_0001;
    localparam [31:0] CMD_LOAD_B     = 32'h0000_0002;
    localparam [31:0] CMD_EXEC       = 32'h0000_0004;
    localparam [31:0] CMD_CLR_STAT   = 32'h0000_0008;

    reg         clk;
    reg         rst;
    wire        trap;
    wire        bus_err;
    wire [31:0] debug_sig;
    wire        debug_sig_valid;

    // 100 MHz nominal simulation clock (10 ns period; NOT a measured Fmax)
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

    // ------------------------------------------------------------------------
    // Focused VCD dump (explicitly excludes dut.u_ram.mem array)
    // ------------------------------------------------------------------------
    initial begin
        $dumpfile(`VCD_FILE);
        $dumpvars(1, tb_mini_soc);
        $dumpvars(1, dut);
        $dumpvars(1, dut.u_ram);
        $dumpvars(1, dut.u_accel);
        $dumpvars(1, dut.u_accel.u_vector_unified_alu);
    end

    // ------------------------------------------------------------------------
    // Scoreboard & bus monitoring counters
    // ------------------------------------------------------------------------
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
    integer alu_ce_pulses;
    integer dbg_writes;
    integer error_cnt;
    integer exec_checks_passed;
    reg     sig_seen;
    reg [31:0] sig_captured;
    reg     check_exec_pending;
    integer exec_idx;
    reg     prev_alu_ce;
    integer settle_cnt;
    reg     done_sim;

    // Expected independent golden results for the 4 smoke EXEC operations
    // (ADD=11, OR=4, AND=5, FADD=0)
    task check_exec_snapshot;
        input integer idx;
        input [127:0] got_res;
        input [31:0]  got_flags;
        reg   [127:0] exp_res;
        reg   [31:0]  exp_flags;
        begin
            case (idx)
                1: begin
                    // INT ADD (op=11)
                    exp_res   = 128'h80000001_12345687_00000023_00000000;
                    exp_flags = 32'h00000001;
                end
                2: begin
                    // INT OR (op=4)
                    exp_res   = 128'h80000001_1234567F_0000001B_FFFFFFFF;
                    exp_flags = 32'h00000000;
                end
                3: begin
                    // INT AND (op=5)
                    exp_res   = 128'h00000000_00000008_00000008_00000001;
                    exp_flags = 32'h00000000;
                end
                4: begin
                    // FP32 FADD (op=0)
                    exp_res   = 128'h7FC00000_00000000_3F800002_40700000;
                    exp_flags = 32'h00000080;
                end
                default: begin
                    exp_res   = 128'd0;
                    exp_flags = 32'd0;
                    $display("[FAIL] Unexpected extra EXEC command #%0d at cycle %0d", idx, cycle_cnt);
                    error_cnt = error_cnt + 1;
                end
            endcase

            if (idx >= 1 && idx <= 4) begin
                if (^got_res === 1'bx || ^got_flags === 1'bx) begin
                    $display("[FAIL] EXEC #%0d produced X/Z: res=%032h flags=%08h", idx, got_res, got_flags);
                    error_cnt = error_cnt + 1;
                end else if (got_res !== exp_res || got_flags !== exp_flags) begin
                    $display("[FAIL] EXEC #%0d mismatch at cycle %0d:", idx, cycle_cnt);
                    $display("       got_res  = %032h  exp_res  = %032h", got_res, exp_res);
                    $display("       got_flg  = %08h          exp_flg  = %08h", got_flags, exp_flags);
                    error_cnt = error_cnt + 1;
                end else begin
                    $display("[PASS] EXEC #%0d snapshot verified at cycle %0d: res=%032h flags=%08h",
                             idx, cycle_cnt, got_res, got_flags);
                    exec_checks_passed = exec_checks_passed + 1;
                end
            end
        end
    endtask

    // Monitor signals on every rising edge after reset
    always @(posedge clk) begin
        if (rst) begin
            cycle_cnt          <= 0;
            instr_fetches      <= 0;
            ram_data_reads     <= 0;
            ram_data_writes    <= 0;
            accel_mmio_reads   <= 0;
            accel_mmio_writes  <= 0;
            cmd_load_a_cnt     <= 0;
            cmd_load_b_cnt     <= 0;
            cmd_exec_cnt       <= 0;
            cmd_clr_cnt        <= 0;
            alu_ce_pulses      <= 0;
            dbg_writes         <= 0;
            error_cnt          <= 0;
            exec_checks_passed <= 0;
            sig_seen           <= 1'b0;
            sig_captured       <= 32'd0;
            check_exec_pending <= 1'b0;
            exec_idx           <= 0;
            prev_alu_ce        <= 1'b0;
            settle_cnt         <= 0;
            done_sim           <= 1'b0;
        end else if (!done_sim) begin
            cycle_cnt <= cycle_cnt + 1;

            // Count alu_ce_q rising edges (must equal exactly LOAD_A + LOAD_B)
            if (dut.u_accel.alu_ce_q && !prev_alu_ce) begin
                alu_ce_pulses <= alu_ce_pulses + 1;
            end
            if (dut.u_accel.alu_ce_q && prev_alu_ce) begin
                $display("[FAIL] u_accel.alu_ce_q held high >1 cycle at cycle %0d", cycle_cnt);
                error_cnt <= error_cnt + 1;
            end
            prev_alu_ce <= dut.u_accel.alu_ce_q;

            // Pending EXEC snapshot check (one cycle after accel_ready)
            if (check_exec_pending) begin
                check_exec_pending <= 1'b0;
                check_exec_snapshot(
                    exec_idx,
                    dut.u_accel.res_snap_q,
                    {20'd0, dut.u_accel.unf_snap_q, dut.u_accel.exc_snap_q, dut.u_accel.ovf_snap_q}
                );
            end

            // Bus handshake monitoring (completed transactions only)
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
                                CMD_EXEC: begin
                                    cmd_exec_cnt       <= cmd_exec_cnt + 1;
                                    exec_idx           <= exec_idx + 1;
                                    check_exec_pending <= 1'b1;
                                end
                                CMD_CLR_STAT: cmd_clr_cnt <= cmd_clr_cnt + 1;
                                default: begin
                                    $display("[FAIL] Invalid accel CMD 0x%08h at cycle %0d", dut.mem_wdata, cycle_cnt);
                                    error_cnt <= error_cnt + 1;
                                end
                            endcase
                        end
                    end
                end else if (dut.sel_dbg) begin
                    if (dut.mem_wstrb == 4'b1111) begin
                        dbg_writes <= dbg_writes + 1;
                    end
                end
            end

            // Trap and bus error checks
            if (trap) begin
                $display("[FAIL] Unexpected CPU trap asserted at cycle %0d (mem_addr=0x%08h)", cycle_cnt, dut.mem_addr);
                error_cnt <= error_cnt + 1;
                done_sim  <= 1'b1;
            end
            if (bus_err) begin
                $display("[FAIL] Unexpected system bus_err asserted at cycle %0d (mem_addr=0x%08h)", cycle_cnt, dut.mem_addr);
                error_cnt <= error_cnt + 1;
                done_sim  <= 1'b1;
            end
            if (dut.u_accel.proto_err_q) begin
                $display("[FAIL] Unexpected accelerator proto_err asserted at cycle %0d", cycle_cnt);
                error_cnt <= error_cnt + 1;
                done_sim  <= 1'b1;
            end

            // Capture debug signature write
            if (debug_sig_valid) begin
                if (!sig_seen) begin
                    sig_seen     <= 1'b1;
                    sig_captured <= debug_sig;
                    $display("[INFO] Debug signature captured at cycle %0d: 0x%08h", cycle_cnt, debug_sig);
                end else begin
                    $display("[FAIL] Duplicate debug signature write (0x%08h) at cycle %0d", debug_sig, cycle_cnt);
                    error_cnt <= error_cnt + 1;
                end
            end

            // Allow a few cycles after signature write to ensure no trailing fault/duplicate
            if (sig_seen) begin
                settle_cnt <= settle_cnt + 1;
                if (settle_cnt == 16) begin
                    done_sim <= 1'b1;
                end
            end else if (cycle_cnt >= `MAX_CYCLES) begin
                $display("[FAIL] Simulation timeout after %0d cycles (no debug signature written)", cycle_cnt);
                error_cnt <= error_cnt + 1;
                done_sim  <= 1'b1;
            end
        end
    end

    // Reset sequence and final report
    initial begin
        $display("======================================================================");
        $display("PicoRV32 Mini-SoC Simulation (Phase 4D)");
        $display("Firmware hex : %s", `FW_HEX);
        $display("VCD output   : %s (excludes dut.u_ram.mem)", `VCD_FILE);
        $display("Max cycles   : %0d", `MAX_CYCLES);
        $display("======================================================================");

        rst = 1'b1;
        repeat (5) @(posedge clk);
        @(negedge clk);
        rst = 1'b0;

        wait (done_sim === 1'b1);
        @(posedge clk);

        // Final structural & functional checks
        if (!sig_seen) begin
            $display("[FAIL] Debug signature was never written.");
            error_cnt = error_cnt + 1;
        end else if (sig_captured !== PASS_SIG) begin
            $display("[FAIL] Wrong debug signature: got 0x%08h, expected 0x%08h", sig_captured, PASS_SIG);
            error_cnt = error_cnt + 1;
        end else begin
            $display("[PASS] Debug signature matches PASS_SIG (0x%08h)", sig_captured);
        end

        if (instr_fetches == 0) begin
            $display("[FAIL] No instruction fetches observed.");
            error_cnt = error_cnt + 1;
        end
        if (ram_data_reads == 0 || ram_data_writes == 0) begin
            $display("[FAIL] Expected RAM data reads and writes (rd=%0d, wr=%0d).", ram_data_reads, ram_data_writes);
            error_cnt = error_cnt + 1;
        end
        if (cmd_load_a_cnt != 2 || cmd_load_b_cnt != 2 || cmd_exec_cnt != 4 || cmd_clr_cnt != 0) begin
            $display("[FAIL] Unexpected accelerator command counts: LOAD_A=%0d(exp 2) LOAD_B=%0d(exp 2) EXEC=%0d(exp 4) CLR=%0d(exp 0)",
                     cmd_load_a_cnt, cmd_load_b_cnt, cmd_exec_cnt, cmd_clr_cnt);
            error_cnt = error_cnt + 1;
        end
        if (alu_ce_pulses != (cmd_load_a_cnt + cmd_load_b_cnt)) begin
            $display("[FAIL] alu_ce_q pulse count (%0d) != LOAD_A+LOAD_B (%0d) -> possible duplicate/dropped pulse",
                     alu_ce_pulses, cmd_load_a_cnt + cmd_load_b_cnt);
            error_cnt = error_cnt + 1;
        end
        if (exec_checks_passed != 4) begin
            $display("[FAIL] EXEC snapshot checks passed = %0d (expected 4).", exec_checks_passed);
            error_cnt = error_cnt + 1;
        end
        if (dbg_writes != 1) begin
            $display("[FAIL] Expected exactly 1 debug signature write, got %0d.", dbg_writes);
            error_cnt = error_cnt + 1;
        end

        $display("----------------------------------------------------------------------");
        $display("Executed cycles      : %0d", cycle_cnt);
        $display("Instruction fetches  : %0d", instr_fetches);
        $display("RAM data R / W       : %0d / %0d", ram_data_reads, ram_data_writes);
        $display("Accel MMIO R / W     : %0d / %0d", accel_mmio_reads, accel_mmio_writes);
        $display("Accel CMDs (A/B/E/C) : %0d / %0d / %0d / %0d", cmd_load_a_cnt, cmd_load_b_cnt, cmd_exec_cnt, cmd_clr_cnt);
        $display("alu_ce_q pulses      : %0d", alu_ce_pulses);
        $display("EXEC snapshots OK    : %0d / 4", exec_checks_passed);
        $display("Trap / BusErr / PErr : %0b / %0b / %0b", trap, bus_err, dut.u_accel.proto_err_q);
        $display("Debug signature      : 0x%08h (writes=%0d)", sig_captured, dbg_writes);
        $display("Errors               : %0d", error_cnt);
        $display("======================================================================");

        if (error_cnt != 0) begin
            $display("RESULT: FAIL");
            $fatal(1, "tb_mini_soc failed with %0d error(s).", error_cnt);
        end else begin
            $display("RESULT: PASS");
            $finish;
        end
    end

endmodule

`default_nettype wire
