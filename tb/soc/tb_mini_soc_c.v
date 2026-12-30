`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Testbench: tb_mini_soc_c
// Project: PicoRV32 + Vector Accelerator Mini-SoC (Phase 4E.1)
//
// Description:
//   Self-checking SoC-level verification testbench for bare-metal C firmware
//   running on mini_soc_top. Separate from the Phase 4D assembly testbench
//   (tb/soc/tb_mini_soc.v).
//
//   NEVER drives accelerator operands, opcodes, or commands directly.
//   All memory and MMIO traffic originates from PicoRV32 RV32I instructions.
//
//   Modes (compile-time -DEXPECT_MODE=<n>):
//     0 = PASS          : positive suite (INT+PROTO or FP); checks every EXEC
//                         against independent scoreboard hex, opcode coverage,
//                         cmd/pulse counts, 0 traps, 0 bus_err, sig=0x600D600D
//     1 = BUS_ERR       : expects sticky bus_err==1 on unmapped 0x6000_0000
//     2 = TRAP_ILL      : expects CPU trap==1 on illegal insn (0x00000000)
//     3 = TRAP_MISALIGN : expects CPU trap==1 on misaligned lw (0x00003802)
//     4 = BAD_SIG_CORR  : expects debug_sig==0xBAD0E001 (corrupted expectation)
//
//   Error accounting uses a per-cycle blocking accumulator so simultaneous
//   errors in the same clock cycle are NEVER lost/overwritten.
//
//   Focused VCD excludes dut.u_ram.mem array.
// ============================================================================

`ifndef FW_HEX
`define FW_HEX "sim/soc_c/test_suite_int.hex"
`endif

`ifndef VCD_FILE
`define VCD_FILE "sim/soc_c/tb_mini_soc_c_int.vcd"
`endif

`ifndef EXP_HEX
`define EXP_HEX ""
`endif

`ifndef EXP_COUNT
`define EXP_COUNT 0
`endif

`ifndef EXP_OP_MASK
`define EXP_OP_MASK 16'h0000
`endif

`ifndef EXPECT_MODE
`define EXPECT_MODE 0
`endif

`ifndef ALLOW_PROTO_ERR
`define ALLOW_PROTO_ERR 0
`endif

`ifndef MAX_CYCLES
`define MAX_CYCLES 200000
`endif

`ifndef SUITE_NAME
`define SUITE_NAME "C_SUITE"
`endif

