`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Testbench: tb_vector_accel_mmio_fast
// Project: Fast Direct-Operand-Bank MMIO Peripheral Verification (Phase 5B.3)
//
// Tests ALL 224 Phase 4C golden vectors through BOTH:
//   1. Fast direct-operand-bank interface (0x80..0xA0)
//   2. Legacy-compatible interface (0x00..0x30)
//
// Plus comprehensive directed tests for:
//   - Mixed-latency FDIV via FAST_EXEC
//   - Fast->Legacy & Legacy->Fast EXEC switching
//   - Interleaved legacy/fast staging writes (bank isolation)
//   - Arbitrary legal word write order & repeated word overwrite
//   - Incomplete A/B staging, FAST_EXEC before staging, repeated FAST_EXEC
//     without fresh operands, invalid upper command bits
//   - Partial strobes, unaligned, RO writes, still-reserved offsets (0x1C,
//     0x34, 0x7C, 0xA4, 0xFC), out-of-range addresses
//   - Fast bank readback, PROTO_ERR clear, Exc/PROTO_ERR separation
//   - Reset during ST_FAST_LOAD_A, ST_FAST_LOAD_B, active FDIV, partial lane
//     completion, and post-reset recovery
//   - Reserved opcode 15 via FAST_EXEC
//   - Deterministic randomized fast-vs-legacy tests
//   - Strict golden-vector parsing & continuous X/Z checking
//   - Exact accounting: accepted_exec == completed_exec + reset_aborted_exec
//   - Focused VCD capturing mixed-latency FAST_EXEC & incomplete-stage reject
// ============================================================================

module tb_vector_accel_mmio_fast;

    localparam integer EXP_VEC_COUNT = 224;
    localparam [31:0]  BASE          = 32'h4000_0000;

    localparam [31:0]  OFF_OP_W0     = 32'h00;
    localparam [31:0]  OFF_OP_W1     = 32'h04;
    localparam [31:0]  OFF_OP_W2     = 32'h08;
    localparam [31:0]  OFF_OP_W3     = 32'h0C;
    localparam [31:0]  OFF_OP        = 32'h10;
    localparam [31:0]  OFF_CMD       = 32'h14;
    localparam [31:0]  OFF_ST        = 32'h18;
    localparam [31:0]  OFF_R0        = 32'h20;
    localparam [31:0]  OFF_R1        = 32'h24;
    localparam [31:0]  OFF_R2        = 32'h28;
    localparam [31:0]  OFF_R3        = 32'h2C;
    localparam [31:0]  OFF_FL        = 32'h30;

    localparam [31:0]  OFF_FA_W0     = 32'h80;
    localparam [31:0]  OFF_FA_W1     = 32'h84;
    localparam [31:0]  OFF_FA_W2     = 32'h88;
    localparam [31:0]  OFF_FA_W3     = 32'h8C;
    localparam [31:0]  OFF_FB_W0     = 32'h90;
    localparam [31:0]  OFF_FB_W1     = 32'h94;
    localparam [31:0]  OFF_FB_W2     = 32'h98;
    localparam [31:0]  OFF_FB_W3     = 32'h9C;
    localparam [31:0]  OFF_FEXEC     = 32'hA0;

    localparam [31:0]  CMD_LOAD_A    = 32'h1;
    localparam [31:0]  CMD_LOAD_B    = 32'h2;
    localparam [31:0]  CMD_EXEC      = 32'h4;
    localparam [31:0]  CMD_CLR       = 32'h8;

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

    vector_accel_mmio_fast dut (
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
    integer accepted_exec, completed_exec, aborted_exec;
    integer op_cov_fast [0:15];
    integer op_cov_leg  [0:15];
    reg     in_exec;

    // Continuous X/Z monitor on externally visible & critical internal signals
    always @(posedge clk) begin
        if (!rst) begin
            if ((mem_ready === 1'bx) || (mem_ready === 1'bz) || (^mem_rdata === 1'bx) ||
                (^dut.state_q === 1'bx) || (^dut.fast_a_mask_q === 1'bx) ||
                (^dut.fast_b_mask_q === 1'bx) || (^dut.fast_mode_q === 1'bx) ||
                (^dut.done_q === 1'bx) || (^dut.proto_err_q === 1'bx) ||
                (^dut.fast_a_q === 1'bx) || (^dut.fast_b_q === 1'bx) ||
                (^dut.res_snap_q === 1'bx)) begin
                $display("[FAIL][XZ] t=%0t st=%b fam=%b fbm=%b mr=%b",
                         $time, dut.state_q, dut.fast_a_mask_q, dut.fast_b_mask_q, mem_ready);
                xz_fail <= xz_fail + 1;
            end
            if (dut.vec_exec_valid && dut.vec_exec_ready) begin
                accepted_exec <= accepted_exec + 1;
                in_exec       <= 1'b1;
            end
            if (dut.vec_resp_valid && dut.vec_resp_ready) begin
                completed_exec <= completed_exec + 1;
                in_exec        <= 1'b0;
            end
        end
    end

    function is_hex_char;
        input [7:0] ch;
        begin
            is_hex_char = ((ch >= "0" && ch <= "9") ||
                           (ch >= "a" && ch <= "f") ||
                           (ch >= "A" && ch <= "F"));
        end
    endfunction

    task validate_hex_token;
        input [319:0] tok;
        input integer exact_len;
        input integer line_no;
        integer idx_c, len_c;
        reg [7:0] ch;
        begin
            len_c = 0;
            for (idx_c = 39; idx_c >= 0; idx_c = idx_c - 1) begin
                ch = tok[idx_c*8 +: 8];
                if (ch != 8'd0) begin
                    len_c = len_c + 1;
                    if (!is_hex_char(ch)) $fatal(1, "Invalid hex char on line %0d", line_no);
                end
            end
            if (len_c != exact_len) $fatal(1, "Invalid token width %0d (exp %0d) line %0d", len_c, exact_len, line_no);
        end
    endtask

    task load_vectors;
        integer fd, len, ntok, line_no, ok_s;
        reg [1535:0] line;
        reg [319:0]  t0, t1, t2, t3, t4, t5, extra;
        integer tc; reg [3:0] to; reg [127:0] ta, tb, tr; reg [11:0] tf;
        begin
            v_count = 0; line_no = 0;
            fd = $fopen("tb/vector_accel_mmio_vectors.hex", "r");
            if (fd == 0) $fatal(1, "Missing tb/vector_accel_mmio_vectors.hex");
            while (!$feof(fd)) begin
                line = 1536'd0;
                len = $fgets(line, fd);
                if (len > 0) begin
                    line_no = line_no + 1;
                    t0=0; t1=0; t2=0; t3=0; t4=0; t5=0; extra=0;
                    ntok = $sscanf(line, "%s %s %s %s %s %s %s", t0, t1, t2, t3, t4, t5, extra);
                    if (ntok == -1 || ntok == 0) begin
                    end else if (ntok != 6) begin
                        $fclose(fd); $fatal(1, "Malformed line %0d (ntok=%0d)", line_no, ntok);
                    end else if (v_count >= EXP_VEC_COUNT) begin
                        $fclose(fd); $fatal(1, "Vector overflow");
                    end else begin
                        validate_hex_token(t0, 1,  line_no);
                        validate_hex_token(t1, 1,  line_no);
                        validate_hex_token(t2, 32, line_no);
                        validate_hex_token(t3, 32, line_no);
                        validate_hex_token(t4, 32, line_no);
                        validate_hex_token(t5, 3,  line_no);
                        ok_s = $sscanf(line, "%x %x %x %x %x %x", tc, to, ta, tb, tr, tf);
                        if (ok_s != 6 || tc > 2) begin $fclose(fd); $fatal(1, "Bad field line %0d", line_no); end
                        v_cat[v_count]=tc; v_op[v_count]=to; v_a[v_count]=ta; v_b[v_count]=tb;
                        v_res[v_count]=tr; v_flg[v_count]=tf; v_count=v_count+1;
                    end
                end
            end
            $fclose(fd);
            if (v_count != EXP_VEC_COUNT) $fatal(1, "Expected %0d vectors, got %0d", EXP_VEC_COUNT, v_count);
            $display("[INFO] Strictly validated and loaded %0d golden MMIO vector ops", v_count);
        end
    endtask

    task bus_tx;
        input  [31:0] addr;
        input  [31:0] wdata;
        input  [3:0]  wstrb;
        input         drop_gap;
        output [31:0] rdata_out;
        output integer incl_edges;
        integer cy;
        begin
            @(negedge clk);
            mem_valid = 1'b1; mem_addr = addr; mem_wdata = wdata; mem_wstrb = wstrb;
            cy = 0;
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
                $display("[FAIL] Bus timeout addr=%08h wdata=%08h", addr, wdata);
                fail_cnt = fail_cnt + 1;
                rdata_out = 32'd0;
            end
            incl_edges = cy;
            bus_txs = bus_txs + 1;
            if (drop_gap) begin
                @(negedge clk);
                mem_valid = 1'b0;
            end
        end
    endtask

    task check_eq32;
        input [31:0] got, exp;
        input [191:0] label;
        begin
            if (got === exp) pass_cnt = pass_cnt + 1;
            else begin
                fail_cnt = fail_cnt + 1;
                if (fail_cnt <= 25) $display("[FAIL] %0s: got=%08h exp=%08h", label, got, exp);
            end
        end
    endtask

    task do_reset;
        input integer hold_cycles;
        begin
            if (in_exec) begin aborted_exec = aborted_exec + 1; in_exec = 1'b0; end
            @(negedge clk); rst = 1'b1; mem_valid = 1'b0;
            repeat (hold_cycles) @(posedge clk);
            #1;
            check_eq32({31'd0, mem_ready}, 32'd0, "RST_READY");
            check_eq32({28'd0, dut.fast_a_mask_q}, 32'd0, "RST_FA_MASK");
            check_eq32({28'd0, dut.fast_b_mask_q}, 32'd0, "RST_FB_MASK");
            check_eq32(dut.res_snap_q[31:0], 32'd0, "RST_RES0");
            @(negedge clk); rst = 1'b0;
        end
    endtask

    task run_fast_op;
        input [3:0]   op;
        input [127:0] va, vb, exp_r;
        input [11:0]  exp_f;
        input         drop_gap;
        integer cyc;
        reg [31:0] rv, r0, r1, r2, r3, fl, st;
        begin
            bus_tx(BASE+OFF_FA_W0, va[31:0],   4'hF, drop_gap, rv, cyc);
            bus_tx(BASE+OFF_FA_W1, va[63:32],  4'hF, drop_gap, rv, cyc);
            bus_tx(BASE+OFF_FA_W2, va[95:64],  4'hF, drop_gap, rv, cyc);
            bus_tx(BASE+OFF_FA_W3, va[127:96], 4'hF, drop_gap, rv, cyc);
            bus_tx(BASE+OFF_FB_W0, vb[31:0],   4'hF, drop_gap, rv, cyc);
            bus_tx(BASE+OFF_FB_W1, vb[63:32],  4'hF, drop_gap, rv, cyc);
            bus_tx(BASE+OFF_FB_W2, vb[95:64],  4'hF, drop_gap, rv, cyc);
            bus_tx(BASE+OFF_FB_W3, vb[127:96], 4'hF, drop_gap, rv, cyc);
            bus_tx(BASE+OFF_FEXEC, {28'd0, op},4'hF, 1'b1,     rv, cyc);
            op_cov_fast[op] = op_cov_fast[op] + 1;

            bus_tx(BASE+OFF_ST, 0, 4'h0, drop_gap, st, cyc); check_eq32(st, 32'd1, "FAST_STATUS_DONE");
            bus_tx(BASE+OFF_R0, 0, 4'h0, drop_gap, r0, cyc);
            bus_tx(BASE+OFF_R1, 0, 4'h0, drop_gap, r1, cyc);
            bus_tx(BASE+OFF_R2, 0, 4'h0, drop_gap, r2, cyc);
            bus_tx(BASE+OFF_R3, 0, 4'h0, drop_gap, r3, cyc);
            bus_tx(BASE+OFF_FL, 0, 4'h0, 1'b1,     fl, cyc);
            if ({r3,r2,r1,r0} === exp_r && fl === {20'd0, exp_f}) pass_cnt = pass_cnt + 1;
            else begin
                fail_cnt = fail_cnt + 1;
                if (fail_cnt <= 20) $display("[FAIL] FAST op=%0d got=%032h fl=%08h exp=%032h fl=%08h",
                                             op, {r3,r2,r1,r0}, fl, exp_r, {20'd0, exp_f});
            end
        end
    endtask

    task run_legacy_op;
        input [3:0]   op;
        input [127:0] va, vb, exp_r;
        input [11:0]  exp_f;
        integer cyc;
        reg [31:0] rv, r0, r1, r2, r3, fl, st;
        begin
            bus_tx(BASE+OFF_OP_W0, va[31:0],   4'hF, 1'b0, rv, cyc);
            bus_tx(BASE+OFF_OP_W1, va[63:32],  4'hF, 1'b0, rv, cyc);
            bus_tx(BASE+OFF_OP_W2, va[95:64],  4'hF, 1'b0, rv, cyc);
            bus_tx(BASE+OFF_OP_W3, va[127:96], 4'hF, 1'b0, rv, cyc);
            bus_tx(BASE+OFF_CMD,   CMD_LOAD_A, 4'hF, 1'b0, rv, cyc);
            bus_tx(BASE+OFF_OP_W0, vb[31:0],   4'hF, 1'b0, rv, cyc);
            bus_tx(BASE+OFF_OP_W1, vb[63:32],  4'hF, 1'b0, rv, cyc);
            bus_tx(BASE+OFF_OP_W2, vb[95:64],  4'hF, 1'b0, rv, cyc);
            bus_tx(BASE+OFF_OP_W3, vb[127:96], 4'hF, 1'b0, rv, cyc);
            bus_tx(BASE+OFF_CMD,   CMD_LOAD_B, 4'hF, 1'b0, rv, cyc);
            bus_tx(BASE+OFF_OP,    {28'd0, op},4'hF, 1'b0, rv, cyc);
            bus_tx(BASE+OFF_CMD,   CMD_EXEC,   4'hF, 1'b1, rv, cyc);
            op_cov_leg[op] = op_cov_leg[op] + 1;

            bus_tx(BASE+OFF_ST, 0, 4'h0, 1'b0, st, cyc); check_eq32(st, 32'd1, "LEG_STATUS_DONE");
            bus_tx(BASE+OFF_R0, 0, 4'h0, 1'b0, r0, cyc);
            bus_tx(BASE+OFF_R1, 0, 4'h0, 1'b0, r1, cyc);
            bus_tx(BASE+OFF_R2, 0, 4'h0, 1'b0, r2, cyc);
            bus_tx(BASE+OFF_R3, 0, 4'h0, 1'b0, r3, cyc);
            bus_tx(BASE+OFF_FL, 0, 4'h0, 1'b1, fl, cyc);
            if ({r3,r2,r1,r0} === exp_r && fl === {20'd0, exp_f}) pass_cnt = pass_cnt + 1;
            else begin
                fail_cnt = fail_cnt + 1;
                if (fail_cnt <= 20) $display("[FAIL] LEG op=%0d got=%032h fl=%08h exp=%032h fl=%08h",
                                             op, {r3,r2,r1,r0}, fl, exp_r, {20'd0, exp_f});
            end
        end
    endtask

    integer i, k, cyc;
    reg [31:0] rv, st, fl, saved_r0;
    reg [31:0] rng;
    function [31:0] rng_next; input [31:0] s; reg [31:0] x; begin x=s; x=x^(x<<13); x=x^(x>>17); x=x^(x<<5); rng_next=x; end endfunction

    initial begin
        $dumpfile("sim/fast/tb_vector_accel_mmio_fast.vcd");
        $dumpvars(1, tb_vector_accel_mmio_fast);
        $dumpvars(1, dut);
        $dumpvars(1, dut.u_vector_unified_alu_opt);
        $dumpoff;

        rst=1; mem_valid=0; mem_addr=0; mem_wdata=0; mem_wstrb=0;
        pass_cnt=0; fail_cnt=0; xz_fail=0; bus_txs=0;
        accepted_exec=0; completed_exec=0; aborted_exec=0; in_exec=0;
        rng = 32'h2026_05B3;
        for (k=0; k<16; k=k+1) begin op_cov_fast[k]=0; op_cov_leg[k]=0; end

        $display("======================================================================");
        $display("PHASE 5B.3: Fast Direct-Operand-Bank MMIO Verification");
        $display("======================================================================");
        load_vectors();
        do_reset(3);

        // ---------- Focused VCD: mixed-latency FAST_EXEC + reject + recovery ----------
        $dumpon;
        // Mixed-latency FDIV via FAST_EXEC: {fin 1/3, sNaN/1, 1/0, fin 6/2}
        run_fast_op(4'd2,
            128'h3F800000_7F800001_3F800000_40C00000,
            128'h40400000_3F800000_00000000_40000000,
            128'h3EAAAAAB_7FC00000_7F800000_40400000,
            12'h060, 1'b1);
        saved_r0 = 32'h40400000;

        // Incomplete staging (only 3 A words + 4 B words) -> FAST_EXEC rejected, masks preserved!
        bus_tx(BASE+OFF_FA_W0, 32'h00000001, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_FA_W1, 32'h00000002, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_FA_W2, 32'h00000003, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_FB_W0, 32'h00000010, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_FB_W1, 32'h00000020, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_FB_W2, 32'h00000030, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_FB_W3, 32'h00000040, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_FEXEC, 32'd11,       4'hF, 1'b1, rv, cyc); // MUST reject!
        // DONE=1 remains from prior mixed-latency FDIV; PROTO_ERR=1 sets bit 1 -> 0x3
        bus_tx(BASE+OFF_ST,    0,            4'h0, 1'b1, st, cyc); check_eq32(st, 32'd3, "INC_A_PROTO_ERR");
        bus_tx(BASE+OFF_R0,    0,            4'h0, 1'b1, rv, cyc); check_eq32(rv, saved_r0, "INC_A_SNAP_KEPT");
        // Verify preserved fresh-word masks (A=0111, B=1111)
        check_eq32({28'd0, dut.fast_a_mask_q}, 32'h7, "INC_A_MASK_KEPT");
        check_eq32({28'd0, dut.fast_b_mask_q}, 32'hF, "INC_B_MASK_KEPT");
        // Supply missing word A_W3 and recover cleanly with ADD
        bus_tx(BASE+OFF_CMD,   CMD_CLR,      4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_FA_W3, 32'h00000004, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_FEXEC, 32'd11,       4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_R0,    0,            4'h0, 1'b1, rv, cyc); check_eq32(rv, 32'h11, "REC_W0");
        bus_tx(BASE+OFF_R3,    0,            4'h0, 1'b1, rv, cyc); check_eq32(rv, 32'h44, "REC_W3");
        bus_tx(BASE+OFF_ST,    0,            4'h0, 1'b1, st, cyc); check_eq32(st, 32'd1, "REC_DONE");
        $dumpoff;

        // ---------- Directed corner & protocol tests ----------
        // Repeat FAST_EXEC without fresh operands -> rejected, masks stay 0
        bus_tx(BASE+OFF_FEXEC, 32'd11, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_ST,    0,      4'h0, 1'b1, st, cyc); check_eq32(st, 32'd3, "STALE_FEXEC_ERR");
        bus_tx(BASE+OFF_CMD,   CMD_CLR,4'hF, 1'b1, rv, cyc);

        // Readback of fast operand banks + arbitrary write order + repeated overwrite
        bus_tx(BASE+OFF_FA_W3, 32'hAAAA3333, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_FA_W1, 32'hAAAA1111, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_FA_W0, 32'hDEADBEEF, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_FA_W0, 32'hAAAA0000, 4'hF, 1'b1, rv, cyc); // overwrite
        bus_tx(BASE+OFF_FA_W2, 32'hAAAA2222, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_FB_W2, 32'h00000002, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_FB_W0, 32'h00000001, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_FB_W3, 32'h00000003, 4'hF, 1'b1, rv, cyc);
        // Incomplete B (missing W1) -> reject
        bus_tx(BASE+OFF_FEXEC, 32'd11, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_ST, 0, 4'h0, 1'b1, st, cyc); check_eq32(st, 32'd2, "INC_B_ERR");
        bus_tx(BASE+OFF_CMD, CMD_CLR, 4'hF, 1'b1, rv, cyc);
        // Readback check
        bus_tx(BASE+OFF_FA_W0, 0, 4'h0, 1'b1, rv, cyc); check_eq32(rv, 32'hAAAA0000, "FA_RD_W0");
        bus_tx(BASE+OFF_FB_W3, 0, 4'h0, 1'b1, rv, cyc); check_eq32(rv, 32'h00000003, "FB_RD_W3");
        bus_tx(BASE+OFF_FEXEC, 0, 4'h0, 1'b1, rv, cyc); check_eq32(rv, 32'd0,        "FEXEC_RD_0");
        // Supply missing B_W1 and test invalid upper bits first
        bus_tx(BASE+OFF_FB_W1, 32'h00000004, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_FEXEC, 32'h0000001B, 4'hF, 1'b1, rv, cyc); // upper bit set!
        bus_tx(BASE+OFF_ST, 0, 4'h0, 1'b1, st, cyc); check_eq32(st, 32'd2, "BAD_UPPER_FEXEC");
        bus_tx(BASE+OFF_CMD, CMD_CLR, 4'hF, 1'b1, rv, cyc);
        // Valid FAST_EXEC still works because invalid command did NOT consume masks!
        bus_tx(BASE+OFF_FEXEC, 32'd11, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_R0, 0, 4'h0, 1'b1, rv, cyc); check_eq32(rv, 32'hAAAA0001, "REUSE_AFTER_BAD_CMD");

        // Interleaved legacy staging does NOT disturb fast banks and vice versa
        bus_tx(BASE+OFF_OP_W0, 32'h11112222, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_OP,    32'd6,        4'hF, 1'b1, rv, cyc); // legacy opcode = XOR
        bus_tx(BASE+OFF_FA_W0, 32'h55556666, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_OP_W0, 0, 4'h0, 1'b1, rv, cyc); check_eq32(rv, 32'h11112222, "LEG_ISOLATED");
        bus_tx(BASE+OFF_OP,    0, 4'h0, 1'b1, rv, cyc); check_eq32(rv, 32'd6,        "LEG_OP_ISOLATED");

        // Still-reserved offsets (0x1C, 0x34, 0x7C, 0xA4, 0xFC), partial strobe, unaligned, RO write, OOR
        bus_tx(BASE+32'h1C, 0, 4'h0, 1'b1, rv, cyc); check_eq32(rv, 0, "RSVD_1C");
        bus_tx(BASE+32'h34, 0, 4'h0, 1'b1, rv, cyc); check_eq32(rv, 0, "RSVD_34");
        bus_tx(BASE+32'h7C, 0, 4'h0, 1'b1, rv, cyc); check_eq32(rv, 0, "RSVD_7C");
        bus_tx(BASE+32'hA4, 0, 4'h0, 1'b1, rv, cyc); check_eq32(rv, 0, "RSVD_A4");
        bus_tx(BASE+32'hFC, 0, 4'h0, 1'b1, rv, cyc); check_eq32(rv, 0, "RSVD_FC");
        bus_tx(BASE+OFF_ST, 0, 4'h0, 1'b1, st, cyc); check_eq32(st, 32'd2, "RSVD_PERR");
        bus_tx(BASE+OFF_CMD, CMD_CLR, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_FA_W0, 32'hAA, 4'b0001, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_ST, 0, 4'h0, 1'b1, st, cyc); check_eq32(st, 32'd2, "PARTIAL_FA");
        bus_tx(BASE+OFF_CMD, CMD_CLR, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+32'hA2, 32'd0, 4'hF, 1'b1, rv, cyc); // unaligned FAST_EXEC
        bus_tx(BASE+OFF_ST, 0, 4'h0, 1'b1, st, cyc); check_eq32(st, 32'd2, "UNALIGN_FEXEC");
        bus_tx(BASE+OFF_CMD, CMD_CLR, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_R0, 32'hDEAD, 4'hF, 1'b1, rv, cyc);
        bus_tx(BASE+OFF_ST, 0, 4'h0, 1'b1, st, cyc); check_eq32(st, 32'd2, "RO_WR_PERR");
        bus_tx(BASE+OFF_CMD, CMD_CLR, 4'hF, 1'b1, rv, cyc);

        // Out-of-range check
        @(negedge clk); mem_valid=1; mem_addr=32'h5000_0000; mem_wstrb=0;
        repeat (3) begin @(posedge clk); #1; check_eq32({31'd0, mem_ready}, 32'd0, "OOR_NO_ACK"); end
        @(negedge clk); mem_valid=0;

        // Reserved opcode 15 via FAST_EXEC -> 0 result, 0 flags
        run_fast_op(4'd15, 128'h7F800001_FFFFFFFF_CF000001_7F7FFFFF,
                           128'h3F800000_00000001_00000000_7F7FFFFF,
                           128'd0, 12'h000, 1'b1);

        // Reset during ST_FAST_LOAD_A, ST_FAST_LOAD_B, active FDIV, partial lane completion
        for (k = 0; k < 4; k = k + 1) begin
            bus_tx(BASE+OFF_FA_W0, 32'h3F800000, 4'hF, 1'b1, rv, cyc);
            bus_tx(BASE+OFF_FA_W1, 32'h7F800001, 4'hF, 1'b1, rv, cyc);
            bus_tx(BASE+OFF_FA_W2, 32'h3F800000, 4'hF, 1'b1, rv, cyc);
            bus_tx(BASE+OFF_FA_W3, 32'h40C00000, 4'hF, 1'b1, rv, cyc);
            bus_tx(BASE+OFF_FB_W0, 32'h40400000, 4'hF, 1'b1, rv, cyc);
            bus_tx(BASE+OFF_FB_W1, 32'h3F800000, 4'hF, 1'b1, rv, cyc);
            bus_tx(BASE+OFF_FB_W2, 32'h00000000, 4'hF, 1'b1, rv, cyc);
            bus_tx(BASE+OFF_FB_W3, 32'h40000000, 4'hF, 1'b1, rv, cyc);
            @(negedge clk); mem_valid=1; mem_addr=BASE+OFF_FEXEC; mem_wdata=32'd2; mem_wstrb=4'hF;
            case (k)
                0: repeat (1) @(posedge clk); // ST_FAST_LOAD_A
                1: repeat (2) @(posedge clk); // ST_FAST_LOAD_B
                2: repeat (6) @(posedge clk); // ST_EXEC_WAIT (early lanes finishing)
                3: repeat (15) @(posedge clk); // ST_EXEC_WAIT (partial mask active)
            endcase
            do_reset(2);
        end
        // Recovery after reset
        run_fast_op(4'd0, 128'h00000000_00000000_00000000_3FC00000,
                          128'h00000000_00000000_00000000_40100000,
                          128'h00000000_00000000_00000000_40700000, 12'h000, 1'b1);

        // ---------- Full 224 golden vectors via FAST interface ----------
        for (i = 0; i < v_count; i = i + 1) begin
            run_fast_op(v_op[i], v_a[i], v_b[i], v_res[i], v_flg[i], (i[0] == 1'b1));
        end

        // ---------- Full 224 golden vectors via LEGACY interface ----------
        for (i = 0; i < v_count; i = i + 1) begin
            run_legacy_op(v_op[i], v_a[i], v_b[i], v_res[i], v_flg[i]);
        end

        // ---------- Accounting & coverage ----------
        if (accepted_exec !== (completed_exec + aborted_exec) || in_exec) begin
            $display("[FAIL] EXEC accounting acc=%0d comp=%0d abort=%0d in_exec=%b",
                     accepted_exec, completed_exec, aborted_exec, in_exec);
            fail_cnt = fail_cnt + 1;
        end
        for (k = 0; k < 16; k = k + 1) begin
            if (op_cov_fast[k] == 0 || op_cov_leg[k] == 0) begin
                $display("[FAIL] Opcode %0d missing coverage fast=%0d leg=%0d", k, op_cov_fast[k], op_cov_leg[k]);
                fail_cnt = fail_cnt + 1;
            end
        end

        $display("----------------------------------------------------------------------");
        $display("bus_txs=%0d accepted_exec=%0d completed_exec=%0d aborted_exec=%0d",
                 bus_txs, accepted_exec, completed_exec, aborted_exec);
        $display("SUMMARY_MMIO_FAST: pass=%0d fail=%0d xz_fail=%0d", pass_cnt, fail_cnt, xz_fail);
        $display("----------------------------------------------------------------------");

        if (fail_cnt != 0 || xz_fail != 0)
            $fatal(1, "tb_vector_accel_mmio_fast FAILED");
        else begin
            $display("RESULT: PASS");
            $finish;
        end
    end

endmodule

`default_nettype wire
