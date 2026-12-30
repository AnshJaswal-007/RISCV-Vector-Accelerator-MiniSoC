`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Testbench: tb_mini_soc_fast
// Project: Fast-MMIO PicoRV32 Mini-SoC Verification & Benchmarking (Phase 5B.3)
//
// Modes (-DEXPECT_MODE=<n>):
//   0 = PASS          : legacy/fast C or asm firmware; checks scoreboard
//                       (if EXP_COUNT>0), op mask, cmd counts, sig=0x600D600D
//   1 = BUS_ERR       : expects bus_err==1 on 0x6000_0000, sig=0xBAD0B001
//   2 = TRAP_ILL      : expects trap==1 on illegal insn
//   3 = TRAP_MISALIGN : expects trap==1 on misaligned load
//   4 = BAD_SIG_CORR  : expects debug_sig==0xBAD0E001
//   5 = BENCH         : reads bench_record_t from RAM @ 0x0000_3000 & prints
//                       BENCH_ROW lines with measured MMIO R/W & cycle stats
// ============================================================================

`ifndef FW_HEX
`define FW_HEX "sim/soc/smoke.hex"
`endif

`ifndef VCD_FILE
`define VCD_FILE "sim/fast/soc_fast_exec.vcd"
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

`ifndef EXP_SUITE_ID
`define EXP_SUITE_ID 1
`endif

`ifndef EXP_ENTRIES
`define EXP_ENTRIES 8
`endif

`ifndef EXP_EXECS
`define EXP_EXECS 0
`endif

`ifndef MAX_CYCLES
`define MAX_CYCLES 500000
`endif

`ifndef SUITE_NAME
`define SUITE_NAME "FAST_SOC"
`endif

module tb_mini_soc_fast;

    localparam [31:0]  PASS_SIG        = 32'h600D600D;
    localparam [31:0]  NEG_CORRUPT_SIG = 32'hBAD0E001;
    localparam [31:0]  BENCH_REC_MAGIC = 32'hB4E20001;
    localparam integer BENCH_REC_WORD  = 12'hC00; // 0x0000_3000 >> 2

    localparam [31:0]  ACCEL_CMD_ADDR  = 32'h4000_0014;
    localparam [31:0]  ACCEL_FEX_ADDR  = 32'h4000_00A0;
    localparam [31:0]  CMD_LOAD_A      = 32'h0000_0001;
    localparam [31:0]  CMD_LOAD_B      = 32'h0000_0002;
    localparam [31:0]  CMD_EXEC        = 32'h0000_0004;
    localparam [31:0]  CMD_CLR_STAT    = 32'h0000_0008;

    localparam integer MODE_PASS          = 0;
    localparam integer MODE_BUS_ERR       = 1;
    localparam integer MODE_TRAP_ILL      = 2;
    localparam integer MODE_TRAP_MISALIGN = 3;
    localparam integer MODE_BAD_SIG_CORR  = 4;
    localparam integer MODE_BENCH         = 5;
    localparam integer MAX_SB_ENTRIES     = 256;

    reg         clk;
    reg         rst;
    wire        trap;
    wire        bus_err;
    wire [31:0] debug_sig;
    wire        debug_sig_valid;

    initial clk = 1'b0;
    always #5 clk = ~clk;

`ifdef USE_5B2_TOP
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
`else
    mini_soc_top_fast #(
        .MEM_INIT_FILE (`FW_HEX)
    ) dut (
        .clk             (clk),
        .rst             (rst),
        .trap            (trap),
        .bus_err         (bus_err),
        .debug_sig       (debug_sig),
        .debug_sig_valid (debug_sig_valid)
    );