module tb_mini_soc_c;

    localparam [31:0] PASS_SIG        = 32'h600D600D;
    localparam [31:0] NEG_CORRUPT_SIG = 32'hBAD0E001;

    localparam [31:0] ACCEL_CMD_ADDR  = 32'h4000_0014;
    localparam [31:0] CMD_LOAD_A      = 32'h0000_0001;
    localparam [31:0] CMD_LOAD_B      = 32'h0000_0002;
    localparam [31:0] CMD_EXEC        = 32'h0000_0004;
    localparam [31:0] CMD_CLR_STAT    = 32'h0000_0008;

    localparam integer MODE_PASS          = 0;
    localparam integer MODE_BUS_ERR       = 1;
    localparam integer MODE_TRAP_ILL      = 2;
    localparam integer MODE_TRAP_MISALIGN = 3;
    localparam integer MODE_BAD_SIG_CORR  = 4;

    localparam integer MAX_SB_ENTRIES = 256;

    reg         clk;
    reg         rst;
    wire        trap;
    wire        bus_err;
    wire [31:0] debug_sig;
    wire        debug_sig_valid;

    // 100 MHz nominal simulation clock (NOT a measured Fmax)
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

    // Focused VCD (excludes dut.u_ram.mem array)
    initial begin
        $dumpfile(`VCD_FILE);
        $dumpvars(1, tb_mini_soc_c);
        $dumpvars(1, dut);
        $dumpvars(1, dut.u_ram);
        $dumpvars(1, dut.u_accel);
        $dumpvars(1, dut.u_accel.u_vector_unified_alu);
    end

    // Independent expected-vector scoreboard loaded from Python-generated hex
    reg [3:0]    sb_op    [0:MAX_SB_ENTRIES-1];
    reg [127:0]  sb_res   [0:MAX_SB_ENTRIES-1];
    reg [31:0]   sb_flags [0:MAX_SB_ENTRIES-1];
    reg [3:0]    tmp_op;
    reg [127:0]  tmp_res;
    reg [31:0]   tmp_flags;
    reg [1023:0] sb_line;
    reg [255:0]  sb_extra;
    integer      sb_loaded;
    integer      sb_fd;
    integer      sb_scan;
    integer      sb_len;
    integer      sb_line_no;
    integer      sb_i;

    initial begin
        sb_loaded  = 0;
        sb_line_no = 0;
        for (sb_i = 0; sb_i < MAX_SB_ENTRIES; sb_i = sb_i + 1) begin
            sb_op[sb_i]    = 4'd0;
            sb_res[sb_i]   = 128'd0;
            sb_flags[sb_i] = 32'd0;
        end
        if (`EXP_COUNT > 0) begin
            sb_fd = $fopen(`EXP_HEX, "r");
            if (sb_fd == 0) begin
                $display("[FAIL] Could not open expected scoreboard file: %s", `EXP_HEX);
                $fatal(1, "Missing scoreboard file");
            end
            // Line-oriented parser ($fgets + $sscanf) guarantees forward progress
            // and aborts immediately on malformed or trailing-token records.
            while (!$feof(sb_fd)) begin
                sb_line = 1024'd0;
                sb_len  = $fgets(sb_line, sb_fd);
                if (sb_len > 0) begin
                    sb_line_no = sb_line_no + 1;
                    sb_scan = $sscanf(sb_line, "%h %h %h %s",
                                      tmp_op, tmp_res, tmp_flags, sb_extra);
                    if (sb_scan == -1 || sb_scan == 0) begin
                        if ($sscanf(sb_line, "%s", sb_extra) == 1) begin
                            $display("[FAIL] Malformed scoreboard line %0d in %s", sb_line_no, `EXP_HEX);
                            $fclose(sb_fd);
                            $fatal(1, "Malformed scoreboard record");
                        end
                    end else if (sb_scan != 3) begin
                        $display("[FAIL] Malformed scoreboard line %0d (tokens=%0d) in %s",
                                 sb_line_no, sb_scan, `EXP_HEX);
                        $fclose(sb_fd);
                        $fatal(1, "Malformed scoreboard record");
                    end else if (sb_loaded >= MAX_SB_ENTRIES) begin
                        $display("[FAIL] Scoreboard overflow (>%0d entries) in %s",
                                 MAX_SB_ENTRIES, `EXP_HEX);
                        $fclose(sb_fd);
                        $fatal(1, "Scoreboard overflow");
                    end else begin
                        sb_op[sb_loaded]    = tmp_op;
                        sb_res[sb_loaded]   = tmp_res;
                        sb_flags[sb_loaded] = tmp_flags;
                        sb_loaded           = sb_loaded + 1;
                    end
                end
            end
            $fclose(sb_fd);
            if (sb_loaded != `EXP_COUNT) begin
                $display("[FAIL] Scoreboard entry count mismatch: loaded=%0d expected=%0d",
                         sb_loaded, `EXP_COUNT);
                $fatal(1, "Scoreboard count mismatch");
            end
        end
    end

    // Monitoring & error counters
    integer cycle_cnt;
    integer instr_fetches;
    integer ram_data_reads;
    integer ram_data_writes;
    integer accel_mmio_reads;
    integer accel_mmio_writes;
    integer dbg_reads;
    integer dbg_writes;
    integer bus_err_txs;
    integer cmd_load_a_cnt;
    integer cmd_load_b_cnt;
    integer cmd_exec_cnt;
    integer cmd_clr_cnt;
    integer cmd_invalid_cnt;
    integer alu_ce_pulses;
    integer xz_err_cnt;
    integer proto_err_seen;
    integer exec_checks_passed;
    integer exec_checks_failed;
    integer opcode_cov_cnt [0:15];
    reg [15:0] opcode_cov_mask;

    reg        sig_seen;
    reg [31:0] sig_captured;
    reg        trap_seen;
    reg        bus_err_seen;
    reg        unmapped_addr_seen;
    reg [31:0] bus_err_addr_captured;
    reg        check_exec_pending;
    integer    exec_idx;
    reg [3:0]  exec_op_latched;
    reg        prev_alu_ce;
    integer    settle_cnt;
    reg        done_sim;
    integer    error_cnt;
    integer    cycle_errs;
    integer    k;

    // Per-cycle bus monitoring with non-overwriting error accumulation
    always @(posedge clk) begin
        if (rst) begin
            cycle_cnt             <= 0;
            instr_fetches         <= 0;
            ram_data_reads        <= 0;
            ram_data_writes       <= 0;
            accel_mmio_reads      <= 0;
            accel_mmio_writes     <= 0;
            dbg_reads             <= 0;
            dbg_writes            <= 0;
            bus_err_txs           <= 0;
            cmd_load_a_cnt        <= 0;
            cmd_load_b_cnt        <= 0;
            cmd_exec_cnt          <= 0;
            cmd_clr_cnt           <= 0;
            cmd_invalid_cnt       <= 0;
            alu_ce_pulses         <= 0;
            xz_err_cnt            <= 0;
            proto_err_seen        <= 0;
            exec_checks_passed    <= 0;
            exec_checks_failed    <= 0;
            opcode_cov_mask       <= 16'h0000;
            sig_seen              <= 1'b0;
            sig_captured          <= 32'd0;
            trap_seen             <= 1'b0;
            bus_err_seen          <= 1'b0;
            unmapped_addr_seen    <= 1'b0;
            bus_err_addr_captured <= 32'd0;
            check_exec_pending    <= 1'b0;
            exec_idx              <= 0;
            exec_op_latched       <= 4'd0;
            prev_alu_ce           <= 1'b0;
            settle_cnt            <= 0;
            done_sim              <= 1'b0;
            error_cnt             <= 0;
            for (k = 0; k < 16; k = k + 1) begin
                opcode_cov_cnt[k] <= 0;
            end
        end else if (!done_sim) begin
            cycle_errs = 0;
            cycle_cnt <= cycle_cnt + 1;

            // Unexpected X/Z check on control & bus signals
            // Note: mem_instr/mem_addr/mem_wstrb/mem_wdata are qualified by mem_valid==1
            // because upstream picorv32 leaves mem_instr X while mem_valid==0 post-reset.
            if ((^dut.mem_valid === 1'bx) || (^dut.mem_ready === 1'bx) ||
                (^trap === 1'bx) || (^bus_err === 1'bx) ||
                (^debug_sig_valid === 1'bx)) begin
                $display("[FAIL] X/Z on control/bus at cycle %0d: mv=%b mr=%b trap=%b berr=%b dbgv=%b",
                         cycle_cnt, dut.mem_valid, dut.mem_ready, trap, bus_err, debug_sig_valid);
                xz_err_cnt <= xz_err_cnt + 1;
                cycle_errs = cycle_errs + 1;
            end
            if (dut.mem_valid === 1'b1) begin
                if ((^dut.mem_instr === 1'bx) || (^dut.mem_addr === 1'bx) || (^dut.mem_wstrb === 1'bx)) begin
                    $display("[FAIL] X/Z on mem_instr/mem_addr/mem_wstrb at cycle %0d (mi=%b addr=%h wstrb=%b)",
                             cycle_cnt, dut.mem_instr, dut.mem_addr, dut.mem_wstrb);
                    xz_err_cnt <= xz_err_cnt + 1;
                    cycle_errs = cycle_errs + 1;
                end
                if ((dut.mem_wstrb != 4'b0000) && (^dut.mem_wdata === 1'bx)) begin
                    $display("[FAIL] X/Z detected on mem_wdata at cycle %0d", cycle_cnt);
                    xz_err_cnt <= xz_err_cnt + 1;
                    cycle_errs = cycle_errs + 1;
                end
            end
            if (dut.mem_valid && dut.mem_ready && (dut.mem_wstrb == 4'b0000)) begin
                if (^dut.mem_rdata === 1'bx) begin
                    $display("[FAIL] X/Z detected on mem_rdata at cycle %0d (addr=0x%08h)", cycle_cnt, dut.mem_addr);
                    xz_err_cnt <= xz_err_cnt + 1;
                    cycle_errs = cycle_errs + 1;
                end
            end

            // Track accelerator enable pulse integrity
            if (dut.u_accel.alu_ce_q && !prev_alu_ce) begin
                alu_ce_pulses <= alu_ce_pulses + 1;
            end
            if (dut.u_accel.alu_ce_q && prev_alu_ce) begin
                $display("[FAIL] u_accel.alu_ce_q held high >1 cycle at cycle %0d", cycle_cnt);
                cycle_errs = cycle_errs + 1;
            end
            prev_alu_ce <= dut.u_accel.alu_ce_q;

            // Track proto_err assertion
            if (dut.u_accel.proto_err_q) begin
                proto_err_seen <= 1;
                if (`EXPECT_MODE == MODE_PASS && !`ALLOW_PROTO_ERR) begin
                    $display("[FAIL] Unexpected accelerator proto_err asserted at cycle %0d", cycle_cnt);
                    cycle_errs = cycle_errs + 1;
                end
            end

            // Independent scoreboard verification on EXEC completion
            if (check_exec_pending) begin
                check_exec_pending <= 1'b0;
                if (`EXP_COUNT > 0) begin
                    if (exec_idx > `EXP_COUNT) begin
                        $display("[FAIL] Duplicate/extra EXEC #%0d (expected max %0d) at cycle %0d",
                                 exec_idx, `EXP_COUNT, cycle_cnt);
                        exec_checks_failed <= exec_checks_failed + 1;
                        cycle_errs = cycle_errs + 1;
                    end else begin
                        if (exec_op_latched !== sb_op[exec_idx - 1]) begin
                            $display("[FAIL] EXEC #%0d opcode mismatch: got=%0d exp=%0d",
                                     exec_idx, exec_op_latched, sb_op[exec_idx - 1]);
                            exec_checks_failed <= exec_checks_failed + 1;
                            cycle_errs = cycle_errs + 1;
                        end else if ((dut.u_accel.res_snap_q !== sb_res[exec_idx - 1]) ||
                                     ({20'd0, dut.u_accel.unf_snap_q, dut.u_accel.exc_snap_q, dut.u_accel.ovf_snap_q} !== sb_flags[exec_idx - 1])) begin
                            $display("[FAIL] EXEC #%0d (op=%0d) snapshot mismatch at cycle %0d:",
                                     exec_idx, exec_op_latched, cycle_cnt);
                            $display("       got_res=%032h exp_res=%032h",
                                     dut.u_accel.res_snap_q, sb_res[exec_idx - 1]);
                            $display("       got_flg=%08h exp_flg=%08h",
                                     {20'd0, dut.u_accel.unf_snap_q, dut.u_accel.exc_snap_q, dut.u_accel.ovf_snap_q},
                                     sb_flags[exec_idx - 1]);
                            exec_checks_failed <= exec_checks_failed + 1;
                            cycle_errs = cycle_errs + 1;
                        end else begin
                            exec_checks_passed <= exec_checks_passed + 1;
                        end
                    end
                end
            end

            // Completed valid/ready bus transactions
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
                                    exec_op_latched    <= dut.u_accel.opcode_q;
                                    opcode_cov_mask[dut.u_accel.opcode_q] <= 1'b1;
                                    opcode_cov_cnt[dut.u_accel.opcode_q]  <= opcode_cov_cnt[dut.u_accel.opcode_q] + 1;
                                    check_exec_pending <= 1'b1;
                                end
                                CMD_CLR_STAT: cmd_clr_cnt <= cmd_clr_cnt + 1;
                                default: begin
                                    cmd_invalid_cnt <= cmd_invalid_cnt + 1;
                                    if (!`ALLOW_PROTO_ERR) begin
                                        $display("[FAIL] Unexpected invalid accel CMD 0x%08h at cycle %0d",
                                                 dut.mem_wdata, cycle_cnt);
                                        cycle_errs = cycle_errs + 1;
                                    end
                                end
                            endcase
                        end
                    end
                end else if (dut.sel_dbg) begin
                    if (dut.mem_wstrb == 4'b0000) begin
                        dbg_reads <= dbg_reads + 1;
                    end else if (dut.mem_wstrb == 4'b1111) begin
                        dbg_writes <= dbg_writes + 1;
                    end
                end else if (dut.sel_bus_err) begin
                    bus_err_txs <= bus_err_txs + 1;
                    bus_err_addr_captured <= dut.mem_addr;
                    if (dut.mem_addr == 32'h6000_0000) begin
                        unmapped_addr_seen <= 1'b1;
                    end
                end
            end

            // Trap and bus error tracking
            if (trap) begin
                trap_seen <= 1'b1;
                if (`EXPECT_MODE == MODE_PASS || `EXPECT_MODE == MODE_BUS_ERR || `EXPECT_MODE == MODE_BAD_SIG_CORR) begin
                    $display("[FAIL] Unexpected CPU trap at cycle %0d (mem_addr=0x%08h)", cycle_cnt, dut.mem_addr);
                    cycle_errs = cycle_errs + 1;
                end
                if (`EXPECT_MODE == MODE_TRAP_ILL || `EXPECT_MODE == MODE_TRAP_MISALIGN) begin
                    done_sim <= 1'b1;
                end
            end

            if (bus_err) begin
                bus_err_seen <= 1'b1;
                if (`EXPECT_MODE != MODE_BUS_ERR) begin
                    $display("[FAIL] Unexpected system bus_err at cycle %0d (mem_addr=0x%08h)", cycle_cnt, dut.mem_addr);
                    cycle_errs = cycle_errs + 1;
                end
            end

            // Debug signature capture
            if (debug_sig_valid) begin
                if (!sig_seen) begin
                    sig_seen     <= 1'b1;
                    sig_captured <= debug_sig;
                    $display("[INFO] Debug signature captured at cycle %0d: 0x%08h", cycle_cnt, debug_sig);
                end else begin
                    $display("[FAIL] Duplicate debug signature write (0x%08h) at cycle %0d", debug_sig, cycle_cnt);
                    cycle_errs = cycle_errs + 1;
                end
            end

            // Accumulate all errors discovered this clock cycle
            error_cnt <= error_cnt + cycle_errs;

            // End-of-simulation criteria
            if (sig_seen) begin
                settle_cnt <= settle_cnt + 1;
                if (settle_cnt == 16) begin
                    done_sim <= 1'b1;
                end
            end else if (cycle_cnt >= `MAX_CYCLES) begin
                $display("[FAIL] Simulation timeout after %0d cycles", cycle_cnt);
                error_cnt <= error_cnt + cycle_errs + 1;
                done_sim  <= 1'b1;
            end
        end
    end

    // Reset & final verdict
    initial begin
        $display("======================================================================");
        $display("Phase 4E.1 C-Firmware Mini-SoC Verification: %s", `SUITE_NAME);
        $display("Firmware hex : %s", `FW_HEX);
        $display("Expect mode  : %0d  (0=PASS,1=BUS_ERR,2=TRAP_ILL,3=TRAP_MISALIGN,4=BAD_SIG)", `EXPECT_MODE);
        $display("VCD output   : %s (excludes dut.u_ram.mem)", `VCD_FILE);
        $display("======================================================================");

        rst = 1'b1;
        repeat (5) @(posedge clk);
        @(negedge clk);
        rst = 1'b0;

        wait (done_sim === 1'b1);
        @(posedge clk);

        case (`EXPECT_MODE)
            MODE_PASS: begin
                if (!sig_seen || sig_captured !== PASS_SIG) begin
                    $display("[FAIL] Expected PASS_SIG 0x%08h, got seen=%0b sig=0x%08h",
                             PASS_SIG, sig_seen, sig_captured);
                    error_cnt = error_cnt + 1;
                end
                if (instr_fetches == 0) begin
                    $display("[FAIL] Zero instruction fetches observed.");
                    error_cnt = error_cnt + 1;
                end
                if (cmd_exec_cnt != `EXP_COUNT) begin
                    $display("[FAIL] EXEC count mismatch: got=%0d exp=%0d", cmd_exec_cnt, `EXP_COUNT);
                    error_cnt = error_cnt + 1;
                end
                if (exec_checks_passed != `EXP_COUNT || exec_checks_failed != 0) begin
                    $display("[FAIL] Scoreboard mismatch: passed=%0d failed=%0d exp=%0d",
                             exec_checks_passed, exec_checks_failed, `EXP_COUNT);
                    error_cnt = error_cnt + 1;
                end
                if (opcode_cov_mask !== `EXP_OP_MASK) begin
                    $display("[FAIL] Opcode coverage mismatch: got=0x%04h exp=0x%04h",
                             opcode_cov_mask, `EXP_OP_MASK);
                    error_cnt = error_cnt + 1;
                end
                if (alu_ce_pulses != (cmd_load_a_cnt + cmd_load_b_cnt)) begin
                    $display("[FAIL] alu_ce_q pulse count (%0d) != LOAD_A+LOAD_B (%0d)",
                             alu_ce_pulses, cmd_load_a_cnt + cmd_load_b_cnt);
                    error_cnt = error_cnt + 1;
                end
                if (dbg_writes != 1) begin
                    $display("[FAIL] Expected 1 debug signature write, got %0d", dbg_writes);
                    error_cnt = error_cnt + 1;
                end
                if (trap_seen || bus_err_seen) begin
                    $display("[FAIL] Unexpected trap=%0b or bus_err=%0b", trap_seen, bus_err_seen);
                    error_cnt = error_cnt + 1;
                end
                if (`ALLOW_PROTO_ERR && proto_err_seen == 0) begin
                    $display("[FAIL] Protocol error suite did not exercise proto_err.");
                    error_cnt = error_cnt + 1;
                end
            end

            MODE_BUS_ERR: begin
                if (!bus_err_seen || !unmapped_addr_seen || bus_err_txs == 0) begin
                    $display("[FAIL] Expected bus_err on 0x60000000 (seen=%0b unmapped=%0b txs=%0d)",
                             bus_err_seen, unmapped_addr_seen, bus_err_txs);
                    error_cnt = error_cnt + 1;
                end
                if (trap_seen) begin
                    $display("[FAIL] Unexpected CPU trap in BUS_ERR negative test.");
                    error_cnt = error_cnt + 1;
                end
                if (!sig_seen || sig_captured !== 32'hBAD0B001) begin
                    $display("[FAIL] Expected marker 0xBAD0B001, got seen=%0b sig=0x%08h",
                             sig_seen, sig_captured);
                    error_cnt = error_cnt + 1;
                end
            end

            MODE_TRAP_ILL: begin
                if (!trap_seen) begin
                    $display("[FAIL] Expected CPU trap on illegal instruction.");
                    error_cnt = error_cnt + 1;
                end
                if (bus_err_seen || sig_seen) begin
                    $display("[FAIL] Illegal insn must trap before bus_err (%0b) or sig (%0b).",
                             bus_err_seen, sig_seen);
                    error_cnt = error_cnt + 1;
                end
            end

            MODE_TRAP_MISALIGN: begin
                if (!trap_seen) begin
                    $display("[FAIL] Expected CPU trap on misaligned load.");
                    error_cnt = error_cnt + 1;
                end
                if (bus_err_seen || sig_seen) begin
                    $display("[FAIL] Misaligned load must trap before bus_err (%0b) or sig (%0b).",
                             bus_err_seen, sig_seen);
                    error_cnt = error_cnt + 1;
                end
            end

            MODE_BAD_SIG_CORR: begin
                if (!sig_seen || sig_captured !== NEG_CORRUPT_SIG) begin
                    $display("[FAIL] Expected corrupted-expectation signature 0x%08h, got seen=%0b sig=0x%08h",
                             NEG_CORRUPT_SIG, sig_seen, sig_captured);
                    error_cnt = error_cnt + 1;
                end
                if (trap_seen || bus_err_seen || proto_err_seen != 0) begin
                    $display("[FAIL] Unexpected fault during corrupted-expectation test.");
                    error_cnt = error_cnt + 1;
                end
            end

            default: begin
                $display("[FAIL] Unknown EXPECT_MODE=%0d", `EXPECT_MODE);
                error_cnt = error_cnt + 1;
            end
        endcase

        $display("----------------------------------------------------------------------");
        $display("Executed cycles      : %0d", cycle_cnt);
        $display("Instruction fetches  : %0d", instr_fetches);
        $display("RAM data R / W       : %0d / %0d", ram_data_reads, ram_data_writes);
        $display("Accel MMIO R / W     : %0d / %0d", accel_mmio_reads, accel_mmio_writes);
        $display("Debug R / W          : %0d / %0d", dbg_reads, dbg_writes);
        $display("BusError txs (addr)  : %0d (0x%08h)", bus_err_txs, bus_err_addr_captured);
        $display("Accel CMDs A/B/E/C/I : %0d / %0d / %0d / %0d / %0d",
                 cmd_load_a_cnt, cmd_load_b_cnt, cmd_exec_cnt, cmd_clr_cnt, cmd_invalid_cnt);
        $display("alu_ce_q pulses      : %0d", alu_ce_pulses);
        $display("Scoreboard OK / FAIL : %0d / %0d (expected %0d)",
                 exec_checks_passed, exec_checks_failed, `EXP_COUNT);
        $display("Opcode cov mask      : 0x%04h (expected 0x%04h)", opcode_cov_mask, `EXP_OP_MASK);
        if (`EXPECT_MODE == MODE_PASS) begin
            $write("Per-opcode EXEC cnt  :");
            for (k = 0; k < 16; k = k + 1) begin
                $write(" %0d:%0d", k, opcode_cov_cnt[k]);
            end
            $write("\n");
        end
        $display("Trap/BusErr/ProtoErr : %0b / %0b / %0d", trap_seen, bus_err_seen, proto_err_seen);
        $display("X/Z bus errors       : %0d", xz_err_cnt);
        $display("Debug signature      : 0x%08h (seen=%0b writes=%0d)", sig_captured, sig_seen, dbg_writes);
        $display("Total errors         : %0d", error_cnt);
        $display("======================================================================");

        if (error_cnt != 0) begin
            $display("RESULT: FAIL");
            $fatal(1, "tb_mini_soc_c (%s) failed with %0d error(s).", `SUITE_NAME, error_cnt);
        end else begin
            $display("RESULT: PASS");
            $finish;
        end
    end

endmodule

`default_nettype wire
