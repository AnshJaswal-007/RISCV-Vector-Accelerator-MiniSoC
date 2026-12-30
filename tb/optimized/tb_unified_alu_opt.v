`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Testbench: tb_unified_alu_opt
// Project: Optimized Single-Lane Unified ALU Verification (Phase 5B.2)
//
// Verifies rtl/optimized/unified_alu_opt.v against ALL 3,290 independent
// golden vectors in tb/unified_alu_vectors.hex, plus directed protocol,
// backpressure, input-mutation, reset-abort, recovery, latency, and X/Z checks.
// ============================================================================

module tb_unified_alu_opt;

    localparam integer EXP_VEC_COUNT = 3290;
    localparam integer TIMEOUT_CY    = 80;

    reg clk;
    initial clk = 1'b0;
    always #5 clk = ~clk;

    reg         rst;
    reg         req_valid;
    wire        req_ready;
    reg  [31:0] a_operand;
    reg  [31:0] b_operand;
    reg  [3:0]  Operation;
    wire        resp_valid;
    reg         resp_ready;
    wire [31:0] ALU_Output;
    wire        Exception;
    wire        Overflow;
    wire        Underflow;

    unified_alu_opt dut (
        .clk        (clk),
        .rst        (rst),
        .req_valid  (req_valid),
        .req_ready  (req_ready),
        .a_operand  (a_operand),
        .b_operand  (b_operand),
        .Operation  (Operation),
        .resp_valid (resp_valid),
        .resp_ready (resp_ready),
        .ALU_Output (ALU_Output),
        .Exception  (Exception),
        .Overflow   (Overflow),
        .Underflow  (Underflow)
    );

    integer     vec_cat [0:EXP_VEC_COUNT-1];
    reg [3:0]   vec_op  [0:EXP_VEC_COUNT-1];
    reg [31:0]  vec_a   [0:EXP_VEC_COUNT-1];
    reg [31:0]  vec_b   [0:EXP_VEC_COUNT-1];
    reg [31:0]  vec_res [0:EXP_VEC_COUNT-1];
    reg         vec_exc [0:EXP_VEC_COUNT-1];
    reg         vec_ovf [0:EXP_VEC_COUNT-1];
    reg         vec_unf [0:EXP_VEC_COUNT-1];
    integer     vec_count;

    integer accepted_cnt, completed_cnt, aborted_cnt;
    integer arith_pass, arith_fail, proto_pass, proto_fail, xz_fail;
    integer op_pass [0:15];
    integer op_fail [0:15];
    integer global_cycle, in_flight;
    integer min_nfdiv_lat, max_nfdiv_lat;
    integer min_sdiv_lat,  max_sdiv_lat;
    integer min_fdiv_lat,  max_fdiv_lat;
    reg [2:0] states_seen;

    always @(posedge clk) begin
        global_cycle <= global_cycle + 1;
        if (!rst) begin
            states_seen[dut.state_q] <= 1'b1;
            if ((req_ready === 1'bx)  || (req_ready === 1'bz) ||
                (resp_valid === 1'bx) || (resp_valid === 1'bz) ||
                (^ALU_Output === 1'bx) ||
                (Exception === 1'bx)  || (Overflow === 1'bx) || (Underflow === 1'bx) ||
                (^dut.state_q === 1'bx) || (^dut.op_latched_q === 1'bx)) begin
                $display("[FAIL][XZ] cycle=%0d rr=%b rv=%b out=%h e=%b o=%b u=%b st=%b op=%b",
                         global_cycle, req_ready, resp_valid, ALU_Output, Exception, Overflow, Underflow,
                         dut.state_q, dut.op_latched_q);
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
        input [255:0] tok;
        input integer exact_len;
        input integer line_no;
        input [127:0] fname;
        integer idx_c, len_c;
        reg [7:0] ch;
        begin
            len_c = 0;
            for (idx_c = 31; idx_c >= 0; idx_c = idx_c - 1) begin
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

    function is_special_div;
        input [31:0] a;
        input [31:0] b;
        begin
            is_special_div = ((a[30:23] == 8'd0)  && (a[22:0] == 23'd0)) ||
                             ((b[30:23] == 8'd0)  && (b[22:0] == 23'd0)) ||
                             ((a[30:23] == 8'hFF) && (a[22:0] == 23'd0)) ||
                             ((b[30:23] == 8'hFF) && (b[22:0] == 23'd0)) ||
                             ((a[30:23] == 8'hFF) && (a[22:0] != 23'd0)) ||
                             ((b[30:23] == 8'hFF) && (b[22:0] != 23'd0));
        end
    endfunction

    task load_vectors;
        integer fd, len, ntok, line_no, ok_s;
        reg [1023:0] line;
        reg [255:0] tc, to, ta, tb, tr, te, tv, tu, extra;
        integer t_cat;
        reg [3:0] t_op, t_e, t_o, t_u;
        reg [31:0] t_a, t_b, t_r;
        begin
            vec_count = 0; line_no = 0;
            fd = $fopen("tb/unified_alu_vectors.hex", "r");
            if (fd == 0) $fatal(1, "Missing tb/unified_alu_vectors.hex");
            while (!$feof(fd)) begin
                line = 1024'd0;
                len = $fgets(line, fd);
                if (len > 0) begin
                    line_no = line_no + 1;
                    tc=0; to=0; ta=0; tb=0; tr=0; te=0; tv=0; tu=0; extra=0;
                    ntok = $sscanf(line, "%s %s %s %s %s %s %s %s %s", tc, to, ta, tb, tr, te, tv, tu, extra);
                    if (ntok == -1 || ntok == 0) begin
                    end else if (ntok != 8) begin
                        $fclose(fd);
                        $fatal(1, "Malformed line %0d (tokens=%0d)", line_no, ntok);
                    end else if (vec_count >= EXP_VEC_COUNT) begin
                        $fclose(fd);
                        $fatal(1, "Vector overflow (>%0d)", EXP_VEC_COUNT);
                    end else begin
                        validate_hex_token(tc, 1, line_no, "cat");
                        validate_hex_token(to, 1, line_no, "op");
                        validate_hex_token(ta, 8, line_no, "a");
                        validate_hex_token(tb, 8, line_no, "b");
                        validate_hex_token(tr, 8, line_no, "res");
                        validate_hex_token(te, 1, line_no, "exc");
                        validate_hex_token(tv, 1, line_no, "ovf");
                        validate_hex_token(tu, 1, line_no, "unf");
                        ok_s = $sscanf(line, "%x %x %x %x %x %x %x %x", t_cat, t_op, t_a, t_b, t_r, t_e, t_o, t_u);
                        if (ok_s != 8 || t_cat > 2 || t_e > 1 || t_o > 1 || t_u > 1) begin
                            $fclose(fd);
                            $fatal(1, "Invalid field value on line %0d", line_no);
                        end
                        vec_cat[vec_count] = t_cat;
                        vec_op[vec_count]  = t_op;
                        vec_a[vec_count]   = t_a;
                        vec_b[vec_count]   = t_b;
                        vec_res[vec_count] = t_r;
                        vec_exc[vec_count] = t_e[0];
                        vec_ovf[vec_count] = t_o[0];
                        vec_unf[vec_count] = t_u[0];
                        vec_count = vec_count + 1;
                    end
                end
            end
            $fclose(fd);
            if (vec_count != EXP_VEC_COUNT) $fatal(1, "Expected %0d vectors, got %0d", EXP_VEC_COUNT, vec_count);
            $display("[INFO] Validated and loaded %0d golden vectors from tb/unified_alu_vectors.hex", vec_count);
        end
    endtask

    task do_reset_check;
        input integer hold;
        begin
            if (in_flight) begin
                aborted_cnt = aborted_cnt + 1;
                in_flight = 0;
            end
            @(negedge clk);
            rst = 1'b1; req_valid = 1'b0; resp_ready = 1'b0;
            a_operand = 32'hDEAD_BEEF; b_operand = 32'hCAFE_BABE; Operation = 4'd2;
            repeat (hold) @(posedge clk);
            #1;
            if (req_ready !== 1'b1 || resp_valid !== 1'b0 || ALU_Output !== 32'd0 ||
                Exception !== 1'b0 || Overflow !== 1'b0 || Underflow !== 1'b0) begin
                $display("[FAIL][PROTO] Bad reset state");
                proto_fail = proto_fail + 1;
            end else proto_pass = proto_pass + 1;
            @(negedge clk);
            rst = 1'b0;
        end
    endtask

    task run_op;
        input [3:0]   op;
        input [31:0]  a_v, b_v, exp_r;
        input         exp_e, exp_o, exp_u;
        input         scramble, hold_req;
        input integer bp_cycles, idx;
        integer acc_c, wait_c, lat, bp;
        reg [31:0] hr; reg he, ho, hu;
        reg is_sp;
        begin
            is_sp = (op == 4'd2) && is_special_div(a_v, b_v);
            @(negedge clk);
            if (req_ready !== 1'b1) begin
                $display("[FAIL][PROTO] Not ready before idx=%0d", idx);
                proto_fail = proto_fail + 1;
            end
            Operation = op; a_operand = a_v; b_operand = b_v;
            req_valid = 1'b1; resp_ready = (bp_cycles == 0) ? 1'b1 : 1'b0;
            @(posedge clk);
            acc_c = global_cycle;
            accepted_cnt = accepted_cnt + 1;
            in_flight = 1;
            @(negedge clk);
            req_valid = hold_req ? 1'b1 : 1'b0;
            if (scramble) begin
                Operation = ~op; a_operand = a_v ^ 32'hA5A5_5A5A; b_operand = b_v ^ 32'h5A5A_A5A5;
            end
            wait_c = 0;
            while (resp_valid !== 1'b1 && wait_c < TIMEOUT_CY) begin
                if (req_ready !== 1'b0) begin
                    $display("[FAIL][PROTO] req_ready high while busy idx=%0d", idx);
                    proto_fail = proto_fail + 1;
                end
                @(posedge clk); #1; wait_c = wait_c + 1;
            end
            if (resp_valid !== 1'b1) begin
                $display("[FAIL][PROTO] Timeout idx=%0d op=%0d", idx, op);
                proto_fail = proto_fail + 1; in_flight = 0; disable run_op;
            end
            lat = global_cycle - acc_c;
            if (op != 4'd2) begin
                if (lat < min_nfdiv_lat) min_nfdiv_lat = lat;
                if (lat > max_nfdiv_lat) max_nfdiv_lat = lat;
                if (lat != 1) begin
                    $display("[FAIL][PROTO] non-FDIV lat=%0d (exp 1) idx=%0d op=%0d", lat, idx, op);
                    proto_fail = proto_fail + 1;
                end
            end else if (is_sp) begin
                if (lat < min_sdiv_lat) min_sdiv_lat = lat;
                if (lat > max_sdiv_lat) max_sdiv_lat = lat;
                if (lat != 3) begin
                    $display("[FAIL][PROTO] spec-FDIV lat=%0d (exp 3) idx=%0d", lat, idx);
                    proto_fail = proto_fail + 1;
                end
            end else begin
                if (lat < min_fdiv_lat) min_fdiv_lat = lat;
                if (lat > max_fdiv_lat) max_fdiv_lat = lat;
                if (lat != 31) begin
                    $display("[FAIL][PROTO] fin-FDIV lat=%0d (exp 31) idx=%0d", lat, idx);
                    proto_fail = proto_fail + 1;
                end
            end
            hr = ALU_Output; he = Exception; ho = Overflow; hu = Underflow;
            for (bp = 0; bp < bp_cycles; bp = bp + 1) begin
                @(negedge clk); resp_ready = 1'b0;
                @(posedge clk); #1;
                if (resp_valid !== 1'b1 || ALU_Output !== hr || Exception !== he || Overflow !== ho || Underflow !== hu) begin
                    $display("[FAIL][PROTO] Backpressure instability idx=%0d", idx);
                    proto_fail = proto_fail + 1;
                end else proto_pass = proto_pass + 1;
            end
            @(negedge clk); req_valid = 1'b0; resp_ready = 1'b1;
            @(posedge clk); #1;
            if (resp_valid !== 1'b0 || req_ready !== 1'b1) begin
                $display("[FAIL][PROTO] Did not return to IDLE idx=%0d", idx);
                proto_fail = proto_fail + 1;
            end else proto_pass = proto_pass + 1;
            completed_cnt = completed_cnt + 1;
            in_flight = 0;

            if (hr === exp_r && he === exp_e && ho === exp_o && hu === exp_u) begin
                arith_pass = arith_pass + 1;
                op_pass[op] = op_pass[op] + 1;
            end else begin
                arith_fail = arith_fail + 1;
                op_fail[op] = op_fail[op] + 1;
                if (arith_fail <= 20)
                    $display("[FAIL][ARITH] idx=%0d op=%0d a=%08h b=%08h | exp=%08h %b%b%b act=%08h %b%b%b",
                             idx, op, a_v, b_v, exp_r, exp_e, exp_o, exp_u, hr, he, ho, hu);
            end
        end
    endtask

    integer i, k;
    initial begin
        rst=1; req_valid=0; resp_ready=0; a_operand=0; b_operand=0; Operation=0;
        global_cycle=0; in_flight=0; states_seen=0;
        accepted_cnt=0; completed_cnt=0; aborted_cnt=0;
        arith_pass=0; arith_fail=0; proto_pass=0; proto_fail=0; xz_fail=0;
        min_nfdiv_lat=999; max_nfdiv_lat=0;
        min_sdiv_lat=999;  max_sdiv_lat=0;
        min_fdiv_lat=999;  max_fdiv_lat=0;
        for (k=0; k<16; k=k+1) begin op_pass[k]=0; op_fail[k]=0; end

        $display("======================================================================");
        $display("PHASE 5B.2: Optimized Single-Lane ALU Verification (unified_alu_opt)");
        $display("======================================================================");
        load_vectors();
        do_reset_check(4);

        // Directed: reset during active FDIV + recovery
        @(negedge clk); Operation=4'd2; a_operand=32'h3F800000; b_operand=32'h40400000; req_valid=1'b1; resp_ready=1'b0;
        @(posedge clk); accepted_cnt=accepted_cnt+1; in_flight=1;
        @(negedge clk); req_valid=1'b0;
        repeat (12) @(posedge clk);
        do_reset_check(2);

        // Directed: reset during pending response + recovery
        @(negedge clk); Operation=4'd11; a_operand=32'hFFFFFFFF; b_operand=32'h00000001; req_valid=1'b1; resp_ready=1'b0;
        @(posedge clk); accepted_cnt=accepted_cnt+1; in_flight=1;
        @(negedge clk); req_valid=1'b0;
        @(posedge clk); #1;
        if (resp_valid !== 1'b1) begin $display("[FAIL][PROTO] Expected resp_valid=1"); proto_fail=proto_fail+1; end
        do_reset_check(2);

        // Full 3,290 golden vectors
        for (i=0; i<vec_count; i=i+1) begin
            run_op(vec_op[i], vec_a[i], vec_b[i], vec_res[i], vec_exc[i], vec_ovf[i], vec_unf[i],
                   ((i % 19) == 0), ((i % 29) == 0), ((i % 53) == 0) ? 2 : 0, i);
        end

        if (accepted_cnt !== (completed_cnt + aborted_cnt)) begin
            $display("[FAIL][PROTO] Accounting mismatch: acc=%0d comp=%0d abort=%0d",
                     accepted_cnt, completed_cnt, aborted_cnt);
            proto_fail = proto_fail + 1;
        end
        if (states_seen !== 3'b111) begin
            $display("[FAIL][PROTO] Missing FSM state: %03b", states_seen);
            proto_fail = proto_fail + 1;
        end

        $display("----------------------------------------------------------------------");
        $display("accepted=%0d completed=%0d aborted=%0d states_seen=%03b",
                 accepted_cnt, completed_cnt, aborted_cnt, states_seen);
        $display("latencies (accept->resp_valid): non-FDIV=%0d..%0d spec-FDIV=%0d..%0d fin-FDIV=%0d..%0d",
                 min_nfdiv_lat, max_nfdiv_lat, min_sdiv_lat, max_sdiv_lat, min_fdiv_lat, max_fdiv_lat);
        $write("per-op pass:");
        for (k=0; k<16; k=k+1) $write(" %0d:%0d", k, op_pass[k]);
        $write("\n");
        $display("SUMMARY_UNI_ALU_OPT: arith_pass=%0d arith_fail=%0d proto_pass=%0d proto_fail=%0d xz_fail=%0d",
                 arith_pass, arith_fail, proto_pass, proto_fail, xz_fail);
        $display("----------------------------------------------------------------------");

        if (arith_fail != 0 || proto_fail != 0 || xz_fail != 0)
            $fatal(1, "tb_unified_alu_opt FAILED");
        else begin
            $display("RESULT: PASS");
            $finish;
        end
    end

endmodule

`default_nettype wire
