`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Testbench: tb_vector_accel_mmio_opt
// Project: Optimized MMIO Peripheral Verification (Phase 5B.2)
//
// Re-runs all 224 Phase 4C golden vectors from tb/vector_accel_mmio_vectors.hex
// plus full protocol, negative-access, held-valid blocking EXEC latency,
// mixed-lane FDIV, reset-during-EXEC abort + recovery, snapshot stability,
// and back-to-back transaction checks.
// ============================================================================

module tb_vector_accel_mmio_opt;

    localparam integer EXP_VEC_COUNT = 224;
    localparam [31:0]  BASE          = 32'h4000_0000;
    localparam [31:0]  OFF_W0        = 32'h00;
    localparam [31:0]  OFF_W1        = 32'h04;
    localparam [31:0]  OFF_W2        = 32'h08;
    localparam [31:0]  OFF_W3        = 32'h0C;
    localparam [31:0]  OFF_OP        = 32'h10;
    localparam [31:0]  OFF_CMD       = 32'h14;
    localparam [31:0]  OFF_ST        = 32'h18;
    localparam [31:0]  OFF_R0        = 32'h20;
    localparam [31:0]  OFF_R1        = 32'h24;
    localparam [31:0]  OFF_R2        = 32'h28;
    localparam [31:0]  OFF_R3        = 32'h2C;
    localparam [31:0]  OFF_FL        = 32'h30;

    localparam [31:0] CMD_LOAD_A = 32'h1;
    localparam [31:0] CMD_LOAD_B = 32'h2;
    localparam [31:0] CMD_EXEC   = 32'h4;
    localparam [31:0] CMD_CLR    = 32'h8;

    reg clk;
    initial clk = 1'b0;
    always #5 clk = ~clk;

    reg         rst;
    reg         mem_valid;
    wire        mem_ready;
    reg  [31:0] mem_addr;
    reg  [31:0] mem_wdata;
    reg  [3:0]  mem_wstrb;
    wire [31:0] mem_rdata;

    vector_accel_mmio_opt dut (
        .clk       (clk),
        .rst       (rst),
        .mem_valid (mem_valid),
        .mem_ready (mem_ready),
        .mem_addr  (mem_addr),
        .mem_wdata (mem_wdata),
        .mem_wstrb (mem_wstrb),
        .mem_rdata (mem_rdata)
    );

    integer     v_cat [0:EXP_VEC_COUNT-1];
    reg [3:0]   v_op  [0:EXP_VEC_COUNT-1];
    reg [127:0] v_a   [0:EXP_VEC_COUNT-1];
    reg [127:0] v_b   [0:EXP_VEC_COUNT-1];
    reg [127:0] v_res [0:EXP_VEC_COUNT-1];
    reg [11:0]  v_flg [0:EXP_VEC_COUNT-1];
    integer     v_count;

    integer pass_cnt, fail_cnt, xz_fail, bus_txs;
    integer exec_dispatch_cnt, exec_complete_cnt;
    integer op_cov [0:15];
    integer lat_rw, lat_load, lat_nf_exec, lat_sf_exec, lat_ff_exec;
    reg     prev_exec_fire;

    always @(posedge clk) begin
        if (!rst) begin
            if ((mem_ready === 1'bx) || (mem_ready === 1'bz) || (^mem_rdata === 1'bx)) begin
                $display("[FAIL][XZ] ready=%b rdata=%h", mem_ready, mem_rdata);
                xz_fail <= xz_fail + 1;
            end
            if (dut.vec_exec_valid && dut.vec_exec_ready && !prev_exec_fire) begin
                exec_dispatch_cnt <= exec_dispatch_cnt + 1;
            end
            prev_exec_fire <= (dut.vec_exec_valid && dut.vec_exec_ready);
            if (dut.vec_resp_valid && dut.vec_resp_ready) begin
                exec_complete_cnt <= exec_complete_cnt + 1;
            end
        end else begin
            prev_exec_fire <= 1'b0;
        end
    end

    function is_special_lane;
        input [31:0] a, b;
        begin
            is_special_lane = ((a[30:23] == 8'd0)  && (a[22:0] == 23'd0)) ||
                              ((b[30:23] == 8'd0)  && (b[22:0] == 23'd0)) ||
                              ((a[30:23] == 8'hFF) && (a[22:0] == 23'd0)) ||
                              ((b[30:23] == 8'hFF) && (b[22:0] == 23'd0)) ||
                              ((a[30:23] == 8'hFF) && (a[22:0] != 23'd0)) ||
                              ((b[30:23] == 8'hFF) && (b[22:0] != 23'd0));
        end
    endfunction

    task load_vectors;
        integer fd, len, ntok, line_no;
        reg [1023:0] line;
        reg [319:0] extra;
        integer tc; reg [3:0] to; reg [127:0] ta, tb, tr; reg [11:0] tf;
        begin
            v_count = 0; line_no = 0;
            fd = $fopen("tb/vector_accel_mmio_vectors.hex", "r");
            if (fd == 0) $fatal(1, "Missing tb/vector_accel_mmio_vectors.hex");
            while (!$feof(fd)) begin
                line = 1024'd0;
                len = $fgets(line, fd);
                if (len > 0) begin
                    line_no = line_no + 1;
                    ntok = $sscanf(line, "%x %x %x %x %x %x %s", tc, to, ta, tb, tr, tf, extra);
                    if (ntok == -1 || ntok == 0) begin
                    end else if (ntok != 6) begin
                        $fclose(fd); $fatal(1, "Malformed line %0d (ntok=%0d)", line_no, ntok);
                    end else if (v_count >= EXP_VEC_COUNT) begin
                        $fclose(fd); $fatal(1, "Vector overflow");
                    end else begin
                        v_cat[v_count]=tc; v_op[v_count]=to; v_a[v_count]=ta; v_b[v_count]=tb;
                        v_res[v_count]=tr; v_flg[v_count]=tf; v_count=v_count+1;
                    end
                end
            end
            $fclose(fd);
            if (v_count != EXP_VEC_COUNT) $fatal(1, "Expected %0d vectors, got %0d", EXP_VEC_COUNT, v_count);
            $display("[INFO] Loaded %0d golden MMIO vector ops", v_count);
        end
    endtask

    task bus_tx;
        input  [31:0] addr;
        input  [31:0] wdata;
        input  [3:0]  wstrb;
        input         drop_valid_gap;
        output [31:0] rdata_out;
        output integer cycles_out;
        integer cy;
        begin
            @(negedge clk);
            mem_valid = 1'b1; mem_addr = addr; mem_wdata = wdata; mem_wstrb = wstrb;
            cy = 0;
            // Hold mem_valid high until mem_ready samples high
            begin : wait_rdy
                while (cy < 80) begin
                    @(posedge clk);
                    cy = cy + 1;
                    #1;
                    if (mem_ready === 1'b1) begin
                        rdata_out = mem_rdata;
                        disable wait_rdy;
                    end
                end
                $display("[FAIL] Bus timeout addr=%08h wdata=%08h wstrb=%b", addr, wdata, wstrb);
                fail_cnt = fail_cnt + 1;
                rdata_out = 32'd0;
            end
            cycles_out = cy;
            bus_txs = bus_txs + 1;
            if (drop_valid_gap) begin
                @(negedge clk);
                mem_valid = 1'b0;
            end
        end
    endtask

    task check_eq32;
        input [31:0] got, exp;
        input [127:0] label;
        begin
            if (got === exp) pass_cnt = pass_cnt + 1;
            else begin
                fail_cnt = fail_cnt + 1;
                if (fail_cnt <= 20) $display("[FAIL] %0s: got=%08h exp=%08h", label, got, exp);
            end
        end
    endtask

    integer i, cyc, k;
    reg [31:0] rval, r0, r1, r2, r3, fl, st;
    reg [127:0] got_res;
    reg all_spec;

    initial begin
        rst=1; mem_valid=0; mem_addr=0; mem_wdata=0; mem_wstrb=0;
        pass_cnt=0; fail_cnt=0; xz_fail=0; bus_txs=0;
        exec_dispatch_cnt=0; exec_complete_cnt=0; prev_exec_fire=0;
        lat_rw=0; lat_load=0; lat_nf_exec=0; lat_sf_exec=0; lat_ff_exec=0;
        for (k=0; k<16; k=k+1) op_cov[k]=0;

        $display("======================================================================");
        $display("PHASE 5B.2: Optimized MMIO Peripheral Verification");
        $display("======================================================================");
        load_vectors();

        // Reset check
        repeat (4) @(posedge clk); #1;
        check_eq32({31'd0, mem_ready}, 32'd0, "RST_READY");
        @(negedge clk); rst = 0;

        // Out-of-range access must NOT assert mem_ready
        @(negedge clk); mem_valid=1; mem_addr=32'h5000_0000; mem_wdata=0; mem_wstrb=0;
        repeat (4) begin @(posedge clk); #1; check_eq32({31'd0, mem_ready}, 32'd0, "OOR_NO_ACK"); end
        @(negedge clk); mem_valid=0;

        // Run all 224 golden vector ops (back-to-back without valid gaps on even indices)
        for (i = 0; i < v_count; i = i + 1) begin
            all_spec = is_special_lane(v_a[i][31:0], v_b[i][31:0]) &&
                       is_special_lane(v_a[i][63:32], v_b[i][63:32]) &&
                       is_special_lane(v_a[i][95:64], v_b[i][95:64]) &&
                       is_special_lane(v_a[i][127:96], v_b[i][127:96]);

            bus_tx(BASE+OFF_W0, v_a[i][31:0],   4'hF, (i[0]==1), rval, cyc); if (lat_rw==0) lat_rw=cyc;
            bus_tx(BASE+OFF_W1, v_a[i][63:32],  4'hF, (i[0]==1), rval, cyc);
            bus_tx(BASE+OFF_W2, v_a[i][95:64],  4'hF, (i[0]==1), rval, cyc);
            bus_tx(BASE+OFF_W3, v_a[i][127:96], 4'hF, (i[0]==1), rval, cyc);
            bus_tx(BASE+OFF_CMD, CMD_LOAD_A,    4'hF, (i[0]==1), rval, cyc); if (lat_load==0) lat_load=cyc;

            bus_tx(BASE+OFF_W0, v_b[i][31:0],   4'hF, (i[0]==1), rval, cyc);
            bus_tx(BASE+OFF_W1, v_b[i][63:32],  4'hF, (i[0]==1), rval, cyc);
            bus_tx(BASE+OFF_W2, v_b[i][95:64],  4'hF, (i[0]==1), rval, cyc);
            bus_tx(BASE+OFF_W3, v_b[i][127:96], 4'hF, (i[0]==1), rval, cyc);
            bus_tx(BASE+OFF_CMD, CMD_LOAD_B,    4'hF, (i[0]==1), rval, cyc);

            bus_tx(BASE+OFF_OP, {28'd0, v_op[i]}, 4'hF, (i[0]==1), rval, cyc);
            bus_tx(BASE+OFF_CMD, CMD_EXEC,        4'hF, 1'b1,      rval, cyc);
            op_cov[v_op[i]] = op_cov[v_op[i]] + 1;

            if (v_op[i] != 4'd2) begin
                lat_nf_exec = cyc;
                // With gap (i odd): ST_IDLE->mem_ready = 4; back-to-back no gap (i even): 5
                if (cyc != ((i[0] == 1) ? 4 : 5)) begin
                    $display("[FAIL] non-FDIV EXEC lat=%0d (exp %0d) gap=%0b", cyc, (i[0]==1)?4:5, i[0]);
                    fail_cnt = fail_cnt + 1;
                end
            end else if (all_spec) begin
                lat_sf_exec = cyc;
                if (cyc != ((i[0] == 1) ? 6 : 7)) begin
                    $display("[FAIL] spec-FDIV EXEC lat=%0d (exp %0d) gap=%0b", cyc, (i[0]==1)?6:7, i[0]);
                    fail_cnt = fail_cnt + 1;
                end
            end else begin
                lat_ff_exec = cyc;
                if (cyc != ((i[0] == 1) ? 34 : 35)) begin
                    $display("[FAIL] fin/mix-FDIV EXEC lat=%0d (exp %0d) gap=%0b", cyc, (i[0]==1)?34:35, i[0]);
                    fail_cnt = fail_cnt + 1;
                end
            end

            bus_tx(BASE+OFF_ST, 0, 4'h0, 1'b1, st, cyc);
            check_eq32(st, 32'd1, "STATUS_DONE");

            bus_tx(BASE+OFF_R0, 0, 4'h0, 1'b0, r0, cyc);
            bus_tx(BASE+OFF_R1, 0, 4'h0, 1'b0, r1, cyc);
            bus_tx(BASE+OFF_R2, 0, 4'h0, 1'b0, r2, cyc);
            bus_tx(BASE+OFF_R3, 0, 4'h0, 1'b0, r3, cyc);
            bus_tx(BASE+OFF_FL, 0, 4'h0, 1'b1, fl, cyc);
            got_res = {r3, r2, r1, r0};

            if (got_res === v_res[i] && fl === {20'd0, v_flg[i]}) begin
                pass_cnt = pass_cnt + 1;
            end else begin
                fail_cnt = fail_cnt + 1;
                if (fail_cnt <= 20)
                    $display("[FAIL] vec=%0d op=%0d got=%032h fl=%08h exp=%032h fl=%08h",
                             i, v_op[i], got_res, fl, v_res[i], {20'd0, v_flg[i]});
            end
        end

        // Protocol & invalid-access checks (preserve last snapshot!)
        bus_tx(BASE+OFF_CMD, 0, 4'h0, 1'b1, rval, cyc); check_eq32(rval, 0, "CMD_RD_ZERO");
        bus_tx(BASE+32'h34,  0, 4'h0, 1'b1, rval, cyc); check_eq32(rval, 0, "RSVD_RD_ZERO");
        bus_tx(BASE+OFF_ST,  0, 4'h0, 1'b1, st,   cyc); check_eq32(st, 32'd3, "STICKY_PERR");
        bus_tx(BASE+OFF_CMD, CMD_CLR, 4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_ST,  0, 4'h0, 1'b1, st,   cyc); check_eq32(st, 32'd0, "CLR_STAT");

        bus_tx(BASE+OFF_CMD, 32'd3, 4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_ST,  0, 4'h0, 1'b1, st,   cyc); check_eq32(st, 32'd2, "BAD_CMD");
        bus_tx(BASE+OFF_CMD, CMD_CLR, 4'hF, 1'b1, rval, cyc);

        bus_tx(BASE+OFF_W0, 32'hAA, 4'b0001, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_ST, 0, 4'h0, 1'b1, st, cyc); check_eq32(st, 32'd2, "PARTIAL_WR");
        bus_tx(BASE+OFF_CMD, CMD_CLR, 4'hF, 1'b1, rval, cyc);

        bus_tx(BASE+OFF_R0, 32'hDEAD, 4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_ST, 0, 4'h0, 1'b1, st, cyc); check_eq32(st, 32'd2, "RO_WR");
        bus_tx(BASE+OFF_R0, 0, 4'h0, 1'b1, rval, cyc); check_eq32(rval, r0, "SNAP_PRESERVED");
        bus_tx(BASE+OFF_CMD, CMD_CLR, 4'hF, 1'b1, rval, cyc);

        bus_tx(BASE+32'h02, 0, 4'h0, 1'b1, rval, cyc); check_eq32(rval, 0, "UNALIGNED_RD");
        bus_tx(BASE+OFF_ST, 0, 4'h0, 1'b1, st, cyc); check_eq32(st, 32'd2, "UNALIGNED_PERR");
        bus_tx(BASE+OFF_CMD, CMD_CLR, 4'hF, 1'b1, rval, cyc);

        // Directed all-special FDIV vector (verify 6-cycle ST_IDLE->mem_ready)
        bus_tx(BASE+OFF_W0, 32'h00000000, 4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_W1, 32'h7F800000, 4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_W2, 32'hBF800000, 4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_W3, 32'h7F800001, 4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_CMD, CMD_LOAD_A,  4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_W0, 32'h00000000, 4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_W1, 32'hFF800000, 4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_W2, 32'h00000000, 4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_W3, 32'h3F800000, 4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_CMD, CMD_LOAD_B,  4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_OP,  32'd2,       4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_CMD, CMD_EXEC,    4'hF, 1'b1, rval, cyc);
        lat_sf_exec = cyc;
        check_eq32(cyc, 32'd6, "SPEC_FDIV_EXEC_LAT");
        bus_tx(BASE+OFF_FL,  0,           4'h0, 1'b1, fl,   cyc);
        check_eq32(fl, 32'h000000F0, "SPEC_FDIV_FLAGS");

        // Reset during long-running FDIV EXEC + verify clean recovery
        bus_tx(BASE+OFF_W0, 32'h3F800000, 4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_W1, 32'h3F800000, 4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_W2, 32'h3F800000, 4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_W3, 32'h3F800000, 4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_CMD, CMD_LOAD_A,  4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_W0, 32'h40400000, 4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_W1, 32'h40400000, 4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_W2, 32'h40400000, 4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_W3, 32'h40400000, 4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_CMD, CMD_LOAD_B,  4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_OP,  32'd2,       4'hF, 1'b1, rval, cyc);

        @(negedge clk); mem_valid=1; mem_addr=BASE+OFF_CMD; mem_wdata=CMD_EXEC; mem_wstrb=4'hF;
        repeat (10) begin
            @(posedge clk); #1;
            check_eq32({31'd0, mem_ready}, 32'd0, "NO_PREMATURE_READY");
            check_eq32({31'd0, dut.done_q}, 32'd0, "NO_PREMATURE_DONE");
        end
        @(negedge clk); rst=1; mem_valid=0;
        repeat (3) @(posedge clk); #1;
        check_eq32({31'd0, mem_ready}, 32'd0, "ABORT_RST_RDY");
        check_eq32({31'd0, dut.done_q}, 32'd0, "ABORT_RST_DONE");
        @(negedge clk); rst=0;

        // Post-reset recovery check (1.5 + 2.25 = 3.75)
        bus_tx(BASE+OFF_W0, 32'h3FC00000, 4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_CMD, CMD_LOAD_A,  4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_W0, 32'h40100000, 4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_CMD, CMD_LOAD_B,  4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_OP,  32'd0,       4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_CMD, CMD_EXEC,    4'hF, 1'b1, rval, cyc);
        bus_tx(BASE+OFF_R0,  0,           4'h0, 1'b1, rval, cyc);
        check_eq32(rval, 32'h40700000, "POST_RST_RECOVERY");

        // Dispatch accounting: 224 + 1 spec-FDIV + 1 aborted + 1 recovery = 227 dispatched, 226 completed
        if (exec_dispatch_cnt !== 227 || exec_complete_cnt !== 226) begin
            $display("[FAIL] EXEC accounting disp=%0d(exp 227) comp=%0d(exp 226)",
                     exec_dispatch_cnt, exec_complete_cnt);
            fail_cnt = fail_cnt + 1;
        end
        for (k=0; k<16; k=k+1) begin
            if (op_cov[k] == 0) begin $display("[FAIL] op %0d uncovered", k); fail_cnt = fail_cnt + 1; end
        end

        $display("----------------------------------------------------------------------");
        $display("bus_txs=%0d exec_disp=%0d exec_comp=%0d", bus_txs, exec_dispatch_cnt, exec_complete_cnt);
        $display("latencies (cycles): RW=%0d LOAD=%0d non-FDIV_EXEC=%0d spec-FDIV_EXEC=%0d fin-FDIV_EXEC=%0d",
                 lat_rw, lat_load, lat_nf_exec, lat_sf_exec, lat_ff_exec);
        $display("SUMMARY_MMIO_OPT: pass=%0d fail=%0d xz_fail=%0d", pass_cnt, fail_cnt, xz_fail);
        $display("----------------------------------------------------------------------");

        if (fail_cnt != 0 || xz_fail != 0)
            $fatal(1, "tb_vector_accel_mmio_opt FAILED");
        else begin
            $display("RESULT: PASS");
            $finish;
        end
    end

endmodule

`default_nettype wire