`endif

`ifdef DUMP_FAST_VCD
`ifndef USE_5B2_TOP
    reg vcd_active, vcd_done;
    integer vcd_tail;
    initial begin
        vcd_active = 1'b0; vcd_done = 1'b0; vcd_tail = 0;
        $dumpfile(`VCD_FILE);
        $dumpvars(1, tb_mini_soc_fast);
        $dumpvars(1, dut);
        $dumpvars(1, dut.u_accel);
        $dumpvars(1, dut.u_accel.u_vector_unified_alu_opt);
        $dumpoff;
    end
`endif
`endif

    // Strict line-oriented scoreboard parser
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
            if (sb_fd == 0) $fatal(1, "Missing scoreboard: %s", `EXP_HEX);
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
                        $fclose(sb_fd); $fatal(1, "Malformed scoreboard line %0d", sb_line_no);
                    end else if (sb_loaded >= MAX_SB_ENTRIES) begin
                        $fclose(sb_fd); $fatal(1, "Scoreboard overflow");
                    end else begin
                        sb_op[sb_loaded]=tmp_op; sb_res[sb_loaded]=tmp_res; sb_flags[sb_loaded]=tmp_flags;
                        sb_loaded=sb_loaded+1;
                    end
                end
            end
            $fclose(sb_fd);
            if (sb_loaded != `EXP_COUNT) $fatal(1, "Scoreboard mismatch %0d vs %0d", sb_loaded, `EXP_COUNT);
        end
    end

    integer cycle_cnt, instr_fetches, ram_rd, ram_wr, accel_rd, accel_wr, dbg_wr, bus_err_txs;
    integer cmd_a, cmd_b, cmd_e, cmd_c, cmd_fex, cmd_i, xz_err, proto_err_seen;
    integer exec_ok, exec_fail, exec_idx;
    reg [15:0] op_cov_mask;
    reg [3:0]  exec_op_latched;
    reg        check_exec_pending;
    reg        fast_exec_accepted;
    reg        sig_seen, trap_seen, bus_err_seen, unmapped_seen;
    reg [31:0] sig_captured;
    integer    settle_cnt, error_cnt, cycle_errs;
    reg        done_sim;

    reg [31:0] rec_magic, rec_suite, rec_num, rec_errs;
    reg [31:0] e_kern, e_len, e_c0, e_c1, e_c2, e_a0, e_a1, e_a2, e_cmed, e_amed, e_pass, e_execs, e_ord;
    integer    ei, base_w;

    always @(posedge clk) begin
        if (rst) begin
            cycle_cnt<=0; instr_fetches<=0; ram_rd<=0; ram_wr<=0; accel_rd<=0; accel_wr<=0;
            dbg_wr<=0; bus_err_txs<=0; cmd_a<=0; cmd_b<=0; cmd_e<=0; cmd_c<=0; cmd_fex<=0; cmd_i<=0;
            xz_err<=0; proto_err_seen<=0; exec_ok<=0; exec_fail<=0; exec_idx<=0;
            op_cov_mask<=0; exec_op_latched<=0; check_exec_pending<=0; fast_exec_accepted<=0;
            sig_seen<=0; trap_seen<=0; bus_err_seen<=0; unmapped_seen<=0;
            sig_captured<=0; settle_cnt<=0; error_cnt<=0; done_sim<=0;
        end else if (!done_sim) begin
            cycle_errs = 0;
            cycle_cnt <= cycle_cnt + 1;

`ifdef DUMP_FAST_VCD
`ifndef USE_5B2_TOP
            if (!vcd_active && !vcd_done && dut.mem_valid && dut.sel_accel &&
                (dut.mem_addr == ACCEL_FEX_ADDR) &&
                (dut.mem_wstrb == 4'hF) && (dut.mem_wdata == 32'd2)) begin
                vcd_active <= 1'b1; vcd_tail <= 0; $dumpon;
                $display("[VCD] Started CPU FAST_EXEC window at cycle %0d (t=%0t ps)", cycle_cnt, $time);
            end else if (vcd_active) begin
                if (dut.mem_valid && dut.mem_ready && dut.sel_accel && (dut.mem_addr == ACCEL_FEX_ADDR)) begin
                    vcd_tail <= 1;
                end else if (vcd_tail > 0) begin
                    vcd_tail <= vcd_tail + 1;
                    if (vcd_tail == 16) begin
                        vcd_active <= 1'b0; vcd_done <= 1'b1; $dumpoff;
                        $display("[VCD] Stopped CPU FAST_EXEC window at cycle %0d (t=%0t ps)", cycle_cnt, $time);
                    end
                end
            end
`endif
`endif

`ifndef USE_5B2_TOP
            if (dut.u_accel.state_q == 3'd2) begin
                fast_exec_accepted <= 1'b1;
            end
`endif

            // Protocol-qualified X/Z checks
            if ((^dut.mem_valid === 1'bx) || (^dut.mem_ready === 1'bx) ||
                (^trap === 1'bx) || (^bus_err === 1'bx) || (^debug_sig_valid === 1'bx)) begin
                $display("[FAIL][XZ] control at cycle %0d", cycle_cnt);
                xz_err <= xz_err + 1; cycle_errs = cycle_errs + 1;
            end
            if (dut.mem_valid === 1'b1) begin
                if ((^dut.mem_instr === 1'bx) || (^dut.mem_addr === 1'bx) || (^dut.mem_wstrb === 1'bx)) begin
                    $display("[FAIL][XZ] bus at cycle %0d", cycle_cnt);
                    xz_err <= xz_err + 1; cycle_errs = cycle_errs + 1;
                end
                if ((dut.mem_wstrb != 4'b0000) && (^dut.mem_wdata === 1'bx)) begin
                    $display("[FAIL][XZ] mem_wdata at cycle %0d", cycle_cnt);
                    xz_err <= xz_err + 1; cycle_errs = cycle_errs + 1;
                end
            end

            if (dut.u_accel.proto_err_q) begin
                proto_err_seen <= 1;
                if (!`ALLOW_PROTO_ERR) begin
                    $display("[FAIL] Unexpected proto_err at cycle %0d", cycle_cnt);
                    cycle_errs = cycle_errs + 1;
                end
            end

            if (check_exec_pending) begin
                check_exec_pending <= 1'b0;
                if (`EXP_COUNT > 0) begin
                    if (exec_idx > `EXP_COUNT) begin
                        $display("[FAIL] Extra EXEC #%0d", exec_idx);
                        exec_fail <= exec_fail + 1; cycle_errs = cycle_errs + 1;
                    end else if ((exec_op_latched !== sb_op[exec_idx-1]) ||
                                 (dut.u_accel.res_snap_q !== sb_res[exec_idx-1]) ||
                                 ({20'd0, dut.u_accel.unf_snap_q, dut.u_accel.exc_snap_q, dut.u_accel.ovf_snap_q} !== sb_flags[exec_idx-1])) begin
                        $display("[FAIL] Scoreboard mismatch EXEC #%0d (op=%0d)", exec_idx, exec_op_latched);
                        exec_fail <= exec_fail + 1; cycle_errs = cycle_errs + 1;
                    end else begin
                        exec_ok <= exec_ok + 1;
                    end
                end
            end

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
                                    check_exec_pending <= 1'b1;
                                end
                                CMD_CLR_STAT: cmd_c <= cmd_c + 1;
                                default: begin
                                    cmd_i <= cmd_i + 1;
                                    if (!`ALLOW_PROTO_ERR) cycle_errs = cycle_errs + 1;
                                end
                            endcase
                        end else if (dut.mem_addr == ACCEL_FEX_ADDR && dut.mem_wstrb == 4'b1111) begin
`ifndef USE_5B2_TOP
                            if (fast_exec_accepted) begin
                                fast_exec_accepted <= 1'b0;
                                cmd_fex <= cmd_fex + 1;
                                exec_idx <= exec_idx + 1;
                                exec_op_latched <= dut.mem_wdata[3:0];
                                op_cov_mask[dut.mem_wdata[3:0]] <= 1'b1;
                                check_exec_pending <= 1'b1;
                            end else if (!`ALLOW_PROTO_ERR) begin
                                cycle_errs = cycle_errs + 1;
                            end
`else
                            if (!`ALLOW_PROTO_ERR) begin
                                cycle_errs = cycle_errs + 1;
                            end
`endif
                        end
                    end
                end else if (dut.sel_dbg && dut.mem_wstrb == 4'b1111) begin
                    dbg_wr <= dbg_wr + 1;
                end else if (dut.sel_bus_err) begin
                    bus_err_txs <= bus_err_txs + 1;
                    if (dut.mem_addr == 32'h6000_0000) unmapped_seen <= 1'b1;
                end
            end

            if (trap) begin
                trap_seen <= 1'b1;
                if (`EXPECT_MODE != MODE_TRAP_ILL && `EXPECT_MODE != MODE_TRAP_MISALIGN) cycle_errs = cycle_errs + 1;
                else done_sim <= 1'b1;
            end
            if (bus_err) begin
                bus_err_seen <= 1'b1;
                if (`EXPECT_MODE != MODE_BUS_ERR) cycle_errs = cycle_errs + 1;
            end
            if (debug_sig_valid) begin
                if (!sig_seen) begin
                    sig_seen <= 1'b1; sig_captured <= debug_sig;
                    $display("[INFO] Debug signature captured at cycle %0d: 0x%08h", cycle_cnt, debug_sig);
                end else cycle_errs = cycle_errs + 1;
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
        $display("Phase 5B.3 Mini-SoC Verification: %s", `SUITE_NAME);
        $display("Firmware hex : %s", `FW_HEX);
        $display("======================================================================");
        rst = 1'b1; repeat (5) @(posedge clk); @(negedge clk); rst = 1'b0;
        wait (done_sim === 1'b1); @(posedge clk);

        case (`EXPECT_MODE)
            MODE_PASS: begin
                if (!sig_seen || sig_captured !== PASS_SIG) begin $display("[FAIL] sig mismatch"); error_cnt=error_cnt+1; end
                if (`EXP_COUNT > 0 && ((cmd_e + cmd_fex) != `EXP_COUNT || exec_ok != `EXP_COUNT || exec_fail != 0)) begin
                    $display("[FAIL] Scoreboard ok=%0d fail=%0d cmd_e=%0d cmd_fex=%0d exp=%0d", exec_ok, exec_fail, cmd_e, cmd_fex, `EXP_COUNT);
                    error_cnt=error_cnt+1;
                end
                if (`EXP_OP_MASK != 16'h0000 && op_cov_mask !== `EXP_OP_MASK) begin
                    $display("[FAIL] op_cov=%04h exp=%04h", op_cov_mask, `EXP_OP_MASK);
                    error_cnt=error_cnt+1;
                end
                if (trap_seen || bus_err_seen || dbg_wr != 1) error_cnt=error_cnt+1;
            end
            MODE_BUS_ERR: begin
                if (!bus_err_seen || !unmapped_seen || trap_seen || sig_captured !== 32'hBAD0B001) error_cnt=error_cnt+1;
            end
            MODE_TRAP_ILL: begin
                if (!trap_seen || bus_err_seen || sig_seen) error_cnt=error_cnt+1;
            end
            MODE_TRAP_MISALIGN: begin
                if (!trap_seen || bus_err_seen || sig_seen) error_cnt=error_cnt+1;
            end
            MODE_BAD_SIG_CORR: begin
                if (!sig_seen || sig_captured !== NEG_CORRUPT_SIG || trap_seen || bus_err_seen) error_cnt=error_cnt+1;
            end
            MODE_BENCH: begin
                if (!sig_seen || sig_captured !== PASS_SIG || trap_seen || bus_err_seen) error_cnt=error_cnt+1;
                if (`EXP_EXECS > 0 && (cmd_e + cmd_fex) != `EXP_EXECS) begin
                    $display("[FAIL] EXEC count=%0d exp=%0d", cmd_e + cmd_fex, `EXP_EXECS);
                    error_cnt=error_cnt+1;
                end
                rec_magic = dut.u_ram.mem[BENCH_REC_WORD + 0];
                rec_suite = dut.u_ram.mem[BENCH_REC_WORD + 1];
                rec_num   = dut.u_ram.mem[BENCH_REC_WORD + 2];
                rec_errs  = dut.u_ram.mem[BENCH_REC_WORD + 3];
                if (rec_magic !== BENCH_REC_MAGIC || rec_suite !== `EXP_SUITE_ID ||
                    rec_num !== `EXP_ENTRIES || rec_errs !== 32'd0) begin
                    $display("[FAIL] RAM record header magic=%08h suite=%0d num=%0d errs=%0d", rec_magic, rec_suite, rec_num, rec_errs);
                    error_cnt=error_cnt+1;
                end else begin
                    for (ei = 0; ei < `EXP_ENTRIES; ei = ei + 1) begin
                        base_w = BENCH_REC_WORD + 4 + (ei * 13);
                        e_kern = dut.u_ram.mem[base_w+0];  e_len  = dut.u_ram.mem[base_w+1];
                        e_c0   = dut.u_ram.mem[base_w+2];  e_c1   = dut.u_ram.mem[base_w+3];  e_c2   = dut.u_ram.mem[base_w+4];
                        e_a0   = dut.u_ram.mem[base_w+5];  e_a1   = dut.u_ram.mem[base_w+6];  e_a2   = dut.u_ram.mem[base_w+7];
                        e_cmed = dut.u_ram.mem[base_w+8];  e_amed = dut.u_ram.mem[base_w+9];
                        e_pass = dut.u_ram.mem[base_w+10]; e_execs= dut.u_ram.mem[base_w+11]; e_ord = dut.u_ram.mem[base_w+12];
                        $display("BENCH_ROW suite=%s kern=%0d n=%0d c0=%0d c1=%0d c2=%0d a0=%0d a1=%0d a2=%0d cmed=%0d amed=%0d pass=%0d execs=%0d ord=%0d",
                                 `SUITE_NAME, e_kern, e_len, e_c0, e_c1, e_c2, e_a0, e_a1, e_a2, e_cmed, e_amed, e_pass, e_execs, e_ord);
                        if (e_pass !== 32'd1) error_cnt = error_cnt + 1;
                    end
                end
            end
            default: error_cnt = error_cnt + 1;
        endcase

        $display("----------------------------------------------------------------------");
        $display("cycles=%0d fetches=%0d ram_rw=%0d/%0d mmio_rw=%0d/%0d cmd(A/B/E/C/F/I)=%0d/%0d/%0d/%0d/%0d/%0d",
                 cycle_cnt, instr_fetches, ram_rd, ram_wr, accel_rd, accel_wr, cmd_a, cmd_b, cmd_e, cmd_c, cmd_fex, cmd_i);
        $display("scoreboard=%0d/%0d op_cov=0x%04h trap=%0b bus_err=%0b proto_err=%0d xz=%0d sig=0x%08h errors=%0d",
                 exec_ok, `EXP_COUNT, op_cov_mask, trap_seen, bus_err_seen, proto_err_seen, xz_err, sig_captured, error_cnt);
        $display("======================================================================");

        if (error_cnt != 0) begin
            $display("RESULT: FAIL");
            $fatal(1, "tb_mini_soc_fast (%s) FAILED with %0d error(s)", `SUITE_NAME, error_cnt);
        end else begin
            $display("RESULT: PASS");
            $finish;
        end
    end

endmodule

`default_nettype wire
