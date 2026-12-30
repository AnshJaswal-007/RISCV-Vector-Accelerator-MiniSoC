`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Testbench: tb_mini_soc_opt
// Project: Optimized PicoRV32 Mini-SoC Verification (Phase 5B.2)
//
// Adapts SoC verification for rtl/optimized/mini_soc_top_opt.v without
// modifying archived Phase 4D / 4E.1 / 4E.2 testbenches or firmware.
//
// Modes (-DEXPECT_MODE=<n>):
//   0 = PASS          : checks independent scoreboard (if EXP_COUNT>0), opcode
//                       mask, cmd counts, 0 traps, 0 bus_err, sig=0x600D600D
//   1 = BUS_ERR       : expects sticky bus_err==1 on 0x6000_0000, sig=0xBAD0B001
//   2 = TRAP_ILL      : expects trap==1 on illegal insn (0x00000000)
//   3 = TRAP_MISALIGN : expects trap==1 on misaligned lw (0x00003802)
//   4 = BAD_SIG_CORR  : expects debug_sig==0xBAD0E001 (corrupted expectation)
//   5 = DEMO_CHECK    : runs bench_demo_apps.hex, expects sig=0x600D600D & 17 EXECs
//
// Focused VCD (-DDUMP_CPU_FDIV_VCD): captures ONLY the first CPU-issued FDIV
// blocking EXEC window (excludes dut.u_ram.mem and cpu internals).
// ============================================================================

`ifndef FW_HEX
`define FW_HEX "sim/soc/smoke.hex"
`endif

`ifndef VCD_FILE
`define VCD_FILE "sim/optimized/soc_cpu_fdiv.vcd"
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
`define MAX_CYCLES 400000
`endif

`ifndef SUITE_NAME
`define SUITE_NAME "OPT_SOC"
`endif

module tb_mini_soc_opt;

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
    localparam integer MODE_DEMO_CHECK    = 5;
    localparam integer MAX_SB_ENTRIES     = 256;

    reg         clk;
    reg         rst;
    wire        trap;
    wire        bus_err;
    wire [31:0] debug_sig;
    wire        debug_sig_valid;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    mini_soc_top_opt #(
        .MEM_INIT_FILE (`FW_HEX)
    ) dut (
        .clk             (clk),
        .rst             (rst),
        .trap            (trap),
        .bus_err         (bus_err),
        .debug_sig       (debug_sig),
        .debug_sig_valid (debug_sig_valid)
    );

    // Focused VCD (excludes dut.u_ram.mem and CPU internals)
`ifdef DUMP_CPU_FDIV_VCD
    reg vcd_active;
    reg vcd_done;
    integer vcd_tail;
    initial begin
        vcd_active = 1'b0;
        vcd_done   = 1'b0;
        vcd_tail   = 0;
        $dumpfile(`VCD_FILE);
        $dumpvars(1, tb_mini_soc_opt);
        $dumpvars(1, dut);
        $dumpvars(1, dut.u_accel);
        $dumpvars(1, dut.u_accel.u_vector_unified_alu_opt);
        $dumpoff;
    end
