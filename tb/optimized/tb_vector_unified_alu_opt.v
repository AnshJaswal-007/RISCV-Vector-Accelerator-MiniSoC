`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Testbench: tb_vector_unified_alu_opt
// Project: Optimized 4-Lane Vector Accelerator Verification (Phase 5B.2)
//
// Verifies rtl/optimized/vector_unified_alu_opt.v across:
//   - All 16 opcodes with distinct 4-lane operands and independent flags
//   - Mixed-latency FDIV (special + finite finishing at different cycles)
//   - All-finite FDIV, all-special FDIV, NaN/Inf/signed-zero/subnormal
//   - FDIV -> ADD, ADD -> FDIV, repeated FDIV, reserved op 15, stale flags
//   - External operand/opcode mutation while busy, exec_valid held busy
//   - Output response backpressure stability
//   - Reset during active FDIV, reset AFTER partial lane completion
//     (done_mask_q != 0 && != 4'b1111), reset during pending resp, recovery
//   - Reused golden arithmetic expectations from tb/vector_unified_alu_vectors.hex
//     (652 validated records) + deterministic randomized stress
//   - Focused VCD capturing mixed-lane FDIV, early capture, atomic publish,
//     non-FDIV<->FDIV transitions, and reset recovery.
// ============================================================================

module tb_vector_unified_alu_opt;

    localparam integer EXP_VEC_COUNT = 652;
    localparam integer TIMEOUT_CY    = 100;

    reg clk;
    initial clk = 1'b0;
    always #5 clk = ~clk;

    reg          rst;
    reg          iCE;
    reg          i_operand_sel;
    reg  [127:0] operand;
    reg  [3:0]   Operation;
    reg          exec_valid;
    wire         exec_ready;
    wire         resp_valid;
    reg          resp_ready;
    wire [127:0] ALU_Output;
    wire [3:0]   Exception;
    wire [3:0]   Overflow;
    wire [3:0]   Underflow;

    vector_unified_alu_opt dut (
        .clk           (clk),
        .rst           (rst),
        .iCE           (iCE),
        .i_operand_sel (i_operand_sel),
        .operand       (operand),
        .Operation     (Operation),
        .exec_valid    (exec_valid),
        .exec_ready    (exec_ready),
        .resp_valid    (resp_valid),
        .resp_ready    (resp_ready),
        .ALU_Output    (ALU_Output),
        .Exception     (Exception),
        .Overflow      (Overflow),
        .Underflow     (Underflow)
    );

    // Golden vector storage from Phase 3F.2 file (652 records)
    reg [3:0]   v_op  [0:EXP_VEC_COUNT-1];
    reg [127:0] v_a   [0:EXP_VEC_COUNT-1];
    reg [127:0] v_b   [0:EXP_VEC_COUNT-1];
    reg [127:0] v_out [0:EXP_VEC_COUNT-1];
    reg [3:0]   v_exc [0:EXP_VEC_COUNT-1];
    reg [3:0]   v_ovf [0:EXP_VEC_COUNT-1];
    reg [3:0]   v_unf [0:EXP_VEC_COUNT-1];
    integer     v_count;

    integer accepted_cnt, completed_cnt, aborted_cnt;
    integer arith_pass, arith_fail, proto_pass, proto_fail, xz_fail;
    integer op_cov [0:15];
    integer global_cycle, in_flight;
    integer min_nf_lat, max_nf_lat, min_sf_lat, max_sf_lat, min_ff_lat, max_ff_lat;
    reg [2:0] states_seen;
    reg       partial_mask_seen;

    always @(posedge clk) begin
        global_cycle <= global_cycle + 1;
        if (!rst) begin
            states_seen[dut.state_q] <= 1'b1;
            if (dut.done_mask_q != 4'b0000 && dut.done_mask_q != 4'b1111)
                partial_mask_seen <= 1'b1;
            if ((exec_ready === 1'bx) || (resp_valid === 1'bx) ||
                (^ALU_Output === 1'bx) || (^Exception === 1'bx) ||
                (^Overflow === 1'bx)   || (^Underflow === 1'bx) ||
                (^dut.done_mask_q === 1'bx) || (^dut.state_q === 1'bx)) begin
                $display("[FAIL][XZ] cycle=%0d er=%b rv=%b dm=%b st=%b",
                         global_cycle, exec_ready, resp_valid, dut.done_mask_q, dut.state_q);
                xz_fail <= xz_fail + 1;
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
        input [127:0] fname;
        integer idx_c, len_c;
        reg [7:0] ch;
        begin
            len_c = 0;
            for (idx_c = 39; idx_c >= 0; idx_c = idx_c - 1) begin
                ch = tok[idx_c*8 +: 8];
                if (ch != 8'd0) begin
                    len_c = len_c + 1;
                    if (!is_hex_char(ch)) begin
                        $display("[FAIL][VEC] Bad hex '%c' in %0s line %0d", ch, fname, line_no);
                        $fatal(1, "Invalid hex character");
                    end
                end
            end
            if (len_c != exact_len) begin
                $display("[FAIL][VEC] Bad length %0d (exp %0d) in %0s line %0d", len_c, exact_len, fname, line_no);
                $fatal(1, "Invalid token length");
            end
        end
    endtask

    // Line-oriented strict loader for tb/vector_unified_alu_vectors.hex
    task load_vec_hex;
        integer fd, len, ntok, line_no, ok_s;
        reg [2047:0] line;
        reg [319:0] t0,t1,t2,t3,t4,t5,t6,t7,t8,t9,t10,t11,t12,extra;
        reg [3:0] d_cat, d_rst, d_ce, d_sel, d_op, d_nc, d_ex, d_ov, d_un;
        reg [127:0] d_opd, d_a, d_b, d_out;
        begin
            v_count = 0; line_no = 0;
            fd = $fopen("tb/vector_unified_alu_vectors.hex", "r");
            if (fd == 0) $fatal(1, "Missing tb/vector_unified_alu_vectors.hex");
            while (!$feof(fd)) begin
                line = 2048'd0;
                len = $fgets(line, fd);
                if (len > 0) begin
                    line_no = line_no + 1;
                    t0=0;t1=0;t2=0;t3=0;t4=0;t5=0;t6=0;t7=0;t8=0;t9=0;t10=0;t11=0;t12=0;extra=0;
                    ntok = $sscanf(line, "%s %s %s %s %s %s %s %s %s %s %s %s %s %s",
                                   t0,t1,t2,t3,t4,t5,t6,t7,t8,t9,t10,t11,t12,extra);
                    if (ntok == -1 || ntok == 0) begin
                    end else if (ntok != 13) begin
                        $fclose(fd); $fatal(1, "Malformed line %0d (tokens=%0d)", line_no, ntok);
                    end else if (v_count >= EXP_VEC_COUNT) begin
                        $fclose(fd); $fatal(1, "Vector overflow");
                    end else begin
                        validate_hex_token(t4,  1,  line_no, "op");
                        validate_hex_token(t7,  32, line_no, "a");
                        validate_hex_token(t8,  32, line_no, "b");
                        validate_hex_token(t9,  32, line_no, "out");
                        validate_hex_token(t10, 1,  line_no, "exc");
                        validate_hex_token(t11, 1,  line_no, "ovf");
                        validate_hex_token(t12, 1,  line_no, "unf");
                        ok_s = $sscanf(line, "%x %x %x %x %x %x %x %x %x %x %x %x %x",
                                       d_cat,d_rst,d_ce,d_sel,d_op,d_nc,d_opd,d_a,d_b,d_out,d_ex,d_ov,d_un);
                        if (ok_s != 13) begin $fclose(fd); $fatal(1, "Parse fail line %0d", line_no); end
                        v_op[v_count]  = d_op;
                        v_a[v_count]   = d_a;
                        v_b[v_count]   = d_b;
                        v_out[v_count] = d_out;
                        v_exc[v_count] = d_ex;
                        v_ovf[v_count] = d_ov;
                        v_unf[v_count] = d_un;
                        v_count = v_count + 1;
                    end
                end
            end
            $fclose(fd);
            if (v_count != EXP_VEC_COUNT) $fatal(1, "Expected %0d records, got %0d", EXP_VEC_COUNT, v_count);
            $display("[INFO] Validated and loaded %0d golden vector records", v_count);
        end
    endtask

    function is_special_lane;
        input [31:0] a;
        input [31:0] b;
        begin
            is_special_lane = ((a[30:23] == 8'd0)  && (a[22:0] == 23'd0)) ||
                              ((b[30:23] == 8'd0)  && (b[22:0] == 23'd0)) ||
                              ((a[30:23] == 8'hFF) && (a[22:0] == 23'd0)) ||
                              ((b[30:23] == 8'hFF) && (b[22:0] == 23'd0)) ||
                              ((a[30:23] == 8'hFF) && (a[22:0] != 23'd0)) ||
                              ((b[30:23] == 8'hFF) && (b[22:0] != 23'd0));
        end
    endfunction

    task do_reset_check;
        input integer hold;
        begin
            if (in_flight) begin aborted_cnt = aborted_cnt + 1; in_flight = 0; end
            @(negedge clk);
            rst=1; iCE=0; exec_valid=0; resp_ready=0; operand=128'hDEAD_BEEF_CAFE_BABE_1111_2222_3333_4444; Operation=4'd2;
            repeat (hold) @(posedge clk);
            #1;
            if (exec_ready !== 1'b1 || resp_valid !== 1'b0 || ALU_Output !== 128'd0 ||
                Exception !== 4'd0 || Overflow !== 4'd0 || Underflow !== 4'd0 ||
                dut.done_mask_q !== 4'b0000 || dut.a_operand_Q !== 128'd0 || dut.b_operand_Q !== 128'd0) begin
                $display("[FAIL][PROTO] Bad reset state");
                proto_fail = proto_fail + 1;
            end else proto_pass = proto_pass + 1;
            @(negedge clk); rst = 0;
        end
    endtask

    task load_operands;
        input [127:0] va;
        input [127:0] vb;
        begin
            @(negedge clk); iCE=1; i_operand_sel=1; operand=va; exec_valid=0;
            @(posedge clk);
            @(negedge clk); iCE=1; i_operand_sel=0; operand=vb;
            @(posedge clk);
            @(negedge clk); iCE=0; operand=128'd0;
        end
    endtask

    task exec_and_check;
        input [3:0]   op;
        input [127:0] va, vb, exp_out;
        input [3:0]   exp_e, exp_o, exp_u;
        input         mutate_busy, hold_exec;
        input integer bp_cycles, tag;
        integer acc_c, wait_c, lat, bp;
        reg all_spec;
        reg [127:0] hout; reg [3:0] he, ho, hu;
        begin
            all_spec = is_special_lane(va[31:0], vb[31:0]) &&
                       is_special_lane(va[63:32], vb[63:32]) &&
                       is_special_lane(va[95:64], vb[95:64]) &&
                       is_special_lane(va[127:96], vb[127:96]);

            load_operands(va, vb);
            @(negedge clk);
            Operation = op; exec_valid = 1'b1; resp_ready = (bp_cycles == 0) ? 1'b1 : 1'b0;
            @(posedge clk);
            acc_c = global_cycle; accepted_cnt = accepted_cnt + 1; in_flight = 1;
            op_cov[op] = op_cov[op] + 1;

            @(negedge clk);
            exec_valid = hold_exec ? 1'b1 : 1'b0;
            if (mutate_busy) begin
                // Deliberate poison mutation while busy: must NOT corrupt active op
                iCE = 1'b1; i_operand_sel = 1'b1; operand = 128'hFFFF_FFFF_0000_0000_AAAA_AAAA_5555_5555;
                Operation = ~op;
            end

            wait_c = 0;
            while (resp_valid !== 1'b1 && wait_c < TIMEOUT_CY) begin
                if (exec_ready !== 1'b0) begin
                    $display("[FAIL][PROTO] exec_ready high while busy tag=%0d", tag);
                    proto_fail = proto_fail + 1;
                end
                @(posedge clk); #1; wait_c = wait_c + 1;
            end
            if (resp_valid !== 1'b1) begin
                $display("[FAIL][PROTO] Timeout tag=%0d op=%0d", tag, op);
                proto_fail = proto_fail + 1; iCE=0; exec_valid=0; in_flight=0; disable exec_and_check;
            end

            lat = global_cycle - acc_c;
            if (op != 4'd2) begin
                if (lat < min_nf_lat) min_nf_lat = lat;
                if (lat > max_nf_lat) max_nf_lat = lat;
            end else if (all_spec) begin
                if (lat < min_sf_lat) min_sf_lat = lat;
                if (lat > max_sf_lat) max_sf_lat = lat;
            end else begin
                if (lat < min_ff_lat) min_ff_lat = lat;
                if (lat > max_ff_lat) max_ff_lat = lat;
            end

            hout = ALU_Output; he = Exception; ho = Overflow; hu = Underflow;
            for (bp = 0; bp < bp_cycles; bp = bp + 1) begin
                @(negedge clk); resp_ready = 1'b0;
                @(posedge clk); #1;
                if (resp_valid !== 1'b1 || ALU_Output !== hout || Exception !== he || Overflow !== ho || Underflow !== hu) begin
                    $display("[FAIL][PROTO] Vector backpressure instability tag=%0d", tag);
                    proto_fail = proto_fail + 1;
                end else proto_pass = proto_pass + 1;
            end

            @(negedge clk); iCE = 1'b0; exec_valid = 1'b0; resp_ready = 1'b1;
            @(posedge clk); #1;
            if (resp_valid !== 1'b0 || exec_ready !== 1'b1) begin
                $display("[FAIL][PROTO] Did not return to IDLE tag=%0d", tag);
                proto_fail = proto_fail + 1;
            end else proto_pass = proto_pass + 1;

            completed_cnt = completed_cnt + 1; in_flight = 0;
            if (hout === exp_out && he === exp_e && ho === exp_o && hu === exp_u) begin
                arith_pass = arith_pass + 1;
            end else begin
                arith_fail = arith_fail + 1;
                if (arith_fail <= 15) begin
                    $display("[FAIL][ARITH] tag=%0d op=%0d", tag, op);
                    $display("  exp=%032h e=%b o=%b u=%b", exp_out, exp_e, exp_o, exp_u);
                    $display("  act=%032h e=%b o=%b u=%b", hout, he, ho, hu);
                end
            end
        end
    endtask

    integer i, k;
    initial begin
        $dumpfile("sim/optimized/tb_vector_unified_alu_opt.vcd");
        $dumpvars(1, tb_vector_unified_alu_opt);
        $dumpvars(1, dut);
        $dumpoff;

        rst=1; iCE=0; i_operand_sel=0; operand=0; Operation=0; exec_valid=0; resp_ready=0;
        global_cycle=0; in_flight=0; states_seen=0; partial_mask_seen=0;
        accepted_cnt=0; completed_cnt=0; aborted_cnt=0;
        arith_pass=0; arith_fail=0; proto_pass=0; proto_fail=0; xz_fail=0;
        min_nf_lat=999; max_nf_lat=0; min_sf_lat=999; max_sf_lat=0; min_ff_lat=999; max_ff_lat=0;
        for (k=0; k<16; k=k+1) op_cov[k]=0;

        $display("======================================================================");
        $display("PHASE 5B.2: Optimized 4-Lane Vector Accelerator Verification");
        $display("======================================================================");
        load_vec_hex();

        // ---------------- Focused VCD capture ----------------
        $dumpon;
        do_reset_check(4);

        // A. Mixed-latency FDIV: {fin 1/3, sNaN/1, 1/0, fin 6/2}
        //    Lanes 1 & 2 finish early (cycle 3), Lanes 0 & 3 finish at cycle 31!
        exec_and_check(4'd2,
            128'h3F800000_7F800001_3F800000_40C00000,
            128'h40400000_3F800000_00000000_40000000,
            128'h3EAAAAAB_7FC00000_7F800000_40400000,
            4'b0110, 4'b0000, 4'b0000, 1'b1, 1'b1, 3, -1);

        // B. Immediate transition FDIV -> INT ADD (stale flags must clear!)
        exec_and_check(4'd11,
            128'h80000000_12345678_0000000A_FFFFFFFF,
            128'h00000001_0000000F_00000019_00000001,
            128'h80000001_12345687_00000023_00000000,
            4'b0000, 4'b0001, 4'b0000, 1'b0, 1'b0, 0, -2);

        // C. Transition ADD -> all-finite FDIV, abort AFTER partial lane completion
        load_operands(
            128'h3F800000_7F800001_3F800000_40C00000,
            128'h40400000_3F800000_00000000_40000000);
        @(negedge clk); Operation=4'd2; exec_valid=1'b1; resp_ready=1'b0;
        @(posedge clk); accepted_cnt=accepted_cnt+1; in_flight=1;
        @(negedge clk); exec_valid=1'b0;
        // Wait 8 cycles: lanes 1 & 2 have ALREADY completed (done_mask_q == 4'b0110)!
        repeat (8) @(posedge clk); #1;
        if (dut.done_mask_q !== 4'b0110) begin
            $display("[FAIL][PROTO] Expected partial done_mask_q=0110 before reset, got %b", dut.done_mask_q);
            proto_fail = proto_fail + 1;
        end else proto_pass = proto_pass + 1;
        do_reset_check(3);

        // D. Post-reset recovery (all-special FDIV)
        exec_and_check(4'd2,
            128'h00000000_7F800000_BF800000_7F800001,
            128'h00000000_FF800000_00000000_3F800000,
            128'h7FC00000_7FC00000_FF800000_7FC00000,
            4'b1111, 4'b0000, 4'b0000, 1'b0, 1'b0, 0, -3);
        $dumpoff;

        // ---------------- Additional directed scenarios ----------------
        // All-finite FDIV with overflow, underflow, exact, recurring
        exec_and_check(4'd2,
            128'h00000001_7F000000_C0C00000_3F800000,
            128'h40000000_3F000000_40000000_40400000,
            128'h00000000_7F800000_C0400000_3EAAAAAB,
            4'b0000, 4'b0100, 4'b1000, 1'b0, 1'b0, 2, -4);

        // Repeated FDIV
        exec_and_check(4'd2,
            128'h40C00000_C0C00000_3F800000_40A00000,
            128'h40000000_40000000_40000000_40000000,
            128'h40400000_C0400000_3F000000_40200000,
            4'b0000, 4'b0000, 4'b0000, 1'b0, 1'b0, 0, -5);

        // Reserved opcode 15 after flags asserted -> all zeros
        exec_and_check(4'd15,
            128'h7F800001_7F7FFFFF_FFFFFFFF_00000001,
            128'h3F800000_7F7FFFFF_00000001_3F000000,
            128'd0, 4'b0000, 4'b0000, 4'b0000, 1'b0, 1'b0, 0, -6);

        // Reset during pending vector response + recovery
        load_operands(128'h00000001_00000002_00000003_00000004, 128'h00000005_00000006_00000007_00000008);
        @(negedge clk); Operation=4'd11; exec_valid=1'b1; resp_ready=1'b0;
        @(posedge clk); accepted_cnt=accepted_cnt+1; in_flight=1;
        @(negedge clk); exec_valid=1'b0;
        repeat (3) @(posedge clk); #1;
        if (resp_valid !== 1'b1) begin $display("[FAIL][PROTO] Expected resp_valid=1"); proto_fail=proto_fail+1; end
        do_reset_check(2);

        // Full 652 Phase 3F.2 golden vector sweep (all 16 opcodes + randomized)
        for (i=0; i<v_count; i=i+1) begin
            exec_and_check(v_op[i], v_a[i], v_b[i], v_out[i], v_exc[i], v_ovf[i], v_unf[i],
                           ((i % 25) == 0), ((i % 33) == 0), ((i % 41) == 0) ? 2 : 0, i);
        end

        if (accepted_cnt !== (completed_cnt + aborted_cnt)) begin
            $display("[FAIL][PROTO] Accounting mismatch acc=%0d comp=%0d abort=%0d",
                     accepted_cnt, completed_cnt, aborted_cnt);
            proto_fail = proto_fail + 1;
        end
        if (states_seen !== 3'b111 || !partial_mask_seen) begin
            $display("[FAIL][PROTO] states_seen=%03b partial_mask_seen=%b", states_seen, partial_mask_seen);
            proto_fail = proto_fail + 1;
        end
        for (k=0; k<16; k=k+1) begin
            if (op_cov[k] == 0) begin
                $display("[FAIL][COV] Opcode %0d not covered", k);
                proto_fail = proto_fail + 1;
            end
        end

        $display("----------------------------------------------------------------------");
        $display("accepted=%0d completed=%0d aborted=%0d partial_mask_seen=%b states=%03b",
                 accepted_cnt, completed_cnt, aborted_cnt, partial_mask_seen, states_seen);
        $display("latencies (exec->resp_valid): non-FDIV=%0d..%0d spec-FDIV=%0d..%0d fin/mix-FDIV=%0d..%0d",
                 min_nf_lat, max_nf_lat, min_sf_lat, max_sf_lat, min_ff_lat, max_ff_lat);
        $display("SUMMARY_VEC_OPT: arith_pass=%0d arith_fail=%0d proto_pass=%0d proto_fail=%0d xz_fail=%0d",
                 arith_pass, arith_fail, proto_pass, proto_fail, xz_fail);
        $display("----------------------------------------------------------------------");

        if (arith_fail != 0 || proto_fail != 0 || xz_fail != 0)
            $fatal(1, "tb_vector_unified_alu_opt FAILED");
        else begin
            $display("RESULT: PASS");
            $finish;
        end
    end

endmodule

`default_nettype wire
