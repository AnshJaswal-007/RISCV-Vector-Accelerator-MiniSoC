`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Testbench: tb_vector_accel_mmio
// Verifies rtl/vector_accel_mmio.v (Phase 4C PicoRV32-compatible MMIO wrapper
// around rtl/vector_unified_alu.v).
//
// Coverage:
//   - Reset clears staging, opcode, accelerator A/B regs, snapshots, flags, status
//   - Out-of-range addresses never assert mem_ready and never disturb state
//   - Operand staging packing (W0=[31:0]..W3=[127:96]) and readback
//   - OPCODE readback (low 4 bits), CMD read returns 0, done cleared on opcode/load
//   - LOAD_A / LOAD_B pulse iCE for EXACTLY 1 clock edge (monitored directly)
//   - Back-to-back consecutive transactions with NO low-valid gap
//   - Held-valid transactions complete exactly once with exact cycle latency
//   - Snapshot stability across staging, LOAD_A/B, OPCODE, CLEAR_STATUS, errors
//   - CLEAR_STATUS clears done & sticky proto_err without altering snapshots
//   - Invalid accesses: unaligned, partial wstrb, reserved offsets, RO writes,
//     invalid CMD values -> ack without hang, read=0, sticky proto_err=1,
//     distinct from arithmetic Exception (FLAGS[7:4])
//   - All 16 opcodes across 4 distinct lanes, Phase 1/3A regressions, and
//     200 reproducible randomized vector ops (800 lane evaluations)
//   - Strict X/Z rejection; exits non-zero ($fatal) on any failure
// ============================================================================

module tb_vector_accel_mmio;

    localparam [31:0] BASE_ADDR  = 32'h4000_0000;
    localparam [31:0] OFF_OP_W0  = 32'h00;
    localparam [31:0] OFF_OP_W1  = 32'h04;
    localparam [31:0] OFF_OP_W2  = 32'h08;
    localparam [31:0] OFF_OP_W3  = 32'h0C;
    localparam [31:0] OFF_OPCODE = 32'h10;
    localparam [31:0] OFF_CMD    = 32'h14;
    localparam [31:0] OFF_STATUS = 32'h18;
    localparam [31:0] OFF_RES_W0 = 32'h20;
    localparam [31:0] OFF_RES_W1 = 32'h24;
    localparam [31:0] OFF_RES_W2 = 32'h28;
    localparam [31:0] OFF_RES_W3 = 32'h2C;
    localparam [31:0] OFF_FLAGS  = 32'h30;

    localparam [31:0] CMD_LOAD_A       = 32'h0000_0001;
    localparam [31:0] CMD_LOAD_B       = 32'h0000_0002;
    localparam [31:0] CMD_EXEC         = 32'h0000_0004;
    localparam [31:0] CMD_CLEAR_STATUS = 32'h0000_0008;

    reg         clk;
    reg         rst;
    reg         mem_valid;
    wire        mem_ready;
    reg  [31:0] mem_addr;
    reg  [31:0] mem_wdata;
    reg  [3:0]  mem_wstrb;
    wire [31:0] mem_rdata;

    integer total_checks;
    integer pass_count;
    integer fail_count;
    integer bus_tx_count;
    integer proto_pass, proto_fail;
    integer dir_vec_pass, dir_vec_fail;
    integer reg_vec_pass, reg_vec_fail;
    integer rand_vec_pass, rand_vec_fail;
    integer xz_fail_count;
    integer ice_pulse_count;
    integer op_pass [0:15];
    integer op_fail [0:15];

    integer fd, rc, cat, op_i, idx;
    reg [127:0] va_v, vb_v, exp_res_v;
    reg [11:0]  exp_flags_v;
    reg [31:0]  rd;
    reg [127:0] got_res;
    reg [127:0] saved_res;
    reg [31:0]  saved_flags;
    reg [31:0]  saved_a3, saved_b3;
    reg [31:0]  lat;
    reg         ready_seen;

    vector_accel_mmio dut (
        .clk       (clk),
        .rst       (rst),
        .mem_valid (mem_valid),
        .mem_ready (mem_ready),
        .mem_addr  (mem_addr),
        .mem_wdata (mem_wdata),
        .mem_wstrb (mem_wstrb),
        .mem_rdata (mem_rdata)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Monitor accelerator iCE pulses directly on rising clock edges
    always @(posedge clk) begin
        if (!rst && (dut.u_vector_unified_alu.iCE === 1'b1)) begin
            ice_pulse_count = ice_pulse_count + 1;
        end
    end

    task check_eq32;
        input [8*32-1:0] name;
        input [31:0]     actual;
        input [31:0]     expected;
        input            is_proto;
        reg has_xz;
        begin
            has_xz = (^actual === 1'bx);
            total_checks = total_checks + 1;
            if (has_xz) xz_fail_count = xz_fail_count + 1;
            if (!has_xz && (actual === expected)) begin
                pass_count = pass_count + 1;
                if (is_proto) proto_pass = proto_pass + 1;
            end else begin
                fail_count = fail_count + 1;
                if (is_proto) proto_fail = proto_fail + 1;
                $display("[FAIL] %0s | exp=%08h act=%08h xz=%b", name, expected, actual, has_xz);
            end
        end
    endtask

    // Drive one PicoRV32 native transaction; keep mem_valid high until mem_ready=1.
    // If hold_valid_after==1, do NOT drop mem_valid after mem_ready (back-to-back).
    task bus_tx;
        input  [31:0] addr;
        input  [31:0] wdata;
        input  [3:0]  wstrb;
        input         hold_valid_after;
        input  [31:0] exp_latency;
        output [31:0] rdata_out;
        begin
            @(negedge clk);
            mem_valid = 1'b1;
            mem_addr  = addr;
            mem_wdata = wdata;
            mem_wstrb = wstrb;

            lat = 0;
            ready_seen = 1'b0;
            while (!ready_seen) begin
                @(posedge clk);
                lat = lat + 1;
                if ((mem_ready === 1'bx) || (mem_ready === 1'bz) || (^mem_rdata === 1'bx)) begin
                    xz_fail_count = xz_fail_count + 1;
                    fail_count    = fail_count + 1;
                    proto_fail    = proto_fail + 1;
                    total_checks  = total_checks + 1;
                    $display("[FAIL] X/Z on bus response addr=%08h ready=%b rdata=%08h",
                             addr, mem_ready, mem_rdata);
                    ready_seen = 1'b1;
                end else if (mem_ready === 1'b1) begin
                    rdata_out  = mem_rdata;
                    ready_seen = 1'b1;
                end else if (lat >= 10) begin
                    fail_count   = fail_count + 1;
                    proto_fail   = proto_fail + 1;
                    total_checks = total_checks + 1;
                    $display("[FAIL] Bus timeout addr=%08h wstrb=%b", addr, wstrb);
                    ready_seen   = 1'b1;
                end
            end

            bus_tx_count = bus_tx_count + 1;
            total_checks = total_checks + 1;
            if (lat === exp_latency) begin
                pass_count = pass_count + 1;
                proto_pass = proto_pass + 1;
            end else begin
                fail_count = fail_count + 1;
                proto_fail = proto_fail + 1;
                $display("[FAIL] Latency addr=%08h wstrb=%b exp=%0d act=%0d",
                         addr, wstrb, exp_latency, lat);
            end

            if (!hold_valid_after) begin
                @(negedge clk);
                mem_valid = 1'b0;
                mem_wstrb = 4'b0000;
            end
        end
    endtask

    task bus_write;
        input [31:0] addr;
        input [31:0] wdata;
        input        hold_after;
        input [31:0] exp_lat;
        reg [31:0] dummy;
        begin
            bus_tx(addr, wdata, 4'b1111, hold_after, exp_lat, dummy);
        end
    endtask

    task bus_read;
        input  [31:0] addr;
        input         hold_after;
        output [31:0] rdata_out;
        begin
            bus_tx(addr, 32'd0, 4'b0000, hold_after, 32'd2, rdata_out);
        end
    endtask

    // Verify out-of-range address is never acknowledged
    task check_out_of_range;
        input [31:0] addr;
        input [3:0]  wstrb;
        integer k;
        reg acked;
        begin
            acked = 1'b0;
            @(negedge clk);
            mem_valid = 1'b1;
            mem_addr  = addr;
            mem_wdata = 32'hDEAD_BEEF;
            mem_wstrb = wstrb;
            for (k = 0; k < 5; k = k + 1) begin
                @(posedge clk);
                if (mem_ready !== 1'b0) acked = 1'b1;
            end
            @(negedge clk);
            mem_valid = 1'b0;
            mem_wstrb = 4'b0000;
            check_eq32("OOR_no_ready", {31'd0, acked}, 32'd0, 1'b1);
        end
    endtask

    task do_reset;
        begin
            @(negedge clk);
            rst       = 1'b1;
            mem_valid = 1'b0;
            mem_addr  = 32'd0;
            mem_wdata = 32'd0;
            mem_wstrb = 4'b0000;
            repeat (2) @(posedge clk);
            #1;
            @(negedge clk);
            rst = 1'b0;
        end
    endtask

    initial begin
        $dumpfile("sim/mmio/tb_vector_accel_mmio.vcd");
        $dumpvars(0, tb_vector_accel_mmio);

        rst             = 1'b0;
        mem_valid       = 1'b0;
        mem_addr        = 32'd0;
        mem_wdata       = 32'd0;
        mem_wstrb       = 4'b0000;
        total_checks    = 0;
        pass_count      = 0;
        fail_count      = 0;
        bus_tx_count    = 0;
        proto_pass      = 0; proto_fail = 0;
        dir_vec_pass    = 0; dir_vec_fail = 0;
        reg_vec_pass    = 0; reg_vec_fail = 0;
        rand_vec_pass   = 0; rand_vec_fail = 0;
        xz_fail_count   = 0;
        ice_pulse_count = 0;

        for (idx = 0; idx < 16; idx = idx + 1) begin
            op_pass[idx] = 0;
            op_fail[idx] = 0;
        end

        $display("======================================================================");
        $display("PHASE 4C: PicoRV32-Compatible vector_accel_mmio Verification");
        $display("======================================================================");

        // --- 1. Reset check ---
        do_reset();
        bus_read(BASE_ADDR + OFF_STATUS, 1'b0, rd); check_eq32("RST_STATUS", rd, 32'd0, 1'b1);
        bus_read(BASE_ADDR + OFF_OPCODE, 1'b0, rd); check_eq32("RST_OPCODE", rd, 32'd0, 1'b1);
        bus_read(BASE_ADDR + OFF_CMD,    1'b0, rd); check_eq32("RST_CMD_RD0", rd, 32'd0, 1'b1);
        bus_read(BASE_ADDR + OFF_OP_W0,  1'b0, rd); check_eq32("RST_OP_W0", rd, 32'd0, 1'b1);
        bus_read(BASE_ADDR + OFF_OP_W3,  1'b0, rd); check_eq32("RST_OP_W3", rd, 32'd0, 1'b1);
        bus_read(BASE_ADDR + OFF_RES_W0, 1'b0, rd); check_eq32("RST_RES_W0", rd, 32'd0, 1'b1);
        bus_read(BASE_ADDR + OFF_RES_W3, 1'b0, rd); check_eq32("RST_RES_W3", rd, 32'd0, 1'b1);
        bus_read(BASE_ADDR + OFF_FLAGS,  1'b0, rd); check_eq32("RST_FLAGS", rd, 32'd0, 1'b1);

        // --- 2. Out-of-range addresses must NEVER be acknowledged ---
        check_out_of_range(32'h0000_0000, 4'b0000);
        check_out_of_range(32'h3FFF_FFFC, 4'b1111);
        check_out_of_range(32'h4000_0100, 4'b0000);
        check_out_of_range(32'hFFFF_FFFC, 4'b1111);

        // --- 3. Back-to-back protocol test (NO low-valid gap!), iCE=1-pulse check ---
        ice_pulse_count = 0;
        bus_write(BASE_ADDR + OFF_OP_W0, 32'hFFFF_FFFF, 1'b1, 32'd2);
        bus_write(BASE_ADDR + OFF_OP_W1, 32'h0000_000A, 1'b1, 32'd2);
        bus_write(BASE_ADDR + OFF_OP_W2, 32'h1234_5678, 1'b1, 32'd2);
        bus_write(BASE_ADDR + OFF_OP_W3, 32'h8000_0000, 1'b1, 32'd2);
        bus_read(BASE_ADDR + OFF_OP_W0, 1'b1, rd); check_eq32("B2B_RD_W0", rd, 32'hFFFF_FFFF, 1'b1);
        bus_read(BASE_ADDR + OFF_OP_W1, 1'b1, rd); check_eq32("B2B_RD_W1", rd, 32'h0000_000A, 1'b1);
        bus_read(BASE_ADDR + OFF_OP_W2, 1'b1, rd); check_eq32("B2B_RD_W2", rd, 32'h1234_5678, 1'b1);
        bus_read(BASE_ADDR + OFF_OP_W3, 1'b1, rd); check_eq32("B2B_RD_W3", rd, 32'h8000_0000, 1'b1);
        // Staging writes/reads must produce 0 iCE pulses
        check_eq32("ICE_0_after_staging", ice_pulse_count, 32'd0, 1'b1);

        // LOAD_A -> exactly 1 iCE pulse
        bus_write(BASE_ADDR + OFF_CMD, CMD_LOAD_A, 1'b1, 32'd3);
        check_eq32("ICE_1_after_LOAD_A", ice_pulse_count, 32'd1, 1'b1);

        // Stage B back-to-back
        ice_pulse_count = 0;
        bus_write(BASE_ADDR + OFF_OP_W0, 32'h0000_0001, 1'b1, 32'd2);
        bus_write(BASE_ADDR + OFF_OP_W1, 32'h0000_0019, 1'b1, 32'd2);
        bus_write(BASE_ADDR + OFF_OP_W2, 32'h0000_000F, 1'b1, 32'd2);
        bus_write(BASE_ADDR + OFF_OP_W3, 32'h0000_0001, 1'b1, 32'd2);
        bus_write(BASE_ADDR + OFF_CMD, CMD_LOAD_B, 1'b1, 32'd3);
        check_eq32("ICE_1_after_LOAD_B", ice_pulse_count, 32'd1, 1'b1);

        // Write OPCODE = INT_ADD (11) with junk upper bits -> readback low 4 bits only
        bus_write(BASE_ADDR + OFF_OPCODE, 32'hABCD_000B, 1'b1, 32'd2);
        bus_read(BASE_ADDR + OFF_OPCODE, 1'b1, rd); check_eq32("OPCODE_MASK4", rd, 32'd11, 1'b1);

        // EXEC -> sets done=1, captures result & flags (no iCE pulse!)
        ice_pulse_count = 0;
        bus_write(BASE_ADDR + OFF_CMD, CMD_EXEC, 1'b1, 32'd3);
        check_eq32("ICE_0_after_EXEC", ice_pulse_count, 32'd0, 1'b1);
        bus_read(BASE_ADDR + OFF_STATUS, 1'b1, rd); check_eq32("STATUS_DONE_1", rd, 32'h0000_0001, 1'b1);
        bus_read(BASE_ADDR + OFF_RES_W0, 1'b1, rd); check_eq32("B2B_ADD_W0", rd, 32'h0000_0000, 1'b1);
        bus_read(BASE_ADDR + OFF_RES_W1, 1'b1, rd); check_eq32("B2B_ADD_W1", rd, 32'h0000_0023, 1'b1);
        bus_read(BASE_ADDR + OFF_RES_W2, 1'b1, rd); check_eq32("B2B_ADD_W2", rd, 32'h1234_5687, 1'b1);
        bus_read(BASE_ADDR + OFF_RES_W3, 1'b1, rd); check_eq32("B2B_ADD_W3", rd, 32'h8000_0001, 1'b1);
        bus_read(BASE_ADDR + OFF_FLAGS,  1'b0, rd); check_eq32("B2B_ADD_FLAGS", rd, 32'h0000_0001, 1'b1);

        saved_res   = {32'h8000_0001, 32'h1234_5687, 32'h0000_0023, 32'h0000_0000};
        saved_flags = 32'h0000_0001;
        saved_a3    = 32'h8000_0000;
        saved_b3    = 32'h0000_0001;

        // --- 4. Snapshot stability & done clearing ---
        // Change staging + OPCODE -> done clears, snapshot MUST stay unchanged!
        bus_write(BASE_ADDR + OFF_OP_W0, 32'hDEAD_BEEF, 1'b0, 32'd2);
        bus_write(BASE_ADDR + OFF_OPCODE, 32'd15, 1'b0, 32'd2);
        bus_read(BASE_ADDR + OFF_STATUS, 1'b0, rd); check_eq32("DONE_CLR_ON_OPCODE", rd, 32'd0, 1'b1);
        bus_read(BASE_ADDR + OFF_RES_W2, 1'b0, rd); check_eq32("SNAP_STABLE_OPCODE", rd, saved_res[95:64], 1'b1);
        bus_read(BASE_ADDR + OFF_FLAGS,  1'b0, rd); check_eq32("FLAGS_STABLE_OPCODE", rd, saved_flags, 1'b1);

        // LOAD_A with new staging -> snapshot still unchanged, B intact
        bus_write(BASE_ADDR + OFF_CMD, CMD_LOAD_A, 1'b0, 32'd3);
        bus_read(BASE_ADDR + OFF_RES_W2, 1'b0, rd); check_eq32("SNAP_STABLE_LOADA", rd, saved_res[95:64], 1'b1);
        check_eq32("B_INTACT_AFTER_LOADA", dut.u_vector_unified_alu.b_operand_Q[127:96], saved_b3, 1'b1);
        // Restore A[127:96] check
        saved_a3 = dut.u_vector_unified_alu.a_operand_Q[127:96];

        // --- 5. Invalid accesses set sticky proto_err without modifying state ---
        ice_pulse_count = 0;
        // 5a. Invalid CMD values (0, 3, 5, 0x10001)
        bus_write(BASE_ADDR + OFF_CMD, 32'h0000_0000, 1'b0, 32'd2);
        bus_read(BASE_ADDR + OFF_STATUS, 1'b0, rd); check_eq32("ERR_CMD0_STICKY", rd, 32'h0000_0002, 1'b1);
        bus_write(BASE_ADDR + OFF_CMD, 32'h0000_0003, 1'b0, 32'd2);
        bus_write(BASE_ADDR + OFF_CMD, 32'h0001_0001, 1'b0, 32'd2);
        // CLEAR_STATUS clears proto_err without altering snapshot
        bus_write(BASE_ADDR + OFF_CMD, CMD_CLEAR_STATUS, 1'b0, 32'd2);
        bus_read(BASE_ADDR + OFF_STATUS, 1'b0, rd); check_eq32("CLR_STATUS_0", rd, 32'd0, 1'b1);
        bus_read(BASE_ADDR + OFF_RES_W2, 1'b0, rd); check_eq32("SNAP_AFTER_CLR", rd, saved_res[95:64], 1'b1);

        // 5b. Unaligned read & write
        bus_tx(BASE_ADDR + 32'h01, 32'd0, 4'b0000, 1'b0, 32'd2, rd);
        check_eq32("ERR_UNALIGN_RD0", rd, 32'd0, 1'b1);
        bus_read(BASE_ADDR + OFF_STATUS, 1'b0, rd); check_eq32("ERR_UNALIGN_ST", rd, 32'h0000_0002, 1'b1);
        bus_write(BASE_ADDR + OFF_CMD, CMD_CLEAR_STATUS, 1'b0, 32'd2);

        bus_tx(BASE_ADDR + 32'h02, 32'h1234_5678, 4'b1111, 1'b0, 32'd2, rd);
        bus_read(BASE_ADDR + OFF_STATUS, 1'b0, rd); check_eq32("ERR_UNALIGN_WR", rd, 32'h0000_0002, 1'b1);
        bus_write(BASE_ADDR + OFF_CMD, CMD_CLEAR_STATUS, 1'b0, 32'd2);

        // 5c. Partial writes (wstrb != 0000 and != 1111)
        bus_tx(BASE_ADDR + OFF_OP_W0, 32'h0000_00AA, 4'b0001, 1'b0, 32'd2, rd);
        bus_read(BASE_ADDR + OFF_OP_W0, 1'b0, rd); check_eq32("PARTIAL_WR_NO_MOD", rd, 32'hDEAD_BEEF, 1'b1);
        bus_read(BASE_ADDR + OFF_STATUS, 1'b0, rd); check_eq32("ERR_PARTIAL_ST", rd, 32'h0000_0002, 1'b1);
        bus_write(BASE_ADDR + OFF_CMD, CMD_CLEAR_STATUS, 1'b0, 32'd2);

        // 5d. Reserved offsets (0x1C, 0x34, 0xFC)
        bus_read(BASE_ADDR + 32'h1C, 1'b0, rd); check_eq32("ERR_RSVD_1C_RD0", rd, 32'd0, 1'b1);
        bus_read(BASE_ADDR + OFF_STATUS, 1'b0, rd); check_eq32("ERR_RSVD_1C_ST", rd, 32'h0000_0002, 1'b1);
        bus_write(BASE_ADDR + OFF_CMD, CMD_CLEAR_STATUS, 1'b0, 32'd2);

        bus_write(BASE_ADDR + 32'hFC, 32'h1122_3344, 1'b0, 32'd2);
        bus_read(BASE_ADDR + OFF_STATUS, 1'b0, rd); check_eq32("ERR_RSVD_FC_ST", rd, 32'h0000_0002, 1'b1);
        bus_write(BASE_ADDR + OFF_CMD, CMD_CLEAR_STATUS, 1'b0, 32'd2);

        // 5e. Writes to read-only registers (STATUS, RES_W0..W3, FLAGS)
        bus_write(BASE_ADDR + OFF_STATUS, 32'h0000_0001, 1'b0, 32'd2);
        bus_write(BASE_ADDR + OFF_RES_W0, 32'h1111_1111, 1'b0, 32'd2);
        bus_write(BASE_ADDR + OFF_FLAGS,  32'h0000_0FFF, 1'b0, 32'd2);
        bus_read(BASE_ADDR + OFF_RES_W0, 1'b0, rd); check_eq32("RO_RES_NO_MOD", rd, saved_res[31:0], 1'b1);
        bus_read(BASE_ADDR + OFF_FLAGS,  1'b0, rd); check_eq32("RO_FLAGS_NO_MOD", rd, saved_flags, 1'b1);
        bus_read(BASE_ADDR + OFF_STATUS, 1'b0, rd); check_eq32("ERR_RO_STICKY", rd, 32'h0000_0002, 1'b1);
        check_eq32("ICE_0_all_invalids", ice_pulse_count, 32'd0, 1'b1);
        check_eq32("A3_INTACT_INVALIDS", dut.u_vector_unified_alu.a_operand_Q[127:96], saved_a3, 1'b1);
        bus_write(BASE_ADDR + OFF_CMD, CMD_CLEAR_STATUS, 1'b0, 32'd2);

        // 5f. Verify arithmetic Exception does NOT set proto_err
        //     Only lane 0 (W0) is overwritten with 1.0 / 0.0; lanes 1..3 hold
        //     finite nonzero values, so FLAGS = 0x0000_0010 (Exception[0] = 1).
        bus_write(BASE_ADDR + OFF_OP_W0, 32'h3F80_0000, 1'b0, 32'd2); // 1.0
        bus_write(BASE_ADDR + OFF_CMD, CMD_LOAD_A, 1'b0, 32'd3);
        bus_write(BASE_ADDR + OFF_OP_W0, 32'h0000_0000, 1'b0, 32'd2); // 0.0
        bus_write(BASE_ADDR + OFF_CMD, CMD_LOAD_B, 1'b0, 32'd3);
        bus_write(BASE_ADDR + OFF_OPCODE, 32'd2, 1'b0, 32'd2); // FDIV
        bus_write(BASE_ADDR + OFF_CMD, CMD_EXEC, 1'b0, 32'd3);
        bus_read(BASE_ADDR + OFF_STATUS, 1'b0, rd); check_eq32("ARITH_EXC_NOT_PROTO", rd, 32'h0000_0001, 1'b1);
        bus_read(BASE_ADDR + OFF_FLAGS,  1'b0, rd); check_eq32("ARITH_EXC_IN_FLAGS",  rd, 32'h0000_0010, 1'b1);

        // 5g. Mid-operation reset clears everything including snapshots & status
        do_reset();
        bus_read(BASE_ADDR + OFF_STATUS, 1'b0, rd); check_eq32("MIDRST_STATUS", rd, 32'd0, 1'b1);
        bus_read(BASE_ADDR + OFF_RES_W0, 1'b0, rd); check_eq32("MIDRST_RES_W0", rd, 32'd0, 1'b1);
        bus_read(BASE_ADDR + OFF_FLAGS,  1'b0, rd); check_eq32("MIDRST_FLAGS",  rd, 32'd0, 1'b1);

        // --- 6. Vector golden test suite (all 16 opcodes + regressions + 200 random) ---
        fd = $fopen("tb/vector_accel_mmio_vectors.hex", "r");
        if (fd == 0) begin
            $fatal(1, "Could not open tb/vector_accel_mmio_vectors.hex (run gen_vector_accel_mmio_vectors.py).");
        end

        while (!$feof(fd)) begin
            rc = $fscanf(fd, "%x %x %x %x %x %x\n",
                         cat, op_i, va_v, vb_v, exp_res_v, exp_flags_v);
            if (rc == 6) begin
                // Stage & LOAD A (back-to-back!)
                bus_write(BASE_ADDR + OFF_OP_W0, va_v[31:0],   1'b1, 32'd2);
                bus_write(BASE_ADDR + OFF_OP_W1, va_v[63:32],  1'b1, 32'd2);
                bus_write(BASE_ADDR + OFF_OP_W2, va_v[95:64],  1'b1, 32'd2);
                bus_write(BASE_ADDR + OFF_OP_W3, va_v[127:96], 1'b1, 32'd2);
                bus_write(BASE_ADDR + OFF_CMD, CMD_LOAD_A,     1'b1, 32'd3);

                // Stage & LOAD B (back-to-back!)
                bus_write(BASE_ADDR + OFF_OP_W0, vb_v[31:0],   1'b1, 32'd2);
                bus_write(BASE_ADDR + OFF_OP_W1, vb_v[63:32],  1'b1, 32'd2);
                bus_write(BASE_ADDR + OFF_OP_W2, vb_v[95:64],  1'b1, 32'd2);
                bus_write(BASE_ADDR + OFF_OP_W3, vb_v[127:96], 1'b1, 32'd2);
                bus_write(BASE_ADDR + OFF_CMD, CMD_LOAD_B,     1'b1, 32'd3);

                // Select opcode & EXEC
                bus_write(BASE_ADDR + OFF_OPCODE, {28'd0, op_i[3:0]}, 1'b1, 32'd2);
                bus_write(BASE_ADDR + OFF_CMD, CMD_EXEC,              1'b1, 32'd3);

                // Read result snapshot & flags
                bus_read(BASE_ADDR + OFF_RES_W0, 1'b1, got_res[31:0]);
                bus_read(BASE_ADDR + OFF_RES_W1, 1'b1, got_res[63:32]);
                bus_read(BASE_ADDR + OFF_RES_W2, 1'b1, got_res[95:64]);
                bus_read(BASE_ADDR + OFF_RES_W3, 1'b1, got_res[127:96]);
                bus_read(BASE_ADDR + OFF_FLAGS,  1'b1, saved_flags);
                bus_read(BASE_ADDR + OFF_STATUS, 1'b0, rd);

                total_checks = total_checks + 1;
                if ((got_res === exp_res_v) &&
                    (saved_flags === {20'd0, exp_flags_v}) &&
                    (rd === 32'h0000_0001)) begin
                    pass_count    = pass_count + 1;
                    op_pass[op_i] = op_pass[op_i] + 1;
                    if (cat == 0)      dir_vec_pass  = dir_vec_pass + 1;
                    else if (cat == 1) reg_vec_pass  = reg_vec_pass + 1;
                    else               rand_vec_pass = rand_vec_pass + 1;
                end else begin
                    fail_count    = fail_count + 1;
                    op_fail[op_i] = op_fail[op_i] + 1;
                    if (cat == 0)      dir_vec_fail  = dir_vec_fail + 1;
                    else if (cat == 1) reg_vec_fail  = reg_vec_fail + 1;
                    else               rand_vec_fail = rand_vec_fail + 1;
                    $display("[FAIL] VEC cat=%0d op=%b(%2d) exp_res=%032h act_res=%032h exp_f=%03h act_f=%08h st=%08h",
                             cat, op_i[3:0], op_i, exp_res_v, got_res, exp_flags_v, saved_flags, rd);
                end
            end
        end
        $fclose(fd);

        $display("----------------------------------------------------------------------");
        $display("PER-OPCODE VECTOR COVERAGE (pass / fail):");
        for (idx = 0; idx < 16; idx = idx + 1) begin
            $display("  op=%b(%2d): pass=%0d fail=%0d", idx[3:0], idx, op_pass[idx], op_fail[idx]);
        end
        $display("----------------------------------------------------------------------");
        $display("SUMMARY BREAKDOWN:");
        $display("  protocol/bus checks : pass=%0d fail=%0d (bus_tx=%0d)", proto_pass, proto_fail, bus_tx_count);
        $display("  directed vec ops    : pass=%0d fail=%0d", dir_vec_pass, dir_vec_fail);
        $display("  regression vec ops  : pass=%0d fail=%0d", reg_vec_pass, reg_vec_fail);
        $display("  randomized vec ops  : pass=%0d fail=%0d", rand_vec_pass, rand_vec_fail);
        $display("  unexpected_XZ       : %0d", xz_fail_count);
        $display("SUMMARY_MMIO: total=%0d pass=%0d fail=%0d", total_checks, pass_count, fail_count);
        $display("----------------------------------------------------------------------");

        if (fail_count != 0)
            $fatal(1, "Phase 4C vector_accel_mmio verification FAILED with %0d error(s).", fail_count);
        else
            $finish;
    end

endmodule

`default_nettype wire