`endif

    // Independent expected-vector scoreboard (line-oriented strict parser)
    reg [3:0]    sb_op    [0:MAX_SB_ENTRIES-1];
    reg [127:0]  sb_res   [0:MAX_SB_ENTRIES-1];
    reg [31:0]   sb_flags [0:MAX_SB_ENTRIES-1];
    reg [3:0]    tmp_op;
    reg [127:0]  tmp_res;
    reg [31:0]   tmp_flags;
    reg [1023:0] sb_line;
    reg [255:0]  sb_extra;
    integer      sb_loaded, sb_fd, sb_scan, sb_len, sb_line_no, sb_i;

    initial begin
        sb_loaded = 0; sb_line_no = 0;
        for (sb_i = 0; sb_i < MAX_SB_ENTRIES; sb_i = sb_i + 1) begin
            sb_op[sb_i] = 4'd0; sb_res[sb_i] = 128'd0; sb_flags[sb_i] = 32'd0;
        end
        if (`EXP_COUNT > 0) begin
            sb_fd = $fopen(`EXP_HEX, "r");
            if (sb_fd == 0) $fatal(1, "Missing scoreboard file: %s", `EXP_HEX);
            while (!$feof(sb_fd)) begin
                sb_line = 1024'd0;
                sb_len = $fgets(sb_line, sb_fd);
                if (sb_len > 0) begin
                    sb_line_no = sb_line_no + 1;
                    sb_scan = $sscanf(sb_line, "%h %h %h %s", tmp_op, tmp_res, tmp_flags, sb_extra);
                    if (sb_scan == -1 || sb_scan == 0) begin
                        if ($sscanf(sb_line, "%s", sb_extra) == 1) begin
                            $fclose(sb_fd); $fatal(1, "Malformed scoreboard line %0d", sb_line_no);
                        end
                    end else if (sb_scan != 3) begin
                        $fclose(sb_fd); $fatal(1, "Malformed scoreboard line %0d (tokens=%0d)", sb_line_no, sb_scan);
                    end else if (sb_loaded >= MAX_SB_ENTRIES) begin
                        $fclose(sb_fd); $fatal(1, "Scoreboard overflow");
                    end else begin
                        sb_op[sb_loaded]    = tmp_op;
                        sb_res[sb_loaded]   = tmp_res;
                        sb_flags[sb_loaded] = tmp_flags;
                        sb_loaded           = sb_loaded + 1;
                    end
                end
            end
            $fclose(sb_fd);
            if (sb_loaded != `EXP_COUNT) $fatal(1, "Scoreboard count mismatch: %0d vs %0d", sb_loaded, `EXP_COUNT);
        end
    end

    integer cycle_cnt, instr_fetches, ram_rd, ram_wr, accel_rd, accel_wr, dbg_wr, bus_err_txs;
    integer cmd_a, cmd_b, cmd_e, cmd_c, cmd_i, alu_ce_pulses, xz_err, proto_err_seen;
    integer exec_ok, exec_fail, exec_idx;
    integer op_cov_cnt [0:15];
    reg [15:0] op_cov_mask;
    reg [3:0]  exec_op_latched;
    reg        check_exec_pending, prev_alu_ce;
    reg        sig_seen, trap_seen, bus_err_seen, unmapped_seen;
    reg [31:0] sig_captured, bus_err_addr;
    integer    settle_cnt, error_cnt, cycle_errs, k;
    reg        done_sim;

    always @(posedge clk) begin
        if (rst) begin
            cycle_cnt<=0; instr_fetches<=0; ram_rd<=0; ram_wr<=0; accel_rd<=0; accel_wr<=0;
            dbg_wr<=0; bus_err_txs<=0; cmd_a<=0; cmd_b<=0; cmd_e<=0; cmd_c<=0; cmd_i<=0;
            alu_ce_pulses<=0; xz_err<=0; proto_err_seen<=0; exec_ok<=0; exec_fail<=0; exec_idx<=0;
            op_cov_mask<=0; exec_op_latched<=0; check_exec_pending<=0; prev_alu_ce<=0;
            sig_seen<=0; trap_seen<=0; bus_err_seen<=0; unmapped_seen<=0;
            sig_captured<=0; bus_err_addr<=0; settle_cnt<=0; error_cnt<=0; done_sim<=0;
            for (k=0; k<16; k=k+1) op_cov_cnt[k]<=0;
        end else if (!done_sim) begin
            cycle_errs = 0;
            cycle_cnt <= cycle_cnt + 1;

