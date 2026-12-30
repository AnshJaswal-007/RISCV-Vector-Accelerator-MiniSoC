`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Testbench: tb_fp32_div_iterative
// Project: Iterative FP32 Divider Verification (Phase 5B.1)
//
// Description:
//   Comprehensive self-checking verification testbench for
//   rtl/fp32_div_iterative.v covering:
//     1. All 2,571 independent Phase 3E golden vectors (tb/fp32_div_vectors.hex)
//        with a hardened line-oriented parser ($fgets + $sscanf).
//     2. Supplementary differential check against rtl/fp32_div.v (NOT the
//        sole reference model; primary reference is the Python golden file).
//     3. Directed protocol & FSM tests: reset init, request acceptance,
//        back-to-back repeats, special/normal latency & II, input mutation
//        while busy, req_valid held while busy, response backpressure and
//        output stability, reset during active ST_DIV, reset during ST_RESP,
//        post-reset recovery, duplicate/dropped request accounting.
//     4. Deterministic randomized protocol stress test (backpressure, stalls,
//        operand scrambling while busy, periodic resets).
//     5. Continuous X/Z monitoring on all externally visible outputs.
//     6. Focused small GTKWave VCD (via $dumpon/$dumpoff) covering reset,
//        normal div, div-by-zero, negative operands, special FP values,
//        handshake, backpressure, and reset during active calculation.
// ============================================================================

module tb_fp32_div_iterative;

    localparam integer MAX_VECS   = 3000;
    localparam integer TIMEOUT_CY = 100;

    // 100 MHz nominal simulation clock (NOT a measured Fmax)
    reg clk;
    initial clk = 1'b0;
    always #5 clk = ~clk;

    reg         rst;
    reg         req_valid;
    wire        req_ready;
    reg  [31:0] a_operand;
    reg  [31:0] b_operand;
    wire        resp_valid;
    reg         resp_ready;
    wire [31:0] result;
    wire        Exception;
    wire        Overflow;
    wire        Underflow;

    // Supplementary differential reference (original combinational fp32_div)
    reg  [31:0] ref_a;
    reg  [31:0] ref_b;
    wire [31:0] ref_result;
    wire        ref_exc;
    wire        ref_ovf;
    wire        ref_unf;

    fp32_div_iterative dut (
        .clk        (clk),
        .rst        (rst),
        .req_valid  (req_valid),
        .req_ready  (req_ready),
        .a_operand  (a_operand),
        .b_operand  (b_operand),
        .resp_valid (resp_valid),
        .resp_ready (resp_ready),
        .result     (result),
        .Exception  (Exception),
        .Overflow   (Overflow),
        .Underflow  (Underflow)
    );

    fp32_div u_ref_comb (
        .a_operand (ref_a),
        .b_operand (ref_b),
        .result    (ref_result),
        .Exception (ref_exc),
        .Overflow  (ref_ovf),
        .Underflow (ref_unf)
    );

    // Golden vector storage
    integer     vec_cat [0:MAX_VECS-1];
    reg [31:0]  vec_a   [0:MAX_VECS-1];
    reg [31:0]  vec_b   [0:MAX_VECS-1];
    reg [31:0]  vec_res [0:MAX_VECS-1];
    reg         vec_exc [0:MAX_VECS-1];
    reg         vec_ovf [0:MAX_VECS-1];
    reg         vec_unf [0:MAX_VECS-1];
    integer     vec_count;

    // Counters
    integer accepted_requests;
    integer completed_responses;
    integer aborted_requests;
    integer arith_pass;
    integer arith_fail;
    integer proto_pass;
    integer proto_fail;
    integer diff_fail;
    integer xz_fail;
    integer dir_pass, dir_fail;
    integer reg_pass, reg_fail;
    integer rand_pass, rand_fail;
    integer exc_seen, ovf_seen, unf_seen;

    integer min_latency, max_latency;
    integer min_spec_lat, max_spec_lat;
    integer min_norm_lat, max_norm_lat;
    integer min_hs_lat, max_hs_lat;
    integer min_spec_hs_lat, max_spec_hs_lat;
    integer min_norm_hs_lat, max_norm_hs_lat;
    integer min_ii, max_ii;
    integer last_accept_cycle;
    integer global_cycle;
    integer in_flight;
    integer sweep_pass, sweep_fail;
    integer pre_pass, pre_fail;
    integer stress_pass, stress_fail;
    reg [1:0] arith_phase; // 0=pre, 1=sweep, 2=stress

    // FSM coverage tracker (verify all 6 states visited)
    reg [5:0] states_seen;

    always @(posedge clk) begin
        global_cycle <= global_cycle + 1;
        if (!rst) begin
            states_seen[dut.state_q] <= 1'b1;
            // Continuous X/Z check on all externally visible outputs
            if ((req_ready === 1'bx)  || (req_ready === 1'bz) ||
                (resp_valid === 1'bx) || (resp_valid === 1'bz) ||
                (^result === 1'bx)    ||
                (Exception === 1'bx)  || (Exception === 1'bz) ||
                (Overflow === 1'bx)   || (Overflow === 1'bz) ||
                (Underflow === 1'bx)  || (Underflow === 1'bz)) begin
                $display("[FAIL][XZ] Output X/Z at cycle %0d: rr=%b rv=%b res=%h e=%b o=%b u=%b st=%0d",
                         global_cycle, req_ready, resp_valid, result, Exception, Overflow, Underflow, dut.state_q);
                xz_fail <= xz_fail + 1;
            end
        end
    end

    // Helper: check if operands represent a special case (2-cycle path)
    function is_special_pair;
        input [31:0] a;
        input [31:0] b;
        reg a_z, b_z, a_i, b_i, a_n, b_n;
        begin
            a_z = (a[30:23] == 8'd0)  && (a[22:0] == 23'd0);
            b_z = (b[30:23] == 8'd0)  && (b[22:0] == 23'd0);
            a_i = (a[30:23] == 8'hFF) && (a[22:0] == 23'd0);
            b_i = (b[30:23] == 8'hFF) && (b[22:0] == 23'd0);
            a_n = (a[30:23] == 8'hFF) && (a[22:0] != 23'd0);
            b_n = (b[30:23] == 8'hFF) && (b[22:0] != 23'd0);
            is_special_pair = a_z || b_z || a_i || b_i || a_n || b_n;
        end
    endfunction

    // Helper: deterministic 32-bit xorshift PRNG
    reg [31:0] rng_state;
    function [31:0] rng_next;
        input [31:0] s;
        reg [31:0] x;
        begin
            x = s;
            x = x ^ (x << 13);
            x = x ^ (x >> 17);
            x = x ^ (x << 5);
            rng_next = x;
        end
    endfunction

    // Helper: validate single hex character (no X/Z, strict 0-9a-fA-F)
    function is_hex_char;
        input [7:0] ch;
        begin
            is_hex_char = ((ch >= "0" && ch <= "9") ||
                           (ch >= "a" && ch <= "f") ||
                           (ch >= "A" && ch <= "F"));
        end
    endfunction

    // Helper: validate exact-length hex token string (stored MSB-aligned in 256-bit reg)
    task validate_hex_token;
        input [255:0] tok;
        input integer exact_len;
        input integer line_no;
        input [127:0] field_name;
        integer idx_c;
        integer len_c;
        reg [7:0] ch;
        begin
            len_c = 0;
            for (idx_c = 31; idx_c >= 0; idx_c = idx_c - 1) begin
                ch = tok[idx_c*8 +: 8];
                if (ch != 8'd0) begin
                    len_c = len_c + 1;
                    if (!is_hex_char(ch)) begin
                        $display("[FAIL][VEC] Invalid hex char '%c' (0x%02h) in %0s on line %0d",
                                 ch, ch, field_name, line_no);
                        $fatal(1, "Invalid hex character in vector file");
                    end
                end
            end
            if (len_c != exact_len) begin
                $display("[FAIL][VEC] Field %0s length=%0d (expected exact %0d) on line %0d",
                         field_name, len_c, exact_len, line_no);
                $fatal(1, "Invalid field width in vector file");
            end
        end
    endtask

    // Hardened loader for tb/fp32_div_vectors.hex
    // Enforces: exactly 2571 records, cat in {0,1,2}, exact 8-hex-digit 32-bit
    // operands/results, flags strictly '0' or '1', no X/Z, no trailing tokens.
    task load_vectors;
        integer fd;
        integer len;
        integer ntok;
        integer line_no;
        integer ok_s;
        reg [1023:0] line;
        reg [255:0]  tok_cat, tok_a, tok_b, tok_r, tok_e, tok_o, tok_u, extra;
        integer t_cat;
        reg [31:0] t_a, t_b, t_r;
        reg [3:0]  t_e, t_o, t_u;
        begin
            vec_count = 0;
            line_no   = 0;
            fd = $fopen("tb/fp32_div_vectors.hex", "r");
            if (fd == 0) begin
                $fatal(1, "Could not open tb/fp32_div_vectors.hex");
            end
            while (!$feof(fd)) begin
                line = 1024'd0;
                len  = $fgets(line, fd);
                if (len > 0) begin
                    line_no = line_no + 1;
                    tok_cat = 256'd0; tok_a = 256'd0; tok_b = 256'd0; tok_r = 256'd0;
                    tok_e   = 256'd0; tok_o = 256'd0; tok_u = 256'd0; extra = 256'd0;
                    ntok = $sscanf(line, "%s %s %s %s %s %s %s %s",
                                   tok_cat, tok_a, tok_b, tok_r, tok_e, tok_o, tok_u, extra);
                    if (ntok == -1 || ntok == 0) begin
                        // Ignore blank/whitespace-only line
                    end else if (ntok != 7) begin
                        $fclose(fd);
                        $display("[FAIL][VEC] Malformed line %0d (tokens=%0d, expected 7)", line_no, ntok);
                        $fatal(1, "Malformed vector line");
                    end else if (vec_count >= MAX_VECS) begin
                        $fclose(fd);
                        $fatal(1, "Vector overflow (>%0d)", MAX_VECS);
                    end else begin
                        validate_hex_token(tok_cat, 1, line_no, "cat");
                        validate_hex_token(tok_a,   8, line_no, "a");
                        validate_hex_token(tok_b,   8, line_no, "b");
                        validate_hex_token(tok_r,   8, line_no, "exp_res");
                        validate_hex_token(tok_e,   1, line_no, "exp_exc");
                        validate_hex_token(tok_o,   1, line_no, "exp_ovf");
                        validate_hex_token(tok_u,   1, line_no, "exp_unf");

                        ok_s = $sscanf(line, "%x %x %x %x %x %x %x",
                                       t_cat, t_a, t_b, t_r, t_e, t_o, t_u);
                        if (ok_s != 7) begin
                            $fclose(fd);
                            $fatal(1, "Failed hex conversion on line %0d", line_no);
                        end
                        if (t_cat != 0 && t_cat != 1 && t_cat != 2) begin
                            $fclose(fd);
                            $display("[FAIL][VEC] Invalid category %0d on line %0d (must be 0,1,2)", t_cat, line_no);
                            $fatal(1, "Invalid vector category");
                        end
                        if (t_e > 4'd1 || t_o > 4'd1 || t_u > 4'd1) begin
                            $fclose(fd);
                            $display("[FAIL][VEC] Invalid flag value e=%0d o=%0d u=%0d on line %0d", t_e, t_o, t_u, line_no);
                            $fatal(1, "Invalid flag value");
                        end

                        vec_cat[vec_count] = t_cat;
                        vec_a[vec_count]   = t_a;
                        vec_b[vec_count]   = t_b;
                        vec_res[vec_count] = t_r;
                        vec_exc[vec_count] = t_e[0];
                        vec_ovf[vec_count] = t_o[0];
                        vec_unf[vec_count] = t_u[0];
                        vec_count          = vec_count + 1;
                    end
                end
            end
            $fclose(fd);
            if (vec_count != 2571) begin
                $display("[FAIL][VEC] Expected exact 2571 golden records, loaded %0d", vec_count);
                $fatal(1, "Vector count mismatch");
            end
            $display("[INFO] Strictly validated and loaded %0d independent golden vectors from tb/fp32_div_vectors.hex", vec_count);
        end
    endtask

    // Task: apply synchronous reset and verify deterministic idle state
    task do_reset_and_check;
        input integer hold_cycles;
        input [255:0] label;
        begin
            if (in_flight) begin
                aborted_requests = aborted_requests + 1;
                in_flight = 0;
            end
            @(negedge clk);
            rst        = 1'b1;
            req_valid  = 1'b0;
            resp_ready = 1'b0;
            a_operand  = 32'hDEAD_BEEF;
            b_operand  = 32'hCAFE_BABE;
            repeat (hold_cycles) @(posedge clk);
            #1;
            if (req_ready !== 1'b1 || resp_valid !== 1'b0 || result !== 32'd0 ||
                Exception !== 1'b0 || Overflow !== 1'b0 || Underflow !== 1'b0) begin
                $display("[FAIL][PROTO] Reset state mismatch (%0s): rr=%b rv=%b res=%h e=%b o=%b u=%b",
                         label, req_ready, resp_valid, result, Exception, Overflow, Underflow);
                proto_fail = proto_fail + 1;
            end else begin
                proto_pass = proto_pass + 1;
            end
            @(negedge clk);
            rst        = 1'b0;
            a_operand  = 32'd0;
            b_operand  = 32'd0;
            last_accept_cycle = -1;
        end
    endtask

    // Task: run one golden vector transaction with optional protocol features
    task run_one_vector;
        input integer cat;
        input [31:0]  a_v;
        input [31:0]  b_v;
        input [31:0]  exp_r;
        input         exp_e;
        input         exp_o;
        input         exp_u;
        input         scramble_inputs;
        input         hold_req_busy;
        input integer backpressure_cycles;
        input         track_ii;
        input integer idx;

        integer accept_cyc;
        integer hs_cyc;
        integer wait_cyc;
        integer lat;
        integer hs_lat;
        integer ii;
        integer bp;
        reg [31:0] held_r;
        reg        held_e, held_o, held_u;
        reg        ok_arith;
        reg        is_spec;
        begin
            is_spec = is_special_pair(a_v, b_v);

            // Set up differential reference (supplementary only)
            ref_a = a_v;
            ref_b = b_v;

            // Present request away from rising edge
            @(negedge clk);
            if (req_ready !== 1'b1) begin
                $display("[FAIL][PROTO] DUT not ready before vec %0d (rr=%b st=%0d)", idx, req_ready, dut.state_q);
                proto_fail = proto_fail + 1;
            end
            a_operand  = a_v;
            b_operand  = b_v;
            req_valid  = 1'b1;
            resp_ready = (backpressure_cycles == 0) ? 1'b1 : 1'b0;

            @(posedge clk);
            accept_cyc        = global_cycle;
            accepted_requests = accepted_requests + 1;
            in_flight         = 1;

            if (track_ii && last_accept_cycle >= 0) begin
                ii = accept_cyc - last_accept_cycle;
                if (ii < min_ii) min_ii = ii;
                if (ii > max_ii) max_ii = ii;
            end
            last_accept_cycle = accept_cyc;

            // Deassert req_valid (or hold high to stress busy rejection)
            @(negedge clk);
            req_valid = hold_req_busy ? 1'b1 : 1'b0;
            if (scramble_inputs) begin
                a_operand = a_v ^ 32'hA5A5_5A5A;
                b_operand = b_v ^ 32'h5A5A_A5A5;
            end

            // Wait for resp_valid with bounded timeout
            wait_cyc = 0;
            while (resp_valid !== 1'b1 && wait_cyc < TIMEOUT_CY) begin
                // Verify req_ready stays LOW while busy
                if (req_ready !== 1'b0) begin
                    $display("[FAIL][PROTO] req_ready went HIGH while busy on vec %0d at wait=%0d", idx, wait_cyc);
                    proto_fail = proto_fail + 1;
                end
                @(posedge clk);
                #1;
                wait_cyc = wait_cyc + 1;
            end

            if (resp_valid !== 1'b1) begin
                $display("[FAIL][PROTO] Timeout waiting for resp_valid on vec %0d", idx);
                proto_fail = proto_fail + 1;
                req_valid  = 1'b0;
                in_flight  = 0;
                disable run_one_vector;
            end

            lat = global_cycle - accept_cyc;
            if (lat < min_latency) min_latency = lat;
            if (lat > max_latency) max_latency = lat;
            if (is_spec) begin
                if (lat < min_spec_lat) min_spec_lat = lat;
                if (lat > max_spec_lat) max_spec_lat = lat;
                if (lat != 2) begin
                    $display("[FAIL][PROTO] Special-case latency=%0d (exp 2) vec %0d a=%08h b=%08h", lat, idx, a_v, b_v);
                    proto_fail = proto_fail + 1;
                end
            end else begin
                if (lat < min_norm_lat) min_norm_lat = lat;
                if (lat > max_norm_lat) max_norm_lat = lat;
                if (lat != 30) begin
                    $display("[FAIL][PROTO] Normal-case latency=%0d (exp 30) vec %0d a=%08h b=%08h", lat, idx, a_v, b_v);
                    proto_fail = proto_fail + 1;
                end
            end

            // Latch response outputs for backpressure stability checking
            held_r = result;
            held_e = Exception;
            held_o = Overflow;
            held_u = Underflow;

            // Backpressure hold check
            if (backpressure_cycles > 0) begin
                for (bp = 0; bp < backpressure_cycles; bp = bp + 1) begin
                    @(negedge clk);
                    resp_ready = 1'b0;
                    if (scramble_inputs) begin
                        a_operand = a_operand ^ 32'h0F0F_F0F0;
                        b_operand = b_operand ^ 32'hF0F0_0F0F;
                    end
                    @(posedge clk);
                    #1;
                    if (resp_valid !== 1'b1 || req_ready !== 1'b0 ||
                        result !== held_r || Exception !== held_e ||
                        Overflow !== held_o || Underflow !== held_u) begin
                        $display("[FAIL][PROTO] Backpressure instability vec %0d bp=%0d: rv=%b rr=%b res=%h/%h",
                                 idx, bp, resp_valid, req_ready, result, held_r);
                        proto_fail = proto_fail + 1;
                    end else begin
                        proto_pass = proto_pass + 1;
                    end
                end
                @(negedge clk);
                req_valid  = 1'b0;
                resp_ready = 1'b1;
                @(posedge clk);
                hs_cyc = global_cycle;
                #1;
            end else begin
                // Already had resp_ready=1; complete handshake at next posedge
                @(negedge clk);
                req_valid  = 1'b0;
                resp_ready = 1'b1;
                @(posedge clk);
                hs_cyc = global_cycle;
                #1;
            end

            hs_lat = hs_cyc - accept_cyc;
            if (hs_lat < min_hs_lat) min_hs_lat = hs_lat;
            if (hs_lat > max_hs_lat) max_hs_lat = hs_lat;
            if (is_spec) begin
                if (hs_lat < min_spec_hs_lat) min_spec_hs_lat = hs_lat;
                if (hs_lat > max_spec_hs_lat) max_spec_hs_lat = hs_lat;
            end else begin
                if (hs_lat < min_norm_hs_lat) min_norm_hs_lat = hs_lat;
                if (hs_lat > max_norm_hs_lat) max_norm_hs_lat = hs_lat;
            end

            // Response should have dropped and DUT returned to idle
            if (resp_valid !== 1'b0 || req_ready !== 1'b1) begin
                $display("[FAIL][PROTO] Did not return to IDLE after resp handshake vec %0d: rv=%b rr=%b",
                         idx, resp_valid, req_ready);
                proto_fail = proto_fail + 1;
            end else begin
                proto_pass = proto_pass + 1;
            end

            completed_responses = completed_responses + 1;
            in_flight           = 0;

            // Primary check against independent Python golden model
            ok_arith = (held_r === exp_r) &&
                       (held_e === exp_e) &&
                       (held_o === exp_o) &&
                       (held_u === exp_u);

            if (exp_e) exc_seen = exc_seen + 1;
            if (exp_o) ovf_seen = ovf_seen + 1;
            if (exp_u) unf_seen = unf_seen + 1;

            if (ok_arith) begin
                arith_pass = arith_pass + 1;
                if (arith_phase == 2'd0)      pre_pass    = pre_pass + 1;
                else if (arith_phase == 2'd1) sweep_pass  = sweep_pass + 1;
                else                          stress_pass = stress_pass + 1;
                if (cat == 0)      dir_pass  = dir_pass + 1;
                else if (cat == 1) reg_pass  = reg_pass + 1;
                else               rand_pass = rand_pass + 1;
            end else begin
                arith_fail = arith_fail + 1;
                if (arith_phase == 2'd0)      pre_fail    = pre_fail + 1;
                else if (arith_phase == 2'd1) sweep_fail  = sweep_fail + 1;
                else                          stress_fail = stress_fail + 1;
                if (cat == 0)      dir_fail  = dir_fail + 1;
                else if (cat == 1) reg_fail  = reg_fail + 1;
                else               rand_fail = rand_fail + 1;
                if (arith_fail <= 20) begin
                    $display("[FAIL][ARITH] phase=%0d vec=%0d cat=%0d a=%08h b=%08h | exp=%08h e%b o%b u%b act=%08h e%b o%b u%b",
                             arith_phase, idx, cat, a_v, b_v, exp_r, exp_e, exp_o, exp_u, held_r, held_e, held_o, held_u);
                end
            end

            // Supplementary differential check vs original combinational fp32_div
            if ((held_r !== ref_result) || (held_e !== ref_exc) ||
                (held_o !== ref_ovf)    || (held_u !== ref_unf)) begin
                diff_fail = diff_fail + 1;
                if (diff_fail <= 10) begin
                    $display("[FAIL][DIFF] vec=%0d a=%08h b=%08h | comb=%08h e%b o%b u%b iter=%08h e%b o%b u%b",
                             idx, a_v, b_v, ref_result, ref_exc, ref_ovf, ref_unf, held_r, held_e, held_o, held_u);
                end
            end
        end
    endtask

    integer i, s_idx, rand_bp, rand_stall, mid_cyc;
    reg [31:0] r_val;

    initial begin
        // Small focused VCD capturing representative scenarios only
        $dumpfile("sim/fp32_div_iterative/tb_fp32_div_iterative.vcd");
        $dumpvars(1, tb_fp32_div_iterative);
        $dumpvars(1, dut);
        $dumpoff;

        rst                 = 1'b1;
        req_valid           = 1'b0;
        resp_ready          = 1'b0;
        a_operand           = 32'd0;
        b_operand           = 32'd0;
        ref_a               = 32'd0;
        ref_b               = 32'd0;
        global_cycle        = 0;
        in_flight           = 0;
        last_accept_cycle   = -1;
        states_seen         = 6'd0;
        accepted_requests   = 0;
        completed_responses = 0;
        aborted_requests    = 0;
        arith_pass          = 0;
        arith_fail          = 0;
        proto_pass          = 0;
        proto_fail          = 0;
        diff_fail           = 0;
        xz_fail             = 0;
        dir_pass            = 0; dir_fail  = 0;
        reg_pass            = 0; reg_fail  = 0;
        rand_pass           = 0; rand_fail = 0;
        exc_seen            = 0;
        ovf_seen            = 0;
        unf_seen            = 0;
        min_latency         = 999999; max_latency      = 0;
        min_spec_lat        = 999999; max_spec_lat     = 0;
        min_norm_lat        = 999999; max_norm_lat     = 0;
        min_hs_lat          = 999999; max_hs_lat       = 0;
        min_spec_hs_lat     = 999999; max_spec_hs_lat  = 0;
        min_norm_hs_lat     = 999999; max_norm_hs_lat  = 0;
        min_ii              = 999999; max_ii           = 0;
        pre_pass            = 0; pre_fail    = 0;
        sweep_pass          = 0; sweep_fail  = 0;
        stress_pass         = 0; stress_fail = 0;
        arith_phase         = 2'd0;
        rng_state           = 32'h2026_05B1;

        $display("======================================================================");
        $display("PHASE 5B.1: Iterative FP32 Divider Verification (fp32_div_iterative)");
        $display("Primary reference : tb/fp32_div_vectors.hex (Python exact rational)");
        $display("Differential check: rtl/fp32_div.v (supplementary only)");
        $display("======================================================================");

        load_vectors();

        // --------------------------------------------------------------------
        // Phase A: Focused VCD capture of all required waveform scenarios
        // --------------------------------------------------------------------
        $dumpon;
        do_reset_and_check(4, "INIT_RESET");

        // Normal division (6.0 / 2.0 = 3.0) with backpressure (4 cycles)
        run_one_vector(0, 32'h40C00000, 32'h40000000, 32'h40400000, 1'b0, 1'b0, 1'b0,
                       1'b1, 1'b1, 4, 1'b0, -1);
        // Division by zero (1.0 / 0.0 = +Inf, Exc=1, Ovf=0)
        run_one_vector(0, 32'h3F800000, 32'h00000000, 32'h7F800000, 1'b1, 1'b0, 1'b0,
                       1'b0, 1'b0, 2, 1'b1, -2);
        // Negative operand (-6.0 / 2.0 = -3.0)
        run_one_vector(0, 32'hC0C00000, 32'h40000000, 32'hC0400000, 1'b0, 1'b0, 1'b0,
                       1'b1, 1'b0, 0, 1'b1, -3);
        // Special FP value (sNaN / 1.0 = qNaN, Exc=1)
        run_one_vector(0, 32'h7F800001, 32'h3F800000, 32'h7FC00000, 1'b1, 1'b0, 1'b0,
                       1'b0, 1'b0, 1, 1'b1, -4);

        // Reset during active ST_DIV calculation
        @(negedge clk);
        a_operand  = 32'h3F800000; // 1.0
        b_operand  = 32'h40400000; // 3.0
        req_valid  = 1'b1;
        resp_ready = 1'b0;
        @(posedge clk);
        accepted_requests = accepted_requests + 1;
        in_flight = 1;
        @(negedge clk);
        req_valid = 1'b0;
        repeat (10) @(posedge clk);
        do_reset_and_check(3, "ABORT_ACTIVE_DIV");

        // Recovery check after abort
        run_one_vector(0, 32'h40C00000, 32'h40000000, 32'h40400000, 1'b0, 1'b0, 1'b0,
                       1'b0, 1'b0, 0, 1'b0, -5);
        $dumpoff;

        // --------------------------------------------------------------------
        // Phase B: Reset during pending response (ST_RESP) + recovery
        // --------------------------------------------------------------------
        @(negedge clk);
        a_operand  = 32'h3F800000;
        b_operand  = 32'h00000000; // special 2-cycle path -> ST_RESP quickly
        req_valid  = 1'b1;
        resp_ready = 1'b0;
        @(posedge clk);
        accepted_requests = accepted_requests + 1;
        in_flight = 1;
        @(negedge clk);
        req_valid = 1'b0;
        repeat (3) @(posedge clk);
        #1;
        if (resp_valid !== 1'b1) begin
            $display("[FAIL][PROTO] Expected resp_valid=1 before ST_RESP reset abort");
            proto_fail = proto_fail + 1;
        end
        do_reset_and_check(2, "ABORT_PENDING_RESP");
        run_one_vector(0, 32'h3F800000, 32'h40400000, 32'h3EAAAAAB, 1'b0, 1'b0, 1'b0,
                       1'b0, 1'b0, 0, 1'b0, -6);

        // --------------------------------------------------------------------
        // Phase C: Full 2,571 Phase 3E independent golden vectors
        //   (DO NOT reset cumulative arith_pass/arith_fail counters!)
        // --------------------------------------------------------------------
        arith_phase = 2'd1;

        for (i = 0; i < vec_count; i = i + 1) begin
            // Exercise input scrambling & req_valid hold periodically across full sweep
            run_one_vector(vec_cat[i], vec_a[i], vec_b[i],
                           vec_res[i], vec_exc[i], vec_ovf[i], vec_unf[i],
                           ((i % 17) == 0), ((i % 23) == 0),
                           ((i % 31) == 0) ? 2 : 0,
                           1'b1, i);
        end

        // --------------------------------------------------------------------
        // Phase D: Deterministic randomized protocol stress test (200 ops)
        // --------------------------------------------------------------------
        arith_phase = 2'd2;
        for (s_idx = 0; s_idx < 200; s_idx = s_idx + 1) begin
            rng_state  = rng_next(rng_state);
            i          = rng_state % vec_count;
            rng_state  = rng_next(rng_state);
            rand_stall = rng_state % 3;
            rand_bp    = (rng_state >> 4) % 5;
            r_val      = (rng_state >> 8);

            // Random idle gap before issuing request
            if (rand_stall > 0) begin
                @(negedge clk);
                req_valid = 1'b0;
                repeat (rand_stall) @(posedge clk);
            end

            // Periodically inject reset during active operation
            if ((s_idx % 40) == 19 && !is_special_pair(vec_a[i], vec_b[i])) begin
                mid_cyc = 1 + (r_val % 25);
                @(negedge clk);
                a_operand  = vec_a[i];
                b_operand  = vec_b[i];
                req_valid  = 1'b1;
                resp_ready = 1'b0;
                @(posedge clk);
                accepted_requests = accepted_requests + 1;
                in_flight = 1;
                @(negedge clk);
                req_valid = r_val[0];
                repeat (mid_cyc) @(posedge clk);
                do_reset_and_check(2, "STRESS_MID_RESET");
            end else begin
                run_one_vector(vec_cat[i], vec_a[i], vec_b[i],
                               vec_res[i], vec_exc[i], vec_ovf[i], vec_unf[i],
                               r_val[1], r_val[2], rand_bp, 1'b0, 10000 + s_idx);
            end
        end

        // Final accounting checks
        if (accepted_requests !== (completed_responses + aborted_requests)) begin
            $display("[FAIL][PROTO] Request accounting mismatch: acc=%0d comp=%0d abort=%0d",
                     accepted_requests, completed_responses, aborted_requests);
            proto_fail = proto_fail + 1;
        end
        if (states_seen !== 6'b111111) begin
            $display("[FAIL][PROTO] Not all FSM states visited! mask=%06b (exp 111111)", states_seen);
            proto_fail = proto_fail + 1;
        end else begin
            proto_pass = proto_pass + 1;
        end

        $display("----------------------------------------------------------------------");
        $display("PROTOCOL & REQUEST ACCOUNTING:");
        $display("  accepted_requests   : %0d", accepted_requests);
        $display("  completed_responses : %0d", completed_responses);
        $display("  aborted_by_reset    : %0d", aborted_requests);
        $display("  FSM states visited  : %06b (all 6 = 111111)", states_seen);
        $display("  special latency (accept->resp_valid) : min=%0d max=%0d elapsed cycles (inclusive edges=%0d..%0d)",
                 min_spec_lat, max_spec_lat, min_spec_lat + 1, max_spec_lat + 1);
        $display("  normal  latency (accept->resp_valid) : min=%0d max=%0d elapsed cycles (inclusive edges=%0d..%0d)",
                 min_norm_lat, max_norm_lat, min_norm_lat + 1, max_norm_lat + 1);
        $display("  special resp-handshake latency       : min=%0d max=%0d elapsed cycles (incl. backpressure)",
                 min_spec_hs_lat, max_spec_hs_lat);
        $display("  normal  resp-handshake latency       : min=%0d max=%0d elapsed cycles (incl. backpressure)",
                 min_norm_hs_lat, max_norm_hs_lat);
        $display("  overall latency (accept->resp_valid) : min=%0d max=%0d elapsed cycles", min_latency, max_latency);
        $display("  initiation interval (accept->accept) : min=%0d max=%0d elapsed cycles", min_ii, max_ii);
        $display("  protocol_checks     : pass=%0d fail=%0d", proto_pass, proto_fail);
        $display("  diff_vs_comb_fail   : %0d", diff_fail);
        $display("  unexpected_XZ       : %0d", xz_fail);
        $display("ARITHMETIC SUMMARY (cumulative, NO counters reset):");
        $display("  pre_directed (A/B)  : pass=%0d fail=%0d", pre_pass, pre_fail);
        $display("  phase3e_sweep (C)   : pass=%0d fail=%0d (exp 2571)", sweep_pass, sweep_fail);
        $display("  proto_stress (D)    : pass=%0d fail=%0d", stress_pass, stress_fail);
        $display("  by_cat directed     : pass=%0d fail=%0d", dir_pass, dir_fail);
        $display("  by_cat regression3A : pass=%0d fail=%0d", reg_pass, reg_fail);
        $display("  by_cat randomized   : pass=%0d fail=%0d", rand_pass, rand_fail);
        $display("  flags (exp-1 seen)  : Exc=%0d Ovf=%0d Unf=%0d", exc_seen, ovf_seen, unf_seen);
        $display("SUMMARY_FP32_DIV_ITER: arith_pass=%0d arith_fail=%0d proto_pass=%0d proto_fail=%0d diff_fail=%0d xz_fail=%0d",
                 arith_pass, arith_fail, proto_pass, proto_fail, diff_fail, xz_fail);
        $display("----------------------------------------------------------------------");

        if (arith_fail != 0 || proto_fail != 0 || diff_fail != 0 || xz_fail != 0) begin
            $display("RESULT: FAIL");
            $fatal(1, "Phase 5B.1 iterative divider verification FAILED.");
        end else begin
            $display("RESULT: PASS");
            $finish;
        end
    end

endmodule

`default_nettype wire