`ifdef DUMP_CPU_FDIV_VCD
            // Capture the first CPU-issued FDIV blocking EXEC window
            if (!vcd_active && !vcd_done && dut.sel_accel && (dut.mem_addr == ACCEL_CMD_ADDR) &&
                (dut.mem_wstrb == 4'hF) && (dut.mem_wdata == CMD_EXEC) && (dut.u_accel.opcode_q == 4'd2)) begin
                vcd_active <= 1'b1;
                vcd_tail   <= 0;
                $dumpon;
                $display("[VCD] Started CPU FDIV window at cycle %0d (t=%0t ps)", cycle_cnt, $time);
            end else if (vcd_active) begin
                if (dut.mem_valid && dut.mem_ready && dut.sel_accel && (dut.mem_addr == ACCEL_CMD_ADDR)) begin
                    vcd_tail <= 1;
                end else if (vcd_tail > 0) begin
                    vcd_tail <= vcd_tail + 1;
                    if (vcd_tail == 16) begin
                        vcd_active <= 1'b0;
                        vcd_done   <= 1'b1;
                        $dumpoff;
                        $display("[VCD] Stopped CPU FDIV window at cycle %0d (t=%0t ps)", cycle_cnt, $time);
                    end
                end
            end
`endif

            // Protocol-qualified X/Z checks
            if ((^dut.mem_valid === 1'bx) || (^dut.mem_ready === 1'bx) ||
                (^trap === 1'bx) || (^bus_err === 1'bx) || (^debug_sig_valid === 1'bx)) begin
                $display("[FAIL][XZ] control signal at cycle %0d", cycle_cnt);
                xz_err <= xz_err + 1; cycle_errs = cycle_errs + 1;
            end
            if (dut.mem_valid === 1'b1) begin
                if ((^dut.mem_instr === 1'bx) || (^dut.mem_addr === 1'bx) || (^dut.mem_wstrb === 1'bx)) begin
                    $display("[FAIL][XZ] qualified bus signal at cycle %0d", cycle_cnt);
                    xz_err <= xz_err + 1; cycle_errs = cycle_errs + 1;
                end
                if ((dut.mem_wstrb != 4'b0000) && (^dut.mem_wdata === 1'bx)) begin
                    $display("[FAIL][XZ] mem_wdata at cycle %0d", cycle_cnt);
                    xz_err <= xz_err + 1; cycle_errs = cycle_errs + 1;
                end
            end

            // Track alu_ce_q single-cycle pulses
            if (dut.u_accel.alu_ce_q && !prev_alu_ce) alu_ce_pulses <= alu_ce_pulses + 1;
            if (dut.u_accel.alu_ce_q && prev_alu_ce) begin
                $display("[FAIL] alu_ce_q held >1 cycle at cycle %0d", cycle_cnt);
                cycle_errs = cycle_errs + 1;
            end
            prev_alu_ce <= dut.u_accel.alu_ce_q;

            // Track proto_err
            if (dut.u_accel.proto_err_q) begin
                proto_err_seen <= 1;
                if ((`EXPECT_MODE == MODE_PASS || `EXPECT_MODE == MODE_DEMO_CHECK) && !`ALLOW_PROTO_ERR) begin
                    $display("[FAIL] Unexpected accel proto_err at cycle %0d", cycle_cnt);
                    cycle_errs = cycle_errs + 1;
                end
            end

            // Independent scoreboard check on EXEC completion
            if (check_exec_pending) begin
                check_exec_pending <= 1'b0;
                if (`EXP_COUNT > 0) begin
                    if (exec_idx > `EXP_COUNT) begin
                        $display("[FAIL] Extra EXEC #%0d", exec_idx);
                        exec_fail <= exec_fail + 1; cycle_errs = cycle_errs + 1;
                    end else if ((exec_op_latched !== sb_op[exec_idx-1]) ||
                                 (dut.u_accel.res_snap_q !== sb_res[exec_idx-1]) ||
                                 ({20'd0, dut.u_accel.unf_snap_q, dut.u_accel.exc_snap_q, dut.u_accel.ovf_snap_q} !== sb_flags[exec_idx-1])) begin
                        $display("[FAIL] Scoreboard mismatch EXEC #%0d (op=%0d exp_op=%0d)",
                                 exec_idx, exec_op_latched, sb_op[exec_idx-1]);
                        exec_fail <= exec_fail + 1; cycle_errs = cycle_errs + 1;
                    end else begin
                        exec_ok <= exec_ok + 1;
                    end
                end
            end

            // Completed valid/ready bus transactions
            if (dut.mem_valid && dut.mem_ready) begin
                if (dut.sel_ram) begin
                    if (dut.mem_instr) instr_fetches <= instr_fetches + 1;
                    else if (dut.mem_wstrb == 4'b0000) ram_rd <= ram_rd + 1;
                    else ram_wr <= ram_wr + 1;
                end else if (dut.sel_accel) begin
                    if (dut.mem_wstrb == 4'b0000) accel_rd <= accel_rd + 1;
                    else begin
                        accel_wr <= accel_wr + 1;
                        if (dut.mem_addr == ACCEL_CMD_ADDR && dut.mem_wstrb == 4'b1111) begin
                            case (dut.mem_wdata)
                                CMD_LOAD_A:   cmd_a <= cmd_a + 1;
                                CMD_LOAD_B:   cmd_b <= cmd_b + 1;
                                CMD_EXEC: begin
                                    cmd_e <= cmd_e + 1;
                                    exec_idx <= exec_idx + 1;
                                    exec_op_latched <= dut.u_accel.opcode_q;
                                    op_cov_mask[dut.u_accel.opcode_q] <= 1'b1;
                                    op_cov_cnt[dut.u_accel.opcode_q]  <= op_cov_cnt[dut.u_accel.opcode_q] + 1;
                                    check_exec_pending <= 1'b1;
                                end
                                CMD_CLR_STAT: cmd_c <= cmd_c + 1;
                                default: begin
                                    cmd_i <= cmd_i + 1;
                                    if (!`ALLOW_PROTO_ERR) begin
                                        $display("[FAIL] Invalid CMD 0x%08h", dut.mem_wdata);
                                        cycle_errs = cycle_errs + 1;
                                    end
                                end
                            endcase
                        end
                    end
                end else if (dut.sel_dbg && dut.mem_wstrb == 4'b1111) begin
                    dbg_wr <= dbg_wr + 1;
                end else if (dut.sel_bus_err) begin
                    bus_err_txs <= bus_err_txs + 1;
                    bus_err_addr <= dut.mem_addr;
                    if (dut.mem_addr == 32'h6000_0000) unmapped_seen <= 1'b1;
                end
            end

            if (trap) begin
                trap_seen <= 1'b1;
                if (`EXPECT_MODE != MODE_TRAP_ILL && `EXPECT_MODE != MODE_TRAP_MISALIGN) begin
                    $display("[FAIL] Unexpected CPU trap at cycle %0d", cycle_cnt);
                    cycle_errs = cycle_errs + 1;
                end else done_sim <= 1'b1;
            end
            if (bus_err) begin
                bus_err_seen <= 1'b1;
                if (`EXPECT_MODE != MODE_BUS_ERR) begin
                    $display("[FAIL] Unexpected bus_err at cycle %0d", cycle_cnt);
                    cycle_errs = cycle_errs + 1;
                end
            end
            if (debug_sig_valid) begin
                if (!sig_seen) begin
                    sig_seen <= 1'b1; sig_captured <= debug_sig;
                    $display("[INFO] Debug signature captured at cycle %0d: 0x%08h", cycle_cnt, debug_sig);
                end else begin
                    $display("[FAIL] Duplicate debug signature write");
                    cycle_errs = cycle_errs + 1;
                end
            end

            error_cnt <= error_cnt + cycle_errs;

            if (sig_seen) begin
                settle_cnt <= settle_cnt + 1;
                if (settle_cnt == 16) done_sim <= 1'b1;
            end else if (cycle_cnt >= `MAX_CYCLES) begin
                $display("[FAIL] Timeout after %0d cycles", cycle_cnt);
                error_cnt <= error_cnt + cycle_errs + 1;
                done_sim <= 1'b1;
            end
        end
    end

    initial begin
        $display("======================================================================");
        $display("Phase 5B.2 Optimized Mini-SoC Verification: %s", `SUITE_NAME);
        $display("Firmware hex : %s", `FW_HEX);
        $display("======================================================================");
        rst = 1'b1;
        repeat (5) @(posedge clk);
        @(negedge clk);
        rst = 1'b0;
        wait (done_sim === 1'b1);
        @(posedge clk);

        case (`EXPECT_MODE)
            MODE_PASS: begin
                if (!sig_seen || sig_captured !== PASS_SIG) begin $display("[FAIL] sig mismatch"); error_cnt=error_cnt+1; end
                if (instr_fetches == 0) begin $display("[FAIL] 0 fetches"); error_cnt=error_cnt+1; end
                if (`EXP_COUNT > 0 && (cmd_e != `EXP_COUNT || exec_ok != `EXP_COUNT || exec_fail != 0)) begin
                    $display("[FAIL] Scoreboard ok=%0d fail=%0d cmd_e=%0d exp=%0d", exec_ok, exec_fail, cmd_e, `EXP_COUNT);
                    error_cnt=error_cnt+1;
                end
                if (`EXP_OP_MASK != 16'h0000 && op_cov_mask !== `EXP_OP_MASK) begin
                    $display("[FAIL] op_cov=%04h exp=%04h", op_cov_mask, `EXP_OP_MASK);
                    error_cnt=error_cnt+1;
                end
                if (alu_ce_pulses != (cmd_a + cmd_b)) begin $display("[FAIL] alu_ce mismatch"); error_cnt=error_cnt+1; end
                if (trap_seen || bus_err_seen || dbg_wr != 1) begin $display("[FAIL] fault/dbg_wr"); error_cnt=error_cnt+1; end
            end
            MODE_BUS_ERR: begin
                if (!bus_err_seen || !unmapped_seen || trap_seen || sig_captured !== 32'hBAD0B001) begin
                    $display("[FAIL] BUS_ERR mismatch"); error_cnt=error_cnt+1;
                end
            end
            MODE_TRAP_ILL: begin
                if (!trap_seen || bus_err_seen || sig_seen) begin $display("[FAIL] TRAP_ILL mismatch"); error_cnt=error_cnt+1; end
            end
            MODE_TRAP_MISALIGN: begin
                if (!trap_seen || bus_err_seen || sig_seen) begin $display("[FAIL] TRAP_MISALIGN mismatch"); error_cnt=error_cnt+1; end
            end
            MODE_BAD_SIG_CORR: begin
                if (!sig_seen || sig_captured !== NEG_CORRUPT_SIG || trap_seen || bus_err_seen) begin
                    $display("[FAIL] BAD_SIG_CORR mismatch"); error_cnt=error_cnt+1;
                end
            end
            MODE_DEMO_CHECK: begin
                if (!sig_seen || sig_captured !== PASS_SIG || cmd_e != 17 || trap_seen || bus_err_seen) begin
                    $display("[FAIL] DEMO_CHECK mismatch"); error_cnt=error_cnt+1;
                end
            end
            default: error_cnt = error_cnt + 1;
        endcase

        $display("----------------------------------------------------------------------");
        $display("cycles=%0d fetches=%0d ram_rw=%0d/%0d mmio_rw=%0d/%0d cmd(A/B/E/C/I)=%0d/%0d/%0d/%0d/%0d ce=%0d",
                 cycle_cnt, instr_fetches, ram_rd, ram_wr, accel_rd, accel_wr, cmd_a, cmd_b, cmd_e, cmd_c, cmd_i, alu_ce_pulses);
        $display("scoreboard=%0d/%0d op_cov=0x%04h trap=%0b bus_err=%0b proto_err=%0d xz=%0d sig=0x%08h errors=%0d",
                 exec_ok, `EXP_COUNT, op_cov_mask, trap_seen, bus_err_seen, proto_err_seen, xz_err, sig_captured, error_cnt);
        $display("======================================================================");

        if (error_cnt != 0) begin
            $display("RESULT: FAIL");
            $fatal(1, "tb_mini_soc_opt (%s) FAILED with %0d error(s)", `SUITE_NAME, error_cnt);
        end else begin
            $display("RESULT: PASS");
            $finish;
        end
    end

endmodule

`default_nettype wire
